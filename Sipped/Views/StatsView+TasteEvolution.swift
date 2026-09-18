import Charts
import SwiftData
import SwiftUI

extension StatsView {
  var tasteEvolutionEntryCard: some View {
    let analysis = currentStatsSnapshot?.tasteEvolution ?? .empty
    let profile = analysis.profile(for: .allHistory)
    return VStack(alignment: .leading, spacing: 0) {
      NavigationLink {
        // All range profiles come from the same cached immutable Stats snapshot. The destination
        // rebinds live rows only after an explicit exact-record drill-down.
        TasteEvolutionView(
          analysis: analysis,
          cans: currentStatsSnapshot?.filteredCans ?? [],
          brandName: { brandPreferencesController.document.displayName(for: $0) },
          onOpen: openTrackedDrink
        )
      } label: {
        HStack(spacing: 12) {
          // At accessibility sizes, decorative symbols yield their width to the full label.
          if !dynamicTypeSize.isAccessibilitySize {
            Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90")
              .font(.title2.weight(.semibold))
              .foregroundStyle(SippedThemeColor.accentText)
              .frame(width: 40, height: 40)
              .background(SippedThemeColor.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
          }
          VStack(alignment: .leading, spacing: 3) {
            Text("Taste Evolution")
              .font(.subheadline.weight(.bold))
              .foregroundStyle(SippedThemeColor.primaryText)
            Text(tasteEvolutionEntryDescription(profile))
              .font(.caption)
              .foregroundStyle(SippedThemeColor.secondaryText)
              .multilineTextAlignment(.leading)
          }
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .leading)
          if !dynamicTypeSize.isAccessibilitySize {
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
              .font(.caption.weight(.bold))
              .foregroundStyle(SippedThemeColor.accentText)
          }
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("stats.taste-evolution")
      .accessibilityHint("Opens private date-based changes in saved ratings and logged traits.")
    }
    .padding(SippedPrimaryContentLayout.cardPadding)
    .sippedPrimaryCardStyle()
  }

  private func tasteEvolutionEntryDescription(_ profile: TasteEvolutionProfile) -> String {
    if profile.isEligible {
      return String(localized: "Private, on-device periods from \(profile.ratedCount) dated ratings.")
    }
    return String(localized: "Needs 20 dated ratings spanning 6 calendar months; current count is \(profile.ratedCount).")
  }
}

private struct TasteEvolutionSelection: Identifiable {
  let id: String
  let title: String
  let earlierTitle: String
  let earlierIDs: [PersistentIdentifier]
  let recentTitle: String?
  let recentIDs: [PersistentIdentifier]
}

private struct TasteEvolutionView: View {
  let analysis: TasteEvolutionAnalysis
  let cans: [Can]
  let brandName: (BrandID) -> String
  let onOpen: (Can) -> Void
  @Environment(\.calendar) private var calendar
  @State private var selectedRange: TasteEvolutionRange = .allHistory
  @State private var selection: TasteEvolutionSelection?

  private var profile: TasteEvolutionProfile { analysis.profile(for: selectedRange) }
  private var cansByID: [PersistentIdentifier: Can] {
    Dictionary(uniqueKeysWithValues: cans.map { ($0.persistentModelID, $0) })
  }

  var body: some View {
    ScrollView {
      VStack(spacing: SippedPrimaryContentLayout.sectionSpacing) {
        privacyCard
        rangeCard
        eligibilityCard
        if profile.isEligible {
          timelineCard
          changesCard
          equalCountCard
          periodDetailsCard
        } else {
          insufficientCard
        }
      }
      .sippedPrimaryContentLayout(topPadding: 16, bottomPadding: 24)
    }
    .sippedScrollableBottomInset(SippedScrollableChrome.floatingTabBarClearance)
    .navigationTitle("Taste Evolution")
    .sippedInlineNavigationTitle()
    .sippedScreenBackground()
    .sippedThemeResponsive()
    .accessibilityIdentifier("taste-evolution.page")
    .sheet(item: $selection) { selected in
      TasteEvolutionDrinkList(
        title: selected.title,
        earlierTitle: selected.earlierTitle,
        earlierCans: selected.earlierIDs.compactMap { cansByID[$0] },
        recentTitle: selected.recentTitle,
        recentCans: selected.recentIDs.compactMap { cansByID[$0] },
        brandName: brandName
      ) { can in
        selection = nil
        Task { @MainActor in
          await Task.yield()
          onOpen(can)
        }
      }
    }
  }

  private var privacyCard: some View {
    HStack(alignment: .top, spacing: 10) {
      Image(systemName: "lock.shield.fill").foregroundStyle(SippedThemeColor.success)
      VStack(alignment: .leading, spacing: 3) {
        Text("Private and descriptive").font(.subheadline.weight(.bold))
        Text("These period summaries are calculated on device from saved history. They are not stored as a second history, separately synced or backed up, compared with other people, or used to change a rating.")
          .font(.caption)
          .foregroundStyle(SippedThemeColor.secondaryText)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(14)
    .background(SippedThemeColor.success.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
    .accessibilityElement(children: .combine)
  }

  private var rangeCard: some View {
    StatsCard(title: String(localized: "Date range")) {
      Picker("Visible history", selection: $selectedRange) {
        ForEach(TasteEvolutionRange.allCases, id: \.self) { range in
          Text(range.title).tag(range)
        }
      }
      .pickerStyle(.menu)
      .accessibilityIdentifier("taste-evolution.range")
      Text("Periods use the current calendar and time zone. Changing time zone later can move a drink across a local-day or period boundary; the saved finished date is not changed.")
        .font(.caption)
        .foregroundStyle(SippedThemeColor.secondaryText)
    }
  }

  private var eligibilityCard: some View {
    StatsCard(title: String(localized: "Dated rating history")) {
      VStack(alignment: .leading, spacing: 8) {
        Text("\(profile.ratedCount) rated drinks across \(profile.spanMonths) calendar months.")
          .font(.headline)
        if let first = profile.earliestDate, let last = profile.latestDate {
          Text("\(first.formatted(date: .abbreviated, time: .omitted)) to \(last.formatted(date: .abbreviated, time: .omitted)).")
        }
        Text("The adaptive timeline uses \(granularityName(profile.granularity)) periods for this range.")
          .font(.caption)
          .foregroundStyle(SippedThemeColor.secondaryText)
      }
      .accessibilityElement(children: .combine)
    }
  }

  private var timelineCard: some View {
    StatsCard(title: String(localized: "Rating timeline")) {
      VStack(alignment: .leading, spacing: 12) {
        Chart(profile.periods.filter(\.isComparable)) { period in
          if let mean = period.meanRating {
            LineMark(x: .value("Period", period.startDate), y: .value("Mean rating", mean))
              .foregroundStyle(SippedThemeColor.rating)
            PointMark(x: .value("Period", period.startDate), y: .value("Mean rating", mean))
              .foregroundStyle(SippedThemeColor.rating)
              .accessibilityLabel(periodLabel(period))
              .accessibilityValue("Mean \(stars(mean)) from \(period.ratedCount) ratings")
          }
        }
        .chartYScale(domain: 0...5)
        .frame(height: 180)
        Text("Only periods with at least 5 ratings are plotted. Empty and sparse periods remain listed below and are never drawn as zero-valued evidence.")
          .font(.caption)
          .foregroundStyle(SippedThemeColor.secondaryText)
      }
    }
  }

  @ViewBuilder
  private var changesCard: some View {
    if profile.changes.isEmpty {
      StatsCard(title: String(localized: "What changed?")) {
        Text("No period-to-period change meets the documented thresholds in this range. That is an unavailable highlight, not evidence that nothing changed.")
          .foregroundStyle(SippedThemeColor.secondaryText)
      }
    } else {
      StatsCard(title: String(localized: "What changed?")) {
        VStack(spacing: 12) {
          ForEach(profile.changes.prefix(8)) { change in
            Button {
              selection = TasteEvolutionSelection(
                id: change.id,
                title: change.label,
                earlierTitle: "Earlier",
                earlierIDs: change.earlierRecordIDs,
                recentTitle: "Recent",
                recentIDs: change.recentRecordIDs
              )
            } label: {
              HStack(alignment: .top, spacing: 10) {
                Image(systemName: change.difference >= 0 ? "arrow.up.right" : "arrow.down.right")
                  .foregroundStyle(SippedThemeColor.accentText)
                VStack(alignment: .leading, spacing: 3) {
                  Text(changeTitle(change)).font(.subheadline.weight(.bold))
                  if let owner = change.ownerBrandName { Text(owner).font(.caption) }
                  Text(changeValues(change))
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption)
              }
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("taste-evolution.change.\(change.id)")
            .accessibilityHint("Opens the exact earlier and recent records.")
          }
          Text("Rating changes describe how the same trait was rated. Composition changes describe how often it appeared. Neither claims that an underlying preference caused the difference.")
            .font(.caption)
            .foregroundStyle(SippedThemeColor.secondaryText)
        }
      }
    }
  }

  private var equalCountCard: some View {
    StatsCard(title: String(localized: "Earlier versus recent")) {
      if let shift = profile.equalCountShift {
        VStack(alignment: .leading, spacing: 10) {
          Text(equalCountDescription(shift)).font(.headline)
          Button("Earlier: \(stars(shift.earlyAverage)) average · n = \(shift.cohortSize)") {
            selectCohorts(shift)
          }
          .accessibilityIdentifier("taste-evolution.cohorts")
          Button("Recent: \(stars(shift.recentAverage)) average · n = \(shift.cohortSize)") {
            selectCohorts(shift)
          }
          Text("These are the same equal-count cohorts and 0.5-star threshold used by Rating Calibration, so logging frequency cannot make one side larger.")
            .font(.caption)
            .foregroundStyle(SippedThemeColor.secondaryText)
        }
      } else {
        Text("Unavailable — this range needs at least 5 early and 5 recent dated ratings.")
          .foregroundStyle(SippedThemeColor.secondaryText)
      }
    }
  }

  private var periodDetailsCard: some View {
    StatsCard(title: String(localized: "Period details")) {
      VStack(spacing: 10) {
        ForEach(profile.periods) { period in
          Button {
            guard !period.recordIDs.isEmpty else { return }
            selection = TasteEvolutionSelection(
              id: "period-\(period.startDate.timeIntervalSinceReferenceDate)",
              title: periodLabel(period),
              earlierTitle: periodLabel(period),
              earlierIDs: period.recordIDs,
              recentTitle: nil,
              recentIDs: []
            )
          } label: {
            VStack(alignment: .leading, spacing: 4) {
              HStack {
                Text(periodLabel(period)).font(.subheadline.weight(.bold))
                Spacer()
                Image(systemName: period.recordIDs.isEmpty ? "minus" : "chevron.right").font(.caption)
              }
              Text(periodSummary(period))
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
              if period.isComparable {
                Text(distributionSummary(period))
                  .font(.caption)
                  .foregroundStyle(SippedThemeColor.secondaryText)
                if !period.traits.isEmpty {
                  Text("Most logged: \(traitSummary(period)); Favourite \(rate(period.favouriteRate)); Buy Again Yes \(rate(period.buyAgainYesRate)) from \(period.buyAgainAnsweredCount) answers.")
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                }
              }
            }
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .disabled(period.recordIDs.isEmpty)
          .accessibilityIdentifier("taste-evolution.period.\(period.startDate.timeIntervalSinceReferenceDate)")
        }
      }
    }
  }

  private var insufficientCard: some View {
    ContentUnavailableView(
      "More dated history needed",
      systemImage: "calendar.badge.clock",
      description: Text("Taste Evolution needs 20 finished drinks with a Main Rating spanning 6 calendar months in this range. It currently has \(profile.ratedCount) across \(profile.spanMonths) months; existing values do not need to be changed.")
    )
    .padding(20)
    .sippedPrimaryCardStyle()
    .accessibilityIdentifier("taste-evolution.insufficient")
  }

  private func selectCohorts(_ shift: RatingCalibrationTimeShift) {
    selection = TasteEvolutionSelection(
      id: "equal-count",
      title: "Earlier versus recent",
      earlierTitle: "Earlier cohort",
      earlierIDs: shift.earlyRecordIDs,
      recentTitle: "Recent cohort",
      recentIDs: shift.recentRecordIDs
    )
  }

  private func periodLabel(_ period: TasteEvolutionPeriod) -> String {
    switch profile.granularity {
    case .month:
      return period.startDate.formatted(.dateTime.month(.abbreviated).year())
    case .quarter:
      let month = calendar.component(.month, from: period.startDate)
      let year = calendar.component(.year, from: period.startDate)
      return String(localized: "Q\(((month - 1) / 3) + 1) \(year)")
    case .year:
      return period.startDate.formatted(.dateTime.year())
    }
  }

  private func periodSummary(_ period: TasteEvolutionPeriod) -> String {
    guard period.isComparable, let mean = period.meanRating, let median = period.medianRating else {
      return String(localized: "Unavailable — \(period.ratedCount) rated and \(period.drankCount) logged; 5 ratings required.")
    }
    return String(localized: "Mean \(stars(mean)); median \(stars(median)); \(period.ratedCount) rated and \(period.drankCount) logged.")
  }

  private func changeTitle(_ change: TasteEvolutionChange) -> String {
    let direction = change.difference >= 0 ? String(localized: "higher recently") : String(localized: "lower recently")
    if change.kind == .composition {
      let frequency = change.difference >= 0 ? String(localized: "logged more recently") : String(localized: "logged less recently")
      return "\(change.label): \(frequency)"
    }
    return "\(change.label): \(direction)"
  }

  private func distributionSummary(_ period: TasteEvolutionPeriod) -> String {
    let buckets = period.distribution.filter { $0.count > 0 }.map {
      "\(stars($0.rating)): \($0.count)"
    }.joined(separator: ", ")
    return String(localized: "Rating distribution — \(buckets).")
  }

  private func traitSummary(_ period: TasteEvolutionPeriod) -> String {
    period.traits.prefix(3).map { trait in
      let owner = trait.ownerBrandName.map { " (\($0))" } ?? ""
      return "\(trait.label)\(owner) \(trait.count)"
    }.joined(separator: ", ")
  }

  private func changeValues(_ change: TasteEvolutionChange) -> String {
    if change.kind == .composition {
      return String(localized: "Earlier \(change.earlierValue.formatted(.percent.precision(.fractionLength(0)))) (n = \(change.earlierCount)); recent \(change.recentValue.formatted(.percent.precision(.fractionLength(0)))) (n = \(change.recentCount)). Composition, not rating.")
    }
    return String(localized: "Earlier \(stars(change.earlierValue)) (n = \(change.earlierCount)); recent \(stars(change.recentValue)) (n = \(change.recentCount)). Rating, not frequency.")
  }

  private func equalCountDescription(_ shift: RatingCalibrationTimeShift) -> String {
    switch shift.direction {
    case .higher: String(localized: "Recent ratings averaged \(stars(abs(shift.difference))) stars higher.")
    case .lower: String(localized: "Recent ratings averaged \(stars(abs(shift.difference))) stars lower.")
    case .stable: String(localized: "The cohort averages are within the fixed 0.5-star shift threshold.")
    }
  }

  private func granularityName(_ granularity: TasteEvolutionGranularity) -> String {
    switch granularity {
    case .month: String(localized: "monthly")
    case .quarter: String(localized: "quarterly")
    case .year: String(localized: "yearly")
    }
  }

  private func stars(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(1)))
  }

  private func rate(_ value: Double?) -> String {
    value?.formatted(.percent.precision(.fractionLength(0))) ?? String(localized: "unavailable")
  }
}

private struct TasteEvolutionDrinkList: View {
  let title: String
  let earlierTitle: String
  let earlierCans: [Can]
  let recentTitle: String?
  let recentCans: [Can]
  let brandName: (BrandID) -> String
  let onOpen: (Can) -> Void
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      List {
        Section(earlierTitle) { rows(earlierCans) }
        if let recentTitle { Section(recentTitle) { rows(recentCans) } }
      }
      .navigationTitle(title)
      .sippedInlineNavigationTitle()
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
    }
    .presentationDetents([.medium, .large])
  }

  @ViewBuilder
  private func rows(_ cans: [Can]) -> some View {
    ForEach(cans, id: \.persistentModelID) { can in
      Button {
        dismiss()
        onOpen(can)
      } label: {
        VStack(alignment: .leading, spacing: 3) {
          Text(can.name).foregroundStyle(SippedThemeColor.primaryText)
          Text("\(brandName(can.resolvedBrandID)) · \(can.rating.formatted(.number.precision(.fractionLength(1)))) stars")
            .font(.caption)
            .foregroundStyle(SippedThemeColor.secondaryText)
        }
      }
    }
  }
}
