import SwiftUI

#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

// Debug UI audits can force accessibility semantics before the first app view mounts. Production
// leaves both values nil, so every consumer continues to follow the real system environment.
struct SippedAccessibilityEnvironmentOverride: Equatable {
    var increasedContrast: Bool?
    var reduceMotion: Bool?
    var reduceTransparency: Bool?

    static let system = SippedAccessibilityEnvironmentOverride()
}

private struct SippedAccessibilityEnvironmentOverrideKey: EnvironmentKey {
    static let defaultValue = SippedAccessibilityEnvironmentOverride.system
}

extension EnvironmentValues {
    var sippedAccessibilityOverride: SippedAccessibilityEnvironmentOverride {
        get { self[SippedAccessibilityEnvironmentOverrideKey.self] }
        set { self[SippedAccessibilityEnvironmentOverrideKey.self] = newValue }
    }

    var sippedEffectiveColorSchemeContrast: ColorSchemeContrast {
        sippedAccessibilityOverride.increasedContrast.map {
            $0 ? ColorSchemeContrast.increased : .standard
        } ?? colorSchemeContrast
    }

    var sippedEffectiveReduceTransparency: Bool {
        sippedAccessibilityOverride.reduceTransparency ?? accessibilityReduceTransparency
    }

    var sippedEffectiveReduceMotion: Bool {
        sippedAccessibilityOverride.reduceMotion ?? accessibilityReduceMotion
    }
}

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
    case cleanGlass = "clean-glass"
    case monochrome
    case retroCooler = "retro-cooler"
    case highContrast = "high-contrast"

    // The storage key is immutable process-wide metadata, so background preference loaders may
    // safely read it without crossing the main actor used by SwiftUI theme resolution.
    nonisolated static let storageKey = "sippedAppTheme"

    var id: String { rawValue }

    static var selectableCases: [SippedAppTheme] {
        // Settings and onboarding use the canonical catalogue rather than maintaining another
        // theme allowlist that could drift when availability changes.
        SippedThemeCatalogue.selectableThemeIDs.compactMap { SippedAppTheme(rawValue: $0.rawValue) }
    }

    var title: String {
        switch self {
        case .classic: "Classic Sipped"
        case .citrus: "Bright Store"
        case .berry: "Berry Pop"
        case .ocean: "Ember"
        case .grape: "Neon Grape"
        case .midnight: "Midnight"
        case .cleanGlass: "Clean Glass"
        case .monochrome: "Monochrome"
        case .retroCooler: "Retro Cooler"
        case .highContrast: "High Contrast"
        }
    }

    var systemImage: String {
        switch self {
        case .classic: "bolt.fill"
        case .citrus: "sun.max.fill"
        case .berry: "heart.fill"
        case .ocean: "flame.fill"
        case .grape: "moon.stars.fill"
        case .midnight: "sparkles"
        case .cleanGlass: "rectangle.inset.filled.and.person.filled"
        case .monochrome: "circle.lefthalf.filled"
        case .retroCooler: "refrigerator.fill"
        case .highContrast: "circle.righthalf.filled"
        }
    }

    var accent: Color {
        switch self {
        case .classic: Color(red: 0.20, green: 0.82, blue: 0.38)
        case .citrus: Color(red: 0.98, green: 0.61, blue: 0.12)
        case .berry: Color(red: 0.78, green: 0.16, blue: 0.38)
        case .ocean: Color(red: 0.78, green: 0.18, blue: 0.10)
        case .grape: Color(red: 0.52, green: 0.28, blue: 0.84)
        case .midnight: Color(red: 0.28, green: 0.72, blue: 1.00)
        case .cleanGlass: Color(red: 0.00, green: 0.48, blue: 0.56)
        case .monochrome: Color(red: 0.30, green: 0.32, blue: 0.34)
        case .retroCooler: Color(red: 0.00, green: 0.46, blue: 0.43)
        case .highContrast: Color(red: 1.00, green: 0.82, blue: 0.00)
        }
    }

    var accentForeground: Color {
        // Accent-label contrast is explicit rather than inferred from hue, keeping every button
        // deterministic across platforms and accessibility appearance settings.
        switch self {
        case .classic, .citrus, .midnight, .highContrast:
            Color(red: 0.03, green: 0.04, blue: 0.04)
        case .berry, .ocean, .grape, .cleanGlass, .monochrome, .retroCooler:
            Color.white
        }
    }

    func accentText(for colorScheme: ColorScheme) -> Color {
        // Decorative accents are tuned for fills, strokes, and charts, so the same colour is not
        // always legible when it is used for text on a themed surface. These closely related
        // variants preserve each theme's identity while meeting text contrast on its background
        // and card in both appearances.
        if colorScheme == .dark {
            return switch self {
            case .classic: Color(red: 0.42, green: 0.94, blue: 0.55)
            case .citrus: Color(red: 0.98, green: 0.71, blue: 0.28)
            case .berry: Color(red: 0.98, green: 0.55, blue: 0.73)
            case .ocean: Color(red: 1.00, green: 0.58, blue: 0.43)
            case .grape: Color(red: 0.80, green: 0.68, blue: 1.00)
            case .midnight: Color(red: 0.48, green: 0.80, blue: 1.00)
            case .cleanGlass: Color(red: 0.35, green: 0.86, blue: 0.90)
            case .monochrome: Color(red: 0.82, green: 0.83, blue: 0.84)
            case .retroCooler: Color(red: 0.42, green: 0.88, blue: 0.82)
            case .highContrast: Color(red: 1.00, green: 0.84, blue: 0.20)
            }
        }

        return switch self {
        case .classic: Color(red: 0.00, green: 0.34, blue: 0.12)
        case .citrus: Color(red: 0.43, green: 0.23, blue: 0.00)
        case .berry: Color(red: 0.53, green: 0.05, blue: 0.20)
        case .ocean: Color(red: 0.56, green: 0.07, blue: 0.03)
        case .grape: Color(red: 0.38, green: 0.15, blue: 0.66)
        case .midnight: Color(red: 0.00, green: 0.31, blue: 0.61)
        case .cleanGlass: Color(red: 0.00, green: 0.32, blue: 0.35)
        case .monochrome: Color(red: 0.23, green: 0.25, blue: 0.27)
        case .retroCooler: Color(red: 0.00, green: 0.31, blue: 0.28)
        case .highContrast: Color(red: 0.30, green: 0.23, blue: 0.00)
        }
    }

    var lightPalette: SippedThemePalette {
        // Each theme supplies the same semantic colours so app views stay theme-agnostic.
        switch self {
        case .classic:
            SippedThemePalette(
                accent: accent,
                accentForeground: accentForeground,
                colorScheme: .light,
                background: Color(red: 0.920, green: 0.985, blue: 0.940),
                card: Color(red: 0.875, green: 0.965, blue: 0.905),
                elevatedCard: Color(red: 0.800, green: 0.930, blue: 0.850),
                secondaryText: Color(red: 0.36, green: 0.46, blue: 0.39),
                divider: Color(red: 0.73, green: 0.82, blue: 0.75),
                rating: Color(red: 0.78, green: 0.46, blue: 0.02),
                warning: Color(red: 0.88, green: 0.38, blue: 0.05),
                danger: Color(red: 0.86, green: 0.12, blue: 0.20),
                success: Color(red: 0.06, green: 0.62, blue: 0.22),
                favourite: Color(red: 0.83, green: 0.64, blue: 0.12),
                flavourTag: Color(red: 0.02, green: 0.45, blue: 0.74),
                flavourRating: Color(red: 0.38, green: 0.24, blue: 0.86),
                editionTag: Color(red: 0.72, green: 0.14, blue: 0.72)
            )
        case .citrus:
            SippedThemePalette(
                accent: accent,
                accentForeground: accentForeground,
                colorScheme: .light,
                background: Color(red: 1.0, green: 0.940, blue: 0.805),
                card: Color(red: 1.0, green: 0.890, blue: 0.675),
                elevatedCard: Color(red: 0.992, green: 0.810, blue: 0.500),
                secondaryText: Color(red: 0.50, green: 0.38, blue: 0.23),
                divider: Color(red: 0.86, green: 0.70, blue: 0.46),
                rating: Color(red: 0.36, green: 0.25, blue: 0.84),
                warning: Color(red: 0.78, green: 0.30, blue: 0.00),
                danger: Color(red: 0.82, green: 0.10, blue: 0.22),
                success: Color(red: 0.04, green: 0.56, blue: 0.22),
                favourite: Color(red: 0.94, green: 0.46, blue: 0.16),
                flavourTag: Color(red: 0.00, green: 0.39, blue: 0.68),
                flavourRating: Color(red: 0.48, green: 0.22, blue: 0.74),
                editionTag: Color(red: 0.76, green: 0.12, blue: 0.46)
            )
        case .berry:
            SippedThemePalette(
                accent: accent,
                accentForeground: accentForeground,
                colorScheme: .light,
                background: Color(red: 0.995, green: 0.900, blue: 0.945),
                card: Color(red: 0.975, green: 0.830, blue: 0.905),
                elevatedCard: Color(red: 0.935, green: 0.725, blue: 0.840),
                secondaryText: Color(red: 0.48, green: 0.32, blue: 0.41),
                divider: Color(red: 0.82, green: 0.61, blue: 0.72),
                rating: Color(red: 0.74, green: 0.38, blue: 0.00),
                warning: Color(red: 0.82, green: 0.33, blue: 0.05),
                danger: Color(red: 0.80, green: 0.08, blue: 0.18),
                success: Color(red: 0.02, green: 0.54, blue: 0.28),
                favourite: Color(red: 0.86, green: 0.64, blue: 0.14),
                flavourTag: Color(red: 0.00, green: 0.42, blue: 0.70),
                flavourRating: Color(red: 0.42, green: 0.24, blue: 0.82),
                editionTag: Color(red: 0.66, green: 0.12, blue: 0.58)
            )
        case .ocean:
            SippedThemePalette(
                accent: accent,
                accentForeground: accentForeground,
                colorScheme: .light,
                background: Color(red: 0.995, green: 0.928, blue: 0.878),
                card: Color(red: 0.980, green: 0.844, blue: 0.752),
                elevatedCard: Color(red: 0.950, green: 0.710, blue: 0.580),
                secondaryText: Color(red: 0.50, green: 0.30, blue: 0.24),
                divider: Color(red: 0.84, green: 0.58, blue: 0.46),
                rating: Color(red: 0.00, green: 0.42, blue: 0.70),
                warning: Color(red: 0.72, green: 0.26, blue: 0.02),
                danger: Color(red: 0.78, green: 0.10, blue: 0.14),
                success: Color(red: 0.03, green: 0.55, blue: 0.24),
                favourite: Color(red: 0.88, green: 0.62, blue: 0.16),
                flavourTag: Color(red: 0.00, green: 0.44, blue: 0.62),
                flavourRating: Color(red: 0.34, green: 0.25, blue: 0.78),
                editionTag: Color(red: 0.68, green: 0.16, blue: 0.52)
            )
        case .grape:
            SippedThemePalette(
                accent: accent,
                accentForeground: accentForeground,
                colorScheme: .light,
                background: Color(red: 0.930, green: 0.895, blue: 0.995),
                card: Color(red: 0.875, green: 0.815, blue: 0.980),
                elevatedCard: Color(red: 0.790, green: 0.695, blue: 0.945),
                secondaryText: Color(red: 0.40, green: 0.32, blue: 0.55),
                divider: Color(red: 0.68, green: 0.58, blue: 0.80),
                rating: Color(red: 0.82, green: 0.48, blue: 0.02),
                warning: Color(red: 0.86, green: 0.34, blue: 0.05),
                danger: Color(red: 0.82, green: 0.10, blue: 0.20),
                success: Color(red: 0.04, green: 0.56, blue: 0.26),
                favourite: Color(red: 0.88, green: 0.68, blue: 0.14),
                flavourTag: Color(red: 0.00, green: 0.42, blue: 0.72),
                flavourRating: Color(red: 0.48, green: 0.22, blue: 0.84),
                editionTag: Color(red: 0.72, green: 0.12, blue: 0.66)
            )
        case .midnight:
            SippedThemePalette(
                accent: accent,
                accentForeground: accentForeground,
                colorScheme: .light,
                background: Color(red: 0.850, green: 0.910, blue: 0.990),
                card: Color(red: 0.760, green: 0.855, blue: 0.975),
                elevatedCard: Color(red: 0.640, green: 0.775, blue: 0.945),
                secondaryText: Color(red: 0.28, green: 0.38, blue: 0.58),
                divider: Color(red: 0.55, green: 0.66, blue: 0.83),
                rating: Color(red: 0.78, green: 0.36, blue: 0.02),
                warning: Color(red: 0.82, green: 0.30, blue: 0.02),
                danger: Color(red: 0.82, green: 0.10, blue: 0.18),
                success: Color(red: 0.02, green: 0.52, blue: 0.30),
                favourite: Color(red: 0.84, green: 0.64, blue: 0.16),
                flavourTag: Color(red: 0.00, green: 0.38, blue: 0.68),
                flavourRating: Color(red: 0.38, green: 0.25, blue: 0.86),
                editionTag: Color(red: 0.66, green: 0.14, blue: 0.60)
            )
        case .cleanGlass:
            SippedThemePalette(
                accent: accent,
                accentForeground: accentForeground,
                colorScheme: .light,
                background: Color(red: 0.94, green: 0.98, blue: 0.99),
                card: Color(red: 0.87, green: 0.94, blue: 0.96),
                elevatedCard: Color(red: 0.76, green: 0.87, blue: 0.90),
                secondaryText: Color(red: 0.24, green: 0.34, blue: 0.37),
                divider: Color(red: 0.50, green: 0.64, blue: 0.68),
                rating: Color(red: 0.62, green: 0.34, blue: 0.00),
                warning: Color(red: 0.72, green: 0.28, blue: 0.00),
                danger: Color(red: 0.72, green: 0.05, blue: 0.14),
                success: Color(red: 0.00, green: 0.43, blue: 0.23),
                favourite: Color(red: 0.67, green: 0.46, blue: 0.00),
                flavourTag: Color(red: 0.00, green: 0.36, blue: 0.56),
                flavourRating: Color(red: 0.34, green: 0.20, blue: 0.70),
                editionTag: Color(red: 0.52, green: 0.12, blue: 0.57)
            )
        case .monochrome:
            SippedThemePalette(
                accent: accent,
                accentForeground: accentForeground,
                colorScheme: .light,
                background: Color(red: 0.95, green: 0.95, blue: 0.95),
                card: Color(red: 0.87, green: 0.88, blue: 0.89),
                elevatedCard: Color(red: 0.77, green: 0.79, blue: 0.80),
                secondaryText: Color(red: 0.25, green: 0.27, blue: 0.28),
                divider: Color(red: 0.53, green: 0.55, blue: 0.57),
                rating: Color(red: 0.35, green: 0.28, blue: 0.10),
                warning: Color(red: 0.55, green: 0.25, blue: 0.04),
                danger: Color(red: 0.62, green: 0.09, blue: 0.12),
                success: Color(red: 0.12, green: 0.39, blue: 0.20),
                favourite: Color(red: 0.43, green: 0.34, blue: 0.08),
                flavourTag: Color(red: 0.16, green: 0.32, blue: 0.43),
                flavourRating: Color(red: 0.31, green: 0.25, blue: 0.48),
                editionTag: Color(red: 0.43, green: 0.21, blue: 0.39)
            )
        case .retroCooler:
            SippedThemePalette(
                accent: accent,
                accentForeground: accentForeground,
                colorScheme: .light,
                background: Color(red: 0.98, green: 0.94, blue: 0.78),
                card: Color(red: 0.92, green: 0.88, blue: 0.68),
                elevatedCard: Color(red: 0.76, green: 0.82, blue: 0.68),
                secondaryText: Color(red: 0.29, green: 0.29, blue: 0.19),
                divider: Color(red: 0.54, green: 0.51, blue: 0.30),
                rating: Color(red: 0.70, green: 0.34, blue: 0.02),
                warning: Color(red: 0.74, green: 0.29, blue: 0.02),
                danger: Color(red: 0.72, green: 0.10, blue: 0.12),
                success: Color(red: 0.00, green: 0.42, blue: 0.31),
                favourite: Color(red: 0.68, green: 0.45, blue: 0.00),
                flavourTag: Color(red: 0.00, green: 0.36, blue: 0.43),
                flavourRating: Color(red: 0.38, green: 0.24, blue: 0.62),
                editionTag: Color(red: 0.61, green: 0.18, blue: 0.32)
            )
        case .highContrast:
            SippedThemePalette(
                accent: accent,
                accentForeground: accentForeground,
                colorScheme: .light,
                background: .white,
                card: Color(red: 0.91, green: 0.91, blue: 0.91),
                elevatedCard: Color(red: 0.79, green: 0.79, blue: 0.79),
                secondaryText: Color(red: 0.18, green: 0.18, blue: 0.18),
                divider: Color(red: 0.04, green: 0.04, blue: 0.04),
                rating: Color(red: 0.45, green: 0.20, blue: 0.00),
                warning: Color(red: 0.55, green: 0.19, blue: 0.00),
                danger: Color(red: 0.65, green: 0.00, blue: 0.05),
                success: Color(red: 0.00, green: 0.34, blue: 0.12),
                favourite: Color(red: 0.47, green: 0.31, blue: 0.00),
                flavourTag: Color(red: 0.00, green: 0.25, blue: 0.56),
                flavourRating: Color(red: 0.27, green: 0.12, blue: 0.60),
                editionTag: Color(red: 0.48, green: 0.00, blue: 0.40)
            )
        }
    }

    var darkPalette: SippedThemePalette {
        // Dark palettes are tuned separately instead of dimming light colours, which keeps contrast readable.
        switch self {
        case .classic:
            SippedThemePalette(
                accent: accent,
                accentForeground: accentForeground,
                colorScheme: .dark,
                background: Color(red: 0.015, green: 0.105, blue: 0.055),
                card: Color(red: 0.025, green: 0.155, blue: 0.080),
                elevatedCard: Color(red: 0.045, green: 0.220, blue: 0.120),
                secondaryText: Color(red: 0.68, green: 0.78, blue: 0.70),
                divider: Color(red: 0.20, green: 0.30, blue: 0.22),
                rating: Color(red: 1.00, green: 0.78, blue: 0.18),
                warning: Color(red: 1.00, green: 0.55, blue: 0.18),
                danger: Color(red: 1.00, green: 0.36, blue: 0.42),
                success: Color(red: 0.18, green: 0.88, blue: 0.36),
                favourite: Color(red: 1.00, green: 0.82, blue: 0.28),
                flavourTag: Color(red: 0.22, green: 0.76, blue: 1.00),
                flavourRating: Color(red: 0.62, green: 0.50, blue: 1.00),
                editionTag: Color(red: 1.00, green: 0.36, blue: 0.94)
            )
        case .citrus:
            SippedThemePalette(
                accent: accent,
                accentForeground: accentForeground,
                colorScheme: .dark,
                background: Color(red: 0.160, green: 0.080, blue: 0.015),
                card: Color(red: 0.235, green: 0.115, blue: 0.025),
                elevatedCard: Color(red: 0.330, green: 0.165, blue: 0.040),
                secondaryText: Color(red: 0.82, green: 0.72, blue: 0.58),
                divider: Color(red: 0.38, green: 0.27, blue: 0.13),
                rating: Color(red: 0.74, green: 0.68, blue: 1.00),
                warning: Color(red: 1.00, green: 0.56, blue: 0.20),
                danger: Color(red: 1.00, green: 0.38, blue: 0.45),
                success: Color(red: 0.20, green: 0.90, blue: 0.40),
                favourite: Color(red: 1.00, green: 0.58, blue: 0.26),
                flavourTag: Color(red: 0.24, green: 0.78, blue: 1.00),
                flavourRating: Color(red: 0.76, green: 0.56, blue: 1.00),
                editionTag: Color(red: 1.00, green: 0.42, blue: 0.78)
            )
        case .berry:
            SippedThemePalette(
                accent: accent,
                accentForeground: accentForeground,
                colorScheme: .dark,
                background: Color(red: 0.145, green: 0.035, blue: 0.095),
                card: Color(red: 0.215, green: 0.055, blue: 0.145),
                elevatedCard: Color(red: 0.310, green: 0.080, blue: 0.205),
                secondaryText: Color(red: 0.82, green: 0.68, blue: 0.76),
                divider: Color(red: 0.36, green: 0.19, blue: 0.30),
                rating: Color(red: 1.00, green: 0.74, blue: 0.24),
                warning: Color(red: 1.00, green: 0.54, blue: 0.18),
                danger: Color(red: 1.00, green: 0.36, blue: 0.46),
                success: Color(red: 0.20, green: 0.88, blue: 0.44),
                favourite: Color(red: 1.00, green: 0.80, blue: 0.28),
                flavourTag: Color(red: 0.26, green: 0.80, blue: 1.00),
                flavourRating: Color(red: 0.70, green: 0.56, blue: 1.00),
                editionTag: Color(red: 1.00, green: 0.42, blue: 0.88)
            )
        case .ocean:
            SippedThemePalette(
                accent: accent,
                accentForeground: accentForeground,
                colorScheme: .dark,
                background: Color(red: 0.140, green: 0.040, blue: 0.025),
                card: Color(red: 0.220, green: 0.070, blue: 0.040),
                elevatedCard: Color(red: 0.330, green: 0.110, blue: 0.060),
                secondaryText: Color(red: 0.86, green: 0.71, blue: 0.62),
                divider: Color(red: 0.42, green: 0.18, blue: 0.10),
                rating: Color(red: 0.32, green: 0.82, blue: 1.00),
                warning: Color(red: 1.00, green: 0.54, blue: 0.18),
                danger: Color(red: 1.00, green: 0.34, blue: 0.40),
                success: Color(red: 0.20, green: 0.88, blue: 0.40),
                favourite: Color(red: 1.00, green: 0.78, blue: 0.30),
                flavourTag: Color(red: 0.28, green: 0.82, blue: 1.00),
                flavourRating: Color(red: 0.72, green: 0.58, blue: 1.00),
                editionTag: Color(red: 1.00, green: 0.46, blue: 0.82)
            )
        case .grape:
            SippedThemePalette(
                accent: accent,
                accentForeground: accentForeground,
                colorScheme: .dark,
                background: Color(red: 0.080, green: 0.040, blue: 0.155),
                card: Color(red: 0.125, green: 0.060, blue: 0.235),
                elevatedCard: Color(red: 0.185, green: 0.090, blue: 0.340),
                secondaryText: Color(red: 0.76, green: 0.68, blue: 0.88),
                divider: Color(red: 0.31, green: 0.20, blue: 0.45),
                rating: Color(red: 1.00, green: 0.78, blue: 0.20),
                warning: Color(red: 1.00, green: 0.56, blue: 0.18),
                danger: Color(red: 1.00, green: 0.36, blue: 0.46),
                success: Color(red: 0.22, green: 0.90, blue: 0.42),
                favourite: Color(red: 1.00, green: 0.82, blue: 0.30),
                flavourTag: Color(red: 0.28, green: 0.82, blue: 1.00),
                flavourRating: Color(red: 0.76, green: 0.58, blue: 1.00),
                editionTag: Color(red: 1.00, green: 0.44, blue: 0.92)
            )
        case .midnight:
            SippedThemePalette(
                accent: accent,
                accentForeground: accentForeground,
                colorScheme: .dark,
                background: Color(red: 0.015, green: 0.035, blue: 0.120),
                card: Color(red: 0.025, green: 0.055, blue: 0.185),
                elevatedCard: Color(red: 0.040, green: 0.085, blue: 0.275),
                secondaryText: Color(red: 0.66, green: 0.76, blue: 0.92),
                divider: Color(red: 0.15, green: 0.23, blue: 0.42),
                rating: Color(red: 1.00, green: 0.68, blue: 0.22),
                warning: Color(red: 1.00, green: 0.54, blue: 0.18),
                danger: Color(red: 1.00, green: 0.36, blue: 0.44),
                success: Color(red: 0.20, green: 0.88, blue: 0.44),
                favourite: Color(red: 1.00, green: 0.80, blue: 0.30),
                flavourTag: Color(red: 0.32, green: 0.82, blue: 1.00),
                flavourRating: Color(red: 0.72, green: 0.58, blue: 1.00),
                editionTag: Color(red: 1.00, green: 0.42, blue: 0.90)
            )
        case .cleanGlass:
            SippedThemePalette(
                accent: accent,
                accentForeground: accentForeground,
                colorScheme: .dark,
                background: Color(red: 0.025, green: 0.065, blue: 0.080),
                card: Color(red: 0.045, green: 0.115, blue: 0.135),
                elevatedCard: Color(red: 0.075, green: 0.185, blue: 0.215),
                secondaryText: Color(red: 0.72, green: 0.82, blue: 0.84),
                divider: Color(red: 0.24, green: 0.38, blue: 0.41),
                rating: Color(red: 1.00, green: 0.72, blue: 0.24),
                warning: Color(red: 1.00, green: 0.55, blue: 0.20),
                danger: Color(red: 1.00, green: 0.36, blue: 0.43),
                success: Color(red: 0.20, green: 0.88, blue: 0.48),
                favourite: Color(red: 1.00, green: 0.82, blue: 0.28),
                flavourTag: Color(red: 0.25, green: 0.80, blue: 1.00),
                flavourRating: Color(red: 0.70, green: 0.58, blue: 1.00),
                editionTag: Color(red: 1.00, green: 0.45, blue: 0.90)
            )
        case .monochrome:
            SippedThemePalette(
                accent: accent,
                accentForeground: accentForeground,
                colorScheme: .dark,
                background: Color(red: 0.035, green: 0.040, blue: 0.045),
                card: Color(red: 0.095, green: 0.105, blue: 0.110),
                elevatedCard: Color(red: 0.165, green: 0.175, blue: 0.185),
                secondaryText: Color(red: 0.75, green: 0.76, blue: 0.77),
                divider: Color(red: 0.34, green: 0.35, blue: 0.36),
                rating: Color(red: 0.90, green: 0.78, blue: 0.48),
                warning: Color(red: 1.00, green: 0.64, blue: 0.28),
                danger: Color(red: 1.00, green: 0.42, blue: 0.46),
                success: Color(red: 0.42, green: 0.84, blue: 0.55),
                favourite: Color(red: 0.96, green: 0.84, blue: 0.48),
                flavourTag: Color(red: 0.56, green: 0.76, blue: 0.88),
                flavourRating: Color(red: 0.75, green: 0.66, blue: 0.90),
                editionTag: Color(red: 0.90, green: 0.64, blue: 0.84)
            )
        case .retroCooler:
            SippedThemePalette(
                accent: accent,
                accentForeground: accentForeground,
                colorScheme: .dark,
                background: Color(red: 0.035, green: 0.085, blue: 0.075),
                card: Color(red: 0.075, green: 0.145, blue: 0.125),
                elevatedCard: Color(red: 0.135, green: 0.225, blue: 0.185),
                secondaryText: Color(red: 0.81, green: 0.80, blue: 0.64),
                divider: Color(red: 0.33, green: 0.42, blue: 0.30),
                rating: Color(red: 1.00, green: 0.72, blue: 0.22),
                warning: Color(red: 1.00, green: 0.56, blue: 0.18),
                danger: Color(red: 1.00, green: 0.39, blue: 0.40),
                success: Color(red: 0.22, green: 0.89, blue: 0.58),
                favourite: Color(red: 1.00, green: 0.82, blue: 0.28),
                flavourTag: Color(red: 0.26, green: 0.84, blue: 0.84),
                flavourRating: Color(red: 0.76, green: 0.61, blue: 1.00),
                editionTag: Color(red: 1.00, green: 0.49, blue: 0.68)
            )
        case .highContrast:
            SippedThemePalette(
                accent: accent,
                accentForeground: accentForeground,
                colorScheme: .dark,
                background: .black,
                card: Color(red: 0.07, green: 0.07, blue: 0.07),
                elevatedCard: Color(red: 0.15, green: 0.15, blue: 0.15),
                secondaryText: Color(red: 0.88, green: 0.88, blue: 0.88),
                divider: .white,
                rating: Color(red: 1.00, green: 0.78, blue: 0.18),
                warning: Color(red: 1.00, green: 0.62, blue: 0.20),
                danger: Color(red: 1.00, green: 0.42, blue: 0.46),
                success: Color(red: 0.28, green: 1.00, blue: 0.46),
                favourite: Color(red: 1.00, green: 0.86, blue: 0.24),
                flavourTag: Color(red: 0.28, green: 0.84, blue: 1.00),
                flavourRating: Color(red: 0.78, green: 0.62, blue: 1.00),
                editionTag: Color(red: 1.00, green: 0.48, blue: 0.92)
            )
        }
    }

    var calendarHeatmapColor: Color {
        // The Sip Happens calendar uses a dedicated accent per theme so the tiny cells stay readable even
        // when the selected theme has a background in a similar colour family.
        switch self {
        case .classic:
            return Color(red: 0.00, green: 0.56, blue: 0.66)
        case .citrus:
            return Color(red: 0.46, green: 0.22, blue: 0.84)
        case .berry:
            return Color(red: 0.00, green: 0.57, blue: 0.78)
        case .ocean:
            return Color(red: 0.20, green: 0.68, blue: 0.28)
        case .grape:
            return Color(red: 0.92, green: 0.54, blue: 0.08)
        case .midnight:
            return Color(red: 0.98, green: 0.67, blue: 0.16)
        case .cleanGlass:
            return Color(red: 0.00, green: 0.62, blue: 0.72)
        case .monochrome:
            return Color(red: 0.62, green: 0.65, blue: 0.68)
        case .retroCooler:
            return Color(red: 0.96, green: 0.50, blue: 0.12)
        case .highContrast:
            return Color(red: 1.00, green: 0.82, blue: 0.00)
        }
    }

    func palette(for colorScheme: ColorScheme) -> SippedThemePalette {
        // Explicit previews cannot rely on semantic UserDefaults-backed colours, so they resolve
        // the requested theme directly against the visible light or dark appearance.
        colorScheme == .dark ? darkPalette : lightPalette
    }

    fileprivate static var current: SippedAppTheme {
        // Static semantic roles cannot read SwiftUI environment values, so they consult the same
        // persisted effective daily theme before falling back to the untouched manual key.
        let rawValue = DailyAppearanceController.effectiveThemeRaw()
            ?? SippedProcessDefaults.current.string(forKey: storageKey)
        return rawValue.flatMap(SippedAppTheme.init(rawValue:)) ?? .classic
    }
}

enum SippedBackgroundMotionPreference {
    static let storageKey = "sippedReduceBackgroundMotion"
}

nonisolated enum SippedBackgroundMotionExecutionContext: Equatable, Sendable {
    case production
    case isolatedUITestFrozen
    case isolatedUITestAnimated

    static func resolve(environment: [String: String]) -> Self {
        guard environment["SIPPED_UI_TESTING"] == "1" else { return .production }
        // UI tests freeze decorative motion by default. The explicit opt-in keeps one dedicated
        // journey capable of exercising the production animation without slowing every test.
        return environment["SIPPED_TEST_ANIMATED_BACKGROUND"] == "1"
            ? .isolatedUITestAnimated
            : .isolatedUITestFrozen
    }
}

nonisolated enum SippedBackgroundMotionPolicy {
    static func shouldAnimate(
        reduceBackgroundMotion: Bool,
        accessibilityReduceMotion: Bool,
        reduceTransparency: Bool,
        executionContext: SippedBackgroundMotionExecutionContext
    ) -> Bool {
        // User and accessibility choices always win, including in the opt-in animated UI test.
        // Hidden reduced-transparency blobs also need no render loop or XCTest activity.
        guard !reduceBackgroundMotion,
              !accessibilityReduceMotion,
              !reduceTransparency else { return false }
        return executionContext != .isolatedUITestFrozen
    }
}

private struct SippedBackgroundMotionExecutionContextKey: EnvironmentKey {
    static let defaultValue = SippedBackgroundMotionExecutionContext.production
}

extension EnvironmentValues {
    var sippedBackgroundMotionExecutionContext: SippedBackgroundMotionExecutionContext {
        get { self[SippedBackgroundMotionExecutionContextKey.self] }
        set { self[SippedBackgroundMotionExecutionContextKey.self] = newValue }
    }
}

enum SippedImageTintPreference {
    static let enabledStorageKey = "sippedImageTintEnabled"
    static let intensityStorageKey = "sippedImageTintIntensity"
    static let snappedIntensityPoints: [Double] = [0.25, 0.5, 0.75]
    private static let snapThreshold: Double = 0.04

    static func normalizedIntensity(_ rawValue: Double) -> Double {
        min(max(rawValue, 0), 1)
    }

    static func snappedIntensity(for rawValue: Double) -> Double {
        let normalized = normalizedIntensity(rawValue)

        // The slider stays fluid across the whole range, but gently magnetises to the major
        // quarter stops when the user gets close enough to them.
        if let snappedPoint = snappedIntensityPoints.min(by: {
            abs($0 - normalized) < abs($1 - normalized)
        }),
            abs(snappedPoint - normalized) <= snapThreshold
        {
            return snappedPoint
        }

        return normalized
    }

    static func tintScale(for rawValue: Double) -> Double {
        0.5 + snappedIntensity(for: rawValue)
    }

    static func cacheSignature(theme: SippedAppTheme, isEnabled: Bool, intensity: Double) -> String? {
        guard isEnabled else { return nil }

        // Quantise the slider before building cache keys so tiny floating-point drift does not
        // create a huge number of near-identical variants on disk.
        let quantizedIntensity = Int((snappedIntensity(for: intensity) * 1000).rounded())
        return "\(theme.rawValue)-\(quantizedIntensity)"
    }
}

nonisolated enum SippedShareCardAppearanceMode: String, CaseIterable, Identifiable, Hashable, Sendable {
    case light
    case dark

    static let storageKey = "sippedShareCardAppearanceMode"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var colorScheme: ColorScheme {
        switch self {
        case .light: .light
        case .dark: .dark
        }
    }
}

struct SippedShareCardStyle: Equatable {
    static let themeStorageKey = "sippedShareCardTheme"

    let theme: SippedAppTheme
    let appearance: SippedShareCardAppearanceMode

    static var current: SippedShareCardStyle {
        // Share cards have their own saved style so exports can use any theme without changing the app chrome.
        let themeRawValue = SippedProcessDefaults.current.string(forKey: themeStorageKey)
        let modeRawValue = SippedProcessDefaults.current.string(
            forKey: SippedShareCardAppearanceMode.storageKey)
        return SippedShareCardStyle(
            theme: themeRawValue.flatMap(SippedAppTheme.init(rawValue:)) ?? SippedAppTheme.current,
            appearance: modeRawValue.flatMap(SippedShareCardAppearanceMode.init(rawValue:)) ?? .dark
        )
    }

    var palette: SippedThemePalette {
        theme.palette(for: appearance.colorScheme)
    }

    func semanticColor(_ role: SippedThemeColor.Role) -> Color {
        // Export cards intentionally resolve semantic tokens against their explicit saved style,
        // not the live view environment, so generated images remain reproducible.
        SippedThemeColor(role).resolvedColor(theme: theme, scheme: appearance.colorScheme)
    }

    var primaryText: Color {
        appearance == .dark
            ? Color(red: 0.98, green: 0.99, blue: 1.00)
            : Color(red: 0.08, green: 0.10, blue: 0.09)
    }

    var mutedText: Color {
        primaryText.opacity(0.70)
    }

    var subtleText: Color {
        primaryText.opacity(0.58)
    }

    var overlaySurface: Color {
        primaryText.opacity(appearance == .dark ? 0.10 : 0.16)
    }

    var elevatedSurface: Color {
        appearance == .dark ? Color.white.opacity(0.08) : Color.white.opacity(0.48)
    }

    var surfaceStroke: Color {
        primaryText.opacity(appearance == .dark ? 0.18 : 0.13)
    }

    var strongSurfaceStroke: Color {
        primaryText.opacity(appearance == .dark ? 0.28 : 0.20)
    }

    var shadow: Color {
        Color.black.opacity(appearance == .dark ? 0.34 : 0.18)
    }

    func foreground(for color: Color) -> Color {
        // Bright share-card accents need dark text in the light citrus/blue themes, while deep accents keep white readable.
        theme.accentForeground
    }
}

struct SippedThemePalette {
    let accent: Color
    let accentForeground: Color
    let colorScheme: ColorScheme
    let background: Color
    let card: Color
    let elevatedCard: Color
    let secondaryText: Color
    let divider: Color
    // These semantic accents are tuned per theme so charts, ratings, and tags do not disappear into similar backgrounds.
    let rating: Color
    let warning: Color
    let danger: Color
    let success: Color
    let favourite: Color
    let flavourTag: Color
    let flavourRating: Color
    let editionTag: Color

    init(
        accent: Color,
        accentForeground: Color,
        colorScheme: ColorScheme,
        background: Color,
        card: Color,
        elevatedCard: Color,
        secondaryText: Color,
        divider: Color,
        rating: Color,
        warning: Color,
        danger: Color,
        success: Color,
        favourite: Color,
        flavourTag: Color,
        flavourRating: Color,
        editionTag: Color
    ) {
        self.accent = accent
        self.accentForeground = accentForeground
        self.colorScheme = colorScheme
        self.background = background
        self.card = card
        self.elevatedCard = elevatedCard
        self.secondaryText = secondaryText
        self.divider = divider
        self.rating = rating
        self.warning = warning
        self.danger = danger
        self.success = success
        self.favourite = favourite
        self.flavourTag = flavourTag
        self.flavourRating = flavourRating
        self.editionTag = editionTag
    }

    func mixed(with destination: SippedThemePalette, by progress: Double) -> Self {
        let fraction = min(max(progress, 0), 1)
        // Every stored palette role shares one perceptual interpolation. Derived roles below then
        // preserve their established opacity and contrast relationships throughout the transition.
        return SippedThemePalette(
            accent: accent.mix(with: destination.accent, by: fraction, in: .perceptual),
            accentForeground: accentForeground.mix(
                with: destination.accentForeground,
                by: fraction,
                in: .perceptual
            ),
            colorScheme: destination.colorScheme,
            background: background.mix(with: destination.background, by: fraction, in: .perceptual),
            card: card.mix(with: destination.card, by: fraction, in: .perceptual),
            elevatedCard: elevatedCard.mix(
                with: destination.elevatedCard,
                by: fraction,
                in: .perceptual
            ),
            secondaryText: secondaryText.mix(
                with: destination.secondaryText,
                by: fraction,
                in: .perceptual
            ),
            divider: divider.mix(with: destination.divider, by: fraction, in: .perceptual),
            rating: rating.mix(with: destination.rating, by: fraction, in: .perceptual),
            warning: warning.mix(with: destination.warning, by: fraction, in: .perceptual),
            danger: danger.mix(with: destination.danger, by: fraction, in: .perceptual),
            success: success.mix(with: destination.success, by: fraction, in: .perceptual),
            favourite: favourite.mix(with: destination.favourite, by: fraction, in: .perceptual),
            flavourTag: flavourTag.mix(with: destination.flavourTag, by: fraction, in: .perceptual),
            flavourRating: flavourRating.mix(
                with: destination.flavourRating,
                by: fraction,
                in: .perceptual
            ),
            editionTag: editionTag.mix(with: destination.editionTag, by: fraction, in: .perceptual)
        )
    }

    // These derived semantic roles complete the base-theme contract. Keeping them on the palette
    // means shared views never branch on theme identifiers, while every light/dark variant remains
    // a complete immutable value that is cheap to cache and preview.
    var secondaryAccent: Color { flavourTag }
    var groupedBackground: Color { card }
    var primaryText: Color {
        colorScheme == .dark
            ? Color(red: 0.97, green: 0.98, blue: 0.99)
            : Color(red: 0.07, green: 0.08, blue: 0.08)
    }
    var accessibleSecondaryText: Color {
        // Supporting copy must remain readable on every themed surface. The existing semantic
        // colours remain available for decorative marks; text uses this deliberately neutral ink.
        colorScheme == .dark
            ? Color(red: 0.82, green: 0.83, blue: 0.84)
            : Color(red: 0.24, green: 0.25, blue: 0.25)
    }
    var border: Color { divider }
    var wishlist: Color { rating }
    var selected: Color { accent }
    var disabled: Color { secondaryText.opacity(0.58) }
    var fridgeFrame: Color { elevatedCard }
    var fridgeInterior: Color { background }
    var fridgeGlass: Color { Color.white.opacity(colorScheme == .dark ? 0.12 : 0.30) }
    var fridgeShelf: Color { divider }
    var buttonBackground: Color { accent }
    var buttonForeground: Color { accentForeground }
}

struct SippedThemeBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.accessibilityReduceTransparency) private var accessibilityReduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.sippedAccessibilityOverride) private var accessibilityOverride
    @Environment(\.sippedBackgroundMotionExecutionContext) private var backgroundMotionExecutionContext
    @Environment(\.sippedThemeResolution) private var themeResolution
    @Environment(\.sippedThemePresentationPalette) private var presentationPalette
    @AppStorage(SippedBackgroundMotionPreference.storageKey) private var reduceBackgroundMotion: Bool = false
    let theme: SippedAppTheme?
    let animatesThemeChanges: Bool
    @State private var isAnimatingBlobs = false

    init(theme: SippedAppTheme? = nil, animatesThemeChanges: Bool = true) {
        self.theme = theme
        self.animatesThemeChanges = animatesThemeChanges
    }

    private var activeTheme: SippedAppTheme {
        // Explicit wardrobe previews can override the environment without changing the live app.
        theme ?? themeResolution.theme
    }

    private var activePalette: SippedThemePalette {
        theme == nil ? presentationPalette.palette(for: colorScheme) : activeTheme.palette(for: colorScheme)
    }

    private var backgroundColor: Color {
        activePalette.background
    }

    private var elevatedColor: Color {
        activePalette.elevatedCard
    }

    private var accentColor: Color {
        activePalette.accent
    }

    private var shouldAnimateBlobs: Bool {
        SippedBackgroundMotionPolicy.shouldAnimate(
            reduceBackgroundMotion: reduceBackgroundMotion,
            accessibilityReduceMotion: effectiveReduceMotion,
            reduceTransparency: effectiveReduceTransparency,
            executionContext: backgroundMotionExecutionContext
        )
    }

    private var blobProgress: CGFloat {
        isAnimatingBlobs ? 1 : 0
    }

    private var blobOpacityBoost: Double {
        // Dark mode needs a softer layer because bright translucent colours stand out faster on deep backgrounds.
        colorScheme == .dark ? 0.82 : 1.0
    }

    private var surfaceContrastBoost: Double {
        effectiveColorSchemeContrast == .increased ? 0.18 : 0
    }

    private var effectiveColorSchemeContrast: ColorSchemeContrast {
        accessibilityOverride.increasedContrast.map { $0 ? .increased : .standard }
            ?? colorSchemeContrast
    }

    private var effectiveReduceTransparency: Bool {
        accessibilityOverride.reduceTransparency ?? accessibilityReduceTransparency
    }

    private var effectiveReduceMotion: Bool {
        accessibilityOverride.reduceMotion ?? accessibilityReduceMotion
    }

    var body: some View {
        ZStack {
            // The base gradient mirrors the loading screen so each theme keeps the same atmosphere after launch.
            LinearGradient(
                colors: [
                    backgroundColor,
                    elevatedColor,
                    accentColor.opacity(effectiveReduceTransparency ? 0.28 : 0.55),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // A radial accent pushes the selected theme colour into the upper corner without flattening the whole screen.
            RadialGradient(
                colors: [
                    accentColor.opacity(effectiveReduceTransparency ? 0.18 : 0.35),
                    Color.clear,
                ],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 420
            )

            // A subtle dark wash keeps foreground cards and text readable across the brighter palettes.
            LinearGradient(
                colors: [
                    Color.black.opacity(0.34 + surfaceContrastBoost),
                    Color.black.opacity(0.16 + surfaceContrastBoost),
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            backgroundBlobs
        }
        .ignoresSafeArea()
        .animation(
            // Environment-driven navigation colours are already display-linked by their scope.
            // Keep implicit animation only for explicit wardrobe previews to avoid blending an
            // already-interpolated frame for a second time.
            theme != nil && animatesThemeChanges && !effectiveReduceMotion
                ? SippedThemeTransitionPolicy.animation(
                    for: .animated(duration: SippedThemeTransitionPolicy.duration)
                )
                : nil,
            value: activeTheme.rawValue
        )
        .onAppear(perform: syncBlobAnimationState)
        .onChange(of: shouldAnimateBlobs) {
            syncBlobAnimationState()
        }
        .onDisappear {
            // Resetting the phase keeps the next appearance from snapping mid-animation when motion is disabled.
            isAnimatingBlobs = false
        }
        .overlay(alignment: .topLeading) {
            backgroundMotionUITestMarker
        }
    }

    @ViewBuilder
    private var backgroundMotionUITestMarker: some View {
        #if DEBUG
        if backgroundMotionExecutionContext != .production,
           ProcessInfo.processInfo.environment[
               "SIPPED_TEST_BACKGROUND_MOTION_MARKER"
           ] == "1" {
            // The marker is opt-in test transport. Keeping it out of ordinary UI-test launches
            // preserves their production accessibility tree while this suite can inspect motion.
            Text("Ambient background motion")
                .font(.system(size: 1))
                .frame(width: 1, height: 1)
                .opacity(0.01)
                .allowsHitTesting(false)
                .accessibilityIdentifier("sipped.background.motion")
                .accessibilityValue(
                    shouldAnimateBlobs && isAnimatingBlobs ? "animated" : "frozen"
                )
        }
        #endif
    }

    @ViewBuilder
    private var backgroundBlobs: some View {
        GeometryReader { proxy in
            // Reduce Transparency removes blurred decorative layers entirely; the opaque semantic
            // gradient still communicates the selected theme without visual haze.
            if !effectiveReduceTransparency && (shouldAnimateBlobs || !isAnimatingBlobs) {
                let progress = blobProgress
                ZStack {
                    forEachBlob(proxy.size, progress: progress)
                }
                .saturation(1.12)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder
    private func forEachBlob(_ size: CGSize, progress: CGFloat) -> some View {
        ForEach(backgroundBlobSpecs, id: \.id) { spec in
            let x = lerp(spec.startX, spec.endX, progress) * size.width
            let y = lerp(spec.startY, spec.endY, progress) * size.height
            let scale = lerp(spec.startScale, spec.endScale, progress)
            let opacity = spec.opacity * blobOpacityBoost

            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            spec.color.opacity(opacity),
                            spec.color.opacity(opacity * 0.58),
                            Color.clear,
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: spec.diameter * 0.5
                    )
                )
                .frame(width: spec.diameter, height: spec.diameter)
                .blur(radius: spec.diameter * 0.055)
                .scaleEffect(scale)
                .position(x: x, y: y)
        }
    }

    private var backgroundBlobSpecs: [SippedBackgroundBlobSpec] {
        // The blobs use accent and semantic theme colours instead of background-adjacent colours, so they stay visible in every theme.
        [
            SippedBackgroundBlobSpec(
                id: "accent-top-left",
                color: accentColor,
                diameter: 520,
                startX: 0.02,
                startY: 0.10,
                endX: 0.18,
                endY: 0.03,
                startScale: 0.96,
                endScale: 1.08,
                opacity: 0.46
            ),
            SippedBackgroundBlobSpec(
                id: "flavour-top-right",
                color: activePalette.flavourTag,
                diameter: 460,
                startX: 0.96,
                startY: 0.18,
                endX: 0.78,
                endY: 0.30,
                startScale: 1.00,
                endScale: 0.98,
                opacity: 0.34
            ),
            SippedBackgroundBlobSpec(
                id: "rating-bottom",
                color: activePalette.rating,
                diameter: 560,
                startX: 0.26,
                startY: 0.96,
                endX: 0.44,
                endY: 0.84,
                startScale: 0.98,
                endScale: 1.08,
                opacity: 0.32
            ),
            SippedBackgroundBlobSpec(
                id: "edition-center",
                color: activePalette.editionTag,
                diameter: 360,
                startX: 0.56,
                startY: 0.42,
                endX: 0.64,
                endY: 0.54,
                startScale: 0.92,
                endScale: 1.04,
                opacity: 0.28
            ),
        ]
    }

    private func syncBlobAnimationState() {
        if shouldAnimateBlobs {
            guard !isAnimatingBlobs else { return }
            // A single forever animation is enough because the phase is only nudged between two soft states.
            withAnimation(.easeInOut(duration: 24).repeatForever(autoreverses: true)) {
                isAnimatingBlobs = true
            }
        } else {
            isAnimatingBlobs = false
        }
    }

    private func lerp(_ start: CGFloat, _ end: CGFloat, _ progress: CGFloat) -> CGFloat {
        start + ((end - start) * progress)
    }
}

private struct SippedBackgroundBlobSpec {
    let id: String
    let color: Color
    let diameter: CGFloat
    let startX: CGFloat
    let startY: CGFloat
    let endX: CGFloat
    let endY: CGFloat
    let startScale: CGFloat
    let endScale: CGFloat
    let opacity: Double
}

struct SippedShareCardBackground: View {
    let style: SippedShareCardStyle

    init(style: SippedShareCardStyle = .current) {
        self.style = style
    }

    var body: some View {
        ZStack {
            // Share cards render from their own saved style so exports can differ from the live app appearance.
            LinearGradient(
                colors: [
                    style.palette.background,
                    style.palette.card,
                    style.theme.accent.opacity(style.appearance == .dark ? 0.42 : 0.32),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            RadialGradient(
                colors: [
                    style.palette.flavourTag.opacity(style.appearance == .dark ? 0.24 : 0.18),
                    Color.clear,
                ],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 380
            )

            RadialGradient(
                colors: [
                    style.palette.rating.opacity(style.appearance == .dark ? 0.20 : 0.16),
                    Color.clear,
                ],
                center: .bottomLeading,
                startRadius: 30,
                endRadius: 420
            )

            LinearGradient(
                colors: [
                    Color.black.opacity(style.appearance == .dark ? 0.28 : 0.08),
                    Color.black.opacity(style.appearance == .dark ? 0.16 : 0.04),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}

extension Color {
    static var monsterGreen: Color {
        SippedAppTheme.current.accent
    }

    static var monsterPrimaryText: Color {
        // Primary copy uses appearance-aware contrast so themed surfaces can still carry readable text.
        appearanceColor(
            light: Color(red: 0.09, green: 0.11, blue: 0.10),
            dark: Color(red: 0.97, green: 0.98, blue: 0.99)
        )
    }

    static var monsterInverseText: Color {
        // Inverse text is used on tinted hero cards, badges, and overlays that sit above the main theme surfaces.
        appearanceColor(
            light: Color.white,
            dark: Color(red: 0.98, green: 0.99, blue: 1.00)
        )
    }

    static var monsterOnAccent: Color {
        // Accent chips need their own foreground colour because some themes use deep berry/grape accents and
        // others use bright citrus or blue accents.
        return SippedAppTheme.current.accentForeground
    }

    static var successGreen: Color {
        themedColor(\.success)
    }

    static var monsterFavourite: Color {
        // Favourites use their own accent so they can read as collectible highlights instead of error/destructive UI.
        themedColor(\.favourite)
    }

    static var monsterOnFavourite: Color {
        // Favourite accents intentionally stay warm and bright across themes, so a dark foreground keeps icons legible.
        Color(red: 0.12, green: 0.09, blue: 0.04)
    }

    static var statOrange: Color {
        themedColor(\.warning)
    }

    static var statYellow: Color {
        themedColor(\.rating)
    }

    static var statRed: Color {
        themedColor(\.danger)
    }

    static var statMint: Color {
        themedColor(\.success)
    }

    static var flavourTag: Color {
        themedColor(\.flavourTag)
    }

    static var flavourRating: Color {
        themedColor(\.flavourRating)
    }

    static var editionTag: Color {
        themedColor(\.editionTag)
    }

    static var calendarHeatmap: Color {
        // This gives screens a single place to ask for the calendar accent without exposing theme internals.
        SippedAppTheme.current.calendarHeatmapColor
    }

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

    static var monsterSurfaceStroke: Color {
        // Shared card and chip outlines stay subtle, but still theme-aware, by deriving from the primary text tone.
        monsterPrimaryText.opacity(0.10)
    }

    static var monsterSurfaceStrokeStrong: Color {
        monsterPrimaryText.opacity(0.18)
    }

    static var monsterOverlaySurface: Color {
        // Overlay fills are used by share cards and image placeholders that need a translucent panel above gradients.
        monsterInverseText.opacity(0.08)
    }

    static var monsterInverseMutedText: Color {
        monsterInverseText.opacity(0.72)
    }

    static var monsterShadow: Color {
        appearanceColor(
            light: Color.black,
            dark: Color.black
        )
    }

    private static func themedColor(_ keyPath: KeyPath<SippedThemePalette, Color>) -> Color {
        #if canImport(UIKit)
            Color(
                UIColor { traits in
                    let palette =
                        traits.userInterfaceStyle == .dark
                        ? SippedAppTheme.current.darkPalette
                        : SippedAppTheme.current.lightPalette
                    return UIColor(palette[keyPath: keyPath])
                })
        #elseif canImport(AppKit)
            Color(
                nsColor: NSColor(name: nil) { appearance in
                    let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                    let palette =
                        isDark ? SippedAppTheme.current.darkPalette : SippedAppTheme.current.lightPalette
                    return NSColor(palette[keyPath: keyPath])
                })
        #else
            SippedAppTheme.current.lightPalette[keyPath: keyPath]
        #endif
    }

    private static func appearanceColor(light: Color, dark: Color) -> Color {
        #if canImport(UIKit)
            Color(
                UIColor { traits in
                    traits.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light)
                })
        #elseif canImport(AppKit)
            Color(
                nsColor: NSColor(name: nil) { appearance in
                    let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                    return NSColor(isDark ? dark : light)
                })
        #else
            light
        #endif
    }
}

extension View {

    func sippedScreenBackground(theme: SippedAppTheme? = nil) -> some View {
        // Applying the shared backdrop through a modifier keeps full-screen views consistent with the loading screen.
        background(SippedThemeBackground(theme: theme))
    }

    func sippedThemeResponsive() -> some View {
        modifier(SippedThemeResponsiveModifier())
    }

    func sippedCardStyle(
        cornerRadius: CGFloat = 18,
        fill: SippedThemeColor = .card,
        stroke: SippedThemeColor = .surfaceStroke
    ) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(stroke, lineWidth: 1)
            )
            .sippedThemeResponsive()
    }

    func sippedGlassCardStyle(cornerRadius: CGFloat = 18) -> some View {
        // Expedition surfaces reuse one translucent treatment so every theme keeps its own palette underneath.
        background(
            SippedThemeColor.card.opacity(0.72), in: RoundedRectangle(cornerRadius: cornerRadius)
        )
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(SippedThemeColor.strongSurfaceStroke.opacity(0.8), lineWidth: 1)
        )
        .sippedThemeResponsive()
    }

    @ViewBuilder
    func sippedScrollableBottomInset(_ clearance: CGFloat = 0) -> some View {
        #if os(iOS)
            // A transparent safe-area inset reduces the scroll viewport, so meaningful controls do
            // not render underneath the floating tab bar while the themed backdrop remains visible.
            safeAreaInset(edge: .bottom, spacing: 0) {
                Color.clear
                    .frame(height: max(0, clearance))
                    .accessibilityHidden(true)
            }
        #else
            // macOS has no floating tab bar; retain only a caller's explicit trailing breathing room.
            safeAreaPadding(.bottom, max(0, clearance))
        #endif
    }

    func sippedTextFieldStyle(cornerRadius: CGFloat = 10) -> some View {
        // Text inputs use a themed surface instead of the stock white/black field chrome so they match
        // the rest of the app in both light and dark appearances.
        self
            .textFieldStyle(.plain)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .foregroundStyle(SippedThemeColor.primaryText)
            .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(SippedThemeColor.strongSurfaceStroke, lineWidth: 1)
            )
            .sippedThemeTint()
            .sippedThemeResponsive()
    }

    func sippedPrimaryAction() -> some View {
        // Primary actions use the strongest accent treatment so they never read as disabled.
        buttonStyle(SippedCapsuleButtonStyle(kind: .primary))
    }

    func sippedSecondaryAction() -> some View {
        // Secondary actions keep the glassy surface but add a real outline and minimum hit target.
        buttonStyle(SippedCapsuleButtonStyle(kind: .secondary))
    }

    func sippedDestructiveAction() -> some View {
        // Destructive actions keep the same shape language while switching to the danger semantic colour.
        buttonStyle(SippedCapsuleButtonStyle(kind: .destructive))
    }

    func sippedPressableCard() -> some View {
        // Collection and result cards get a tiny tactile response without changing their layout.
        buttonStyle(SippedPressableCardButtonStyle())
    }
}

enum SippedActionKind {
    case primary
    case secondary
    case destructive
}

struct SippedCapsuleButtonStyle: ButtonStyle {
    let kind: SippedActionKind
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.sippedThemePresentationPalette) private var presentationPalette
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.bold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .frame(minHeight: 44)
            .background(background, in: Capsule())
            .overlay(Capsule().stroke(stroke, lineWidth: strokeWidth))
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed && isEnabled ? 0.97 : 1)
            .animation(.spring(response: 0.18, dampingFraction: 0.78), value: configuration.isPressed)
            .sippedThemeResponsive()
    }

    private var foreground: Color {
        guard isEnabled else { return resolved(.secondaryText) }
        switch kind {
        case .primary:
            return resolved(.buttonForeground)
        case .secondary:
            return resolved(.primaryText)
        case .destructive:
            return resolved(.danger)
        }
    }

    private var background: Color {
        guard isEnabled else { return resolved(.disabledBackground) }
        switch kind {
        case .primary:
            return resolved(.buttonBackground)
        case .secondary:
            return resolved(.elevatedCard).opacity(0.86)
        case .destructive:
            return resolved(.danger).opacity(0.13)
        }
    }

    private var stroke: Color {
        guard isEnabled else { return resolved(.surfaceStroke) }
        switch kind {
        case .primary:
            return resolved(.accent).opacity(0.9)
        case .secondary:
            return resolved(.strongSurfaceStroke)
        case .destructive:
            return resolved(.danger).opacity(0.55)
        }
    }

    // ButtonStyle requires concrete Colors for its stored style decisions, so resolve the
    // semantic role from the nearest brand-aware theme environment at render time.
    private func resolved(_ role: SippedThemeColor.Role) -> Color {
        SippedThemeColor(role).resolvedColor(
            presentation: presentationPalette,
            scheme: colorScheme
        )
    }

    private var strokeWidth: CGFloat {
        kind == .primary ? 0 : 1.25
    }
}

struct SippedPressableCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .brightness(configuration.isPressed ? -0.025 : 0)
            .animation(.spring(response: 0.18, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

enum SippedHaptics {
    static func selection() {
        #if canImport(UIKit)
            UISelectionFeedbackGenerator().selectionChanged()
        #endif
    }

    static func impact(_ style: ImpactStyle = .light) {
        #if canImport(UIKit)
            UIImpactFeedbackGenerator(style: style.uiKitStyle).impactOccurred()
        #endif
    }

    static func notification(_ type: NotificationType) {
        #if canImport(UIKit)
            UINotificationFeedbackGenerator().notificationOccurred(type.uiKitType)
        #endif
    }

    enum ImpactStyle {
        case light
        case medium

        #if canImport(UIKit)
            var uiKitStyle: UIImpactFeedbackGenerator.FeedbackStyle {
                switch self {
                case .light: .light
                case .medium: .medium
                }
            }
        #endif
    }

    enum NotificationType {
        case success
        case warning

        #if canImport(UIKit)
            var uiKitType: UINotificationFeedbackGenerator.FeedbackType {
                switch self {
                case .success: .success
                case .warning: .warning
                }
            }
        #endif
    }
}

private struct SippedThemeResponsiveModifier: ViewModifier {
    @Environment(\.sippedThemeResolution) private var themeResolution

    func body(content: Content) -> some View {
        let _ = themeResolution.resolvedThemeID
        // Feature boundaries inject resolution once; legacy semantic components observe only that
        // environment value instead of subscribing separately to process-wide preferences.
        content
    }
}
