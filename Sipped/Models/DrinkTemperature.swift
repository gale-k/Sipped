import Foundation

enum DrinkTemperature: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case cold = "Cold"
    case roomTemperature = "Room Temp"
    case iced = "Iced"

    var id: String { rawValue }
}

enum CanSize: String, Codable, CaseIterable, Identifiable {
    case ml250 = "250ml"
    case ml500 = "500ml"
    case mega = "Mega Can"

    var id: String { rawValue }

    nonisolated var volumeMilliliters: Int {
        switch self {
        case .ml250: 250
        case .ml500: 500
        case .mega: 553
        }
    }
}
