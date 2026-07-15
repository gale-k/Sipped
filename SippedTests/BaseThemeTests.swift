import AppKit
import SwiftUI
import XCTest

@testable import Sipped

final class BaseThemeTests: XCTestCase {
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
  func testEverySemanticRoleResolvesForEveryPalette() throws {
    let roles: [SippedThemeColor.Role] = [
      .accent, .secondaryAccent, .primaryText, .secondaryText, .background,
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
    let converted = try XCTUnwrap(NSColor(color).usingColorSpace(.sRGB))
    return [
      Double(converted.redComponent), Double(converted.greenComponent),
      Double(converted.blueComponent), Double(converted.alphaComponent),
    ]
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
