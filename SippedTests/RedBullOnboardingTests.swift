import SwiftData
import XCTest

@testable import Sipped

final class FridgePlacementPlannerTests: XCTestCase {
  func testPlannerReusesValidPlacementThenChoosesFirstFreeLogicalSlot() {
    let planner = FridgePlacementPlanner()
    let existing = FridgePlacement(
      brandIDRaw: BrandID.redBull.rawValue,
      shelf: 1,
      slot: 0
    )
    let reusable = FridgeLayoutDocument(placements: [
      FridgePlacement(brandIDRaw: BrandID.monsterEnergy.rawValue, shelf: 0, slot: 0),
      existing,
    ])

    XCTAssertEqual(
      planner.resolve(brandID: .redBull, wantsVisible: true, layout: reusable),
      .visible(existing, reusedExisting: true)
    )

    let fresh = FridgeLayoutDocument(placements: [
      FridgePlacement(brandIDRaw: BrandID.monsterEnergy.rawValue, shelf: 0, slot: 0)
    ])
    XCTAssertEqual(
      planner.resolve(brandID: .redBull, wantsVisible: true, layout: fresh),
      .visible(
        FridgePlacement(brandIDRaw: BrandID.redBull.rawValue, shelf: 0, slot: 1),
        reusedExisting: false
      )
    )
  }

  func testFullFridgeFallsBackToHiddenAndHiddenChoicePreservesOldPosition() {
    let planner = FridgePlacementPlanner()
    let full = FridgeLayoutDocument(
      placements: FridgePlacementPlanner.onboardingSlots.enumerated().map { index, slot in
        FridgePlacement(brandIDRaw: "future-\(index)", shelf: slot.shelf, slot: slot.slot)
      }
    )
    XCTAssertEqual(
      planner.resolve(brandID: .redBull, wantsVisible: true, layout: full),
      .hiddenBecauseFull
    )
    let spanningFull = FridgeLayoutDocument(placements: [
      FridgePlacement(brandIDRaw: "wide-top", shelf: 0, slot: 0, span: 2),
      FridgePlacement(brandIDRaw: "wide-bottom", shelf: 1, slot: 0, span: 2),
    ])
    XCTAssertEqual(
      planner.resolve(brandID: .redBull, wantsVisible: true, layout: spanningFull),
      .hiddenBecauseFull
    )

    let previous = FridgePlacement(brandIDRaw: BrandID.redBull.rawValue, shelf: 1, slot: 1)
    let layout = FridgeLayoutDocument(placements: [previous])
    let resolution = planner.resolve(brandID: .redBull, wantsVisible: false, layout: layout)
    XCTAssertEqual(resolution, .hiddenByChoice)
    XCTAssertEqual(planner.applying(resolution, for: .redBull, to: layout), layout)
  }

  func testExistingSpansCannotOverlapOrOverflowCandidateGrid() {
    let planner = FridgePlacementPlanner()
    let overlapping = FridgeLayoutDocument(placements: [
      FridgePlacement(brandIDRaw: BrandID.redBull.rawValue, shelf: 0, slot: 0, span: 2),
      FridgePlacement(brandIDRaw: "future-brand", shelf: 0, slot: 1),
    ])
    XCTAssertEqual(
      planner.resolve(brandID: .redBull, wantsVisible: true, layout: overlapping),
      .visible(
        FridgePlacement(brandIDRaw: BrandID.redBull.rawValue, shelf: 0, slot: 0),
        reusedExisting: false
      )
    )

    let extreme = FridgeLayoutDocument(placements: [
      FridgePlacement(
        brandIDRaw: BrandID.redBull.rawValue,
        shelf: 0,
        slot: Int.max,
        span: Int.max
      )
    ])
    XCTAssertEqual(
      planner.resolve(brandID: .redBull, wantsVisible: true, layout: extreme),
      .visible(
        FridgePlacement(brandIDRaw: BrandID.redBull.rawValue, shelf: 0, slot: 0),
        reusedExisting: false
      )
    )
  }
}

@MainActor
final class RedBullOnboardingModelTests: XCTestCase {
  func testStateMachineLoadsCatalogueAndMovesThroughEveryGuardedStep() throws {
    let catalogue = try RedBullUKCatalogue.load()
    let expedition = try BundledRedBullExpeditionPackLoader.load()
    let model = RedBullOnboardingModel(
      preference: BrandPreferencesDocument.defaultDocument().preference(for: .redBull),
      layout: .defaultDocument(preferences: .defaultDocument()),
      catalogueLoader: { catalogue },
      expeditionLoader: { expedition }
    )

    model.moveForward()
    XCTAssertEqual(model.step, .welcome)
    model.load()
    XCTAssertEqual(model.phase, .ready)
    XCTAssertEqual(model.catalogue?.drinks.count, 25)
    for expectedStep in RedBullOnboardingStep.allCases.dropFirst() {
      model.moveForward()
      XCTAssertEqual(model.step, expectedStep)
    }
    model.moveForward()
    XCTAssertEqual(model.step, .review)
    model.beginSaving()
    XCTAssertEqual(model.phase, .saving)
    model.finishSaving()
    XCTAssertEqual(model.phase, .complete)
  }

  func testMissingCatalogueIsFatalButMissingOptionalExpeditionStillAllowsSetup() throws {
    let catalogue = try RedBullUKCatalogue.load()
    let fatal = RedBullOnboardingModel(
      preference: nil,
      layout: .init(placements: []),
      catalogueLoader: { throw FixtureError.missing },
      expeditionLoader: { throw FixtureError.missing }
    )
    fatal.load()
    guard case .failed = fatal.phase else {
      return XCTFail("A missing catalogue must block enablement.")
    }

    let optionalMissing = RedBullOnboardingModel(
      preference: nil,
      layout: .init(placements: []),
      catalogueLoader: { catalogue },
      expeditionLoader: { throw FixtureError.missing }
    )
    optionalMissing.load()
    XCTAssertEqual(optionalMissing.phase, .ready)
    XCTAssertNotNil(optionalMissing.optionalExpeditionErrorMessage)
    optionalMissing.setIncludeUKExpedition(true)
    XCTAssertFalse(optionalMissing.draft.includeUKExpedition)
  }

  func testInvalidSavedThemeFallsBackToGlobalWhileValidThemeIsRestored() {
    let invalid = BrandPreference(
      brandIDRaw: BrandID.redBull.rawValue,
      isEnabled: false,
      isVisibleInFridge: false,
      logicalOrder: 1,
      selectedThemeRawID: "future-theme"
    )
    let invalidModel = RedBullOnboardingModel(
      preference: invalid,
      layout: .init(placements: [])
    )
    XCTAssertTrue(invalidModel.hasUnavailableSavedTheme)
    XCTAssertEqual(invalidModel.draft.themeChoice, .preserveUnknown("future-theme"))

    var valid = invalid
    valid.selectedThemeRawID = "midnight"
    let validModel = RedBullOnboardingModel(
      preference: valid,
      layout: .init(placements: [])
    )
    XCTAssertFalse(validModel.hasUnavailableSavedTheme)
    XCTAssertEqual(validModel.draft.themeChoice, .specific("midnight"))
  }

  func testImportOfferRequiresExplicitDisabledRedBullIdentity() {
    XCTAssertTrue(
      RedBullOnboardingPolicy.shouldOfferAfterImport(
        importedBrandIDRaws: [nil, BrandID.redBull.rawValue],
        redBullIsEnabled: false
      )
    )
    XCTAssertFalse(
      RedBullOnboardingPolicy.shouldOfferAfterImport(
        importedBrandIDRaws: ["Red Bull", "future-brand"],
        redBullIsEnabled: false
      )
    )
    XCTAssertFalse(
      RedBullOnboardingPolicy.shouldOfferAfterImport(
        importedBrandIDRaws: [BrandID.redBull.rawValue],
        redBullIsEnabled: true
      )
    )
  }

  private enum FixtureError: Error {
    case missing
  }
}

@MainActor
final class RedBullOnboardingCoordinatorTests: XCTestCase {
  func testCompletionEnablesRedBullLastWithoutCreatingCanRows() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let context = fixture.context
    let existingCan = Can(
      name: "Existing Red Bull note",
      brandIDRaw: BrandID.redBull.rawValue,
      status: .wishlist,
      notes: "Keep me"
    )
    context.insert(existingCan)
    try context.save()
    let backupID = existingCan.backupID
    let base = fixture.preferences.document
    let completion = try RedBullOnboardingCoordinator.complete(
      draft: RedBullOnboardingDraft(
        showInFridge: true,
        themeChoice: .global,
        includeUKExpedition: true
      ),
      selectedThemeRawID: nil,
      catalogue: RedBullUKCatalogue.load(),
      expeditionAnalysis: BundledRedBullExpeditionPackLoader.load(),
      basePreferences: base,
      expectedPreferences: base,
      preferencesController: fixture.preferences,
      layoutController: fixture.layout,
      modelContext: context
    )

    let enabled = try XCTUnwrap(fixture.preferences.document.preference(for: .redBull))
    XCTAssertTrue(enabled.isEnabled)
    XCTAssertTrue(enabled.isVisibleInFridge)
    XCTAssertNil(enabled.selectedThemeRawID)
    XCTAssertEqual(
      completion.placementResolution,
      .visible(
        FridgePlacement(brandIDRaw: BrandID.redBull.rawValue, shelf: 0, slot: 1),
        reusedExisting: false
      )
    )

    let cans = try context.fetch(FetchDescriptor<Can>())
    XCTAssertEqual(cans.count, 1)
    XCTAssertEqual(cans.first?.backupID, backupID)
    XCTAssertEqual(cans.first?.notes, "Keep me")
    let packs = try context.fetch(FetchDescriptor<ExpeditionPack>())
    XCTAssertEqual(packs.count, 1)
    XCTAssertEqual(packs.first?.brandIDRaw, BrandID.redBull.rawValue)
    XCTAssertEqual(packs.first?.items.count, 25)
    XCTAssertTrue(
      packs.first?.items.allSatisfy { $0.brandIDRaw == BrandID.redBull.rawValue } == true
    )
  }

  func testFullFridgeEnablesHiddenWithoutCreatingPlacementOrCan() throws {
    let fullLayout = FridgeLayoutDocument(
      placements: FridgePlacementPlanner.onboardingSlots.enumerated().map { index, slot in
        FridgePlacement(brandIDRaw: "future-\(index)", shelf: slot.shelf, slot: slot.slot)
      }
    )
    let fixture = try makeFixture(layout: fullLayout)
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let base = fixture.preferences.document
    let completion = try RedBullOnboardingCoordinator.complete(
      draft: .init(showInFridge: true, themeChoice: .recommended, includeUKExpedition: false),
      selectedThemeRawID: "ocean",
      catalogue: RedBullUKCatalogue.load(),
      expeditionAnalysis: nil,
      basePreferences: base,
      expectedPreferences: base,
      preferencesController: fixture.preferences,
      layoutController: fixture.layout,
      modelContext: fixture.context
    )

    XCTAssertEqual(completion.placementResolution, .hiddenBecauseFull)
    let preference = try XCTUnwrap(fixture.preferences.document.preference(for: .redBull))
    XCTAssertTrue(preference.isEnabled)
    XCTAssertFalse(preference.isVisibleInFridge)
    XCTAssertEqual(preference.selectedThemeRawID, "ocean")
    XCTAssertNil(fixture.layout.document.placements.first { $0.brandIDRaw == "red-bull" })
    XCTAssertTrue(try fixture.context.fetch(FetchDescriptor<Can>()).isEmpty)
  }

  func testCancelledOrInterruptedDraftWritesNoFilesOrModels() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let preferenceURL = try XCTUnwrap(fixture.preferenceStore?.fileURL)
    let layoutURL = try XCTUnwrap(fixture.layoutStore?.fileURL)
    let model = RedBullOnboardingModel(
      preference: fixture.preferences.document.preference(for: .redBull),
      layout: fixture.layout.document
    )
    model.load()
    model.draft.showInFridge = true
    model.setIncludeUKExpedition(true)

    // Merely loading and editing the ephemeral model is equivalent to Cancel or process exit.
    XCTAssertFalse(FileManager.default.fileExists(atPath: preferenceURL.path))
    XCTAssertFalse(FileManager.default.fileExists(atPath: layoutURL.path))
    XCTAssertTrue(try fixture.context.fetch(FetchDescriptor<Can>()).isEmpty)
    XCTAssertTrue(try fixture.context.fetch(FetchDescriptor<ExpeditionPack>()).isEmpty)
  }

  func testReenablePreservesOpaqueFutureThemeUnlessUserReplacesIt() throws {
    var savedPreferences = BrandPreferencesDocument.defaultDocument()
    savedPreferences.setSelectedThemeRawID("future-theme", for: .redBull)
    let fixture = try makeFixture(preferences: savedPreferences)
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let base = fixture.preferences.document

    _ = try RedBullOnboardingCoordinator.complete(
      draft: .init(
        showInFridge: false,
        themeChoice: .preserveUnknown("future-theme"),
        includeUKExpedition: false
      ),
      selectedThemeRawID: "future-theme",
      catalogue: RedBullUKCatalogue.load(),
      expeditionAnalysis: nil,
      basePreferences: base,
      expectedPreferences: base,
      preferencesController: fixture.preferences,
      layoutController: fixture.layout,
      modelContext: fixture.context
    )

    XCTAssertEqual(
      fixture.preferences.document.preference(for: .redBull)?.selectedThemeRawID,
      "future-theme"
    )
  }

  func testCoordinatorRejectsNewUnsupportedThemeStagedAfterOpening() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let expected = fixture.preferences.document
    var staged = expected
    staged.setSelectedThemeRawID("invented-theme", for: .redBull)

    XCTAssertThrowsError(
      try RedBullOnboardingCoordinator.complete(
        draft: .init(
          showInFridge: false,
          themeChoice: .preserveUnknown("invented-theme"),
          includeUKExpedition: false
        ),
        selectedThemeRawID: "invented-theme",
        catalogue: RedBullUKCatalogue.load(),
        expeditionAnalysis: nil,
        basePreferences: staged,
        expectedPreferences: expected,
        preferencesController: fixture.preferences,
        layoutController: fixture.layout,
        modelContext: fixture.context
      )
    ) { error in
      XCTAssertEqual(
        error as? RedBullOnboardingCompletionError,
        .unsupportedTheme("invented-theme")
      )
    }
    XCTAssertFalse(
      fixture.preferences.document.preference(for: .redBull)?.isEnabled == true
    )
  }

  func testStalePreferenceIsRejectedBeforeExpeditionOrLayoutSideEffects() throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let preferenceStore = BrandPreferencesFileStore(directoryURL: directory)
    let layoutStore = FridgeLayoutFileStore(directoryURL: directory)
    let originalPreferences = BrandPreferencesDocument.defaultDocument()
    let first = BrandPreferencesController(document: originalPreferences, store: preferenceStore)
    let stale = BrandPreferencesController(document: originalPreferences, store: preferenceStore)
    let sourceLayout = FridgeLayoutDocument.defaultDocument(preferences: originalPreferences)
    let layout = FridgeLayoutController(document: sourceLayout, store: layoutStore)
    var firstUpdate = first.document
    firstUpdate.setSelectedThemeRawID("grape", for: .monsterEnergy)
    try first.commit(firstUpdate, expectedSource: originalPreferences)
    let context = try makeContext()

    XCTAssertThrowsError(
      try RedBullOnboardingCoordinator.complete(
        draft: .init(showInFridge: true, themeChoice: .global, includeUKExpedition: true),
        selectedThemeRawID: nil,
        catalogue: RedBullUKCatalogue.load(),
        expeditionAnalysis: BundledRedBullExpeditionPackLoader.load(),
        basePreferences: stale.document,
        expectedPreferences: stale.document,
        preferencesController: stale,
        layoutController: layout,
        modelContext: context
      )
    ) { error in
      XCTAssertEqual(error as? BrandPreferencesDocumentError, .staleWrite)
    }
    XCTAssertEqual(layout.document, sourceLayout)
    XCTAssertFalse(FileManager.default.fileExists(atPath: layoutStore.fileURL.path))
    XCTAssertEqual(try preferenceStore.load(), first.document)
    XCTAssertTrue(try context.fetch(FetchDescriptor<ExpeditionPack>()).isEmpty)
  }

  func testBundledExpeditionInstallIsIdempotentAndRejectsUnprovenCollision() throws {
    let analysis = try BundledRedBullExpeditionPackLoader.load()
    let context = try makeContext()
    let first = try ExpeditionStore.installBundledRedBullPack(
      analysis,
      existingPacks: [],
      context: context
    )
    let firstID = first.instanceID
    XCTAssertEqual(firstID, BundledRedBullExpeditionPackLoader.instanceID)
    let firstImportedAt = first.importedAt
    let firstItemIDs = Dictionary(uniqueKeysWithValues: first.items.map {
      ($0.itemID, $0.storageID)
    })
    _ = try ExpeditionStore.installBundledRedBullPack(
      analysis,
      existingPacks: [first],
      context: context
    )
    let installed = try context.fetch(FetchDescriptor<ExpeditionPack>())
    XCTAssertEqual(installed.count, 1)
    XCTAssertEqual(installed.first?.instanceID, firstID)
    XCTAssertEqual(
      try XCTUnwrap(installed.first?.importedAt).timeIntervalSince1970,
      firstImportedAt.timeIntervalSince1970,
      accuracy: 0.001
    )
    XCTAssertEqual(installed.first?.items.count, 25)
    XCTAssertEqual(
      Dictionary(uniqueKeysWithValues: try XCTUnwrap(installed.first).items.map {
        ($0.itemID, $0.storageID)
      }),
      firstItemIDs
    )

    let conflictingContext = try makeContext()
    let userItem = ExpeditionItem(
      itemID: "original",
      globalDrinkKey: "red-bull:original",
      brandIDRaw: BrandID.redBull.rawValue,
      canonicalName: "User original",
      brand: "Red Bull",
      aliases: [],
      availability: "Current",
      rarity: "Standard",
      priority: 3,
      bestStores: [],
      itemNotes: "User-owned",
      originalOrder: 0
    )
    let userPack = ExpeditionPack(
      packID: BundledRedBullExpeditionPackLoader.packID,
      brandIDRaw: BrandID.redBull.rawValue,
      packType: .custom,
      title: "User pack",
      countryOrRegion: nil,
      lastUpdated: .now,
      sourceNotes: "User-owned",
      items: [userItem]
    )
    conflictingContext.insert(userPack)
    conflictingContext.insert(userItem)
    try conflictingContext.save()
    XCTAssertThrowsError(
      try ExpeditionStore.installBundledRedBullPack(
        analysis,
        existingPacks: [userPack],
        context: conflictingContext
      )
    ) { error in
      XCTAssertEqual(
        error as? ExpeditionStoreError,
        .bundledPackConflict(BundledRedBullExpeditionPackLoader.packID)
      )
    }
    XCTAssertEqual(
      try conflictingContext.fetch(FetchDescriptor<ExpeditionPack>()).first?.title,
      "User pack"
    )
  }

  func testCorruptReservedChecklistCollisionLeavesSwiftDataContextClean() throws {
    let analysis = try BundledRedBullExpeditionPackLoader.load()
    let context = try makeContext()
    let first = makeExpeditionItem(itemID: "duplicate", storageID: UUID())
    let second = makeExpeditionItem(itemID: "duplicate", storageID: UUID())
    let corrupt = ExpeditionPack(
      instanceID: BundledRedBullExpeditionPackLoader.instanceID,
      packID: BundledRedBullExpeditionPackLoader.packID,
      brandIDRaw: BrandID.redBull.rawValue,
      packType: .custom,
      title: "Keep this title",
      countryOrRegion: nil,
      lastUpdated: .distantPast,
      sourceNotes: "Keep this source",
      items: [first, second]
    )
    context.insert(corrupt)
    context.insert(first)
    context.insert(second)
    try context.save()
    XCTAssertFalse(context.hasChanges)

    XCTAssertThrowsError(
      try ExpeditionStore.installBundledRedBullPack(
        analysis,
        existingPacks: [corrupt],
        context: context
      )
    ) { error in
      XCTAssertEqual(
        error as? ExpeditionStoreError,
        .bundledPackConflict(BundledRedBullExpeditionPackLoader.packID)
      )
    }
    XCTAssertFalse(context.hasChanges)
    XCTAssertEqual(corrupt.title, "Keep this title")
    XCTAssertEqual(corrupt.sourceNotes, "Keep this source")
    XCTAssertEqual(
      Set(corrupt.items.map(\.storageID)),
      Set([first.storageID, second.storageID])
    )
  }

  private struct Fixture {
    let preferences: BrandPreferencesController
    let layout: FridgeLayoutController
    let context: ModelContext
    let directory: URL
    let preferenceStore: BrandPreferencesFileStore?
    let layoutStore: FridgeLayoutFileStore?
  }

  private func makeFixture(
    preferences preferencesDocument: BrandPreferencesDocument? = nil,
    layout: FridgeLayoutDocument? = nil
  ) throws -> Fixture {
    let directory = temporaryDirectory()
    let resolvedPreferences = preferencesDocument ?? BrandPreferencesDocument.defaultDocument()
    let preferenceStore = BrandPreferencesFileStore(directoryURL: directory)
    let layoutStore = FridgeLayoutFileStore(directoryURL: directory)
    let resolvedLayout =
      layout ?? FridgeLayoutDocument.defaultDocument(preferences: resolvedPreferences)
    return Fixture(
      preferences: BrandPreferencesController(
        document: resolvedPreferences,
        store: preferenceStore
      ),
      layout: FridgeLayoutController(document: resolvedLayout, store: layoutStore),
      context: try makeContext(),
      directory: directory,
      preferenceStore: preferenceStore,
      layoutStore: layoutStore
    )
  }

  private func makeContext() throws -> ModelContext {
    let schema = Schema([
      Can.self,
      Tag.self,
      ExpeditionPack.self,
      ExpeditionItem.self,
      GlobalDrinkAssociation.self,
    ])
    let container = try ModelContainer(
      for: schema,
      configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]
    )
    return ModelContext(container)
  }

  private func makeExpeditionItem(itemID: String, storageID: UUID) -> ExpeditionItem {
    ExpeditionItem(
      storageID: storageID,
      itemID: itemID,
      globalDrinkKey: "red-bull:\(itemID)",
      brandIDRaw: BrandID.redBull.rawValue,
      canonicalName: itemID,
      brand: "Red Bull",
      aliases: [],
      availability: "Current",
      rarity: "Standard",
      priority: 3,
      bestStores: [],
      itemNotes: "",
      originalOrder: 0
    )
  }

  private func temporaryDirectory() -> URL {
    FileManager.default.temporaryDirectory
      .appendingPathComponent("SippedRedBullOnboarding-\(UUID().uuidString)", isDirectory: true)
  }
}
