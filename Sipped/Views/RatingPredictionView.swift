import SwiftUI

// This card owns only a cancellable calculation result. It never writes the candidate or the
// user's history, which keeps a prediction visually and behaviourally separate from a real rating.
struct RatingPredictionView: View {
  private struct Request: Hashable {
    let candidate: RatingPredictionCandidate
    let records: [RatingPredictionRecord]
  }

  let candidate: RatingPredictionCandidate
  let records: [RatingPredictionRecord]
  let openContributor: ((RatingPrediction.Contributor) -> Void)?
  @State private var outcome: RatingPredictionOutcome?

  init(
    candidate: RatingPredictionCandidate,
    records: [RatingPredictionRecord],
    openContributor: ((RatingPrediction.Contributor) -> Void)? = nil
  ) {
    self.candidate = candidate
    self.records = records
    self.openContributor = openContributor
  }

  var body: some View {
    Group {
      if let outcome {
        switch outcome {
        case .prediction(let prediction): predictionContent(prediction)
        case .unavailable(let reason): unavailableContent(reason)
        }
      } else {
        HStack(spacing: 10) {
          ProgressView()
          Text("Checking your matching history…")
        }
        .font(.subheadline)
        .foregroundStyle(SippedThemeColor.primaryText)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(14)
    // Predictions carry dense explanatory copy, so an opaque semantic card guarantees readable
    // contrast across artwork-heavy themes and Increased Contrast rather than sampling behind glass.
    .sippedCardStyle(
      cornerRadius: 16,
      fill: .elevatedCard,
      stroke: .strongSurfaceStroke
    )
    .accessibilityIdentifier("rating-prediction-card")
    .task(id: Request(candidate: candidate, records: records)) {
      outcome = nil
      do {
        // Detail surfaces have an explicit candidate-brand scope. Filtering before indexing
        // prevents disabled or unrelated brands from satisfying the eligibility threshold.
        let scopedRecords = records.filter { $0.brandID == candidate.brandID }
        let index = RatingPredictionIndex(records: scopedRecords)
        outcome = try await index.prediction(for: candidate)
      } catch is CancellationError {
        // A changed record, scope or destination discards obsolete work rather than publishing it.
      } catch {
        outcome = .unavailable("Not enough matching history")
      }
    }
  }

  private func predictionContent(_ prediction: RatingPrediction) -> some View {
    VStack(alignment: .leading, spacing: 12) {
        Label("Predicted for you", systemImage: "wand.and.stars")
        .font(.headline)
        .foregroundStyle(SippedThemeColor.primaryText)

      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(prediction.rating.formatted(.number.precision(.fractionLength(1))))
          .font(.title.bold().monospacedDigit())
        Text("out of 5")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(SippedThemeColor.primaryText)
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Predicted rating \(prediction.rating.formatted()) out of 5, not your rating")

      Text("Likely range \(prediction.lowerBound.formatted())–\(prediction.upperBound.formatted()) • \(prediction.confidence.rawValue) confidence")
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(SippedThemeColor.primaryText)

      if !prediction.reasons.isEmpty {
        Text("Based on \(prediction.reasons.joined(separator: ", "))")
          .font(.footnote)
          .foregroundStyle(SippedThemeColor.primaryText)
      }

      DisclosureGroup("Why this prediction") {
        VStack(alignment: .leading, spacing: 8) {
          Text("Compared with \(prediction.eligibleHistoryCount) of your rated drinks. Your personal mean is \(prediction.baselineRating.formatted()). This estimate changes when your ratings or explicit drink details change.")
          ForEach(prediction.contributors) { contributor in
            if let openContributor {
              Button { openContributor(contributor) } label: {
                contributorRow(contributor)
              }
              .buttonStyle(.plain)
            } else {
              NavigationLink(value: AppRoute.drink(
                brandID: contributor.brandID,
                backupID: contributor.id
              )) {
                contributorRow(contributor)
              }
            }
          }
          Text("Private on-device model • \(prediction.modelIdentity)")
            .font(.caption2)
            .foregroundStyle(SippedThemeColor.primaryText)
        }
        .font(.footnote)
        .padding(.top, 6)
      }
      .tint(SippedThemeColor.primaryText)
    }
  }

  private func contributorRow(_ contributor: RatingPrediction.Contributor) -> some View {
    HStack {
      Text(contributor.displayName)
      Spacer()
      Text(contributor.rating.formatted(.number.precision(.fractionLength(1))))
        .monospacedDigit()
    }
    .contentShape(Rectangle())
  }

  private func unavailableContent(_ reason: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Label("Predicted for you", systemImage: "wand.and.stars")
        .font(.headline)
        .foregroundStyle(SippedThemeColor.primaryText)
      Text(reason)
        .font(.subheadline.weight(.semibold))
      Text("Sipped only estimates a rating when your own explicit, matching history is strong enough.")
        .font(.footnote)
        .foregroundStyle(SippedThemeColor.primaryText)
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel("Predicted for you unavailable. \(reason)")
  }
}
