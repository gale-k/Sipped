import Combine
import SwiftUI
import XCTest

@testable import Sipped

final class AppNavigationTests: XCTestCase {
  @MainActor
  func testTypedCanPathAdapterPublishesOnlyCompleteRouteReplacements() {
    let brandID = BrandID.monsterEnergy
    let alphaID = UUID()
    let bravoID = UUID()
    let charlieID = UUID()
    let cansByID = [
      alphaID: Can(name: "Alpha", backupID: alphaID, brandIDRaw: brandID.rawValue),
      bravoID: Can(name: "Bravo", backupID: bravoID, brandIDRaw: brandID.rawValue),
      charlieID: Can(name: "Charlie", backupID: charlieID, brandIDRaw: brandID.rawValue),
    ]
    let ancestor = AppRoute.brandCollection(brandID)
    var typedPath: [AppRoute] = [ancestor, .drink(brandID: brandID, backupID: alphaID)]
    var publishedPaths: [[AppRoute]] = []

    // Recording the typed Binding's setter proves each can-path change publishes exactly one
    // complete AppRoute value and never exposes the feature ancestor as an intermediate pop.
    let typedBinding = Binding<[AppRoute]>(
      get: { typedPath },
      set: { newPath in
        typedPath = newPath
        publishedPaths.append(newPath)
      }
    )
    let canBinding = CanNavigationPathBindingAdapter.binding(
      appRoutes: typedBinding,
      resolveCan: { routeBrandID, backupID in
        guard routeBrandID == brandID else { return nil }
        return cansByID[backupID]
      }
    )

    canBinding.wrappedValue = [cansByID[bravoID]!]
    canBinding.wrappedValue = [cansByID[charlieID]!]

    XCTAssertEqual(
      publishedPaths,
      [
        [ancestor, .drink(brandID: brandID, backupID: bravoID)],
        [ancestor, .drink(brandID: brandID, backupID: charlieID)],
      ]
    )
    XCTAssertEqual(typedPath, [ancestor, .drink(brandID: brandID, backupID: charlieID)])
    XCTAssertFalse(publishedPaths.contains([ancestor]))
  }

  @MainActor
  func testRootNavigationCoordinatorWaitsForExactMountedTab() async {
    let coordinator = RootNavigationTransitionCoordinator()
    var didResume = false

    Task { @MainActor in
      await coordinator.waitForMount(of: .stats)
      didResume = true
    }
    await Task.yield()
    // A stale acknowledgement from a previously visible tab must not release the transition.
    coordinator.acknowledgeMounted(.home)
    try? await Task.sleep(for: .milliseconds(10))
    XCTAssertFalse(didResume)
    coordinator.acknowledgeMounted(.stats)
    await Task.yield()
    XCTAssertTrue(didResume)
  }

  @MainActor
  func testRootNavigationCoordinatorDoesNotWaitAgainAfterInitialMount() async {
    let coordinator = RootNavigationTransitionCoordinator()
    coordinator.acknowledgeMounted(.home)

    // Repeated same-tab startup requests can proceed without inventing another mount event.
    await coordinator.waitForInitialMount(of: .home)
  }

  func testRootTabModelContainsOnlyFridgeStatsAndSettingsInOrder() {
    // Compatibility destinations can still decode old links, but they are never root tab items.
    XCTAssertEqual(AppTab.rootTabs, [.home, .stats, .settings])
    XCTAssertEqual(AppTab.allCases, AppTab.rootTabs)
    XCTAssertEqual(AppTab.rootTabs.map(\.title), ["Fridge", "Stats", "Settings"])
    XCTAssertFalse(AppTab.log.isRootTab)
    XCTAssertFalse(AppTab.random.isRootTab)
  }

  @MainActor
  func testApplicationCoordinatorRejectsOnlyTrulyIdenticalNavigationRequests() {
    let home = AppRouter(tab: .home)
    let log = AppRouter(tab: .log)
    let random = AppRouter(tab: .random)
    let stats = AppRouter(tab: .stats)
    let settings = AppRouter(tab: .settings)
    let startup = AppNavigationRequest(selectedTab: .home, scope: .allEnabled, path: [])

    XCTAssertTrue(
      AppRouteApplicationCoordinator.isAlreadyApplied(
        startup,
        selectedTab: .home,
        presentedFridgeFeature: nil,
        homeRouter: home,
        logRouter: log,
        randomRouter: random,
        statsRouter: stats,
        settingsRouter: settings
      )
    )
    XCTAssertFalse(
      AppRouteApplicationCoordinator.isAlreadyApplied(
        AppNavigationRequest(selectedTab: .log, scope: .allEnabled, path: []),
        selectedTab: .home,
        presentedFridgeFeature: nil,
        homeRouter: home,
        logRouter: log,
        randomRouter: random,
        statsRouter: stats,
        settingsRouter: settings
      )
    )
    XCTAssertFalse(
      AppRouteApplicationCoordinator.isAlreadyApplied(
        AppNavigationRequest(
          selectedTab: .stats,
          scope: .allEnabled,
          path: [.achievement(AchievementInstanceID(achievementID: .collector, scope: .global))]
        ),
        selectedTab: .stats,
        presentedFridgeFeature: nil,
        homeRouter: home,
        logRouter: log,
        randomRouter: random,
        statsRouter: stats,
        settingsRouter: settings
      )
    )
  }

  @MainActor
  func testApplicationCoordinatorAlwaysReplaysNewDrinkPresentationEvents() {
    let home = AppRouter(tab: .home)
    let log = AppRouter(tab: .log)
    let random = AppRouter(tab: .random)
    let stats = AppRouter(tab: .stats)
    let settings = AppRouter(tab: .settings)
    let request = AppNavigationRequest(
      selectedTab: .home,
      scope: .allEnabled,
      presentation: .newDrink
    )

    // Presentation requests are transient events, so an identical second widget tap must still
    // reach RootView after the first form has been dismissed.
    XCTAssertFalse(
      AppRouteApplicationCoordinator.isAlreadyApplied(
        request,
        selectedTab: .home,
        presentedFridgeFeature: nil,
        homeRouter: home,
        logRouter: log,
        randomRouter: random,
        statsRouter: stats,
        settingsRouter: settings
      )
    )
    let first = AppRouteApplicationCoordinator.apply(
      request,
      currentSelectedTab: .home,
      homeRouter: home,
      logRouter: log,
      randomRouter: random,
      statsRouter: stats,
      settingsRouter: settings
    )
    let repeated = AppRouteApplicationCoordinator.apply(
      request,
      currentSelectedTab: .home,
      homeRouter: home,
      logRouter: log,
      randomRouter: random,
      statsRouter: stats,
      settingsRouter: settings
    )

    XCTAssertEqual(first.presentation, .newDrink)
    XCTAssertEqual(repeated.presentation, .newDrink)
    XCTAssertEqual(repeated.selectedTab, .home)
    XCTAssertEqual(home.scope, .allEnabled)
    XCTAssertTrue(home.path.isEmpty)
  }

  func testEveryRouteRoundTripsThroughStableCodableContract() throws {
    let backupID = UUID()
    let packID = UUID()
    let routes: [AppRoute] = [
      .brandCollection(.monsterEnergy),
      .wishlist(.redBull),
      .allEnabledCollection,
      .catalogueDrink(DrinkKey(brandID: .redBull, catalogueDrinkID: "original")),
      .drink(brandID: .redBull, backupID: backupID),
      .expeditions(.monsterEnergy),
      .expeditionPack(brandID: .redBull, instanceID: packID),
      .globalDrinkLinks(.monsterEnergy),
      .expeditionSettings,
      .missingData(brandID: .redBull, categoryRaw: "image"),
      .missingDataSettings,
      .brandManagement,
      .monthlyReport(.brand(.monsterEnergy)),
      .yearInReview(.allEnabled),
      .sillyStats(.allEnabled),
      .achievements(.brand(.redBull)),
      .achievement(
        AchievementInstanceID(achievementID: .collector, scope: .brand(.redBull))
      ),
      .appearanceSettings,
      .tagsSettings,
      .drinkTagsSettings,
      .contextTagsSettings,
      .defaultsSettings,
      .overallDefaultsSettings,
      .editionDefaultsSettings,
      .notificationSettings,
      .dataManagementSettings,
    ]

    let data = try JSONEncoder().encode(routes)
    XCTAssertEqual(try JSONDecoder().decode([AppRoute].self, from: data), routes)
    // Persisted routes contain stable IDs rather than display names or SwiftData identities.
    let encoded = try XCTUnwrap(String(data: data, encoding: .utf8))
    XCTAssertTrue(encoded.contains(backupID.uuidString))
    XCTAssertTrue(encoded.contains(BrandID.redBull.rawValue))
    let objects = try XCTUnwrap(
      JSONSerialization.jsonObject(with: data) as? [[String: Any]]
    )
    let achievementObject = try XCTUnwrap(objects.first { object in
      object["kind"] as? String == "achievement"
    })
    let encodedScope = try XCTUnwrap(achievementObject["achievementScope"] as? [String: Any])
    XCTAssertEqual(encodedScope["kind"] as? String, "brand")
    XCTAssertEqual(encodedScope["brandID"] as? String, BrandID.redBull.rawValue)
    XCTAssertNil(encodedScope["_0"])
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
      selectedTab: .stats,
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
      selectedTab: .stats,
      scope: .brand(.redBull),
      path: [.drink(brandID: .monsterEnergy, backupID: monsterDrinkID)]
    )

    // Existence is insufficient when the route belongs to a different selected brand.
    XCTAssertEqual(
      resolve(
        preferences: preferences,
        drinks: [DrinkRouteIdentity(brandID: .monsterEnergy, backupID: monsterDrinkID)]
      ).path,
      [.brandCollection(.redBull)]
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

  func testLegacyLogAndRandomStartupSnapshotsFallBackToFridgeWithoutPresentation() {
    var preferences = enabledTwoBrandPreferences()
    preferences.setStartupMode(.lastDestination)

    for removedTab in [AppTab.log, .random] {
      preferences.lastNavigationSnapshot = AppNavigationSnapshot(
        selectedTab: removedTab,
        scope: .brand(.redBull),
        path: []
      )

      let resolution = resolve(preferences: preferences)
      XCTAssertEqual(resolution.selectedTab, .home)
      XCTAssertTrue(resolution.path.isEmpty)
    }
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

  @MainActor
  func testInboundApplicationMutatesOnlyTargetRouterAndRefocusesRepeatedAchievement() {
    let home = AppRouter(tab: .home, path: [.brandCollection(.monsterEnergy)])
    let log = AppRouter(tab: .log, path: [.monthlyReport(.brand(.monsterEnergy))])
    let random = AppRouter(
      tab: .random,
      path: [.drink(brandID: .monsterEnergy, backupID: UUID())]
    )
    let stats = AppRouter(tab: .stats, path: [.sillyStats(.brand(.monsterEnergy))])
    let settings = AppRouter(tab: .settings, path: [.notificationSettings])
    let request = AppNavigationRequest(
      selectedTab: .stats,
      scope: .brand(.redBull),
      path: [
        .achievement(
          AchievementInstanceID(achievementID: .collector, scope: .brand(.redBull))
        )
      ]
    )

    let first = AppRouteApplicationCoordinator.apply(
      request,
      currentSelectedTab: .home,
      homeRouter: home,
      logRouter: log,
      randomRouter: random,
      statsRouter: stats,
      settingsRouter: settings
    )
    XCTAssertEqual(home.path, [.brandCollection(.monsterEnergy)])
    XCTAssertEqual(log.path, [.monthlyReport(.brand(.monsterEnergy))])
    XCTAssertEqual(settings.path, [.notificationSettings])
    XCTAssertEqual(stats.scope, .brand(.redBull))
    XCTAssertEqual(stats.path, request.path)
    XCTAssertEqual(
      first,
      AppRouteApplicationResult(
        selectedTab: .stats,
        replaysStatsTimeline: true,
        presentsExactAchievement: true
      )
    )

    let legacyLogLink = AppRouteApplicationCoordinator.apply(
      AppNavigationRequest(selectedTab: .log, scope: .brand(.redBull)),
      currentSelectedTab: .settings,
      homeRouter: home,
      logRouter: log,
      randomRouter: random,
      statsRouter: stats,
      settingsRouter: settings
    )
    XCTAssertEqual(legacyLogLink.selectedTab, .home)
    XCTAssertEqual(legacyLogLink.presentedFridgeFeature, .log)
    XCTAssertEqual(log.scope, .brand(.redBull))

    let legacyRandomLink = AppRouteApplicationCoordinator.apply(
      AppNavigationRequest(selectedTab: .random, scope: .allEnabled),
      currentSelectedTab: .stats,
      homeRouter: home,
      logRouter: log,
      randomRouter: random,
      statsRouter: stats,
      settingsRouter: settings
    )
    XCTAssertEqual(legacyRandomLink.selectedTab, .home)
    XCTAssertEqual(legacyRandomLink.presentedFridgeFeature, .random)
    XCTAssertEqual(random.scope, .allEnabled)

    let repeated = AppRouteApplicationCoordinator.apply(
      request,
      currentSelectedTab: .stats,
      homeRouter: home,
      logRouter: log,
      randomRouter: random,
      statsRouter: stats,
      settingsRouter: settings
    )
    XCTAssertFalse(repeated.replaysStatsTimeline)
    XCTAssertTrue(repeated.presentsExactAchievement)
    XCTAssertEqual(stats.path.count, 1)
  }

  @MainActor
  func testRouterPublishesCombinedScopeAndPathAsOneStateChange() {
    let router = AppRouter(tab: .home)
    var publicationCount = 0
    let observation = router.objectWillChange.sink { publicationCount += 1 }

    router.apply(scope: .allEnabled, path: [.allEnabledCollection])

    XCTAssertEqual(router.scope, .allEnabled)
    XCTAssertEqual(router.path, [.allEnabledCollection])
    XCTAssertEqual(publicationCount, 1)
    withExtendedLifetime(observation) {}
  }

  @MainActor
  func testRouterIgnoresAnIdenticalCombinedNavigationState() {
    let path: [AppRoute] = [.allEnabledCollection]
    let router = AppRouter(tab: .home, path: path, scope: .allEnabled)
    var publicationCount = 0
    let observation = router.objectWillChange.sink { publicationCount += 1 }

    // Route restoration and an inbound request can legitimately resolve to the same destination.
    // Treating that as a no-op avoids a redundant NavigationStack update in the same frame.
    router.apply(scope: .allEnabled, path: path)

    XCTAssertEqual(publicationCount, 0)
    XCTAssertEqual(router.scope, .allEnabled)
    XCTAssertEqual(router.path, path)
    withExtendedLifetime(observation) {}
  }

  @MainActor
  func testRapidRouteApplicationsLeaveEachRouterAtItsLatestCompleteState() {
    let home = AppRouter(tab: .home)
    let log = AppRouter(tab: .log)
    let random = AppRouter(tab: .random)
    let stats = AppRouter(tab: .stats)
    let settings = AppRouter(tab: .settings)
    let firstStatsPath: [AppRoute] = [.monthlyReport(.brand(.monsterEnergy))]
    let finalStatsPath: [AppRoute] = [.yearInReview(.allEnabled)]

    // These requests model a URL and notification arriving in adjacent update cycles. Every
    // application publishes one complete scope/path pair, and the newest valid route wins.
    _ = AppRouteApplicationCoordinator.apply(
      AppNavigationRequest(
        selectedTab: .stats,
        scope: .brand(.monsterEnergy),
        path: firstStatsPath
      ),
      currentSelectedTab: .home,
      homeRouter: home,
      logRouter: log,
      randomRouter: random,
      statsRouter: stats,
      settingsRouter: settings
    )
    let finalResult = AppRouteApplicationCoordinator.apply(
      AppNavigationRequest(
        selectedTab: .stats,
        scope: .allEnabled,
        path: finalStatsPath
      ),
      currentSelectedTab: .stats,
      homeRouter: home,
      logRouter: log,
      randomRouter: random,
      statsRouter: stats,
      settingsRouter: settings
    )

    XCTAssertEqual(stats.scope, .allEnabled)
    XCTAssertEqual(stats.path, finalStatsPath)
    XCTAssertEqual(finalResult.selectedTab, .stats)
    XCTAssertFalse(finalResult.replaysStatsTimeline)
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

  func testUnknownFutureRouteKindDropsOnlyNavigationConvenienceState() throws {
    let futureJSON = """
      {
        "formatVersion": 1,
        "brands": [
          {
            "brandIDRaw": "monster-energy",
            "isEnabled": true,
            "isVisibleInFridge": true,
            "logicalOrder": 0
          }
        ],
        "lastOpenedBrandIDRaw": "monster-energy",
        "startupModeRaw": "last-destination",
        "lastNavigationSnapshot": {
          "version": 2,
          "selectedTab": "home",
          "scope": { "kind": "brand", "brandID": "monster-energy" },
          "path": [{ "kind": "future-route-kind" }]
        }
      }
      """

    let document = try JSONDecoder().decode(
      BrandPreferencesDocument.self,
      from: Data(futureJSON.utf8)
    )
    XCTAssertEqual(document.brands.map(\.brandIDRaw), [BrandID.monsterEnergy.rawValue])
    XCTAssertEqual(document.startupMode, .lastDestination)
    XCTAssertEqual(document.lastOpenedBrandIDRaw, BrandID.monsterEnergy.rawValue)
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

  func testStartupRejectsDuplicateDurableDrinkIdentityAsAmbiguous() {
    let duplicatedID = UUID()
    var preferences = enabledTwoBrandPreferences()
    preferences.setStartupMode(.lastDestination)
    preferences.lastNavigationSnapshot = AppNavigationSnapshot(
      selectedTab: .home,
      scope: .brand(.redBull),
      path: [
        .brandCollection(.redBull),
        .drink(brandID: .redBull, backupID: duplicatedID),
      ]
    )

    let identity = DrinkRouteIdentity(brandID: .redBull, backupID: duplicatedID)
    XCTAssertEqual(
      resolve(preferences: preferences, drinks: [identity, identity]),
      AppStartupResolution(
        selectedTab: .home,
        scope: .brand(.redBull),
        path: [.brandCollection(.redBull)]
      )
    )
  }

  func testLiveScopeReconciliationLeavesAllEnabledAndReplacesDisabledBrand() {
    var preferences = enabledTwoBrandPreferences()
    preferences.setEnabled(false, for: .monsterEnergy)

    XCTAssertEqual(
      AppNavigationPolicy.reconciledLiveScope(
        .brand(.monsterEnergy),
        for: .stats,
        preferences: preferences
      ),
      .brand(.redBull)
    )
    XCTAssertEqual(
      AppNavigationPolicy.reconciledLiveScope(
        .allEnabled,
        for: .stats,
        preferences: preferences
      ),
      .allEnabled
    )
    XCTAssertEqual(
      AppNavigationPolicy.reconciledLiveScope(
        .allIncludingDisabled,
        for: .stats,
        preferences: preferences
      ),
      .allIncludingDisabled
    )
    XCTAssertEqual(
      AppNavigationPolicy.reconciledLiveScope(
        .allIncludingDisabled,
        for: .log,
        preferences: preferences
      ),
      .allEnabled
    )
  }

  func testSavedStatsCanRestoreExplicitIncludeDisabledScope() {
    var preferences = enabledTwoBrandPreferences()
    preferences.setEnabled(false, for: .monsterEnergy)
    preferences.setStartupMode(.lastDestination)
    preferences.lastNavigationSnapshot = AppNavigationSnapshot(
      selectedTab: .stats,
      scope: .allIncludingDisabled,
      path: [.sillyStats(.allIncludingDisabled)]
    )

    XCTAssertEqual(
      resolve(preferences: preferences),
      AppStartupResolution(
        selectedTab: .stats,
        scope: .allIncludingDisabled,
        path: [.sillyStats(.allIncludingDisabled)]
      )
    )
  }

  func testGlobalSettingsUsesARealEnabledMaintenanceBrand() {
    var preferences = enabledTwoBrandPreferences()
    preferences.setEnabled(false, for: .monsterEnergy)

    XCTAssertEqual(
      AppNavigationPolicy.settingsBrandID(
        for: .allEnabled,
        lastSelectedBrandID: .monsterEnergy,
        preferences: preferences
      ),
      .redBull
    )
    XCTAssertEqual(
      AppNavigationPolicy.settingsBrandID(
        for: .brand(.redBull),
        lastSelectedBrandID: .monsterEnergy,
        preferences: preferences
      ),
      .redBull
    )

    preferences.setEnabled(false, for: .redBull)
    XCTAssertNil(
      AppNavigationPolicy.settingsBrandID(
        for: .allEnabled,
        lastSelectedBrandID: .monsterEnergy,
        preferences: preferences
      )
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

  @MainActor
  func testNavigationSnapshotPersistenceDoesNotRepublishVisiblePreferences() throws {
    let controller = BrandPreferencesController(document: .defaultDocument())
    var publicationCount = 0
    let observation = controller.objectWillChange.sink { publicationCount += 1 }

    try controller.recordNavigationSnapshot(AppNavigationSnapshot(
      selectedTab: .home,
      scope: .allEnabled,
      path: [.allEnabledCollection]
    ))
    XCTAssertEqual(publicationCount, 0)

    // A real settings edit must still notify every view observing the controller.
    var visibleEdit = controller.document
    visibleEdit.setEnabled(true, for: .redBull)
    try controller.commit(visibleEdit)
    XCTAssertEqual(publicationCount, 1)
    withExtendedLifetime(observation) {}
  }

  private func enabledTwoBrandPreferences() -> BrandPreferencesDocument {
    var preferences = BrandPreferencesDocument.legacySeedDocument()
    preferences.setEnabled(true, for: .redBull)
    return preferences
  }

  private func resolve(
    preferences: BrandPreferencesDocument,
    drinks: [DrinkRouteIdentity] = [],
    catalogueDrinks: Set<DrinkKey> = [],
    packs: [ExpeditionPackRouteIdentity] = []
  ) -> AppStartupResolution {
    AppNavigationPolicy.resolveStartup(
      preferences: preferences,
      drinks: drinks,
      catalogueDrinks: catalogueDrinks,
      expeditionPacks: packs
    )
  }
}
