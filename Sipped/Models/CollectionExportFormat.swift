import CryptoKit
import Foundation
import SwiftData

nonisolated struct CollectionExport: Codable, Sendable {
    var version: Int
    var exportDate: Date
    var cans: [CanExport]
    var tagNutrition: [TagNutritionExport]
    var expeditions: ExpeditionBackupPayload?
    // Optional V13 app payloads keep early collection-only V13 archives readable. New exports
    // always write explicit scope metadata; older V13 files decode as legacy collection merges.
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
    // Archives written from version 9 onward use this durable identity for duplicate detection.
    // It remains optional so earlier name/date archives still import through the legacy fallback.
    var id: UUID?
    // Brand identity is optional in the Codable shape so v1-v12 remains readable. V13 validation
    // requires a non-empty value before any record is applied to the live store.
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

    // Support importing archives written with the old "varietyTags" key
    enum CodingKeys: String, CodingKey {
        case id, brandIDRaw, catalogueDrinkIDRaw, aliases, manuallyStoredBarcodes
        case name, flavourTags, editionTags, specialTags, status, buyAgain, rating
        case tasteRating, canDesignRating, chaosRating, emotionalAttachmentRating
        case notes, story
        case dateAdded, dateBought, dateDrank, customPrice, customCaffeineMilligrams, customTaurineMilligrams, customSugarGrams, customSizeMilliliters, isFavourite, shelfNames, contextTags, occasionTag, moodTag, occasionTags, moodTags, temperature, size, photoFilename, photoBase64
        case legacyVarietyTags = "varietyTags"
    }

    init(id: UUID?, brandIDRaw: String? = BrandID.monsterEnergy.rawValue,
         catalogueDrinkIDRaw: String? = nil, aliases: [String]? = nil,
         manuallyStoredBarcodes: [String]? = nil, name: String, flavourTags: [String],
         editionTags: [String], specialTags: [String], status: String,
         buyAgain: String?, rating: Double, tasteRating: Double?, canDesignRating: Double?,
         chaosRating: Double?, emotionalAttachmentRating: Double?, notes: String, story: String, dateAdded: Date,
         dateBought: Date?, dateDrank: Date?, customPrice: Double?, customCaffeineMilligrams: Int?, customTaurineMilligrams: Int?, customSugarGrams: Int?, customSizeMilliliters: Int?, isFavourite: Bool, shelfNames: [String],
        contextTags: [String], occasionTag: String?, moodTag: String?, occasionTags: [String] = [], moodTags: [String] = [], temperature: String?, size: String?, photoFilename: String?, photoBase64: String?) {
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
        id = try c.decodeIfPresent(UUID.self, forKey: .id)
        brandIDRaw = try c.decodeIfPresent(String.self, forKey: .brandIDRaw)
        catalogueDrinkIDRaw = try c.decodeIfPresent(String.self, forKey: .catalogueDrinkIDRaw)
        aliases = try c.decodeIfPresent([String].self, forKey: .aliases)
        manuallyStoredBarcodes = try c.decodeIfPresent([String].self, forKey: .manuallyStoredBarcodes)
        name = try c.decode(String.self, forKey: .name)
        flavourTags = try c.decodeIfPresent([String].self, forKey: .flavourTags) ?? []
        editionTags = try c.decodeIfPresent([String].self, forKey: .editionTags)
            ?? (try c.decodeIfPresent([String].self, forKey: .legacyVarietyTags) ?? [])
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
    nonisolated static let currentVersion = 13
    nonisolated static let minimumSupportedVersion = 1
    // This boundary is a compatibility contract: later format bumps must never make a missing
    // brand field look like a legacy Monster record.
    nonisolated static let lastBrandlessVersion = 12

    struct Snapshot: Sendable {
        var cans: [CanSnapshot]
        var tagNutrition: [TagNutritionExport]
        var expeditions: ExpeditionBackupPayload?
        var backupScope: BackupExportScope
        var personalisation: BackupPersonalisation?
        var achievementNotificationHistory: AchievementNotificationHistoryDocument?
    }

    struct CanSnapshot: Sendable {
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

    nonisolated static func makeZipData(snapshot: Snapshot) throws -> Data {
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
                let filename = "images/can-\(can.id.uuidString.lowercased())-\(photoHash).bin"
                if let existing = imageEntries[filename], existing != photoData {
                    // A SHA-256 collision must fail closed rather than attach the wrong image.
                    throw StoredZipArchive.ZipError.invalidArchive
                }
                imageEntries[filename] = photoData
                photoFilename = filename
            } else {
                photoFilename = nil
            }

            return canExport(for: can, photoFilename: photoFilename)
        }

        let export = CollectionExport(
            version: currentVersion,
            exportDate: .now,
            cans: exportCans,
            tagNutrition: snapshot.tagNutrition,
            expeditions: snapshot.expeditions,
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
        case .legacyCollection:
            scopeSlug = "collection"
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
        achievementNotificationHistory: AchievementNotificationHistoryDocument? = nil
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
            appSettings: appSettings
        )
        let projectedHistory = projectedAchievementHistory(
            achievementNotificationHistory,
            selection: selection
        )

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
        appSettings: BackupAppSettings?
    ) -> BackupPersonalisation? {
        switch selection {
        case .completeApp, .preferencesOnly:
            guard brandPreferences != nil || fridgeLayout != nil || appSettings != nil else {
                return nil
            }
            return BackupPersonalisation(
                brandPreferences: brandPreferences,
                fridgeLayout: fridgeLayout,
                appSettings: appSettings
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
            // to one brand. The per-brand theme remains in the scoped preference entry.
            return BackupPersonalisation(
                brandPreferences: scopedPreferences,
                fridgeLayout: scopedLayout,
                appSettings: nil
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

struct ImportDuplicateItem: Identifiable {
    // The durable record ID keeps conflict choices stable while SwiftUI redraws the preview.
    let id: UUID
    let existing: Can
    let incoming: CanExport
    let photoData: Data?

    init(id: UUID? = nil, existing: Can, incoming: CanExport, photoData: Data?) {
        self.id = id ?? incoming.id ?? existing.backupID
        self.existing = existing
        self.incoming = incoming
        self.photoData = photoData
    }
}

struct ExpeditionPackImportConflict: Identifiable {
    let id: UUID
    let existing: ExpeditionPack
    let incoming: ExpeditionPackBackup
}

struct ImportAnalysis: Identifiable {
    let id = UUID()
    let export: CollectionExport
    let scope: BackupExportScope
    let newCans: [(CanExport, Data?)]
    let duplicates: [ImportDuplicateItem]
    let exactDuplicateCount: Int
    let expeditionPackConflicts: [ExpeditionPackImportConflict]
    let exactExpeditionPackIDs: Set<UUID>

    var exactExpeditionPackCount: Int { exactExpeditionPackIDs.count }

    init(
        export: CollectionExport,
        scope: BackupExportScope? = nil,
        newCans: [(CanExport, Data?)],
        duplicates: [ImportDuplicateItem],
        exactDuplicateCount: Int = 0,
        expeditionPackConflicts: [ExpeditionPackImportConflict] = [],
        exactExpeditionPackIDs: Set<UUID> = []
    ) {
        self.export = export
        self.scope = scope ?? export.backupScope ?? BackupExportScope(kind: .legacyCollection)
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
}

enum CollectionImporter {
    private struct TagImportKey: Hashable {
        let kindRaw: String
        let brandIDRaw: String?
        let normalisedName: String
    }

    enum ImportError: LocalizedError {
        case unreadableFile
        case invalidFormat(String)
        case missingCollectionJSON

        var errorDescription: String? {
            switch self {
            case .unreadableFile: "Couldn't read the selected file."
            case .invalidFormat(let detail): "Invalid file format: \(detail)"
            case .missingCollectionJSON: "The zip archive doesn't contain collection.json."
            }
        }
    }

    static func analyze(
        at url: URL,
        existingCans: [Can],
        existingExpeditionPacks: [ExpeditionPack] = []
    ) throws -> ImportAnalysis {
        let parsed = try parseArchive(at: url)
        var export = parsed.export
        let scope: BackupExportScope
        if let explicitScope = export.backupScope {
            guard export.version == CollectionExporter.currentVersion else {
                throw ImportError.invalidFormat("A legacy backup contains modern scope metadata.")
            }
            do { scope = try explicitScope.validated() }
            catch { throw ImportError.invalidFormat(error.localizedDescription) }
        } else {
            // Collection-only V13 files from early integration builds remain additive imports.
            scope = BackupExportScope(kind: .legacyCollection)
        }
        do { _ = try export.personalisation?.validated() }
        catch { throw ImportError.invalidFormat(error.localizedDescription) }
        if let history = export.achievementNotificationHistory {
            do { _ = try AchievementNotificationHistory.validatedBackupDocument(history) }
            catch { throw ImportError.invalidFormat(error.localizedDescription) }
        }
        // Version 9 introduced durable drink IDs; later backup-version bumps must not weaken that validation.
        let requiresStableIDs = export.version >= 9

        // Validate the established Sipped fields before assigning any implicit legacy identity.
        // Successfully decoding a version number alone is not treated as evidence of provenance.
        for canExport in export.cans {
            try validate(
                canExport,
                requiresStableID: requiresStableIDs,
                backupVersion: export.version
            )
        }
        for tag in export.tagNutrition {
            let kind = try tagKind(from: tag.kind)
            guard !tag.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ImportError.invalidFormat("A tag has no name.")
            }
            for value in [tag.caffeineMilligrams, tag.taurineMilligrams, tag.sugarGrams] {
                guard value.map({ $0 >= 0 }) ?? true else {
                    throw ImportError.invalidFormat("A tag contains a negative nutrition value.")
                }
            }
            guard tag.completionTotal.map({ $0 > 0 }) ?? true else {
                throw ImportError.invalidFormat("A tag contains an invalid completion total.")
            }
            try validateOptionalBrandID(tag.brandIDRaw, field: "tag")
            if export.version > CollectionExporter.lastBrandlessVersion {
                // V13 writes the taxonomy contract explicitly: collection tags belong to a
                // brand, while special tags remain global and therefore carry no brand ID.
                if kind == .special, tag.brandIDRaw != nil {
                    throw ImportError.invalidFormat("A version 13 special tag must remain global.")
                }
                if kind != .special, tag.brandIDRaw == nil {
                    throw ImportError.invalidFormat("A version 13 flavour or edition tag is missing its brand scope.")
                }
            }
        }
        // Assign identity only from the structurally proven legacy contracts before expedition
        // scope validation. This also upgrades V1 expedition rows carried inside a current v13
        // archive; no model or preference state has been touched at this point.
        try applyCompatibleBrandIdentity(
            to: &export,
            legacyBrandInferenceProven: parsed.legacyBrandInferenceProven
        )
        try validateExpeditionBrandIDs(
            export.expeditions,
            requiresExplicitBrandIDs: export.backupScope != nil
        )

        var existingByID: [UUID: [Can]] = [:]
        var existingByLegacyKey: [String: Can] = [:]
        for can in existingCans {
            existingByID[can.backupID, default: []].append(can)
            // Legacy archives are structurally proven Monster data. Including brand identity in
            // the fallback key prevents a same-name/date Red Bull row becoming its replacement.
            existingByLegacyKey[legacyCanKey(
                name: can.name,
                date: can.dateAdded,
                brandIDRaw: can.brandIDRaw
            )] = can
        }

        var validatedPhotoData: [Data?] = []
        var newCans: [(CanExport, Data?)] = []
        var duplicates: [ImportDuplicateItem] = []
        var exactDuplicateCount = 0

        for canExport in export.cans {
            validatedPhotoData.append(try referencedPhotoData(for: canExport, entries: parsed.entries))
        }

        // Duplicate durable IDs are preserved deliberately during lossless legacy migration. They
        // are valid only within one brand; cross-brand reuse remains an unsafe identity conflict.
        var incomingBrandByID: [UUID: String] = [:]
        var incomingLegacyKeys: Set<String> = []
        for canExport in export.cans {
            if let id = canExport.id, let brandIDRaw = canExport.brandIDRaw {
                if let existingBrand = incomingBrandByID[id], existingBrand != brandIDRaw {
                    throw ImportError.invalidFormat(
                        "A tracking record ID is used by more than one brand in the backup."
                    )
                }
                incomingBrandByID[id] = brandIDRaw
            } else {
                let key = importIdentity(for: canExport)
                guard incomingLegacyKeys.insert(key).inserted else {
                    throw ImportError.invalidFormat(
                        "The backup contains the same legacy can identity more than once."
                    )
                }
            }
        }
        let incomingCountsByID = Dictionary(grouping: export.cans.compactMap(\.id), by: { $0 })
            .mapValues(\.count)
        var matchedExistingPersistentIDs: Set<PersistentIdentifier> = []

        for (index, photoData) in validatedPhotoData.enumerated() {
            let canExport = export.cans[index]
            let existing: Can?
            if let id = canExport.id, let candidates = existingByID[id], !candidates.isEmpty {
                guard candidates.allSatisfy({ $0.brandIDRaw == canExport.brandIDRaw }) else {
                    throw ImportError.invalidFormat(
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
                    // The archive contains an additional record sharing a preserved legacy ID.
                    // Additive import keeps it rather than collapsing two user records into one.
                    existing = nil
                } else if candidates.count == 1, incomingCountsByID[id] == 1 {
                    existing = unmatched[0]
                    matchedExistingPersistentIDs.insert(unmatched[0].persistentModelID)
                } else {
                    throw ImportError.invalidFormat(
                        "Changed records share one legacy tracking ID and require recovery before import."
                    )
                }
            } else if canExport.id == nil {
                existing = existingByLegacyKey[legacyCanKey(
                    name: canExport.name,
                    date: canExport.dateAdded,
                    brandIDRaw: canExport.brandIDRaw ?? BrandID.monsterEnergy.rawValue
                )]
            } else {
                existing = nil
            }
            if let existing {
                if isExactDuplicate(existing: existing, incoming: canExport, photoData: photoData) {
                    exactDuplicateCount += 1
                } else {
                    duplicates.append(ImportDuplicateItem(
                        id: canExport.id ?? existing.backupID,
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
        return ImportAnalysis(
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
    static func execute(
        _ analysis: ImportAnalysis,
        replacingIDs: Set<UUID>,
        replacingExpeditionPackIDs: Set<UUID> = [],
        context: ModelContext,
        existingTags: [Tag]
    ) throws -> Int {
        var tagCache: [TagImportKey: Tag] = [:]
        for tag in existingTags {
            let key = TagImportKey(
                kindRaw: tag.kind.rawValue,
                brandIDRaw: tag.brandIDRaw,
                normalisedName: tagKey(tag.name)
            )
            tagCache[key] = tagCache[key] ?? tag
        }

        func findOrCreateTag(name: String, kind: TagKind, brandIDRaw: String?) -> Tag {
            let key = TagImportKey(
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
            let tag = findOrCreateTag(
                name: exportedTag.name,
                kind: kind,
                brandIDRaw: exportedTag.brandIDRaw
            )
            tag.caffeineMilligrams = exportedTag.caffeineMilligrams
            tag.taurineMilligrams = exportedTag.taurineMilligrams
            tag.sugarGrams = exportedTag.sugarGrams
            tag.completionTotal = exportedTag.completionTotal
        }

        var count = 0
        for (canExport, photoData) in analysis.newCans {
            context.insert(try buildCan(canExport, photoData: photoData, tagResolver: findOrCreateTag))
            count += 1
        }

        for item in analysis.duplicates where replacingIDs.contains(item.id) {
            try applyExport(item.incoming, photoData: item.photoData, to: item.existing, tagResolver: findOrCreateTag)
            count += 1
        }

        // Restore expedition state after inserting collection records so links can reconnect by backupID.
        if var expeditions = analysis.export.expeditions {
            let conflictIDs = Set(analysis.expeditionPackConflicts.map(\.id))
            // Exact packs and skipped conflicts keep their healthy local rows. New packs and
            // explicitly selected same-brand replacements are the only pack bodies restored.
            expeditions.packs.removeAll { incoming in
                if analysis.exactExpeditionPackIDs.contains(incoming.instanceID) { return true }
                if conflictIDs.contains(incoming.instanceID) {
                    return !replacingExpeditionPackIDs.contains(incoming.instanceID)
                }
                return false
            }
            let skippedConflictIDs = conflictIDs.subtracting(replacingExpeditionPackIDs)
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

    private static func parseArchive(
        at url: URL
    ) throws -> (
        export: CollectionExport,
        entries: [String: Data],
        legacyBrandInferenceProven: Bool
    ) {
        if url.pathExtension.localizedCaseInsensitiveCompare("zip") == .orderedSame,
           let fileSize = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           fileSize > StoredZipArchive.maximumArchiveSize {
            throw ImportError.invalidFormat("The zip archive is too large.")
        }
        if let fileSize = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           fileSize > StoredZipArchive.maximumArchiveSize {
            throw ImportError.invalidFormat("The selected backup is too large.")
        }
        let fileData: Data
        do { fileData = try Data(contentsOf: url) }
        catch { throw ImportError.unreadableFile }

        let entries: [String: Data]
        let exportData: Data
        if url.pathExtension.localizedCaseInsensitiveCompare("zip") == .orderedSame {
            do {
                entries = try StoredZipArchive.readEntries(from: fileData)
                guard let jsonData = entries["collection.json"] else {
                    throw ImportError.missingCollectionJSON
                }
                exportData = jsonData
            } catch let error as ImportError {
                throw error
            } catch {
                throw ImportError.invalidFormat(error.localizedDescription)
            }
        } else {
            entries = [:]
            exportData = fileData
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let export: CollectionExport
        do { export = try decoder.decode(CollectionExport.self, from: exportData) }
        catch { throw ImportError.invalidFormat(error.localizedDescription) }

        guard (CollectionExporter.minimumSupportedVersion...CollectionExporter.currentVersion)
            .contains(export.version) else {
            throw ImportError.invalidFormat("Unsupported backup version \(export.version).")
        }
        return (
            export,
            entries,
            try provesLegacySippedStructure(exportData, version: export.version)
        )
    }

    private static func provesLegacySippedStructure(_ data: Data, version: Int) throws -> Bool {
        guard (1...CollectionExporter.lastBrandlessVersion).contains(version) else {
            return false
        }
        let object: Any
        do { object = try JSONSerialization.jsonObject(with: data) }
        catch { throw ImportError.invalidFormat("The legacy backup JSON is unreadable.") }
        guard let root = object as? [String: Any],
              root["version"] is NSNumber,
              root["exportDate"] is String,
              let cans = root["cans"] as? [[String: Any]] else {
            return false
        }
        let knownTopLevelKeys: Set<String> = [
            "version", "exportDate", "cans", "tagNutrition", "expeditions"
        ]
        guard Set(root.keys).isSubset(of: knownTopLevelKeys) else { return false }
        return cans.allSatisfy { can in
            guard can["name"] is String,
                  can["status"] is String,
                  can["dateAdded"] is String else { return false }
            return version < 9 || can["id"] is String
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
        return canonicalised(existingExport, photoData: existingSnapshot.photoData)
            == canonicalised(incoming, photoData: photoData)
    }

    private static func analyseExpeditionPacks(
        _ incomingPacks: [ExpeditionPackBackup],
        existingPacks: [ExpeditionPack]
    ) throws -> (conflicts: [ExpeditionPackImportConflict], exactIDs: Set<UUID>) {
        let existingByID = Dictionary(grouping: existingPacks, by: \.instanceID)
        var seenIncomingIDs: Set<UUID> = []
        var conflicts: [ExpeditionPackImportConflict] = []
        var exactIDs: Set<UUID> = []

        for incoming in incomingPacks {
            guard seenIncomingIDs.insert(incoming.instanceID).inserted else {
                throw ImportError.invalidFormat(
                    "The backup contains the same expedition pack identity more than once."
                )
            }
            guard let matches = existingByID[incoming.instanceID] else { continue }
            guard matches.count == 1, let existing = matches.first else {
                throw ImportError.invalidFormat(
                    "An expedition pack ID matches more than one local pack and requires recovery."
                )
            }
            guard existing.brandIDRaw == incoming.brandIDRaw else {
                throw ImportError.invalidFormat(
                    "An expedition pack ID conflicts with an existing pack in another brand."
                )
            }
            if isExactExpeditionPack(existing: existing, incoming: incoming) {
                exactIDs.insert(incoming.instanceID)
            } else {
                conflicts.append(ExpeditionPackImportConflict(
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
        case .legacyCollection:
            return
        case .preferencesOnly:
            guard export.cans.isEmpty,
                  export.tagNutrition.isEmpty,
                  export.expeditions?.packs.isEmpty ?? true,
                  export.expeditions?.associations.isEmpty ?? true,
                  export.achievementNotificationHistory == nil,
                  export.personalisation != nil else {
                throw ImportError.invalidFormat(
                    "A preferences-only backup contains collection or history data."
                )
            }
        case .completeApp:
            return
        case .selectedBrand:
            guard let selectedBrandIDRaw = scope.selectedBrandIDRaw else {
                throw ImportError.invalidFormat("A selected-brand backup has no brand ID.")
            }
            guard export.cans.allSatisfy({ $0.brandIDRaw == selectedBrandIDRaw }) else {
                throw ImportError.invalidFormat("A selected-brand backup contains another brand.")
            }
            guard export.tagNutrition.allSatisfy({ tag in
                tag.kind == TagKind.special.rawValue
                    ? tag.brandIDRaw == nil
                    : tag.brandIDRaw == selectedBrandIDRaw
            }) else {
                throw ImportError.invalidFormat("A selected-brand backup contains an invalid tag scope.")
            }
            if let expeditions = export.expeditions {
                guard expeditions.packs.allSatisfy({ $0.brandIDRaw == selectedBrandIDRaw }),
                      expeditions.associations.allSatisfy({ $0.brandIDRaw == selectedBrandIDRaw }) else {
                    throw ImportError.invalidFormat(
                        "A selected-brand backup contains another brand's expedition data."
                    )
                }
            }
            if let history = export.achievementNotificationHistory {
                guard history.handledIdentities.allSatisfy({ identity in
                    identity.scopeRaw == AchievementNotificationIdentity.brandScopeRawValue
                        && identity.brandIDRaw == selectedBrandIDRaw
                }) else {
                    throw ImportError.invalidFormat(
                        "A selected-brand backup contains global or another brand's history."
                    )
                }
            }
            if let preferences = export.personalisation?.brandPreferences {
                guard preferences.brands.allSatisfy({ $0.brandIDRaw == selectedBrandIDRaw }) else {
                    throw ImportError.invalidFormat(
                        "A selected-brand backup contains another brand's preferences."
                    )
                }
            }
            if let layout = export.personalisation?.fridgeLayout {
                guard layout.placements.allSatisfy({ $0.brandIDRaw == selectedBrandIDRaw }) else {
                    throw ImportError.invalidFormat(
                        "A selected-brand backup contains another brand's fridge placement."
                    )
                }
            }
            guard export.personalisation?.appSettings == nil else {
                throw ImportError.invalidFormat(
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
            throw ImportError.invalidFormat("A can is missing its stable brand ID.")
        }
        let can = Can(
            name: export.name.trimmingCharacters(in: .whitespacesAndNewlines),
            backupID: export.id ?? UUID(),
            brandIDRaw: brandIDRaw,
            catalogueDrinkIDRaw: export.catalogueDrinkIDRaw,
            aliases: export.aliases,
            manuallyStoredBarcodes: export.manuallyStoredBarcodes,
            status: status,
            buyAgain: try buyAgain(from: export.buyAgain, status: status),
            notes: export.notes,
            story: export.story,
            rating: export.rating,
            tasteRating: export.tasteRating,
            canDesignRating: export.canDesignRating,
            chaosRating: export.chaosRating,
            emotionalAttachmentRating: export.emotionalAttachmentRating,
            photoData: photoData,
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
            throw ImportError.invalidFormat("A can is missing its stable brand ID.")
        }
        can.backupID = export.id ?? can.backupID
        can.brandIDRaw = brandIDRaw
        can.catalogueDrinkIDRaw = export.catalogueDrinkIDRaw
        can.aliases = export.aliases
        can.manuallyStoredBarcodes = export.manuallyStoredBarcodes
        can.name = export.name.trimmingCharacters(in: .whitespacesAndNewlines)
        can.status = status
        can.buyAgain = try buyAgain(from: export.buyAgain, status: status)
        can.notes = export.notes
        can.story = export.story
        can.rating = export.rating
        can.tasteRating = export.tasteRating
        can.canDesignRating = export.canDesignRating
        can.chaosRating = export.chaosRating
        can.emotionalAttachmentRating = export.emotionalAttachmentRating
        if can.replacePhotoData(with: photoData) {
            // Replacement imports receive a fresh cache revision and discard obsolete on-disk variants.
            ThumbnailCache.invalidate(for: can.persistentModelID)
        }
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

    private static func applyCompatibleBrandIdentity(
        to export: inout CollectionExport,
        legacyBrandInferenceProven: Bool
    ) throws {
        let isStructurallyValidatedLegacyBackup =
            (1...CollectionExporter.lastBrandlessVersion).contains(export.version)
                && legacyBrandInferenceProven

        for index in export.cans.indices {
            if isStructurallyValidatedLegacyBackup, export.cans[index].brandIDRaw == nil {
                // Can rows from a validated legacy Sipped collection are the app's original
                // Monster records. An explicit unknown raw value is always preserved unchanged.
                export.cans[index].brandIDRaw = BrandID.monsterEnergy.rawValue
            }
            guard export.cans[index].brandIDRaw != nil else {
                throw ImportError.invalidFormat("A version 13 can is missing its stable brand ID.")
            }
        }

        for index in export.tagNutrition.indices {
            let kind = try tagKind(from: export.tagNutrition[index].kind)
            guard export.tagNutrition[index].brandIDRaw == nil, kind != .special else {
                continue
            }
            guard isStructurallyValidatedLegacyBackup else {
                throw ImportError.invalidFormat(
                    "A brandless legacy tag could not be proven to belong to Sipped."
                )
            }
            // Legacy flavour and edition tags describe the original Monster collection. Special
            // tags remain global and therefore intentionally retain a nil brand scope.
            export.tagNutrition[index].brandIDRaw = BrandID.monsterEnergy.rawValue
        }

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
            throw ImportError.invalidFormat("A \(field) contains an empty brand ID.")
        }
    }

    private static func validateExpeditionBrandIDs(
        _ payload: ExpeditionBackupPayload?,
        requiresExplicitBrandIDs: Bool
    ) throws {
        guard let payload else { return }
        for pack in payload.packs {
            try validateOptionalBrandID(pack.brandIDRaw, field: "pack")
            if requiresExplicitBrandIDs, pack.brandIDRaw == nil {
                throw ImportError.invalidFormat(
                    "A scoped version 13 expedition pack is missing its brand ID."
                )
            }
            for item in pack.items {
                try validateOptionalBrandID(item.brandIDRaw, field: "expedition item")
                if requiresExplicitBrandIDs, item.brandIDRaw == nil {
                    throw ImportError.invalidFormat(
                        "A scoped version 13 expedition item is missing its brand ID."
                    )
                }
                if let packBrandIDRaw = pack.brandIDRaw,
                   let itemBrandIDRaw = item.brandIDRaw,
                   packBrandIDRaw != itemBrandIDRaw {
                    // A scoped pack cannot contain an explicitly different brand. Partially
                    // unresolved legacy packs may keep nil until the dedicated V2 pack upgrade.
                    throw ImportError.invalidFormat(
                        "An expedition pack brand does not match one of its item brands."
                    )
                }
                try validateStructuredKeyBrand(
                    globalDrinkKey: item.globalDrinkKey,
                    explicitBrandIDRaw: item.brandIDRaw,
                    field: "expedition item"
                )
            }
        }
        for association in payload.associations {
            try validateOptionalBrandID(association.brandIDRaw, field: "drink association")
            if requiresExplicitBrandIDs, association.brandIDRaw == nil {
                throw ImportError.invalidFormat(
                    "A scoped version 13 drink association is missing its brand ID."
                )
            }
            try validateStructuredKeyBrand(
                globalDrinkKey: association.globalDrinkKey,
                explicitBrandIDRaw: association.brandIDRaw,
                field: "drink association"
            )
        }
        if let activeByBrand = payload.activePackInstanceIDsByBrand {
            for (brandIDRaw, instanceID) in activeByBrand {
                try validateOptionalBrandID(brandIDRaw, field: "active expedition selection")
                guard payload.packs.contains(where: {
                    $0.instanceID == instanceID && $0.brandIDRaw == brandIDRaw
                }) else {
                    throw ImportError.invalidFormat(
                        "An active expedition selection does not match its pack brand."
                    )
                }
            }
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
            throw ImportError.invalidFormat(
                "An \(field) brand does not match its global drink key."
            )
        }
    }

    private static func validate(_ export: CanExport, requiresStableID: Bool, backupVersion: Int) throws {
        guard !export.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ImportError.invalidFormat("A can has no name.")
        }
        guard !requiresStableID || export.id != nil else {
            throw ImportError.invalidFormat("A version \(backupVersion) can is missing its stable ID.")
        }
        try validateOptionalBrandID(export.brandIDRaw, field: "can")
        if let catalogueDrinkIDRaw = export.catalogueDrinkIDRaw,
           catalogueDrinkIDRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw ImportError.invalidFormat("A can contains an empty catalogue drink ID.")
        }
        _ = try status(from: export.status)
        _ = try size(from: export.size)
        _ = try buyAgain(from: export.buyAgain, status: try status(from: export.status))
        _ = try temperature(from: export.temperature, status: try status(from: export.status))
        _ = try occasion(from: export.occasionTag)
        _ = try mood(from: export.moodTag)
        guard export.customPrice.map({ $0.isFinite && $0 >= 0 }) ?? true else {
            throw ImportError.invalidFormat("A can contains an invalid custom price.")
        }
        for value in [export.rating, export.tasteRating, export.canDesignRating, export.chaosRating, export.emotionalAttachmentRating] {
            guard value.map({ $0.isFinite && (0...5).contains($0) }) ?? true else {
                throw ImportError.invalidFormat("A can contains a rating outside the 0 to 5 range.")
            }
        }
        for value in [export.customCaffeineMilligrams, export.customTaurineMilligrams, export.customSugarGrams] {
            guard value.map({ $0 >= 0 }) ?? true else {
                throw ImportError.invalidFormat("A can contains a negative nutrition value.")
            }
        }
        guard export.customSizeMilliliters.map({ $0 > 0 }) ?? true else {
            throw ImportError.invalidFormat("A can contains an invalid custom size.")
        }
        // Empty relationship names cannot be repaired through the normal tag editor after import.
        let relationshipNames = export.flavourTags + export.editionTags + export.specialTags
        guard relationshipNames.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            throw ImportError.invalidFormat("A can contains a tag with no name.")
        }
    }

    private static func referencedPhotoData(for export: CanExport, entries: [String: Data]) throws -> Data? {
        if let filename = export.photoFilename {
            guard filename.hasPrefix("images/"),
                  !filename.contains(".."),
                  !filename.hasPrefix("/") else {
                throw ImportError.invalidFormat("A can contains an unsafe photo attachment path.")
            }
            guard let data = entries[filename] else {
                throw ImportError.invalidFormat("A can references a photo that is missing from the ZIP.")
            }
            return data
        }
        if let base64 = export.photoBase64 {
            guard let data = Data(base64Encoded: base64) else {
                throw ImportError.invalidFormat("A can contains invalid photo data.")
            }
            return data
        }
        return nil
    }

    private static func importIdentity(for export: CanExport) -> String {
        export.id.map { "id-\($0.uuidString)" }
            ?? "legacy-\(legacyCanKey(name: export.name, date: export.dateAdded, brandIDRaw: export.brandIDRaw ?? BrandID.monsterEnergy.rawValue))"
    }

    private static func legacyCanKey(name: String, date: Date, brandIDRaw: String) -> String {
        "\(brandIDRaw)|\(name.trimmingCharacters(in: .whitespacesAndNewlines).localizedLowercase)|\(Int(date.timeIntervalSince1970))"
    }

    private static func tagKey(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).localizedLowercase
    }

    private static func status(from rawValue: String) throws -> CanStatus {
        guard let value = CanStatus(rawValue: rawValue) else {
            throw ImportError.invalidFormat("Unknown can status '\(rawValue)'.")
        }
        return value
    }

    private static func tagKind(from rawValue: String) throws -> TagKind {
        if rawValue == "variety" { return .edition }
        guard let value = TagKind(rawValue: rawValue) else {
            throw ImportError.invalidFormat("Unknown tag kind '\(rawValue)'.")
        }
        return value
    }

    private static func size(from rawValue: String?) throws -> CanSize {
        guard let rawValue else { return .ml500 }
        guard let value = CanSize(rawValue: rawValue) else {
            throw ImportError.invalidFormat("Unknown can size '\(rawValue)'.")
        }
        return value
    }

    private static func buyAgain(from rawValue: String?, status: CanStatus) throws -> BuyAgain? {
        guard let rawValue else { return status == .drank ? .unsure : nil }
        guard let value = BuyAgain(rawValue: rawValue) else {
            throw ImportError.invalidFormat("Unknown buy-again value '\(rawValue)'.")
        }
        return value
    }

    private static func temperature(from rawValue: String?, status: CanStatus) throws -> DrinkTemperature? {
        guard let rawValue else { return nil }
        guard let value = DrinkTemperature(rawValue: rawValue) else {
            throw ImportError.invalidFormat("Unknown temperature '\(rawValue)'.")
        }
        return value
    }

    private static func occasion(from rawValue: String?) throws -> CanOccasion? {
        guard let rawValue else { return nil }
        guard let value = CanOccasion(rawValue: rawValue) else {
            throw ImportError.invalidFormat("Unknown occasion '\(rawValue)'.")
        }
        return value
    }

    private static func mood(from rawValue: String?) throws -> CanMood? {
        guard let rawValue else { return nil }
        guard let value = CanMood(rawValue: rawValue) else {
            throw ImportError.invalidFormat("Unknown mood '\(rawValue)'.")
        }
        return value
    }
}
