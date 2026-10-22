import XCTest
@testable import Sipped

@MainActor
final class CaffeineHealthTests: XCTestCase {
    private let instant = Date(timeIntervalSince1970: 1_800_000_000)

    func testSourcePrecedenceMissingAndExplicitZeroAcrossBrands() {
        // Edition values are already per drink; no serving-size multiplier is applied here.
        XCTAssertEqual(CaffeineHealthSuggestion.resolve(personal: 0, edition: 160, catalogue: 80, legacy: 150).milligrams, 0)
        XCTAssertEqual(CaffeineHealthSuggestion.resolve(personal: nil, edition: 160, catalogue: 80, legacy: 150).milligrams, 160)
        XCTAssertEqual(CaffeineHealthSuggestion.resolve(personal: nil, edition: nil, catalogue: 80, legacy: 150).milligrams, 80)
        XCTAssertEqual(CaffeineHealthSuggestion.resolve(personal: nil, edition: nil, catalogue: nil, legacy: 150).milligrams, 150)
        XCTAssertNil(CaffeineHealthSuggestion.resolve(personal: nil, edition: nil, catalogue: nil, legacy: nil).milligrams)
        XCTAssertNil(CaffeineHealthSuggestion.resolve(personal: -1, edition: 160, catalogue: 80, legacy: 150).milligrams)
        XCTAssertNil(CaffeineHealthSuggestion.resolve(personal: nil, edition: Int.max, catalogue: 80, legacy: 150).milligrams)
        XCTAssertTrue(CaffeineHealthSuggestion.resolve(personal: nil, edition: nil, catalogue: 80, legacy: nil).source.contains("exact serving size"))
    }

    func testPhysicalIdentityDoesNotUseDuplicateLegacyBackupIDs() {
        let backupID = UUID()
        let first = Can(backupID: backupID, name: "First")
        let second = Can(backupID: backupID, name: "Second")
        XCTAssertNotEqual(CaffeineHealthSnapshot.syncIdentifier(for: first.syncID),
                          CaffeineHealthSnapshot.syncIdentifier(for: second.syncID))
        let restored = Can(syncID: first.syncID, backupID: backupID, name: "Restored")
        XCTAssertEqual(CaffeineHealthSnapshot.syncIdentifier(for: first.syncID),
                       CaffeineHealthSnapshot.syncIdentifier(for: restored.syncID))
    }

    func testEnablementIsOutsidePortablePreferenceAllowlist() {
        XCTAssertFalse(PortableAppPreferenceKey.scalarKeys.contains(CaffeineHealthController.enabledKey))
        XCTAssertFalse(PortableAppPreferenceKey.scalarKeys.contains(CaffeineHealthController.automaticKey))
    }

    func testAutomaticLoggingRequiresSeparateOptInAndDisablingClearsIt() async throws {
        let harness = Harness(now: instant)
        let request = exportRequest()
        XCTAssertFalse(harness.controller.automaticallyLogsNewCans)
        XCTAssertThrowsError(try harness.controller.setAutomaticLogging(true))
        try await harness.controller.setEnabled(true)
        let skipped = await harness.controller.logNewCanIfEnabled(request)
        XCTAssertNil(skipped)
        try harness.controller.setAutomaticLogging(true)
        XCTAssertEqual(harness.client.saveCount, 0, "Opting in must never backfill history")
        XCTAssertTrue(harness.relaunch().automaticallyLogsNewCans)
        let saved = await harness.controller.logNewCanIfEnabled(request)
        XCTAssertEqual(saved?.outcome, .saved)
        let repeated = await harness.controller.logNewCanIfEnabled(request)
        XCTAssertEqual(repeated?.outcome, .alreadyReviewed)
        let bought = await harness.controller.logNewCanIfEnabled(exportRequest(status: .bought))
        let wishlist = await harness.controller.logNewCanIfEnabled(exportRequest(status: .wishlist))
        XCTAssertNil(bought)
        XCTAssertNil(wishlist)
        XCTAssertEqual(harness.client.saveCount, 1)
        try await harness.controller.setEnabled(false)
        try await harness.controller.setEnabled(true)
        XCTAssertFalse(harness.controller.automaticallyLogsNewCans)
        XCTAssertFalse(harness.relaunch().automaticallyLogsNewCans)
    }

    func testBatchDeduplicatesAndRetainsExistingRemovedAndHealthDeletedEntries() async throws {
        let harness = Harness(now: instant)
        try await harness.controller.setEnabled(true)
        let first = exportRequest()
        let zero = exportRequest(milligrams: 0)
        let result = try await harness.controller.exportNewEntries([first, first, zero], confirmed: true)
        XCTAssertEqual(result.map(\.outcome), [.saved, .zero])
        XCTAssertEqual(harness.client.samples.count, 1)
        // A new device reconciles against Health before creating its own local receipt.
        let other = Harness(now: instant, client: harness.client)
        try await other.controller.setEnabled(true)
        let existing = try await other.controller.exportNewEntries([exportRequest(id: first.id, milligrams: 80)], confirmed: true)
        XCTAssertEqual(existing.first?.outcome, .alreadyReviewed)
        XCTAssertEqual(harness.client.samples[first.id]?.milligrams, 160)
        harness.client.samples.removeValue(forKey: first.id)
        let missing = try await harness.controller.exportNewEntries([first], confirmed: true)
        XCTAssertEqual(missing.first?.outcome, .alreadyReviewed)
        XCTAssertTrue(harness.client.samples.isEmpty, "Batch must not recreate Health-side deletions")
        try await harness.controller.remove(drinkID: first.id)
        let removed = try await harness.controller.exportNewEntries([first, zero], confirmed: true)
        XCTAssertEqual(removed.map(\.outcome), [.alreadyReviewed, .alreadyReviewed])
        XCTAssertEqual(harness.client.saveCount, 1)
    }

    func testBatchReportsPartialFailureAndDoesNotOverwritePendingOperation() async throws {
        let harness = Harness(now: instant)
        try await harness.controller.setEnabled(true)
        let good = exportRequest()
        let bad = exportRequest()
        let later = exportRequest()
        harness.client.failingIDs = [bad.id]
        let results = try await harness.controller.exportNewEntries([good, bad, later], confirmed: true)
        XCTAssertEqual(results.count, 3)
        XCTAssertEqual(results[0].outcome, .saved)
        XCTAssertTrue(results[1].needsAttention)
        XCTAssertEqual(results[2].outcome, .saved)
        let pending = try XCTUnwrap(harness.controller.record(for: bad.id))
        let repeated = try await harness.controller.exportNewEntries([exportRequest(id: bad.id, milligrams: 80)], confirmed: true)
        XCTAssertEqual(repeated.first?.outcome, .needsReview)
        XCTAssertEqual(harness.controller.record(for: bad.id), pending)
        harness.client.failingIDs = []
        try await harness.controller.retry(drinkID: bad.id)
        XCTAssertEqual(harness.client.samples[bad.id]?.milligrams, 160)
        XCTAssertEqual(harness.client.samples.count, 3)
    }

    func testBatchValidatesConfirmationAndEveryIncludedRequest() async throws {
        let harness = Harness(now: instant)
        try await harness.controller.setEnabled(true)
        await expectFailure { _ = try await harness.controller.exportNewEntries([self.exportRequest()], confirmed: false) }
        let results = try await harness.controller.exportNewEntries([
            exportRequest(status: .bought), exportRequest(milligrams: -1),
            exportRequest(milligrams: 10_001), exportRequest(date: instant.addingTimeInterval(1)),
            exportRequest()
        ], confirmed: true)
        XCTAssertTrue(results.prefix(4).allSatisfy(\.needsAttention))
        XCTAssertEqual(results.last?.outcome, .saved)
        XCTAssertEqual(harness.client.samples.count, 1)
    }

    func testAddOnlyExportsKeepConcurrentSamplesBeforeAndDuringSaveAndAfterRetry() async throws {
        for duringSave in [false, true] {
            let harness = Harness(now: instant)
            try await harness.controller.setEnabled(true)
            let request = exportRequest()
            let concurrent = CaffeineHealthSnapshot(drinkID: request.id, milligrams: 80,
                consumedAt: instant.addingTimeInterval(-600), timeZoneIdentifier: "Europe/London",
                source: "Other phone", version: CaffeineHealthSnapshot.initialVersion)
            // These two hooks cover both the visible re-query race and HealthKit's atomic save
            // boundary, where a competing equal version must not be replaced or claimed as ours.
            if duringSave { harness.client.beforeSave = { harness.client.samples[request.id] = concurrent } }
            else { harness.client.afterEmptyQuery = { harness.client.samples[request.id] = concurrent } }
            let results = try await harness.controller.exportNewEntries([request], confirmed: true)
            XCTAssertEqual(results.first?.outcome, .alreadyReviewed)
            XCTAssertEqual(harness.client.samples[request.id], concurrent)
            XCTAssertEqual(harness.controller.record(for: request.id)?.snapshot, concurrent)
        }
        let harness = Harness(now: instant)
        try await harness.controller.setEnabled(true)
        let request = exportRequest()
        harness.client.failingIDs = [request.id]
        _ = try await harness.controller.exportNewEntries([request], confirmed: true)
        let pending = try XCTUnwrap(harness.controller.record(for: request.id))
        XCTAssertEqual(pending.snapshot.version, CaffeineHealthSnapshot.initialVersion)
        harness.client.failingIDs = []
        let other = Harness(now: instant, client: harness.client)
        try await other.controller.setEnabled(true)
        try await submit(other.controller, id: request.id, milligrams: 80)
        let actual = harness.client.samples[request.id]
        let relaunched = harness.relaunch()
        await expectFailure { try await relaunched.retry(drinkID: request.id) }
        XCTAssertEqual(harness.client.samples[request.id], actual)
        XCTAssertEqual(relaunched.record(for: request.id)?.snapshot, actual)
        XCTAssertEqual(relaunched.record(for: request.id)?.phase, .saved)
    }

    private func exportRequest(id: UUID = UUID(), status: CanStatus = .drank,
                               milligrams: Int = 160, date: Date? = nil) -> CaffeineHealthExportRequest {
        .init(id: id, drinkName: "Drink", status: status, milligrams: milligrams,
              consumedAt: date ?? instant.addingTimeInterval(-120), timeZoneIdentifier: "Europe/London",
              source: "Personal caffeine value")
    }

    func testDisabledIneligibleUnconfirmedUnknownAndFutureReviewsWriteNothing() async throws {
        let harness = Harness(now: instant)
        await expectFailure { try await self.submit(harness.controller) }
        try await harness.controller.setEnabled(true)
        for status in [CanStatus.bought, .wishlist] {
            await expectFailure { try await self.submit(harness.controller, status: status) }
        }
        await expectFailure { try await self.submit(harness.controller, confirmed: false) }
        await expectFailure { try await self.submit(harness.controller, milligrams: -1) }
        await expectFailure { try await self.submit(harness.controller, milligrams: 10_001) }
        await expectFailure { try await self.submit(harness.controller, date: self.instant.addingTimeInterval(1)) }
        XCTAssertTrue(harness.client.samples.isEmpty)
        XCTAssertTrue(harness.journal.records.isEmpty)
        XCTAssertEqual(harness.client.saveCount, 0)
    }

    func testAuthorizationCompletionDoesNotImplyPermissionAndRevocationBlocksWrites() async throws {
        let harness = Harness(now: instant)
        harness.client.canWrite = false
        await expectFailure { try await harness.controller.setEnabled(true) }
        XCTAssertFalse(harness.controller.isEnabled)
        harness.client.canWrite = true
        try await harness.controller.setEnabled(true)
        harness.client.canWrite = false
        await expectFailure { try await self.submit(harness.controller) }
        XCTAssertEqual(harness.client.saveCount, 0)
    }

    func testReviewedAmountTimestampAndTimezoneAreSavedExactly() async throws {
        let harness = Harness(now: instant)
        let id = UUID()
        // This instant crosses the local calendar boundary in Pacific/Auckland. It must remain
        // one absolute timestamp, not be reinterpreted as midnight in the device's current zone.
        let consumedAt = Date(timeIntervalSince1970: 1_799_900_000)
        try await harness.controller.setEnabled(true)
        try await submit(harness.controller, id: id, milligrams: 160, date: consumedAt)
        let saved = try XCTUnwrap(harness.client.samples[id])
        XCTAssertEqual(saved.milligrams, 160)
        XCTAssertEqual(saved.consumedAt, consumedAt)
        XCTAssertEqual(saved.timeZoneIdentifier, "Pacific/Auckland")
        XCTAssertEqual(harness.controller.record(for: id)?.phase, .saved)
    }

    func testSaveThenLostCompletionRecoversSameVersionAcrossRelaunch() async throws {
        let harness = Harness(now: instant)
        let id = UUID()
        try await harness.controller.setEnabled(true)
        harness.client.failAfterSave = true
        await expectFailure { try await self.submit(harness.controller, id: id) }
        let pending = try XCTUnwrap(harness.controller.record(for: id))
        XCTAssertEqual(pending.phase, .pendingSave)
        XCTAssertEqual(harness.client.samples.count, 1)
        let relaunched = harness.relaunch()
        XCTAssertEqual(harness.client.saveCount, 1, "Construction must never export history")
        try await relaunched.retry(drinkID: id)
        XCTAssertEqual(relaunched.record(for: id)?.snapshot, pending.snapshot)
        XCTAssertEqual(relaunched.record(for: id)?.phase, .saved)
        XCTAssertEqual(harness.client.saveCount, 1, "Recovering known success must not save again")
    }

    func testFailureToPersistReceiptRetainsPendingRecoveryAndFailureBeforeJournalWritesNothing() async throws {
        let harness = Harness(now: instant)
        try await harness.controller.setEnabled(true)
        harness.journal.failOnSave = 1
        await expectFailure { try await self.submit(harness.controller) }
        XCTAssertEqual(harness.client.saveCount, 0)
        let id = UUID()
        harness.journal.failOnSave = 3
        await expectFailure { try await self.submit(harness.controller, id: id) }
        XCTAssertEqual(harness.journal.records.first?.phase, .pendingSave)
        XCTAssertEqual(harness.client.samples.count, 1)
        harness.journal.failOnSave = nil
        let relaunched = harness.relaunch()
        try await relaunched.retry(drinkID: id)
        XCTAssertEqual(relaunched.record(for: id)?.phase, .saved)
        XCTAssertEqual(harness.client.saveCount, 1)
    }

    func testCorrectionAndSecondDeviceReuseIdentityAndObserveNewerVersion() async throws {
        let first = Harness(now: instant)
        let id = UUID()
        try await first.controller.setEnabled(true)
        try await submit(first.controller, id: id)
        let original = try XCTUnwrap(first.client.samples[id])
        let second = Harness(now: instant.addingTimeInterval(-60), client: first.client)
        XCTAssertTrue(second.controller.records.isEmpty, "A new device must not inherit a saved flag")
        try await second.controller.setEnabled(true)
        try await submit(second.controller, id: id, milligrams: 80, date: instant.addingTimeInterval(-120))
        let corrected = try XCTUnwrap(first.client.samples[id])
        XCTAssertEqual(first.client.samples.count, 1)
        XCTAssertEqual(corrected.milligrams, 80)
        XCTAssertGreaterThan(corrected.version, original.version, "Observed version wins over a clock moving backwards")
        try await first.controller.refresh(drinkID: id, drinkName: "Drink")
        XCTAssertEqual(first.controller.record(for: id)?.snapshot, corrected)
    }

    func testZeroSkipsNewSampleAndExplicitCorrectionRemovesPreviousSample() async throws {
        let harness = Harness(now: instant)
        let id = UUID()
        try await harness.controller.setEnabled(true)
        try await submit(harness.controller, id: id, milligrams: 0)
        XCTAssertEqual(harness.client.saveCount, 0)
        XCTAssertEqual(harness.controller.record(for: id)?.phase, .zero)
        try await submit(harness.controller, id: id, milligrams: 160)
        try await submit(harness.controller, id: id, milligrams: 0)
        XCTAssertTrue(harness.client.samples.isEmpty)
        XCTAssertEqual(harness.controller.record(for: id)?.phase, .zero)
    }

    func testDisableAndHealthSideDeletionNeverRecreateSampleWithoutConfirmation() async throws {
        let harness = Harness(now: instant)
        let id = UUID()
        try await harness.controller.setEnabled(true)
        try await submit(harness.controller, id: id)
        try await harness.controller.setEnabled(false)
        XCTAssertEqual(harness.client.samples.count, 1)
        await expectFailure { try await harness.controller.remove(drinkID: id) }
        harness.client.samples.removeValue(forKey: id)
        let relaunched = harness.relaunch()
        try await relaunched.setEnabled(true)
        try await relaunched.refresh(drinkID: id, drinkName: "Drink")
        XCTAssertEqual(relaunched.record(for: id)?.phase, .missing)
        XCTAssertEqual(harness.client.saveCount, 1)
        try await submit(relaunched, id: id)
        XCTAssertEqual(harness.client.samples.count, 1)
    }

    func testFailedRemovalIsRetryableEvenWhenOriginalDrinkNoLongerExists() async throws {
        let harness = Harness(now: instant)
        let id = UUID()
        try await harness.controller.setEnabled(true)
        try await submit(harness.controller, id: id)
        harness.client.failRemoval = true
        await expectFailure { try await harness.controller.remove(drinkID: id) }
        XCTAssertEqual(harness.controller.record(for: id)?.phase, .pendingRemoval)
        XCTAssertEqual(harness.client.samples.count, 1)
        harness.client.failRemoval = false
        let relaunched = harness.relaunch()
        try await relaunched.retry(drinkID: id)
        XCTAssertTrue(harness.client.samples.isEmpty)
        XCTAssertEqual(relaunched.record(for: id)?.phase, .removed)
    }

    func testDoubleTapCannotStartConcurrentOperation() async throws {
        let harness = Harness(now: instant)
        try await harness.controller.setEnabled(true)
        harness.client.suspendsSave = true
        let first = Task { try await self.submit(harness.controller) }
        for _ in 0..<1_000 where harness.client.saveGate == nil { await Task.yield() }
        XCTAssertNotNil(harness.client.saveGate)
        await expectFailure { try await self.submit(harness.controller) }
        harness.client.saveGate?.resume()
        try await first.value
        XCTAssertEqual(harness.client.saveCount, 1)
    }

    func testFileJournalRoundTripsAndRejectsCorruptionWithoutOverwritingIt() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("sipped-health-tests-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let journal = CaffeineHealthFileJournal(url: directory.appendingPathComponent("journal.json"))
        XCTAssertTrue(try journal.load().isEmpty)
        let snapshot = CaffeineHealthSnapshot(drinkID: UUID(), milligrams: 160, consumedAt: instant,
            timeZoneIdentifier: "Europe/London", source: "Personal", version: 1)
        let record = CaffeineHealthRecord(drinkName: "Drink", snapshot: snapshot, phase: .pendingSave)
        try journal.save([record])
        XCTAssertEqual(try journal.load(), [record])
        XCTAssertEqual(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
        try Data("broken".utf8).write(to: journal.url)
        let controller = CaffeineHealthController(client: MockHealthClient(), journal: journal, defaults: InMemoryUserDefaults())
        XCTAssertNotNil(controller.storageError)
        XCTAssertEqual(try String(contentsOf: journal.url, encoding: .utf8), "broken")
    }

    func testOlderZeroAndRemovalRetriesCannotDeleteNewerDeviceCorrection() async throws {
        for zeroCorrection in [true, false] {
          for clockOffset: TimeInterval in [-60, 60] {
            let first = Harness(now: instant)
            let id = UUID()
            try await first.controller.setEnabled(true)
            try await submit(first.controller, id: id)
            first.client.failRemoval = true
            await expectFailure {
                if zeroCorrection { try await self.submit(first.controller, id: id, milligrams: 0) }
                else { try await first.controller.remove(drinkID: id) }
            }
            first.client.failRemoval = false
            let second = Harness(now: instant.addingTimeInterval(clockOffset), client: first.client)
            try await second.controller.setEnabled(true)
            try await submit(second.controller, id: id, milligrams: 80)
            let newer = try XCTUnwrap(first.client.samples[id])
            await expectFailure { try await first.relaunch().retry(drinkID: id) }
            XCTAssertEqual(first.client.samples[id], newer)
            XCTAssertEqual(first.journal.records.first?.snapshot, newer)
            XCTAssertEqual(first.journal.records.first?.phase, .saved)
          }
        }
    }

    private func submit(_ controller: CaffeineHealthController, id: UUID = UUID(), status: CanStatus = .drank,
                        milligrams: Int = 160, date: Date? = nil, confirmed: Bool = true) async throws {
        try await controller.submit(drinkID: id, drinkName: "Drink", status: status, milligrams: milligrams,
            consumedAt: date ?? instant.addingTimeInterval(-120), timeZoneIdentifier: "Pacific/Auckland",
            source: "Personal caffeine value", confirmed: confirmed)
    }

    private func expectFailure(_ operation: () async throws -> Void,
                               file: StaticString = #filePath, line: UInt = #line) async {
        do { try await operation(); XCTFail("Expected failure", file: file, line: line) }
        catch { /* The assertion is about absence of side effects after this failure. */ }
    }

    private final class Harness {
        let client: MockHealthClient
        let journal = MemoryHealthJournal()
        let defaults = InMemoryUserDefaults()
        let now: Date
        lazy var controller = relaunch()

        init(now: Date, client: MockHealthClient? = nil) { self.now = now; self.client = client ?? MockHealthClient() }
        func relaunch() -> CaffeineHealthController {
            CaffeineHealthController(client: client, journal: journal, defaults: defaults, now: { self.now })
        }
    }
}

// Tests use volatile preferences and an in-memory Health store. Only the explicit file-journal
// test touches disk, beneath its own temporary directory that is removed with defer.
@MainActor
private final class MemoryHealthJournal: CaffeineHealthJournal {
    var records: [CaffeineHealthRecord] = []
    var saveCount = 0
    var failOnSave: Int?
    func load() throws -> [CaffeineHealthRecord] { records }
    func save(_ records: [CaffeineHealthRecord]) throws {
        saveCount += 1
        if saveCount == failOnSave { throw CaffeineHealthError.verificationFailed }
        self.records = records
    }
}

@MainActor
private final class MockHealthClient: CaffeineHealthClient {
    var isAvailable = true
    var canWrite = true
    var samples: [UUID: CaffeineHealthSnapshot] = [:]
    var saveCount = 0
    var failAfterSave = false
    var failingIDs = Set<UUID>()
    var failRemoval = false
    var suspendsSave = false
    var saveGate: CheckedContinuation<Void, Never>?
    var afterEmptyQuery: (() -> Void)?
    var beforeSave: (() -> Void)?
    func requestAuthorization() async throws {}
    func current(drinkID: UUID) async throws -> CaffeineHealthSnapshot? {
        let value = samples[drinkID]
        if value == nil { let hook = afterEmptyQuery; afterEmptyQuery = nil; hook?() }
        return value
    }
    func save(_ snapshot: CaffeineHealthSnapshot) async throws {
        saveCount += 1
        if failingIDs.contains(snapshot.drinkID) { throw CaffeineHealthError.verificationFailed }
        if suspendsSave { await withCheckedContinuation { saveGate = $0 } }
        let hook = beforeSave
        beforeSave = nil
        hook?()
        if (samples[snapshot.drinkID]?.version ?? 0) < snapshot.version { samples[snapshot.drinkID] = snapshot }
        if failAfterSave { throw CaffeineHealthError.verificationFailed }
    }
    func remove(drinkID: UUID, throughVersion: Int64) async throws {
        if failRemoval { throw CaffeineHealthError.verificationFailed }
        if (samples[drinkID]?.version ?? 0) <= throughVersion { samples.removeValue(forKey: drinkID) }
    }
}
