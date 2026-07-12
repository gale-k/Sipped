import Foundation

// The document stores raw achievement identity instead of an enum so identifiers introduced by a newer app survive
// a migration through this version. Issue #49 can add scoped identities without changing the document envelope.
struct AchievementNotificationHistoryDocument: Codable, Equatable, Sendable {
    static let currentVersion = 2

    var version: Int
    var handledIdentities: [AchievementNotificationIdentity]
}

// V1 did not distinguish global and per-brand achievement instances. Migration writes explicit
// global and Monster identities so old unlocks stay silent without suppressing future Red Bull ones.
struct AchievementNotificationIdentity: Codable, Hashable, Sendable {
    static let globalScopeRawValue = "global"
    static let brandScopeRawValue = "brand"

    let achievementIDRaw: String
    let scopeRaw: String
    let brandIDRaw: String?

    static func global(achievementIDRaw: String) -> Self {
        Self(
            achievementIDRaw: achievementIDRaw,
            scopeRaw: globalScopeRawValue,
            brandIDRaw: nil
        )
    }

    static func brand(achievementIDRaw: String, brandID: BrandID) -> Self {
        Self(
            achievementIDRaw: achievementIDRaw,
            scopeRaw: brandScopeRawValue,
            brandIDRaw: brandID.rawValue
        )
    }

    static func migratedV1Identities(achievementIDRaw: String) -> Set<Self> {
        // #49 can select the applicable identity when each rule gains its final scope. Emitting
        // both retains global history and records the only proven legacy brand provenance.
        [
            .global(achievementIDRaw: achievementIDRaw),
            .brand(achievementIDRaw: achievementIDRaw, brandID: .monsterEnergy),
        ]
    }
}

// Persistence is versioned so future identifier migrations can be introduced without replaying old unlocks.
final class AchievementNotificationHistory {
    private let defaults: UserDefaults
    private let versionKey: String
    private let legacyHandledKey: String
    private let documentKey: String

    init(defaults: UserDefaults = .standard, keyPrefix: String = "achievementNotifications.history") {
        self.defaults = defaults
        versionKey = "\(keyPrefix).version"
        legacyHandledKey = "\(keyPrefix).handledIDs"
        documentKey = "\(keyPrefix).document"
        migrateToCurrentVersion()
    }

    static func migrateLegacyDocumentIfNeeded(
        defaults: UserDefaults = .standard,
        keyPrefix: String = "achievementNotifications.history"
    ) {
        // Constructing the versioned store performs the same idempotent repair used by ordinary
        // tracker initialisation, without posting or scheduling any notification.
        _ = AchievementNotificationHistory(defaults: defaults, keyPrefix: keyPrefix)
    }

    var handledIDs: Set<AchievementID> {
        Set(handledAchievementIDRawValues.compactMap(AchievementID.init(rawValue:)))
    }

    var handledAchievementIDRawValues: Set<String> {
        // The legacy array remains a recovery source if writing or decoding the v2 document ever fails. Taking the
        // union also makes the transition safe if an interrupted migration persisted only one representation.
        let legacyRawValues = Set(defaults.stringArray(forKey: legacyHandledKey) ?? [])
        let documentRawValues = Set(loadDocument()?.handledIdentities.map(\.achievementIDRaw) ?? [])
        return legacyRawValues.union(documentRawValues)
    }

    func markHandled(_ ids: Set<AchievementID>) {
        guard !ids.isEmpty else { return }
        let legacyRawValues = Set(defaults.stringArray(forKey: legacyHandledKey) ?? [])
            .union(ids.map(\.rawValue))

        // Keep V1's raw array in sync so recovery remains lossless and existing callers can keep using AchievementID.
        defaults.set(legacyRawValues.sorted(), forKey: legacyHandledKey)
        persistDocument(with: legacyRawValues)
    }

    private func migrateToCurrentVersion() {
        // Merge both representations on every initialisation. Repeating this work is intentional: it repairs a write
        // interrupted between the canonical document and the version marker without creating duplicate identities.
        let legacyRawValues = Set(defaults.stringArray(forKey: legacyHandledKey) ?? [])
        defaults.set(legacyRawValues.sorted(), forKey: legacyHandledKey)
        // Document-only scoped identities remain scoped. Treating their raw IDs as V1 input would
        // broaden a future Red Bull instance into global and Monster notification history.
        persistDocument(with: legacyRawValues)
    }

    private func persistDocument(with rawValues: Set<String>) {
        let existingIdentities = Set(loadDocument()?.handledIdentities ?? [])
        let migratedIdentities = rawValues.reduce(into: Set<AchievementNotificationIdentity>()) {
            identities, rawValue in
            identities.formUnion(
                AchievementNotificationIdentity.migratedV1Identities(
                    achievementIDRaw: rawValue
                )
            )
        }
        let combinedIdentities = existingIdentities.union(migratedIdentities).sorted { lhs, rhs in
            // Deterministic ordering keeps repeated migrations byte-stable and makes the local document inspectable.
            if lhs.achievementIDRaw != rhs.achievementIDRaw {
                return lhs.achievementIDRaw < rhs.achievementIDRaw
            }
            if lhs.scopeRaw != rhs.scopeRaw {
                return lhs.scopeRaw < rhs.scopeRaw
            }
            return (lhs.brandIDRaw ?? "") < (rhs.brandIDRaw ?? "")
        }
        let document = AchievementNotificationHistoryDocument(
            version: AchievementNotificationHistoryDocument.currentVersion,
            handledIdentities: combinedIdentities
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(document) else { return }

        // Publish the self-contained document first and the marker last. If the process stops between these writes,
        // the next initialisation merges the retained V1 array into the partial V2 state and completes idempotently.
        defaults.set(data, forKey: documentKey)
        defaults.set(AchievementNotificationHistoryDocument.currentVersion, forKey: versionKey)
    }

    private func loadDocument() -> AchievementNotificationHistoryDocument? {
        guard let data = defaults.data(forKey: documentKey) else { return nil }
        return try? JSONDecoder().decode(AchievementNotificationHistoryDocument.self, from: data)
    }
}

@MainActor
final class AchievementUnlockTracker {
    private let history: AchievementNotificationHistory
    private var previousUnlockedIDs: Set<AchievementID>?

    init(history: AchievementNotificationHistory) {
        self.history = history
    }

    convenience init() {
        self.init(history: AchievementNotificationHistory())
    }

    func newlyEligibleAchievements(in snapshot: AchievementSnapshot) -> [Achievement] {
        let unlocked = snapshot.achievements.filter(\.isUnlocked)
        let unlockedIDs = Set(unlocked.map(\.id))

        guard let previousUnlockedIDs else {
            // The first snapshot is an upgrade/launch baseline and must never produce retroactive notifications.
            history.markHandled(unlockedIDs)
            self.previousUnlockedIDs = unlockedIDs
            return []
        }

        let transitionedIDs = unlockedIDs.subtracting(previousUnlockedIDs)
        self.previousUnlockedIDs = unlockedIDs
        let eligibleIDs = transitionedIDs.subtracting(history.handledIDs)

        // Mark first so scheduling errors, disabled preferences, or later relocking can never replay an unlock.
        history.markHandled(transitionedIDs)
        return unlocked.filter { eligibleIDs.contains($0.id) }
    }

    func rebaseline(_ snapshot: AchievementSnapshot) {
        // Imports and restores update achievement truth while deliberately suppressing notification events.
        let unlockedIDs = Set(snapshot.achievements.filter(\.isUnlocked).map(\.id))
        history.markHandled(unlockedIDs)
        previousUnlockedIDs = unlockedIDs
    }
}
