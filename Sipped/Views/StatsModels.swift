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

struct GrowthPoint: Identifiable, Equatable, Sendable {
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
