import XCTest
import Synchronization
import SwiftData

@testable import Sipped

@MainActor
final class FridgeEditingCoordinatorTests: XCTestCase {
  func testCommitPublishesBothDocumentsAfterSuccessfulCAS() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    var preferencesDraft = fixture.preferences.document
    preferencesDraft.setEnabled(true, for: .redBull)
    preferencesDraft.setVisibleInFridge(true, for: .redBull)
    let layoutDraft = FridgeLayoutDocument(placements: [
      FridgePlacement(brandIDRaw: BrandID.monsterEnergy.rawValue, shelf: 0, slot: 0),
      FridgePlacement(brandIDRaw: BrandID.redBull.rawValue, shelf: 0, slot: 1),
    ])

    try FridgeEditingCoordinator.commit(
      preferencesDraft: preferencesDraft,
      layoutDraft: layoutDraft,
      expectedPreferences: fixture.originalPreferences,
      expectedLayout: fixture.originalLayout,
      preferencesController: fixture.preferences,
      layoutController: fixture.layout
    )

    XCTAssertEqual(fixture.preferences.document, preferencesDraft.repaired())
    XCTAssertEqual(fixture.layout.document, layoutDraft)
    XCTAssertEqual(try fixture.preferencesStore.load(), fixture.preferences.document)
    XCTAssertEqual(
      try fixture.layoutStore.load(defaultDocument: fixture.originalLayout),
      fixture.layout.document
    )
  }

  func testStalePreferenceSourceRejectsBeforeEitherDocumentChanges() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    var staleExpected = fixture.originalPreferences
    staleExpected.setSelectedThemeRawID("midnight", for: .monsterEnergy)
    let layoutDraft = FridgeLayoutDocument(placements: [
      FridgePlacement(brandIDRaw: BrandID.monsterEnergy.rawValue, shelf: 4, slot: 1)
    ])

    XCTAssertThrowsError(
      try FridgeEditingCoordinator.commit(
        preferencesDraft: fixture.originalPreferences,
        layoutDraft: layoutDraft,
        expectedPreferences: staleExpected,
        expectedLayout: fixture.originalLayout,
        preferencesController: fixture.preferences,
        layoutController: fixture.layout
      )
    ) { error in
      XCTAssertEqual(error as? BrandPreferencesDocumentError, .staleWrite)
    }
    XCTAssertEqual(fixture.preferences.document, fixture.originalPreferences)
    XCTAssertEqual(fixture.layout.document, fixture.originalLayout)
    XCTAssertEqual(
      try fixture.layoutStore.load(defaultDocument: fixture.originalLayout),
      fixture.originalLayout
    )
  }

  func testPreferencePublishFailureRollsBackProvisionalLayout() throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let originalPreferences = BrandPreferencesDocument.legacySeedDocument()
    let originalLayout = FridgeLayoutDocument.defaultDocument(preferences: originalPreferences)
    let workingPreferencesStore = BrandPreferencesFileStore(directoryURL: directory)
    let layoutStore = FridgeLayoutFileStore(directoryURL: directory)
    try workingPreferencesStore.save(originalPreferences)
    try layoutStore.save(originalLayout)
    // This controller reads the valid source bytes but deliberately rejects its staged publish.
    let failingPreferencesStore = BrandPreferencesFileStore(
      directoryURL: directory,
      prepublishValidator: { _ in false }
    )
    let preferences = BrandPreferencesController(
      document: originalPreferences,
      store: failingPreferencesStore
    )
    let layout = FridgeLayoutController(document: originalLayout, store: layoutStore)
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let portable = try SippedV4PortablePreferencesSnapshot.capture(
      preferences: originalPreferences, layout: originalLayout, defaults: InMemoryUserDefaults()
    )
    _ = try SippedV4PortablePreferencesCopy.copy(portable, to: container)
    preferences.portablePreferencesContainer = container
    layout.portablePreferencesContainer = container
    var preferencesDraft = originalPreferences
    preferencesDraft.setSelectedThemeRawID("midnight", for: .monsterEnergy)
    let layoutDraft = FridgeLayoutDocument(placements: [
      FridgePlacement(brandIDRaw: BrandID.monsterEnergy.rawValue, shelf: 5, slot: 1)
    ])

    XCTAssertThrowsError(
      try FridgeEditingCoordinator.commit(
        preferencesDraft: preferencesDraft,
        layoutDraft: layoutDraft,
        expectedPreferences: originalPreferences,
        expectedLayout: originalLayout,
        preferencesController: preferences,
        layoutController: layout
      )
    ) { error in
      XCTAssertEqual(error as? BrandPreferencesDocumentError, .verificationFailed)
    }
    XCTAssertEqual(preferences.document, originalPreferences)
    XCTAssertEqual(layout.document, originalLayout)
    XCTAssertEqual(try workingPreferencesStore.load(), originalPreferences)
    XCTAssertEqual(try layoutStore.load(defaultDocument: originalLayout), originalLayout)
    // The editor's compensating layout save must restore the managed arrangement too, otherwise
    // a later hydration would resurrect a draft whose accompanying preferences failed to save.
    let savedLayout = try XCTUnwrap(try ModelContext(container).fetch(
      FetchDescriptor<SippedSchemaV4.FridgeLayout>()
    ).first)
    XCTAssertEqual(try savedLayout.decodedDocument(), originalLayout)
    XCTAssertEqual(try SippedV4PortablePreferencesSnapshot.capture(from: container).brands, portable.brands)
  }

  func testRollbackFailureRestoresKnownGoodScreenStateAndBlocksFurtherWrites() throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let originalPreferences = BrandPreferencesDocument.legacySeedDocument()
    let originalLayout = FridgeLayoutDocument.defaultDocument(preferences: originalPreferences)
    let workingPreferencesStore = BrandPreferencesFileStore(directoryURL: directory)
    let workingLayoutStore = FridgeLayoutFileStore(directoryURL: directory)
    try workingPreferencesStore.save(originalPreferences)
    try workingLayoutStore.save(originalLayout)

    let validation = Mutex<[Bool]>([true, false])
    let layoutStore = FridgeLayoutFileStore(
      directoryURL: directory,
      prepublishValidator: { _ in
        validation.withLock { results in
          results.isEmpty ? false : results.removeFirst()
        }
      }
    )
    let failingPreferencesStore = BrandPreferencesFileStore(
      directoryURL: directory,
      prepublishValidator: { _ in false }
    )
    let preferences = BrandPreferencesController(
      document: originalPreferences,
      store: failingPreferencesStore
    )
    let layout = FridgeLayoutController(document: originalLayout, store: layoutStore)
    var preferencesDraft = originalPreferences
    preferencesDraft.setSelectedThemeRawID("midnight", for: .monsterEnergy)
    let layoutDraft = FridgeLayoutDocument(placements: [
      FridgePlacement(brandIDRaw: BrandID.monsterEnergy.rawValue, shelf: 4, slot: 1)
    ])

    XCTAssertThrowsError(
      try FridgeEditingCoordinator.commit(
        preferencesDraft: preferencesDraft,
        layoutDraft: layoutDraft,
        expectedPreferences: originalPreferences,
        expectedLayout: originalLayout,
        preferencesController: preferences,
        layoutController: layout
      )
    ) { error in
      XCTAssertNotNil(
        error as? FridgeEditingTransactionError,
        "Expected a surfaced rollback failure, got \(error)"
      )
    }
    // The first layout publish reached disk and the simulated compensating publish failed. Home
    // must still observe the known-good source while the controller blocks another uncertain edit.
    XCTAssertEqual(layout.document, originalLayout)
    XCTAssertNotNil(layout.loadErrorMessage)
    XCTAssertEqual(
      try workingLayoutStore.load(defaultDocument: originalLayout),
      layoutDraft
    )
    XCTAssertEqual(preferences.document, originalPreferences)
    XCTAssertThrowsError(
      try layout.commit(layoutDraft, expectedSource: originalLayout)
    ) { error in
      XCTAssertEqual(error as? FridgeLayoutDocumentError, .unresolvedLoadFailure)
    }
  }

  private typealias Fixture = (
    directory: URL,
    originalPreferences: BrandPreferencesDocument,
    originalLayout: FridgeLayoutDocument,
    preferencesStore: BrandPreferencesFileStore,
    layoutStore: FridgeLayoutFileStore,
    preferences: BrandPreferencesController,
    layout: FridgeLayoutController
  )

  private func makeFixture() throws -> Fixture {
    let directory = temporaryDirectory()
    let originalPreferences = BrandPreferencesDocument.legacySeedDocument()
    let originalLayout = FridgeLayoutDocument.defaultDocument(preferences: originalPreferences)
    let preferencesStore = BrandPreferencesFileStore(directoryURL: directory)
    let layoutStore = FridgeLayoutFileStore(directoryURL: directory)
    // Persist before constructing controllers so their exact-byte CAS baselines match disk.
    try preferencesStore.save(originalPreferences)
    try layoutStore.save(originalLayout)
    return (
      directory,
      originalPreferences,
      originalLayout,
      preferencesStore,
      layoutStore,
      BrandPreferencesController(document: originalPreferences, store: preferencesStore),
      FridgeLayoutController(document: originalLayout, store: layoutStore)
    )
  }

  private func temporaryDirectory() -> URL {
    FileManager.default.temporaryDirectory
      .appendingPathComponent("SippedFridgeEditingTests-\(UUID().uuidString)", isDirectory: true)
  }
}
