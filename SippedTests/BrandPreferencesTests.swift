import Synchronization
import SwiftData
import XCTest

@testable import Sipped

final class BrandPreferencesTests: XCTestCase {
  func testRuntimeDefaultContainsNoBuiltInBrands() {
    XCTAssertTrue(BrandPreferencesDocument.defaultDocument().brands.isEmpty)
    XCTAssertTrue(BrandPreferencesDocument.newInstallDocument().brands.isEmpty)
  }

  func testLegacyRetirementRemovesOnlyUntouchedEmptySeeds() {
    let preferences = BrandPreferencesDocument.legacySeedDocument()
    let layout = FridgeLayoutDocument.defaultDocument(preferences: preferences)

    let result = LegacyBuiltInBrandRetirement.migrate(
      preferences: preferences,
      layout: layout,
      footprints: [:],
      notificationBrandIDs: []
    )

    XCTAssertEqual(result.removedBrandIDs, [.monsterEnergy, .redBull])
    XCTAssertTrue(result.preferences.brands.isEmpty)
    XCTAssertTrue(result.layout.placements.isEmpty)
  }

  func testLegacyRetirementPreservesDataAndMeaningfulChanges() throws {
    var preferences = BrandPreferencesDocument.legacySeedDocument()
    preferences.setSelectedThemeRawID("ember", for: .redBull)
    let layout = FridgeLayoutDocument.defaultDocument(preferences: preferences)
    let monsterFootprint = BrandDataFootprint(brandID: .monsterEnergy, canRecords: 1)

    let result = LegacyBuiltInBrandRetirement.migrate(
      preferences: preferences,
      layout: layout,
      footprints: [.monsterEnergy: monsterFootprint],
      notificationBrandIDs: []
    )

    XCTAssertTrue(result.removedBrandIDs.isEmpty)
    XCTAssertEqual(result.preferences.preference(for: .monsterEnergy)?.brandIDRaw, "monster-energy")
    XCTAssertEqual(result.preferences.preference(for: .redBull)?.selectedThemeRawID, "ember")
  }

  func testLegacyRetirementIsIdempotentAndPreservesNotificationHistory() {
    let preferences = BrandPreferencesDocument.legacySeedDocument()
    let layout = FridgeLayoutDocument.defaultDocument(preferences: preferences)
    let first = LegacyBuiltInBrandRetirement.migrate(
      preferences: preferences,
      layout: layout,
      footprints: [:],
      notificationBrandIDs: [.redBull]
    )
    let second = LegacyBuiltInBrandRetirement.migrate(
      preferences: first.preferences,
      layout: first.layout,
      footprints: [:],
      notificationBrandIDs: [.redBull]
    )

    XCTAssertEqual(first.preferences, second.preferences)
    XCTAssertEqual(first.layout, second.layout)
    XCTAssertTrue(second.removedBrandIDs.isEmpty)
    XCTAssertNil(first.preferences.preference(for: .monsterEnergy))
    XCTAssertNotNil(first.preferences.preference(for: .redBull))
  }

  func testBrandToolbarUsesOverflowForCompactAndAccessibilityLayouts() {
    XCTAssertTrue(BrandToolbarLayout.usesOverflowMenu(
      hasCompactHorizontalSizeClass: true,
      usesAccessibilityTextSize: false
    ))
    XCTAssertTrue(BrandToolbarLayout.usesOverflowMenu(
      hasCompactHorizontalSizeClass: false,
      usesAccessibilityTextSize: true
    ))
    XCTAssertFalse(BrandToolbarLayout.usesOverflowMenu(
      hasCompactHorizontalSizeClass: false,
      usesAccessibilityTextSize: false
    ))
  }

  func testBrandToolbarPreservesCommonNamesAndBoundsLongCustomNames() {
    XCTAssertTrue(BrandToolbarLayout.preservesIntrinsicWidth(for: "Monster Energy"))
    XCTAssertTrue(BrandToolbarLayout.preservesIntrinsicWidth(for: "Red Bull"))
    XCTAssertFalse(BrandToolbarLayout.preservesIntrinsicWidth(
      for: "A Very Long Custom Energy Drink Brand Name"
    ))
  }

  func testDefaultsKeepLegacyMonsterThemeAndLeaveRedBullDisabledAndHidden() throws {
    let document = BrandPreferencesDocument.legacySeedDocument(legacyThemeRawID: "berry")
    let monster = try XCTUnwrap(document.preference(for: .monsterEnergy))
    let redBull = try XCTUnwrap(document.preference(for: .redBull))

    XCTAssertEqual(document.formatVersion, BrandPreferencesDocument.currentFormatVersion)
    XCTAssertEqual(document.orderedBrands.map(\.id), [.monsterEnergy, .redBull])
    XCTAssertTrue(monster.isEnabled)
    XCTAssertTrue(monster.isVisibleInFridge)
    // The legacy theme remains the global selection; brand overrides start by inheriting it.
    XCTAssertNil(monster.selectedThemeRawID)
    XCTAssertFalse(redBull.isEnabled)
    XCTAssertFalse(redBull.isVisibleInFridge)
    XCTAssertNil(redBull.selectedThemeRawID)
    XCTAssertEqual(
      document.displaySettings(for: .monsterEnergy),
      BrandDisplaySettings(showsCanTexture: false, showsStories: true)
    )
    XCTAssertEqual(
      document.displaySettings(for: .redBull),
      BrandDisplaySettings(showsCanTexture: false, showsStories: true)
    )
  }

  func testLegacyPerCanDisplayFlagsMigrateOncePerBrand() throws {
    var legacy = BrandPreferencesDocument.legacySeedDocument()
    for index in legacy.brands.indices {
      // Nil reproduces a preference entry written before brand display settings existed.
      legacy.brands[index].showsCanTexture = nil
      legacy.brands[index].showsStories = nil
    }
    let records = [
      LegacyBrandDisplayRecord(
        brandID: .monsterEnergy,
        hadCanTextureEnabled: false,
        hadStoriesEnabled: false
      ),
      LegacyBrandDisplayRecord(
        brandID: .monsterEnergy,
        hadCanTextureEnabled: true,
        hadStoriesEnabled: true
      ),
      LegacyBrandDisplayRecord(
        brandID: .redBull,
        hadCanTextureEnabled: false,
        hadStoriesEnabled: false
      ),
    ]

    let migrated = legacy.migratingLegacyDisplaySettings(from: records)

    // Any previously enabled record preserves the visible feature for the complete brand.
    XCTAssertEqual(
      migrated.displaySettings(for: .monsterEnergy),
      BrandDisplaySettings(showsCanTexture: true, showsStories: true)
    )
    XCTAssertEqual(
      migrated.displaySettings(for: .redBull),
      BrandDisplaySettings(showsCanTexture: false, showsStories: false)
    )
    XCTAssertEqual(migrated.migratingLegacyDisplaySettings(from: []), migrated)
  }

  func testCanTextureSettingsGatePerCanPresentationAndNewRecordDefault() {
    let enabled = BrandDisplaySettings(showsCanTexture: true, showsStories: true)
    let disabled = BrandDisplaySettings(showsCanTexture: false, showsStories: true)

    // Enabled brands retain the historical Yes default and present either saved per-can value.
    XCTAssertTrue(enabled.defaultCanHasTexture)
    XCTAssertEqual(enabled.presentedCanTextureValue(canHasTexture: true), true)
    XCTAssertEqual(enabled.presentedCanTextureValue(canHasTexture: false), false)

    // Disabling the brand gate suppresses presentation without changing the preserved can value.
    XCTAssertFalse(disabled.defaultCanHasTexture)
    XCTAssertNil(disabled.presentedCanTextureValue(canHasTexture: true))
    XCTAssertNil(disabled.presentedCanTextureValue(canHasTexture: false))
  }

  func testMassEditTexturePolicyRequiresEveryBrandAndPreservesUntoggledValues() {
    let enabled = BrandDisplaySettings(showsCanTexture: true, showsStories: true)
    let disabled = BrandDisplaySettings(showsCanTexture: false, showsStories: true)

    XCTAssertTrue(MassEditCanTexturePolicy.isAvailable(for: [enabled, enabled]))
    XCTAssertFalse(MassEditCanTexturePolicy.isAvailable(for: [enabled, disabled]))
    XCTAssertFalse(MassEditCanTexturePolicy.isAvailable(for: []))
    XCTAssertTrue(
      MassEditCanTexturePolicy.resolvedValue(
        current: true,
        appliesChange: false,
        newValue: false
      )
    )
    XCTAssertFalse(
      MassEditCanTexturePolicy.resolvedValue(
        current: true,
        appliesChange: true,
        newValue: false
      )
    )
  }

  func testDisplayMigrationPreservesExplicitChoicesAndDefaultsEmptyBrandsSafely() throws {
    var document = BrandPreferencesDocument.legacySeedDocument()
    document.setShowsCanTexture(false, for: .monsterEnergy)
    document.setShowsStories(false, for: .monsterEnergy)
    let redBullIndex = try XCTUnwrap(document.brands.firstIndex { $0.id == .redBull })
    document.brands[redBullIndex].showsCanTexture = nil
    document.brands[redBullIndex].showsStories = nil

    let migrated = document.migratingLegacyDisplaySettings(from: [
      LegacyBrandDisplayRecord(
        brandID: .monsterEnergy,
        hadCanTextureEnabled: true,
        hadStoriesEnabled: true
      )
    ])

    XCTAssertEqual(
      migrated.displaySettings(for: .monsterEnergy),
      BrandDisplaySettings(showsCanTexture: false, showsStories: false)
    )
    XCTAssertEqual(
      migrated.displaySettings(for: .redBull),
      BrandDisplaySettings(showsCanTexture: false, showsStories: true)
    )
  }

  func testRepairRetainsUnknownBrandsAndDeterministicallyRepairsMalformedEntries() throws {
    let futureID = BrandID(rawValue: "future-brand")
    let malformed = BrandPreferencesDocument(
      brands: [
        BrandPreference(
          brandIDRaw: futureID.rawValue,
          isEnabled: true,
          isVisibleInFridge: true,
          logicalOrder: -5,
          selectedThemeRawID: "future-theme"
        ),
        BrandPreference(
          brandIDRaw: BrandID.monsterEnergy.rawValue,
          isEnabled: false,
          isVisibleInFridge: true,
          logicalOrder: 8,
          selectedThemeRawID: ""
        ),
        // The first duplicate wins so corrupt input cannot change meaning between launches.
        BrandPreference(
          brandIDRaw: BrandID.monsterEnergy.rawValue,
          isEnabled: true,
          isVisibleInFridge: true,
          logicalOrder: -9,
          selectedThemeRawID: "midnight"
        ),
        BrandPreference(
          brandIDRaw: "   ",
          isEnabled: true,
          isVisibleInFridge: true,
          logicalOrder: 0
        ),
      ],
      lastOpenedBrandIDRaw: futureID.rawValue
    )

    let repaired = malformed.repaired(legacyThemeRawID: "classic")
    let monster = try XCTUnwrap(repaired.preference(for: .monsterEnergy))
    let future = try XCTUnwrap(repaired.preference(for: futureID))

    XCTAssertEqual(repaired.brands.count, 2)
    XCTAssertEqual(repaired.orderedBrands.map(\.id), [futureID, .monsterEnergy])
    XCTAssertEqual(repaired.orderedBrands.map(\.logicalOrder), [0, 1])
    XCTAssertFalse(monster.isEnabled)
    XCTAssertFalse(monster.isVisibleInFridge)
    XCTAssertNil(monster.selectedThemeRawID)
    XCTAssertEqual(future.selectedThemeRawID, "future-theme")
    XCTAssertEqual(repaired.lastOpenedBrandIDRaw, futureID.rawValue)
    XCTAssertEqual(repaired.displayName(for: futureID), "Unknown brand")
  }

  func testRepairDropsAnUnknownLastOpenedReferenceWithoutAddingBuiltInBrands() {
    let document = BrandPreferencesDocument(
      brands: [],
      lastOpenedBrandIDRaw: "missing-brand"
    ).repaired()

    XCTAssertTrue(document.orderedBrands.isEmpty)
    XCTAssertNil(document.lastOpenedBrandIDRaw)
  }

  func testEnableVisibilityAndOrderOperationsPreserveTheirInvariants() throws {
    let futureID = BrandID(rawValue: "future-brand")
    var document = BrandPreferencesDocument(
      brands: BrandPreferencesDocument.legacySeedDocument().brands + [
        BrandPreference(
          brandIDRaw: futureID.rawValue,
          isEnabled: true,
          isVisibleInFridge: true,
          logicalOrder: 2,
          selectedThemeRawID: "future-theme"
        )
      ]
    ).repaired()

    // A disabled brand cannot become visible without first being explicitly enabled.
    document.setVisibleInFridge(true, for: .redBull)
    XCTAssertFalse(try XCTUnwrap(document.preference(for: .redBull)).isVisibleInFridge)
    document.setEnabled(true, for: .redBull)
    document.setVisibleInFridge(true, for: .redBull)
    document.setSelectedThemeRawID("future-theme", for: .redBull)
    XCTAssertTrue(try XCTUnwrap(document.preference(for: .redBull)).isVisibleInFridge)
    // Theme identifiers are opaque preferences; a newer theme must round-trip through this build.
    XCTAssertEqual(
      try XCTUnwrap(document.preference(for: .redBull)).selectedThemeRawID,
      "future-theme"
    )

    document.move(futureID, by: -2)
    XCTAssertEqual(document.orderedBrands.map(\.id), [futureID, .monsterEnergy, .redBull])
    document.setEnabled(false, for: .redBull)
    let disabled = try XCTUnwrap(document.preference(for: .redBull))
    XCTAssertFalse(disabled.isEnabled)
    XCTAssertFalse(disabled.isVisibleInFridge)

  }

  func testFileStoreRoundTripsRepairedPreferencesAndRejectsFutureVersionsWithoutReplacingThem()
    throws
  {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = BrandPreferencesFileStore(directoryURL: directory)
    let source = BrandPreferencesDocument.legacySeedDocument(legacyThemeRawID: "midnight")

    try store.save(source)
    XCTAssertFalse(
      FileManager.default.fileExists(atPath: store.fileURL.path),
      "New writes must never recreate the mixed legacy document"
    )
    XCTAssertEqual(
      try store.load(legacyThemeRawID: "classic"),
      source.repaired(legacyThemeRawID: "classic")
    )
    var replacement = source
    replacement.setEnabled(true, for: .redBull)
    try store.save(replacement)
    XCTAssertEqual(try store.load(), replacement.repaired())

    let futureDirectory = directory.appendingPathComponent("future", isDirectory: true)
    try FileManager.default.createDirectory(
      at: futureDirectory,
      withIntermediateDirectories: true
    )
    let futureStore = BrandPreferencesFileStore(directoryURL: futureDirectory)
    let future = BrandPreferencesDocument(formatVersion: 99, brands: source.brands)
    let futureData = try JSONEncoder().encode(future)
    try futureData.write(to: futureStore.fileURL, options: .atomic)
    XCTAssertThrowsError(try futureStore.load()) { error in
      XCTAssertEqual(error as? BrandPreferencesDocumentError, .unsupportedVersion(99))
    }
    XCTAssertEqual(try Data(contentsOf: futureStore.fileURL), futureData)
    XCTAssertThrowsError(try futureStore.save(future)) { error in
      XCTAssertEqual(error as? BrandPreferencesDocumentError, .unsupportedVersion(99))
    }
    // A rejected save must leave the unsupported document byte-for-byte untouched.
    XCTAssertEqual(try Data(contentsOf: futureStore.fileURL), futureData)
  }

  func testMissingFileLoadsNeutralEmptyStateWithoutCreatingAFile() throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = BrandPreferencesFileStore(directoryURL: directory)

    XCTAssertEqual(try store.load(), BrandPreferencesDocument.newInstallDocument())
    XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path))
    XCTAssertFalse(FileManager.default.fileExists(atPath: store.portableFileURL.path))
    XCTAssertFalse(FileManager.default.fileExists(atPath: store.deviceLocalFileURL.path))
  }

  func testUserCanCreateRenameReorderDisableAndDeleteArbitraryBrands() throws {
    let createdAt = Date(timeIntervalSince1970: 1_800_000_000)
    var document = BrandPreferencesDocument.newInstallDocument()

    let firstID = try document.addBrand(
      UserBrandDraft(
        name: "  Mønster Café  ",
        colourHex: "7a5cfa",
        customEmoji: "☕️",
        brandDescription: "Unicode is preserved.",
        isEnabled: true
      ),
      now: createdAt
    )
    let secondID = try document.addBrand(UserBrandDraft(name: "Local Energy"), now: createdAt)

    XCTAssertEqual(document.orderedBrands.map(\.id), [firstID, secondID])
    XCTAssertEqual(document.displayName(for: firstID), "Mønster Café")
    XCTAssertEqual(document.fallbackVisual(for: firstID).accentHex, "#7A5CFA")
    XCTAssertEqual(document.fallbackVisual(for: firstID).monogram, "☕️")
    XCTAssertEqual(document.preference(for: firstID)?.createdAt, createdAt)

    try document.updateBrand(
      firstID,
      with: UserBrandDraft(
        name: "Renamed Brand",
        colourHex: "#123ABC",
        symbolName: "flame.fill",
        customEmoji: "🔥",
        brandDescription: "Edited after creation.",
        isEnabled: false,
        defaultShelfStyleRaw: "slim-can"
      ),
      now: createdAt.addingTimeInterval(10)
    )
    document.move(secondID, by: -1)

    XCTAssertEqual(document.orderedBrands.map(\.id), [secondID, firstID])
    XCTAssertEqual(document.displayName(for: firstID), "Renamed Brand")
    let edited = try XCTUnwrap(document.preference(for: firstID))
    XCTAssertEqual(edited.colourHex, "#123ABC")
    XCTAssertEqual(edited.symbolName, "flame.fill")
    XCTAssertEqual(edited.customEmoji, "🔥")
    XCTAssertEqual(edited.brandDescription, "Edited after creation.")
    XCTAssertEqual(edited.defaultShelfStyleRaw, "slim-can")
    XCTAssertFalse(edited.isEnabled)
    XCTAssertFalse(edited.isVisibleInFridge)
    XCTAssertEqual(document.enabledBrandCount, 1)
    XCTAssertEqual(document.visibleBrandCount, 1)

    document.removeBrand(firstID)
    XCTAssertEqual(document.orderedBrands.map(\.id), [secondID])
  }

  func testBrandNameValidationTrimsUnicodeAndRejectsEmptyOrOverlongNames() throws {
    var document = BrandPreferencesDocument.newInstallDocument()
    XCTAssertThrowsError(try document.addBrand(UserBrandDraft(name: "  \n "))) { error in
      XCTAssertEqual(error as? UserBrandValidationError, .emptyName)
    }
    XCTAssertThrowsError(
      try document.addBrand(
        UserBrandDraft(name: String(repeating: "é", count: UserBrandDraft.maximumNameLength + 1))
      )
    ) { error in
      XCTAssertEqual(
        error as? UserBrandValidationError,
        .nameTooLong(maximum: UserBrandDraft.maximumNameLength)
      )
    }
  }

  func testPreferenceMetadataRoundTripsThroughLegacyFormatVersion() throws {
    var document = BrandPreferencesDocument.newInstallDocument()
    let id = try document.addBrand(
      UserBrandDraft(
        name: "Fictional Drinks",
        symbolName: "sparkles",
        customEmoji: "✨",
        defaultShelfStyleRaw: "slim-can"
      )
    )

    let data = try JSONEncoder().encode(document)
    let decoded = try JSONDecoder().decode(BrandPreferencesDocument.self, from: data)

    XCTAssertEqual(decoded, document)
    XCTAssertEqual(decoded.preference(for: id)?.symbolName, "sparkles")
    XCTAssertEqual(decoded.preference(for: id)?.defaultShelfStyleRaw, "slim-can")
  }

  func testCreatingManyBrandsHasNoArbitraryApplicationLimit() throws {
    var document = BrandPreferencesDocument.newInstallDocument()
    for index in 0..<250 {
      _ = try document.addBrand(UserBrandDraft(name: "Brand \(index)"))
    }

    XCTAssertEqual(document.brands.count, 250)
    XCTAssertEqual(document.orderedBrands.map(\.logicalOrder), Array(0..<250))
    XCTAssertEqual(Set(document.brands.map(\.id)).count, 250)
  }

  @MainActor
  func testControllerPublishesOnlyAfterTheDraftIsCommitted() throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = BrandPreferencesFileStore(directoryURL: directory)
    let original = BrandPreferencesDocument.legacySeedDocument()
    let controller = BrandPreferencesController(document: original, store: store)
    var draft = controller.document

    draft.setEnabled(true, for: .redBull)
    // Editing the sheet's value copy must not leak into shared app state or create a file.
    XCTAssertFalse(try XCTUnwrap(controller.document.preference(for: .redBull)).isEnabled)
    XCTAssertFalse(FileManager.default.fileExists(atPath: store.portableFileURL.path))

    try controller.commit(draft)

    XCTAssertTrue(try XCTUnwrap(controller.document.preference(for: .redBull)).isEnabled)
    XCTAssertEqual(try store.load(), controller.document)
  }

  @MainActor
  func testControllerPersistsStartupModeWithoutChangingBrands() throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = BrandPreferencesFileStore(directoryURL: directory)
    let original = BrandPreferencesDocument.legacySeedDocument()
    let controller = BrandPreferencesController(document: original, store: store)
    let source = controller.document
    var updated = source

    // The top-level Startup picker changes only the existing startup field; brand identity,
    // order, visibility and display preferences must remain byte-for-byte equivalent in memory.
    updated.setStartupMode(.lastDestination)
    try controller.commit(updated, expectedSource: source)

    XCTAssertEqual(controller.document.startupMode, .lastDestination)
    XCTAssertEqual(controller.document.brands, source.brands)
    XCTAssertEqual(try store.load(), controller.document)
  }

  func testFailedStagingVerificationPreservesThePreviousFileByteForByte() throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let workingStore = BrandPreferencesFileStore(directoryURL: directory)
    let original = BrandPreferencesDocument.legacySeedDocument()
    try workingStore.save(original)
    let originalPortableData = try Data(contentsOf: workingStore.portableFileURL)
    let originalDeviceLocalData = try Data(contentsOf: workingStore.deviceLocalFileURL)
    let failingStore = BrandPreferencesFileStore(
      directoryURL: directory,
      prepublishValidator: { _ in false }
    )
    var changed = original
    changed.setEnabled(true, for: .redBull)

    XCTAssertThrowsError(try failingStore.save(changed)) { error in
      XCTAssertEqual(error as? BrandPreferencesDocumentError, .verificationFailed)
    }
    // Verification happens against staging bytes, so neither published projection is touched.
    XCTAssertEqual(
      try Data(contentsOf: workingStore.portableFileURL),
      originalPortableData
    )
    XCTAssertEqual(
      try Data(contentsOf: workingStore.deviceLocalFileURL),
      originalDeviceLocalData
    )
    let leftovers = try FileManager.default.contentsOfDirectory(atPath: directory.path)
      .filter { $0.hasSuffix(".staged") }
    XCTAssertTrue(leftovers.isEmpty)
  }

  @MainActor
  func testTwoControllersRejectAStaleSecondCommit() throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = BrandPreferencesFileStore(directoryURL: directory)
    let original = BrandPreferencesDocument.legacySeedDocument()
    let firstController = BrandPreferencesController(document: original, store: store)
    let secondController = BrandPreferencesController(document: original, store: store)
    var firstDraft = original
    firstDraft.setEnabled(true, for: .redBull)
    try firstController.commit(firstDraft, expectedSource: original)

    var staleDraft = original
    staleDraft.setSelectedThemeRawID("midnight", for: .monsterEnergy)
    XCTAssertThrowsError(
      try secondController.commit(staleDraft, expectedSource: original)
    ) { error in
      XCTAssertEqual(error as? BrandPreferencesDocumentError, .staleWrite)
    }
    // The first window's complete preference document remains authoritative on disk.
    XCTAssertEqual(try store.load(), firstController.document)
  }

  func testLegacyCombinedFileMigratesWithoutResetAndRemainsUntouched() throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = BrandPreferencesFileStore(directoryURL: directory)
    var legacy = BrandPreferencesDocument.legacySeedDocument()
    legacy.setStartupMode(.lastDestination)
    legacy.recordNavigationSnapshot(
      AppNavigationSnapshot(
        selectedTab: .stats,
        scope: .brand(.monsterEnergy),
        path: [.achievements(.brand(.monsterEnergy))]
      ))
    let legacyData = try JSONEncoder().encode(legacy)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try legacyData.write(to: store.fileURL, options: .atomic)

    let migrated = try store.load()

    XCTAssertEqual(migrated, legacy.repaired())
    XCTAssertEqual(try Data(contentsOf: store.fileURL), legacyData)
    let portable = try JSONDecoder().decode(
      PortableBrandPreferencesDocument.self,
      from: Data(contentsOf: store.portableFileURL)
    )
    let deviceLocal = try JSONDecoder().decode(
      DeviceLocalPreferencesDocument.self,
      from: Data(contentsOf: store.deviceLocalFileURL)
    )
    XCTAssertEqual(portable.brands, migrated.brands)
    XCTAssertEqual(deviceLocal.lastOpenedBrandIDRaw, BrandID.monsterEnergy.rawValue)
    XCTAssertEqual(deviceLocal.startupModeRaw, AppStartupMode.lastDestination.rawValue)
    XCTAssertEqual(deviceLocal.lastNavigationSnapshot, migrated.lastNavigationSnapshot)
  }

  func testInterruptedLegacySplitRollsBackAndRetriesFromPreservedSource() throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let workingStore = BrandPreferencesFileStore(directoryURL: directory)
    var legacy = BrandPreferencesDocument.legacySeedDocument()
    legacy.setStartupMode(.lastBrand)
    let legacyData = try JSONEncoder().encode(legacy)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try legacyData.write(to: workingStore.fileURL, options: .atomic)

    let validation = Mutex<[Bool]>([true, false])
    let interruptedStore = BrandPreferencesFileStore(
      directoryURL: directory,
      prepublishValidator: { _ in
        validation.withLock { results in
          results.isEmpty ? false : results.removeFirst()
        }
      }
    )
    XCTAssertThrowsError(try interruptedStore.load()) { error in
      XCTAssertEqual(error as? BrandPreferencesDocumentError, .verificationFailed)
    }
    XCTAssertEqual(try Data(contentsOf: workingStore.fileURL), legacyData)
    XCTAssertFalse(FileManager.default.fileExists(atPath: workingStore.portableFileURL.path))
    XCTAssertFalse(FileManager.default.fileExists(atPath: workingStore.deviceLocalFileURL.path))

    XCTAssertEqual(try workingStore.load(), legacy.repaired())
    XCTAssertTrue(FileManager.default.fileExists(atPath: workingStore.portableFileURL.path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: workingStore.deviceLocalFileURL.path))
  }

  @MainActor
  func testPortableAndDeviceLocalUpdatesDoNotRewriteEachOther() throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = BrandPreferencesFileStore(directoryURL: directory)
    let original = BrandPreferencesDocument.legacySeedDocument()
    let controller = BrandPreferencesController(document: original, store: store)
    try controller.commit(original)
    let initialPortable = try Data(contentsOf: store.portableFileURL)

    let snapshot = AppNavigationSnapshot(
      selectedTab: .settings,
      scope: .brand(.monsterEnergy),
      path: [.brandManagement]
    )
    try controller.recordNavigationSnapshot(snapshot)
    XCTAssertEqual(try Data(contentsOf: store.portableFileURL), initialPortable)
    let localAfterNavigation = try Data(contentsOf: store.deviceLocalFileURL)

    var edited = controller.document
    edited.setSelectedThemeRawID("midnight", for: .monsterEnergy)
    try controller.commit(edited, expectedSource: controller.document)
    XCTAssertEqual(try Data(contentsOf: store.deviceLocalFileURL), localAfterNavigation)
    XCTAssertNotEqual(try Data(contentsOf: store.portableFileURL), initialPortable)
  }

  @MainActor
  func testManagedBrandEditsPreserveRemoteRowsAndAdvanceExistingIdentity() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let controller = BrandPreferencesController(document: .newInstallDocument())
    controller.portablePreferencesContainer = container
    var draft = controller.document
    let brandID = try draft.addBrand(UserBrandDraft(name: "Original"))
    try controller.commit(draft)
    let context = ModelContext(container)
    let original = try XCTUnwrap(try context.fetch(
      FetchDescriptor<SippedSchemaV4.PortableBrandPreference>()
    ).first)
    let syncID = original.syncID
    let createdAt = original.createdAt

    // This row has arrived remotely but has not reached the file projection yet. Local rename
    // and delete must touch only the user's changed IDs, leaving the unseen remote row intact.
    context.insert(SippedSchemaV4.PortableBrandPreference(
      syncID: SippedPortablePreferenceIdentity.brand("remote-brand"),
      brandIDRaw: "remote-brand", displayName: "Remote brand"
    ))
    try context.save()
    draft = controller.document
    try draft.updateBrand(brandID, with: UserBrandDraft(name: "Renamed"))
    try controller.commit(draft)
    let renamed = try XCTUnwrap(try ModelContext(container).fetch(
      FetchDescriptor<SippedSchemaV4.PortableBrandPreference>()
    ).first { $0.syncID == syncID })
    XCTAssertEqual(renamed.displayName, "Renamed")
    XCTAssertEqual(renamed.createdAt, createdAt)
    XCTAssertEqual(renamed.revision, 1)

    draft = controller.document
    draft.setStartupMode(.lastDestination)
    try controller.commit(draft)
    XCTAssertEqual(try ModelContext(container).fetch(
      FetchDescriptor<SippedSchemaV4.PortableBrandPreference>()
    ).first { $0.syncID == syncID }?.revision, 1)
    draft.removeBrand(brandID)
    try controller.commit(draft)
    XCTAssertEqual(try ModelContext(container).fetch(
      FetchDescriptor<SippedSchemaV4.PortableBrandPreference>()
    ).map(\.brandIDRaw), ["remote-brand"])
  }

  @MainActor
  func testFailedManagedBrandSaveRestoresFileAndDoesNotPublish() throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = BrandPreferencesFileStore(directoryURL: directory)
    let original = BrandPreferencesDocument.newInstallDocument()
    try store.save(original)
    let bytes = try store.currentData()
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let controller = BrandPreferencesController(document: original, store: store)
    controller.portablePreferencesContainer = container
    var draft = controller.document
    _ = try draft.addBrand(UserBrandDraft(name: "Must not leak"))

    // Inject a database failure after the verified file write to exercise its compensation path.
    XCTAssertThrowsError(try controller.commit(draft, savePortableChanges: { _ in
      throw CocoaError(.fileWriteUnknown)
    }))
    XCTAssertEqual(controller.document, original)
    XCTAssertEqual(try store.currentData(), bytes)
    XCTAssertEqual(try ModelContext(container).fetchCount(
      FetchDescriptor<SippedSchemaV4.PortableBrandPreference>()
    ), 0)
    XCTAssertNil(controller.loadErrorMessage)
    try controller.commit(draft)
    XCTAssertEqual(try ModelContext(container).fetchCount(
      FetchDescriptor<SippedSchemaV4.PortableBrandPreference>()
    ), 1)
  }

  @MainActor
  func testFailedBrandFileSaveRollsBackStagedManagedBrand() throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = BrandPreferencesFileStore(
      directoryURL: directory, prepublishValidator: { _ in false }
    )
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let controller = BrandPreferencesController(document: .newInstallDocument(), store: store)
    controller.portablePreferencesContainer = container
    var draft = controller.document
    _ = try draft.addBrand(UserBrandDraft(name: "Rejected file"))
    // A rejected file must never leave an inserted managed row that a later import can resurrect.
    XCTAssertThrowsError(try controller.commit(draft))
    XCTAssertTrue(controller.document.brands.isEmpty)
    XCTAssertEqual(try ModelContext(container).fetchCount(
      FetchDescriptor<SippedSchemaV4.PortableBrandPreference>()
    ), 0)
  }

  private func temporaryDirectory() -> URL {
    FileManager.default.temporaryDirectory
      .appendingPathComponent("SippedBrandPreferencesTests-\(UUID().uuidString)", isDirectory: true)
  }
}
