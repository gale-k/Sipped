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
    BrandStatisticsRequestIdentity(
      scope: brandScope,
      timeRange: brandStatisticsTimeRange,
      filter: brandStatisticsFilter,
      recordsRevision: statsDataSignature,
      preferencesRevision: brandStatisticsPreferencesRevision
    )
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
      return
    }
    isLoadingBrandStatistics = true
    brandStatisticsResult = nil
    let request = brandStatisticsRequestIdentity
    // Snapshot every record before crossing the actor boundary. The repository applies scope so an
    // all-enabled result can also include enabled brands that currently have zero records.
    let records = allCans.filter {
      WishlistFeatureVisibility.presents(
        status: $0.status,
        isEnabled: wishlistFeaturesEnabled
      )
    }.map { BrandStatisticsRecordSnapshot(can: $0) }
    let brandRevisions = brandStatisticsBrandRevisions(records: records)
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
    guard request == brandStatisticsRequestIdentity, !Task.isCancelled else { return }
    brandStatisticsResult = result
    isLoadingBrandStatistics = false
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
    let spend = summary.spendSampleCount > 0
      ? String(format: "£%.2f from %d logged", summary.knownSpend, summary.spendSampleCount)
      : "Spend unavailable"
    let sizeText = summary.mostConsumedSizeMillilitres.map { "most common size \($0)ml" }
      ?? "size unavailable"

    return VStack(alignment: .leading, spacing: 8) {
      VStack(alignment: .leading, spacing: 3) {
        Text(brandName)
          .font(.subheadline.weight(.bold))
          .foregroundStyle(SippedThemeColor.primaryText)
          .fixedSize(horizontal: false, vertical: true)
        Text("\(summary.drankCount) logged")
          .font(.caption.weight(.bold))
          .foregroundStyle(SippedThemeColor.accentText)
      }

      Text("\(summary.trackedCount) tracked · \(summary.uniqueConsumedCount) unique consumed · \(summary.loggingDayCount) logging days")
        .font(.caption)
        .foregroundStyle(SippedThemeColor.secondaryText)
        .fixedSize(horizontal: false, vertical: true)

      Text("\(rating) · \(spend)")
        .font(.caption)
        .foregroundStyle(SippedThemeColor.secondaryText)
        .fixedSize(horizontal: false, vertical: true)

      Text("Longest streak \(summary.longestLoggingStreak) days · \(sizeText) · \(summary.missingNutritionOrPriceCount) logs missing nutrition or price")
        .font(.caption)
        .foregroundStyle(SippedThemeColor.secondaryText)
        .fixedSize(horizontal: false, vertical: true)

    }
    .padding(12)
    .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 14))
    .accessibilityElement(children: .combine)
  }
}
