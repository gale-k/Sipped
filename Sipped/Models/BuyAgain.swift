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
        case .yes: .monsterGreen
        case .no: .red
        case .unsure: .statOrange
        }
    }
}
