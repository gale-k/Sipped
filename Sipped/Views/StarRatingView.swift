import SwiftUI

struct StarRatingView: View {
    @Binding var rating: Double
    var maxRating: Int = 5
    var size: CGFloat = 28
    var spacing: CGFloat = 6

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(1...maxRating, id: \.self) { star in
                starImage(for: star)
                    .font(.system(size: size))
                    .foregroundStyle(rating >= Double(star) - 0.5 ? SippedThemeColor.rating : SippedThemeColor.secondaryText.opacity(0.5))
                    .overlay {
                        HStack(spacing: 0) {
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    let half = Double(star) - 0.5
                                    rating = (rating == half) ? 0 : half
                                }
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    let full = Double(star)
                                    rating = (rating == full) ? 0 : full
                                }
                        }
                    }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rating")
        .accessibilityValue(accessibilityValue)
        .accessibilityHint("Swipe up or down to change the rating by half a star.")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                rating = min(rating + 0.5, Double(maxRating))
            case .decrement:
                rating = max(rating - 0.5, 0)
            @unknown default:
                break
            }
        }
        .sippedThemeResponsive()
    }

    private var accessibilityValue: String {
        rating == 0 ? "Not rated" : "\(rating.formatted()) out of \(maxRating) stars"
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
