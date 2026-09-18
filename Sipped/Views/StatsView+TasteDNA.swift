import SwiftUI

extension StatsView {
  var tasteDNAEntryCard: some View {
    let profile = currentStatsSnapshot?.tasteDNA ?? .empty
    return VStack(alignment: .leading, spacing: 0) {
      NavigationLink {
        // The destination receives only the immutable result. It does not observe SwiftData or
        // repeat analysis when cards appear, scroll, or change accessibility layout.
        TasteDNAView(profile: profile)
      } label: {
        HStack(spacing: 12) {
          // At accessibility sizes, decorative symbols yield their width to the full label.
          if !dynamicTypeSize.isAccessibilitySize {
            Image(systemName: "waveform.path.ecg.rectangle")
              .font(.title2.weight(.semibold))
              .foregroundStyle(SippedThemeColor.accentText)
              .frame(width: 40, height: 40)
              .background(SippedThemeColor.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
          }

          VStack(alignment: .leading, spacing: 3) {
            Text("Taste DNA")
              .font(.subheadline.weight(.bold))
              .foregroundStyle(SippedThemeColor.primaryText)
            Text(tasteDNAEntryDescription(profile))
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
      .accessibilityIdentifier("stats.taste-dna")
      .accessibilityHint("Opens a private profile calculated from your main ratings.")
    }
    .padding(SippedPrimaryContentLayout.cardPadding)
    .sippedPrimaryCardStyle()
  }

  private func tasteDNAEntryDescription(_ profile: TasteDNAProfile) -> String {
    if profile.isEligible {
      return String(localized: "Private, on-device associations from \(profile.eligibleRatingCount) rated drinks.")
    }
    let remaining = max(TasteDNAProfile.minimumEligibleRatings - profile.eligibleRatingCount, 0)
    if remaining == 1 {
      return String(localized: "Rate 1 more finished drink to reveal associations.")
    }
    return String(localized: "Rate \(remaining) more finished drinks to reveal associations.")
  }
}

private struct TasteDNAView: View {
  let profile: TasteDNAProfile

  private var positiveSignals: [TasteDNASignal] {
    Array(profile.signals.filter(\.isPositive).prefix(3))
  }

  private var negativeSignals: [TasteDNASignal] {
    Array(profile.signals.filter { !$0.isPositive }.prefix(3))
  }

  var body: some View {
    ScrollView {
      VStack(spacing: SippedPrimaryContentLayout.sectionSpacing) {
        privacyCard
        summaryCard

        if profile.isEligible {
          strongestSignalsCard
          dimensionsCard
          ForEach(TasteDNASectionKind.allCases, id: \.self) { section in
            let signals = profile.signals(in: section)
            if !signals.isEmpty {
              signalSection(title: section.title, signals: signals)
            }
          }
          if profile.signals.isEmpty {
            neutralState
          }
        } else {
          insufficientState
        }
      }
      .sippedPrimaryContentLayout(topPadding: 16, bottomPadding: 24)
    }
    .sippedScrollableBottomInset(SippedScrollableChrome.floatingTabBarClearance)
    .navigationTitle("Taste DNA")
    .sippedInlineNavigationTitle()
    .sippedScreenBackground()
    .sippedThemeResponsive()
    .accessibilityIdentifier("taste-dna.page")
  }

  private var privacyCard: some View {
    HStack(alignment: .top, spacing: 10) {
      Image(systemName: "lock.shield.fill")
        .foregroundStyle(SippedThemeColor.success)
      VStack(alignment: .leading, spacing: 3) {
        Text("Private and on device")
          .font(.subheadline.weight(.bold))
        Text("This profile is calculated from your saved ratings. It is not uploaded, synced, backed up or compared with anyone else.")
          .font(.caption)
          .foregroundStyle(SippedThemeColor.secondaryText)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(14)
    .background(SippedThemeColor.success.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
    .accessibilityElement(children: .combine)
  }

  private var summaryCard: some View {
    StatsCard(title: String(localized: "Your rating history")) {
      VStack(alignment: .leading, spacing: 12) {
        HStack(alignment: .firstTextBaseline) {
          VStack(alignment: .leading, spacing: 2) {
            Text("\(profile.eligibleRatingCount)")
              .font(.title.bold())
            Text("eligible ratings")
              .font(.caption)
              .foregroundStyle(SippedThemeColor.secondaryText)
          }
          Spacer()
          if let average = profile.averageRating {
            VStack(alignment: .trailing, spacing: 2) {
              Text(average.formatted(.number.precision(.fractionLength(2))))
                .font(.title.bold())
              Text("average rating")
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
            }
          }
        }

        if !profile.ratingDistribution.isEmpty {
          TasteDNADistributionRow(buckets: profile.ratingDistribution)
        }
      }
    }
  }

  @ViewBuilder
  private var strongestSignalsCard: some View {
    if !positiveSignals.isEmpty || !negativeSignals.isEmpty {
      StatsCard(title: String(localized: "Strongest signals")) {
        VStack(alignment: .leading, spacing: 12) {
          if !positiveSignals.isEmpty {
            signalGroup(
              title: String(localized: "Rated higher with"),
              symbol: "arrow.up.right",
              signals: positiveSignals
            )
          }
          if !negativeSignals.isEmpty {
            signalGroup(
              title: String(localized: "Rated lower with"),
              symbol: "arrow.down.right",
              signals: negativeSignals
            )
          }
          associationDisclaimer
        }
      }
    }
  }

  @ViewBuilder
  private var dimensionsCard: some View {
    if !profile.dimensions.isEmpty {
      StatsCard(title: String(localized: "Rating dimensions")) {
        VStack(spacing: 9) {
          ForEach(profile.dimensions) { dimension in
            HStack {
              Text(dimension.label)
                .font(.subheadline.weight(.semibold))
              Spacer()
              Text("\(dimension.average.formatted(.number.precision(.fractionLength(1)))) from \(dimension.sampleCount)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(SippedThemeColor.secondaryText)
            }
            .accessibilityElement(children: .combine)
          }
        }
      }
    }
  }

  private func signalSection(title: String, signals: [TasteDNASignal]) -> some View {
    StatsCard(title: title) {
      VStack(spacing: 10) {
        ForEach(signals) { signal in
          TasteDNASignalCard(signal: signal)
        }
        associationDisclaimer
      }
    }
  }

  private func signalGroup(title: String, symbol: String, signals: [TasteDNASignal]) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Label(title, systemImage: symbol)
        .font(.subheadline.weight(.bold))
        .foregroundStyle(SippedThemeColor.accentText)
      ForEach(signals) { signal in
        TasteDNASignalCard(signal: signal)
      }
    }
  }

  private var associationDisclaimer: some View {
    Text("These are associations in your saved history, not causes or predictions.")
      .font(.caption)
      .foregroundStyle(SippedThemeColor.secondaryText)
  }

  private var insufficientState: some View {
    let remaining = max(TasteDNAProfile.minimumEligibleRatings - profile.eligibleRatingCount, 0)
    return ContentUnavailableView(
      "Keep rating your drinks",
      systemImage: "star.bubble",
      description: Text("Taste DNA needs 10 finished drinks with a Main Rating. Rate \(remaining) more, including drinks already in your history, to get started.")
    )
    .padding(20)
    .sippedPrimaryCardStyle()
    .accessibilityIdentifier("taste-dna.insufficient")
  }

  private var neutralState: some View {
    ContentUnavailableView(
      "No strong associations yet",
      systemImage: "equal.circle",
      description: Text("Your eligible ratings are currently too similar. Signals appear only with at least 3 examples and a 0.25-star difference from your scoped average.")
    )
    .padding(20)
    .sippedPrimaryCardStyle()
  }
}

private struct TasteDNASignalCard: View {
  let signal: TasteDNASignal

  private var signedDifference: String {
    let value = signal.difference.formatted(.number.precision(.fractionLength(2)))
    return signal.difference > 0 ? "+\(value)" : value
  }

  private var accessibleDifference: String {
    abs(signal.difference).formatted(.number.precision(.fractionLength(2)))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .firstTextBaseline) {
        VStack(alignment: .leading, spacing: 2) {
          Text(signal.label)
            .font(.subheadline.weight(.bold))
            .fixedSize(horizontal: false, vertical: true)
          if let owner = signal.ownerBrandName {
            Text(owner)
              .font(.caption)
              .foregroundStyle(SippedThemeColor.secondaryText)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        Spacer(minLength: 8)
        Label(signedDifference, systemImage: signal.isPositive ? "arrow.up" : "arrow.down")
          .font(.caption.weight(.bold))
          .foregroundStyle(signal.isPositive ? SippedThemeColor.success : SippedThemeColor.danger)
          // VoiceOver receives the direction and baseline relationship instead of an ambiguous
          // signed number or the SF Symbol's standalone "Up"/"Down" name.
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(
            signal.isPositive
              ? String(localized: "Rated \(accessibleDifference) stars above the scoped average")
              : String(localized: "Rated \(accessibleDifference) stars below the scoped average")
          )
      }

      Text("\(signal.averageRating.formatted(.number.precision(.fractionLength(2)))) average from \(signal.sampleCount) ratings")
        .font(.caption)
        .foregroundStyle(SippedThemeColor.secondaryText)

      DisclosureGroup("Why am I seeing this?") {
        VStack(alignment: .leading, spacing: 5) {
          Text("Scoped baseline: \(signal.baselineRating.formatted(.number.precision(.fractionLength(2)))) stars. This group differs by \(signedDifference) stars.")
          Text("Favourite: \(signal.favouriteCount) of \(signal.sampleCount) (\(signal.favouriteRate.formatted(.percent.precision(.fractionLength(0)))))")
          if let buyAgainRate = signal.buyAgainRate {
            Text("Would buy again: \(signal.buyAgainYesCount) of \(signal.buyAgainAnsweredCount) answered (\(buyAgainRate.formatted(.percent.precision(.fractionLength(0)))))")
          }
          if !signal.provenance.isEmpty {
            Text("Values used: \(provenanceDescription)")
          }
          Text("Included only finished drinks with a Main Rating. This signal needs at least 3 examples and a 0.25-star difference.")
        }
        .font(.caption)
        .foregroundStyle(SippedThemeColor.secondaryText)
        .padding(.top, 4)
      }
      .font(.caption.weight(.semibold))
      // Primary text keeps the disclosure legible on every elevated-card/theme combination;
      // direction remains encoded separately by its labelled arrow and signed value.
      .foregroundStyle(SippedThemeColor.primaryText)
      .tint(SippedThemeColor.primaryText)
    }
    .padding(12)
    .background(SippedThemeColor.elevatedCard.opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
    .overlay(RoundedRectangle(cornerRadius: 12).stroke(SippedThemeColor.surfaceStroke, lineWidth: 1))
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("taste-dna.signal.\(signal.id)")
  }

  private var provenanceDescription: String {
    signal.provenance
      .map { "\($0.count) \($0.source.explanation)" }
      .joined(separator: ", ")
  }
}

private struct TasteDNADistributionRow: View {
  let buckets: [TasteDNARatingBucket]

  var body: some View {
    let maximum = max(buckets.map(\.count).max() ?? 1, 1)
    HStack(alignment: .bottom, spacing: 4) {
      ForEach(buckets) { bucket in
        VStack(spacing: 3) {
          RoundedRectangle(cornerRadius: 3)
            .fill(SippedThemeColor.rating)
            .frame(height: max(3, 34 * Double(bucket.count) / Double(maximum)))
          Text(bucket.rating.formatted(.number.precision(.fractionLength(1))))
            // Caption 2 preserves the compact distribution while scaling with Dynamic Type.
            .font(.caption2.weight(.semibold))
            .foregroundStyle(SippedThemeColor.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(bucket.rating.formatted(.number.precision(.fractionLength(1)))) stars, \(bucket.count) ratings")
      }
    }
    .frame(height: 52, alignment: .bottom)
  }
}
