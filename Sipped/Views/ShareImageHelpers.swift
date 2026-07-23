import SwiftUI
import SwiftData

private enum ShareCardExportLayout {
    // These sizes give the cards a little more breathing room so long drink names, notes, and award labels
    // can wrap cleanly without getting clipped at the image boundary.
    static let compactWidth: CGFloat = 460
    static let chartWidth: CGFloat = 560
    static let drinkWidth: CGFloat = 460
    static let yearHeight: CGFloat = 620
    static let compactHeight: CGFloat = 620
    static let drinkHeight: CGFloat = 700
}

extension View {
    // Share cards are rendered to images here so stats and log screens can both export the same themed artwork.
    func yearReviewImage(_ summary: YearReviewSummary) -> Image? {
        renderedShareImage(width: ShareCardExportLayout.compactWidth, height: ShareCardExportLayout.yearHeight) {
            YearReviewShareCard(summary: summary, style: SippedShareCardStyle.current)
        }
    }

    func sillyScorecardImage(for can: Can, displayName: String? = nil, average: Double?) -> Image? {
        renderedShareImage(width: ShareCardExportLayout.compactWidth, height: ShareCardExportLayout.compactHeight) {
            SillyScoreShareCard(
                can: can,
                displayName: displayName ?? can.name,
                average: average,
                style: SippedShareCardStyle.current
            )
        }
    }

    func ratingVsSillyAverageImage(rows: [DrinkRatingComparison]) -> Image? {
        let drinkCount = Set(rows.map { $0.can.persistentModelID }).count
        let height = max(460, CGFloat(drinkCount) * 36 + 180)
        return renderedShareImage(width: ShareCardExportLayout.chartWidth, height: height) {
            RatingVsSillyAverageShareCard(rows: rows, style: SippedShareCardStyle.current)
        }
    }

    func sillyAwardsImage(highlights: [SillyHighlight], category: SillyHighlightCategory?) -> Image? {
        let rows = max(1, Int(ceil(Double(max(highlights.count, 1)) / 2.0)))
        let height = max(520, CGFloat(rows) * 120 + 220)
        return renderedShareImage(width: ShareCardExportLayout.chartWidth, height: height) {
            SillyAwardsShareCard(highlights: highlights, selectedCategory: category, style: SippedShareCardStyle.current)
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
