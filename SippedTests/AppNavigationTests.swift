import XCTest

@testable import Sipped

final class AppNavigationTests: XCTestCase {
  func testEveryRouteRoundTripsThroughStableCodableContract() throws {
    let backupID = UUID()
    let packID = UUID()
    let routes: [AppRoute] = [
      .brandCollection(.monsterEnergy),
      .allEnabledCollection,
      .catalogueDrink(DrinkKey(brandID: .redBull, catalogueDrinkID: "original")),
      .drink(brandID: .redBull, backupID: backupID),
      .expeditions(.monsterEnergy),
      .expeditionPack(brandID: .redBull, instanceID: packID),
      .globalDrinkLinks(.monsterEnergy),
      .missingData(brandID: .redBull, categoryRaw: "image"),
      .brandManagement,
      .monthlyReport(.brand(.monsterEnergy)),
      .yearInReview(.allEnabled),
      .sillyStats(.allEnabled),
      .achievements(.brand(.redBull)),
    ]

    let data = try JSONEncoder().encode(routes)
    XCTAssertEqual(try JSONDecoder().decode([AppRoute].self, from: data), routes)
    // Persisted routes contain stable IDs rather than display names or SwiftData identities.
    let encoded = try XCTUnwrap(String(data: data, encoding: .utf8))
    XCTAssertTrue(encoded.contains(backupID.uuidString))
    XCTAssertTrue(encoded.contains(BrandID.redBull.rawValue))
  }

  func testSelectorIncludesHiddenEnabledAndUnknownBrandsButExcludesDisabledBrands() {
    let hiddenID = BrandID(rawValue: "future-hidden")
    let disabledID = BrandID(rawValue: "future-disabled")
    let preferences = BrandPreferencesDocument(brands: [
      BrandPreference(
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        isEnabled: true,
        isVisibleInFridge: true,
        logicalOrder: 0
      ),
      BrandPreference(
        brandIDRaw: hiddenID.rawValue,
        isEnabled: true,
        isVisibleInFridge: false,
        logicalOrder: 1
      ),
      BrandPreference(
        brandIDRaw: disabledID.rawValue,
        isEnabled: false,
        isVisibleInFridge: false,
        logicalOrder: 2
      ),
    ])

    XCTAssertEqual(
      AppNavigationPolicy.selectorScopes(
        preferences: preferences,
        includesAllEnabled: true
      ),
      [.allEnabled, .brand(.monsterEnergy), .brand(hiddenID)]
    )
  }

  func testStartupModesUseEnabledIdentityAndValidateExactEntities() {
    let redBullDrinkID = UUID()
    var preferences = enabledTwoBrandPreferences()
    preferences.lastOpenedBrandIDRaw = BrandID.redBull.rawValue
    preferences.setStartupMode(.lastBrand)

    XCTAssertEqual(
      resolve(preferences: preferences),
      AppStartupResolution(
        selectedTab: .home,
        scope: .brand(.redBull),
        path: [.brandCollection(.redBull)]
      )
    )

    preferences.setStartupMode(.lastDestination)
    preferences.lastNavigationSnapshot = AppNavigationSnapshot(
      selectedTab: .log,
      scope: .brand(.redBull),
      path: [.drink(brandID: .redBull, backupID: redBullDrinkID)]
    )
    XCTAssertEqual(
      resolve(
        preferences: preferences,
        drinks: [DrinkRouteIdentity(brandID: .redBull, backupID: redBullDrinkID)]
      ).path,
      [.drink(brandID: .redBull, backupID: redBullDrinkID)]
    )

    // A missing stable entity falls back to that enabled brand's collection without guessing.
    XCTAssertEqual(
      resolve(preferences: preferences),
      AppStartupResolution(
        selectedTab: .home,
        scope: .brand(.redBull),
        path: [.brandCollection(.redBull)]
      )
    )
  }

  func testCombinedCollectionAndCatalogueOnlyRoutesRestoreWithExactIdentity() {
    let key = DrinkKey(brandID: .redBull, catalogueDrinkID: "original")
    var preferences = enabledTwoBrandPreferences()
    preferences.setStartupMode(.lastDestination)
    preferences.lastNavigationSnapshot = AppNavigationSnapshot(
      selectedTab: .home,
      scope: .allEnabled,
      path: [.allEnabledCollection, .catalogueDrink(key)]
    )

    XCTAssertEqual(
      resolve(preferences: preferences, catalogueDrinks: [key]).path,
      [.allEnabledCollection, .catalogueDrink(key)]
    )
    // A stale catalogue key is rejected rather than opening a same-named product or another pack.
    XCTAssertEqual(resolve(preferences: preferences).path, [.brandCollection(.redBull)])
  }

  func testStartupRejectsDisabledCrossBrandAndUnsupportedTabDestinations() {
    let monsterDrinkID = UUID()
    var preferences = enabledTwoBrandPreferences()
    preferences.setStartupMode(.lastDestination)
    preferences.lastNavigationSnapshot = AppNavigationSnapshot(
      selectedTab: .log,
      scope: .brand(.redBull),
      path: [.drink(brandID: .monsterEnergy, backupID: monsterDrinkID)]
    )

    // Existence is insufficient when the route belongs to a different selected brand.
    XCTAssertEqual(
      resolve(
        preferences: preferences,
        drinks: [DrinkRouteIdentity(brandID: .monsterEnergy, backupID: monsterDrinkID)]
      ).path,
      []
    )

    preferences.lastNavigationSnapshot = AppNavigationSnapshot(
      selectedTab: .stats,
      scope: .brand(.monsterEnergy),
      path: [.expeditions(.monsterEnergy)]
    )
    XCTAssertEqual(resolve(preferences: preferences).path, [.brandCollection(.monsterEnergy)])

    preferences.setEnabled(false, for: .monsterEnergy)
    preferences.lastOpenedBrandIDRaw = BrandID.monsterEnergy.rawValue
    preferences.setStartupMode(.lastBrand)
    let fallback = resolve(preferences: preferences)
    XCTAssertEqual(fallback.selectedTab, .home)
    XCTAssertEqual(fallback.scope, .brand(.redBull))
    XCTAssertTrue(fallback.path.isEmpty)
  }

  @MainActor
  func testEachRouterPreservesIndependentHistoryAndRetargetsSupportedFeatures() {
    let home = AppRouter(
      tab: .home,
      path: [.brandCollection(.monsterEnergy), .expeditions(.monsterEnergy)]
    )
    let log = AppRouter(tab: .log, path: [.monthlyReport(.brand(.monsterEnergy))])
    let stats = AppRouter(tab: .stats, path: [.sillyStats(.brand(.monsterEnergy))])

    home.openBrand(.redBull)
    log.retargetCurrentFeature(to: .allEnabled)
    stats.retargetCurrentFeature(to: .brand(.redBull))

    XCTAssertEqual(home.path, [.brandCollection(.redBull), .expeditions(.redBull)])
    XCTAssertEqual(log.path, [.monthlyReport(.allEnabled)])
    XCTAssertEqual(stats.path, [.sillyStats(.brand(.redBull))])
    XCTAssertEqual(home.scope, .brand(.redBull))
    XCTAssertEqual(log.scope, .allEnabled)
    XCTAssertEqual(stats.scope, .brand(.redBull))

    // Brand-local drink IDs cannot be translated to another brand and therefore return to root.
    let random = AppRouter(
      tab: .random,
      path: [.drink(brandID: .monsterEnergy, backupID: UUID())]
    )
    random.retargetCurrentFeature(to: .brand(.redBull))
    XCTAssertTrue(random.path.isEmpty)
    XCTAssertEqual(log.path, [.monthlyReport(.allEnabled)])
  }

  func testLegacyPreferencesDecodeWithAlwaysFridgeDefaults() throws {
    let legacyJSON = """
      {
        "formatVersion": 1,
        "brands": [
          {
            "brandIDRaw": "monster-energy",
            "isEnabled": true,
            "isVisibleInFridge": true,
            "logicalOrder": 0
          }
        ]
      }
      """
    let document = try JSONDecoder().decode(
      BrandPreferencesDocument.self,
      from: Data(legacyJSON.utf8)
    )

    XCTAssertEqual(document.startupMode, .alwaysFridge)
    XCTAssertNil(document.lastNavigationSnapshot)
  }

  func testMalformedStacksAndUnknownMissingDataCategoriesFailClosed() {
    var preferences = enabledTwoBrandPreferences()
    preferences.setStartupMode(.lastDestination)
    preferences.lastNavigationSnapshot = AppNavigationSnapshot(
      selectedTab: .home,
      scope: .brand(.redBull),
      path: [.drink(brandID: .redBull, backupID: UUID())]
    )
    XCTAssertEqual(resolve(preferences: preferences).path, [.brandCollection(.redBull)])

    preferences.lastNavigationSnapshot = AppNavigationSnapshot(
      selectedTab: .settings,
      scope: .brand(.redBull),
      path: [.missingData(brandID: .redBull, categoryRaw: "future-category")]
    )
    XCTAssertEqual(resolve(preferences: preferences).path, [.brandCollection(.redBull)])

    preferences.lastNavigationSnapshot = AppNavigationSnapshot(
      selectedTab: .stats,
      scope: .allEnabled,
      path: [.sillyStats(.brand(.monsterEnergy))]
    )
    XCTAssertTrue(resolve(preferences: preferences).path.isEmpty)
  }

  func testLiveScopeReconciliationLeavesAllEnabledAndReplacesDisabledBrand() {
    var preferences = enabledTwoBrandPreferences()
    preferences.setEnabled(false, for: .monsterEnergy)

    XCTAssertEqual(
      AppNavigationPolicy.reconciledLiveScope(
        .brand(.monsterEnergy),
        preferences: preferences
      ),
      .brand(.redBull)
    )
    XCTAssertEqual(
      AppNavigationPolicy.reconciledLiveScope(.allEnabled, preferences: preferences),
      .allEnabled
    )
  }

  @MainActor
  func testNavigationSnapshotUsesVerifiedPreferencePersistence() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
      "SippedAppNavigationTests-\(UUID().uuidString)",
      isDirectory: true
    )
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = BrandPreferencesFileStore(directoryURL: directory)
    let controller = BrandPreferencesController(
      document: .defaultDocument(),
      store: store
    )
    let snapshot = AppNavigationSnapshot(
      selectedTab: .stats,
      scope: .allEnabled,
      path: [.achievements(.allEnabled)]
    )

    try controller.recordNavigationSnapshot(snapshot)

    XCTAssertEqual(controller.document.lastNavigationSnapshot, snapshot)
    XCTAssertEqual(try store.load().lastNavigationSnapshot, snapshot)
    // Re-recording the exact snapshot is a no-op and therefore cannot create a stale-write race.
    try controller.recordNavigationSnapshot(snapshot)
  }

  private func enabledTwoBrandPreferences() -> BrandPreferencesDocument {
    var preferences = BrandPreferencesDocument.defaultDocument()
    preferences.setEnabled(true, for: .redBull)
    return preferences
  }

  private func resolve(
    preferences: BrandPreferencesDocument,
    drinks: Set<DrinkRouteIdentity> = [],
    catalogueDrinks: Set<DrinkKey> = [],
    packs: Set<ExpeditionPackRouteIdentity> = []
  ) -> AppStartupResolution {
    AppNavigationPolicy.resolveStartup(
      preferences: preferences,
      drinks: drinks,
      catalogueDrinks: catalogueDrinks,
      expeditionPacks: packs
    )
  }
}
