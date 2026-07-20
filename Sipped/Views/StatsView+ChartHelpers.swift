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

    func heatmapCellOpacity(weekIndex: Int, dayIndex: Int, totalCells: Int, progress: Double) -> Double {
        let cellIndex = weekIndex * 7 + dayIndex
        let revealStart = Double(cellIndex) / Double(max(totalCells - 1, 1)) * 0.6
        let localProgress = (progress - revealStart) / 0.4

        // Each cell gets a short local fade so the heatmap feels like it wakes up across the year.
        return min(max(localProgress, 0.0), 1.0)
    }

    func animatedTimelinePoints(_ points: [GrowthPoint], progress: Double) -> [AnimatedGrowthPoint] {
        let progress = min(max(progress, 0.0), 1.0)

        guard points.count > 1 else {
            return points.map { AnimatedGrowthPoint(id: $0.id, date: $0.date, count: Double($0.count)) }
        }

        guard progress < 1.0 else {
            return points.map { AnimatedGrowthPoint(id: $0.id, date: $0.date, count: Double($0.count)) }
        }

        let firstTime = points[0].date.timeIntervalSinceReferenceDate
        let lastTime = points[points.count - 1].date.timeIntervalSinceReferenceDate
        let cutoffTime = firstTime + ((lastTime - firstTime) * progress)

        var visible = points
            .filter { $0.date.timeIntervalSinceReferenceDate <= cutoffTime }
            .map { AnimatedGrowthPoint(id: $0.id, date: $0.date, count: Double($0.count)) }

        if visible.isEmpty {
            visible.append(AnimatedGrowthPoint(id: "\(points[0].id)-start", date: points[0].date, count: Double(points[0].count)))
        }

        guard let nextIndex = points.firstIndex(where: { $0.date.timeIntervalSinceReferenceDate > cutoffTime }) else {
            return visible
        }

        let previous = points[max(nextIndex - 1, 0)]
        let next = points[nextIndex]
        let previousTime = previous.date.timeIntervalSinceReferenceDate
        let nextTime = next.date.timeIntervalSinceReferenceDate
        let span = max(nextTime - previousTime, 1)
        let segmentProgress = min(max((cutoffTime - previousTime) / span, 0.0), 1.0)
        let count = Double(previous.count) + ((Double(next.count) - Double(previous.count)) * segmentProgress)
        let date = Date(timeIntervalSinceReferenceDate: cutoffTime)

        // The interpolated point is the moving pen tip that makes timeline lines draw left-to-right.
        visible.append(AnimatedGrowthPoint(id: "\(previous.id)-to-\(next.id)-reveal", date: date, count: count))
        return visible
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
