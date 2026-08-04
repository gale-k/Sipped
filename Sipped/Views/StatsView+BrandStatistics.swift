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

  var brandStatisticsRequestIdentity: BrandStatisticsRequestIdentity {
    let recordsRevision = currentStatsSnapshot?.signature ?? 0
    return BrandStatisticsRequestIdentity(
      scope: brandScope,
      timeRange: brandStatisticsTimeRange,
      filter: brandStatisticsFilter,
      recordsRevision: recordsRevision,
      preferencesRevision: brandStatisticsPreferencesRevision
    )
  }

  var readyBrandStatisticsRequestIdentity: BrandStatisticsRequestIdentity? {
    // Scoped Overview must not repeat the source relationship copy while the core Stats snapshot is
    // still pending. Its actor request begins only when that shared value input is available.
    guard currentStatsSnapshot != nil else { return nil }
    return brandStatisticsRequestIdentity
  }

  var brandStatisticsTimeRange: BrandStatisticsTimeRange {
    let components = Calendar.current.dateComponents([.year, .month], from: .now)
    switch brandStatisticsRangeMode {
    case .allTime:
      return .allTime
    case .year:
      return .year(components.year ?? 2026)
    case .month:
      return .month(year: components.year ?? 2026, month: components.month ?? 1)
    case .week:
      let anchor = Calendar.current.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
      return .week(containing: anchor)
    case .custom:
      return .custom(start: brandStatisticsCustomStart, end: brandStatisticsCustomEnd)
    }
  }

  @MainActor
  func updateBrandStatistics() async {
    guard showsBrandStatisticsOverview else {
      // Avoid calculating presentation-only comparison data for individual-brand pages.
      brandStatisticsResult = nil
      isLoadingBrandStatistics = false
      isBrandAnalyticsReady = true
      analyticsCompletionMilliseconds = StatsPerformanceTrace.brandAnalyticsPublished(
        transitionID: transitionID
      )
      return
    }
    guard let snapshot = currentStatsSnapshot,
          let request = readyBrandStatisticsRequestIdentity else {
      isBrandAnalyticsReady = false
      return
    }
    isLoadingBrandStatistics = true
    brandStatisticsResult = nil
    isBrandAnalyticsReady = false
    // Core Stats already copied every scoped relationship into immutable values. Reusing those
    // records removes the previous second global SwiftData traversal on every Stats entry.
    let records = snapshot.brandStatisticsRecords
    let brandRevisions = brandStatisticsBrandRevisions(records: records)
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
      )
    )
    StatsPerformanceTrace.endBrandStatistics(performanceInterval)
    guard request == readyBrandStatisticsRequestIdentity, !Task.isCancelled else { return }
    brandStatisticsResult = result
    isLoadingBrandStatistics = false
    isBrandAnalyticsReady = true
    analyticsCompletionMilliseconds = StatsPerformanceTrace.brandAnalyticsPublished(
      transitionID: transitionID
    )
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

          if result.brandSummaries.count > 1 {
            Divider()
            Text("Brand comparison")
              .font(.headline.weight(.bold))
              .foregroundStyle(SippedThemeColor.primaryText)
          }

          ForEach(result.brandSummaries) { summary in
            brandStatisticsRow(summary)
          }
        }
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
      "\(result.trackedCount) tracked, \(result.drankCount) logged, \(result.favouriteCount) favourites, \(brandStatisticsTimeRange.displayName)"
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

      // Keep the three headline comparison metrics on one compact line beneath the brand name.
      HStack(spacing: 0) {
        Text("\(summary.drankCount) logged")
          .fontWeight(.bold)
          .foregroundStyle(SippedThemeColor.accentText)
        Text(" · \(summary.trackedCount) tracked · \(rating)")
          .foregroundStyle(SippedThemeColor.secondaryText)
      }
      .font(.caption)
      .lineLimit(1)
      .minimumScaleFactor(0.8)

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
