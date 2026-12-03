import XCTest

@testable import Sipped

final class AppInboundNavigationTests: XCTestCase {
  @MainActor
  func testColdModalURLLeavesFollowingShortcutQueuedUntilStartupUncovers() throws {
    let inbox = AppRouteInbox()
    let consumer = UUID()
    let url = try XCTUnwrap(URL(string: "sipped://v1/global/new-drink"))
    let shortcut = AppNavigationRequest(selectedTab: .home, scope: .allEnabled, presentation: .scanBarcode)
    let invocation = UUID()
    inbox.receive(url)
    inbox.enqueueShortcut(shortcut, invocationID: invocation)
    inbox.registerConsumer(consumer, isActive: true)

    let first = try XCTUnwrap(inbox.claimNext(for: consumer))
    XCTAssertEqual(first.envelope.source, .url(url.absoluteString))
    XCTAssertTrue(inbox.acknowledge(first))

    // Applying the first route stages a modal whose binding is unavailable under the cover.
    XCTAssertTrue(AppRouteApplicationCoordinator.shouldPauseInboundDrain(
      isStartupCovered: true, after: first.envelope.source, hasPendingPresentation: true
    ))
    XCTAssertFalse(AppRouteApplicationCoordinator.shouldPauseInboundDrain(
      isStartupCovered: true, after: first.envelope.source, hasPendingPresentation: false
    ))
    XCTAssertEqual(inbox.pendingCount, 1)

    // Once the cover and modal are gone, the original shortcut can be claimed and consumed once.
    let second = try XCTUnwrap(inbox.claimNext(for: consumer))
    XCTAssertEqual(second.envelope.source, .appShortcut(invocation))
    XCTAssertFalse(AppRouteApplicationCoordinator.shouldPauseInboundDrain(
      isStartupCovered: false, after: second.envelope.source, hasPendingPresentation: false
    ))
    XCTAssertTrue(inbox.acknowledge(second))
    XCTAssertNil(inbox.claimNext(for: consumer))
  }

  func testSmartShelfURLAndSavedRouteRetainOnlyStableIdentityDuringHydration() throws {
    let id = UUID()
    let request = AppNavigationRequest.smartShelf(id)
    let url = try AppRouteURLCodec.url(for: request)
    XCTAssertEqual(url.absoluteString, "sipped://v1/global/smart-shelf/\(id.uuidString.lowercased())")
    XCTAssertEqual(try AppRouteURLCodec.request(from: url), request)
    XCTAssertEqual(try JSONDecoder().decode(AppNavigationRequest.self, from: JSONEncoder().encode(request)), request)
    // No inventory lookup or display-name substitution is required before the destination mounts.
    XCTAssertEqual(AppRouteValidator.validate(request, preferences: .legacySeedDocument(), inventory: .init()), .ready(request))
    XCTAssertThrowsError(try AppRouteURLCodec.request(from: XCTUnwrap(URL(string: "sipped://v1/global/smart-shelf/not-a-uuid"))))
    let malformed = AppNavigationRequest(selectedTab: .home, scope: .brand(.monsterEnergy), path: [.smartShelf(id)])
    if case .ready = AppRouteValidator.validate(malformed, preferences: .legacySeedDocument(), inventory: .init()) {
      XCTFail("A shelf must resolve its own scope, rather than trust a supplied brand")
    }
  }

  func testDocumentedDrinkAndGlobalStatsURLsRoundTripExactly() throws {
    let backupID = UUID(uuidString: "CB3D1E3E-C011-45A6-8C2D-137D13A1EACB")!
    let drinkRequest = AppNavigationRequest(
      selectedTab: .home,
      scope: .brand(.redBull),
      path: [
        .brandCollection(.redBull),
        .drink(brandID: .redBull, backupID: backupID),
      ]
    )
    let drinkURL = try AppRouteURLCodec.url(for: drinkRequest)

    XCTAssertEqual(
      drinkURL.absoluteString,
      "sipped://v1/brand/red-bull/drink/cb3d1e3e-c011-45a6-8c2d-137d13a1eacb"
    )
    XCTAssertEqual(try AppRouteURLCodec.request(from: drinkURL), drinkRequest)

    let statsURL = try XCTUnwrap(URL(string: "sipped://v1/global/stats"))
    XCTAssertEqual(
      try AppRouteURLCodec.request(from: statsURL),
      AppNavigationRequest(selectedTab: .stats, scope: .allEnabled)
    )
    XCTAssertEqual(
      try AppRouteURLCodec.url(
        for: AppNavigationRequest(selectedTab: .stats, scope: .allEnabled)
      ),
      statsURL
    )
  }

  func testEverySupportedCanonicalURLRoundTripsThroughOneRequestModel() throws {
    let backupID = UUID()
    let packID = UUID()
    let requests: [AppNavigationRequest] = [
      .fridge,
      AppNavigationRequest(
        selectedTab: .home,
        scope: .allEnabled,
        presentation: .newDrink
      ),
      AppNavigationRequest(selectedTab: .log, scope: .allEnabled),
      AppNavigationRequest(selectedTab: .random, scope: .allEnabled),
      AppNavigationRequest(selectedTab: .stats, scope: .allEnabled),
      AppNavigationRequest(selectedTab: .settings, scope: .allEnabled),
      AppNavigationRequest(
        selectedTab: .home,
        scope: .allEnabled,
        path: [.allEnabledCollection]
      ),
      AppNavigationRequest(
        selectedTab: .stats,
        scope: .allEnabled,
        path: [.achievements(.allEnabled)]
      ),
      AppNavigationRequest(
        selectedTab: .stats,
        scope: .allEnabled,
        path: [
          .achievement(AchievementInstanceID(achievementID: .firstSip, scope: .global))
        ]
      ),
      AppNavigationRequest(
        selectedTab: .settings,
        scope: .allEnabled,
        path: [.brandManagement]
      ),
      AppNavigationRequest(
        selectedTab: .settings,
        scope: .allEnabled,
        path: [.notificationSettings]
      ),
      .collection(.redBull),
      AppNavigationRequest(
        selectedTab: .home,
        scope: .brand(.redBull),
        presentation: .newDrink
      ),
      AppNavigationRequest(
        selectedTab: .home,
        scope: .brand(.redBull),
        path: [.wishlist(.redBull)]
      ),
      AppNavigationRequest(
        selectedTab: .home,
        scope: .brand(.redBull),
        path: [
          .brandCollection(.redBull),
          .drink(brandID: .redBull, backupID: backupID),
        ]
      ),
      AppNavigationRequest(
        selectedTab: .home,
        scope: .brand(.redBull),
        path: [
          .brandCollection(.redBull),
          .catalogueDrink(DrinkKey(brandID: .redBull, catalogueDrinkID: "original")),
        ]
      ),
      AppNavigationRequest(selectedTab: .log, scope: .brand(.redBull)),
      AppNavigationRequest(selectedTab: .random, scope: .brand(.redBull)),
      AppNavigationRequest(selectedTab: .stats, scope: .brand(.redBull)),
      AppNavigationRequest(
        selectedTab: .stats,
        scope: .brand(.redBull),
        path: [.achievements(.brand(.redBull))]
      ),
      AppNavigationRequest(
        selectedTab: .stats,
        scope: .brand(.redBull),
        path: [
          .achievement(
            AchievementInstanceID(achievementID: .collector, scope: .brand(.redBull))
          )
        ]
      ),
      AppNavigationRequest(
        selectedTab: .home,
        scope: .brand(.monsterEnergy),
        path: [.brandCollection(.monsterEnergy), .expeditions(.monsterEnergy)]
      ),
      AppNavigationRequest(
        selectedTab: .home,
        scope: .brand(.monsterEnergy),
        path: [
          .brandCollection(.monsterEnergy),
          .expeditions(.monsterEnergy),
          .expeditionPack(brandID: .monsterEnergy, instanceID: packID),
        ]
      ),
      AppNavigationRequest(
        selectedTab: .settings,
        scope: .brand(.redBull),
        path: [.missingData(brandID: .redBull, categoryRaw: "image")]
      ),
    ]

    for request in requests {
      let url = try AppRouteURLCodec.url(for: request)
      XCTAssertEqual(try AppRouteURLCodec.request(from: url), request, url.absoluteString)
    }
  }

  func testNewDrinkURLsRoundTripAsPresentationEventsWithoutInventingAStackRoute() throws {
    let globalURL = try XCTUnwrap(URL(string: "sipped://v1/global/new-drink"))
    let brandURL = try XCTUnwrap(URL(string: "sipped://v1/brand/red-bull/new-drink"))
    let global = AppNavigationRequest(
      selectedTab: .home,
      scope: .allEnabled,
      presentation: .newDrink
    )
    let brand = AppNavigationRequest(
      selectedTab: .home,
      scope: .brand(.redBull),
      presentation: .newDrink
    )

    XCTAssertEqual(try AppRouteURLCodec.request(from: globalURL), global)
    XCTAssertEqual(try AppRouteURLCodec.url(for: global), globalURL)
    XCTAssertEqual(try AppRouteURLCodec.request(from: brandURL), brand)
    XCTAssertEqual(try AppRouteURLCodec.url(for: brand), brandURL)
    XCTAssertTrue(global.path.isEmpty)
    XCTAssertTrue(brand.path.isEmpty)
    XCTAssertEqual(
      AppRouteValidator.validate(
        brand,
        preferences: enabledTwoBrandPreferences(),
        inventory: AppNavigationInventory()
      ),
      .ready(brand)
    )
  }

  func testNavigationRequestsFromBeforePresentationEventsStillDecode() throws {
    // The optional presentation field was added for widgets. Omitting it must continue to decode
    // every previously persisted startup destination as an ordinary navigation-only request.
    let legacyJSON = #"{"selectedTab":"stats","scope":{"kind":"all-enabled"},"path":[]}"#

    XCTAssertEqual(
      try JSONDecoder().decode(
        AppNavigationRequest.self,
        from: try XCTUnwrap(legacyJSON.data(using: .utf8))
      ),
      AppNavigationRequest(selectedTab: .stats, scope: .allEnabled)
    )
  }

  func testValidatorRejectsNewDrinkPresentationOutsideHomeAndRecoversDisabledBrand() {
    let invalid = AppNavigationRequest(
      selectedTab: .stats,
      scope: .allEnabled,
      presentation: .newDrink
    )
    XCTAssertEqual(
      recoveryReason(
        AppRouteValidator.validate(
          invalid,
          preferences: enabledTwoBrandPreferences(),
          inventory: AppNavigationInventory()
        )
      ),
      .unsupportedDestination
    )

    var preferences = enabledTwoBrandPreferences()
    preferences.setEnabled(false, for: .redBull)
    let disabled = AppNavigationRequest(
      selectedTab: .home,
      scope: .brand(.redBull),
      presentation: .newDrink
    )
    XCTAssertEqual(
      recoveryReason(
        AppRouteValidator.validate(
          disabled,
          preferences: preferences,
          inventory: AppNavigationInventory()
        )
      ),
      .disabledBrand
    )
  }

  func testURLParserRejectsMalformedAndUnsupportedInputs() throws {
    try assertURL("https://v1/global/stats", failsWith: .unsupportedScheme)
    try assertURL("sipped://v2/global/stats", failsWith: .unsupportedVersion)
    try assertURL("sipped:/global/stats", failsWith: .malformedURL)
    try assertURL("sipped://v1/brand/red-bull/drink/not-a-uuid", failsWith: .invalidIdentifier)
    try assertURL("sipped://v1/global/stats/extra", failsWith: .unsupportedDestination)
    try assertURL("sipped://v1/brand/red%2Fbull/collection", failsWith: .malformedURL)
    try assertURL("sipped://v1/global/stats?scope=monster", failsWith: .malformedURL)
    try assertURL("sipped://v1/global/stats#detail", failsWith: .malformedURL)
    try assertURL("sipped://v1/future/stats", failsWith: .unsupportedDestination)
    try assertURL("sipped://v1/brand/Red-Bull/collection", failsWith: .invalidIdentifier)
  }

  func testURLParsingPreservesUnknownBrandRawIdentity() throws {
    let url = try XCTUnwrap(URL(string: "sipped://v1/brand/future-brand/collection"))
    XCTAssertEqual(
      try AppRouteURLCodec.request(from: url),
      .collection(BrandID(rawValue: "future-brand"))
    )
  }

  func testEncoderRejectsBrandIdentityThatCannotRoundTripAsRouteSlug() {
    XCTAssertThrowsError(
      try AppRouteURLCodec.url(
        for: .collection(BrandID(rawValue: "Future.Brand"))
      )
    ) { error in
      XCTAssertEqual(error as? AppRouteURLCodecError, .invalidIdentifier)
    }
  }

  func testUnsupportedBrandURLPreservesProvenContextForCollectionFallback() throws {
    let url = try XCTUnwrap(
      URL(string: "sipped://v1/brand/red-bull/future-destination")
    )
    XCTAssertEqual(AppRouteURLCodec.provenBrandID(in: url), .redBull)
    XCTAssertThrowsError(try AppRouteURLCodec.request(from: url)) { error in
      XCTAssertEqual(error as? AppRouteURLCodecError, .unsupportedDestination)
    }

    let recovery = AppRouteValidator.rejectedURLRecovery(
      urlString: url.absoluteString,
      error: .unsupportedDestination,
      brandID: .redBull,
      preferences: enabledTwoBrandPreferences()
    )
    XCTAssertEqual(recovery.reason, .unsupportedDestination)
    XCTAssertEqual(recovery.brandID, .redBull)
    XCTAssertEqual(recovery.fallback, .collection(.redBull))

    let unknownID = BrandID(rawValue: "future-brand")
    let unknownRecovery = AppRouteValidator.rejectedURLRecovery(
      urlString: "sipped://v1/brand/future-brand/future-destination",
      error: .unsupportedDestination,
      brandID: unknownID,
      preferences: enabledTwoBrandPreferences()
    )
    XCTAssertEqual(unknownRecovery.reason, .unknownBrand)
    XCTAssertEqual(unknownRecovery.brandID, unknownID)
  }

  func testValidatorOpensHiddenEnabledBrandButExplainsDisabledAndUnknownBrands() {
    var hiddenPreferences = enabledTwoBrandPreferences()
    hiddenPreferences.setVisibleInFridge(false, for: .redBull)
    let request = AppNavigationRequest.collection(.redBull)

    XCTAssertEqual(
      AppRouteValidator.validate(
        request,
        preferences: hiddenPreferences,
        inventory: AppNavigationInventory()
      ),
      .ready(request)
    )

    var disabledPreferences = hiddenPreferences
    disabledPreferences.setEnabled(false, for: .redBull)
    XCTAssertEqual(
      recoveryReason(
        AppRouteValidator.validate(
          request,
          preferences: disabledPreferences,
          inventory: AppNavigationInventory()
        )
      ),
      .disabledBrand
    )

    let unknownID = BrandID(rawValue: "future-brand")
    let unknownPreferences = BrandPreferencesDocument(brands: [
      BrandPreference(
        brandIDRaw: unknownID.rawValue,
        isEnabled: true,
        isVisibleInFridge: false,
        logicalOrder: 0
      )
    ])
    let unknownResult = AppRouteValidator.validate(
      .collection(unknownID),
      preferences: unknownPreferences,
      inventory: AppNavigationInventory()
    )
    XCTAssertEqual(recoveryReason(unknownResult), .unknownBrand)
    XCTAssertEqual(recoveryBrandID(unknownResult), unknownID)
  }

  func testValidatorRejectsKnownBrandThatIsNotReadyForSelection() throws {
    let source = try XCTUnwrap(BrandRegistry.legacyCompatibility.definition(for: .monsterEnergy))
    let recognisedOnly = BrandDefinition(
      id: source.id,
      displayName: source.displayName,
      shortDisplayName: source.shortDisplayName,
      aliases: source.aliases,
      defaultOrder: source.defaultOrder,
      readiness: .recognised,
      catalogueAvailability: source.catalogueAvailability,
      cataloguePackID: source.cataloguePackID,
      capabilities: source.capabilities,
      themeRecommendations: source.themeRecommendations,
      fallbackVisual: source.fallbackVisual,
      terminology: source.terminology
    )
    let registry = try BrandRegistry(definitions: [recognisedOnly])

    XCTAssertEqual(
      recoveryReason(
        AppRouteValidator.validate(
          .collection(.monsterEnergy),
          preferences: .defaultDocument(registry: registry),
          inventory: AppNavigationInventory(),
          registry: registry
        )
      ),
      .unsupportedDestination
    )
  }

  func testValidatorDistinguishesMissingAmbiguousAndCrossBrandDrinkIdentity() {
    let backupID = UUID()
    let request = AppNavigationRequest(
      selectedTab: .home,
      scope: .brand(.redBull),
      path: [
        .brandCollection(.redBull),
        .drink(brandID: .redBull, backupID: backupID),
      ]
    )
    let preferences = enabledTwoBrandPreferences()
    XCTAssertEqual(
      recoveryReason(
        AppRouteValidator.validate(
          request,
          preferences: preferences,
          inventory: AppNavigationInventory()
        )
      ),
      .missingEntity
    )

    let redBullIdentity = DrinkRouteIdentity(brandID: .redBull, backupID: backupID)
    XCTAssertEqual(
      recoveryReason(
        AppRouteValidator.validate(
          request,
          preferences: preferences,
          inventory: AppNavigationInventory(drinks: [redBullIdentity, redBullIdentity])
        )
      ),
      .ambiguousEntity
    )

    let crossBrandInventory = AppNavigationInventory(drinks: [
      DrinkRouteIdentity(brandID: .monsterEnergy, backupID: backupID),
      redBullIdentity,
    ])
    XCTAssertEqual(
      AppRouteValidator.validate(
        request,
        preferences: preferences,
        inventory: crossBrandInventory
      ),
      .ready(request)
    )
  }

  func testValidatorChecksExactAchievementScopeAndBrandCapabilities() {
    let preferences = enabledTwoBrandPreferences()
    let global = AppNavigationRequest(
      selectedTab: .stats,
      scope: .allEnabled,
      path: [.achievement(AchievementInstanceID(achievementID: .firstSip, scope: .global))]
    )
    XCTAssertEqual(
      AppRouteValidator.validate(
        global,
        preferences: preferences,
        inventory: AppNavigationInventory()
      ),
      .ready(global)
    )

    let reusable = brandAchievementRequest(.collector, brandID: .redBull)
    XCTAssertEqual(
      AppRouteValidator.validate(
        reusable,
        preferences: preferences,
        inventory: AppNavigationInventory()
      ),
      .ready(reusable)
    )
    XCTAssertEqual(
      recoveryReason(
        AppRouteValidator.validate(
          brandAchievementRequest(.firstSip, brandID: .redBull),
          preferences: preferences,
          inventory: AppNavigationInventory()
        )
      ),
      .unsupportedDestination
    )
    XCTAssertEqual(
      recoveryReason(
        AppRouteValidator.validate(
          brandAchievementRequest(.editionHunter, brandID: .redBull),
          preferences: preferences,
          inventory: AppNavigationInventory()
        )
      ),
      .unsupportedDestination
    )

    let monsterSpecific = brandAchievementRequest(.editionHunter, brandID: .monsterEnergy)
    XCTAssertEqual(
      AppRouteValidator.validate(
        monsterSpecific,
        preferences: preferences,
        inventory: AppNavigationInventory()
      ),
      .ready(monsterSpecific)
    )
  }

  func testValidatorRequiresOneExactBrandScopedExpeditionPack() {
    let instanceID = UUID()
    let request = AppNavigationRequest(
      selectedTab: .home,
      scope: .brand(.redBull),
      path: [
        .brandCollection(.redBull),
        .expeditions(.redBull),
        .expeditionPack(brandID: .redBull, instanceID: instanceID),
      ]
    )
    let preferences = enabledTwoBrandPreferences()
    let redBullIdentity = ExpeditionPackRouteIdentity(
      brandID: .redBull,
      instanceID: instanceID
    )

    XCTAssertEqual(
      AppRouteValidator.validate(
        request,
        preferences: preferences,
        inventory: AppNavigationInventory(expeditionPacks: [redBullIdentity])
      ),
      .ready(request)
    )
    XCTAssertEqual(
      recoveryReason(
        AppRouteValidator.validate(
          request,
          preferences: preferences,
          inventory: AppNavigationInventory(expeditionPacks: [
            ExpeditionPackRouteIdentity(
              brandID: .monsterEnergy,
              instanceID: instanceID
            )
          ])
        )
      ),
      .missingEntity
    )
    XCTAssertEqual(
      recoveryReason(
        AppRouteValidator.validate(
          request,
          preferences: preferences,
          inventory: AppNavigationInventory(expeditionPacks: [
            redBullIdentity, redBullIdentity,
          ])
        )
      ),
      .ambiguousEntity
    )
  }

  func testSettingsGrammarKeepsGlobalRoutesExactAndMissingDataWithinOneBrand() {
    let monsterID = UUID()
    let redBullID = UUID()
    let preferences = enabledTwoBrandPreferences()
    let inventory = AppNavigationInventory(drinks: [
      DrinkRouteIdentity(brandID: .monsterEnergy, backupID: monsterID),
      DrinkRouteIdentity(brandID: .redBull, backupID: redBullID),
    ])

    let valid = AppNavigationRequest(
      selectedTab: .settings,
      scope: .brand(.redBull),
      path: [
        .missingData(brandID: .redBull, categoryRaw: "image"),
        .drink(brandID: .redBull, backupID: redBullID),
      ]
    )
    XCTAssertEqual(
      AppRouteValidator.validate(
        valid,
        preferences: preferences,
        inventory: inventory
      ),
      .ready(valid)
    )

    let malformedRequests = [
      AppNavigationRequest(
        selectedTab: .settings,
        scope: .allEnabled,
        path: [
          .notificationSettings,
          .drink(brandID: .monsterEnergy, backupID: monsterID),
        ]
      ),
      AppNavigationRequest(
        selectedTab: .settings,
        scope: .allEnabled,
        path: [.missingData(brandID: .redBull, categoryRaw: "image")]
      ),
      AppNavigationRequest(
        selectedTab: .settings,
        scope: .brand(.redBull),
        path: [
          .missingData(brandID: .redBull, categoryRaw: "image"),
          .drink(brandID: .monsterEnergy, backupID: monsterID),
        ]
      ),
    ]
    for request in malformedRequests {
      XCTAssertEqual(
        recoveryReason(
          AppRouteValidator.validate(
            request,
            preferences: preferences,
            inventory: inventory
          )
        ),
        .unsupportedDestination
      )
    }
  }

  func testMissingDataStoryRouteFollowsTheBrandsStorySetting() {
    let request = AppNavigationRequest(
      selectedTab: .settings,
      scope: .brand(.redBull),
      path: [.missingData(brandID: .redBull, categoryRaw: "story")]
    )
    var preferences = enabledTwoBrandPreferences()
    preferences.setShowsStories(false, for: .redBull)

    XCTAssertEqual(
      recoveryReason(AppRouteValidator.validate(
        request,
        preferences: preferences,
        inventory: AppNavigationInventory()
      )),
      .unsupportedDestination
    )

    preferences.setShowsStories(true, for: .redBull)
    XCTAssertEqual(
      AppRouteValidator.validate(
        request,
        preferences: preferences,
        inventory: AppNavigationInventory()
      ),
      .ready(request)
    )
  }

  @MainActor
  func testInboxRetainsFIFOItemsUntilExactAcknowledgement() throws {
    let inbox = AppRouteInbox(maximumCount: 4)
    let consumerID = UUID()
    inbox.registerConsumer(consumerID, isActive: true)
    inbox.receive(try XCTUnwrap(URL(string: "sipped://v1/global/stats")))
    inbox.receive(try XCTUnwrap(URL(string: "sipped://v1/brand/red-bull/collection")))

    let first = try XCTUnwrap(inbox.claimNext(for: consumerID))
    XCTAssertEqual(first.envelope.payload, .request(
      AppNavigationRequest(selectedTab: .stats, scope: .allEnabled)
    ))
    let invalidClaim = AppInboundRouteClaim(
      token: UUID(),
      consumerID: consumerID,
      envelope: first.envelope
    )
    XCTAssertFalse(inbox.acknowledge(invalidClaim))
    XCTAssertEqual(inbox.pendingCount, 2)
    XCTAssertTrue(inbox.acknowledge(first))

    let second = try XCTUnwrap(inbox.claimNext(for: consumerID))
    XCTAssertEqual(second.envelope.payload, .request(.collection(.redBull)))
    XCTAssertTrue(inbox.acknowledge(second))
    XCTAssertNil(inbox.claimNext(for: consumerID))
    XCTAssertEqual(inbox.pendingCount, 0)
  }

  @MainActor
  func testURLQueuedBeforeRootConsumerRegistrationRemainsClaimable() throws {
    let inbox = AppRouteInbox()
    let futureRootConsumerID = UUID()
    inbox.receive(
      try XCTUnwrap(URL(string: "sipped://v1/global/stats")),
      targetConsumerID: futureRootConsumerID
    )

    XCTAssertNil(inbox.claimNext(for: futureRootConsumerID))
    inbox.registerConsumer(futureRootConsumerID, isActive: true)
    let claim = try XCTUnwrap(inbox.claimNext(for: futureRootConsumerID))
    XCTAssertEqual(
      claim.envelope.payload,
      .request(AppNavigationRequest(selectedTab: .stats, scope: .allEnabled))
    )
    XCTAssertTrue(inbox.acknowledge(claim))
  }

  @MainActor
  func testInboxQueuesMalformedURLAndExactNotificationWithoutCollapsingEither() throws {
    let inbox = AppRouteInbox()
    let consumerID = UUID()
    inbox.registerConsumer(consumerID, isActive: true)
    inbox.receive(try XCTUnwrap(URL(string: "sipped://v9/global/stats")))
    let notificationRequest = brandAchievementRequest(.collector, brandID: .redBull)
    inbox.enqueueNotification(notificationRequest)

    let rejected = try XCTUnwrap(inbox.claimNext(for: consumerID))
    XCTAssertEqual(
      rejected.envelope.payload,
      .rejectedURL(
        rawURL: "sipped://v9/global/stats",
        error: .unsupportedVersion,
        brandID: nil
      )
    )
    XCTAssertTrue(inbox.acknowledge(rejected))
    XCTAssertEqual(
      inbox.claimNext(for: consumerID)?.envelope.payload,
      .request(notificationRequest)
    )
  }

  @MainActor
  func testInboxRetainsRejectedNotificationForVisibleRecovery() throws {
    let inbox = AppRouteInbox()
    let consumerID = UUID()
    inbox.registerConsumer(consumerID, isActive: true)
    inbox.enqueueRejectedNotification(reason: .unsupportedRouteVersion)

    let claim = try XCTUnwrap(inbox.claimNext(for: consumerID))
    XCTAssertEqual(
      claim.envelope.payload,
      .rejectedNotification(reason: .unsupportedRouteVersion)
    )
    XCTAssertEqual(claim.envelope.source, .notification)
    XCTAssertTrue(inbox.acknowledge(claim))
    XCTAssertNil(inbox.claimNext(for: consumerID))
  }

  @MainActor
  func testInboxTargetsURLToReceivingSceneAndRejectsStaleConsumerAcknowledgement() throws {
    let inbox = AppRouteInbox()
    let receivingSceneID = UUID()
    let otherSceneID = UUID()
    inbox.registerConsumer(receivingSceneID, isActive: true)
    inbox.registerConsumer(otherSceneID, isActive: true)
    inbox.receive(
      try XCTUnwrap(URL(string: "sipped://v1/global/stats")),
      targetConsumerID: receivingSceneID
    )

    XCTAssertNil(inbox.claimNext(for: otherSceneID))
    let claim = try XCTUnwrap(inbox.claimNext(for: receivingSceneID))
    inbox.setConsumer(receivingSceneID, isActive: false)
    XCTAssertFalse(inbox.acknowledge(claim))

    inbox.setConsumer(receivingSceneID, isActive: true)
    let reclaimed = try XCTUnwrap(inbox.claimNext(for: receivingSceneID))
    XCTAssertEqual(reclaimed.envelope.id, claim.envelope.id)
    XCTAssertNotEqual(reclaimed.token, claim.token)
    XCTAssertFalse(inbox.acknowledge(claim))
    XCTAssertTrue(inbox.acknowledge(reclaimed))
  }

  @MainActor
  func testInboxRetargetsURLWhenReceivingSceneClosesBeforeConsumption() throws {
    let inbox = AppRouteInbox()
    let closingSceneID = UUID()
    let remainingSceneID = UUID()
    inbox.registerConsumer(closingSceneID, isActive: true)
    inbox.registerConsumer(remainingSceneID, isActive: true)
    inbox.receive(
      try XCTUnwrap(URL(string: "sipped://v1/brand/red-bull/collection")),
      targetConsumerID: closingSceneID
    )

    inbox.unregisterConsumer(closingSceneID)
    let retargeted = try XCTUnwrap(inbox.claimNext(for: remainingSceneID))
    XCTAssertNil(retargeted.envelope.targetConsumerID)
    XCTAssertEqual(retargeted.envelope.payload, .request(.collection(.redBull)))
  }

  @MainActor
  func testKeyWindowFocusReportedBeforeRegistrationStillWinsNotificationRouting() throws {
    let inbox = AppRouteInbox()
    let keySceneID = UUID()
    let laterBackgroundSceneID = UUID()
    inbox.markConsumerFocused(keySceneID)
    inbox.registerConsumer(keySceneID, isActive: true)
    inbox.registerConsumer(laterBackgroundSceneID, isActive: true)
    inbox.enqueueNotification(
      AppNavigationRequest(selectedTab: .stats, scope: .allEnabled)
    )

    XCTAssertNil(inbox.claimNext(for: laterBackgroundSceneID))
    XCTAssertEqual(
      inbox.claimNext(for: keySceneID)?.envelope.payload,
      .request(AppNavigationRequest(selectedTab: .stats, scope: .allEnabled))
    )
  }

  @MainActor
  func testFocusTransferReclaimsAwaitedNotificationForNewKeyWindow() throws {
    let inbox = AppRouteInbox()
    let firstSceneID = UUID()
    let secondSceneID = UUID()
    inbox.registerConsumer(firstSceneID, isActive: true)
    inbox.registerConsumer(secondSceneID, isActive: true)
    inbox.markConsumerFocused(firstSceneID)
    inbox.enqueueNotification(
      AppNavigationRequest(selectedTab: .stats, scope: .allEnabled)
    )
    let staleClaim = try XCTUnwrap(inbox.claimNext(for: firstSceneID))

    inbox.markConsumerFocused(secondSceneID)
    XCTAssertFalse(inbox.acknowledge(staleClaim))
    let currentClaim = try XCTUnwrap(inbox.claimNext(for: secondSceneID))
    XCTAssertEqual(currentClaim.envelope.id, staleClaim.envelope.id)
    XCTAssertNotEqual(currentClaim.token, staleClaim.token)
  }

  @MainActor
  func testBoundedInboxKeepsActiveClaimAndNewestOverflow() throws {
    let inbox = AppRouteInbox(maximumCount: 1)
    let consumerID = UUID()
    inbox.registerConsumer(consumerID, isActive: true)
    inbox.enqueueNotification(.fridge)
    let activeClaim = try XCTUnwrap(inbox.claimNext(for: consumerID))

    inbox.enqueueNotification(AppNavigationRequest(selectedTab: .log, scope: .allEnabled))
    inbox.enqueueNotification(AppNavigationRequest(selectedTab: .stats, scope: .allEnabled))
    XCTAssertEqual(inbox.pendingCount, 2)
    XCTAssertTrue(inbox.acknowledge(activeClaim))
    XCTAssertEqual(
      inbox.claimNext(for: consumerID)?.envelope.payload,
      .request(AppNavigationRequest(selectedTab: .stats, scope: .allEnabled))
    )
  }

  private func assertURL(
    _ rawURL: String,
    failsWith expectedError: AppRouteURLCodecError
  ) throws {
    let url = try XCTUnwrap(URL(string: rawURL))
    XCTAssertThrowsError(try AppRouteURLCodec.request(from: url)) { error in
      XCTAssertEqual(error as? AppRouteURLCodecError, expectedError, rawURL)
    }
  }

  private func enabledTwoBrandPreferences() -> BrandPreferencesDocument {
    var preferences = BrandPreferencesDocument.legacySeedDocument()
    preferences.setEnabled(true, for: .redBull)
    return preferences
  }

  private func brandAchievementRequest(
    _ achievementID: AchievementID,
    brandID: BrandID
  ) -> AppNavigationRequest {
    AppNavigationRequest(
      selectedTab: .stats,
      scope: .brand(brandID),
      path: [
        .achievement(
          AchievementInstanceID(achievementID: achievementID, scope: .brand(brandID))
        )
      ]
    )
  }

  private func recoveryReason(
    _ result: AppRouteValidationResult
  ) -> AppRouteRecoveryReason? {
    guard case .recovery(let recovery) = result else { return nil }
    return recovery.reason
  }

  private func recoveryBrandID(_ result: AppRouteValidationResult) -> BrandID? {
    guard case .recovery(let recovery) = result else { return nil }
    return recovery.brandID
  }
}
