import SwiftUI
import XCTest

#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

@testable import Sipped

final class BaseThemeTests: XCTestCase {
  func testDailyAppearanceUsesAnAvailableSystemSymbol() {
    // Settings must use a symbol that resolves on every supported Apple runtime so SwiftUI does
    // not substitute an empty square or emit the missing-symbol fault found during the audit.
    #if canImport(AppKit)
    XCTAssertNotNil(
      NSImage(
        systemSymbolName: AppearanceSettingsSymbols.dailyRandom,
        accessibilityDescription: nil
      )
    )
    #else
    XCTAssertNotNil(UIImage(systemName: AppearanceSettingsSymbols.dailyRandom))
    #endif
  }

  func testCatalogueShipsExactlyTenStableUniqueThemesInWardrobeOrder() {
    let expectedRawIDs = [
      "classic", "citrus", "berry", "ocean", "grape", "midnight",
      "clean-glass", "monochrome", "retro-cooler", "high-contrast",
    ]

    XCTAssertEqual(ThemeID.ordered.map(\.rawValue), expectedRawIDs)
    XCTAssertEqual(Set(ThemeID.ordered).count, 10)
    XCTAssertEqual(SippedAppTheme.allCases.map(\.rawValue), expectedRawIDs)
    XCTAssertEqual(SippedThemeCatalogue.definitions.map(\.id), ThemeID.ordered)
    XCTAssertEqual(SippedThemeCatalogue.selectableThemeIDs, ThemeID.ordered)
  }

  func testLegacyRawIDsKeepTheirReleaseNames() {
    let legacyNames = [
      "classic": "Classic Sipped",
      "citrus": "Bright Store",
      "berry": "Berry Pop",
      "ocean": "Ember",
      "grape": "Neon Grape",
      "midnight": "Midnight",
    ]

    for (rawID, expectedName) in legacyNames {
      XCTAssertEqual(SippedAppTheme(rawValue: rawID)?.title, expectedName)
    }
  }

  func testEveryDefinitionHasAccessibleMetadataAndAvailableState() {
    for definition in SippedThemeCatalogue.definitions {
      XCTAssertFalse(definition.displayName.isEmpty)
      XCTAssertFalse(definition.accessibilityDescription.isEmpty)
      XCTAssertTrue(definition.availability.isSelectable)
      XCTAssertGreaterThanOrEqual(definition.decoration.reflectionOpacity, 0)
      XCTAssertLessThanOrEqual(definition.decoration.reflectionOpacity, 1)
    }

    XCTAssertTrue(SippedThemeAvailability.experimental.isSelectable)
    XCTAssertFalse(
      SippedThemeAvailability.platformUnavailable(reason: "Unavailable here").isSelectable)
    XCTAssertFalse(SippedThemeAvailability.retired(replacement: .classic).isSelectable)
  }

  func testRetiredThemeResolvesWithoutMutatingRequestedIdentity() {
    let retired = ThemeID(rawValue: "sipped-original-beta")
    let resolution = SippedThemeResolver.resolve(
      mode: .constant,
      globalThemeID: retired,
      context: .global,
      preferences: .defaultDocument()
    )

    XCTAssertEqual(resolution.requestedThemeID, retired)
    XCTAssertEqual(resolution.resolvedThemeID, .classic)
    XCTAssertEqual(resolution.fallbackReason, .retiredGlobalTheme)
  }

  @MainActor
  func testPrimaryTextAndButtonsMeetNormalTextContrastInBothAppearances() throws {
    for theme in SippedAppTheme.allCases {
      for scheme in [ColorScheme.light, .dark] {
        let palette = theme.palette(for: scheme)
        XCTAssertGreaterThanOrEqual(
          try contrast(palette.primaryText, palette.background),
          4.5,
          "\(theme.title) primary text on background in \(scheme)"
        )
        XCTAssertGreaterThanOrEqual(
          try contrast(palette.primaryText, palette.card),
          4.5,
          "\(theme.title) primary text on card in \(scheme)"
        )
        XCTAssertGreaterThanOrEqual(
          try contrast(palette.buttonForeground, palette.buttonBackground),
          4.5,
          "\(theme.title) primary button in \(scheme)"
        )
      }
    }
  }

  @MainActor
  func testSupportingAndAccentTextMeetNormalTextContrastOnThemedSurfaces() throws {
    for theme in SippedAppTheme.allCases {
      for scheme in [ColorScheme.light, .dark] {
        let palette = theme.palette(for: scheme)
        let surfaces = [
          ("background", palette.background),
          ("card", palette.card),
          ("elevated card", palette.elevatedCard),
        ]
        let foregrounds: [(String, Color)] = [
          ("secondary", palette.accessibleSecondaryText),
          ("accent", theme.accentText(for: scheme)),
          ("success", SippedThemeColor.successText.resolvedColor(theme: theme, scheme: scheme)),
          ("warning", SippedThemeColor.warningText.resolvedColor(theme: theme, scheme: scheme)),
          ("danger", SippedThemeColor.dangerText.resolvedColor(theme: theme, scheme: scheme)),
          ("rating", SippedThemeColor.ratingText.resolvedColor(theme: theme, scheme: scheme)),
          ("flavour tag", SippedThemeColor.flavourTagText.resolvedColor(theme: theme, scheme: scheme)),
          ("edition tag", SippedThemeColor.editionTagText.resolvedColor(theme: theme, scheme: scheme)),
        ]

        // These semantic roles are used for normal-sized labels and supporting copy throughout
        // the app, so every combination must meet the WCAG normal-text threshold.
        for (foregroundName, foreground) in foregrounds {
          for (surfaceName, surface) in surfaces {
            XCTAssertGreaterThanOrEqual(
              try contrast(foreground, surface),
              4.5,
              "\(theme.title) \(foregroundName) text on \(surfaceName) in \(scheme)"
            )
          }
        }
      }
    }
  }

  @MainActor
  func testEverySemanticRoleResolvesForEveryPalette() throws {
    let roles: [SippedThemeColor.Role] = [
      .accent, .accentText, .successText, .warningText, .dangerText, .ratingText,
      .flavourTagText, .editionTagText, .secondaryAccent, .primaryText, .secondaryText, .background,
      .groupedBackground, .card, .elevatedCard, .border, .favourite, .wishlist,
      .selected, .selectedForeground, .disabled, .disabledBackground, .focusIndicator,
      .fridgeFrame, .fridgeInterior, .fridgeGlass, .fridgeShelf, .fridgeReflection,
      .buttonBackground, .buttonForeground, .danger, .warning, .success,
    ]

    for theme in SippedAppTheme.allCases {
      for scheme in [ColorScheme.light, .dark] {
        for role in roles {
          let components = try rgba(
            SippedThemeColor(role).resolvedColor(theme: theme, scheme: scheme))
          XCTAssertTrue(components.allSatisfy(\.isFinite), "\(theme.title) \(role)")
        }
      }
    }
  }

  @MainActor
  private func contrast(_ foreground: Color, _ background: Color) throws -> Double {
    let first = try rgba(foreground)
    let second = try rgba(background)
    let lighter = max(luminance(first), luminance(second))
    let darker = min(luminance(first), luminance(second))
    return (lighter + 0.05) / (darker + 0.05)
  }

  @MainActor
  private func rgba(_ color: Color) throws -> [Double] {
    #if canImport(AppKit)
    let converted = try XCTUnwrap(NSColor(color).usingColorSpace(.sRGB))
    return [
      Double(converted.redComponent), Double(converted.greenComponent),
      Double(converted.blueComponent), Double(converted.alphaComponent),
    ]
    #else
    let converted = UIColor(color)
    var red: CGFloat = 0
    var green: CGFloat = 0
    var blue: CGFloat = 0
    var alpha: CGFloat = 0
    // Dynamic SwiftUI colours are resolved by the explicit light/dark palette passed to this
    // helper, so a standard sRGB conversion is sufficient for the platform-neutral ratio test.
    XCTAssertTrue(converted.getRed(&red, green: &green, blue: &blue, alpha: &alpha))
    return [Double(red), Double(green), Double(blue), Double(alpha)]
    #endif
  }

  private func luminance(_ rgba: [Double]) -> Double {
    let linear = rgba.prefix(3).map { component in
      component <= 0.04045
        ? component / 12.92
        : pow((component + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
  }
}
