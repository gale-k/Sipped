import CryptoKit
import Foundation
import SwiftData

nonisolated struct CollectionExport: Codable, Sendable {
    var version: Int
    var exportDate: Date
    var cans: [CanExport]
    var tagNutrition: [TagNutritionExport]
    var expeditions: ExpeditionBackupPayload?
    // Optional Codable fields let validation report a controlled unsupported-backup error for an
    // incomplete document. Current exports always write explicit scope metadata.
    var backupScope: BackupExportScope?
    var personalisation: BackupPersonalisation?
    var achievementNotificationHistory: AchievementNotificationHistoryDocument?

    enum CodingKeys: String, CodingKey {
        case version, exportDate, cans, tagNutrition, expeditions
        case backupScope, personalisation, achievementNotificationHistory
    }

    init(
        version: Int,
        exportDate: Date,
        cans: [CanExport],
        tagNutrition: [TagNutritionExport] = [],
        expeditions: ExpeditionBackupPayload? = nil,
        backupScope: BackupExportScope? = nil,
        personalisation: BackupPersonalisation? = nil,
        achievementNotificationHistory: AchievementNotificationHistoryDocument? = nil
    ) {
        self.version = version
        self.exportDate = exportDate
        self.cans = cans
        self.tagNutrition = tagNutrition
        self.expeditions = expeditions
        self.backupScope = backupScope
        self.personalisation = personalisation
        self.achievementNotificationHistory = achievementNotificationHistory
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        exportDate = try c.decode(Date.self, forKey: .exportDate)
        cans = try c.decode([CanExport].self, forKey: .cans)
        tagNutrition = try c.decodeIfPresent([TagNutritionExport].self, forKey: .tagNutrition) ?? []
        expeditions = try c.decodeIfPresent(ExpeditionBackupPayload.self, forKey: .expeditions)
        backupScope = try c.decodeIfPresent(BackupExportScope.self, forKey: .backupScope)
        personalisation = try c.decodeIfPresent(BackupPersonalisation.self, forKey: .personalisation)
        achievementNotificationHistory = try c.decodeIfPresent(
            AchievementNotificationHistoryDocument.self,
            forKey: .achievementNotificationHistory
        )
    }
}

struct TagNutritionExport: Codable, Sendable {
    // V14 round-trips the immutable CloudKit identity and mutation clock. Older v13 archives
    // decode these as nil and continue through the legacy merge-only path.
    var syncID: UUID? = nil
    var createdAt: Date? = nil
    var updatedAt: Date? = nil
    var revision: Int64? = nil
    var name: String
    var kind: String
    var caffeineMilligrams: Int?
    var taurineMilligrams: Int?
    var sugarGrams: Int?
    var completionTotal: Int?
    // V13 stores the stable raw identifier and deliberately permits nil for global tag scopes.
    var brandIDRaw: String? = nil
}

nonisolated struct CanExport: Codable, Equatable, Sendable {
    // backupID remains part of the user-facing backup contract, but V14 never uses it as the sole
    // cross-device identity because distinct tracking records can legitimately share it.
    var syncID: UUID?
    var createdAt: Date?
    var updatedAt: Date?
    var revision: Int64?
    var photoRevision: UUID?
    // V13 restores require this durable identity. The Codable field stays optional so a malformed
    // archive reaches the validator and produces a controlled, user-facing restore error.
    var id: UUID?
    // Brand identity remains optional in the Codable shape so validation can report a controlled
    // error. V13 restore requires a non-empty value before touching the live store.
    var brandIDRaw: String?
    var catalogueDrinkIDRaw: String?
    // Optional arrays preserve the persisted distinction between an unset legacy value and an
    // explicitly empty user-managed value rather than normalising either during export.
    var aliases: [String]?
    var manuallyStoredBarcodes: [String]?
    var name: String
    var flavourTags: [String]
    var editionTags: [String]
    var specialTags: [String]
    var status: String
    var buyAgain: String?
    var rating: Double
    var tasteRating: Double?
    var canDesignRating: Double?
    var chaosRating: Double?
    var emotionalAttachmentRating: Double?
    var notes: String
    var story: String
    // Optional decoding keeps pre-V3 version 13 backups valid with migration-compatible defaults.
    var hasStory: Bool
    var hasTexture: Bool
    var dateAdded: Date
    var dateBought: Date?
    var dateDrank: Date?
    var customPrice: Double?
    var customCaffeineMilligrams: Int?
    var customTaurineMilligrams: Int?
    var customSugarGrams: Int?
    var customSizeMilliliters: Int?
    var isFavourite: Bool
    var shelfNames: [String]
    var contextTags: [String]
    var occasionTag: String?
    var moodTag: String?
    var occasionTags: [String]
    var moodTags: [String]
    var temperature: String?
    var size: String?
    var photoFilename: String?
    var photoBase64: String?

    enum CodingKeys: String, CodingKey {
        case syncID, createdAt, updatedAt, revision, photoRevision
        case id, brandIDRaw, catalogueDrinkIDRaw, aliases, manuallyStoredBarcodes
        case name, flavourTags, editionTags, specialTags, status, buyAgain, rating
        case tasteRating, canDesignRating, chaosRating, emotionalAttachmentRating
        case notes, story, hasStory, hasTexture
        case dateAdded, dateBought, dateDrank, customPrice, customCaffeineMilligrams, customTaurineMilligrams, customSugarGrams, customSizeMilliliters, isFavourite, shelfNames, contextTags, occasionTag, moodTag, occasionTags, moodTags, temperature, size, photoFilename, photoBase64
    }

    init(syncID: UUID? = nil, createdAt: Date? = nil, updatedAt: Date? = nil,
         revision: Int64? = nil, photoRevision: UUID? = nil,
         id: UUID?, brandIDRaw: String?,
         catalogueDrinkIDRaw: String? = nil, aliases: [String]? = nil,
         manuallyStoredBarcodes: [String]? = nil, name: String, flavourTags: [String],
         editionTags: [String], specialTags: [String], status: String,
         buyAgain: String?, rating: Double, tasteRating: Double?, canDesignRating: Double?,
         chaosRating: Double?, emotionalAttachmentRating: Double?, notes: String, story: String,
         hasStory: Bool = true, hasTexture: Bool = false, dateAdded: Date,
         dateBought: Date?, dateDrank: Date?, customPrice: Double?, customCaffeineMilligrams: Int?, customTaurineMilligrams: Int?, customSugarGrams: Int?, customSizeMilliliters: Int?, isFavourite: Bool, shelfNames: [String],
        contextTags: [String], occasionTag: String?, moodTag: String?, occasionTags: [String] = [], moodTags: [String] = [], temperature: String?, size: String?, photoFilename: String?, photoBase64: String?) {
        self.syncID = syncID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.revision = revision
        self.photoRevision = photoRevision
        self.id = id
        self.brandIDRaw = brandIDRaw
        self.catalogueDrinkIDRaw = catalogueDrinkIDRaw
        self.aliases = aliases
        self.manuallyStoredBarcodes = manuallyStoredBarcodes
        self.name = name
        self.flavourTags = flavourTags
        self.editionTags = editionTags
        self.specialTags = specialTags
        self.status = status
        self.buyAgain = buyAgain
        self.rating = rating
        self.tasteRating = tasteRating
        self.canDesignRating = canDesignRating
        self.chaosRating = chaosRating
        self.emotionalAttachmentRating = emotionalAttachmentRating
        self.notes = notes
        self.story = story
        self.hasStory = hasStory
        self.hasTexture = hasTexture
        self.dateAdded = dateAdded
        self.dateBought = dateBought
        self.dateDrank = dateDrank
        self.customPrice = customPrice
        self.customCaffeineMilligrams = customCaffeineMilligrams
        self.customTaurineMilligrams = customTaurineMilligrams
        self.customSugarGrams = customSugarGrams
        self.customSizeMilliliters = customSizeMilliliters
        self.isFavourite = isFavourite
        self.shelfNames = shelfNames
        self.contextTags = contextTags
        self.occasionTag = occasionTag
        self.moodTag = moodTag
        self.occasionTags = occasionTags
        self.moodTags = moodTags
        self.temperature = temperature
        self.size = size
        self.photoFilename = photoFilename
        self.photoBase64 = photoBase64
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        syncID = try c.decodeIfPresent(UUID.self, forKey: .syncID)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt)
        revision = try c.decodeIfPresent(Int64.self, forKey: .revision)
        photoRevision = try c.decodeIfPresent(UUID.self, forKey: .photoRevision)
        id = try c.decodeIfPresent(UUID.self, forKey: .id)
        brandIDRaw = try c.decodeIfPresent(String.self, forKey: .brandIDRaw)
        catalogueDrinkIDRaw = try c.decodeIfPresent(String.self, forKey: .catalogueDrinkIDRaw)
        aliases = try c.decodeIfPresent([String].self, forKey: .aliases)
        manuallyStoredBarcodes = try c.decodeIfPresent([String].self, forKey: .manuallyStoredBarcodes)
        name = try c.decode(String.self, forKey: .name)
        flavourTags = try c.decodeIfPresent([String].self, forKey: .flavourTags) ?? []
        editionTags = try c.decodeIfPresent([String].self, forKey: .editionTags) ?? []
        specialTags = try c.decodeIfPresent([String].self, forKey: .specialTags) ?? []
        status = try c.decode(String.self, forKey: .status)
        buyAgain = try c.decodeIfPresent(String.self, forKey: .buyAgain)
        rating = try c.decodeIfPresent(Double.self, forKey: .rating) ?? 0
        tasteRating = try c.decodeIfPresent(Double.self, forKey: .tasteRating)
        canDesignRating = try c.decodeIfPresent(Double.self, forKey: .canDesignRating)
        chaosRating = try c.decodeIfPresent(Double.self, forKey: .chaosRating)
        emotionalAttachmentRating = try c.decodeIfPresent(Double.self, forKey: .emotionalAttachmentRating)
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        // Backups created before stories were introduced remain valid and simply restore an empty story.
        story = try c.decodeIfPresent(String.self, forKey: .story) ?? ""
        hasStory = try c.decodeIfPresent(Bool.self, forKey: .hasStory) ?? true
        hasTexture = try c.decodeIfPresent(Bool.self, forKey: .hasTexture) ?? false
        dateAdded = try c.decode(Date.self, forKey: .dateAdded)
        dateBought = try c.decodeIfPresent(Date.self, forKey: .dateBought)
        dateDrank = try c.decodeIfPresent(Date.self, forKey: .dateDrank)
        customPrice = try c.decodeIfPresent(Double.self, forKey: .customPrice)
        customCaffeineMilligrams = try c.decodeIfPresent(Int.self, forKey: .customCaffeineMilligrams)
        customTaurineMilligrams = try c.decodeIfPresent(Int.self, forKey: .customTaurineMilligrams)
        customSugarGrams = try c.decodeIfPresent(Int.self, forKey: .customSugarGrams)
        customSizeMilliliters = try c.decodeIfPresent(Int.self, forKey: .customSizeMilliliters)
        isFavourite = try c.decodeIfPresent(Bool.self, forKey: .isFavourite) ?? false
        shelfNames = try c.decodeIfPresent([String].self, forKey: .shelfNames) ?? []
        contextTags = try c.decodeIfPresent([String].self, forKey: .contextTags) ?? []
        occasionTag = try c.decodeIfPresent(String.self, forKey: .occasionTag)
        moodTag = try c.decodeIfPresent(String.self, forKey: .moodTag)
        // Version 11 and older stored one value; the arrays provide a lossless migration path.
        occasionTags = try c.decodeIfPresent([String].self, forKey: .occasionTags) ?? occasionTag.map { [$0] } ?? []
        moodTags = try c.decodeIfPresent([String].self, forKey: .moodTags) ?? moodTag.map { [$0] } ?? []
        temperature = try c.decodeIfPresent(String.self, forKey: .temperature)
        size = try c.decodeIfPresent(String.self, forKey: .size)
        photoFilename = try c.decodeIfPresent(String.self, forKey: .photoFilename)
        photoBase64 = try c.decodeIfPresent(String.self, forKey: .photoBase64)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(syncID, forKey: .syncID)
        try c.encodeIfPresent(createdAt, forKey: .createdAt)
        try c.encodeIfPresent(updatedAt, forKey: .updatedAt)
        try c.encodeIfPresent(revision, forKey: .revision)
        try c.encodeIfPresent(photoRevision, forKey: .photoRevision)
        try c.encodeIfPresent(id, forKey: .id)
        try c.encodeIfPresent(brandIDRaw, forKey: .brandIDRaw)
        try c.encodeIfPresent(catalogueDrinkIDRaw, forKey: .catalogueDrinkIDRaw)
        try c.encodeIfPresent(aliases, forKey: .aliases)
        try c.encodeIfPresent(manuallyStoredBarcodes, forKey: .manuallyStoredBarcodes)
        try c.encode(name, forKey: .name)
        try c.encode(flavourTags, forKey: .flavourTags)
        try c.encode(editionTags, forKey: .editionTags)
        try c.encode(specialTags, forKey: .specialTags)
        try c.encode(status, forKey: .status)
        try c.encodeIfPresent(buyAgain, forKey: .buyAgain)
        try c.encode(rating, forKey: .rating)
        try c.encodeIfPresent(tasteRating, forKey: .tasteRating)
        try c.encodeIfPresent(canDesignRating, forKey: .canDesignRating)
        try c.encodeIfPresent(chaosRating, forKey: .chaosRating)
        try c.encodeIfPresent(emotionalAttachmentRating, forKey: .emotionalAttachmentRating)
        try c.encode(notes, forKey: .notes)
        try c.encode(story, forKey: .story)
        try c.encode(hasStory, forKey: .hasStory)
        try c.encode(hasTexture, forKey: .hasTexture)
        try c.encode(dateAdded, forKey: .dateAdded)
        try c.encodeIfPresent(dateBought, forKey: .dateBought)
        try c.encodeIfPresent(dateDrank, forKey: .dateDrank)
        try c.encodeIfPresent(customPrice, forKey: .customPrice)
        try c.encodeIfPresent(customCaffeineMilligrams, forKey: .customCaffeineMilligrams)
        try c.encodeIfPresent(customTaurineMilligrams, forKey: .customTaurineMilligrams)
        try c.encodeIfPresent(customSugarGrams, forKey: .customSugarGrams)
        try c.encodeIfPresent(customSizeMilliliters, forKey: .customSizeMilliliters)
        try c.encode(isFavourite, forKey: .isFavourite)
        try c.encode(shelfNames, forKey: .shelfNames)
        try c.encode(contextTags, forKey: .contextTags)
        try c.encodeIfPresent(occasionTag, forKey: .occasionTag)
        try c.encodeIfPresent(moodTag, forKey: .moodTag)
        try c.encode(occasionTags, forKey: .occasionTags)
        try c.encode(moodTags, forKey: .moodTags)
        try c.encodeIfPresent(temperature, forKey: .temperature)
        try c.encodeIfPresent(size, forKey: .size)
        try c.encodeIfPresent(photoFilename, forKey: .photoFilename)
        try c.encodeIfPresent(photoBase64, forKey: .photoBase64)
    }
}

enum CollectionExporter {
    // Normal user exports advance independently from the pre-migration V1 safety archive, whose
    // frozen private Codable shapes continue to write exactly version 12.
    nonisolated static let currentVersion = 15
    // V13 remains the merge-only legacy contract, while v14 carries the first complete V4
    // mutation clocks. V15 changes only Expedition identity semantics and adds no JSON fields.
    nonisolated static let readableVersions: Set<Int> = [13, 14, currentVersion]

    struct Snapshot: Sendable {
        var cans: [CanSnapshot]
        var tagNutrition: [TagNutritionExport]
        var expeditions: ExpeditionBackupPayload?
        var backupScope: BackupExportScope
        var personalisation: BackupPersonalisation?
        var achievementNotificationHistory: AchievementNotificationHistoryDocument?
    }

    struct CanSnapshot: Sendable {
        var syncID: UUID
        var createdAt: Date
        var updatedAt: Date
        var revision: Int64
        var photoRevision: UUID
        var id: UUID
        var brandIDRaw: String
        var catalogueDrinkIDRaw: String?
        var aliases: [String]?
        var manuallyStoredBarcodes: [String]?
        var name: String
        var flavourTags: [String]
        var editionTags: [String]
        var specialTags: [String]
        var status: String
        var buyAgain: String?
        var rating: Double
        var tasteRating: Double?
        var canDesignRating: Double?
        var chaosRating: Double?
        var emotionalAttachmentRating: Double?
        var notes: String
        var story: String
        var hasStory: Bool
        var hasTexture: Bool
        var dateAdded: Date
        var dateBought: Date?
        var dateDrank: Date?
        var customPrice: Double?
        var customCaffeineMilligrams: Int?
        var customTaurineMilligrams: Int?
        var customSugarGrams: Int?
        var customSizeMilliliters: Int?
        var isFavourite: Bool
        var shelfNames: [String]
        var contextTags: [String]
        var occasionTag: String?
        var moodTag: String?
        var occasionTags: [String]
        var moodTags: [String]
        var temperature: String?
        var size: String?
        var photoData: Data?
    }

    nonisolated static func makeZipData(
        snapshot: Snapshot,
        version: Int = currentVersion
    ) throws -> Data {
        var imageEntries: [String: Data] = [:]
        let exportCans = try snapshot.cans.map { can in
            let photoFilename: String?
            if let photoData = can.photoData {
                // Legacy stores can contain more than one record with the same backup ID. Include
                // the content hash so those records receive distinct, deterministic ZIP paths
                // without rewriting the user's preserved identity. Identical photos safely share
                // one immutable entry instead of creating a duplicate archive path.
                let photoHash = SHA256.hash(data: photoData)
                    .map { String(format: "%02x", $0) }
                    .joined()
                let filename = "images/can-\(can.syncID.uuidString.lowercased())-\(photoHash).bin"
                if let existing = imageEntries[filename], existing != photoData {
                    // A SHA-256 collision must fail closed rather than attach the wrong image.
                    throw StoredZipArchive.ZipError.invalidArchive
                }
                imageEntries[filename] = photoData
                photoFilename = filename
            } else {
                photoFilename = nil
            }

            var export = canExport(for: can, photoFilename: photoFilename)
            if version < 14 {
                export.syncID = nil
                export.createdAt = nil
                export.updatedAt = nil
                export.revision = nil
                export.photoRevision = nil
            }
            return export
        }

        let tagNutrition = version >= 14 ? snapshot.tagNutrition : snapshot.tagNutrition.map {
            var tag = $0
            tag.syncID = nil
            tag.createdAt = nil
            tag.updatedAt = nil
            tag.revision = nil
            return tag
        }
        let expeditions = version >= 14
            ? snapshot.expeditions
            : snapshot.expeditions.map(strippingV14Metadata)
        let export = CollectionExport(
            version: version,
            exportDate: .now,
            cans: exportCans,
            tagNutrition: tagNutrition,
            expeditions: expeditions,
            backupScope: snapshot.backupScope,
            personalisation: snapshot.personalisation,
            achievementNotificationHistory: snapshot.achievementNotificationHistory
        )

        var entries: [(name: String, data: Data)] = [
            ("collection.json", try makeJSONEncoder().encode(export))
        ]
        // Stable path ordering makes independently generated archives straightforward to diff.
        entries.append(contentsOf: imageEntries.keys.sorted().compactMap { name in
            imageEntries[name].map { (name, $0) }
        })
        return try StoredZipArchive.makeData(entries: entries)
    }

    nonisolated private static func strippingV14Metadata(
        _ source: ExpeditionBackupPayload
    ) -> ExpeditionBackupPayload {
        var payload = source
        payload.packs = payload.packs.map { pack in
            var pack = pack
            pack.createdAt = nil
            pack.updatedAt = nil
            pack.revision = nil
            pack.items = pack.items.map { item in
                var item = item
                item.syncID = nil
                item.createdAt = nil
                item.updatedAt = nil
                item.revision = nil
                return item
            }
            return pack
        }
        payload.associations = payload.associations.map { association in
            var association = association
            association.syncID = nil
            association.createdAt = nil
            association.revision = nil
            association.targetCanSyncID = nil
            return association
        }
        return payload
    }

    nonisolated static func writeExportFile(snapshot: Snapshot) throws -> URL {
        let data = try makeZipData(snapshot: snapshot)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "dd-MM-yyyy-HHmm"
        let timestamp = formatter.string(from: .now)
        let scopeSlug: String
        switch snapshot.backupScope.kind {
        case .completeApp:
            scopeSlug = "complete"
        case .selectedBrand:
            let rawValue = snapshot.backupScope.selectedBrandIDRaw ?? "brand"
            scopeSlug = rawValue.replacingOccurrences(of: "/", with: "-")
        case .preferencesOnly:
            scopeSlug = "preferences"
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sipped-\(scopeSlug)-\(timestamp).zip")
        try data.write(to: url, options: .atomic)
        return url
    }

    static func makeSnapshot(
        from cans: [Can],
        tags: [Tag],
        expeditionPacks: [ExpeditionPack] = [],
        expeditionAssociations: [GlobalDrinkAssociation] = [],
        selection: BackupExportSelection = .completeApp,
        brandPreferences: BrandPreferencesDocument? = nil,
        fridgeLayout: FridgeLayoutDocument? = nil,
        appSettings: BackupAppSettings? = nil,
        achievementNotificationHistory: AchievementNotificationHistoryDocument? = nil,
        defaults: UserDefaults = SippedProcessDefaults.current
    ) -> Snapshot {
        let projected = project(
            cans: cans,
            tags: tags,
            expeditionPacks: expeditionPacks,
            expeditionAssociations: expeditionAssociations,
            selection: selection
        )
        let personalisation = projectedPersonalisation(
            selection: selection,
            brandPreferences: brandPreferences,
            fridgeLayout: fridgeLayout,
            appSettings: appSettings,
            portableAppPreferences: (try? PortableAppPreferences.snapshot(
                defaults: defaults
            ))?.map(BackupPortableAppPreference.init)
        )
        // Notification delivery history is device-local in V4. The argument remains source
        // compatible for the frozen v13 safety path, but normal v14 snapshots never export it.
        _ = achievementNotificationHistory
        let projectedHistory: AchievementNotificationHistoryDocument? = nil

        // Snapshot SwiftData models on the main actor before export work moves to a background task.
        return Snapshot(
            cans: projected.cans
                .map { canSnapshot(for: $0) }
                .sorted(by: canSnapshotPrecedes),
            // Tags are first-class collection data, including unused tags and their edition settings.
            tagNutrition: tagExports(from: projected.tags),
            expeditions: deterministicallySorted(
                ExpeditionStore.makeBackup(
                    packs: projected.expeditionPacks,
                    associations: projected.expeditionAssociations
                )
            ),
            backupScope: selection.scope,
            personalisation: personalisation,
            achievementNotificationHistory: projectedHistory
        )
    }

    private static func project(
        cans: [Can],
        tags: [Tag],
        expeditionPacks: [ExpeditionPack],
        expeditionAssociations: [GlobalDrinkAssociation],
        selection: BackupExportSelection
    ) -> (
        cans: [Can],
        tags: [Tag],
        expeditionPacks: [ExpeditionPack],
        expeditionAssociations: [GlobalDrinkAssociation]
    ) {
        switch selection {
        case .completeApp:
            return (cans, tags, expeditionPacks, expeditionAssociations)
        case .preferencesOnly:
            return ([], [], [], [])
        case .selectedBrand(let brandID):
            let selectedCans = cans.filter { $0.brandIDRaw == brandID.rawValue }
            let referencedSpecialTags = Set(
                selectedCans.flatMap(\.specialTags).map { normalisedTagKey($0.name) }
            )
            let selectedTags = tags.filter { tag in
                if tag.kind == .special {
                    return tag.brandIDRaw == nil
                        && referencedSpecialTags.contains(normalisedTagKey(tag.name))
                }
                return tag.brandIDRaw == brandID.rawValue
            }
            return (
                selectedCans,
                selectedTags,
                expeditionPacks.filter { $0.resolvedBrandID == brandID },
                expeditionAssociations.filter { association in
                    association.resolvedBrandID == brandID
                }
            )
        }
    }

    private static func projectedPersonalisation(
        selection: BackupExportSelection,
        brandPreferences: BrandPreferencesDocument?,
        fridgeLayout: FridgeLayoutDocument?,
        appSettings: BackupAppSettings?,
        portableAppPreferences: [BackupPortableAppPreference]?
    ) -> BackupPersonalisation? {
        switch selection {
        case .completeApp, .preferencesOnly:
            guard brandPreferences != nil || fridgeLayout != nil
                    || portableAppPreferences?.isEmpty == false else {
                return nil
            }
            // V14 exports the portable brand projection only. Navigation/startup state and the
            // mixed v13 app-settings document stay device-local and never enter a new archive.
            let portableBrands = brandPreferences.map {
                BrandPreferencesDocument(brands: $0.brands)
            }
            return BackupPersonalisation(
                brandPreferences: portableBrands,
                fridgeLayout: fridgeLayout,
                appSettings: nil,
                portableAppPreferences: portableAppPreferences
            )
        case .selectedBrand(let brandID):
            let scopedPreferences = brandPreferences.map { document in
                BrandPreferencesDocument(
                    brands: document.brands.filter { $0.brandIDRaw == brandID.rawValue }
                )
            }
            let scopedLayout = fridgeLayout.map { document in
                FridgeLayoutDocument(
                    layoutVersion: document.layoutVersion,
                    placements: document.placements.filter {
                        $0.brandIDRaw == brandID.rawValue
                    }
                )
            }
            guard scopedPreferences != nil || scopedLayout != nil else { return nil }
            // Global settings and navigation history are omitted because they cannot be attributed
            // to one brand. Per-brand theme, can-design, and secondary-colour choices remain in the
            // scoped entry because the complete preference value is portable by stable brand ID.
            return BackupPersonalisation(
                brandPreferences: scopedPreferences,
                fridgeLayout: scopedLayout,
                appSettings: nil,
                portableAppPreferences: nil
            )
        }
    }

    private static func projectedAchievementHistory(
        _ document: AchievementNotificationHistoryDocument?,
        selection: BackupExportSelection
    ) -> AchievementNotificationHistoryDocument? {
        guard let document else { return nil }
        switch selection {
        case .completeApp:
            return document
        case .preferencesOnly:
            return nil
        case .selectedBrand(let brandID):
            return AchievementNotificationHistoryDocument(
                version: document.version,
                handledIdentities: document.handledIdentities.filter {
                    $0.scopeRaw == AchievementNotificationIdentity.brandScopeRawValue
                        && $0.brandIDRaw == brandID.rawValue
                }
            )
        }
    }

    private static func normalisedTagKey(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).localizedLowercase
    }

    nonisolated private static func canSnapshotPrecedes(
        _ lhs: CanSnapshot,
        _ rhs: CanSnapshot
    ) -> Bool {
        if lhs.brandIDRaw != rhs.brandIDRaw { return lhs.brandIDRaw < rhs.brandIDRaw }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    private static func deterministicallySorted(
        _ source: ExpeditionBackupPayload
    ) -> ExpeditionBackupPayload {
        var payload = source
        payload.packs.sort { lhs, rhs in
            let lhsBrand = lhs.brandIDRaw ?? ""
            let rhsBrand = rhs.brandIDRaw ?? ""
            if lhsBrand != rhsBrand { return lhsBrand < rhsBrand }
            if lhs.packID != rhs.packID { return lhs.packID < rhs.packID }
            return lhs.instanceID.uuidString < rhs.instanceID.uuidString
        }
        payload.associations.sort { lhs, rhs in
            if lhs.brandIDRaw != rhs.brandIDRaw {
                return (lhs.brandIDRaw ?? "") < (rhs.brandIDRaw ?? "")
            }
            return lhs.globalDrinkKey < rhs.globalDrinkKey
        }
        return payload
    }

    private static func exportDateBought(for can: Can) -> Date? {
        can.displayDateBought
    }

    static func canSnapshot(for can: Can) -> CanSnapshot {
        CanSnapshot(
            syncID: can.syncID,
            createdAt: can.createdAt,
            updatedAt: can.updatedAt,
            revision: can.revision,
            photoRevision: can.photoRevision,
            id: can.backupID,
            brandIDRaw: can.brandIDRaw,
            catalogueDrinkIDRaw: can.catalogueDrinkIDRaw,
            aliases: can.aliases,
            manuallyStoredBarcodes: can.manuallyStoredBarcodes,
            name: can.name,
            flavourTags: can.flavourTags.map(\.name),
            editionTags: can.editionTags.map(\.name),
            specialTags: can.specialTags.map(\.name),
            status: can.status.rawValue,
            // Status is a current shelf, not a destructive history boundary. Preserve dormant
            // consumption fields so Bought/Wishlist round trips remain reversible.
            buyAgain: can.buyAgain?.rawValue,
            rating: can.rating,
            tasteRating: can.tasteRating,
            canDesignRating: can.canDesignRating,
            chaosRating: can.chaosRating,
            emotionalAttachmentRating: can.emotionalAttachmentRating,
            notes: can.notes,
            story: can.story,
            hasStory: can.hasStory,
            hasTexture: can.hasTexture,
            dateAdded: can.dateAdded,
            dateBought: exportDateBought(for: can),
            dateDrank: can.dateDrank,
            customPrice: can.customPrice,
            customCaffeineMilligrams: can.customCaffeineMilligrams,
            customTaurineMilligrams: can.customTaurineMilligrams,
            customSugarGrams: can.customSugarGrams,
            customSizeMilliliters: can.customSizeMilliliters,
            isFavourite: can.isFavourite,
            shelfNames: can.displayShelfNames,
            contextTags: can.displayContextTags,
            occasionTag: can.occasionTag?.rawValue,
            moodTag: can.moodTag?.rawValue,
            occasionTags: can.displayOccasionTags,
            moodTags: can.displayMoodTags,
            temperature: can.temperature?.rawValue,
            size: can.displaySize.rawValue,
            photoData: can.photoData.map { Data($0) }
        )
    }

    nonisolated private static func makeJSONEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    nonisolated static func canExport(
        for can: CanSnapshot,
        photoFilename: String? = nil,
        includeInlinePhoto: Bool = false
    ) -> CanExport {
        // Use the immutable snapshot so background export never touches SwiftData-managed objects.
        CanExport(
            syncID: can.syncID,
            createdAt: can.createdAt,
            updatedAt: can.updatedAt,
            revision: can.revision,
            photoRevision: can.photoRevision,
            id: can.id,
            brandIDRaw: can.brandIDRaw,
            catalogueDrinkIDRaw: can.catalogueDrinkIDRaw,
            aliases: can.aliases,
            manuallyStoredBarcodes: can.manuallyStoredBarcodes,
            name: can.name,
            flavourTags: can.flavourTags,
            editionTags: can.editionTags,
            specialTags: can.specialTags,
            status: can.status,
            buyAgain: can.buyAgain,
            rating: can.rating,
            tasteRating: can.tasteRating,
            canDesignRating: can.canDesignRating,
            chaosRating: can.chaosRating,
            emotionalAttachmentRating: can.emotionalAttachmentRating,
            notes: can.notes,
            story: can.story,
            hasStory: can.hasStory,
            hasTexture: can.hasTexture,
            dateAdded: can.dateAdded,
            dateBought: can.dateBought,
            dateDrank: can.dateDrank,
            customPrice: can.customPrice,
            customCaffeineMilligrams: can.customCaffeineMilligrams,
            customTaurineMilligrams: can.customTaurineMilligrams,
            customSugarGrams: can.customSugarGrams,
            customSizeMilliliters: can.customSizeMilliliters,
            isFavourite: can.isFavourite,
            shelfNames: can.shelfNames,
            contextTags: can.contextTags,
            occasionTag: can.occasionTag,
            moodTag: can.moodTag,
            occasionTags: can.occasionTags,
            moodTags: can.moodTags,
            temperature: can.temperature,
            size: can.size,
            photoFilename: photoFilename,
            photoBase64: includeInlinePhoto ? can.photoData?.base64EncodedString() : nil
        )
    }

    private static func tagExports(from tags: [Tag]) -> [TagNutritionExport] {
        tags
            .map { tag in
                TagNutritionExport(
                    syncID: tag.syncID,
                    createdAt: tag.createdAt,
                    updatedAt: tag.updatedAt,
                    revision: tag.revision,
                    name: tag.name,
                    kind: tag.kind.rawValue,
                    caffeineMilligrams: tag.caffeineMilligrams,
                    taurineMilligrams: tag.taurineMilligrams,
                    sugarGrams: tag.sugarGrams,
                    completionTotal: tag.completionTotal,
                    brandIDRaw: tag.brandIDRaw
                )
            }
            .sorted {
                if $0.kind != $1.kind { return $0.kind < $1.kind }
                if $0.brandIDRaw != $1.brandIDRaw {
                    return ($0.brandIDRaw ?? "") < ($1.brandIDRaw ?? "")
                }
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
    }
}

struct BackupRestoreConflictItem: Identifiable {
    // The durable record ID keeps conflict choices stable while SwiftUI redraws the preview.
    let id: UUID
    let existing: Can
    let incoming: CanExport
    let photoData: Data?

    init(id: UUID? = nil, existing: Can, incoming: CanExport, photoData: Data?) {
        self.id = id ?? incoming.syncID ?? incoming.id ?? existing.syncID
        self.existing = existing
        self.incoming = incoming
        self.photoData = photoData
    }
}

struct ExpeditionPackRestoreConflict: Identifiable {
    let id: UUID
    let existing: ExpeditionPack
    let incoming: ExpeditionPackBackup
}

nonisolated enum BackupRestoreMode: String, CaseIterable, Identifiable, Sendable {
    case merge
    case replace

    var id: String { rawValue }
}

struct BackupRestoreAnalysis: Identifiable {
    let id = UUID()
    let export: CollectionExport
    let scope: BackupExportScope
    let newCans: [(CanExport, Data?)]
    let duplicates: [BackupRestoreConflictItem]
    let exactDuplicateCount: Int
    let expeditionPackConflicts: [ExpeditionPackRestoreConflict]
    let exactExpeditionPackIDs: Set<UUID>

    var exactExpeditionPackCount: Int { exactExpeditionPackIDs.count }

    init(
        export: CollectionExport,
        scope: BackupExportScope,
        newCans: [(CanExport, Data?)],
        duplicates: [BackupRestoreConflictItem],
        exactDuplicateCount: Int = 0,
        expeditionPackConflicts: [ExpeditionPackRestoreConflict] = [],
        exactExpeditionPackIDs: Set<UUID> = []
    ) {
        self.export = export
        self.scope = scope
        self.newCans = newCans
        self.duplicates = duplicates
        self.exactDuplicateCount = exactDuplicateCount
        self.expeditionPackConflicts = expeditionPackConflicts
        self.exactExpeditionPackIDs = exactExpeditionPackIDs
    }

    var includedBrandIDs: [BrandID] {
        let canIDs = export.cans.compactMap { $0.brandIDRaw.map(BrandID.init(rawValue:)) }
        let tagIDs = export.tagNutrition.compactMap {
            $0.brandIDRaw.map(BrandID.init(rawValue:))
        }
        let expeditionIDs = (export.expeditions?.packs.compactMap {
            $0.brandIDRaw.map(BrandID.init(rawValue:))
        } ?? []) + (export.expeditions?.associations.compactMap {
            $0.brandIDRaw.map(BrandID.init(rawValue:))
        } ?? [])
        let preferenceIDs = export.personalisation?.brandPreferences?.brands.map(\.id) ?? []
        let historyIDs = export.achievementNotificationHistory?.handledIdentities.compactMap {
            $0.brandIDRaw.map(BrandID.init(rawValue:))
        } ?? []
        return Set(canIDs + tagIDs + expeditionIDs + preferenceIDs + historyIDs)
            .sorted { $0.rawValue < $1.rawValue }
    }

    // Restore previews are rendered before their optional personalisation is committed. Prefer
    // the archived preference name so a valid user-created brand is never presented as unknown,
    // then fall back to the current device's saved display identity.
    func displayName(
        for brandID: BrandID,
        currentPreferences: BrandPreferencesDocument,
        registry: BrandRegistry = .supported
    ) -> String {
        if let archivedPreference = export.personalisation?.brandPreferences?.preference(for: brandID) {
            return archivedPreference.resolvedDisplayName(registry: registry)
        }
        return currentPreferences.displayName(for: brandID, registry: registry)
    }
}

enum BackupRestorer {
    private struct TagRestoreKey: Hashable {
        let kindRaw: String
        let brandIDRaw: String?
        let normalisedName: String
    }

    enum BackupRestoreError: LocalizedError {
        case unreadableFile
        case unsupportedBackup(String)
        case invalidFormat(String)
        case missingCollectionJSON

        var errorDescription: String? {
            switch self {
            case .unreadableFile: "Couldn't read the selected file."
            case .unsupportedBackup(let detail): "Unsupported backup: \(detail)"
            case .invalidFormat(let detail): "Invalid file format: \(detail)"
            case .missingCollectionJSON: "The zip archive doesn't contain collection.json."
            }
        }
    }

    static func analyze(
        at url: URL,
        existingCans: [Can],
        existingExpeditionPacks: [ExpeditionPack] = [],
        existingExpeditionAssociations: [GlobalDrinkAssociation] = []
    ) throws -> BackupRestoreAnalysis {
        let parsed = try parseBackupArchive(at: url)
        var export = parsed.export
        guard let explicitScope = export.backupScope else {
            throw BackupRestoreError.unsupportedBackup(
                "Only explicitly scoped Sipped v13, v14, or v15 ZIP backups can be restored."
            )
        }
        let scope: BackupExportScope
        do { scope = try explicitScope.validated() }
        catch { throw BackupRestoreError.invalidFormat(error.localizedDescription) }
        do { _ = try export.personalisation?.validated() }
        catch { throw BackupRestoreError.invalidFormat(error.localizedDescription) }
        if let history = export.achievementNotificationHistory {
            do { _ = try AchievementNotificationHistory.validatedBackupDocument(history) }
            catch { throw BackupRestoreError.invalidFormat(error.localizedDescription) }
        }
        // V13 keeps its legacy backup-ID merge path. V14 additionally requires the immutable V4
        // identity and mutation metadata needed for deterministic cross-device reconciliation.
        for canExport in export.cans {
            try validate(
                canExport,
                requiresStableID: true,
                backupVersion: export.version
            )
            if export.version >= 14 {
                guard canExport.syncID != nil,
                      canExport.createdAt != nil,
                      canExport.updatedAt != nil,
                      canExport.revision != nil,
                      canExport.photoRevision != nil else {
                    throw BackupRestoreError.invalidFormat(
                        "A version 14 can is missing its CloudKit sync identity or mutation metadata."
                    )
                }
            }
        }
        for tag in export.tagNutrition {
            let kind = try tagKind(from: tag.kind)
            guard !tag.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw BackupRestoreError.invalidFormat("A tag has no name.")
            }
            for value in [tag.caffeineMilligrams, tag.taurineMilligrams, tag.sugarGrams] {
                guard value.map({ $0 >= 0 }) ?? true else {
                    throw BackupRestoreError.invalidFormat("A tag contains a negative nutrition value.")
                }
            }
            guard tag.completionTotal.map({ $0 > 0 }) ?? true else {
                throw BackupRestoreError.invalidFormat("A tag contains an invalid completion total.")
            }
            try validateOptionalBrandID(tag.brandIDRaw, field: "tag")
            // V13 writes the taxonomy contract explicitly: collection tags belong to a brand,
            // while special tags remain global and therefore carry no brand ID.
            if kind == .special, tag.brandIDRaw != nil {
                throw BackupRestoreError.invalidFormat("A version 13 special tag must remain global.")
            }
            if kind != .special, tag.brandIDRaw == nil {
                throw BackupRestoreError.invalidFormat("A version 13 flavour or edition tag is missing its brand scope.")
            }
            if export.version >= 14,
               tag.syncID == nil || tag.createdAt == nil || tag.updatedAt == nil || tag.revision == nil {
                throw BackupRestoreError.invalidFormat(
                    "A version 14 tag is missing its CloudKit sync identity or mutation metadata."
                )
            }
        }
        // V13 and v14 stored one brand identity in both the owner field and structured key. Preserve
        // their narrow Monster inference, but never copy source provenance into a v15 owner UUID.
        if export.version <= 14 {
            applyCurrentBackupBrandIdentity(to: &export)
        }
        try validateExpeditionBrandIDs(
            export.expeditions,
            requiresExplicitBrandIDs: true,
            backupVersion: export.version,
            cans: export.cans
        )
        try validateExpeditionAssignmentsAgainstExistingStore(
            export.expeditions,
            existingPacks: existingExpeditionPacks,
            existingAssociations: existingExpeditionAssociations
        )

        var existingByID: [UUID: [Can]] = [:]
        for can in existingCans {
            let identity = export.version >= 14 ? can.syncID : can.backupID
            existingByID[identity, default: []].append(can)
        }

        var validatedPhotoData: [Data?] = []
        var newCans: [(CanExport, Data?)] = []
        var duplicates: [BackupRestoreConflictItem] = []
        var exactDuplicateCount = 0

        for canExport in export.cans {
            validatedPhotoData.append(try referencedPhotoData(for: canExport, entries: parsed.entries))
        }

        // Existing stores can contain preserved duplicate IDs. Restore matches exact records
        // one-to-one, but it never permits the same incoming ID to cross brand boundaries.
        var incomingBrandByID: [UUID: String] = [:]
        for canExport in export.cans {
            let identity = export.version >= 14 ? canExport.syncID : canExport.id
            guard let id = identity, let brandIDRaw = canExport.brandIDRaw else {
                throw BackupRestoreError.invalidFormat(
                    "A version \(export.version) can is missing its stable identity."
                )
            }
            if let existingBrand = incomingBrandByID[id], existingBrand != brandIDRaw {
                throw BackupRestoreError.invalidFormat(
                    "A tracking record ID is used by more than one brand in the backup."
                )
            }
            incomingBrandByID[id] = brandIDRaw
        }
        let incomingIdentities = export.cans.compactMap {
            export.version >= 14 ? $0.syncID : $0.id
        }
        let incomingCountsByID = Dictionary(grouping: incomingIdentities, by: { $0 })
            .mapValues(\.count)
        var matchedExistingPersistentIDs: Set<PersistentIdentifier> = []

        for (index, photoData) in validatedPhotoData.enumerated() {
            let canExport = export.cans[index]
            let identity = export.version >= 14 ? canExport.syncID : canExport.id
            guard let id = identity else {
                throw BackupRestoreError.invalidFormat(
                    "A version \(export.version) can is missing its stable ID."
                )
            }
            let existing: Can?
            if let candidates = existingByID[id], !candidates.isEmpty {
                guard candidates.allSatisfy({ $0.brandIDRaw == canExport.brandIDRaw }) else {
                    throw BackupRestoreError.invalidFormat(
                        "A tracking record ID conflicts with an existing record in another brand."
                    )
                }

                let unmatched = candidates.filter {
                    !matchedExistingPersistentIDs.contains($0.persistentModelID)
                }
                if let exact = unmatched.first(where: {
                    isExactDuplicate(existing: $0, incoming: canExport, photoData: photoData)
                }) {
                    // Match malformed duplicate IDs one-to-one by complete record and image
                    // content. This recognises a freshly exported archive without guessing which
                    // changed duplicate should replace which local object.
                    matchedExistingPersistentIDs.insert(exact.persistentModelID)
                    exactDuplicateCount += 1
                    continue
                }

                if unmatched.isEmpty {
                    // The archive contains another record sharing a preserved duplicate ID.
                    // Merge-only restore keeps it rather than collapsing two user records.
                    existing = nil
                } else if candidates.count == 1, incomingCountsByID[id] == 1 {
                    existing = unmatched[0]
                    matchedExistingPersistentIDs.insert(unmatched[0].persistentModelID)
                } else {
                    throw BackupRestoreError.invalidFormat(
                        "Changed records share one tracking ID and require recovery before restore."
                    )
                }
            } else {
                existing = nil
            }
            if let existing {
                if isExactDuplicate(existing: existing, incoming: canExport, photoData: photoData) {
                    exactDuplicateCount += 1
                } else {
                    duplicates.append(BackupRestoreConflictItem(
                        id: id,
                        existing: existing,
                        incoming: canExport,
                        photoData: photoData
                    ))
                }
            } else {
                newCans.append((canExport, photoData))
            }
        }

        try validateScopeConsistency(export: export, scope: scope)
        let expeditionAnalysis = try analyseExpeditionPacks(
            export.expeditions?.packs ?? [],
            existingPacks: existingExpeditionPacks
        )
        return BackupRestoreAnalysis(
            export: export,
            scope: scope,
            newCans: newCans,
            duplicates: duplicates,
            exactDuplicateCount: exactDuplicateCount,
            expeditionPackConflicts: expeditionAnalysis.conflicts,
            exactExpeditionPackIDs: expeditionAnalysis.exactIDs
        )
    }

    @discardableResult
    static func restore(
        _ analysis: BackupRestoreAnalysis,
        replacingIDs: Set<UUID>,
        replacingExpeditionPackIDs: Set<UUID> = [],
        mode: BackupRestoreMode = .merge,
        context: ModelContext,
        existingTags: [Tag]
    ) throws -> Int {
        if mode == .replace {
            guard analysis.export.version >= 14 else {
                throw BackupRestoreError.unsupportedBackup(
                    "Whole-scope replacement requires a version 14 or newer backup with stable sync identities."
                )
            }
            try deleteRecordsAbsentFromReplacement(analysis, context: context)
        }
        var tagCache: [TagRestoreKey: Tag] = [:]
        var tagsBySyncID = Dictionary(uniqueKeysWithValues: existingTags.map { ($0.syncID, $0) })
        for tag in existingTags {
            let key = TagRestoreKey(
                kindRaw: tag.kind.rawValue,
                brandIDRaw: tag.brandIDRaw,
                normalisedName: tagKey(tag.name)
            )
            tagCache[key] = tagCache[key] ?? tag
        }

        func findOrCreateTag(name: String, kind: TagKind, brandIDRaw: String?) -> Tag {
            let key = TagRestoreKey(
                kindRaw: kind.rawValue,
                brandIDRaw: brandIDRaw,
                normalisedName: tagKey(name)
            )
            if let existing = tagCache[key] { return existing }
            let tag = Tag(
                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                kind: kind,
                brandIDRaw: brandIDRaw
            )
            context.insert(tag)
            tagCache[key] = tag
            return tag
        }

        // The archive carries every tag, including ones which are not currently attached to a can.
        for exportedTag in analysis.export.tagNutrition {
            let kind = try tagKind(from: exportedTag.kind)
            let key = TagRestoreKey(
                kindRaw: kind.rawValue,
                brandIDRaw: exportedTag.brandIDRaw,
                normalisedName: tagKey(exportedTag.name)
            )
            let tag: Tag
            if let syncID = exportedTag.syncID {
                tag = tagsBySyncID[syncID] ?? Tag(
                    syncID: syncID,
                    createdAt: exportedTag.createdAt ?? .now,
                    updatedAt: exportedTag.updatedAt ?? .now,
                    revision: exportedTag.revision ?? 0,
                    name: exportedTag.name.trimmingCharacters(in: .whitespacesAndNewlines),
                    kind: kind,
                    brandIDRaw: exportedTag.brandIDRaw
                )
                if tagsBySyncID[syncID] == nil {
                    context.insert(tag)
                    tagsBySyncID[syncID] = tag
                }
                tagCache[key] = tag
            } else {
                tag = findOrCreateTag(
                    name: exportedTag.name,
                    kind: kind,
                    brandIDRaw: exportedTag.brandIDRaw
                )
            }
            tag.name = exportedTag.name.trimmingCharacters(in: .whitespacesAndNewlines)
            tag.kind = kind
            tag.brandIDRaw = exportedTag.brandIDRaw
            tag.caffeineMilligrams = exportedTag.caffeineMilligrams
            tag.taurineMilligrams = exportedTag.taurineMilligrams
            tag.sugarGrams = exportedTag.sugarGrams
            tag.completionTotal = exportedTag.completionTotal
            if let createdAt = exportedTag.createdAt { tag.createdAt = createdAt }
            if let updatedAt = exportedTag.updatedAt { tag.updatedAt = updatedAt }
            if let revision = exportedTag.revision { tag.revision = revision }
        }

        var count = 0
        for (canExport, photoData) in analysis.newCans {
            context.insert(try buildCan(canExport, photoData: photoData, tagResolver: findOrCreateTag))
            count += 1
        }

        let effectiveReplacingIDs = mode == .replace
            ? Set(analysis.duplicates.map(\.id))
            : replacingIDs
        for item in analysis.duplicates where effectiveReplacingIDs.contains(item.id) {
            try applyExport(item.incoming, photoData: item.photoData, to: item.existing, tagResolver: findOrCreateTag)
            count += 1
        }

        // Restore expedition state after inserting collection records so links can reconnect by backupID.
        if var expeditions = analysis.export.expeditions {
            let conflictIDs = Set(analysis.expeditionPackConflicts.map(\.id))
            let effectivePackIDs = mode == .replace
                ? conflictIDs
                : replacingExpeditionPackIDs
            // Exact packs and skipped conflicts keep their healthy local rows. New packs and
            // explicitly selected same-brand replacements are the only pack bodies restored.
            expeditions.packs.removeAll { incoming in
                if analysis.exactExpeditionPackIDs.contains(incoming.instanceID) { return true }
                if conflictIDs.contains(incoming.instanceID) {
                    return !effectivePackIDs.contains(incoming.instanceID)
                }
                return false
            }
            let skippedConflictIDs = conflictIDs.subtracting(effectivePackIDs)
            if var activeByBrand = expeditions.activePackInstanceIDsByBrand {
                activeByBrand = activeByBrand.filter { !skippedConflictIDs.contains($0.value) }
                expeditions.activePackInstanceIDsByBrand = activeByBrand
            }
            if expeditions.activePackInstanceID.map(skippedConflictIDs.contains) == true {
                expeditions.activePackInstanceID = nil
            }
            try ExpeditionStore.restore(expeditions, context: context)
        }

        return count
    }

    private static func deleteRecordsAbsentFromReplacement(
        _ analysis: BackupRestoreAnalysis,
        context: ModelContext
    ) throws {
        let incomingCanIDs = Set(analysis.export.cans.compactMap(\.syncID))
        let incomingTagIDs = Set(analysis.export.tagNutrition.compactMap(\.syncID))
        let incomingPackIDs = Set(analysis.export.expeditions?.packs.map(\.instanceID) ?? [])
        let incomingAssociationIDs = Set(
            analysis.export.expeditions?.associations.compactMap(\.syncID) ?? []
        )
        let selectedBrandIDRaw = analysis.scope.selectedBrandIDRaw

        func isInScope(brandIDRaw: String?) -> Bool {
            switch analysis.scope.kind {
            case .completeApp:
                return true
            case .selectedBrand:
                return brandIDRaw == selectedBrandIDRaw
            case .preferencesOnly:
                return false
            }
        }

        // Deleting from the managed context intentionally creates CloudKit deletions. The caller
        // must first create a verified local recovery checkpoint and obtain destructive consent.
        for can in try context.fetch(FetchDescriptor<Can>())
        where isInScope(brandIDRaw: can.brandIDRaw) && !incomingCanIDs.contains(can.syncID) {
            context.delete(can)
        }
        for tag in try context.fetch(FetchDescriptor<Tag>())
        where isInScope(brandIDRaw: tag.brandIDRaw)
            && (analysis.scope.kind == .completeApp || tag.kind != .special)
            && !incomingTagIDs.contains(tag.syncID) {
            context.delete(tag)
        }
        for pack in try context.fetch(FetchDescriptor<ExpeditionPack>())
        where isInScope(brandIDRaw: pack.brandIDRaw) && !incomingPackIDs.contains(pack.syncID) {
            context.delete(pack)
        }
        for association in try context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
        where isInScope(brandIDRaw: association.brandIDRaw)
            && !incomingAssociationIDs.contains(association.syncID) {
            context.delete(association)
        }
    }

    private static func parseBackupArchive(
        at url: URL
    ) throws -> (
        export: CollectionExport,
        entries: [String: Data]
    ) {
        // A ZIP container is the provenance boundary for current backups. Raw JSON is rejected
        // before decoding even if its shape is
        // similar to collection.json.
        guard url.pathExtension.localizedCaseInsensitiveCompare("zip") == .orderedSame else {
            throw BackupRestoreError.unsupportedBackup(
                "Select a Sipped v13, v14, or v15 ZIP backup. JSON and older collection files are no longer supported."
            )
        }
        if let fileSize = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           fileSize > StoredZipArchive.maximumArchiveSize {
            throw BackupRestoreError.invalidFormat("The ZIP backup is too large.")
        }
        let fileData: Data
        do { fileData = try Data(contentsOf: url) }
        catch { throw BackupRestoreError.unreadableFile }

        let entries: [String: Data]
        let exportData: Data
        do {
            entries = try StoredZipArchive.readEntries(from: fileData)
            guard let jsonData = entries["collection.json"] else {
                throw BackupRestoreError.missingCollectionJSON
            }
            exportData = jsonData
        } catch let error as BackupRestoreError {
            throw error
        } catch {
            throw BackupRestoreError.invalidFormat(error.localizedDescription)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let export: CollectionExport
        do { export = try decoder.decode(CollectionExport.self, from: exportData) }
        catch {
            // DecodingError descriptions include implementation detail and can echo arbitrary
            // archive content. Convert them to a concise, safe location the person can act on.
            throw BackupRestoreError.invalidFormat(
                formattedDecodingFailure(error, archiveMember: "collection.json")
            )
        }

        guard CollectionExporter.readableVersions.contains(export.version) else {
            throw BackupRestoreError.unsupportedBackup(
                "Version \(export.version) cannot be restored. Sipped restores version 13, 14, and 15 ZIP backups."
            )
        }
        return (export, entries)
    }

    private static func formattedDecodingFailure(
        _ error: Error,
        archiveMember: String
    ) -> String {
        let member = safeArchiveMemberName(archiveMember)
        guard let decodingError = error as? DecodingError else {
            return "\(member) could not be read as a Sipped backup."
        }

        let codingPath: [CodingKey]
        let issue: String
        switch decodingError {
        case .dataCorrupted(let context):
            codingPath = context.codingPath
            issue = "contains invalid data"
        case .keyNotFound(let key, let context):
            codingPath = context.codingPath + [key]
            issue = "is missing required data"
        case .typeMismatch(_, let context):
            codingPath = context.codingPath
            issue = "contains a value of the wrong type"
        case .valueNotFound(_, let context):
            codingPath = context.codingPath
            issue = "contains a missing required value"
        @unknown default:
            return "\(member) could not be read as a Sipped backup."
        }

        let path = safeCodingPath(codingPath)
        let record = codingPath.compactMap(\.intValue).first.map { " (record \($0 + 1))" } ?? ""
        return "\(member) \(issue) at \(path)\(record)."
    }

    private static func safeArchiveMemberName(_ archiveMember: String) -> String {
        // The member is supplied by this importer, but retain only a known safe filename in case
        // a future caller passes an archive path with unexpected or user-controlled segments.
        URL(fileURLWithPath: archiveMember).lastPathComponent == "collection.json"
            ? "collection.json"
            : "the collection data"
    }

    private static func safeCodingPath(_ codingPath: [CodingKey]) -> String {
        guard !codingPath.isEmpty else { return "the backup root" }
        let components = codingPath.map { key -> String in
            if let index = key.intValue { return "[\(index)]" }
            let safeName = key.stringValue.filter { character in
                character.isLetter || character.isNumber || character == "_"
            }
            return safeName.isEmpty ? "field" : safeName
        }
        return components.reduce(into: "") { path, component in
            path += component.hasPrefix("[") || path.isEmpty ? component : ".\(component)"
        }
    }

    private static func isExactDuplicate(
        existing: Can,
        incoming: CanExport,
        photoData: Data?
    ) -> Bool {
        let existingSnapshot = CollectionExporter.canSnapshot(for: existing)
        let existingExport = CollectionExporter.canExport(
            for: existingSnapshot,
            includeInlinePhoto: true
        )
        var comparableExisting = existingExport
        if incoming.syncID == nil {
            // A v13 archive predates V4 mutation metadata. Ignore only those absent successor
            // fields so a legacy archive exported from the same values remains an exact match.
            comparableExisting.syncID = nil
            comparableExisting.createdAt = nil
            comparableExisting.updatedAt = nil
            comparableExisting.revision = nil
            comparableExisting.photoRevision = nil
        }
        return canonicalised(comparableExisting, photoData: existingSnapshot.photoData)
            == canonicalised(incoming, photoData: photoData)
    }

    private static func analyseExpeditionPacks(
        _ incomingPacks: [ExpeditionPackBackup],
        existingPacks: [ExpeditionPack]
    ) throws -> (conflicts: [ExpeditionPackRestoreConflict], exactIDs: Set<UUID>) {
        let existingByID = Dictionary(grouping: existingPacks, by: \.instanceID)
        var seenIncomingIDs: Set<UUID> = []
        var conflicts: [ExpeditionPackRestoreConflict] = []
        var exactIDs: Set<UUID> = []

        for incoming in incomingPacks {
            guard seenIncomingIDs.insert(incoming.instanceID).inserted else {
                throw BackupRestoreError.invalidFormat(
                    "The backup contains the same expedition pack identity more than once."
                )
            }
            guard let matches = existingByID[incoming.instanceID] else { continue }
            guard matches.count == 1, let existing = matches.first else {
                throw BackupRestoreError.invalidFormat(
                    "An expedition pack ID matches more than one local pack and requires recovery."
                )
            }
            guard existing.brandIDRaw == incoming.brandIDRaw else {
                throw BackupRestoreError.invalidFormat(
                    "An expedition pack ID conflicts with an existing pack in another brand."
                )
            }
            if isExactExpeditionPack(existing: existing, incoming: incoming) {
                exactIDs.insert(incoming.instanceID)
            } else {
                conflicts.append(ExpeditionPackRestoreConflict(
                    id: incoming.instanceID,
                    existing: existing,
                    incoming: incoming
                ))
            }
        }
        return (conflicts, exactIDs)
    }

    private static func isExactExpeditionPack(
        existing: ExpeditionPack,
        incoming: ExpeditionPackBackup
    ) -> Bool {
        guard var existingBackup = ExpeditionStore.makeBackup(
            packs: [existing],
            associations: []
        ).packs.first else { return false }
        var incomingBackup = incoming
        existingBackup.lastUpdated = archivePrecision(existingBackup.lastUpdated)
        existingBackup.importedAt = archivePrecision(existingBackup.importedAt)
        incomingBackup.lastUpdated = archivePrecision(incomingBackup.lastUpdated)
        incomingBackup.importedAt = archivePrecision(incomingBackup.importedAt)
        existingBackup.items.sort(by: expeditionItemPrecedes)
        incomingBackup.items.sort(by: expeditionItemPrecedes)
        return existingBackup == incomingBackup
    }

    nonisolated private static func expeditionItemPrecedes(
        _ lhs: ExpeditionItemBackup,
        _ rhs: ExpeditionItemBackup
    ) -> Bool {
        if lhs.originalOrder != rhs.originalOrder { return lhs.originalOrder < rhs.originalOrder }
        return lhs.itemID < rhs.itemID
    }

    private static func canonicalised(_ source: CanExport, photoData: Data?) -> CanExport {
        var value = source
        // Relationship order is an implementation detail, while every user-visible value and
        // image byte remains part of equality. Nil/empty metadata is deliberately kept distinct.
        value.flavourTags.sort()
        value.editionTags.sort()
        value.specialTags.sort()
        value.shelfNames.sort()
        value.contextTags.sort()
        value.occasionTags.sort()
        value.moodTags.sort()
        value.aliases?.sort()
        value.manuallyStoredBarcodes?.sort()
        value.photoFilename = nil
        value.photoBase64 = photoData?.base64EncodedString()
        // V1-V13 ISO-8601 dates are stored at whole-second precision. Normalising the live value
        // prevents a record exported by this device from appearing changed solely due to a lost
        // subsecond component when the same archive is read back.
        value.dateAdded = archivePrecision(value.dateAdded)
        value.dateBought = value.dateBought.map(archivePrecision)
        value.dateDrank = value.dateDrank.map(archivePrecision)
        value.createdAt = value.createdAt.map(archivePrecision)
        value.updatedAt = value.updatedAt.map(archivePrecision)
        return value
    }

    nonisolated private static func archivePrecision(_ date: Date) -> Date {
        Date(timeIntervalSince1970: floor(date.timeIntervalSince1970))
    }

    private static func validateScopeConsistency(
        export: CollectionExport,
        scope: BackupExportScope
    ) throws {
        switch scope.kind {
        case .preferencesOnly:
            guard export.cans.isEmpty,
                  export.tagNutrition.isEmpty,
                  export.expeditions?.packs.isEmpty ?? true,
                  export.expeditions?.associations.isEmpty ?? true,
                  export.achievementNotificationHistory == nil,
                  export.personalisation != nil else {
                throw BackupRestoreError.invalidFormat(
                    "A preferences-only backup contains collection or history data."
                )
            }
        case .completeApp:
            return
        case .selectedBrand:
            guard let selectedBrandIDRaw = scope.selectedBrandIDRaw else {
                throw BackupRestoreError.invalidFormat("A selected-brand backup has no brand ID.")
            }
            guard export.cans.allSatisfy({ $0.brandIDRaw == selectedBrandIDRaw }) else {
                throw BackupRestoreError.invalidFormat("A selected-brand backup contains another brand.")
            }
            guard export.tagNutrition.allSatisfy({ tag in
                tag.kind == TagKind.special.rawValue
                    ? tag.brandIDRaw == nil
                    : tag.brandIDRaw == selectedBrandIDRaw
            }) else {
                throw BackupRestoreError.invalidFormat("A selected-brand backup contains an invalid tag scope.")
            }
            if let expeditions = export.expeditions {
                guard expeditions.packs.allSatisfy({ $0.brandIDRaw == selectedBrandIDRaw }),
                      expeditions.associations.allSatisfy({ $0.brandIDRaw == selectedBrandIDRaw }) else {
                    throw BackupRestoreError.invalidFormat(
                        "A selected-brand backup contains another brand's expedition data."
                    )
                }
            }
            if let history = export.achievementNotificationHistory {
                guard history.handledIdentities.allSatisfy({ identity in
                    identity.scopeRaw == AchievementNotificationIdentity.brandScopeRawValue
                        && identity.brandIDRaw == selectedBrandIDRaw
                }) else {
                    throw BackupRestoreError.invalidFormat(
                        "A selected-brand backup contains global or another brand's history."
                    )
                }
            }
            if let preferences = export.personalisation?.brandPreferences {
                guard preferences.brands.allSatisfy({ $0.brandIDRaw == selectedBrandIDRaw }) else {
                    throw BackupRestoreError.invalidFormat(
                        "A selected-brand backup contains another brand's preferences."
                    )
                }
            }
            if let layout = export.personalisation?.fridgeLayout {
                guard layout.placements.allSatisfy({ $0.brandIDRaw == selectedBrandIDRaw }) else {
                    throw BackupRestoreError.invalidFormat(
                        "A selected-brand backup contains another brand's fridge placement."
                    )
                }
            }
            guard export.personalisation?.appSettings == nil else {
                throw BackupRestoreError.invalidFormat(
                    "A selected-brand backup contains global app settings."
                )
            }
        }
    }

    private static func buildCan(
        _ export: CanExport,
        photoData: Data?,
        tagResolver: (String, TagKind, String?) -> Tag
    ) throws -> Can {
        let status = try status(from: export.status)
        guard let brandIDRaw = export.brandIDRaw else {
            throw BackupRestoreError.invalidFormat("A can is missing its stable brand ID.")
        }
        guard let backupID = export.id else {
            throw BackupRestoreError.invalidFormat("A can is missing its stable ID.")
        }
        let can = Can(
            syncID: export.syncID ?? UUID(),
            name: export.name.trimmingCharacters(in: .whitespacesAndNewlines),
            backupID: backupID,
            createdAt: export.createdAt,
            updatedAt: export.updatedAt,
            revision: export.revision ?? 0,
            brandIDRaw: brandIDRaw,
            catalogueDrinkIDRaw: export.catalogueDrinkIDRaw,
            aliases: export.aliases,
            manuallyStoredBarcodes: export.manuallyStoredBarcodes,
            status: status,
            buyAgain: try buyAgain(from: export.buyAgain, status: status),
            notes: export.notes,
            story: export.story,
            hasStory: export.hasStory,
            hasTexture: export.hasTexture,
            rating: export.rating,
            tasteRating: export.tasteRating,
            canDesignRating: export.canDesignRating,
            chaosRating: export.chaosRating,
            emotionalAttachmentRating: export.emotionalAttachmentRating,
            photoData: photoData,
            photoRevision: export.photoRevision ?? UUID(),
            dateAdded: export.dateAdded,
            dateBought: export.dateBought,
            dateDrank: export.dateDrank,
            customPrice: export.customPrice,
            customCaffeineMilligrams: export.customCaffeineMilligrams,
            customTaurineMilligrams: export.customTaurineMilligrams,
            customSugarGrams: export.customSugarGrams,
            customSizeMilliliters: export.customSizeMilliliters,
            isFavourite: export.isFavourite,
            shelfNames: export.shelfNames,
            contextTags: export.contextTags,
            occasionTag: try occasion(from: export.occasionTag),
            moodTag: try mood(from: export.moodTag),
            occasionTags: export.occasionTags,
            moodTags: export.moodTags,
            temperature: try temperature(from: export.temperature, status: status),
            size: try size(from: export.size),
            flavourTags: export.flavourTags.map { tagResolver($0, .flavour, brandIDRaw) },
            editionTags: export.editionTags.map { tagResolver($0, .edition, brandIDRaw) },
            specialTags: export.specialTags.map { tagResolver($0, .special, nil) }
        )
        can.normalizeForStatus()
        return can
    }

    private static func applyExport(
        _ export: CanExport,
        photoData: Data?,
        to can: Can,
        tagResolver: (String, TagKind, String?) -> Tag
    ) throws {
        let status = try status(from: export.status)
        guard let brandIDRaw = export.brandIDRaw else {
            throw BackupRestoreError.invalidFormat("A can is missing its stable brand ID.")
        }
        can.backupID = export.id ?? can.backupID
        // syncID is immutable and the analysis matched this exact V14 row before replacement.
        // Mutation metadata is restored verbatim so another device can reconcile idempotently.
        if let createdAt = export.createdAt { can.createdAt = createdAt }
        if let updatedAt = export.updatedAt { can.updatedAt = updatedAt }
        if let revision = export.revision { can.revision = revision }
        can.brandIDRaw = brandIDRaw
        can.catalogueDrinkIDRaw = export.catalogueDrinkIDRaw
        can.aliases = export.aliases
        can.manuallyStoredBarcodes = export.manuallyStoredBarcodes
        can.name = export.name.trimmingCharacters(in: .whitespacesAndNewlines)
        can.status = status
        can.buyAgain = try buyAgain(from: export.buyAgain, status: status)
        can.notes = export.notes
        can.story = export.story
        can.hasStory = export.hasStory
        can.hasTexture = export.hasTexture
        can.rating = export.rating
        can.tasteRating = export.tasteRating
        can.canDesignRating = export.canDesignRating
        can.chaosRating = export.chaosRating
        can.emotionalAttachmentRating = export.emotionalAttachmentRating
        if can.replacePhotoData(with: photoData) {
            // Restored replacements receive a fresh cache revision and discard obsolete variants.
            ThumbnailCache.invalidate(for: can.persistentModelID)
        }
        if let photoRevision = export.photoRevision { can.photoRevision = photoRevision }
        can.dateAdded = export.dateAdded
        can.dateBought = export.dateBought
        can.dateDrank = export.dateDrank
        can.customPrice = export.customPrice
        can.customCaffeineMilligrams = export.customCaffeineMilligrams
        can.customTaurineMilligrams = export.customTaurineMilligrams
        can.customSugarGrams = export.customSugarGrams
        can.customSizeMilliliters = export.customSizeMilliliters
        can.isFavourite = export.isFavourite
        can.displayShelfNames = export.shelfNames
        can.displayContextTags = export.contextTags
        can.occasionTag = try occasion(from: export.occasionTag)
        can.moodTag = try mood(from: export.moodTag)
        can.displayOccasionTags = export.occasionTags
        can.displayMoodTags = export.moodTags
        can.temperature = try temperature(from: export.temperature, status: status)
        can.displaySize = try size(from: export.size)
        can.flavourTags = export.flavourTags.map { tagResolver($0, .flavour, brandIDRaw) }
        can.editionTags = export.editionTags.map { tagResolver($0, .edition, brandIDRaw) }
        can.specialTags = export.specialTags.map { tagResolver($0, .special, nil) }
        can.normalizeForStatus()
    }

    private static func applyCurrentBackupBrandIdentity(to export: inout CollectionExport) {
        guard var expeditions = export.expeditions else { return }
        for packIndex in expeditions.packs.indices {
            for itemIndex in expeditions.packs[packIndex].items.indices {
                if expeditions.packs[packIndex].items[itemIndex].brandIDRaw == nil {
                    // Some current v13 backups can contain V1 expedition rows preserved by the V2
                    // migration. Their exact historical global-key prefix is sufficient identity
                    // evidence even though the enclosing current backup is no longer version 12.
                    let key = expeditions.packs[packIndex].items[itemIndex].globalDrinkKey
                    expeditions.packs[packIndex].items[itemIndex].brandIDRaw =
                        LegacyBrandCompatibility.provenBrandID(fromGlobalDrinkKey: key)?.rawValue
                }
            }

            if expeditions.packs[packIndex].brandIDRaw == nil {
                let itemBrands = expeditions.packs[packIndex].items.map(\.brandIDRaw)
                let provenBrands = Set(itemBrands.compactMap { $0 })
                // Empty, mixed-brand and partially unproven packs keep nil rather than borrowing
                // identity from the pack title, country or old display-brand strings.
                if !itemBrands.isEmpty, itemBrands.allSatisfy({ $0 != nil }), provenBrands.count == 1 {
                    expeditions.packs[packIndex].brandIDRaw = provenBrands.first
                }
            }
        }
        for index in expeditions.associations.indices where expeditions.associations[index].brandIDRaw == nil {
            let key = expeditions.associations[index].globalDrinkKey
            expeditions.associations[index].brandIDRaw =
                LegacyBrandCompatibility.provenBrandID(fromGlobalDrinkKey: key)?.rawValue
        }
        export.expeditions = expeditions
    }

    private static func validateOptionalBrandID(_ rawValue: String?, field: String) throws {
        guard let rawValue else { return }
        // Unknown raw values are accepted byte-for-byte; only an empty identifier is unusable.
        guard !rawValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw BackupRestoreError.invalidFormat("A \(field) contains an empty brand ID.")
        }
    }

    private static func validateExpeditionBrandIDs(
        _ payload: ExpeditionBackupPayload?,
        requiresExplicitBrandIDs: Bool,
        backupVersion: Int,
        cans: [CanExport]
    ) throws {
        guard let payload else { return }

        // V15 keeps the local owner in brandIDRaw while the structured key carries portable source
        // provenance. These inverse maps enforce the durable one-to-one assignment without adding
        // another field to the backup document.
        var ownerBySourceBrandIDRaw: [String: String] = [:]
        var sourceByOwnerBrandIDRaw: [String: String] = [:]

        for pack in payload.packs {
            if backupVersion >= 14,
               pack.createdAt == nil || pack.updatedAt == nil || pack.revision == nil {
                throw BackupRestoreError.invalidFormat(
                    "A version \(backupVersion) expedition pack is missing mutation metadata."
                )
            }
            try validateOptionalBrandID(pack.brandIDRaw, field: "pack")
            if requiresExplicitBrandIDs, pack.brandIDRaw == nil {
                throw BackupRestoreError.invalidFormat(
                    "A scoped expedition pack is missing its brand ID."
                )
            }

            var packSourceBrandIDs: Set<String> = []
            for item in pack.items {
                if backupVersion >= 14,
                   item.syncID == nil || item.createdAt == nil
                    || item.updatedAt == nil || item.revision == nil {
                    throw BackupRestoreError.invalidFormat(
                        "A version \(backupVersion) expedition item is missing its stable sync identity."
                    )
                }
                try validateOptionalBrandID(item.brandIDRaw, field: "expedition item")
                if requiresExplicitBrandIDs, item.brandIDRaw == nil {
                    throw BackupRestoreError.invalidFormat(
                        "A scoped expedition item is missing its brand ID."
                    )
                }
                if let packBrandIDRaw = pack.brandIDRaw,
                   let itemBrandIDRaw = item.brandIDRaw,
                   packBrandIDRaw != itemBrandIDRaw {
                    // Every backup version scopes the item to its enclosing local pack owner.
                    throw BackupRestoreError.invalidFormat(
                        "An expedition pack brand does not match one of its item brands."
                    )
                }

                if backupVersion >= 15 {
                    guard let sourceBrandIDRaw = expeditionSourceBrandIDRaw(
                        from: item.globalDrinkKey
                    ) else {
                        throw BackupRestoreError.invalidFormat(
                            "A version 15 expedition item has no valid source brand in its global drink key."
                        )
                    }
                    packSourceBrandIDs.insert(sourceBrandIDRaw)
                } else {
                    // V13/v14 used brandIDRaw for both ownership and structured-key provenance.
                    try validateStructuredKeyBrand(
                        globalDrinkKey: item.globalDrinkKey,
                        explicitBrandIDRaw: item.brandIDRaw,
                        field: "expedition item"
                    )
                }
            }

            if backupVersion >= 15 {
                guard let ownerBrandIDRaw = pack.brandIDRaw else { continue }
                guard let sourceBrandIDRaw = packSourceBrandIDs.first,
                      packSourceBrandIDs.count == 1 else {
                    let detail = packSourceBrandIDs.isEmpty
                        ? "has no items from which to prove its source brand"
                        : "contains more than one source brand"
                    throw BackupRestoreError.invalidFormat(
                        "A version 15 expedition pack \(detail)."
                    )
                }
                try registerExpeditionBrandPairing(
                    sourceBrandIDRaw: sourceBrandIDRaw,
                    ownerBrandIDRaw: ownerBrandIDRaw,
                    ownerBySourceBrandIDRaw: &ownerBySourceBrandIDRaw,
                    sourceByOwnerBrandIDRaw: &sourceByOwnerBrandIDRaw
                )
            }
        }

        for association in payload.associations {
            if backupVersion >= 14,
               association.syncID == nil || association.createdAt == nil
                || association.revision == nil {
                throw BackupRestoreError.invalidFormat(
                    "A version \(backupVersion) drink association is missing its stable sync identity."
                )
            }
            try validateOptionalBrandID(association.brandIDRaw, field: "drink association")
            if requiresExplicitBrandIDs, association.brandIDRaw == nil {
                throw BackupRestoreError.invalidFormat(
                    "A scoped drink association is missing its brand ID."
                )
            }

            if backupVersion >= 15 {
                guard let ownerBrandIDRaw = association.brandIDRaw,
                      let sourceBrandIDRaw = expeditionSourceBrandIDRaw(
                        from: association.globalDrinkKey
                      ) else {
                    throw BackupRestoreError.invalidFormat(
                        "A version 15 drink association has no valid source brand in its global drink key."
                    )
                }
                try registerExpeditionBrandPairing(
                    sourceBrandIDRaw: sourceBrandIDRaw,
                    ownerBrandIDRaw: ownerBrandIDRaw,
                    ownerBySourceBrandIDRaw: &ownerBySourceBrandIDRaw,
                    sourceByOwnerBrandIDRaw: &sourceByOwnerBrandIDRaw
                )
                try validateAssociationTargetOwner(
                    association,
                    ownerBrandIDRaw: ownerBrandIDRaw,
                    cans: cans
                )
            } else {
                try validateStructuredKeyBrand(
                    globalDrinkKey: association.globalDrinkKey,
                    explicitBrandIDRaw: association.brandIDRaw,
                    field: "drink association"
                )
            }
        }

        if let activeByBrand = payload.activePackInstanceIDsByBrand {
            for (brandIDRaw, instanceID) in activeByBrand {
                try validateOptionalBrandID(brandIDRaw, field: "active expedition selection")
                guard payload.packs.contains(where: {
                    $0.instanceID == instanceID && $0.brandIDRaw == brandIDRaw
                }) else {
                    throw BackupRestoreError.invalidFormat(
                        "An active expedition selection does not match its pack brand."
                    )
                }
            }
        }
    }

    private static func expeditionSourceBrandIDRaw(from globalDrinkKey: String) -> String? {
        guard let encodedBrandID = LegacyBrandCompatibility.structurallyEncodedBrandID(
            fromGlobalDrinkKey: globalDrinkKey
        ) else {
            return nil
        }
        // The original `monster:` keys and current `monster-energy:` keys are the only intentional
        // source alias. All other raw identifiers remain byte-exact and case-sensitive.
        return encodedBrandID.rawValue == "monster"
            ? BrandID.monsterEnergy.rawValue
            : encodedBrandID.rawValue
    }

    private static func validateExpeditionAssignmentsAgainstExistingStore(
        _ incoming: ExpeditionBackupPayload?,
        existingPacks: [ExpeditionPack],
        existingAssociations: [GlobalDrinkAssociation]
    ) throws {
        guard let incoming, !incoming.packs.isEmpty || !incoming.associations.isEmpty else { return }

        // Backup merge must respect an assignment already proven by either a local pack or a saved
        // link. Validate the combined ledger before preview so restore cannot create a conflict that
        // the ordinary importer would reject before mutation.
        var ownerBySourceBrandIDRaw: [String: String] = [:]
        var sourceByOwnerBrandIDRaw: [String: String] = [:]
        func register(sourceBrandIDRaw: String, ownerBrandIDRaw: String) throws {
            try registerExpeditionBrandPairing(
                sourceBrandIDRaw: sourceBrandIDRaw,
                ownerBrandIDRaw: ownerBrandIDRaw,
                ownerBySourceBrandIDRaw: &ownerBySourceBrandIDRaw,
                sourceByOwnerBrandIDRaw: &sourceByOwnerBrandIDRaw
            )
        }

        for pack in existingPacks {
            guard let ownerBrandIDRaw = pack.brandIDRaw,
                  !ownerBrandIDRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !pack.items.isEmpty,
                  pack.items.allSatisfy({ $0.brandIDRaw == ownerBrandIDRaw }) else {
                throw BackupRestoreError.invalidFormat(
                    "Stored expedition data contains an incomplete local owner assignment."
                )
            }
            let sourceBrandIDs = Set(pack.items.compactMap {
                expeditionSourceBrandIDRaw(from: $0.globalDrinkKey)
            })
            guard sourceBrandIDs.count == 1,
                  pack.items.allSatisfy({
                      expeditionSourceBrandIDRaw(from: $0.globalDrinkKey) != nil
                  }),
                  let sourceBrandIDRaw = sourceBrandIDs.first else {
                throw BackupRestoreError.invalidFormat(
                    "Stored expedition data contains an empty, mixed, or unproven source assignment."
                )
            }
            try register(
                sourceBrandIDRaw: sourceBrandIDRaw,
                ownerBrandIDRaw: ownerBrandIDRaw
            )
        }

        for association in existingAssociations {
            // Free-form repair links remain locally scoped but cannot prove portable source identity.
            guard let sourceBrandIDRaw = expeditionSourceBrandIDRaw(
                from: association.globalDrinkKey
            ) else { continue }
            guard let ownerBrandIDRaw = association.brandIDRaw,
                  !ownerBrandIDRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw BackupRestoreError.invalidFormat(
                    "Stored expedition links contain an incomplete local owner assignment."
                )
            }
            try register(
                sourceBrandIDRaw: sourceBrandIDRaw,
                ownerBrandIDRaw: ownerBrandIDRaw
            )
        }

        for pack in incoming.packs {
            guard let ownerBrandIDRaw = pack.brandIDRaw,
                  let sourceBrandIDRaw = pack.items.first.flatMap({
                      expeditionSourceBrandIDRaw(from: $0.globalDrinkKey)
                  }) else { continue }
            try register(
                sourceBrandIDRaw: sourceBrandIDRaw,
                ownerBrandIDRaw: ownerBrandIDRaw
            )
        }
        for association in incoming.associations {
            guard let ownerBrandIDRaw = association.brandIDRaw,
                  let sourceBrandIDRaw = expeditionSourceBrandIDRaw(
                      from: association.globalDrinkKey
                  ) else { continue }
            try register(
                sourceBrandIDRaw: sourceBrandIDRaw,
                ownerBrandIDRaw: ownerBrandIDRaw
            )
        }
    }

    private static func registerExpeditionBrandPairing(
        sourceBrandIDRaw: String,
        ownerBrandIDRaw: String,
        ownerBySourceBrandIDRaw: inout [String: String],
        sourceByOwnerBrandIDRaw: inout [String: String]
    ) throws {
        if let existingOwner = ownerBySourceBrandIDRaw[sourceBrandIDRaw],
           existingOwner != ownerBrandIDRaw {
            throw BackupRestoreError.invalidFormat(
                "An expedition source brand is assigned to more than one local owner."
            )
        }
        if let existingSource = sourceByOwnerBrandIDRaw[ownerBrandIDRaw],
           existingSource != sourceBrandIDRaw {
            throw BackupRestoreError.invalidFormat(
                "A local expedition owner is assigned to more than one source brand."
            )
        }
        ownerBySourceBrandIDRaw[sourceBrandIDRaw] = ownerBrandIDRaw
        sourceByOwnerBrandIDRaw[ownerBrandIDRaw] = sourceBrandIDRaw
    }

    private static func validateAssociationTargetOwner(
        _ association: ExpeditionAssociationBackup,
        ownerBrandIDRaw: String,
        cans: [CanExport]
    ) throws {
        let targetCandidates: [CanExport]
        if let targetCanSyncID = association.targetCanSyncID {
            // V14+ sync identity is authoritative even if the legacy backup ID is duplicated.
            targetCandidates = cans.filter { $0.syncID == targetCanSyncID }
        } else if let targetDrinkBackupID = association.targetDrinkBackupID {
            targetCandidates = cans.filter { $0.id == targetDrinkBackupID }
        } else {
            targetCandidates = []
        }

        guard targetCandidates.isEmpty || targetCandidates.contains(where: {
            $0.brandIDRaw == ownerBrandIDRaw
        }) else {
            throw BackupRestoreError.invalidFormat(
                "A drink association owner does not match its target can owner."
            )
        }
    }

    private static func validateStructuredKeyBrand(
        globalDrinkKey: String,
        explicitBrandIDRaw: String?,
        field: String
    ) throws {
        if explicitBrandIDRaw == BrandID.monsterEnergy.rawValue,
           LegacyBrandCompatibility.provenBrandID(fromGlobalDrinkKey: globalDrinkKey) == .monsterEnergy {
            // `monster:` is the exact historical predecessor of `monster-energy:`. Once inferred,
            // compare it as the same stable brand without weakening validation for any other key.
            return
        }
        guard let keyBrand = LegacyBrandCompatibility.structurallyEncodedBrandID(
            fromGlobalDrinkKey: globalDrinkKey
        ), let explicitBrandIDRaw else {
            return
        }
        guard keyBrand.rawValue == explicitBrandIDRaw else {
            throw BackupRestoreError.invalidFormat(
                "An \(field) brand does not match its global drink key."
            )
        }
    }

    private static func validate(_ export: CanExport, requiresStableID: Bool, backupVersion: Int) throws {
        guard !export.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw BackupRestoreError.invalidFormat("A can has no name.")
        }
        guard !requiresStableID || export.id != nil else {
            throw BackupRestoreError.invalidFormat("A version \(backupVersion) can is missing its stable ID.")
        }
        // A v13 restore must never infer brand ownership from a drink's name or history. Reject the
        // record at the provenance boundary so callers receive a precise, actionable error.
        guard !requiresStableID || export.brandIDRaw != nil else {
            throw BackupRestoreError.invalidFormat("A version \(backupVersion) can is missing its stable brand ID.")
        }
        try validateOptionalBrandID(export.brandIDRaw, field: "can")
        if let catalogueDrinkIDRaw = export.catalogueDrinkIDRaw,
           catalogueDrinkIDRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw BackupRestoreError.invalidFormat("A can contains an empty catalogue drink ID.")
        }
        _ = try status(from: export.status)
        _ = try size(from: export.size)
        _ = try buyAgain(from: export.buyAgain, status: try status(from: export.status))
        _ = try temperature(from: export.temperature, status: try status(from: export.status))
        _ = try occasion(from: export.occasionTag)
        _ = try mood(from: export.moodTag)
        guard export.customPrice.map({ $0.isFinite && $0 >= 0 }) ?? true else {
            throw BackupRestoreError.invalidFormat("A can contains an invalid custom price.")
        }
        for value in [export.rating, export.tasteRating, export.canDesignRating, export.chaosRating, export.emotionalAttachmentRating] {
            guard value.map({ $0.isFinite && (0...5).contains($0) }) ?? true else {
                throw BackupRestoreError.invalidFormat("A can contains a rating outside the 0 to 5 range.")
            }
        }
        for value in [export.customCaffeineMilligrams, export.customTaurineMilligrams, export.customSugarGrams] {
            guard value.map({ $0 >= 0 }) ?? true else {
                throw BackupRestoreError.invalidFormat("A can contains a negative nutrition value.")
            }
        }
        guard export.customSizeMilliliters.map({ $0 > 0 }) ?? true else {
            throw BackupRestoreError.invalidFormat("A can contains an invalid custom size.")
        }
        // Empty relationship names cannot be repaired through the normal tag editor after restore.
        let relationshipNames = export.flavourTags + export.editionTags + export.specialTags
        guard relationshipNames.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            throw BackupRestoreError.invalidFormat("A can contains a tag with no name.")
        }
    }

    private static func referencedPhotoData(for export: CanExport, entries: [String: Data]) throws -> Data? {
        if let filename = export.photoFilename {
            guard filename.hasPrefix("images/"),
                  !filename.contains(".."),
                  !filename.hasPrefix("/") else {
                throw BackupRestoreError.invalidFormat("A can contains an unsafe photo attachment path.")
            }
            guard let data = entries[filename] else {
                throw BackupRestoreError.invalidFormat("A can references a photo that is missing from the ZIP.")
            }
            return data
        }
        if let base64 = export.photoBase64 {
            guard let data = Data(base64Encoded: base64) else {
                throw BackupRestoreError.invalidFormat("A can contains invalid photo data.")
            }
            return data
        }
        return nil
    }

    private static func tagKey(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).localizedLowercase
    }

    private static func status(from rawValue: String) throws -> CanStatus {
        guard let value = CanStatus(rawValue: rawValue) else {
            throw BackupRestoreError.invalidFormat("Unknown can status '\(rawValue)'.")
        }
        return value
    }

    private static func tagKind(from rawValue: String) throws -> TagKind {
        guard let value = TagKind(rawValue: rawValue) else {
            throw BackupRestoreError.invalidFormat("Unknown tag kind '\(rawValue)'.")
        }
        return value
    }

    private static func size(from rawValue: String?) throws -> CanSize {
        guard let rawValue else { return .ml500 }
        guard let value = CanSize(rawValue: rawValue) else {
            throw BackupRestoreError.invalidFormat("Unknown can size '\(rawValue)'.")
        }
        return value
    }

    private static func buyAgain(from rawValue: String?, status: CanStatus) throws -> BuyAgain? {
        guard let rawValue else { return status == .drank ? .unsure : nil }
        guard let value = BuyAgain(rawValue: rawValue) else {
            throw BackupRestoreError.invalidFormat("Unknown buy-again value '\(rawValue)'.")
        }
        return value
    }

    private static func temperature(from rawValue: String?, status: CanStatus) throws -> DrinkTemperature? {
        guard let rawValue else { return nil }
        guard let value = DrinkTemperature(rawValue: rawValue) else {
            throw BackupRestoreError.invalidFormat("Unknown temperature '\(rawValue)'.")
        }
        return value
    }

    private static func occasion(from rawValue: String?) throws -> CanOccasion? {
        guard let rawValue else { return nil }
        guard let value = CanOccasion(rawValue: rawValue) else {
            throw BackupRestoreError.invalidFormat("Unknown occasion '\(rawValue)'.")
        }
        return value
    }

    private static func mood(from rawValue: String?) throws -> CanMood? {
        guard let rawValue else { return nil }
        guard let value = CanMood(rawValue: rawValue) else {
            throw BackupRestoreError.invalidFormat("Unknown mood '\(rawValue)'.")
        }
        return value
    }
}
