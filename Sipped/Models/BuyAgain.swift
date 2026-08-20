import SwiftUI

enum BuyAgain: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case yes = "Would Buy Again"
    case no = "Wouldn't Buy Again"
    case unsure = "Unsure"

    var id: String { rawValue }

    var displayLabel: String {
        switch self {
        case .yes: "Would Buy Again"
        case .no: "Don't Buy Again"
        case .unsure: "Unsure"
        }
    }

    var shortLabel: String {
        switch self {
        case .yes: "Yes"
        case .no: "No"
        case .unsure: "Unsure"
        }
    }

    var systemImage: String {
        switch self {
        case .yes: "hand.thumbsup.fill"
        case .no: "hand.thumbsdown.fill"
        case .unsure: "questionmark.circle.fill"
        }
    }

    var tint: SippedThemeColor {
        switch self {
        // Returning tokens keeps the meaning stable while allowing each visible brand subtree to
        // resolve its own accessible palette without consulting the legacy global theme singleton.
        case .yes: .success
        case .no: .danger
        case .unsure: .warning
        }
    }
}

extension Optional where Wrapped == BuyAgain {
    nonisolated var topRatedTieBreakRank: Int {
        // Higher ranks make "would buy again" wins bubble above unsure/no answers when ratings are tied.
        switch self {
        case .some(.yes): return 3
        case .some(.unsure): return 2
        case .some(.no): return 1
        case nil: return 0
        }
    }
}
