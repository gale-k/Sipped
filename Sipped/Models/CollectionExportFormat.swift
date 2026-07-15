import Foundation
import SwiftData

nonisolated struct CollectionExport: Codable, Sendable {
    var version: Int
    var exportDate: Date
    var cans: [CanExport]
    var tagNutrition: [TagNutritionExport]
    var expeditions: ExpeditionBackupPayload?

    enum CodingKeys: String, CodingKey {
        case version, exportDate, cans, tagNutrition, expeditions
    }

    init(version: Int, exportDate: Date, cans: [CanExport], tagNutrition: [TagNutritionExport] = [], expeditions: ExpeditionBackupPayload? = nil) {
        self.version = version
        self.exportDate = exportDate
        self.cans = cans
        self.tagNutrition = tagNutrition
        self.expeditions = expeditions
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        exportDate = try c.decode(Date.self, forKey: .exportDate)
        cans = try c.decode([CanExport].self, forKey: .cans)
        tagNutrition = try c.decodeIfPresent([TagNutritionExport].self, forKey: .tagNutrition) ?? []
        expeditions = try c.decodeIfPresent(ExpeditionBackupPayload.self, forKey: .expeditions)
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

nonisolated struct CanExport: Codable, Sendable {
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
    // This boundary is a compatibility contract: later format bumps must never make a missing
    // brand field look like a legacy Monster record.
    nonisolated static let lastBrandlessVersion = 12

    struct Snapshot: Sendable {
        var cans: [CanSnapshot]
        var tagNutrition: [TagNutritionExport]
        var expeditions: ExpeditionBackupPayload?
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
        var imageEntries: [(name: String, data: Data)] = []
        let exportCans = snapshot.cans.enumerated().map { index, can in
            let photoFilename: String?
            if let photoData = can.photoData {
                let filename = "images/can-\(index + 1).bin"
                imageEntries.append((filename, photoData))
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
            expeditions: snapshot.expeditions
        )

        var entries: [(name: String, data: Data)] = [
            ("collection.json", try makeJSONEncoder().encode(export))
        ]
        entries.append(contentsOf: imageEntries)
        return try StoredZipArchive.makeData(entries: entries)
    }

    nonisolated static func writeExportFile(snapshot: Snapshot) throws -> URL {
        let data = try makeZipData(snapshot: snapshot)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "dd-MM-yyyy-HHmm"
        let timestamp = formatter.string(from: .now)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sipped-collection-\(timestamp).zip")
        try data.write(to: url, options: .atomic)
        return url
    }

    static func makeSnapshot(
        from cans: [Can],
        tags: [Tag],
        expeditionPacks: [ExpeditionPack] = [],
        expeditionAssociations: [GlobalDrinkAssociation] = []
    ) -> Snapshot {
        // Snapshot SwiftData models on the main actor before export work moves to a background task.
        Snapshot(
            cans: cans.map { can in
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
                    // Status is a current shelf, not a destructive history boundary. Preserve
                    // dormant consumption fields so Bought/Wishlist round trips remain reversible.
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
            },
            // Tags are first-class collection data, including unused tags and their edition settings.
            tagNutrition: tagExports(from: tags),
            expeditions: ExpeditionStore.makeBackup(
                packs: expeditionPacks,
                associations: expeditionAssociations
            )
        )
    }

    private static func exportDateBought(for can: Can) -> Date? {
        can.displayDateBought
    }

    nonisolated private static func makeJSONEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    nonisolated private static func canExport(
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
    let id = UUID()
    let existing: Can
    let incoming: CanExport
    let photoData: Data?
}

struct ImportAnalysis: Identifiable {
    let id = UUID()
    let export: CollectionExport
    let newCans: [(CanExport, Data?)]
    let duplicates: [ImportDuplicateItem]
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

    static func analyze(at url: URL, existingCans: [Can]) throws -> ImportAnalysis {
        let parsed = try parseArchive(at: url)
        var export = parsed.export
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
        try validateExpeditionBrandIDs(export.expeditions)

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

        var incomingKeys: Set<String> = []
        var validatedPhotoData: [Data?] = []
        var newCans: [(CanExport, Data?)] = []
        var duplicates: [ImportDuplicateItem] = []

        for canExport in export.cans {
            let key = importIdentity(for: canExport)
            guard incomingKeys.insert(key).inserted else {
                throw ImportError.invalidFormat("The backup contains the same can identity more than once.")
            }

            validatedPhotoData.append(try referencedPhotoData(for: canExport, entries: parsed.entries))
        }

        // Apply structurally proven legacy identity after field/photo validation but before duplicate
        // matching. Modern records are keyed by both durable ID and brand, so an ID collision can
        // never silently rewrite a record belonging to another brand.
        try applyCompatibleBrandIdentity(to: &export)
        for (index, photoData) in validatedPhotoData.enumerated() {
            let canExport = export.cans[index]
            let existing: Can?
            if let id = canExport.id, let candidates = existingByID[id], !candidates.isEmpty {
                guard candidates.count == 1, let candidate = candidates.first else {
                    throw ImportError.invalidFormat(
                        "A tracking record ID matches more than one local record and requires recovery before import."
                    )
                }
                guard candidate.brandIDRaw == canExport.brandIDRaw else {
                    throw ImportError.invalidFormat(
                        "A tracking record ID conflicts with an existing record in another brand."
                    )
                }
                existing = candidate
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
                duplicates.append(ImportDuplicateItem(
                    existing: existing,
                    incoming: canExport,
                    photoData: photoData
                ))
            } else {
                newCans.append((canExport, photoData))
            }
        }

        return ImportAnalysis(export: export, newCans: newCans, duplicates: duplicates)
    }

    @discardableResult
    static func execute(_ analysis: ImportAnalysis, replacingIDs: Set<UUID>, context: ModelContext, existingTags: [Tag]) throws -> Int {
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
        if let expeditions = analysis.export.expeditions {
            try ExpeditionStore.restore(expeditions, context: context)
        }

        return count
    }

    private static func parseArchive(at url: URL) throws -> (export: CollectionExport, entries: [String: Data]) {
        if url.pathExtension.localizedCaseInsensitiveCompare("zip") == .orderedSame,
           let fileSize = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           fileSize > StoredZipArchive.maximumArchiveSize {
            throw ImportError.invalidFormat("The zip archive is too large.")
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

        guard (1...CollectionExporter.currentVersion).contains(export.version) else {
            throw ImportError.invalidFormat("Unsupported backup version \(export.version).")
        }
        return (export, entries)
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

    private static func applyCompatibleBrandIdentity(to export: inout CollectionExport) throws {
        let isStructurallyValidatedLegacyBackup =
            (1...CollectionExporter.lastBrandlessVersion).contains(export.version)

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
            guard isStructurallyValidatedLegacyBackup,
                  export.tagNutrition[index].brandIDRaw == nil,
                  try tagKind(from: export.tagNutrition[index].kind) != .special else {
                continue
            }
            // Legacy flavour and edition tags describe the original Monster collection. Special
            // tags remain global and therefore intentionally retain a nil brand scope.
            export.tagNutrition[index].brandIDRaw = BrandID.monsterEnergy.rawValue
        }

        guard isStructurallyValidatedLegacyBackup, var expeditions = export.expeditions else { return }
        for packIndex in expeditions.packs.indices {
            for itemIndex in expeditions.packs[packIndex].items.indices {
                if expeditions.packs[packIndex].items[itemIndex].brandIDRaw == nil {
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

    private static func validateExpeditionBrandIDs(_ payload: ExpeditionBackupPayload?) throws {
        guard let payload else { return }
        for pack in payload.packs {
            try validateOptionalBrandID(pack.brandIDRaw, field: "pack")
            for item in pack.items {
                try validateOptionalBrandID(item.brandIDRaw, field: "expedition item")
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
