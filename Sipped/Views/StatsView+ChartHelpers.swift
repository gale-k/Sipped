import SwiftUI
import SwiftData
import Charts

extension StatsView {
    // Shared chart sizing and axis builders keep card extensions small and consistent.

    func chartHeight(for count: Int) -> CGFloat {
        max(180, CGFloat(count) * 40 + 40)
    }

    func animatedChartValue(_ value: Double, progress: Double) -> Double {
        value * min(max(progress, 0.0), 1.0)
    }

    // MARK: - Axis styles

    // Integer count X axis for horizontal bar charts.
    func countXAxis() -> some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 5)) { _ in
            AxisGridLine().foregroundStyle(SippedThemeColor.primaryText.opacity(0.08))
            AxisTick().foregroundStyle(SippedThemeColor.primaryText.opacity(0.35))
            AxisValueLabel()
                .foregroundStyle(SippedThemeColor.primaryText.opacity(0.75))
                .font(.caption)
        }
    }

    // Category name Y axis for horizontal bar charts.
    func categoryYAxis() -> some AxisContent {
        AxisMarks { _ in
            AxisValueLabel()
                .foregroundStyle(SippedThemeColor.primaryText.opacity(0.85))
                .font(.caption)
        }
    }

    // Date X axis for the timeline chart.
    func dateXAxis() -> some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 4)) { value in
            AxisGridLine().foregroundStyle(SippedThemeColor.primaryText.opacity(0.08))
            AxisTick().foregroundStyle(SippedThemeColor.primaryText.opacity(0.35))
            AxisValueLabel {
                if let date = value.as(Date.self) {
                    Text(date.formatted(.dateTime.month(.abbreviated).year(.twoDigits)))
                        .font(.caption)
                        .foregroundStyle(SippedThemeColor.primaryText.opacity(0.75))
                        // Axis labels at the domain boundary must keep their abbreviated value
                        // instead of accepting the default ellipsis from the chart container.
                        .fixedSize()
                }
            }
        }
    }

    // Integer count Y axis for the timeline chart.
    func countYAxis() -> some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 5)) { _ in
            AxisGridLine().foregroundStyle(SippedThemeColor.primaryText.opacity(0.08))
            AxisTick().foregroundStyle(SippedThemeColor.primaryText.opacity(0.35))
            AxisValueLabel()
                .foregroundStyle(SippedThemeColor.primaryText.opacity(0.75))
                .font(.caption)
        }
    }

    func ratingXAxis() -> some AxisContent {
        AxisMarks(values: [0, 1, 2, 3, 4, 5]) { _ in
            AxisGridLine().foregroundStyle(SippedThemeColor.primaryText.opacity(0.08))
            AxisTick().foregroundStyle(SippedThemeColor.primaryText.opacity(0.35))
            AxisValueLabel()
                .foregroundStyle(SippedThemeColor.primaryText.opacity(0.75))
                .font(.caption)
        }
    }
}
