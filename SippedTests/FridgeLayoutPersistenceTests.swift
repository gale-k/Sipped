import SwiftData
import Synchronization
import XCTest

@testable import Sipped

@MainActor
final class FridgeLayoutPersistenceTests: XCTestCase {
  func testManagedLayoutSavePreservesIdentityOtherPreferencesAndUnchangedRevisions() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let before = try SippedV4PortablePreferencesSnapshot.capture(from: fixture.container)

    try fixture.controller.commit(editedLayout, expectedSource: fixture.original)
    let after = try SippedV4PortablePreferencesSnapshot.capture(from: fixture.container)
    XCTAssertEqual(after.layout.syncID, before.layout.syncID)
    XCTAssertEqual(after.layout.createdAt, before.layout.createdAt)
    XCTAssertGreaterThan(after.layout.updatedAt, before.layout.updatedAt)
    XCTAssertEqual(after.layout.revision, before.layout.revision + 1)
    XCTAssertEqual(after.layout.layoutVersion, editedLayout.layoutVersion)
    XCTAssertEqual(try managedLayout(in: fixture.container).decodedDocument(), editedLayout)
    XCTAssertEqual(after.brands, before.brands)
    XCTAssertEqual(after.appPreferences, before.appPreferences)
    XCTAssertEqual(try fixture.store.load(defaultDocument: fixture.original), editedLayout)

    // Done without further edits must not manufacture a newer reconciliation revision.
    try fixture.controller.commit(editedLayout)
    XCTAssertEqual(try SippedV4PortablePreferencesSnapshot.capture(from: fixture.container), after)
  }

  func testFailedManagedSaveRestoresFileAndAllowsRetry() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let bytes = try fixture.store.currentData()
    let before = try SippedV4PortablePreferencesSnapshot.capture(from: fixture.container)

    // Fail after the verified JSON write, while the managed mutation is still unsaved.
    XCTAssertThrowsError(try fixture.controller.commit(editedLayout, savePortableChanges: { _ in
      throw CocoaError(.fileWriteUnknown)
    }))
    XCTAssertEqual(fixture.controller.document, fixture.original)
    XCTAssertEqual(try fixture.store.currentData(), bytes)
    XCTAssertEqual(try SippedV4PortablePreferencesSnapshot.capture(from: fixture.container), before)
    XCTAssertNil(fixture.controller.loadErrorMessage)
    try fixture.controller.commit(editedLayout)
    XCTAssertEqual(try managedLayout(in: fixture.container).decodedDocument(), editedLayout)
  }

  func testFailedFileSaveRollsBackStagedManagedLayout() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let bytes = try fixture.store.currentData()
    let before = try SippedV4PortablePreferencesSnapshot.capture(from: fixture.container)
    let controller = FridgeLayoutController(
      document: fixture.original,
      store: FridgeLayoutFileStore(directoryURL: fixture.directory, prepublishValidator: { _ in false })
    )
    controller.portablePreferencesContainer = fixture.container

    XCTAssertThrowsError(try controller.commit(editedLayout)) { error in
      XCTAssertEqual(error as? FridgeLayoutDocumentError, .verificationFailed)
    }
    XCTAssertEqual(controller.document, fixture.original)
    XCTAssertEqual(try fixture.store.currentData(), bytes)
    XCTAssertEqual(try SippedV4PortablePreferencesSnapshot.capture(from: fixture.container), before)
  }

  func testFailedFileCompensationKeepsOldScreenStateAndBlocksFurtherEdits() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let validation = Mutex<[Bool]>([true, false])
    let controller = FridgeLayoutController(
      document: fixture.original,
      store: FridgeLayoutFileStore(directoryURL: fixture.directory, prepublishValidator: { _ in
        validation.withLock { $0.isEmpty ? false : $0.removeFirst() }
      })
    )
    controller.portablePreferencesContainer = fixture.container

    // A second disk failure prevents compensation. The uncertain file must not become visible
    // or accept another edit while the managed record still contains the previous arrangement.
    XCTAssertThrowsError(try controller.commit(editedLayout, savePortableChanges: { _ in
      throw CocoaError(.fileWriteUnknown)
    }))
    XCTAssertEqual(controller.document, fixture.original)
    XCTAssertNotNil(controller.loadErrorMessage)
    XCTAssertEqual(try fixture.store.load(defaultDocument: fixture.original), editedLayout)
    XCTAssertEqual(try managedLayout(in: fixture.container).decodedDocument(), fixture.original)
    XCTAssertThrowsError(try controller.commit(editedLayout)) { error in
      XCTAssertEqual(error as? FridgeLayoutDocumentError, .unresolvedLoadFailure)
    }
  }

  func testHydrationDoesNotWriteIntoThePreviouslyMountedReplica() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let before = try SippedV4PortablePreferencesSnapshot.capture(from: fixture.container)
    let incomingContainer = try SippedStoreConfiguration.makeV4TestContainer()
    _ = try SippedV4PortablePreferencesCopy.copy(before, to: incomingContainer)
    let context = ModelContext(incomingContainer)
    let incoming = try XCTUnwrap(try context.fetch(FetchDescriptor<SippedSchemaV4.FridgeLayout>()).first)
    try incoming.setPlacements(editedLayout.placements)
    try context.saveWithRollback()
    let snapshot = try SippedV4PortablePreferencesSnapshot.capture(from: incomingContainer)
    let preferences = BrandPreferencesController(document: .legacySeedDocument())
    preferences.portablePreferencesContainer = fixture.container

    // Adoption projects the newly selected store before rebinding the controllers. Hydration
    // must update local files only, rather than copying incoming account values into the old one.
    try SippedV4PortablePreferencesHydrator.apply(
      snapshot, brandPreferencesController: preferences,
      fridgeLayoutController: fixture.controller, defaults: InMemoryUserDefaults()
    )
    XCTAssertEqual(fixture.controller.document.placements, editedLayout.placements)
    XCTAssertEqual(try fixture.store.load(defaultDocument: fixture.original), fixture.controller.document)
    XCTAssertEqual(try SippedV4PortablePreferencesSnapshot.capture(from: fixture.container), before)
    XCTAssertEqual(try SippedV4PortablePreferencesSnapshot.capture(from: incomingContainer), snapshot)
  }

  func testDuplicateManagedLayoutIdentityRejectsBeforeWritingTheFile() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let bytes = try fixture.store.currentData()
    let context = ModelContext(fixture.container)
    let syncID = SippedPortablePreferenceIdentity.fridgeLayout()
    context.insert(SippedSchemaV4.FridgeLayout(syncID: syncID))
    try context.saveWithRollback()

    // Never choose an arbitrary duplicate as the write target while reconciliation is pending.
    XCTAssertThrowsError(try fixture.controller.commit(editedLayout)) { error in
      XCTAssertEqual(
        error as? SippedV3ToV4CopyError,
        .duplicateDestinationSyncID(entityName: "fridge layout", syncID: syncID)
      )
    }
    XCTAssertEqual(fixture.controller.document, fixture.original)
    XCTAssertEqual(try fixture.store.currentData(), bytes)
  }

  private var editedLayout: FridgeLayoutDocument {
    // Include an unknown/hidden brand and a span so persistence proves the whole document survives.
    FridgeLayoutDocument(layoutVersion: 2, placements: [
      FridgePlacement(brandIDRaw: BrandID.redBull.rawValue, shelf: 0, slot: 0),
      FridgePlacement(brandIDRaw: BrandID.monsterEnergy.rawValue, shelf: 0, slot: 1),
      FridgePlacement(brandIDRaw: "future-hidden-brand", shelf: 4, slot: 2, span: 2),
    ])
  }

  private func managedLayout(in container: ModelContainer) throws -> SippedSchemaV4.FridgeLayout {
    try XCTUnwrap(try ModelContext(container).fetch(FetchDescriptor<SippedSchemaV4.FridgeLayout>()).first)
  }

  private struct Fixture {
    let directory: URL
    let original: FridgeLayoutDocument
    let store: FridgeLayoutFileStore
    let container: ModelContainer
    let controller: FridgeLayoutController
  }

  private func makeFixture() throws -> Fixture {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("SippedFridgePersistenceTests-\(UUID().uuidString)", isDirectory: true)
    let preferences = BrandPreferencesDocument.legacySeedDocument()
    let original = FridgeLayoutDocument.defaultDocument(preferences: preferences)
    let store = FridgeLayoutFileStore(directoryURL: directory)
    try store.save(original)
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let snapshot = try SippedV4PortablePreferencesSnapshot.capture(
      preferences: preferences, layout: original, defaults: InMemoryUserDefaults(),
      migrationDate: Date(timeIntervalSince1970: 1_700_000_000)
    )
    _ = try SippedV4PortablePreferencesCopy.copy(snapshot, to: container)
    let controller = FridgeLayoutController(document: original, store: store)
    controller.portablePreferencesContainer = container
    return Fixture(directory: directory, original: original, store: store,
                   container: container, controller: controller)
  }
}
