import SwiftUI

enum BuyAgain: String, Codable, CaseIterable, Identifiable {
    case yes = "Would Buy Again"
    case no = "Wouldn't Buy Again"
    case unsure = "Unsure"

    var id: String { rawValue }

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

    var tint: Color {
        switch self {
        // Yes/no/unsure are semantic colors, which lets each theme keep the badges readable.
        case .yes: .successGreen
        case .no: .statRed
        case .unsure: .statOrange
        }
    }
}
