import XCTest
import SwiftUI

#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

@testable import Sipped

final class ThemeResolutionTests: XCTestCase {
  func testThemeTransitionPolicyUsesOneDocumentedDurationOnlyForVisibleThemeChanges() {
    XCTAssertEqual(SippedThemeTransitionPolicy.duration, 0.45)
    XCTAssertEqual(
      SippedThemeTransitionPolicy.decision(
        from: .classic,
        to: .grape,
        reduceMotion: false
      ),
      .animated(duration: 0.45)
    )
    XCTAssertEqual(
      SippedThemeTransitionPolicy.decision(
        from: .classic,
        to: .classic,
        reduceMotion: false
      ),
      .immediate
    )
    XCTAssertEqual(
      SippedThemeTransitionPolicy.decision(
        from: .classic,
        to: .grape,
        reduceMotion: true
      ),
      .immediate
    )
  }

  @MainActor
  func testPresentationPaletteProducesARealIntermediateFrameAndExactEndpoints() throws {
    let source = SippedThemePresentationPalette.resolved(theme: .classic)
    let transition = SippedThemePresentationPalette.transition(
      from: source.rendered,
      sourceThemeID: .classic,
      to: .grape,
      duration: SippedThemeTransitionPolicy.duration,
      progress: 0.5
    )

    let sourceAccent = try rgba(source.palette(for: .light).accent)
    let midpointAccent = try rgba(transition.palette(for: .light).accent)
    let destinationAccent = try rgba(SippedAppTheme.grape.palette(for: .light).accent)

    // The intermediate palette must be visually distinct from both endpoints. This prevents a
    // future refactor from retaining only transition metadata while snapping the actual colours.
    XCTAssertFalse(components(midpointAccent, approximatelyEqualTo: sourceAccent))
    XCTAssertFalse(components(midpointAccent, approximatelyEqualTo: destinationAccent))

    var completed = transition
    completed.progress = 1
    XCTAssertTrue(
      components(
        try rgba(completed.palette(for: .light).accent),
        approximatelyEqualTo: destinationAccent
      )
    )
    XCTAssertEqual(completed.sourceThemeID, .classic)
    XCTAssertEqual(completed.themeID, .grape)
    XCTAssertEqual(completed.duration, 0.45)
  }

  @MainActor
  func testPresentationPaletteInterpolatesEveryStoredSemanticColour() throws {
    let source = SippedThemePresentationPalette.resolved(theme: .classic)
    let destination = SippedThemePresentationPalette.resolved(theme: .grape)
    let midpoint = SippedThemePresentationPalette.transition(
      from: source.rendered,
      sourceThemeID: .classic,
      to: .grape,
      duration: SippedThemeTransitionPolicy.duration,
      progress: 0.5
    )

    for scheme in [ColorScheme.light, .dark] {
      let sourceRoles = storedPaletteRoles(source.palette(for: scheme))
      let destinationRoles = storedPaletteRoles(destination.palette(for: scheme))
      let midpointRoles = storedPaletteRoles(midpoint.palette(for: scheme))

      for index in sourceRoles.indices {
        let sourceRole = sourceRoles[index]
        let destinationRole = destinationRoles[index]
        let midpointRole = midpointRoles[index]
        XCTAssertEqual(sourceRole.name, destinationRole.name)
        XCTAssertEqual(sourceRole.name, midpointRole.name)

        // Comparing against Color.mix itself proves no stored semantic role was accidentally left
        // at either endpoint while the background and accent continued to look animated.
        let expected = sourceRole.color.mix(
          with: destinationRole.color,
          by: 0.5,
          in: .perceptual
        )
        XCTAssertTrue(
          components(
            try rgba(midpointRole.color),
            approximatelyEqualTo: try rgba(expected)
          ),
          "\(scheme) \(sourceRole.name) did not use the shared perceptual interpolation."
        )
      }

      for (name, actual, expected) in [
        (
          "accentText",
          midpoint.accentText(for: scheme),
          source.accentText(for: scheme).mix(
            with: destination.accentText(for: scheme),
            by: 0.5,
            in: .perceptual
          )
        ),
        (
          "calendarHeatmap",
          midpoint.calendarHeatmap(for: scheme),
          source.calendarHeatmap(for: scheme).mix(
            with: destination.calendarHeatmap(for: scheme),
            by: 0.5,
            in: .perceptual
          )
        ),
      ] {
        XCTAssertTrue(
          components(try rgba(actual), approximatelyEqualTo: try rgba(expected)),
          "\(scheme) \(name) did not use the shared perceptual interpolation."
        )
      }
    }
  }

  @MainActor
  func testRapidPaletteRetargetContinuesFromTheRenderedIntermediateValue() throws {
    var first = SippedThemePresentationPalette.transition(
      from: SippedThemePresentationPalette.resolved(theme: .classic).rendered,
      sourceThemeID: .classic,
      to: .grape,
      duration: SippedThemeTransitionPolicy.duration
    )
    first.progress = 0.37
    let visibleAccent = try rgba(first.palette(for: .dark).accent)

    let retargeted = SippedThemePresentationPalette.transition(
      from: first.rendered,
      sourceThemeID: .grape,
      to: .citrus,
      duration: SippedThemeTransitionPolicy.duration
    )

    // Progress zero on the new leg is exactly the previous on-screen value, so a superseded
    // animation cannot flash either its old source or destination during rapid navigation.
    XCTAssertTrue(
      components(
        try rgba(retargeted.palette(for: .dark).accent),
        approximatelyEqualTo: visibleAccent
      )
    )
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
    XCTAssertTrue(converted.getRed(&red, green: &green, blue: &blue, alpha: &alpha))
    return [Double(red), Double(green), Double(blue), Double(alpha)]
    #endif
  }

  private func components(
    _ first: [Double],
    approximatelyEqualTo second: [Double],
    accuracy: Double = 0.002
  ) -> Bool {
    zip(first, second).allSatisfy { abs($0 - $1) <= accuracy }
  }

  private func storedPaletteRoles(
    _ palette: SippedThemePalette
  ) -> [(name: String, color: Color)] {
    // Keep this list parallel to SippedThemePalette's stored role contract. Derived roles reuse
    // these values or deliberately theme-invariant accessible inks.
    [
      ("accent", palette.accent),
      ("accentForeground", palette.accentForeground),
      ("background", palette.background),
      ("card", palette.card),
      ("elevatedCard", palette.elevatedCard),
      ("secondaryText", palette.secondaryText),
      ("divider", palette.divider),
      ("rating", palette.rating),
      ("warning", palette.warning),
      ("danger", palette.danger),
      ("success", palette.success),
      ("favourite", palette.favourite),
      ("flavourTag", palette.flavourTag),
      ("flavourRating", palette.flavourRating),
      ("editionTag", palette.editionTag),
    ]
  }

  func testThemeIDPreservesUnknownRawValues() throws {
    let unknown = ThemeID(rawValue: "future-neon")
    let encoded = try JSONEncoder().encode(unknown)

    XCTAssertEqual(try JSONDecoder().decode(ThemeID.self, from: encoded), unknown)
    XCTAssertFalse(ThemeID.known.contains(unknown))
  }

  func testConstantModeUsesGlobalThemeInEveryContext() {
    let preferences = BrandPreferencesDocument.legacySeedDocument()

    let resolution = SippedThemeResolver.resolve(
      mode: .constant,
      globalThemeID: .berry,
      context: .brand(.monsterEnergy),
      preferences: preferences
    )

    XCTAssertEqual(resolution.resolvedThemeID, .berry)
    XCTAssertEqual(resolution.fallbackReason, .none)
  }

  func testUnknownGlobalThemeFallsBackWithoutRewritingRequestedID() {
    let unknown = ThemeID(rawValue: "future-neon")
    let resolution = SippedThemeResolver.resolve(
      mode: .constant,
      globalThemeID: unknown,
      context: .global,
      preferences: .defaultDocument()
    )

    XCTAssertEqual(resolution.requestedThemeID, unknown)
    XCTAssertEqual(resolution.resolvedThemeID, .classic)
    XCTAssertEqual(resolution.fallbackReason, .unknownGlobalTheme)
  }

  func testPerBrandModeUsesAllowedExplicitTheme() {
    var preferences = BrandPreferencesDocument.legacySeedDocument()
    preferences.setSelectedThemeRawID(ThemeID.grape.rawValue, for: .monsterEnergy)

    let resolution = SippedThemeResolver.resolve(
      mode: .perBrand,
      globalThemeID: .citrus,
      context: .brand(.monsterEnergy),
      preferences: preferences
    )

    XCTAssertEqual(resolution.resolvedThemeID, .grape)
    XCTAssertEqual(resolution.fallbackReason, .none)
  }

  func testMissingUserBrandPreferenceFallsBackToGlobalTheme() {
    let resolution = SippedThemeResolver.resolve(
      mode: .perBrand,
      globalThemeID: .berry,
      context: .brand(.monsterEnergy),
      preferences: .defaultDocument()
    )

    XCTAssertEqual(resolution.resolvedThemeID, .berry)
    XCTAssertEqual(resolution.fallbackReason, .missingBrandPreference)
  }

  func testUnknownBrandThemeFallsBackButRemainsRequested() {
    var preferences = BrandPreferencesDocument.legacySeedDocument()
    preferences.setSelectedThemeRawID("future-neon", for: .monsterEnergy)
    let resolution = SippedThemeResolver.resolve(
      mode: .perBrand,
      globalThemeID: .classic,
      context: .brand(.monsterEnergy),
      preferences: preferences
    )
    XCTAssertEqual(resolution.requestedThemeID, ThemeID(rawValue: "future-neon"))
    XCTAssertEqual(resolution.fallbackReason, .unknownBrandTheme)

  }

  func testEveryBaseThemeIsAvailableToBothSupportedBrands() throws {
    var preferences = BrandPreferencesDocument.legacySeedDocument()
    preferences.setEnabled(true, for: .redBull)
    preferences.setSelectedThemeRawID(ThemeID.grape.rawValue, for: .redBull)
    let resolution = SippedThemeResolver.resolve(
      mode: .perBrand,
      globalThemeID: .citrus,
      context: .brand(.redBull),
      preferences: preferences
    )
    XCTAssertEqual(resolution.requestedThemeID, .grape)
    XCTAssertEqual(resolution.resolvedThemeID, .grape)
    XCTAssertEqual(resolution.fallbackReason, .none)

    for brand in BrandRegistry.legacyCompatibility.allBrands {
      XCTAssertEqual(
        try XCTUnwrap(BrandRegistry.legacyCompatibility.definition(for: brand.id))
          .themeRecommendations.availableThemeIDs,
        ThemeID.ordered
      )
    }
  }

  func testDisabledAndAllEnabledContextsUseGlobalTheme() {
    let preferences = BrandPreferencesDocument.legacySeedDocument()
    let disabled = SippedThemeResolver.resolve(
      mode: .perBrand,
      globalThemeID: .midnight,
      context: .brand(.redBull),
      preferences: preferences
    )
    let allEnabled = SippedThemeResolver.resolve(
      mode: .perBrand,
      globalThemeID: .midnight,
      context: .allEnabledBrands,
      preferences: preferences
    )

    XCTAssertEqual(disabled.resolvedThemeID, .midnight)
    XCTAssertEqual(disabled.fallbackReason, .disabledBrand)
    XCTAssertEqual(allEnabled.resolvedThemeID, .midnight)
    XCTAssertEqual(allEnabled.fallbackReason, .globalContext)
  }

  func testRouteAwareContextPrefersRouteBrandAndKeepsGlobalRoots() {
    XCTAssertEqual(
      ThemePresentationContext.routeAware(
        tab: .home,
        scope: .brand(.monsterEnergy),
        path: []
      ),
      .global
    )
    XCTAssertEqual(
      ThemePresentationContext.routeAware(
        tab: .home,
        scope: .brand(.monsterEnergy),
        path: [.brandCollection(.redBull)]
      ),
      .brand(.redBull)
    )
    XCTAssertEqual(
      ThemePresentationContext.routeAware(tab: .stats, scope: .allEnabled, path: []),
      .allEnabledBrands
    )
  }

  func testLastBrandLoadingContextUsesOnlyAnEnabledSavedActiveBrand() {
    var preferences = BrandPreferencesDocument.legacySeedDocument()
    preferences.setEnabled(true, for: .redBull)
    preferences.lastOpenedBrandIDRaw = BrandID.redBull.rawValue
    preferences.setStartupMode(.lastBrand)

    XCTAssertEqual(ThemePresentationContext.loading(preferences: preferences), .brand(.redBull))

    preferences.setEnabled(false, for: .redBull)

    // A disabled former brand cannot tint a new launch; the global theme is the safe fallback.
    XCTAssertEqual(ThemePresentationContext.loading(preferences: preferences), .global)
  }

  func testAlwaysFridgeLoadingContextIgnoresStaleLastBrand() {
    var preferences = BrandPreferencesDocument.legacySeedDocument()
    preferences.setEnabled(true, for: .redBull)
    preferences.lastOpenedBrandIDRaw = BrandID.redBull.rawValue
    preferences.setStartupMode(.alwaysFridge)

    // Home is a global product surface, so its loader must match the global first frame.
    XCTAssertEqual(ThemePresentationContext.loading(preferences: preferences), .global)
  }

  func testLastDestinationLoadingContextMatchesSavedRoute() {
    var preferences = BrandPreferencesDocument.legacySeedDocument()
    preferences.setEnabled(true, for: .redBull)
    preferences.setStartupMode(.lastDestination)
    preferences.lastNavigationSnapshot = AppNavigationSnapshot(
      selectedTab: .home,
      scope: .brand(.redBull),
      path: [.brandCollection(.redBull)]
    )

    XCTAssertEqual(ThemePresentationContext.loading(preferences: preferences), .brand(.redBull))

    preferences.lastNavigationSnapshot = AppNavigationSnapshot(
      selectedTab: .home,
      scope: .brand(.redBull),
      path: []
    )

    // A bare Home route remains global even if its retained feature scope is brand-specific.
    XCTAssertEqual(ThemePresentationContext.loading(preferences: preferences), .global)
  }

  func testLoadingContextRejectsLegacyRemovedStartupTabs() {
    var preferences = BrandPreferencesDocument.legacySeedDocument()
    preferences.setEnabled(true, for: .redBull)
    preferences.setStartupMode(.lastDestination)

    for removedTab in [AppTab.log, .random] {
      preferences.lastNavigationSnapshot = AppNavigationSnapshot(
        selectedTab: removedTab,
        scope: .brand(.redBull),
        path: []
      )

      // Startup migrates these former tabs to global Home, so the loader must do the same.
      XCTAssertEqual(ThemePresentationContext.loading(preferences: preferences), .global)
    }
  }

  func testLoadingContextRejectsAnInconsistentCrossBrandRoute() {
    var preferences = BrandPreferencesDocument.legacySeedDocument()
    preferences.setEnabled(true, for: .redBull)
    preferences.setStartupMode(.lastDestination)
    preferences.lastNavigationSnapshot = AppNavigationSnapshot(
      selectedTab: .stats,
      scope: .brand(.redBull),
      path: [.drink(brandID: .monsterEnergy, backupID: UUID())]
    )

    // The shared startup validator falls back to the selected Red Bull collection rather than
    // allowing the unrelated route brand to tint loading.
    XCTAssertEqual(ThemePresentationContext.loading(preferences: preferences), .brand(.redBull))
  }

  func testUnknownThemeModeFallsBackToConstantWithoutChangingRawValue() {
    let unknownRawValue = "future-contextual-mode"

    XCTAssertNil(SippedThemeMode(rawValue: unknownRawValue))
    XCTAssertEqual(SippedThemeMode(rawValue: unknownRawValue) ?? .constant, .constant)
  }

  @MainActor
  func testThemeProjectionIgnoresNavigationAndPublishesThemeChanges() {
    let initial = BrandPreferencesDocument.legacySeedDocument()
    let projection = BrandThemePreferencesProjection(document: initial)

    var navigationOnly = initial
    navigationOnly.recordNavigationSnapshot(
      AppNavigationSnapshot(
        selectedTab: .stats,
        scope: .allEnabled,
        path: [.achievements(.allEnabled)]
      )
    )
    projection.update(from: navigationOnly)

    // Navigation state is deliberately not copied because it cannot affect theme resolution.
    XCTAssertNil(projection.document.lastNavigationSnapshot)

    var themed = navigationOnly
    themed.setSelectedThemeRawID(ThemeID.grape.rawValue, for: .monsterEnergy)
    projection.update(from: themed)

    XCTAssertEqual(
      projection.document.preference(for: .monsterEnergy)?.selectedThemeRawID,
      ThemeID.grape.rawValue
    )
  }
}
