import SwiftUI

struct StarRatingView: View {
    @Binding var rating: Double
    var maxRating: Int = 5
    var size: CGFloat = 28
    var spacing: CGFloat = 6
    var previewRatings: [Double] = []
    var previewDescription: String? = nil
    // Callers can provide the category name so VoiceOver distinguishes neighbouring rating rows.
    var accessibilityLabel: String = String(localized: "Rating")
    // The callback reports deliberate touch or accessibility adjustment without owning any value.
    // CanFormView uses it only to choose relevant transient help copy.
    var onInteraction: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(1...maxRating, id: \.self) { star in
                ZStack {
                    starImage(for: star)
                        .font(.system(size: size))
                        .foregroundStyle(
                            rating >= Double(star) - 0.5
                                ? SippedThemeColor.rating
                                : SippedThemeColor.secondaryText.opacity(0.5)
                        )

                    // Sibling package scores reuse the same star geometry as a translucent accent
                    // overlay. They remain visible across both filled and empty parts of the
                    // current rating, while stacked siblings strengthen their shared ranges.
                    ForEach(Array(previewRatings.enumerated()), id: \.offset) { _, previewRating in
                        if let previewImage = previewStarImage(for: star, rating: previewRating) {
                            previewImage
                                .font(.system(size: size))
                                .foregroundStyle(SippedThemeColor.accent.opacity(0.20))
                        }
                    }
                }
                    .overlay {
                        HStack(spacing: 0) {
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    onInteraction?()
                                    let half = Double(star) - 0.5
                                    rating = (rating == half) ? 0 : half
                                }
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    onInteraction?()
                                    let full = Double(star)
                                    rating = (rating == full) ? 0 : full
                                }
                        }
                    }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(accessibilityValue)
        .accessibilityHint("Swipe up or down to change the rating by half a star.")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                onInteraction?()
                rating = min(rating + 0.5, Double(maxRating))
            case .decrement:
                onInteraction?()
                rating = max(rating - 0.5, 0)
            @unknown default:
                break
            }
        }
        .sippedThemeResponsive()
    }

    private var accessibilityValue: String {
        let currentValue = rating == 0
            ? "Not rated"
            : "\(rating.formatted()) out of \(maxRating) stars"
        guard let previewDescription, !previewDescription.isEmpty else { return currentValue }
        return "\(currentValue). Other package scores: \(previewDescription)"
    }

    private func starImage(for star: Int) -> Image {
        if rating >= Double(star) {
            return Image(systemName: "star.fill")
        } else if rating >= Double(star) - 0.5 {
            return Image(systemName: "star.leadinghalf.filled")
        } else {
            return Image(systemName: "star")
        }
    }

    private func previewStarImage(for star: Int, rating: Double) -> Image? {
        if rating >= Double(star) {
            return Image(systemName: "star.fill")
        } else if rating >= Double(star) - 0.5 {
            return Image(systemName: "star.leadinghalf.filled")
        }
        return nil
    }
}

struct StarRatingDisplay: View {
    let rating: Double
    var maxRating: Int = 5
    var size: CGFloat = 12
    var spacing: CGFloat = 2

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(1...maxRating, id: \.self) { star in
                starImage(for: star)
                    .font(.system(size: size))
                    .foregroundStyle(rating >= Double(star) - 0.5 ? SippedThemeColor.rating : SippedThemeColor.secondaryText.opacity(0.45))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rating")
        .accessibilityValue(rating == 0 ? "Not rated" : "\(rating.formatted()) out of \(maxRating) stars")
        .sippedThemeResponsive()
    }

    private func starImage(for star: Int) -> Image {
        if rating >= Double(star) {
            return Image(systemName: "star.fill")
        } else if rating >= Double(star) - 0.5 {
            return Image(systemName: "star.leadinghalf.filled")
        } else {
            return Image(systemName: "star")
        }
    }
}
