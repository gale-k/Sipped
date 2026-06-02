import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum SippedAppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    static let storageKey = "sippedAppearanceMode"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        // Returning nil lets SwiftUI continue following the device or desktop appearance.
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum SippedAppTheme: String, CaseIterable, Identifiable {
    case classic
    case citrus
    case berry
    case ocean
    case grape
    case midnight

    static let storageKey = "sippedAppTheme"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .classic: "Classic"
        case .citrus: "Citrus"
        case .berry: "Berry"
        case .ocean: "Ocean"
        case .grape: "Grape"
        case .midnight: "Midnight"
        }
    }

    var systemImage: String {
        switch self {
        case .classic: "bolt.fill"
        case .citrus: "sun.max.fill"
        case .berry: "heart.fill"
        case .ocean: "water.waves"
        case .grape: "moon.stars.fill"
        case .midnight: "sparkles"
        }
    }

    var accent: Color {
        switch self {
        case .classic: Color(red: 0.20, green: 0.82, blue: 0.38)
        case .citrus: Color(red: 0.98, green: 0.61, blue: 0.12)
        case .berry: Color(red: 0.86, green: 0.24, blue: 0.48)
        case .ocean: Color(red: 0.08, green: 0.62, blue: 0.82)
        case .grape: Color(red: 0.56, green: 0.34, blue: 0.92)
        case .midnight: Color(red: 0.28, green: 0.72, blue: 1.00)
        }
    }

    var lightPalette: SippedThemePalette {
        // Each theme supplies the same semantic colors so app views stay theme-agnostic.
        switch self {
        case .classic:
            SippedThemePalette(
                background: Color(red: 0.920, green: 0.985, blue: 0.940),
                card: Color(red: 0.875, green: 0.965, blue: 0.905),
                elevatedCard: Color(red: 0.800, green: 0.930, blue: 0.850),
                secondaryText: Color(red: 0.36, green: 0.46, blue: 0.39),
                divider: Color(red: 0.73, green: 0.82, blue: 0.75)
            )
        case .citrus:
            SippedThemePalette(
                background: Color(red: 1.0, green: 0.940, blue: 0.805),
                card: Color(red: 1.0, green: 0.890, blue: 0.675),
                elevatedCard: Color(red: 0.992, green: 0.810, blue: 0.500),
                secondaryText: Color(red: 0.50, green: 0.38, blue: 0.23),
                divider: Color(red: 0.86, green: 0.70, blue: 0.46)
            )
        case .berry:
            SippedThemePalette(
                background: Color(red: 0.995, green: 0.900, blue: 0.945),
                card: Color(red: 0.975, green: 0.830, blue: 0.905),
                elevatedCard: Color(red: 0.935, green: 0.725, blue: 0.840),
                secondaryText: Color(red: 0.48, green: 0.32, blue: 0.41),
                divider: Color(red: 0.82, green: 0.61, blue: 0.72)
            )
        case .ocean:
            SippedThemePalette(
                background: Color(red: 0.850, green: 0.960, blue: 0.985),
                card: Color(red: 0.760, green: 0.920, blue: 0.965),
                elevatedCard: Color(red: 0.625, green: 0.850, blue: 0.925),
                secondaryText: Color(red: 0.27, green: 0.43, blue: 0.50),
                divider: Color(red: 0.58, green: 0.76, blue: 0.82)
            )
        case .grape:
            SippedThemePalette(
                background: Color(red: 0.930, green: 0.895, blue: 0.995),
                card: Color(red: 0.875, green: 0.815, blue: 0.980),
                elevatedCard: Color(red: 0.790, green: 0.695, blue: 0.945),
                secondaryText: Color(red: 0.40, green: 0.32, blue: 0.55),
                divider: Color(red: 0.68, green: 0.58, blue: 0.80)
            )
        case .midnight:
            SippedThemePalette(
                background: Color(red: 0.850, green: 0.910, blue: 0.990),
                card: Color(red: 0.760, green: 0.855, blue: 0.975),
                elevatedCard: Color(red: 0.640, green: 0.775, blue: 0.945),
                secondaryText: Color(red: 0.28, green: 0.38, blue: 0.58),
                divider: Color(red: 0.55, green: 0.66, blue: 0.83)
            )
        }
    }

    var darkPalette: SippedThemePalette {
        // Dark palettes are tuned separately instead of dimming light colors, which keeps contrast readable.
        switch self {
        case .classic:
            SippedThemePalette(
                background: Color(red: 0.015, green: 0.105, blue: 0.055),
                card: Color(red: 0.025, green: 0.155, blue: 0.080),
                elevatedCard: Color(red: 0.045, green: 0.220, blue: 0.120),
                secondaryText: Color(red: 0.68, green: 0.78, blue: 0.70),
                divider: Color(red: 0.20, green: 0.30, blue: 0.22)
            )
        case .citrus:
            SippedThemePalette(
                background: Color(red: 0.160, green: 0.080, blue: 0.015),
                card: Color(red: 0.235, green: 0.115, blue: 0.025),
                elevatedCard: Color(red: 0.330, green: 0.165, blue: 0.040),
                secondaryText: Color(red: 0.82, green: 0.72, blue: 0.58),
                divider: Color(red: 0.38, green: 0.27, blue: 0.13)
            )
        case .berry:
            SippedThemePalette(
                background: Color(red: 0.145, green: 0.035, blue: 0.095),
                card: Color(red: 0.215, green: 0.055, blue: 0.145),
                elevatedCard: Color(red: 0.310, green: 0.080, blue: 0.205),
                secondaryText: Color(red: 0.82, green: 0.68, blue: 0.76),
                divider: Color(red: 0.36, green: 0.19, blue: 0.30)
            )
        case .ocean:
            SippedThemePalette(
                background: Color(red: 0.010, green: 0.095, blue: 0.135),
                card: Color(red: 0.015, green: 0.140, blue: 0.190),
                elevatedCard: Color(red: 0.025, green: 0.200, blue: 0.265),
                secondaryText: Color(red: 0.62, green: 0.76, blue: 0.82),
                divider: Color(red: 0.14, green: 0.32, blue: 0.39)
            )
        case .grape:
            SippedThemePalette(
                background: Color(red: 0.080, green: 0.040, blue: 0.155),
                card: Color(red: 0.125, green: 0.060, blue: 0.235),
                elevatedCard: Color(red: 0.185, green: 0.090, blue: 0.340),
                secondaryText: Color(red: 0.76, green: 0.68, blue: 0.88),
                divider: Color(red: 0.31, green: 0.20, blue: 0.45)
            )
        case .midnight:
            SippedThemePalette(
                background: Color(red: 0.015, green: 0.035, blue: 0.120),
                card: Color(red: 0.025, green: 0.055, blue: 0.185),
                elevatedCard: Color(red: 0.040, green: 0.085, blue: 0.275),
                secondaryText: Color(red: 0.66, green: 0.76, blue: 0.92),
                divider: Color(red: 0.15, green: 0.23, blue: 0.42)
            )
        }
    }

    fileprivate static var current: SippedAppTheme {
        // UserDefaults keeps theme selection global so static semantic colors can resolve it anywhere.
        let rawValue = UserDefaults.standard.string(forKey: storageKey)
        return rawValue.flatMap(SippedAppTheme.init(rawValue:)) ?? .classic
    }
}

struct SippedThemePalette {
    let background: Color
    let card: Color
    let elevatedCard: Color
    let secondaryText: Color
    let divider: Color
}

extension Color {
    static var monsterGreen: Color {
        SippedAppTheme.current.accent
    }

    static let statOrange    = Color(red: 1.00, green: 0.55, blue: 0.15)
    static let statYellow    = Color(red: 1.00, green: 0.82, blue: 0.10)
    static let statRed       = Color(red: 1.00, green: 0.27, blue: 0.35)
    static let statMint      = Color(red: 0.10, green: 0.90, blue: 0.72)
    static let flavourTag    = Color(red: 0.05, green: 0.65, blue: 0.92)
    static let flavourRating = Color(red: 0.46, green: 0.28, blue: 1.00)
    static let editionTag    = Color(red: 0.82, green: 0.24, blue: 0.90)

    static var monsterBackground: Color {
        themedColor(\.background)
    }

    static var monsterCard: Color {
        themedColor(\.card)
    }

    static var monsterCardElevated: Color {
        themedColor(\.elevatedCard)
    }

    static var monsterSecondaryText: Color {
        themedColor(\.secondaryText)
    }

    static var monsterDivider: Color {
        themedColor(\.divider)
    }

    private static func themedColor(_ keyPath: KeyPath<SippedThemePalette, Color>) -> Color {
        #if canImport(UIKit)
        Color(UIColor { traits in
            let palette = traits.userInterfaceStyle == .dark
                ? SippedAppTheme.current.darkPalette
                : SippedAppTheme.current.lightPalette
            return UIColor(palette[keyPath: keyPath])
        })
        #elseif canImport(AppKit)
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let palette = isDark ? SippedAppTheme.current.darkPalette : SippedAppTheme.current.lightPalette
            return NSColor(palette[keyPath: keyPath])
        })
        #else
        SippedAppTheme.current.lightPalette[keyPath: keyPath]
        #endif
    }
}

extension View {
    func sippedCardStyle(
        cornerRadius: CGFloat = 18,
        fill: Color = .monsterCard,
        stroke: Color = Color.primary.opacity(0.08)
    ) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(stroke, lineWidth: 1)
            )
    }
}
