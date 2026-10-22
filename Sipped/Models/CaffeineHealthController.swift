import Combine
import Foundation

// One controller serialises user actions and journals their exact payload before HealthKit is
// touched. Re-entering a screen, launching, restoring or receiving iCloud changes never writes.
@MainActor
final class CaffeineHealthController: ObservableObject {
    static let enabledKey = "appleHealthCaffeineEnabledOnThisDevice"
    static let automaticKey = "appleHealthAutoLogNewCansOnThisDevice"
    static let shared = makeLive()

    @Published private(set) var records: [CaffeineHealthRecord] = []
    @Published private(set) var isBusy = false
    @Published private(set) var isEnabled: Bool
    @Published private(set) var automaticallyLogsNewCans: Bool
    @Published private(set) var storageError: String?
    let client: any CaffeineHealthClient
    private let journal: any CaffeineHealthJournal
    private let defaults: UserDefaults
    private let now: () -> Date

    init(client: any CaffeineHealthClient, journal: any CaffeineHealthJournal,
         defaults: UserDefaults, now: @escaping () -> Date = Date.init) {
        self.client = client
        self.journal = journal
        self.defaults = defaults
        self.now = now
        isEnabled = defaults.bool(forKey: Self.enabledKey)
        automaticallyLogsNewCans = defaults.bool(forKey: Self.automaticKey)
        do { records = try journal.load() }
        catch { storageError = "Health recovery history could not be opened: \(error.localizedDescription)" }
    }

    func record(for id: UUID) -> CaffeineHealthRecord? { records.first { $0.id == id } }

    func setEnabled(_ enabled: Bool) async throws {
        guard !isBusy else { throw CaffeineHealthError.busy }
        if enabled {
            guard client.isAvailable else { throw CaffeineHealthError.unavailable }
            isBusy = true
            defer { isBusy = false }
            try await client.requestAuthorization()
            guard client.canWrite else { throw CaffeineHealthError.permissionDenied }
        }
        // This key is not in the portable-preference allowlist. Disabling never erases samples.
        defaults.set(enabled, forKey: Self.enabledKey)
        isEnabled = enabled
        if !enabled {
            // Re-enabling Health later must not silently restore automatic logging consent.
            defaults.set(false, forKey: Self.automaticKey)
            automaticallyLogsNewCans = false
        }
    }

    func setAutomaticLogging(_ enabled: Bool) throws {
        guard !isBusy else { throw CaffeineHealthError.busy }
        if enabled { try requireReady() }
        defaults.set(enabled, forKey: Self.automaticKey)
        automaticallyLogsNewCans = enabled
    }

    // This entry point is called only after the new-can form commits successfully. Returning an
    // error result lets the form report a Health failure without undoing the saved drink.
    func logNewCanIfEnabled(_ request: CaffeineHealthExportRequest) async -> CaffeineHealthExportResult? {
        guard isEnabled, automaticallyLogsNewCans, request.status == .drank else { return nil }
        do { return try await exportNewEntries([request], confirmed: true).first }
        catch { return CaffeineHealthExportResult(id: request.id, outcome: .failed(error.localizedDescription)) }
    }

    func exportNewEntries(_ requests: [CaffeineHealthExportRequest], confirmed: Bool) async throws -> [CaffeineHealthExportResult] {
        try requireReady()
        guard confirmed else { throw CaffeineHealthError.invalidReview }
        isBusy = true
        defer { isBusy = false }
        var results: [CaffeineHealthExportResult] = []
        var visited = Set<UUID>()
        for request in requests where visited.insert(request.id).inserted {
            do {
                try validate(request)
                // Batch/automatic actions add only unreviewed records. They cannot silently
                // correct existing samples or recreate a user's previous Health-side deletion.
                if let record = record(for: request.id) {
                    results.append(.init(id: request.id, outcome: record.needsRetry ? .needsReview : .alreadyReviewed))
                    continue
                }
                if let existing = try await client.current(drinkID: request.id) {
                    try persist(CaffeineHealthRecord(drinkName: request.drinkName, snapshot: existing, phase: .saved))
                    results.append(.init(id: request.id, outcome: .alreadyReviewed))
                    continue
                }
                try await saveReviewed(request, existing: nil, addOnly: true)
                results.append(.init(id: request.id, outcome: request.milligrams == 0 ? .zero : .saved))
            } catch CaffeineHealthError.newerChange {
                // A concurrent creation was retained and its actual receipt was persisted.
                results.append(.init(id: request.id, outcome: .alreadyReviewed))
            } catch {
                // One denied/failed entry does not erase earlier successes or hide later results.
                results.append(.init(id: request.id, outcome: .failed(error.localizedDescription)))
            }
        }
        return results
    }

    func submit(drinkID: UUID, drinkName: String, status: CanStatus, milligrams: Int,
                consumedAt: Date, timeZoneIdentifier: String, source: String,
                confirmed: Bool) async throws {
        try requireReady()
        let request = CaffeineHealthExportRequest(id: drinkID, drinkName: drinkName, status: status,
            milligrams: milligrams, consumedAt: consumedAt, timeZoneIdentifier: timeZoneIdentifier, source: source)
        guard confirmed else { throw CaffeineHealthError.invalidReview }
        try validate(request)
        guard record(for: drinkID)?.needsRetry != true else { throw CaffeineHealthError.pendingOperation }
        isBusy = true
        defer { isBusy = false }
        // Only this app's sample is queried, so a fresh device reconciles identity before export.
        let existing = try await client.current(drinkID: drinkID)
        try await saveReviewed(request, existing: existing)
    }

    private func validate(_ request: CaffeineHealthExportRequest) throws {
        guard request.status == .drank, NutritionMetric.caffeine.isValid(request.milligrams),
              request.consumedAt.timeIntervalSince1970.isFinite, request.consumedAt <= now(),
              TimeZone(identifier: request.timeZoneIdentifier) != nil else { throw CaffeineHealthError.invalidReview }
    }

    private func saveReviewed(_ request: CaffeineHealthExportRequest, existing: CaffeineHealthSnapshot?, addOnly: Bool = false) async throws {
        try requireWritePermission()
        let previous = max(existing?.version ?? 0, record(for: request.id)?.snapshot.version ?? 0)
        let snapshot = CaffeineHealthSnapshot(drinkID: request.id, milligrams: request.milligrams,
            consumedAt: request.consumedAt, timeZoneIdentifier: request.timeZoneIdentifier, source: request.source,
            version: addOnly ? CaffeineHealthSnapshot.initialVersion : try CaffeineHealthSnapshot.nextVersion(now: now(), previous: previous))
        let pending = CaffeineHealthRecord(drinkName: request.drinkName, snapshot: snapshot, phase: .pendingSave,
            removalCutoffVersion: request.milligrams == 0 ? (existing?.version ?? 0) : nil)
        try persist(pending)
        try await complete(pending)
    }

    func retry(drinkID: UUID) async throws {
        try requireReady()
        guard let pending = record(for: drinkID), pending.needsRetry else { return }
        isBusy = true
        defer { isBusy = false }
        // Never regenerate the version or payload during recovery, even after a relaunch.
        try await complete(pending)
    }

    func remove(drinkID: UUID) async throws {
        try requireReady()
        guard var pending = record(for: drinkID) else { return }
        isBusy = true
        defer { isBusy = false }
        let existing = try await client.current(drinkID: drinkID)
        let version = try CaffeineHealthSnapshot.nextVersion(now: now(),
            previous: max(existing?.version ?? 0, pending.snapshot.version))
        let previous = pending.snapshot
        pending.snapshot = CaffeineHealthSnapshot(drinkID: drinkID, milligrams: previous.milligrams,
            consumedAt: previous.consumedAt, timeZoneIdentifier: previous.timeZoneIdentifier,
            source: previous.source, version: version)
        pending.removalCutoffVersion = existing?.version ?? 0
        // Explicit removal may supersede an unfinished save. The retained identity still finds
        // the original sample if Health saved it before Sipped could record its completion.
        pending.phase = .pendingRemoval
        try persist(pending)
        try await complete(pending)
    }

    func refresh(drinkID: UUID, drinkName: String) async throws {
        guard !isBusy else { throw CaffeineHealthError.busy }
        guard client.isAvailable else { throw CaffeineHealthError.unavailable }
        guard storageError == nil else { throw CaffeineHealthError.verificationFailed }
        isBusy = true
        defer { isBusy = false }
        let current = try await client.current(drinkID: drinkID)
        // Observation cannot discard a pending user operation or recreate a Health-side deletion.
        guard record(for: drinkID)?.needsRetry != true else { return }
        if let current {
            try persist(CaffeineHealthRecord(drinkName: drinkName, snapshot: current, phase: .saved))
        } else if var previous = record(for: drinkID), previous.phase == .saved {
            previous.phase = .missing
            try persist(previous)
        }
    }

    private func requireReady() throws {
        guard !isBusy else { throw CaffeineHealthError.busy }
        guard storageError == nil else { throw CaffeineHealthError.verificationFailed }
        try requireWritePermission()
    }

    private func requireWritePermission() throws {
        guard client.isAvailable else { throw CaffeineHealthError.unavailable }
        guard isEnabled else { throw CaffeineHealthError.disabled }
        guard client.canWrite else { throw CaffeineHealthError.permissionDenied }
    }

    private func complete(_ pending: CaffeineHealthRecord) async throws {
        try requireWritePermission()
        var finished = pending
        var keptAnotherChange = false
        if pending.phase == .pendingRemoval || pending.snapshot.milligrams == 0 {
            // Bound the deletion itself so a newer correction arriving after an earlier query
            // is protected, including when an old zero/removal operation is retried.
            guard let cutoff = pending.removalCutoffVersion else { throw CaffeineHealthError.verificationFailed }
            try await client.remove(drinkID: pending.id, throughVersion: cutoff)
            if let current = try await client.current(drinkID: pending.id) {
                guard current.version > cutoff else { throw CaffeineHealthError.verificationFailed }
                finished.snapshot = current
                finished.phase = .saved
                keptAnotherChange = true
            } else {
                finished.phase = pending.phase == .pendingRemoval ? .removed : .zero
            }
        } else {
            let current = try await client.current(drinkID: pending.id)
            // An identical already-saved version is the crash-recovery success case. A newer
            // version from another device wins; show its actual values instead of claiming ours.
            if let current, current.version >= pending.snapshot.version, current != pending.snapshot {
                finished.snapshot = current
                keptAnotherChange = true
            } else if current != pending.snapshot {
                try requireWritePermission()
                try await client.save(pending.snapshot)
                guard let verified = try await client.current(drinkID: pending.id),
                      verified.version >= pending.snapshot.version else {
                    throw CaffeineHealthError.verificationFailed
                }
                finished.snapshot = verified
                keptAnotherChange = verified != pending.snapshot
            }
            finished.phase = .saved
        }
        // If this atomic write fails, the durable pending record remains retryable. The UI
        // cannot report success simply because the Health call completed successfully.
        try persist(finished)
        if keptAnotherChange { throw CaffeineHealthError.newerChange }
    }

    private func persist(_ record: CaffeineHealthRecord) throws {
        var next = records.filter { $0.id != record.id }
        next.append(record)
        try journal.save(next)
        records = next
    }

    private static func makeLive() -> CaffeineHealthController {
        let base = URL.applicationSupportDirectory.appendingPathComponent("AppleHealthCaffeine", isDirectory: true)
        #if DEBUG
        if SippedUITestConfiguration.isActive {
            // Every UI-test process uses a file-backed fake, including permission-denied cases.
            // No fixture can request permission or write to the simulator's real Health store.
            let root = URL.temporaryDirectory.appendingPathComponent("SippedHealthUITests", isDirectory: true)
                .appendingPathComponent(SippedProcessDefaults.uiTestSessionID, isDirectory: true)
            return CaffeineHealthController(client: CaffeineHealthFixtureClient(root: root),
                journal: CaffeineHealthFileJournal(url: root.appendingPathComponent("journal.json")),
                defaults: SippedProcessDefaults.current)
        }
        if SippedTestHostIsolation.isActive {
            // Hosted tests must explicitly inject clients; the app host never touches Health.
            return CaffeineHealthController(client: UnavailableCaffeineHealthClient(),
                journal: CaffeineHealthFileJournal(url: URL.temporaryDirectory.appendingPathComponent("sipped-unused-health-host.json")),
                defaults: SippedProcessDefaults.current)
        }
        #endif
        #if os(iOS)
        return CaffeineHealthController(client: HealthKitCaffeineClient(),
            journal: CaffeineHealthFileJournal(url: base.appendingPathComponent("journal-v1.json")),
            defaults: SippedProcessDefaults.current)
        #else
        return CaffeineHealthController(client: UnavailableCaffeineHealthClient(),
            journal: CaffeineHealthFileJournal(url: base.appendingPathComponent("journal-v1.json")),
            defaults: SippedProcessDefaults.current)
        #endif
    }
}

#if DEBUG
// A process-persistent UI fixture exercises production journalling and screens without Health
// permissions or health data. It is reachable only through the existing isolated UI-test mode.
private final class CaffeineHealthFixtureClient: CaffeineHealthClient {
    let isAvailable = true
    var canWrite: Bool { ProcessInfo.processInfo.environment["SIPPED_TEST_HEALTH_DENIED"] != "1" }
    private let samples: CaffeineHealthFileJournal

    init(root: URL) { samples = CaffeineHealthFileJournal(url: root.appendingPathComponent("samples.json")) }

    func requestAuthorization() async throws {
        guard canWrite else { throw CaffeineHealthError.permissionDenied }
    }

    func current(drinkID: UUID) async throws -> CaffeineHealthSnapshot? {
        try samples.load().first { $0.id == drinkID }?.snapshot
    }

    func save(_ snapshot: CaffeineHealthSnapshot) async throws {
        var values = try samples.load()
        if let current = values.first(where: { $0.id == snapshot.drinkID }), current.snapshot.version >= snapshot.version { return }
        values.removeAll { $0.id == snapshot.drinkID }
        values.append(CaffeineHealthRecord(drinkName: "Fixture", snapshot: snapshot, phase: .saved))
        try samples.save(values)
    }

    func remove(drinkID: UUID, throughVersion: Int64) async throws {
        try samples.save(samples.load().filter { $0.id != drinkID || $0.snapshot.version > throughVersion })
    }
}
#endif

// Unsupported platforms retain ordinary collection behaviour without loading HealthKit.
struct UnavailableCaffeineHealthClient: CaffeineHealthClient {
    var isAvailable: Bool { false }
    var canWrite: Bool { false }
    func requestAuthorization() async throws { throw CaffeineHealthError.unavailable }
    func current(drinkID: UUID) async throws -> CaffeineHealthSnapshot? { throw CaffeineHealthError.unavailable }
    func save(_ snapshot: CaffeineHealthSnapshot) async throws { throw CaffeineHealthError.unavailable }
    func remove(drinkID: UUID, throughVersion: Int64) async throws { throw CaffeineHealthError.unavailable }
}
