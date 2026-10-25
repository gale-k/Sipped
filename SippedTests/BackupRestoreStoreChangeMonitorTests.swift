import SwiftData
import XCTest
@testable import Sipped

@MainActor
final class BackupRestoreStoreChangeMonitorTests: XCTestCase {
    func testChangedBrandPreferencesAllowCollectionMerge() async throws {
        try await assertOwnedPreferencesAllowRestore(mode: .merge)
    }

    func testChangedBrandPreferencesAllowCollectionReplacement() async throws {
        try await assertOwnedPreferencesAllowRestore(mode: .replace)
    }

    func testAnotherContextSavingDuringOwnedPreferencesStillAbortsRestore() async throws {
        let fixture = try makeFixture(mode: .merge)
        let monitor = BackupRestoreStoreChangeMonitor()
        try fixture.preferences.commit(
            fixture.restoredPreferences,
            expectedSource: fixture.preferences.document,
            savePortableChanges: { context in
                try monitor.saveOwnedChanges(in: context) { ownedContext in
                    // A second window can save while the restore owns a preference save. Its
                    // notification must survive the exemption for that exact preference context.
                    let externalContext = ModelContext(fixture.container)
                    externalContext.autosaveEnabled = false
                    externalContext.insert(Can(name: "Concurrent edit", brandIDRaw: fixture.brandID.rawValue))
                    try externalContext.saveWithRollback()
                    try ownedContext.saveWithRollback()
                }
            }
        )
        XCTAssertTrue(monitor.hasObservedSave)
        do {
            _ = try await BackupRestorer.commitInBackground(
                fixture.plan, container: fixture.container,
                shouldAbort: { monitor.hasObservedSave }
            )
            XCTFail("A concurrent save must still invalidate the restore.")
        } catch BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis {
            let names = try ModelContext(fixture.container).fetch(FetchDescriptor<Can>()).map(\.name)
            XCTAssertEqual(Set(names), ["Existing drink", "Concurrent edit"])
        }
    }

    func testOwnedSaveDoesNotClearAnEarlierExternalSave() throws {
        let container = try SippedStoreConfiguration.makeV10TestContainer()
        let externalContext = ModelContext(container)
        let ownedContext = ModelContext(container)
        externalContext.autosaveEnabled = false
        ownedContext.autosaveEnabled = false
        let monitor = BackupRestoreStoreChangeMonitor()
        externalContext.insert(Can(name: "External edit", brandIDRaw: "test-brand"))
        try externalContext.saveWithRollback()
        XCTAssertTrue(monitor.hasObservedSave)

        // Ownership exempts one save; it must never reset a previously invalidated preview.
        ownedContext.insert(Can(name: "Owned edit", brandIDRaw: "test-brand"))
        try monitor.saveOwnedChanges(in: ownedContext)
        XCTAssertTrue(monitor.hasObservedSave)
    }

    func testLaterSaveFromPreviouslyOwnedContextIsDetected() throws {
        let container = try SippedStoreConfiguration.makeV10TestContainer()
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let monitor = BackupRestoreStoreChangeMonitor()
        context.insert(Can(name: "Owned edit", brandIDRaw: "test-brand"))
        try monitor.saveOwnedChanges(in: context)
        XCTAssertFalse(monitor.hasObservedSave)

        // Reusing the same context outside the explicit operation must no longer be exempt.
        context.insert(Can(name: "Later edit", brandIDRaw: "test-brand"))
        try context.saveWithRollback()
        XCTAssertTrue(monitor.hasObservedSave)
    }

    func testFailedOwnedSaveDoesNotLeaveItsContextExempt() throws {
        let container = try SippedStoreConfiguration.makeV10TestContainer()
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let monitor = BackupRestoreStoreChangeMonitor()
        XCTAssertThrowsError(try monitor.saveOwnedChanges(in: context) { _ in
            throw CocoaError(.fileWriteUnknown)
        })
        XCTAssertFalse(monitor.hasObservedSave)

        // Failure cleanup must restore observation just as a successful save does.
        context.insert(Can(name: "Retry outside restore", brandIDRaw: "test-brand"))
        try context.saveWithRollback()
        XCTAssertTrue(monitor.hasObservedSave)
    }

    func testSaveWithUnknownSenderStillInvalidatesRestore() {
        let notifications = NotificationCenter()
        let monitor = BackupRestoreStoreChangeMonitor(notificationCenter: notifications)
        // An unidentified notification is never sufficient evidence of restore ownership.
        notifications.post(name: ModelContext.didSave, object: nil)
        XCTAssertTrue(monitor.hasObservedSave)
    }

    private func assertOwnedPreferencesAllowRestore(mode: BackupRestoreMode) async throws {
        let fixture = try makeFixture(mode: mode)
        let monitor = BackupRestoreStoreChangeMonitor()
        // Match Settings: the guard starts before personalisation, which writes its managed rows
        // before the detached collection transaction begins.
        try fixture.preferences.commit(
            fixture.restoredPreferences,
            expectedSource: fixture.preferences.document,
            savePortableChanges: { try monitor.saveOwnedChanges(in: $0) }
        )
        // The layout now has its own managed save. Exercise it before the collection commit so
        // the persistence fix cannot reintroduce restore's self-invalidation failure.
        let layout = FridgeLayoutController(document: .init(placements: []))
        layout.portablePreferencesContainer = fixture.container
        let restoredLayout = FridgeLayoutDocument(placements: [
            FridgePlacement(brandIDRaw: fixture.brandID.rawValue, shelf: 2, slot: 1)
        ])
        try layout.commit(
            restoredLayout,
            savePortableChanges: { try monitor.saveOwnedChanges(in: $0) }
        )
        XCTAssertFalse(monitor.hasObservedSave)
        let restoredCount = try await BackupRestorer.commitInBackground(
            fixture.plan, container: fixture.container,
            shouldAbort: { monitor.hasObservedSave }
        )
        XCTAssertEqual(restoredCount, 1)
        let savedContext = ModelContext(fixture.container)
        let names = try savedContext.fetch(FetchDescriptor<Can>()).map(\.name)
        XCTAssertEqual(Set(names), mode == .merge ? ["Existing drink", "Restored drink"] : ["Restored drink"])
        let brands = try savedContext.fetch(FetchDescriptor<SippedSchemaV4.PortableBrandPreference>())
        XCTAssertEqual(brands.first { $0.brandIDRaw == fixture.brandID.rawValue }?.displayName, "Restored brand")
        XCTAssertEqual(fixture.preferences.document.displayName(for: fixture.brandID), "Restored brand")
        let savedLayout = try XCTUnwrap(try savedContext.fetch(
            FetchDescriptor<SippedSchemaV4.FridgeLayout>()
        ).first)
        XCTAssertEqual(try savedLayout.decodedDocument(), restoredLayout)
    }

    private struct Fixture {
        let container: ModelContainer
        let preferences: BrandPreferencesController
        let brandID: BrandID
        let restoredPreferences: BrandPreferencesDocument
        let plan: BackupRestoreCommitPlan
    }

    private func makeFixture(mode: BackupRestoreMode) throws -> Fixture {
        let container = try SippedStoreConfiguration.makeV10TestContainer()
        let preferences = BrandPreferencesController(document: .newInstallDocument())
        preferences.portablePreferencesContainer = container
        var initial = preferences.document
        let brandID = try initial.addBrand(UserBrandDraft(name: "Original brand"))
        try preferences.commit(initial)
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let existing = Can(name: "Existing drink", brandIDRaw: brandID.rawValue)
        context.insert(existing)
        try context.saveWithRollback()

        var restored = preferences.document
        try restored.updateBrand(brandID, with: UserBrandDraft(name: "Restored brand"))
        let incoming = Can(name: "Restored drink", brandIDRaw: brandID.rawValue)
        let snapshot = CollectionExporter.makeSnapshot(
            from: [incoming], tags: [], brandPreferences: restored, defaults: InMemoryUserDefaults()
        )
        // Exercise the production ZIP decoder and plan builder with an isolated, disposable file.
        let archiveURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("SippedRestoreMonitor-\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: archiveURL) }
        try CollectionExporter.makeZipData(snapshot: snapshot).write(to: archiveURL, options: .atomic)
        let analysis = try BackupRestorer.analyze(at: archiveURL, existingCans: [existing])
        let imported = try XCTUnwrap(analysis.export.personalisation?.brandPreferences)
        let plan = try analysis.makeCommitPlan(
            replacingIDs: [], replacingExpeditionPackIDs: [], mode: mode
        )
        return Fixture(
            container: container, preferences: preferences, brandID: brandID,
            restoredPreferences: imported, plan: plan
        )
    }
}
