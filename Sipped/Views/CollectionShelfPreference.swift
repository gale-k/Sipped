import SwiftUI

enum CollectionShelfPreference {
    // AppStorage keeps the shelf preference shared between Settings and CollectionView across launches.
    static let storageKey = "collectionShelfViewEnabled"
}

enum CollectionShelfFavouriteColour: String, CaseIterable, Identifiable {
    case yellow
    case orange
    case red
    case pink
    case purple
    case indigo
    case blue
    case teal
    case green

    // Stable raw identifiers keep the saved preference independent from visible copy changes.
    static let storageKey = "collectionShelfFavouriteColour"
    static let defaultValue: CollectionShelfFavouriteColour = .yellow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .yellow: "Yellow"
        case .orange: "Orange"
        case .red: "Red"
        case .pink: "Pink"
        case .purple: "Purple"
        case .indigo: "Indigo"
        case .blue: "Blue"
        case .teal: "Teal"
        case .green: "Green"
        }
    }

    static func resolve(_ rawValue: String?) -> CollectionShelfFavouriteColour {
        // Missing, malformed, or retired identifiers safely return the current yellow-style default.
        rawValue.flatMap(CollectionShelfFavouriteColour.init(rawValue:)) ?? defaultValue
    }

    func style(for colorScheme: ColorScheme) -> CollectionShelfFavouriteStyle {
        // Light appearances use deeper accents with white badge copy; dark appearances use brighter
        // versions with dark copy. The hue always remains recognisable as the user's selection.
        let usesDarkAppearance = colorScheme == .dark
        let accent: Color

        switch (self, usesDarkAppearance) {
        case (.yellow, false): accent = Color(red: 0.604, green: 0.404, blue: 0.000)
        case (.yellow, true): accent = Color(red: 1.000, green: 0.824, blue: 0.290)
        case (.orange, false): accent = Color(red: 0.725, green: 0.220, blue: 0.047)
        case (.orange, true): accent = Color(red: 1.000, green: 0.541, blue: 0.239)
        case (.red, false): accent = Color(red: 0.706, green: 0.137, blue: 0.094)
        case (.red, true): accent = Color(red: 1.000, green: 0.392, blue: 0.392)
        case (.pink, false): accent = Color(red: 0.651, green: 0.118, blue: 0.380)
        case (.pink, true): accent = Color(red: 1.000, green: 0.435, blue: 0.682)
        case (.purple, false): accent = Color(red: 0.376, green: 0.212, blue: 0.710)
        case (.purple, true): accent = Color(red: 0.718, green: 0.541, blue: 1.000)
        case (.indigo, false): accent = Color(red: 0.235, green: 0.239, blue: 0.639)
        case (.indigo, true): accent = Color(red: 0.541, green: 0.565, blue: 1.000)
        case (.blue, false): accent = Color(red: 0.078, green: 0.349, blue: 0.651)
        case (.blue, true): accent = Color(red: 0.388, green: 0.655, blue: 1.000)
        case (.teal, false): accent = Color(red: 0.059, green: 0.435, blue: 0.420)
        case (.teal, true): accent = Color(red: 0.310, green: 0.820, blue: 0.773)
        case (.green, false): accent = Color(red: 0.078, green: 0.424, blue: 0.263)
        case (.green, true): accent = Color(red: 0.333, green: 0.839, blue: 0.545)
        }

        let foreground = usesDarkAppearance
            ? Color(red: 0.09, green: 0.07, blue: 0.03)
            : Color.white
        return CollectionShelfFavouriteStyle(accent: accent, foreground: foreground)
    }
}

struct CollectionShelfFavouriteStyle {
    let accent: Color
    let foreground: Color
}
