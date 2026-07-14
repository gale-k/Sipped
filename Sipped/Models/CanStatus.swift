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
    var tint: Color {
        switch self {
        // Drank uses the app's success green so checkmark-style status stays green in every theme.
        case .drank: .successGreen
        case .bought: .statOrange
        case .wishlist: .statYellow
        }
    }
}
