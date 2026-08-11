import Foundation

// V3 stores exact achievement instances. Raw strings preserve identifiers introduced by a newer
// app, while the versioned envelope makes interrupted V1/V2 upgrades repairable and idempotent.
nonisolated struct AchievementNotificationHistoryDocument: Codable, Equatable, Sendable {
    static let currentVersion = 3

    var version: Int
    var handledIdentities: [AchievementNotificationIdentity]
}

nonisolated struct AchievementNotificationIdentity: Codable, Hashable, Sendable {
    static let globalScopeRawValue = "global"
    static let brandScopeRawValue = "brand"
    static let legacyUnscopedRawValue = "legacy-unscoped"

    let achievementIDRaw: String
    let scopeRaw: String
    let brandIDRaw: String?

    init(achievementIDRaw: String, scopeRaw: String, brandIDRaw: String?) {
        self.achievementIDRaw = achievementIDRaw
        self.scopeRaw = scopeRaw
        self.brandIDRaw = brandIDRaw
    }

    static func global(achievementIDRaw: String) -> Self {
        Self(achievementIDRaw: achievementIDRaw, scopeRaw: globalScopeRawValue, brandIDRaw: nil)
    }

    static func brand(achievementIDRaw: String, brandID: BrandID) -> Self {
        Self(
            achievementIDRaw: achievementIDRaw,
            scopeRaw: brandScopeRawValue,
            brandIDRaw: brandID.rawValue
        )
    }

    static func legacyUnscoped(achievementIDRaw: String) -> Self {
        Self(
            achievementIDRaw: achievementIDRaw,
            scopeRaw: legacyUnscopedRawValue,
            brandIDRaw: nil
        )
    }

    init(instanceID: AchievementInstanceID) {
        switch instanceID.scope {
        case .global:
            self = .global(achievementIDRaw: instanceID.achievementID.rawValue)
        case .brand(let brandID):
            self = .brand(achievementIDRaw: instanceID.achievementID.rawValue, brandID: brandID)
        }
    }

    var instanceID: AchievementInstanceID? {
        guard let achievementID = AchievementID(rawValue: achievementIDRaw) else { return nil }
        switch scopeRaw {
        case Self.globalScopeRawValue where brandIDRaw == nil:
            return AchievementInstanceID(achievementID: achievementID, scope: .global)
        case Self.brandScopeRawValue:
            guard let brandIDRaw, !brandIDRaw.isEmpty else { return nil }
            return AchievementInstanceID(
                achievementID: achievementID,
                scope: .brand(BrandID(rawValue: brandIDRaw))
            )
        default:
            return nil
        }
    }

    static func canonicalLegacyIdentity(achievementIDRaw: String) -> Self {
        guard let achievementID = AchievementID(rawValue: achievementIDRaw) else {
            return .legacyUnscoped(achievementIDRaw: achievementIDRaw)
        }
        switch achievementID.definitionScope {
        case .global:
            return .global(achievementIDRaw: achievementIDRaw)
        case .reusablePerBrand:
            // Builds between Red Bull tracking and #49 still evaluated reusable rules over one
            // combined array. The raw history cannot prove which brand supplied the evidence, so
            // retain that ambiguity and suppress replay without asserting false provenance.
            return .legacyUnscoped(achievementIDRaw: achievementIDRaw)
        case .brandSpecific(let brandID):
            return .brand(achievementIDRaw: achievementIDRaw, brandID: brandID)
        }
    }
}

final class AchievementNotificationHistory {
    private let defaults: UserDefaults
    private let versionKey: String
    private let legacyHandledKey: String
    private let documentKey: String

    init(
        defaults: UserDefaults = SippedProcessDefaults.current,
        keyPrefix: String = "achievementNotifications.history"
    ) {
        // Production still resolves to .standard, while Debug UI automation receives its named
        // session suite before migration can persist any notification-history metadata.
        self.defaults = defaults
        versionKey = "\(keyPrefix).version"
        legacyHandledKey = "\(keyPrefix).handledIDs"
        documentKey = "\(keyPrefix).document"
        migrateToCurrentVersion()
    }

    static func migrateLegacyDocumentIfNeeded(
        defaults: UserDefaults = SippedProcessDefaults.current,
        keyPrefix: String = "achievementNotifications.history"
    ) {
        _ = AchievementNotificationHistory(defaults: defaults, keyPrefix: keyPrefix)
    }

    var handledIdentities: Set<AchievementNotificationIdentity> {
        Set(loadDocument()?.handledIdentities ?? [])
    }

    var handledIDs: Set<AchievementID> {
        Set(handledIdentities.compactMap { AchievementID(rawValue: $0.achievementIDRaw) })
    }

    var handledAchievementIDRawValues: Set<String> {
        Set(handledIdentities.map(\.achievementIDRaw))
            .union(defaults.stringArray(forKey: legacyHandledKey) ?? [])
    }

    var backupDocument: AchievementNotificationHistoryDocument {
        AchievementNotificationHistoryDocument(
            version: AchievementNotificationHistoryDocument.currentVersion,
            handledIdentities: handledIdentities.sorted(by: Self.precedes)
        )
    }

    func mergeBackupDocument(_ imported: AchievementNotificationHistoryDocument) throws {
        let validated = try Self.validatedBackupDocument(imported)
        try persistBackupDocument(
            identities: handledIdentities.union(validated.handledIdentities)
        )
    }

    func replaceWithBackupDocument(_ imported: AchievementNotificationHistoryDocument) throws {
        let validated = try Self.validatedBackupDocument(imported)
        try persistBackupDocument(identities: Set(validated.handledIdentities))
    }

    func contains(_ instanceID: AchievementInstanceID) -> Bool {
        let identities = handledIdentities
        return identities.contains(AchievementNotificationIdentity(instanceID: instanceID))
            || identities.contains(.legacyUnscoped(
                achievementIDRaw: instanceID.achievementID.rawValue
            ))
    }

    func markHandled(_ instanceIDs: Set<AchievementInstanceID>) {
        guard !instanceIDs.isEmpty else { return }
        let combined = handledIdentities.union(instanceIDs.map(AchievementNotificationIdentity.init))
        persistDocument(identities: combined)
        // Do not append V3 instances to the V1 raw array. Doing so would turn a Red Bull instance
        // into Monster evidence the next time the migration recovery path runs.
    }

    private func migrateToCurrentVersion() {
        let legacyRawValues = Set(defaults.stringArray(forKey: legacyHandledKey) ?? [])
        let existingDocument = loadDocument()

        if existingDocument?.version == AchievementNotificationHistoryDocument.currentVersion {
            // The document is canonical. Repair only a marker write interrupted after publication.
            defaults.set(AchievementNotificationHistoryDocument.currentVersion, forKey: versionKey)
            return
        }

        let existingIdentities = Set(existingDocument?.handledIdentities ?? [])
        let migrated = Self.canonicaliseV2(
            identities: existingIdentities,
            legacyRawValues: legacyRawValues
        )
        persistDocument(identities: migrated)
    }

    private static func canonicaliseV2(
        identities: Set<AchievementNotificationIdentity>,
        legacyRawValues: Set<String>
    ) -> Set<AchievementNotificationIdentity> {
        var result: Set<AchievementNotificationIdentity> = []

        for rawValue in legacyRawValues {
            result.insert(.canonicalLegacyIdentity(achievementIDRaw: rawValue))
        }

        for identity in identities {
            guard let achievementID = AchievementID(rawValue: identity.achievementIDRaw) else {
                // Unknown and malformed V2 values are opaque data. Keeping their exact tuple is
                // lossless and never treats them as a wildcard for a known scoped instance.
                result.insert(identity)
                continue
            }

            switch achievementID.definitionScope {
            case .global:
                result.insert(.global(achievementIDRaw: achievementID.rawValue))
            case .reusablePerBrand:
                if legacyRawValues.contains(achievementID.rawValue) {
                    result.insert(.legacyUnscoped(achievementIDRaw: achievementID.rawValue))
                    // A document-only non-Monster tuple is exact evidence and remains useful for
                    // inspection even though the compatibility marker already prevents replay.
                    if identity.scopeRaw == AchievementNotificationIdentity.brandScopeRawValue,
                       let brandIDRaw = identity.brandIDRaw,
                       brandIDRaw != BrandID.monsterEnergy.rawValue,
                       !brandIDRaw.isEmpty {
                        result.insert(.brand(
                            achievementIDRaw: achievementID.rawValue,
                            brandID: BrandID(rawValue: brandIDRaw)
                        ))
                    }
                    continue
                }
                if identity.scopeRaw == AchievementNotificationIdentity.brandScopeRawValue,
                   let brandIDRaw = identity.brandIDRaw, !brandIDRaw.isEmpty {
                    result.insert(.brand(
                        achievementIDRaw: achievementID.rawValue,
                        brandID: BrandID(rawValue: brandIDRaw)
                    ))
                } else {
                    // V2 synthesised a global partner for every legacy ID. If the raw recovery
                    // array was lost after the document write, that global tuple still proves the
                    // original Monster instance and must not replay.
                    result.insert(.legacyUnscoped(achievementIDRaw: achievementID.rawValue))
                }
            case .brandSpecific(let requiredBrandID):
                result.insert(.brand(
                    achievementIDRaw: achievementID.rawValue,
                    brandID: requiredBrandID
                ))
            }
        }
        return result
    }

    private func persistDocument(identities: Set<AchievementNotificationIdentity>) {
        let sorted = identities.sorted(by: Self.precedes)
        let document = AchievementNotificationHistoryDocument(
            version: AchievementNotificationHistoryDocument.currentVersion,
            handledIdentities: sorted
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(document) else { return }

        // Publish the self-contained document first and the marker last. A process interruption
        // between them is repaired without broadening or duplicating identities.
        defaults.set(data, forKey: documentKey)
        defaults.set(AchievementNotificationHistoryDocument.currentVersion, forKey: versionKey)
    }

    private func persistBackupDocument(
        identities: Set<AchievementNotificationIdentity>
    ) throws {
        let document = AchievementNotificationHistoryDocument(
            version: AchievementNotificationHistoryDocument.currentVersion,
            handledIdentities: identities.sorted(by: Self.precedes)
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(document)
        defaults.set(data, forKey: documentKey)
        defaults.set(AchievementNotificationHistoryDocument.currentVersion, forKey: versionKey)
        guard loadDocument() == document,
              defaults.integer(forKey: versionKey) == document.version else {
            throw AchievementNotificationHistoryBackupError.verificationFailed
        }
    }

    private func loadDocument() -> AchievementNotificationHistoryDocument? {
        guard let data = defaults.data(forKey: documentKey) else { return nil }
        return try? JSONDecoder().decode(AchievementNotificationHistoryDocument.self, from: data)
    }

    nonisolated private static func precedes(
        _ lhs: AchievementNotificationIdentity,
        _ rhs: AchievementNotificationIdentity
    ) -> Bool {
        if lhs.achievementIDRaw != rhs.achievementIDRaw {
            return lhs.achievementIDRaw < rhs.achievementIDRaw
        }
        if lhs.scopeRaw != rhs.scopeRaw { return lhs.scopeRaw < rhs.scopeRaw }
        return (lhs.brandIDRaw ?? "") < (rhs.brandIDRaw ?? "")
    }

    nonisolated static func validatedBackupDocument(
        _ document: AchievementNotificationHistoryDocument
    ) throws -> AchievementNotificationHistoryDocument {
        guard document.version == AchievementNotificationHistoryDocument.currentVersion else {
            throw AchievementNotificationHistoryBackupError.unsupportedVersion(document.version)
        }
        for identity in document.handledIdentities {
            guard !identity.achievementIDRaw.isEmpty else {
                throw AchievementNotificationHistoryBackupError.invalidIdentity
            }
            switch identity.scopeRaw {
            case AchievementNotificationIdentity.globalScopeRawValue,
                 AchievementNotificationIdentity.legacyUnscopedRawValue:
                guard identity.brandIDRaw == nil else {
                    throw AchievementNotificationHistoryBackupError.invalidIdentity
                }
            case AchievementNotificationIdentity.brandScopeRawValue:
                guard let brandIDRaw = identity.brandIDRaw, !brandIDRaw.isEmpty else {
                    throw AchievementNotificationHistoryBackupError.invalidIdentity
                }
            default:
                throw AchievementNotificationHistoryBackupError.invalidIdentity
            }
        }
        return document
    }
}

nonisolated enum AchievementNotificationHistoryBackupError: LocalizedError, Equatable {
    case unsupportedVersion(Int)
    case invalidIdentity
    case verificationFailed

    var errorDescription: String? {
        switch self {
        case .unsupportedVersion(let version):
            "This backup uses unsupported achievement history version \(version)."
        case .invalidIdentity:
            "This backup contains an invalid achievement notification identity."
        case .verificationFailed:
            "Sipped could not verify the restored achievement notification history."
        }
    }
}

@MainActor
final class AchievementUnlockTracker {
    private let history: AchievementNotificationHistory
    private var previousUnlockedIDs: Set<AchievementInstanceID>?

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
            history.markHandled(unlockedIDs)
            self.previousUnlockedIDs = unlockedIDs
            return []
        }

        let transitionedIDs = unlockedIDs.subtracting(previousUnlockedIDs)
        self.previousUnlockedIDs = unlockedIDs
        let eligibleIDs = transitionedIDs.filter { !history.contains($0) }

        // Mark first so scheduling errors, disabled preferences or later presentation changes can
        // never replay a real unlock.
        history.markHandled(transitionedIDs)
        return unlocked.filter { eligibleIDs.contains($0.id) }
    }

    func rebaseline(_ snapshot: AchievementSnapshot) {
        let unlockedIDs = Set(snapshot.achievements.filter(\.isUnlocked).map(\.id))
        history.markHandled(unlockedIDs)
        previousUnlockedIDs = unlockedIDs
    }
}
