import XCTest

@testable import Sipped

final class BrandPreferencesTests: XCTestCase {
  func testDefaultsKeepLegacyMonsterThemeAndLeaveRedBullDisabledAndHidden() throws {
    let document = BrandPreferencesDocument.defaultDocument(legacyThemeRawID: "berry")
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

    XCTAssertEqual(repaired.brands.count, 3)
    XCTAssertEqual(repaired.orderedBrands.map(\.id), [futureID, .redBull, .monsterEnergy])
    XCTAssertEqual(repaired.orderedBrands.map(\.logicalOrder), [0, 1, 2])
    XCTAssertFalse(monster.isEnabled)
    XCTAssertFalse(monster.isVisibleInFridge)
    XCTAssertNil(monster.selectedThemeRawID)
    XCTAssertEqual(future.selectedThemeRawID, "future-theme")
    XCTAssertEqual(repaired.lastOpenedBrandIDRaw, futureID.rawValue)
  }

  func testRepairDropsAnUnknownLastOpenedReferenceButAddsMissingKnownBrands() {
    let document = BrandPreferencesDocument(
      brands: [],
      lastOpenedBrandIDRaw: "missing-brand"
    ).repaired()

    XCTAssertEqual(document.orderedBrands.map(\.id), [.monsterEnergy, .redBull])
    XCTAssertNil(document.lastOpenedBrandIDRaw)
  }

  func testEnableVisibilityOrderAndRestoreOperationsPreserveTheirInvariants() throws {
    let futureID = BrandID(rawValue: "future-brand")
    var document = BrandPreferencesDocument(
      brands: BrandPreferencesDocument.defaultDocument().brands + [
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

    let orderRestored = document.restoringDefaultOrder()
    XCTAssertEqual(orderRestored.orderedBrands.map(\.id), [.monsterEnergy, .redBull, futureID])

    let defaultsRestored = document.restoringKnownBrandDefaults(legacyThemeRawID: "grape")
    XCTAssertTrue(try XCTUnwrap(defaultsRestored.preference(for: .monsterEnergy)).isEnabled)
    XCTAssertFalse(try XCTUnwrap(defaultsRestored.preference(for: .redBull)).isEnabled)
    XCTAssertEqual(
      try XCTUnwrap(defaultsRestored.preference(for: futureID)).selectedThemeRawID,
      "future-theme"
    )
  }

  func testFileStoreRoundTripsRepairedPreferencesAndRejectsFutureVersionsWithoutReplacingThem()
    throws
  {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = BrandPreferencesFileStore(directoryURL: directory)
    let source = BrandPreferencesDocument.defaultDocument(legacyThemeRawID: "midnight")

    try store.save(source)
    XCTAssertEqual(
      try store.load(legacyThemeRawID: "classic"),
      source.repaired(legacyThemeRawID: "classic")
    )
    var replacement = source
    replacement.setEnabled(true, for: .redBull)
    try store.save(replacement)
    XCTAssertEqual(try store.load(), replacement.repaired())

    let future = BrandPreferencesDocument(formatVersion: 99, brands: source.brands)
    let futureData = try JSONEncoder().encode(future)
    try futureData.write(to: store.fileURL, options: .atomic)
    XCTAssertThrowsError(try store.load()) { error in
      XCTAssertEqual(error as? BrandPreferencesDocumentError, .unsupportedVersion(99))
    }
    XCTAssertEqual(try Data(contentsOf: store.fileURL), futureData)
    XCTAssertThrowsError(try store.save(future)) { error in
      XCTAssertEqual(error as? BrandPreferencesDocumentError, .unsupportedVersion(99))
    }
    // A rejected save must leave the unsupported document byte-for-byte untouched.
    XCTAssertEqual(try Data(contentsOf: store.fileURL), futureData)
  }

  func testMissingFileLoadsDefaultsWithoutCreatingAFile() throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = BrandPreferencesFileStore(directoryURL: directory)

    XCTAssertEqual(try store.load(), BrandPreferencesDocument.defaultDocument())
    XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path))
  }

  @MainActor
  func testControllerPublishesOnlyAfterTheDraftIsCommitted() throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = BrandPreferencesFileStore(directoryURL: directory)
    let original = BrandPreferencesDocument.defaultDocument()
    let controller = BrandPreferencesController(document: original, store: store)
    var draft = controller.document

    draft.setEnabled(true, for: .redBull)
    // Editing the sheet's value copy must not leak into shared app state or create a file.
    XCTAssertFalse(try XCTUnwrap(controller.document.preference(for: .redBull)).isEnabled)
    XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path))

    try controller.commit(draft)

    XCTAssertTrue(try XCTUnwrap(controller.document.preference(for: .redBull)).isEnabled)
    XCTAssertEqual(try store.load(), controller.document)
  }

  func testFailedStagingVerificationPreservesThePreviousFileByteForByte() throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let workingStore = BrandPreferencesFileStore(directoryURL: directory)
    let original = BrandPreferencesDocument.defaultDocument()
    try workingStore.save(original)
    let originalData = try Data(contentsOf: workingStore.fileURL)
    let failingStore = BrandPreferencesFileStore(
      directoryURL: directory,
      prepublishValidator: { _ in false }
    )
    var changed = original
    changed.setEnabled(true, for: .redBull)

    XCTAssertThrowsError(try failingStore.save(changed)) { error in
      XCTAssertEqual(error as? BrandPreferencesDocumentError, .verificationFailed)
    }
    // Verification happens against staging bytes, so the published file is never touched.
    XCTAssertEqual(try Data(contentsOf: workingStore.fileURL), originalData)
    let leftovers = try FileManager.default.contentsOfDirectory(atPath: directory.path)
      .filter { $0.hasSuffix(".staged") }
    XCTAssertTrue(leftovers.isEmpty)
  }

  @MainActor
  func testTwoControllersRejectAStaleSecondCommit() throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = BrandPreferencesFileStore(directoryURL: directory)
    let original = BrandPreferencesDocument.defaultDocument()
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

  private func temporaryDirectory() -> URL {
    FileManager.default.temporaryDirectory
      .appendingPathComponent("SippedBrandPreferencesTests-\(UUID().uuidString)", isDirectory: true)
  }
}
