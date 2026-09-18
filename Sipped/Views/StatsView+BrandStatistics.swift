import SwiftUI

nonisolated enum BrandStatisticsRangeMode: String, CaseIterable, Identifiable, Sendable {
  case allTime = "All Time"
  case year = "This Year"
  case month = "This Month"
  case week = "This Week"
  case custom = "Custom Range"

  var id: String { rawValue }
}

nonisolated struct BrandStatisticsRequestIdentity: Hashable, Sendable {
  let scope: BrandScope
  let timeRange: BrandStatisticsTimeRange
  let filter: BrandStatisticsFilter
  let recordsRevision: Int
  let preferencesRevision: Int
  let calendarIdentifier: String
  let timeZoneIdentifier: String
  let firstWeekday: Int
  let minimumDaysInFirstWeek: Int
}

// This value-only gate makes the optional `.task(id:)` mount race independently testable.
nonisolated enum BrandStatisticsTaskGate {
  static func acceptedRequest(
    captured: BrandStatisticsRequestIdentity?,
    current: BrandStatisticsRequestIdentity?
  ) -> BrandStatisticsRequestIdentity? {
    guard let captured, captured == current else { return nil }
    return captured
  }
}

extension StatsView {
  var showsBrandStatisticsOverview: Bool {
    // Individual brands already have the full lifetime card stack, so the comparison overview is
    // reserved for aggregate scopes where it can distinguish and compare multiple brands.
    brandScope.brandID == nil
  }

  var showsLifetimeStatisticsCards: Bool {
    // An individual brand never inherits a hidden range chosen in a combined scope.
    !showsBrandStatisticsOverview || brandStatisticsRangeMode == .allTime
  }

  var brandStatisticsFilter: BrandStatisticsFilter {
    let edition = brandStatisticsTagSelection(
      displayName: selectedEditionName,
      kind: .edition
    )
    let flavour = brandStatisticsTagSelection(
      displayName: selectedFlavourName,
      kind: .flavour
    )
    return BrandStatisticsFilter(
      status: selectedStatus,
      editionName: edition?.name,
      editionBrandID: edition?.brandID,
      flavourName: flavour?.name,
      flavourBrandID: flavour?.brandID,
      specialName: selectedSpecialName == Self.allTagSelection ? nil : selectedSpecialName
    )
  }

  private func brandStatisticsTagSelection(
    displayName: String,
    kind: TagKind
  ) -> (name: String, brandID: BrandID?)? {
    guard displayName != Self.allTagSelection else { return nil }
    let matches = tags.filter {
      $0.kind == kind && statsTagDisplayName($0) == displayName
    }
    guard let tag = matches.first else { return (displayName, nil) }
    // Special tags are global by contract. Edition and flavour tags retain their brand identity
    // when a combined filter is selected, so equal names cannot filter two brands at once.
    return (tag.name, kind == .special ? nil : tag.resolvedBrandID)
  }

  var brandStatisticsPreferencesRevision: Int {
    // The shared revision includes every preference field that can alter Stats membership or copy.
    BrandStatisticsPreferencesRevision.value(for: brandPreferencesController.document)
  }

  var brandStatisticsCalendar: Calendar {
    // SwiftUI publishes system calendar and time-zone changes through separate environment values.
    // Combining them gives the request identity and repository calculation one exact live calendar.
    var calendar = environmentCalendar
    calendar.timeZone = environmentTimeZone
    return calendar
  }

  var brandStatisticsRequestIdentity: BrandStatisticsRequestIdentity {
    let recordsRevision = currentStatsSnapshot?.signature ?? 0
    let calendar = brandStatisticsCalendar
    return BrandStatisticsRequestIdentity(
      scope: brandScope,
      timeRange: brandStatisticsTimeRange,
      filter: brandStatisticsFilter,
      recordsRevision: recordsRevision,
      preferencesRevision: brandStatisticsPreferencesRevision,
      // Scoped Overview contains calendar-day and streak values. Root's synchronous cache must use
      // the same calendar identity as the repository actor so travel cannot reuse stale boundaries.
      calendarIdentifier: String(describing: calendar.identifier),
      timeZoneIdentifier: calendar.timeZone.identifier,
      firstWeekday: calendar.firstWeekday,
      minimumDaysInFirstWeek: calendar.minimumDaysInFirstWeek
    )
  }

  var readyBrandStatisticsRequestIdentity: BrandStatisticsRequestIdentity? {
    // Scoped Overview must not repeat the source relationship copy while the core Stats snapshot is
    // still pending. Its actor request begins only when that shared value input is available.
    guard currentStatsSnapshot != nil else { return nil }
    return brandStatisticsRequestIdentity
  }

  var brandStatisticsTimeRange: BrandStatisticsTimeRange {
    let calendar = brandStatisticsCalendar
    let components = calendar.dateComponents([.year, .month], from: .now)
    switch brandStatisticsRangeMode {
    case .allTime:
      return .allTime
    case .year:
      return .year(components.year ?? 2026)
    case .month:
      return .month(year: components.year ?? 2026, month: components.month ?? 1)
    case .week:
      let anchor = calendar.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
      return .week(containing: anchor)
    case .custom:
      return .custom(start: brandStatisticsCustomStart, end: brandStatisticsCustomEnd)
    }
  }

  @MainActor
  func updateBrandStatistics(request: BrandStatisticsRequestIdentity) async {
    // Reject stale work before it mutates readiness or enters the repository actor.
    guard !Task.isCancelled, request == readyBrandStatisticsRequestIdentity else { return }
    presentationReadiness.markBrandAnalyticsPending()
    guard showsBrandStatisticsOverview else {
      // Avoid calculating presentation-only comparison data for individual-brand pages.
      brandStatisticsResult = nil
      isLoadingBrandStatistics = false
      presentationReadiness.markBrandAnalyticsReady()
      return
    }
    guard let snapshot = currentStatsSnapshot,
          snapshot.signature == request.recordsRevision else { return }
    if let cached = derivedStats.cachedBrandStatistics(for: request) {
      // Publishing on MainActor avoids treating actor scheduling as fresh analytical work when the
      // immutable request is unchanged from the previous presentation.
      brandStatisticsResult = cached
      isLoadingBrandStatistics = false
      presentationReadiness.markBrandAnalyticsReady()
      return
    }
    isLoadingBrandStatistics = true
    brandStatisticsResult = nil
    // Core Stats already copied every scoped relationship into immutable values. Reusing those
    // records removes the previous second global SwiftData traversal on every Stats entry.
    let records = snapshot.brandStatisticsRecords
    let brandRevisions = brandStatisticsBrandRevisions(records: records)
    let calendar = brandStatisticsCalendar
    let performanceInterval = StatsPerformanceTrace.beginBrandStatistics()
    let result = await BrandStatisticsRepository.shared.statistics(
      scope: request.scope,
      preferences: brandPreferencesController.document,
      records: records,
      timeRange: request.timeRange,
      filter: request.filter,
      revision: BrandStatisticsDataRevision(
        records: request.recordsRevision,
        brandRecords: brandRevisions,
        preferences: request.preferencesRevision
      ),
      calendar: calendar
    )
    StatsPerformanceTrace.endBrandStatistics(performanceInterval)
    guard request == readyBrandStatisticsRequestIdentity, !Task.isCancelled else { return }
    derivedStats.cacheBrandStatistics(result, for: request)
    brandStatisticsResult = result
    isLoadingBrandStatistics = false
    presentationReadiness.markBrandAnalyticsReady()
  }

  private func brandStatisticsBrandRevisions(
    records: [BrandStatisticsRecordSnapshot]
  ) -> [BrandStatisticsBrandRevision] {
    Dictionary(grouping: records, by: \.brandID).map { brandID, brandRecords in
      var hasher = Hasher()
      // Stable durable-ID order prevents a SwiftData fetch-order change from invalidating an
      // otherwise unchanged brand component.
      for record in brandRecords.sorted(by: {
        $0.backupID.uuidString < $1.backupID.uuidString
      }) {
        hasher.combine(record)
      }
      return BrandStatisticsBrandRevision(brandID: brandID, records: hasher.finalize())
    }
  }

  var brandStatisticsOverviewCard: some View {
    StatsCard(title: "Scoped Overview") {
      VStack(alignment: .leading, spacing: 14) {
        Picker("Time range", selection: $brandStatisticsRangeMode) {
          ForEach(BrandStatisticsRangeMode.allCases) { mode in
            Text(mode.rawValue).tag(mode)
          }
        }
        .pickerStyle(.menu)
        .accessibilityValue(brandStatisticsRangeMode.rawValue)
        .accessibilityIdentifier("stats.range")

        if !showsLifetimeStatisticsCards {
          // In a bounded range this is the first overview, so repeat its scope and membership.
          Text(BrandScopePresentation.displayName(for: brandScope, preferences: brandPreferencesController.document))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(SippedThemeColor.primaryText)
          Text(statsFilterDescription)
            .font(.caption)
            .foregroundStyle(SippedThemeColor.secondaryText)
        }
        // The existing calculator ranges consumption only. Name that distinction without repeating
        // the all-time scope already visible in the collection summary above.
        Text(brandStatisticsRangeMode == .allTime
             ? "All counts use your filters. Choose a range for logged consumption."
             : "Logged counts and brand consumption insights use \(brandStatisticsTimeRange.displayName). Tracked and favourites are all-time counts within your filters.")
          .font(.caption)
          .foregroundStyle(SippedThemeColor.secondaryText)
          .fixedSize(horizontal: false, vertical: true)

        if brandStatisticsRangeMode == .custom {
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
              DatePicker("From", selection: $brandStatisticsCustomStart, displayedComponents: .date)
              DatePicker("To", selection: $brandStatisticsCustomEnd, displayedComponents: .date)
            }
            VStack(spacing: 10) {
              DatePicker("From", selection: $brandStatisticsCustomStart, displayedComponents: .date)
              DatePicker("To", selection: $brandStatisticsCustomEnd, displayedComponents: .date)
            }
          }
        }

        if isLoadingBrandStatistics, brandStatisticsResult == nil {
          ProgressView("Calculating statistics…")
            .frame(maxWidth: .infinity, minHeight: 90)
        } else if let result = brandStatisticsResult {
          scopedTotals(result)
        }
      }
    }
  }

  var brandStatisticsComparisonCard: some View {
    // A separate collapsed row keeps brand detail discoverable without pushing every other
    // insight below the fold. It consumes the same cached result as Scoped Overview.
    StatsCard(title: "Brand comparison", initiallyCollapsed: true) {
      if let result = brandStatisticsResult {
        Text("Consumption: \(brandStatisticsTimeRange.displayName) · Tracked: all time")
          .font(.caption)
          .foregroundStyle(SippedThemeColor.secondaryText)
        ForEach(result.brandSummaries) { summary in
          brandStatisticsRow(summary)
        }
      } else {
        ProgressView("Calculating statistics…")
      }
    }
  }

  var boundedRangeExplanationCard: some View {
    StatsCard(title: "Time-range view") {
      Text("The scoped overview above uses \(brandStatisticsRangeMode.rawValue.lowercased()) consumption logs. Lifetime collection charts are hidden until All Time is selected so their totals cannot be mistaken for filtered results.")
        .font(.subheadline)
        .foregroundStyle(SippedThemeColor.secondaryText)
        .accessibilityLabel("Lifetime charts hidden. Scoped statistics use \(brandStatisticsRangeMode.rawValue).")
    }
  }

  private func scopedTotals(_ result: BrandStatisticsResult) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 10) {
        scopedTotalItems(result)
      }
      VStack(spacing: 10) {
        scopedTotalItems(result)
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel(
      "\(result.trackedCount) tracked all time, \(result.drankCount) logged in \(brandStatisticsTimeRange.displayName), \(result.favouriteCount) favourites all time, within your filters"
    )
  }

  @ViewBuilder
  private func scopedTotalItems(_ result: BrandStatisticsResult) -> some View {
      SummaryStat(
        label: "Tracked",
        systemImage: "refrigerator.fill",
        count: result.trackedCount,
        color: .accent
      )
      SummaryStat(
        label: "Logged",
        systemImage: CanStatus.drank.systemImage,
        count: result.drankCount,
        color: .success
      )
      SummaryStat(
        label: "Favourites",
        systemImage: "heart.fill",
        count: result.favouriteCount,
        color: .rating
      )
  }

  private func brandStatisticsRow(_ summary: BrandStatisticsBrandSummary) -> some View {
    // Resolve through the live preferences document so user-created and renamed brands never fall
    // back to the immutable registry while they still have a valid configured association.
    let brandName = BrandScopePresentation.displayName(
      for: .brand(summary.brandID),
      preferences: brandPreferencesController.document
    )
    let rating = summary.averageRating.map { String(format: "%.1f stars from %d", $0, summary.ratedCount) }
      ?? "No ratings"
    let sizeText = summary.mostConsumedSizeMillilitres.map { "most common size \($0)ml" }
      ?? "size unavailable"

    return VStack(alignment: .leading, spacing: 8) {
      Text(brandName)
        .font(.subheadline.weight(.bold))
        .foregroundStyle(SippedThemeColor.primaryText)
        .fixedSize(horizontal: false, vertical: true)

      // A single wrapping text keeps long names and large type from squeezing three metrics
      // onto a line whose trailing rating would otherwise be truncated.
      Text("\(summary.drankCount) logged · \(summary.trackedCount) tracked · \(rating)")
        .font(.caption)
        .foregroundStyle(SippedThemeColor.secondaryText)
        .fixedSize(horizontal: false, vertical: true)

      Text("Longest streak \(summary.longestLoggingStreak) days · \(sizeText) · \(summary.missingNutritionOrPriceCount) logs missing nutrition or price")
        .font(.caption)
        .foregroundStyle(SippedThemeColor.secondaryText)
        .fixedSize(horizontal: false, vertical: true)

    }
    .padding(12)
    // Fill the Scoped Overview content width so every brand comparison card has the same
    // enclosing-card width regardless of how short its text happens to be.
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 14))
    .accessibilityElement(children: .combine)
  }
}
