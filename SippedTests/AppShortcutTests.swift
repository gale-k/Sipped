import AppIntents
import SwiftData
import XCTest

@testable import Sipped

@MainActor
final class AppShortcutTests: XCTestCase {
  private func store() throws -> SippedShortcutCatalogStore {
    // The hosted test uses its app sandbox on iOS and its own temporary directory on macOS.
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("Sipped-Shortcut-Tests-\(UUID().uuidString)", isDirectory: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
    return SippedShortcutCatalogStore(fileURL: directory.appendingPathComponent("catalog.json"))
  }

  private func shelf(name: String = "Same shelf", scope: BrandScope = .allEnabled) throws -> SmartShelfDefinition {
    // A private query is deliberately present in the source, but must never enter discovery data.
    SmartShelfDefinition(id: UUID(), name: name, order: 0,
      criteriaData: try SmartShelfCriteria(scope: scope, query: "private search phrase").encoded())
  }

  private func mutation(_ definition: SmartShelfDefinition, generation: Int64 = 0,
                        deleted: Bool = false) throws -> SmartShelfMutationValue {
    try SmartShelfMutationValue(shelfID: definition.id, generation: generation, isDeleted: deleted,
      definitionData: definition.encoded()).validated()
  }

  func testExactlyThreeDiscoverableForegroundActionsHaveLocalizedTitles() {
    XCTAssertEqual(SippedAppShortcuts.appShortcuts.count, 3)
    XCTAssertEqual(String(localized: ScanSippedBarcodeIntent.title), "Scan a Barcode")
    XCTAssertEqual(String(localized: LogSippedDrinkIntent.title), "Log a Drink")
    XCTAssertEqual(String(localized: OpenSippedSmartShelfIntent.title), "Open Smart Shelf")
    XCTAssertEqual(ScanSippedBarcodeIntent.supportedModes, .foreground(.immediate))
    XCTAssertEqual(LogSippedDrinkIntent.supportedModes, .foreground(.immediate))
    XCTAssertEqual(OpenSippedSmartShelfIntent.supportedModes, .foreground(.immediate))
  }

  func testActualIntentsOnlyEnqueueValueRoutesAndDoNotCreateRecords() async throws {
    let container = try SippedStoreConfiguration.makeV10TestContainer()
    let inbox = AppRouteInbox.shared
    let consumer = UUID()
    inbox.registerConsumer(consumer, isActive: true)
    defer { inbox.unregisterConsumer(consumer) }
    let shelfID = UUID()
    _ = try await ScanSippedBarcodeIntent().perform()
    var log = LogSippedDrinkIntent()
    log.brand = SippedShortcutBrand(id: BrandID.monsterEnergy.rawValue, name: "Old cached name")
    _ = try await log.perform()
    var open = OpenSippedSmartShelfIntent()
    open.shelf = SippedShortcutShelf(id: shelfID, name: "Old shelf name", scopeName: "Old scope")
    _ = try await open.perform()
    let expected = [
      AppNavigationRequest(selectedTab: .home, scope: .allEnabled, presentation: .scanBarcode),
      AppNavigationRequest(selectedTab: .home, scope: .brand(.monsterEnergy), presentation: .newDrink),
      AppNavigationRequest.smartShelf(shelfID)
    ]
    for request in expected {
      let claim = try XCTUnwrap(inbox.claimNext(for: consumer))
      XCTAssertEqual(claim.envelope.payload, .request(request))
      XCTAssertTrue(inbox.acknowledge(claim))
    }
    XCTAssertNil(inbox.claimNext(for: consumer))
    XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<Can>()), 0)
    XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<SmartShelfMutation>()), 0)
  }

  func testDuplicateDeliveryIsIgnoredBeforeAndAfterAcknowledgementButNewInvocationSurvives() throws {
    let inbox = AppRouteInbox()
    let consumer = UUID(), invocation = UUID()
    let request = AppNavigationRequest(selectedTab: .home, scope: .allEnabled, presentation: .newDrink)
    XCTAssertTrue(inbox.enqueueShortcut(request, invocationID: invocation))
    XCTAssertFalse(inbox.enqueueShortcut(request, invocationID: invocation))
    XCTAssertEqual(inbox.pendingCount, 1)
    inbox.registerConsumer(consumer, isActive: true)
    let claim = try XCTUnwrap(inbox.claimNext(for: consumer))
    XCTAssertEqual(claim.envelope.id, invocation)
    XCTAssertEqual(claim.envelope.source, .appShortcut(invocation))
    XCTAssertTrue(inbox.acknowledge(claim))
    XCTAssertFalse(inbox.acknowledge(claim))
    XCTAssertFalse(inbox.enqueueShortcut(request, invocationID: invocation))
    XCTAssertTrue(inbox.enqueueShortcut(request, invocationID: UUID()))
    XCTAssertNotNil(inbox.claimNext(for: consumer))
  }

  func testColdLaunchAndClaimCancellationPreserveShortcutFIFOAndFocusedScene() throws {
    let inbox = AppRouteInbox()
    let first = AppNavigationRequest(selectedTab: .home, scope: .allEnabled, presentation: .newDrink)
    let second = AppNavigationRequest.smartShelf(UUID())
    inbox.enqueueShortcut(first)
    inbox.enqueueShortcut(second)
    let background = UUID(), focused = UUID()
    inbox.registerConsumer(background, isActive: false)
    inbox.registerConsumer(focused, isActive: false)
    inbox.markConsumerFocused(focused)
    XCTAssertNil(inbox.claimNext(for: background))
    XCTAssertNil(inbox.claimNext(for: focused))
    XCTAssertEqual(inbox.pendingCount, 2)
    inbox.setConsumer(focused, isActive: true)
    let cancelled = try XCTUnwrap(inbox.claimNext(for: focused))
    inbox.releaseClaim(cancelled)
    let reclaimed = try XCTUnwrap(inbox.claimNext(for: focused))
    XCTAssertEqual(reclaimed.envelope.payload, .request(first))
    XCTAssertFalse(inbox.acknowledge(cancelled))
    XCTAssertTrue(inbox.acknowledge(reclaimed))
    XCTAssertEqual(inbox.claimNext(for: focused)?.envelope.payload, .request(second))
  }

  func testForegroundScanRouteRoundTripsAndRejectsInheritedOrDisabledScope() throws {
    let request = AppNavigationRequest(selectedTab: .home, scope: .allEnabled, presentation: .scanBarcode)
    let url = try AppRouteURLCodec.url(for: request)
    XCTAssertEqual(url.absoluteString, "sipped://v1/global/scan-barcode")
    XCTAssertEqual(try AppRouteURLCodec.request(from: url), request)
    XCTAssertEqual(try JSONDecoder().decode(AppNavigationRequest.self,
      from: JSONEncoder().encode(request)), request)
    XCTAssertEqual(AppRouteValidator.validate(request, preferences: .legacySeedDocument(), inventory: .init()), .ready(request))
    for scope in [BrandScope.brand(.monsterEnergy), .allIncludingDisabled] {
      let invalid = AppNavigationRequest(selectedTab: .home, scope: scope, presentation: .scanBarcode)
      XCTAssertThrowsError(try AppRouteURLCodec.url(for: invalid))
      if case .ready = AppRouteValidator.validate(invalid, preferences: .legacySeedDocument(), inventory: .init()) {
        XCTFail("Scanning must not inherit a supplied scope")
      }
    }
  }

  func testOptionalBrandDefaultAndDisabledExecutionUseOrdinaryNewDrinkPolicy() async throws {
    let query = SippedShortcutBrandQuery(store: nil)
    let defaults = try await query.suggestedEntities()
    XCTAssertEqual(defaults.map(\.scope), [.allEnabled])
    var preferences = BrandPreferencesDocument.legacySeedDocument()
    let configured = SippedShortcutBrand(id: BrandID.monsterEnergy.rawValue, name: "Stale name")
    preferences.setEnabled(false, for: .monsterEnergy)
    let request = AppNavigationRequest(selectedTab: .home, scope: configured.scope, presentation: .newDrink)
    if case .recovery(let recovery) = AppRouteValidator.validate(request, preferences: preferences, inventory: .init()) {
      XCTAssertEqual(recovery.reason, .disabledBrand)
    } else { XCTFail("The live validator must reject a now-disabled configured brand") }
    XCTAssertNil(NewDrinkBrandPolicy.request(for: configured.scope, preferences: preferences))
  }

  func testEntityQueriesDisambiguateEqualNamesAndFollowRenameByStableID() async throws {
    let store = try store()
    let first = try shelf(), second = try shelf()
    var renamed = first
    renamed.name = "Renamed shelf"
    try store.write(.make(preferences: .legacySeedDocument(),
      rows: [try mutation(first), try mutation(second)]))
    let query = SippedShortcutShelfQuery(store: store)
    let matches = try await query.entities(matching: "Same shelf")
    XCTAssertEqual(Set(matches.map(\.id)), [first.id, second.id])
    XCTAssertNotEqual(matches[0].displayRepresentation.subtitle, matches[1].displayRepresentation.subtitle)
    try store.write(.make(preferences: .legacySeedDocument(), rows: [try mutation(first),
      try mutation(renamed, generation: 1), try mutation(second)]))
    let resolved = try await query.entities(for: [first.id])
    XCTAssertEqual(resolved.first?.id, first.id)
    XCTAssertEqual(resolved.first?.name, "Renamed shelf")
  }

  func testDisabledDeletedFutureAndHydratingEntitiesRetainIdentityWithoutSubstitution() async throws {
    let store = try store()
    let deleted = try shelf(), future = try shelf(), hydrating = try shelf(scope: .brand(.redBull))
    var incompatible = future
    incompatible.criteriaData = Data("{\"version\":999,\"privateFutureData\":true}".utf8)
    try store.write(.make(preferences: .legacySeedDocument(), rows: [try mutation(deleted),
      try mutation(deleted, generation: 1, deleted: true), try mutation(incompatible), try mutation(hydrating)]))
    let query = SippedShortcutShelfQuery(store: store)
    let suggestions = try await query.suggestedEntities()
    XCTAssertTrue(suggestions.isEmpty)
    let unknown = UUID()
    let resolved = try await query.entities(for: [deleted.id, future.id, hydrating.id, unknown])
    XCTAssertEqual(resolved.map(\.id), [deleted.id, future.id, hydrating.id, unknown])
    XCTAssertTrue(resolved.allSatisfy { !$0.isAvailable })
    let brands = SippedShortcutBrandQuery(store: store)
    let suggestedBrands = try await brands.suggestedEntities()
    XCTAssertFalse(suggestedBrands.contains { $0.id == BrandID.redBull.rawValue })
    let disabled = try await brands.entities(for: [BrandID.redBull.rawValue])
    XCTAssertEqual(disabled.first?.scope, .brand(.redBull))
    XCTAssertEqual(disabled.first?.isAvailable, false)
  }

  func testProjectionExpiresAndMalformedOrFutureFilesFailClosedWithoutBeingRewritten() async throws {
    let store = try store()
    let now = Date()
    var catalog = SippedShortcutCatalog.make(preferences: .legacySeedDocument(), rows: [], now: now)
    try store.write(catalog)
    XCTAssertNotNil(store.load(now: now))
    XCTAssertNil(store.load(now: now.addingTimeInterval(86_401)))
    XCTAssertNil(store.load(now: now.addingTimeInterval(-301)))
    catalog.version = 999
    try store.write(catalog)
    XCTAssertNil(store.load(now: now))
    let malformed = Data("not JSON".utf8)
    try malformed.write(to: store.fileURL)
    let query = SippedShortcutShelfQuery(store: store)
    let unknown = UUID()
    let resolved = try await query.entities(for: [unknown])
    XCTAssertEqual(resolved.first?.id, unknown)
    XCTAssertEqual(resolved.first?.isAvailable, false)
    XCTAssertEqual(try Data(contentsOf: store.fileURL), malformed)
  }

  func testProjectionContainsOnlyMinimalDiscoveryMetadata() throws {
    let definition = try shelf()
    let catalog = SippedShortcutCatalog.make(preferences: .legacySeedDocument(), rows: [try mutation(definition)])
    let data = try JSONEncoder().encode(catalog)
    let text = String(decoding: data, as: UTF8.self)
    for privateField in ["private search phrase", "criteriaData", "dateDrank", "photo", "voiceNote", "story", "notes"] {
      XCTAssertFalse(text.contains(privateField), privateField)
    }
    let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertEqual(Set(json.keys), ["version", "generatedAt", "brands", "shelves"])
    let shelves = try XCTUnwrap(json["shelves"] as? [[String: Any]])
    XCTAssertEqual(Set(try XCTUnwrap(shelves.first).keys), ["id", "name", "scopeName", "isAvailable"])
  }
}
