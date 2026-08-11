import Foundation
import SwiftData

// Pack types are part of the public JSON contract, so their raw values must remain stable.
nonisolated enum ExpeditionPackType: String, Codable, CaseIterable, Identifiable, Sendable {
    case country
    case region
    case seasonal
    case limitedEdition
    case discontinued
    case custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .country: "Country"
        case .region: "Region"
        case .seasonal: "Seasonal"
        case .limitedEdition: "Limited Edition"
        case .discontinued: "Discontinued"
        case .custom: "Custom"
        }
    }

    var systemImage: String {
        switch self {
        case .country: "globe.europe.africa.fill"
        case .region: "map.fill"
        case .seasonal: "calendar.badge.clock"
        case .limitedEdition: "sparkles"
        case .discontinued: "archivebox.fill"
        case .custom: "checklist"
        }
    }

    var requiresGeography: Bool {
        self == .country || self == .region
    }
}

// Country flags are derived locally from ISO region codes, keeping pack artwork fully offline.
nonisolated enum ExpeditionCountryFlag {
    static func emoji(for countryName: String?) -> String? {
        guard let countryName else { return nil }
        let normalized = countryName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_GB"))
            .lowercased()
        guard !normalized.isEmpty else { return nil }

        let commonAliases = [
            "uk": "GB", "great britain": "GB", "britain": "GB", "united kingdom": "GB",
            "usa": "US", "u.s.a.": "US", "united states": "US", "united states of america": "US",
            "south korea": "KR", "north korea": "KP", "russia": "RU", "vietnam": "VN"
        ]
        let regionCode: String?
        if let aliasCode = commonAliases[normalized] {
            regionCode = aliasCode
        } else if normalized.count == 2 {
            regionCode = normalized.uppercased()
        } else {
            let englishLocale = Locale(identifier: "en_GB")
            regionCode = Locale.Region.isoRegions.first { region in
                guard let localizedName = englishLocale.localizedString(forRegionCode: region.identifier) else { return false }
                return localizedName.folding(
                    options: [.caseInsensitive, .diacriticInsensitive],
                    locale: englishLocale
                ).lowercased() == normalized
            }?.identifier
        }

        guard let regionCode, regionCode.count == 2 else { return nil }
        let scalars = regionCode.uppercased().unicodeScalars.compactMap { scalar in
            UnicodeScalar(127_397 + scalar.value)
        }
        guard scalars.count == 2 else { return nil }
        return String(String.UnicodeScalarView(scalars))
    }
}

extension SippedSchemaV1 {
// Expedition packs retain their exact V1 persisted shape inside the frozen schema namespace.
@Model
final class ExpeditionPack {
    // The app-owned instance ID permits multiple copies of one public packID and makes ZIP restores idempotent.
    @Attribute(.unique) var instanceID: UUID
    var packID: String
    var packType: ExpeditionPackType
    var title: String
    var countryOrRegion: String?
    var lastUpdated: Date
    var sourceNotes: String
    var customIcon: String?
    var importedAt: Date
    var isActive: Bool

    @Relationship(deleteRule: .cascade, inverse: \SippedSchemaV1.ExpeditionItem.pack)
    var items: [SippedSchemaV1.ExpeditionItem] = []

    init(
        instanceID: UUID = UUID(),
        packID: String,
        packType: ExpeditionPackType,
        title: String,
        countryOrRegion: String?,
        lastUpdated: Date,
        sourceNotes: String,
        customIcon: String? = nil,
        importedAt: Date = .now,
        isActive: Bool = false,
        items: [SippedSchemaV1.ExpeditionItem] = []
    ) {
        self.instanceID = instanceID
        self.packID = packID
        self.packType = packType
        self.title = title
        self.countryOrRegion = countryOrRegion
        self.lastUpdated = lastUpdated
        self.sourceNotes = sourceNotes
        self.customIcon = customIcon
        self.importedAt = importedAt
        self.isActive = isActive
        self.items = items
    }
}
}

// Runtime expedition queries follow V4; migration and recovery code names V3 explicitly.
typealias ExpeditionPack = SippedSchemaV4.ExpeditionPack

extension SippedSchemaV1 {
// The legacy display-brand field remains untouched until #36 performs evidence-based migration.
@Model
final class ExpeditionItem {
    @Attribute(.unique) var storageID: UUID
    var itemID: String
    var globalDrinkKey: String
    var canonicalName: String
    var brand: String
    var aliases: [String]
    var availability: String
    var rarity: String
    var priority: Int
    var bestStores: [String]
    var itemNotes: String
    // The source position is the final deterministic tie-breaker after status and priority.
    var originalOrder: Int
    var pack: SippedSchemaV1.ExpeditionPack?

    init(
        storageID: UUID = UUID(),
        itemID: String,
        globalDrinkKey: String,
        canonicalName: String,
        brand: String,
        aliases: [String],
        availability: String,
        rarity: String,
        priority: Int,
        bestStores: [String],
        itemNotes: String,
        originalOrder: Int
    ) {
        self.storageID = storageID
        self.itemID = itemID
        self.globalDrinkKey = globalDrinkKey
        self.canonicalName = canonicalName
        self.brand = brand
        self.aliases = aliases
        self.availability = availability
        self.rarity = rarity
        self.priority = priority
        self.bestStores = bestStores
        self.itemNotes = itemNotes
        self.originalOrder = originalOrder
    }
}
}

typealias ExpeditionItem = SippedSchemaV4.ExpeditionItem

nonisolated enum GlobalDrinkAssociationSource: String, Codable, Sendable {
    case automatic
    case manual
    case restored
}

extension SippedSchemaV1 {
// V1 associations keep their free-form key; compatibility code reads structural evidence only.
@Model
final class GlobalDrinkAssociation {
    @Attribute(.unique) var globalDrinkKey: String
    var targetDrinkBackupID: UUID?
    var lastKnownDrinkName: String
    var source: GlobalDrinkAssociationSource
    // Unresolved rows are retained rather than creating a drink during ZIP restore.
    var requiresResolution: Bool
    var updatedAt: Date

    init(
        globalDrinkKey: String,
        targetDrinkBackupID: UUID?,
        lastKnownDrinkName: String,
        source: GlobalDrinkAssociationSource,
        requiresResolution: Bool = false,
        updatedAt: Date = .now
    ) {
        self.globalDrinkKey = globalDrinkKey
        self.targetDrinkBackupID = targetDrinkBackupID
        self.lastKnownDrinkName = lastKnownDrinkName
        self.source = source
        self.requiresResolution = requiresResolution
        self.updatedAt = updatedAt
    }
}
}

typealias GlobalDrinkAssociation = SippedSchemaV4.GlobalDrinkAssociation

// These value types are deliberately independent from SwiftData. Version 2 adds stable brand
// identity while the optional field keeps version 1 documents decodable for evidence-based
// Monster compatibility.
nonisolated struct ExpeditionPackDocument: Codable, Sendable {
    let schemaVersion: Int
    let brandID: BrandID?
    let packID: String
    let packType: ExpeditionPackType
    let title: String
    let countryOrRegion: String?
    let lastUpdated: String
    let sourceNotes: String
    let items: [ExpeditionItemDocument]

    init(
        schemaVersion: Int,
        brandID: BrandID? = nil,
        packID: String,
        packType: ExpeditionPackType,
        title: String,
        countryOrRegion: String?,
        lastUpdated: String,
        sourceNotes: String,
        items: [ExpeditionItemDocument]
    ) {
        self.schemaVersion = schemaVersion
        self.brandID = brandID
        self.packID = packID
        self.packType = packType
        self.title = title
        self.countryOrRegion = countryOrRegion
        self.lastUpdated = lastUpdated
        self.sourceNotes = sourceNotes
        self.items = items
    }
}

nonisolated struct ExpeditionItemDocument: Codable, Sendable {
    let itemID: String
    let globalDrinkKey: String
    let canonicalName: String
    let brand: String
    let aliases: [String]
    let availability: String
    let rarity: String
    let priority: Int
    let bestStores: [String]
    let notes: String
}

// An imported pack keeps its portable source identity separate from the local brand that owns
// the resulting SwiftData records. The confirmation flag lets the preview explain when the user
// is establishing a new one-to-one pairing rather than reusing an existing assignment.
nonisolated struct ExpeditionBrandAssignment: Equatable, Sendable {
    let sourceBrandID: BrandID
    let ownerBrandID: BrandID
    let isNewAssignment: Bool

    init(sourceBrandID: BrandID, ownerBrandID: BrandID, isNewAssignment: Bool) {
        self.sourceBrandID = sourceBrandID
        self.ownerBrandID = ownerBrandID
        self.isNewAssignment = isNewAssignment
    }
}

nonisolated struct ExpeditionImportAnalysis: Identifiable, Sendable {
    let id = UUID()
    let document: ExpeditionPackDocument
    let lastUpdated: Date
    let warnings: [String]

    // Source identity comes from the portable document contract and must never be inferred from
    // the selected local brand's editable display name or UUID-backed owner identity.
    var sourceBrandID: BrandID? {
        if document.schemaVersion == ExpeditionPackParser.currentSchemaVersion {
            // Semantic validation requires every structured key to equal document.brandID. Derive
            // the persisted source from all items as a second fail-closed boundary for direct
            // internal callers that construct an analysis without using the public parser.
            let encodedBrands = document.items.compactMap {
                LegacyBrandCompatibility.structurallyEncodedBrandID(
                    fromGlobalDrinkKey: $0.globalDrinkKey.trimmingCharacters(
                        in: .whitespacesAndNewlines
                    )
                )
            }
            guard !document.items.isEmpty,
                  encodedBrands.count == document.items.count,
                  Set(encodedBrands).count == 1,
                  let encodedBrand = encodedBrands.first,
                  encodedBrand == document.brandID else {
                return nil
            }
            // The original Monster namespace is the sole structural compatibility alias. Keeping
            // this normalisation here matches source identity later reconstructed from stored keys.
            return encodedBrand.rawValue == "monster" ? .monsterEnergy : encodedBrand
        }
        // Version 1 had only display text. It is accepted as Monster exclusively when every
        // structured item key independently proves the original Sipped brand.
        let provenBrands = document.items.compactMap {
            LegacyBrandCompatibility.provenBrandID(fromGlobalDrinkKey: $0.globalDrinkKey)
        }
        guard !document.items.isEmpty,
              provenBrands.count == document.items.count,
              Set(provenBrands).count == 1 else {
            return nil
        }
        return provenBrands[0]
    }

    // Retain the former spelling for callers that have not yet adopted the source/owner
    // terminology. It has always described the incoming pack rather than a local owner.
    var resolvedBrandID: BrandID? { sourceBrandID }
}

// Import work reports value-only phase snapshots so a detached parser or matcher can update the
// UI without carrying SwiftData models across executors. Applying and saving form one atomic,
// deliberately non-cancellable boundary; every earlier phase may be cancelled safely.
nonisolated struct ExpeditionImportProgress: Equatable, Sendable {
    nonisolated enum Phase: String, Sendable {
        case readingFile
        case parsing
        case validating
        case matching
        case applying
        case saving
    }

    let phase: Phase
    let completed: Int
    let total: Int

    var isCancellable: Bool {
        phase != .applying && phase != .saving
    }
}

// Preparation publishes only portable values. The assignment is resolved against a background
// context and is revalidated immediately before commit so a long-lived preview cannot bypass the
// one-source-to-one-owner ledger established by issues #183 and #184.
nonisolated struct PreparedExpeditionImport: Identifiable, Sendable {
    let analysis: ExpeditionImportAnalysis
    let assignment: ExpeditionBrandAssignment

    var id: UUID { analysis.id }
}

nonisolated enum ExpeditionImportError: LocalizedError, Equatable {
    case unreadableFile
    case invalidJSON(String)
    case validation([String])

    var errorDescription: String? {
        switch self {
        case .unreadableFile:
            "The selected JSON file could not be read."
        case .invalidJSON(let detail):
            "Invalid expedition JSON: \(detail)"
        case .validation(let errors):
            errors.joined(separator: "\n")
        }
    }
}

nonisolated enum ExpeditionPackParser {
    static let currentSchemaVersion = 2
    static let supportedSchemaVersions = Set([1, currentSchemaVersion])
    private static let packKeys: Set<String> = [
        "schemaVersion", "brandID", "packID", "packType", "title", "countryOrRegion", "lastUpdated", "sourceNotes", "items"
    ]
    private static let itemKeys: Set<String> = [
        "itemID", "globalDrinkKey", "canonicalName", "brand", "aliases", "availability", "rarity", "priority", "bestStores", "notes"
    ]

    static func analyze(data: Data) throws -> ExpeditionImportAnalysis {
        try analyze(data: data, progress: { _ in })
    }

    static func analyze(
        data: Data,
        progress: @escaping @Sendable (ExpeditionImportProgress) -> Void
    ) throws -> ExpeditionImportAnalysis {
        try Task.checkCancellation()
        progress(ExpeditionImportProgress(phase: .parsing, completed: 0, total: 1))
        let document: ExpeditionPackDocument
        do {
            document = try JSONDecoder().decode(ExpeditionPackDocument.self, from: data)
        } catch {
            throw ExpeditionImportError.invalidJSON(error.localizedDescription)
        }

        try Task.checkCancellation()

        var errors: [String] = []
        var warnings: [String] = unknownKeyWarnings(in: data)
        progress(ExpeditionImportProgress(phase: .parsing, completed: 1, total: 1))
        let trimmedPackID = document.packID.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTitle = document.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let geography = document.countryOrRegion?.trimmingCharacters(in: .whitespacesAndNewlines)

        if !supportedSchemaVersions.contains(document.schemaVersion) {
            errors.append("schemaVersion must be 1 or 2.")
        }
        if document.schemaVersion == currentSchemaVersion {
            if let brandID = document.brandID {
                if brandID.rawValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    errors.append("brandID must not be empty.")
                }
                // V2 pack identity is namespaced by the exact portable brand ID. Matching this
                // documented rule here prevents an unrelated packID from entering persistence.
                if !trimmedPackID.hasPrefix("\(brandID.rawValue):") {
                    errors.append("packID must begin with brandID followed by ':'.")
                }
            } else {
                errors.append("brandID is required for schemaVersion 2.")
            }
        } else if document.brandID != nil {
            errors.append("brandID requires schemaVersion 2.")
        }
        if trimmedPackID.isEmpty { errors.append("packID must not be empty.") }
        if trimmedTitle.isEmpty { errors.append("title must not be empty.") }
        if document.packType.requiresGeography, geography?.isEmpty != false {
            errors.append("countryOrRegion is required for \(document.packType.rawValue) packs.")
        }
        if document.items.isEmpty { errors.append("items must contain at least one drink.") }

        let lastUpdated: Date
        do {
            lastUpdated = try Date(document.lastUpdated, strategy: .iso8601.year().month().day())
        } catch {
            errors.append("lastUpdated must use YYYY-MM-DD.")
            lastUpdated = .distantPast
        }
        if lastUpdated > Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now {
            warnings.append("lastUpdated is in the future.")
        }

        let validationTotal = max(document.items.count, 1)
        progress(ExpeditionImportProgress(
            phase: .validating,
            completed: 0,
            total: validationTotal
        ))
        var itemIDs: Set<String> = []
        var globalKeys: Set<String> = []
        for (index, item) in document.items.enumerated() {
            if index.isMultiple(of: 32) {
                try Task.checkCancellation()
                progress(ExpeditionImportProgress(
                    phase: .validating,
                    completed: index,
                    total: validationTotal
                ))
            }
            let label = "items[\(index)]"
            let itemID = item.itemID.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = item.globalDrinkKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if itemID.isEmpty { errors.append("\(label).itemID must not be empty.") }
            if !itemIDs.insert(itemID).inserted { errors.append("Duplicate itemID '\(itemID)'.") }
            if !isValidGlobalDrinkKey(key) { errors.append("\(label).globalDrinkKey is invalid.") }
            if document.schemaVersion == currentSchemaVersion,
               let documentBrandID = document.brandID,
               let keyBrandID = LegacyBrandCompatibility.structurallyEncodedBrandID(
                   fromGlobalDrinkKey: key
               ),
               keyBrandID != documentBrandID {
                errors.append("\(label).globalDrinkKey belongs to a different brand.")
            }
            if !globalKeys.insert(key).inserted { errors.append("Duplicate globalDrinkKey '\(key)'.") }
            if item.canonicalName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                errors.append("\(label).canonicalName must not be empty.")
            }
            if item.brand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                errors.append("\(label).brand must not be empty.")
            }
            if item.availability.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                errors.append("\(label).availability must not be empty.")
            }
            if item.rarity.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                errors.append("\(label).rarity must not be empty.")
            }
            if !(1...5).contains(item.priority) { errors.append("\(label).priority must be from 1 to 5.") }
            if item.aliases.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                errors.append("\(label).aliases cannot contain blank values.")
            }
            if item.bestStores.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                errors.append("\(label).bestStores cannot contain blank values.")
            }
        }

        guard errors.isEmpty else { throw ExpeditionImportError.validation(errors) }
        progress(ExpeditionImportProgress(
            phase: .validating,
            completed: validationTotal,
            total: validationTotal
        ))
        return ExpeditionImportAnalysis(document: document, lastUpdated: lastUpdated, warnings: warnings)
    }

    static func analyze(at url: URL) throws -> ExpeditionImportAnalysis {
        try analyze(at: url, progress: { _ in })
    }

    static func analyze(
        at url: URL,
        progress: @escaping @Sendable (ExpeditionImportProgress) -> Void
    ) throws -> ExpeditionImportAnalysis {
        try Task.checkCancellation()
        progress(ExpeditionImportProgress(phase: .readingFile, completed: 0, total: 1))
        guard let data = try? Data(contentsOf: url) else { throw ExpeditionImportError.unreadableFile }
        try Task.checkCancellation()
        progress(ExpeditionImportProgress(phase: .readingFile, completed: 1, total: 1))
        return try analyze(data: data, progress: progress)
    }

    private static func isValidGlobalDrinkKey(_ value: String) -> Bool {
        value.range(of: #"^[a-z0-9]+(?:-[a-z0-9]+)*:[a-z0-9]+(?:-[a-z0-9]+)*$"#, options: .regularExpression) != nil
    }

    private static func unknownKeyWarnings(in data: Data) -> [String] {
        guard
            let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let rawItems = root["items"] as? [[String: Any]]
        else { return [] }

        var warnings = Set(root.keys).subtracting(packKeys).map { "Unknown pack field '\($0)' will be ignored." }
        for (index, item) in rawItems.enumerated() {
            warnings.append(contentsOf: Set(item.keys).subtracting(itemKeys).map {
                "Unknown field '\($0)' in items[\(index)] will be ignored."
            })
        }
        return warnings.sorted()
    }
}

nonisolated enum ExpeditionItemState: Int, Codable, CaseIterable, Sendable {
    case missing = 0
    case wishlisted = 1
    case found = 2

    var displayName: String {
        switch self {
        case .missing: "Missing"
        case .wishlisted: "Wishlisted"
        case .found: "Found"
        }
    }
}

nonisolated struct ExpeditionDrinkSnapshot: Sendable, Equatable {
    let backupID: UUID
    let name: String
    let statusRawValue: String
}

nonisolated struct ExpeditionAssociationSnapshot: Sendable, Equatable {
    let globalDrinkKey: String
    let targetDrinkBackupID: UUID?
    let requiresResolution: Bool
}

nonisolated struct ExpeditionItemSnapshot: Sendable, Equatable {
    let globalDrinkKey: String
    let canonicalName: String
    let brand: String
    let aliases: [String]
    let priority: Int
    let originalOrder: Int
}

nonisolated struct ExpeditionMatchResult: Sendable, Equatable {
    let state: ExpeditionItemState
    let drinkBackupID: UUID?
    let usedSavedAssociation: Bool
    let isAmbiguous: Bool
}

// These immutable inputs preserve stable Can identity while the import worker builds its matching
// plan. A backup ID is not sufficient because legitimate collection rows may share one legacy ID.
nonisolated struct ExpeditionAutomaticMatchItemInput: Sendable, Equatable {
    let ownerBrandIDRaw: String?
    let item: ExpeditionItemSnapshot
}

nonisolated struct ExpeditionAutomaticMatchCanInput: Sendable, Equatable {
    let syncID: UUID
    let backupID: UUID
    let ownerBrandIDRaw: String?
    let name: String
    let statusRawValue: String
}

nonisolated struct ExpeditionAutomaticMatchAssociationInput: Sendable, Equatable {
    let ownerBrandIDRaw: String?
    let globalDrinkKey: String
    let targetCanSyncID: UUID?
    let requiresResolution: Bool
}

nonisolated struct ExpeditionAutomaticMatchLink: Sendable, Equatable {
    let ownerBrandIDRaw: String
    let globalDrinkKey: String
    let targetCanSyncID: UUID
    let targetDrinkBackupID: UUID
    let lastKnownDrinkName: String
}

nonisolated struct ExpeditionAutomaticMatchStatistics: Sendable, Equatable {
    let itemCount: Int
    let canCount: Int
    let associationCount: Int
    let candidateLookupCount: Int
    let matchedCount: Int
    let ambiguousCount: Int
    let noMatchCount: Int
    let existingAssociationCount: Int
    let alreadyLinkedTargetCount: Int
}

nonisolated struct ExpeditionAutomaticMatchPlan: Sendable, Equatable {
    let links: [ExpeditionAutomaticMatchLink]
    let statistics: ExpeditionAutomaticMatchStatistics
}

// One owner/name index replaces the former per-item collection scans. Planning is deterministic:
// source order wins only after originalOrder and the portable global key have established a stable
// ordering, and two distinct Can sync IDs always remain ambiguous even if backup IDs are equal.
nonisolated enum ExpeditionAutomaticMatchPlanner {
    private struct OwnerNameKey: Hashable {
        let ownerBrandIDRaw: String
        let normalizedName: String
    }

    private struct AssociationKey: Hashable {
        let ownerBrandIDRaw: String
        let globalDrinkKey: String
    }

    // A bucket never retains an unbounded candidate list. Its second record permanently changes
    // the key to ambiguous, which keeps repeated-name inputs linear and treats duplicate sync IDs
    // as corrupt identities rather than silently collapsing two stored Cans into one.
    private enum NameBucket {
        case unique(UUID)
        case ambiguous

        mutating func insert(_ syncID: UUID) {
            switch self {
            case .unique:
                self = .ambiguous
            case .ambiguous:
                break
            }
        }
    }

    private enum StableIdentityBucket {
        case unique(ExpeditionAutomaticMatchCanInput)
        case ambiguous

        mutating func insert(_ can: ExpeditionAutomaticMatchCanInput) {
            switch self {
            case .unique:
                self = .ambiguous
            case .ambiguous:
                break
            }
        }
    }

    static func makePlan(
        items: [ExpeditionAutomaticMatchItemInput],
        cans: [ExpeditionAutomaticMatchCanInput],
        associations: [ExpeditionAutomaticMatchAssociationInput],
        progress: @escaping @Sendable (ExpeditionImportProgress) -> Void = { _ in }
    ) throws -> ExpeditionAutomaticMatchPlan {
        try Task.checkCancellation()
        var cansBySyncID: [UUID: StableIdentityBucket] = [:]
        var cansByOwnerAndName: [OwnerNameKey: NameBucket] = [:]
        cansBySyncID.reserveCapacity(cans.count)
        for (index, can) in cans.enumerated() {
            if index.isMultiple(of: 64) { try Task.checkCancellation() }
            if var bucket = cansBySyncID[can.syncID] {
                bucket.insert(can)
                cansBySyncID[can.syncID] = bucket
            } else {
                cansBySyncID[can.syncID] = .unique(can)
            }
            guard let ownerBrandIDRaw = can.ownerBrandIDRaw else { continue }
            let normalizedName = ExpeditionMatchingEngine.normalizedName(can.name)
            guard !normalizedName.isEmpty else { continue }
            let key = OwnerNameKey(
                ownerBrandIDRaw: ownerBrandIDRaw,
                normalizedName: normalizedName
            )
            if var bucket = cansByOwnerAndName[key] {
                bucket.insert(can.syncID)
                cansByOwnerAndName[key] = bucket
            } else {
                cansByOwnerAndName[key] = .unique(can.syncID)
            }
        }

        var knownAssociations: Set<AssociationKey> = []
        var linkedTargets: Set<UUID> = []
        knownAssociations.reserveCapacity(associations.count)
        linkedTargets.reserveCapacity(associations.count)
        for association in associations {
            if let ownerBrandIDRaw = association.ownerBrandIDRaw {
                knownAssociations.insert(AssociationKey(
                    ownerBrandIDRaw: ownerBrandIDRaw,
                    globalDrinkKey: association.globalDrinkKey
                ))
            }
            if !association.requiresResolution, let targetCanSyncID = association.targetCanSyncID {
                linkedTargets.insert(targetCanSyncID)
            }
        }

        let orderedItems = items.sorted { lhs, rhs in
            if lhs.item.originalOrder != rhs.item.originalOrder {
                return lhs.item.originalOrder < rhs.item.originalOrder
            }
            return lhs.item.globalDrinkKey < rhs.item.globalDrinkKey
        }
        let total = max(orderedItems.count, 1)
        var links: [ExpeditionAutomaticMatchLink] = []
        var candidateLookupCount = 0
        var ambiguousCount = 0
        var noMatchCount = 0
        var existingAssociationCount = 0
        var alreadyLinkedTargetCount = 0
        progress(ExpeditionImportProgress(phase: .matching, completed: 0, total: total))

        for (index, input) in orderedItems.enumerated() {
            if index.isMultiple(of: 32) {
                try Task.checkCancellation()
                progress(ExpeditionImportProgress(
                    phase: .matching,
                    completed: index,
                    total: total
                ))
            }
            guard let ownerBrandIDRaw = input.ownerBrandIDRaw else {
                noMatchCount += 1
                continue
            }
            let associationKey = AssociationKey(
                ownerBrandIDRaw: ownerBrandIDRaw,
                globalDrinkKey: input.item.globalDrinkKey
            )
            guard !knownAssociations.contains(associationKey) else {
                existingAssociationCount += 1
                continue
            }

            let candidateNames = ExpeditionMatchingEngine.candidateNames(for: input.item)
            candidateLookupCount += candidateNames.count
            var candidateSyncID: UUID?
            var candidatesAreAmbiguous = false
            for candidateName in candidateNames {
                guard let bucket = cansByOwnerAndName[
                    OwnerNameKey(
                        ownerBrandIDRaw: ownerBrandIDRaw,
                        normalizedName: candidateName
                    )
                ] else {
                    continue
                }
                switch bucket {
                case .unique(let syncID):
                    if let candidateSyncID, candidateSyncID != syncID {
                        candidatesAreAmbiguous = true
                    } else {
                        candidateSyncID = syncID
                    }
                case .ambiguous:
                    candidatesAreAmbiguous = true
                }
            }
            var target: ExpeditionAutomaticMatchCanInput?
            if !candidatesAreAmbiguous, let candidateSyncID {
                switch cansBySyncID[candidateSyncID] {
                case .unique(let unique):
                    target = unique
                case .ambiguous:
                    // Two stored records carrying one supposedly stable identity are still two
                    // candidates and must remain unresolved.
                    candidatesAreAmbiguous = true
                case nil:
                    break
                }
            }
            guard !candidatesAreAmbiguous, let target else {
                if candidatesAreAmbiguous {
                    ambiguousCount += 1
                } else {
                    noMatchCount += 1
                }
                continue
            }
            guard !linkedTargets.contains(target.syncID) else {
                alreadyLinkedTargetCount += 1
                continue
            }

            links.append(ExpeditionAutomaticMatchLink(
                ownerBrandIDRaw: ownerBrandIDRaw,
                globalDrinkKey: input.item.globalDrinkKey,
                targetCanSyncID: target.syncID,
                targetDrinkBackupID: target.backupID,
                lastKnownDrinkName: target.name
            ))
            knownAssociations.insert(associationKey)
            linkedTargets.insert(target.syncID)
        }

        try Task.checkCancellation()
        progress(ExpeditionImportProgress(
            phase: .matching,
            completed: total,
            total: total
        ))
        return ExpeditionAutomaticMatchPlan(
            links: links,
            statistics: ExpeditionAutomaticMatchStatistics(
                itemCount: items.count,
                canCount: cans.count,
                associationCount: associations.count,
                candidateLookupCount: candidateLookupCount,
                matchedCount: links.count,
                ambiguousCount: ambiguousCount,
                noMatchCount: noMatchCount,
                existingAssociationCount: existingAssociationCount,
                alreadyLinkedTargetCount: alreadyLinkedTargetCount
            )
        )
    }
}

// Fuzzy results are suggestions only. The UI must ask the user before turning one into an association.
nonisolated struct ExpeditionFuzzyMatchCandidate: Sendable, Equatable {
    let drinkBackupID: UUID
    let drinkName: String
    let score: Double
}

nonisolated enum ExpeditionMatchingEngine {
    static func match(
        item: ExpeditionItemSnapshot,
        drinks: [ExpeditionDrinkSnapshot],
        associations: [ExpeditionAssociationSnapshot]
    ) -> ExpeditionMatchResult {
        if let association = associations.first(where: {
            $0.globalDrinkKey == item.globalDrinkKey && !$0.requiresResolution
        }), let targetID = association.targetDrinkBackupID,
           let drink = drinks.first(where: { $0.backupID == targetID }) {
            return result(for: drink, usedSavedAssociation: true)
        }

        let candidateNames = candidateNames(for: item)
        let candidates = drinks.filter { candidateNames.contains(normalizedName($0.name)) }
        guard candidates.count == 1, let drink = candidates.first else {
            return ExpeditionMatchResult(state: .missing, drinkBackupID: nil, usedSavedAssociation: false, isAmbiguous: candidates.count > 1)
        }
        return result(for: drink, usedSavedAssociation: false)
    }

    static func sorted<T>(
        _ values: [T],
        state: (T) -> ExpeditionItemState,
        priority: (T) -> Int,
        originalOrder: (T) -> Int
    ) -> [T] {
        values.sorted { lhs, rhs in
            let lhsState = state(lhs)
            let rhsState = state(rhs)
            if lhsState != rhsState { return lhsState.rawValue < rhsState.rawValue }
            let lhsPriority = priority(lhs)
            let rhsPriority = priority(rhs)
            if lhsPriority != rhsPriority { return lhsPriority > rhsPriority }
            return originalOrder(lhs) < originalOrder(rhs)
        }
    }

    static func fuzzyCandidate(
        item: ExpeditionItemSnapshot,
        drinks: [ExpeditionDrinkSnapshot]
    ) -> ExpeditionFuzzyMatchCandidate? {
        let expeditionNames = ([item.canonicalName, "\(item.brand) \(item.canonicalName)"] + item.aliases + item.aliases.map { "\(item.brand) \($0)" })
            .map(normalizedName)
            .filter { !$0.isEmpty }

        let candidates = drinks.compactMap { drink -> ExpeditionFuzzyMatchCandidate? in
            let drinkName = normalizedName(drink.name)
            guard !drinkName.isEmpty else { return nil }
            let score = expeditionNames.map { fuzzySimilarity($0, drinkName) }.max() ?? 0
            // Confirmation makes a wider search safe, but this floor avoids presenting clearly unrelated drinks.
            guard score >= 0.58 else { return nil }
            return ExpeditionFuzzyMatchCandidate(drinkBackupID: drink.backupID, drinkName: drink.name, score: score)
        }

        return candidates.sorted { lhs, rhs in
            if abs(lhs.score - rhs.score) > 0.0001 { return lhs.score > rhs.score }
            return normalizedName(lhs.drinkName) < normalizedName(rhs.drinkName)
        }.first
    }

    static func normalizedName(_ value: String) -> String {
        var tokens = value
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: " ", options: .regularExpression)
            .split(separator: " ")
            .map(String.init)

        // Only remove explicit package/size suffixes; broader fuzzy stripping would risk false ownership matches.
        let packageWords: Set<String> = ["can", "bottle"]
        while let last = tokens.last,
              packageWords.contains(last) || last.range(of: #"^\d+(?:ml|cl|l|oz)$"#, options: .regularExpression) != nil {
            tokens.removeLast()
        }
        return tokens.joined(separator: " ")
    }

    // Exact and indexed matching must derive precisely the same names. Keeping the expansion in
    // one value-only helper prevents the performance path from drifting from established aliases.
    static func candidateNames(for item: ExpeditionItemSnapshot) -> Set<String> {
        Set(
            ([item.canonicalName, "\(item.brand) \(item.canonicalName)"]
                + item.aliases
                + item.aliases.map { "\(item.brand) \($0)" })
                .map(normalizedName)
                .filter { !$0.isEmpty }
        )
    }

    private static func fuzzySimilarity(_ lhs: String, _ rhs: String) -> Double {
        if lhs == rhs { return 1 }
        let lhsCharacters = Array(lhs)
        let rhsCharacters = Array(rhs)
        let longestCount = max(lhsCharacters.count, rhsCharacters.count)
        guard longestCount > 0 else { return 0 }

        var previous = Array(0...rhsCharacters.count)
        for (lhsIndex, lhsCharacter) in lhsCharacters.enumerated() {
            var current = [lhsIndex + 1]
            for (rhsIndex, rhsCharacter) in rhsCharacters.enumerated() {
                current.append(min(
                    current[rhsIndex] + 1,
                    previous[rhsIndex + 1] + 1,
                    previous[rhsIndex] + (lhsCharacter == rhsCharacter ? 0 : 1)
                ))
            }
            previous = current
        }
        let editSimilarity = 1 - (Double(previous[rhsCharacters.count]) / Double(longestCount))

        let lhsTokens = Set(lhs.split(separator: " ").map(String.init))
        let rhsTokens = Set(rhs.split(separator: " ").map(String.init))
        let tokenDenominator = lhsTokens.count + rhsTokens.count
        let tokenSimilarity = tokenDenominator == 0
            ? 0
            : (2 * Double(lhsTokens.intersection(rhsTokens).count)) / Double(tokenDenominator)

        // Token overlap handles optional brand words, while edit distance catches small spelling differences.
        return max(editSimilarity, tokenSimilarity * 0.95)
    }

    // Indexed store projections use the same status mapping as the value-only matcher so the
    // performance path cannot silently disagree with existing wishlist/found presentation.
    static func result(for drink: ExpeditionDrinkSnapshot, usedSavedAssociation: Bool) -> ExpeditionMatchResult {
        let state: ExpeditionItemState = drink.statusRawValue == "Wishlist" ? .wishlisted : .found
        return ExpeditionMatchResult(
            state: state,
            drinkBackupID: drink.backupID,
            usedSavedAssociation: usedSavedAssociation,
            isAmbiguous: false
        )
    }
}

// The backup payload is optional in collection archives so version 9 and older files remain readable.
nonisolated struct ExpeditionBackupPayload: Codable, Equatable, Sendable {
    var packs: [ExpeditionPackBackup]
    // Version 13+ stores one active selection for each proven brand. The scalar remains readable
    // for older backups and represents Monster only in newly written archives.
    var activePackInstanceIDsByBrand: [String: UUID]? = nil
    var activePackInstanceID: UUID?
    var associations: [ExpeditionAssociationBackup]
}

nonisolated struct ExpeditionPackBackup: Codable, Equatable, Sendable {
    var instanceID: UUID
    var packID: String
    var packType: ExpeditionPackType
    var title: String
    var countryOrRegion: String?
    var lastUpdated: Date
    var sourceNotes: String
    var customIcon: String?
    var importedAt: Date
    var items: [ExpeditionItemBackup]
    // Nil is meaningful for legacy or structurally unproven third-party packs.
    var brandIDRaw: String? = nil
    // V14 preserves the complete V4 mutation clock while instanceID continues to carry syncID.
    var createdAt: Date? = nil
    var updatedAt: Date? = nil
    var revision: Int64? = nil
}

nonisolated struct ExpeditionItemBackup: Codable, Equatable, Sendable {
    // Items previously regenerated their storage UUID on restore. V14 carries it explicitly so
    // imports on another device remain idempotent.
    var syncID: UUID? = nil
    var createdAt: Date? = nil
    var updatedAt: Date? = nil
    var revision: Int64? = nil
    var itemID: String
    var globalDrinkKey: String
    var canonicalName: String
    var brand: String
    var aliases: [String]
    var availability: String
    var rarity: String
    var priority: Int
    var bestStores: [String]
    var notes: String
    var originalOrder: Int
    // The old display `brand` is retained for compatibility but never establishes identity.
    var brandIDRaw: String? = nil
}

nonisolated struct ExpeditionAssociationBackup: Codable, Equatable, Sendable {
    var syncID: UUID? = nil
    var createdAt: Date? = nil
    var revision: Int64? = nil
    var globalDrinkKey: String
    var targetDrinkBackupID: UUID?
    var lastKnownDrinkName: String
    var source: GlobalDrinkAssociationSource
    var requiresResolution: Bool
    var updatedAt: Date
    // Association scope is explicit in V13; older payloads prove it only from app-owned keys.
    var brandIDRaw: String? = nil
    // V14 targets the immutable can identity. The backup ID remains for v13 compatibility only.
    var targetCanSyncID: UUID? = nil
}
