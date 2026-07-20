import SwiftUI

nonisolated enum CanStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case drank = "Drank"
    case bought = "Bought"
    case wishlist = "Wishlist"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .drank: "checkmark.seal.fill"
        case .bought: "cart.fill"
        case .wishlist: "star.fill"
        }
    }

    @MainActor
    var tint: SippedThemeColor {
        // Statuses return semantic tokens instead of resolving a process-wide Color here. SwiftUI
        // therefore resolves each badge against the nearest brand-aware theme environment.
        SippedThemeColor(tintRole)
    }

    var tintRole: SippedThemeColor.Role {
        switch self {
        case .drank: .success
        case .bought: .warning
        case .wishlist: .rating
        }
    }
}
