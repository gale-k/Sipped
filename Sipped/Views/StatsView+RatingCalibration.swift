import SwiftData
import SwiftUI

extension StatsView {
  var ratingCalibrationEntryCard: some View {
    let profile = currentStatsSnapshot?.ratingCalibration ?? .empty
    return VStack(alignment: .leading, spacing: 0) {
      NavigationLink {
        // The child receives the cached immutable analysis plus scoped live rows only for exact
        // navigation. It never recalculates or observes broad SwiftData changes during layout.
        RatingCalibrationView(
          profile: profile,
          cans: currentStatsSnapshot?.filteredCans ?? [],
          brandName: { brandID in
            brandPreferencesController.document.displayName(for: brandID)
          },
          onOpen: openTrackedDrink
        )
      } label: {
        HStack(spacing: 12) {
          // At accessibility sizes, decorative symbols yield their width to the full label.
          if !dynamicTypeSize.isAccessibilitySize {
            Image(systemName: "slider.horizontal.3")
              .font(.title2.weight(.semibold))
              .foregroundStyle(SippedThemeColor.accentText)
              .frame(width: 40, height: 40)
              .background(SippedThemeColor.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
          }
          VStack(alignment: .leading, spacing: 3) {
            Text("Rating Calibration")
              .font(.subheadline.weight(.bold))
              .foregroundStyle(SippedThemeColor.primaryText)
            Text(calibrationEntryDescription(profile))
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
      .accessibilityIdentifier("stats.rating-calibration")
      .accessibilityHint("Opens a private description of how you use the main rating scale.")
    }
    .padding(SippedPrimaryContentLayout.cardPadding)
    .sippedPrimaryCardStyle()
  }

  private func calibrationEntryDescription(_ profile: RatingCalibrationProfile) -> String {
    if profile.isEligible {
      return String(localized: "Private, on-device calibration from \(profile.ratedCount) rated drinks.")
    }
    let remaining = max(RatingCalibrationProfile.minimumRatedCount - profile.ratedCount, 0)
    return String(localized: "\(remaining) more finished ratings are needed for the full summary.")
  }
}

private struct RatingCalibrationSelection: Identifiable {
  let id: String
  let title: String
  let recordIDs: [PersistentIdentifier]
}

private struct RatingCalibrationView: View {
  let profile: RatingCalibrationProfile
  let cans: [Can]
  let brandName: (BrandID) -> String
  let onOpen: (Can) -> Void
  @State private var selection: RatingCalibrationSelection?

  private var cansByID: [PersistentIdentifier: Can] {
    Dictionary(uniqueKeysWithValues: cans.map { ($0.persistentModelID, $0) })
  }

  var body: some View {
    ScrollView {
      VStack(spacing: SippedPrimaryContentLayout.sectionSpacing) {
        privacyCard
        coverageCard
        if profile.isEligible, let summary = profile.summary {
          typicalRatingCard(summary)
          distributionCard(summary)
          scaleUsageCard(summary)
          timeShiftCard
          intentCard
        } else {
          insufficientCard
        }
      }
      .sippedPrimaryContentLayout(topPadding: 16, bottomPadding: 24)
    }
    .sippedScrollableBottomInset(SippedScrollableChrome.floatingTabBarClearance)
    .navigationTitle("Rating Calibration")
    .sippedInlineNavigationTitle()
    .sippedScreenBackground()
    .sippedThemeResponsive()
    .accessibilityIdentifier("rating-calibration.page")
    .sheet(item: $selection) { selected in
      RatingCalibrationDrinkList(
        title: selected.title,
        cans: selected.recordIDs.compactMap { cansByID[$0] },
        brandName: brandName
      ) { can in
        // Dismiss before pushing on the parent Stats stack so compact presentation cannot swallow
        // the exact-record route transition.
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
        Text("Calibration is calculated on this device from your saved Main Ratings. The derived summary is not stored, separately synced or backed up, compared with other people, or used to rewrite a rating.")
          .font(.caption)
          .foregroundStyle(SippedThemeColor.secondaryText)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(14)
    .background(SippedThemeColor.success.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
    .accessibilityElement(children: .combine)
  }

  private var coverageCard: some View {
    StatsCard(title: String(localized: "Rated coverage")) {
      VStack(alignment: .leading, spacing: 10) {
        Text("\(profile.ratedCount) of \(profile.drankCount) finished drinks have a Main Rating (\(profile.ratedCoverage.formatted(.percent.precision(.fractionLength(0))))).")
          .font(.headline)
        ProgressView(value: profile.ratedCoverage)
          .tint(SippedThemeColor.accent)
          .accessibilityLabel("Rated coverage")
          .accessibilityValue(profile.ratedCoverage.formatted(.percent.precision(.fractionLength(0))))
        Text("\(profile.unratedCount) finished drinks are unrated. This is context, not a prompt to rate them.")
          .font(.caption)
          .foregroundStyle(SippedThemeColor.secondaryText)
      }
    }
  }

  private func typicalRatingCard(_ summary: RatingCalibrationSummary) -> some View {
    StatsCard(title: String(localized: "Your typical rating")) {
      VStack(alignment: .leading, spacing: 10) {
        Text("Your median is \(stars(summary.median)); your mean is \(stars(summary.mean)) across \(profile.ratedCount) ratings.")
          .font(.headline)
        if let description = profile.typicalRangeDescription { Text(description) }
        Text("Range: \(stars(summary.minimum))–\(stars(summary.maximum)). IQR: \(stars(summary.interquartileRange)); standard deviation: \(stars(summary.standardDeviation)).")
        Text(concentrationDescription(summary))
          .font(.caption)
          .foregroundStyle(SippedThemeColor.secondaryText)
        Text("Mode: \(summary.modes.map(stars).joined(separator: ", ")). Multiple values are shown when tied.")
          .font(.caption)
          .foregroundStyle(SippedThemeColor.secondaryText)
      }
      .accessibilityElement(children: .combine)
    }
  }

  private func distributionCard(_ summary: RatingCalibrationSummary) -> some View {
    StatsCard(title: String(localized: "Rating distribution")) {
      VStack(spacing: 8) {
        ForEach(profile.buckets) { bucket in
          Button {
            guard bucket.count > 0 else { return }
            selection = RatingCalibrationSelection(
              id: "bucket-\(bucket.rating)",
              title: String(localized: "\(stars(bucket.rating)) ratings"),
              recordIDs: bucket.recordIDs
            )
          } label: {
            HStack(spacing: 10) {
              Text(stars(bucket.rating)).font(.subheadline.weight(.semibold)).frame(width: 42, alignment: .leading)
              GeometryReader { proxy in
                ZStack(alignment: .leading) {
                  Capsule().fill(SippedThemeColor.surfaceStroke.opacity(0.45))
                  Capsule().fill(SippedThemeColor.rating)
                    .frame(width: proxy.size.width * bucket.proportion)
                }
              }
              .frame(height: 10)
              Text("\(bucket.count) · \(bucket.proportion.formatted(.percent.precision(.fractionLength(0))))")
                .font(.caption.monospacedDigit())
                .frame(minWidth: 64, alignment: .trailing)
            }
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .disabled(bucket.count == 0)
          .accessibilityIdentifier("rating-calibration.bucket.\(bucket.rating)")
          .accessibilityLabel("\(stars(bucket.rating)), \(bucket.count) ratings, \(bucket.proportion.formatted(.percent.precision(.fractionLength(0))))")
          .accessibilityHint(bucket.count == 0 ? "No contributing records" : "Opens the exact contributing records")
        }
        Text("At or below 3 stars: \(summary.atOrBelowThreeProportion.formatted(.percent.precision(.fractionLength(0)))); at or below 4: \(summary.atOrBelowFourProportion.formatted(.percent.precision(.fractionLength(0)))); at or below 5: \(summary.atOrBelowFiveProportion.formatted(.percent.precision(.fractionLength(0)))).")
          .font(.caption)
          .foregroundStyle(SippedThemeColor.secondaryText)
      }
    }
  }

  private func scaleUsageCard(_ summary: RatingCalibrationSummary) -> some View {
    StatsCard(title: String(localized: "How you use the scale")) {
      VStack(alignment: .leading, spacing: 8) {
        Text("Whole-star values: \(summary.integerCount) of \(profile.ratedCount).")
        Text("Half-star values: \(summary.halfStarCount) of \(profile.ratedCount).")
        if summary.otherPrecisionCount > 0 {
          Text("Other precision: \(summary.otherPrecisionCount) of \(profile.ratedCount).")
        }
        Text("These counts describe saved values; they do not recommend using more or fewer points on the scale.")
          .font(.caption)
          .foregroundStyle(SippedThemeColor.secondaryText)
      }
      .accessibilityElement(children: .combine)
    }
  }

  private var timeShiftCard: some View {
    StatsCard(title: String(localized: "How your scale has shifted")) {
      if let shift = profile.timeShift {
        VStack(alignment: .leading, spacing: 10) {
          Text(shiftDescription(shift)).font(.headline)
          cohortButton(title: "Early cohort", average: shift.earlyAverage, ids: shift.earlyRecordIDs)
          cohortButton(title: "Recent cohort", average: shift.recentAverage, ids: shift.recentRecordIDs)
          Text("The cohorts contain \(shift.cohortSize) dated ratings each, so logging frequency does not determine their size. A shift requires at least 0.5 stars.")
            .font(.caption)
            .foregroundStyle(SippedThemeColor.secondaryText)
          if let adjusted = shift.mixAdjustedDifference {
            Text("Across \(shift.comparableBrandCount) brands represented at least twice in both cohorts, the equal-brand difference is \(signedStars(adjusted)). This helps separate score movement from a changing brand mix.")
              .font(.caption)
              .foregroundStyle(SippedThemeColor.secondaryText)
          }
        }
      } else {
        Text("Unavailable — this comparison needs at least 5 early and 5 recent rated drinks with a finished date.")
          .foregroundStyle(SippedThemeColor.secondaryText)
      }
    }
  }

  private var intentCard: some View {
    StatsCard(title: String(localized: "Rating versus intent")) {
      VStack(alignment: .leading, spacing: 10) {
        Text("Buy Again and Favourite stay separate from Main Rating. A difference can be interesting without making either value wrong.")
          .font(.caption)
          .foregroundStyle(SippedThemeColor.secondaryText)
        ForEach(profile.intentGroups) { group in
          Button {
            guard !group.recordIDs.isEmpty else { return }
            selection = RatingCalibrationSelection(
              id: group.kind.rawValue,
              title: group.kind.title,
              recordIDs: group.recordIDs
            )
          } label: {
            HStack {
              VStack(alignment: .leading, spacing: 2) {
                Text(group.kind.title).font(.subheadline.weight(.semibold))
                if let average = group.averageRating, let median = group.medianRating {
                  Text("Mean \(stars(average)) · median \(stars(median)) · n = \(group.sampleCount)")
                } else {
                  Text("Unavailable — n = \(group.sampleCount); 5 required")
                }
              }
              .font(.caption)
              Spacer()
              if !group.recordIDs.isEmpty { Image(systemName: "chevron.right").font(.caption) }
            }
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .disabled(group.recordIDs.isEmpty)
          .accessibilityIdentifier("rating-calibration.intent.\(group.kind.rawValue)")
          .accessibilityHint(group.recordIDs.isEmpty ? "No contributing records" : "Opens the exact contributing records")
        }
      }
    }
  }

  private var insufficientCard: some View {
    let remaining = max(RatingCalibrationProfile.minimumRatedCount - profile.ratedCount, 0)
    return ContentUnavailableView(
      "More rating history needed",
      systemImage: "chart.bar.doc.horizontal",
      description: Text("The full calibration view needs 10 finished drinks with a Main Rating. \(remaining) more are needed; existing ratings are never changed or judged.")
    )
    .padding(20)
    .sippedPrimaryCardStyle()
    .accessibilityIdentifier("rating-calibration.insufficient")
  }

  private func cohortButton(
    title: String,
    average: Double,
    ids: [PersistentIdentifier]
  ) -> some View {
    Button {
      selection = RatingCalibrationSelection(id: title, title: title, recordIDs: ids)
    } label: {
      HStack {
        Text(title).font(.subheadline.weight(.semibold))
        Spacer()
        Text("\(stars(average)) average · n = \(ids.count)")
        Image(systemName: "chevron.right").font(.caption)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("rating-calibration.cohort.\(title.lowercased().replacingOccurrences(of: " ", with: "-"))")
  }

  private func stars(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(1)))
  }

  private func signedStars(_ value: Double) -> String {
    let formatted = stars(abs(value))
    return value >= 0 ? "+\(formatted) stars" : "−\(formatted) stars"
  }

  private func concentrationDescription(_ summary: RatingCalibrationSummary) -> String {
    switch summary.concentration {
    case .concentrated:
      return String(localized: "The middle 50% spans 0.5 stars or less, so this distribution is concentrated.")
    case .broad:
      return String(localized: "The middle 50% spans at least 1.5 stars, so this distribution is broad.")
    case .mixed:
      return String(localized: "The middle 50% spans between the documented concentrated and broad thresholds.")
    }
  }

  private func shiftDescription(_ shift: RatingCalibrationTimeShift) -> String {
    switch shift.direction {
    case .higher:
      String(localized: "Your recent cohort averages \(signedStars(shift.difference)) versus the early cohort (n = \(shift.cohortSize) each).")
    case .lower:
      String(localized: "Your recent cohort averages \(signedStars(shift.difference)) versus the early cohort (n = \(shift.cohortSize) each).")
    case .stable:
      String(localized: "Your early and recent cohort averages are within 0.5 stars (n = \(shift.cohortSize) each).")
    }
  }
}

private struct RatingCalibrationDrinkList: View {
  let title: String
  let cans: [Can]
  let brandName: (BrandID) -> String
  let onOpen: (Can) -> Void
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      List(cans, id: \.persistentModelID) { can in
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
      .navigationTitle(title)
      .sippedInlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
      }
    }
    .presentationDetents([.medium, .large])
  }
}
