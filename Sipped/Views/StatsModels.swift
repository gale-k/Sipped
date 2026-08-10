import SwiftUI
import SwiftData

struct StatusBucket: Identifiable, Equatable, Sendable {
    let status: CanStatus
    let count: Int
    var id: String { status.rawValue }
}

struct CategoryBucket: Identifiable, Equatable, Sendable {
    let category: String
    let count: Int
    var id: String { category }
}

struct AverageRatingBucket: Identifiable, Equatable, Sendable {
    let category: String
    let average: Double
    let count: Int
    let color: SippedThemeColor.Role
    var id: String { category }
}

struct EditionCompletionRow: Identifiable, Equatable, Sendable {
    let name: String
    let tried: Int
    let total: Int
    var id: String { name }
}

struct MonthlyReportRow: Identifiable {
    let monthDate: Date
    let month: String
    let count: Int
    let averageRating: Double
    let newFlavours: Int
    var id: Date { monthDate }
}

struct SillyDrinkScore: Identifiable {
    let can: Can
    let score: Double
    var id: PersistentIdentifier { can.persistentModelID }
}

struct DrinkRatingComparison: Identifiable {
    let can: Can
    let series: String
    let score: Double
    let displayName: String
    var id: String { "\(can.persistentModelID)-\(series)" }

    init(can: Can, series: String, score: Double, displayName: String? = nil) {
        self.can = can
        self.series = series
        self.score = score
        self.displayName = displayName ?? can.name
    }
}

enum StatsComparisonPickerSide: String, Identifiable {
    case drinkA
    case drinkB

    var id: String { rawValue }

    var title: String {
        switch self {
        case .drinkA: "Drink A"
        case .drinkB: "Drink B"
        }
    }

    var accessibilityIdentifier: String {
        switch self {
        case .drinkA: "stats.head-to-head.picker-a"
        case .drinkB: "stats.head-to-head.picker-b"
        }
    }
}

// The selection sheet consumes a scalar projection instead of retaining another live-model tree.
// Its List can therefore create only visible rows while preserving exact SwiftData identity.
struct StatsComparisonPickerOption: Identifiable, Hashable {
    let id: PersistentIdentifier
    let displayName: String
}

struct SillyScatterPoint: Identifiable {
    let can: Can
    let taste: Double
    let chaos: Double
    var id: PersistentIdentifier { can.persistentModelID }
    var buyAgain: BuyAgain { can.buyAgain ?? .unsure }
    var buyAgainLabel: String { buyAgain.shortLabel }

    // Map the stored decision rather than its user-facing copy so wording changes cannot silently
    // collapse Yes and No points into the Unsure series again.
    var buyAgainColorRole: SippedThemeColor.Role {
        switch buyAgain {
        case .yes: .success
        case .no: .danger
        case .unsure: .warning
        }
    }
}

struct SillyCategoryAverage: Identifiable {
    let category: String
    let metric: String
    let average: Double
    let color: SippedThemeColor.Role
    var id: String { "\(category)-\(metric)" }
}

nonisolated enum SillyHighlightCategory: String, CaseIterable, Identifiable, Hashable, Sendable {
    case taste
    case chaos
    case design
    case attachment
    case betrayal

    var id: String { rawValue }

    var title: String {
        rawValue.capitalized
    }

    var symbolName: String {
        switch self {
        case .taste:
            return "mouth.fill"
        case .chaos:
            return "sparkles"
        case .design:
            return "paintpalette.fill"
        case .attachment:
            return "heart.fill"
        case .betrayal:
            return "hand.thumbsdown.fill"
        }
    }
}

struct SillyHighlight: Identifiable {
    let title: String
    let systemImage: String
    let can: Can?
    let canDisplayName: String?
    let value: Double?
    let color: SippedThemeColor.Role
    let categories: [SillyHighlightCategory]
    let unlockPrompt: String
    let criteria: String
    var id: String { title }

    init(
        title: String,
        systemImage: String,
        can: Can?,
        canDisplayName: String? = nil,
        value: Double?,
        color: SippedThemeColor.Role,
        categories: [SillyHighlightCategory],
        unlockPrompt: String,
        criteria: String
    ) {
        self.title = title
        self.systemImage = systemImage
        self.can = can
        self.canDisplayName = canDisplayName
        self.value = value
        self.color = color
        self.categories = categories
        self.unlockPrompt = unlockPrompt
        self.criteria = criteria
    }
}

nonisolated struct YearReviewSummary: Hashable, Sendable {
    let year: Int
    let totalCans: Int
    let topFlavour: String
    let topRated: String
    let longestStreak: Int
    let estimatedSpend: Double
    let isRecordTotalCans: Bool
    let isRecordTopRated: Bool
    let isRecordLongestStreak: Bool
    let isRecordEstimatedSpend: Bool
}

// Share exports capture immutable display values rather than retaining SwiftData models. That
// makes deferred rendering safe after navigation, model deletion, or a background store refresh.
nonisolated struct SillyHighlightShareSnapshot: Identifiable, Hashable, Sendable {
    let title: String
    let systemImage: String
    let displayText: String
    let criteria: String
    let color: SippedThemeColor.Role

    var id: String { title }
}

nonisolated struct DrinkRatingComparisonShareSnapshot: Identifiable, Hashable, Sendable {
    let drinkID: String
    let series: String
    let score: Double
    let displayName: String

    var id: String { "\(drinkID)-\(series)" }
}

nonisolated struct SillyScoreShareSnapshot: Hashable, Sendable {
    let displayName: String
    let tasteRating: Double?
    let canDesignRating: Double?
    let chaosRating: Double?
    let emotionalAttachmentRating: Double?
    let average: Double?
}

extension SillyHighlight {
    // Resolve the fallback copy while the live model is still on the main actor; the exported
    // payload then contains no SwiftData references.
    var shareSnapshot: SillyHighlightShareSnapshot {
        SillyHighlightShareSnapshot(
            title: title,
            systemImage: systemImage,
            displayText: canDisplayName ?? can?.name ?? unlockPrompt,
            criteria: criteria,
            color: color
        )
    }
}

extension DrinkRatingComparison {
    var shareSnapshot: DrinkRatingComparisonShareSnapshot {
        DrinkRatingComparisonShareSnapshot(
            drinkID: String(describing: can.persistentModelID),
            series: series,
            score: score,
            displayName: displayName
        )
    }
}

struct GrowthPoint: Identifiable, Equatable, Sendable {
    let id: String
    let date: Date
    let count: Int
}

nonisolated struct StatsCalendarRecord: Hashable, Sendable {
    let persistentModelID: PersistentIdentifier
    let date: Date
}

nonisolated struct StatsCalendarDay: Identifiable, Hashable, Sendable {
    let date: Date
    let canIDs: [PersistentIdentifier]

    var id: Date { date }
    var count: Int { canIDs.count }
}

nonisolated struct StatsCalendarWeek: Identifiable, Hashable, Sendable {
    let days: [StatsCalendarDay]

    // A generated week is never empty, and its Monday remains stable across redraws and filtering.
    var id: Date { days[0].date }
}

nonisolated struct StatsCalendarProjection: Hashable, Sendable {
    let year: Int
    let yearStart: Date
    let latestVisibleDay: Date
    let weeks: [StatsCalendarWeek]
}

nonisolated enum StatsCalendarProjector {
    static func makeProjections(
        records: [StatsCalendarRecord],
        referenceDate: Date = .now,
        calendar inputCalendar: Calendar = .current
    ) -> [Int: StatsCalendarProjection] {
        var calendar = inputCalendar
        // Reapply the caller's zone explicitly so start-of-day and year boundaries stay coherent
        // if this pure work runs on a background executor.
        calendar.timeZone = inputCalendar.timeZone
        let today = calendar.startOfDay(for: referenceDate)
        let currentYear = calendar.component(.year, from: today)
        let earliestRecordYear = records
            .map { calendar.component(.year, from: $0.date) }
            .min()
            ?? currentYear
        let earliestYear = min(earliestRecordYear, currentYear)

        var IDsByDay: [Date: [PersistentIdentifier]] = [:]
        for record in records {
            let day = calendar.startOfDay(for: record.date)
            // Persistent identity is unique in normal stores; the containment check preserves the
            // previous defensive unique-drink count for repaired or hand-built fixtures.
            if !IDsByDay[day, default: []].contains(record.persistentModelID) {
                IDsByDay[day, default: []].append(record.persistentModelID)
            }
        }

        return Dictionary(uniqueKeysWithValues: (earliestYear...currentYear).map { year in
            let yearStart = calendar.date(
                from: DateComponents(year: year, month: 1, day: 1)
            ) ?? today
            let latestVisibleDay = year == currentYear
                ? today
                : (calendar.date(
                    from: DateComponents(year: year, month: 12, day: 31)
                ) ?? today)

            // Pad only the leading edge back to Monday, matching the existing Mon-to-Sun grid.
            let weekday = calendar.component(.weekday, from: yearStart)
            let offsetToMonday = -((weekday - 2 + 7) % 7)
            let firstGridDay = calendar.date(
                byAdding: .day,
                value: offsetToMonday,
                to: yearStart
            ) ?? yearStart
            let totalDays = max(
                (calendar.dateComponents(
                    [.day],
                    from: firstGridDay,
                    to: latestVisibleDay
                ).day ?? 364) + 1,
                1
            )
            let days = (0..<totalDays).compactMap { offset -> StatsCalendarDay? in
                guard let date = calendar.date(
                    byAdding: .day,
                    value: offset,
                    to: firstGridDay
                ) else { return nil }
                return StatsCalendarDay(date: date, canIDs: IDsByDay[date, default: []])
            }
            let weeks = stride(from: 0, to: days.count, by: 7).map { startIndex in
                StatsCalendarWeek(
                    days: Array(days[startIndex..<min(startIndex + 7, days.count)])
                )
            }
            return (
                year,
                StatsCalendarProjection(
                    year: year,
                    yearStart: yearStart,
                    latestVisibleDay: latestVisibleDay,
                    weeks: weeks
                )
            )
        })
    }
}

nonisolated enum StatsTimelineRenderer {
    // A phone-width plot cannot distinguish hundreds of individual line vertices. This bound keeps
    // one point per roughly two horizontal pixels while preserving enough detail on wider layouts.
    static let maximumPointsPerSeries = 160

    static func sampledPoints(
        _ points: [GrowthPoint],
        maximumCount: Int = maximumPointsPerSeries
    ) -> [GrowthPoint] {
        guard maximumCount >= 2, points.count > maximumCount else { return points }

        let finalIndex = points.count - 1
        let finalSlot = maximumCount - 1
        // Even index sampling is appropriate for cumulative growth: values never oscillate, and
        // retaining both endpoints preserves the exact visible range and final total. Selection and
        // summaries continue to use the complete arrays rather than this render-only projection.
        return (0..<maximumCount).map { slot in
            points[(slot * finalIndex) / finalSlot]
        }
    }
}

struct TimelineSelection {
    let date: Date
    let boughtCount: Int
    let drankCount: Int
}

struct RatingBucket: Identifiable, Equatable, Sendable {
    let rating: Double
    let count: Int
    var id: Double { rating }
}

struct DualRatingBucket: Identifiable {
    let rating: Double
    let ratingLabel: String
    let series: String
    let count: Int
    var id: String { "\(rating)-\(series)" }
}

struct SillyRatingDrinkValue: Identifiable {
    let can: Can
    let value: Double
    let valueLabel: String
    let displayName: String
    var id: String { "\(can.persistentModelID)-\(valueLabel)" }

    init(can: Can, value: Double, valueLabel: String, displayName: String? = nil) {
        self.can = can
        self.value = value
        self.valueLabel = valueLabel
        self.displayName = displayName ?? can.name
    }
}

struct SillyRatingBreakdownDetails {
    let ratingLabel: String
    let mainRatings: [SillyRatingDrinkValue]
    let sillyAverages: [SillyRatingDrinkValue]
}

struct TimelineBoundary: Identifiable {
    let date: Date
    let label: String
    let isYear: Bool
    var id: Date { date }
}

struct MeasurementStatItem: Identifiable {
    let label: String
    let systemImage: String
    let value: String
    let color: SippedThemeColor.Role
    var id: String { label }
}

struct SillyScoreMetric: Identifiable {
    let title: String
    let systemImage: String
    let value: Double?
    let color: SippedThemeColor.Role
    var id: String { title }
}
