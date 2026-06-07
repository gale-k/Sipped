import SwiftUI
import SwiftData

extension View {
    // Share cards are rendered to images here so stats and log screens can both export the same themed artwork.
    func yearReviewImage(_ summary: YearReviewSummary) -> Image? {
        renderedShareImage(width: 420, height: 560) {
            YearReviewShareCard(summary: summary, style: SippedShareCardStyle.current)
        }
    }

    func sillyScorecardImage(for can: Can, average: Double?) -> Image? {
        renderedShareImage(width: 420, height: 560) {
            SillyScoreShareCard(can: can, average: average, style: SippedShareCardStyle.current)
        }
    }

    func ratingVsSillyAverageImage(rows: [DrinkRatingComparison]) -> Image? {
        let drinkCount = Set(rows.map { $0.can.persistentModelID }).count
        let height = max(420, CGFloat(drinkCount) * 34 + 150)
        return renderedShareImage(width: 520, height: height) {
            RatingVsSillyAverageShareCard(rows: rows, style: SippedShareCardStyle.current)
        }
    }

    func renderedShareImage<Content: View>(
        width: CGFloat,
        height: CGFloat,
        @ViewBuilder content: () -> Content
    ) -> Image? {
        let renderer = ImageRenderer(
            content: content()
                // The rendered preview is full bleed so the share sheet image looks intentional rather than clipped.
                .frame(width: width, height: height)
                .background(Color.clear)
        )
        renderer.scale = 3
        renderer.isOpaque = false

        #if canImport(UIKit)
        if let uiImage = renderer.uiImage {
            return Image(uiImage: uiImage)
        }
        #elseif canImport(AppKit)
        if let nsImage = renderer.nsImage {
            return Image(nsImage: nsImage)
        }
        #endif

        return nil
    }
}
