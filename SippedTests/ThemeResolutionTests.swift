import XCTest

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
