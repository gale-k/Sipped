import SwiftUI
import SwiftData

struct StatusBucket: Identifiable {
    let status: CanStatus
    let count: Int
    var id: String { status.rawValue }
}

struct CategoryBucket: Identifiable {
    let category: String
    let count: Int
    var id: String { category }
}

struct AverageRatingBucket: Identifiable {
    let category: String
    let average: Double
    let count: Int
    let color: SippedThemeColor.Role
    var id: String { category }
}

struct EditionCompletionRow: Identifiable {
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
    var id: String { "\(can.persistentModelID)-\(series)" }
}

struct SillyScatterPoint: Identifiable {
    let id: String
    let can: Can
    let taste: Double
    let chaos: Double
    var buyAgainLabel: String { can.buyAgain?.displayLabel ?? "Unsure" }
}

struct SillyCategoryAverage: Identifiable {
    let category: String
    let metric: String
    let average: Double
    let color: SippedThemeColor.Role
    var id: String { "\(category)-\(metric)" }
}

enum SillyHighlightCategory: String, CaseIterable, Identifiable {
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
    let value: Double?
    let color: SippedThemeColor.Role
    let categories: [SillyHighlightCategory]
    let unlockPrompt: String
    let criteria: String
    var id: String { title }
}

struct YearReviewSummary {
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

struct GrowthPoint: Identifiable {
    let id: String
    let date: Date
    let count: Int
}

struct AnimatedGrowthPoint: Identifiable {
    let id: String
    let date: Date
    let count: Double
}

struct TimelineSelection {
    let date: Date
    let boughtCount: Int
    let drankCount: Int
}

struct RatingBucket: Identifiable {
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
    var id: String { "\(can.persistentModelID)-\(valueLabel)" }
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
