import Foundation

enum DrinkTemperature: String, Codable, CaseIterable, Identifiable {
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

    var volumeMilliliters: Int {
        switch self {
        case .ml250: 250
        case .ml500: 500
        case .mega: 553
        }
    }

    var caffeineMultiplier: Double {
        Double(volumeMilliliters) / 500.0
    }
}
