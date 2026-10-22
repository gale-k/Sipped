import Foundation

// Bulk and automatic logging use frozen values from an intentional user save/review. They never
// observe SwiftData imports or reconstruct an operation from changing defaults during a retry.
nonisolated struct CaffeineHealthExportRequest: Identifiable, Sendable {
    let id: UUID
    let drinkName: String
    let status: CanStatus
    let milligrams: Int
    let consumedAt: Date
    let timeZoneIdentifier: String
    let source: String
}

nonisolated struct CaffeineHealthExportResult: Identifiable, Equatable, Sendable {
    enum Outcome: Equatable, Sendable {
        case saved, zero, alreadyReviewed, needsReview, failed(String)
    }

    let id: UUID
    let outcome: Outcome

    var message: String {
        switch outcome {
        case .saved: "Saved to Apple Health"
        case .zero: "Confirmed zero — no Health sample"
        case .alreadyReviewed: "Previously logged or reviewed — existing entry kept"
        case .needsReview: "Unfinished operation — open the entry to retry"
        case .failed(let message): message
        }
    }

    var needsAttention: Bool {
        switch outcome { case .needsReview, .failed: true; default: false }
    }
}

// Health uses a reviewed full-drink amount, independent of Sipped's live nutrition estimates.
// A missing or unsafe source remains missing; explicit zero must never fall through to a default.
nonisolated struct CaffeineHealthSuggestion: Equatable, Sendable {
    let milligrams: Int?
    let source: String

    static func resolve(personal: Int?, edition: Int?, catalogue: Int?, legacy: Int?) -> Self {
        for (value, source) in [
            (personal, "Personal caffeine value"),
            (edition, "Edition setting — estimated total per drink"),
            (catalogue, "Verified catalogue — exact serving size"),
            (legacy, "Legacy brand default — estimate")
        ] {
            if let value {
                return Self(milligrams: NutritionMetric.caffeine.isValid(value) ? value : nil,
                            source: NutritionMetric.caffeine.isValid(value) ? source : "Invalid saved value — enter a reviewed amount")
            }
        }
        return Self(milligrams: nil, source: "Unknown — enter the total caffeine consumed")
    }
}

// This identity is namespaced separately from both backupID and the catalogue product. Two
// physical drinks sharing a legacy backupID still have different immutable syncIDs and samples.
nonisolated struct CaffeineHealthSnapshot: Codable, Equatable, Sendable {
    // HealthKit replaces an existing sync identity only with a strictly greater version. Fresh
    // add-only exports reserve the lowest version, so even a sample arriving during save wins.
    static let initialVersion: Int64 = 1
    let drinkID: UUID
    let milligrams: Int
    let consumedAt: Date
    let timeZoneIdentifier: String
    let source: String
    let version: Int64

    var syncIdentifier: String { Self.syncIdentifier(for: drinkID) }

    static func syncIdentifier(for drinkID: UUID) -> String {
        "gale-k.sipped.caffeine.v1.\(drinkID.uuidString.lowercased())"
    }

    // Wall-clock microseconds order independently reviewed changes across devices; observed
    // Health/journal versions also protect corrections when a device's clock moves backwards.
    static func nextVersion(now: Date, previous: Int64) throws -> Int64 {
        let timestamp = now.timeIntervalSince1970 * 1_000_000
        guard timestamp.isFinite, timestamp >= 0, timestamp < Double(Int64.max - 1),
              previous < Int64.max else { throw CaffeineHealthError.invalidReview }
        return max(Int64(timestamp), previous + 1)
    }
}

nonisolated struct CaffeineHealthRecord: Codable, Equatable, Identifiable, Sendable {
    enum Phase: String, Codable, Sendable {
        case pendingSave, saved, pendingRemoval, removed, zero, missing
    }

    var id: UUID { snapshot.drinkID }
    var drinkName: String
    var snapshot: CaffeineHealthSnapshot
    var phase: Phase
    // Removal targets only the version actually observed before confirmation was journalled.
    // Its newer operation version cannot be the cutoff: a concurrent save may choose that same
    // version while offline or after clock skew, without having seen our pending operation.
    var removalCutoffVersion: Int64? = nil

    var needsRetry: Bool { phase == .pendingSave || phase == .pendingRemoval }
    var statusText: String {
        switch phase {
        case .pendingSave, .pendingRemoval: "Needs attention — unfinished Health operation"
        case .saved: "Saved to Apple Health"
        case .removed: "Removed from Apple Health"
        case .zero: "Confirmed zero — no Health sample"
        case .missing: "No linked sample found on this iPhone"
        }
    }
}

nonisolated enum CaffeineHealthError: LocalizedError {
    case unavailable, disabled, permissionDenied, invalidReview, busy, pendingOperation, verificationFailed, newerChange

    var errorDescription: String? {
        switch self {
        case .unavailable: "Apple Health caffeine logging is available on supported iPhones."
        case .disabled: "Enable Apple Health in Sipped Settings before changing Health entries."
        case .permissionDenied: "Allow Sipped to write Caffeine in the Health app’s app permissions, then try again. Your drink is still saved in Sipped."
        case .invalidReview: "Review a caffeine amount from 0 to 10,000 mg and confirm the consumption date and time."
        case .busy: "Wait for the current Health operation to finish."
        case .pendingOperation: "Retry the unfinished operation before making another change."
        case .verificationFailed: "Health has not confirmed this exact change. Check the entry and retry; Sipped has retained the operation."
        case .newerChange: "Another Health correction was kept. Check the current linked entry and review it before making another change."
        }
    }
}

// Keeping framework access behind this small boundary lets recovery tests model a successful
// Health save followed by a crash, denied permission, and two devices sharing one Health store.
@MainActor
protocol CaffeineHealthClient {
    var isAvailable: Bool { get }
    var canWrite: Bool { get }
    func requestAuthorization() async throws
    func current(drinkID: UUID) async throws -> CaffeineHealthSnapshot?
    func save(_ snapshot: CaffeineHealthSnapshot) async throws
    func remove(drinkID: UUID, throughVersion: Int64) async throws
}

@MainActor
protocol CaffeineHealthJournal {
    func load() throws -> [CaffeineHealthRecord]
    func save(_ records: [CaffeineHealthRecord]) throws
}

// This file is deliberately outside SwiftData, CloudKit and Sipped ZIP backups. A restored
// receipt must not masquerade as proof about the destination phone's Health store.
final class CaffeineHealthFileJournal: CaffeineHealthJournal {
    private struct Document: Codable {
        let formatVersion: Int
        let records: [CaffeineHealthRecord]
    }

    let url: URL
    init(url: URL) { self.url = url }

    func load() throws -> [CaffeineHealthRecord] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let document = try JSONDecoder().decode(Document.self, from: Data(contentsOf: url))
        guard document.formatVersion == 1,
              Set(document.records.map(\.id)).count == document.records.count else {
            throw CaffeineHealthError.verificationFailed
        }
        return document.records
    }

    func save(_ records: [CaffeineHealthRecord]) throws {
        var directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        let data = try JSONEncoder().encode(Document(formatVersion: 1, records: records))
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }
}
