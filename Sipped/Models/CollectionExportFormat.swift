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
}

nonisolated struct CanExport: Codable, Sendable {
    // Archives written from version 9 onward use this durable identity for duplicate detection.
    // It remains optional so earlier name/date archives still import through the legacy fallback.
    var id: UUID?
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
        case id, name, flavourTags, editionTags, specialTags, status, buyAgain, rating
        case tasteRating, canDesignRating, chaosRating, emotionalAttachmentRating
        case notes, story
        case dateAdded, dateBought, dateDrank, customPrice, customCaffeineMilligrams, customTaurineMilligrams, customSugarGrams, customSizeMilliliters, isFavourite, shelfNames, contextTags, occasionTag, moodTag, occasionTags, moodTags, temperature, size, photoFilename, photoBase64
        case legacyVarietyTags = "varietyTags"
    }

    init(id: UUID?, name: String, flavourTags: [String], editionTags: [String], specialTags: [String], status: String,
         buyAgain: String?, rating: Double, tasteRating: Double?, canDesignRating: Double?,
         chaosRating: Double?, emotionalAttachmentRating: Double?, notes: String, story: String, dateAdded: Date,
         dateBought: Date?, dateDrank: Date?, customPrice: Double?, customCaffeineMilligrams: Int?, customTaurineMilligrams: Int?, customSugarGrams: Int?, customSizeMilliliters: Int?, isFavourite: Bool, shelfNames: [String],
         contextTags: [String], occasionTag: String?, moodTag: String?, occasionTags: [String] = [], moodTags: [String] = [], temperature: String?, size: String?, photoFilename: String?, photoBase64: String?) {
        self.id = id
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
    nonisolated static let currentVersion = 12

    struct Snapshot: Sendable {
        var cans: [CanSnapshot]
        var tagNutrition: [TagNutritionExport]
        var expeditions: ExpeditionBackupPayload?
    }

    struct CanSnapshot: Sendable {
        var id: UUID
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
                    name: can.name,
                    flavourTags: can.flavourTags.map(\.name),
                    editionTags: can.editionTags.map(\.name),
                    specialTags: can.specialTags.map(\.name),
                    status: can.status.rawValue,
                    buyAgain: can.status == .drank ? can.buyAgain?.rawValue : nil,
                    rating: can.status == .drank ? can.rating : 0,
                    tasteRating: can.status == .drank ? can.tasteRating : nil,
                    canDesignRating: can.status == .drank ? can.canDesignRating : nil,
                    chaosRating: can.status == .drank ? can.chaosRating : nil,
                    emotionalAttachmentRating: can.status == .drank ? can.emotionalAttachmentRating : nil,
                    notes: can.notes,
                    story: can.story,
                    dateAdded: can.dateAdded,
                    dateBought: exportDateBought(for: can),
                    dateDrank: can.status == .drank ? can.dateDrank : nil,
                    customPrice: can.customPrice,
                    customCaffeineMilligrams: can.customCaffeineMilligrams,
                    customTaurineMilligrams: can.customTaurineMilligrams,
                    customSugarGrams: can.customSugarGrams,
                    customSizeMilliliters: can.customSizeMilliliters,
                    isFavourite: can.isFavourite,
                    shelfNames: can.displayShelfNames,
                    contextTags: can.status == .drank ? can.displayContextTags : [],
                    occasionTag: can.occasionTag?.rawValue,
                    moodTag: can.moodTag?.rawValue,
                    occasionTags: can.status == .drank ? can.displayOccasionTags : [],
                    moodTags: can.status == .drank ? can.displayMoodTags : [],
                    temperature: can.status == .drank ? can.temperature?.rawValue : nil,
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

    private static func canExport(
        for can: Can,
        photoFilename: String? = nil,
        includeInlinePhoto: Bool = false
    ) -> CanExport {
        // The single export mapper keeps JSON and ZIP archives in sync as the Can model evolves.
        CanExport(
            id: can.backupID,
            name: can.name,
            flavourTags: can.flavourTags.map(\.name),
            editionTags: can.editionTags.map(\.name),
            specialTags: can.specialTags.map(\.name),
            status: can.status.rawValue,
            buyAgain: can.status == .drank ? can.buyAgain?.rawValue : nil,
            rating: can.status == .drank ? can.rating : 0,
            tasteRating: can.status == .drank ? can.tasteRating : nil,
            canDesignRating: can.status == .drank ? can.canDesignRating : nil,
            chaosRating: can.status == .drank ? can.chaosRating : nil,
            emotionalAttachmentRating: can.status == .drank ? can.emotionalAttachmentRating : nil,
            notes: can.notes,
            story: can.story,
            dateAdded: can.dateAdded,
            dateBought: exportDateBought(for: can),
            dateDrank: can.status == .drank ? can.dateDrank : nil,
            customPrice: can.customPrice,
            customCaffeineMilligrams: can.customCaffeineMilligrams,
            customTaurineMilligrams: can.customTaurineMilligrams,
            customSugarGrams: can.customSugarGrams,
            customSizeMilliliters: can.customSizeMilliliters,
            isFavourite: can.isFavourite,
            shelfNames: can.displayShelfNames,
            contextTags: can.status == .drank ? can.displayContextTags : [],
            occasionTag: can.occasionTag?.rawValue,
            moodTag: can.moodTag?.rawValue,
            occasionTags: can.status == .drank ? can.displayOccasionTags : [],
            moodTags: can.status == .drank ? can.displayMoodTags : [],
            temperature: can.status == .drank ? can.temperature?.rawValue : nil,
            size: can.displaySize.rawValue,
            photoFilename: photoFilename,
            photoBase64: includeInlinePhoto ? can.photoData.map { Data($0).base64EncodedString() } : nil
        )
    }

    nonisolated private static func canExport(
        for can: CanSnapshot,
        photoFilename: String? = nil,
        includeInlinePhoto: Bool = false
    ) -> CanExport {
        // Use the immutable snapshot so background export never touches SwiftData-managed objects.
        CanExport(
            id: can.id,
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
                    completionTotal: tag.completionTotal
                )
            }
            .sorted {
                if $0.kind != $1.kind { return $0.kind < $1.kind }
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
        // Version 9 introduced durable drink IDs; later backup-version bumps must not weaken that validation.
        let requiresStableIDs = parsed.export.version >= 9

        var existingByID: [UUID: Can] = [:]
        var existingByLegacyKey: [String: Can] = [:]
        for can in existingCans {
            // Keep the earliest local item if a corrupted store somehow has duplicate backup IDs.
            existingByID[can.backupID] = existingByID[can.backupID] ?? can
            existingByLegacyKey[legacyCanKey(name: can.name, date: can.dateAdded)] = can
        }

        var incomingKeys: Set<String> = []
        var newCans: [(CanExport, Data?)] = []
        var duplicates: [ImportDuplicateItem] = []

        for canExport in parsed.export.cans {
            try validate(canExport, requiresStableID: requiresStableIDs)
            let key = importIdentity(for: canExport)
            guard incomingKeys.insert(key).inserted else {
                throw ImportError.invalidFormat("The backup contains the same can identity more than once.")
            }

            let photoData = try referencedPhotoData(for: canExport, entries: parsed.entries)
            let existing = canExport.id.flatMap { existingByID[$0] }
                ?? (canExport.id == nil ? existingByLegacyKey[legacyCanKey(name: canExport.name, date: canExport.dateAdded)] : nil)
            if let existing {
                duplicates.append(ImportDuplicateItem(existing: existing, incoming: canExport, photoData: photoData))
            } else {
                newCans.append((canExport, photoData))
            }
        }

        for tag in parsed.export.tagNutrition {
            _ = try tagKind(from: tag.kind)
            guard !tag.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ImportError.invalidFormat("A tag has no name.")
            }
        }

        return ImportAnalysis(export: parsed.export, newCans: newCans, duplicates: duplicates)
    }

    @discardableResult
    static func execute(_ analysis: ImportAnalysis, replacingIDs: Set<UUID>, context: ModelContext, existingTags: [Tag]) throws -> Int {
        var tagCache: [TagKind: [String: Tag]] = [.flavour: [:], .edition: [:], .special: [:]]
        for tag in existingTags {
            let key = tagKey(tag.name)
            tagCache[tag.kind, default: [:]][key] = tagCache[tag.kind]?[key] ?? tag
        }

        func findOrCreateTag(name: String, kind: TagKind) -> Tag {
            let key = tagKey(name)
            if let existing = tagCache[kind]?[key] { return existing }
            let tag = Tag(name: name.trimmingCharacters(in: .whitespacesAndNewlines), kind: kind)
            context.insert(tag)
            tagCache[kind, default: [:]][key] = tag
            return tag
        }

        // The archive carries every tag, including ones which are not currently attached to a can.
        for exportedTag in analysis.export.tagNutrition {
            let kind = try tagKind(from: exportedTag.kind)
            let tag = findOrCreateTag(name: exportedTag.name, kind: kind)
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

    private static func buildCan(_ export: CanExport, photoData: Data?, tagResolver: (String, TagKind) -> Tag) throws -> Can {
        let status = try status(from: export.status)
        let can = Can(
            name: export.name.trimmingCharacters(in: .whitespacesAndNewlines),
            backupID: export.id ?? UUID(),
            status: status,
            buyAgain: try buyAgain(from: export.buyAgain, status: status),
            notes: export.notes,
            story: export.story,
            rating: status == .drank ? export.rating : 0,
            tasteRating: status == .drank ? export.tasteRating : nil,
            canDesignRating: status == .drank ? export.canDesignRating : nil,
            chaosRating: status == .drank ? export.chaosRating : nil,
            emotionalAttachmentRating: status == .drank ? export.emotionalAttachmentRating : nil,
            photoData: photoData,
            dateAdded: export.dateAdded,
            dateBought: export.dateBought,
            dateDrank: status == .drank ? export.dateDrank : nil,
            customPrice: export.customPrice,
            customCaffeineMilligrams: export.customCaffeineMilligrams,
            customTaurineMilligrams: export.customTaurineMilligrams,
            customSugarGrams: export.customSugarGrams,
            customSizeMilliliters: export.customSizeMilliliters,
            isFavourite: export.isFavourite,
            shelfNames: export.shelfNames,
            contextTags: status == .drank ? export.contextTags : [],
            occasionTag: try occasion(from: export.occasionTag),
            moodTag: try mood(from: export.moodTag),
            occasionTags: status == .drank ? export.occasionTags : [],
            moodTags: status == .drank ? export.moodTags : [],
            temperature: try temperature(from: export.temperature, status: status),
            size: try size(from: export.size),
            flavourTags: export.flavourTags.map { tagResolver($0, .flavour) },
            editionTags: export.editionTags.map { tagResolver($0, .edition) },
            specialTags: export.specialTags.map { tagResolver($0, .special) }
        )
        can.normalizeForStatus()
        return can
    }

    private static func applyExport(_ export: CanExport, photoData: Data?, to can: Can, tagResolver: (String, TagKind) -> Tag) throws {
        let status = try status(from: export.status)
        can.backupID = export.id ?? can.backupID
        can.name = export.name.trimmingCharacters(in: .whitespacesAndNewlines)
        can.status = status
        can.buyAgain = try buyAgain(from: export.buyAgain, status: status)
        can.notes = export.notes
        can.story = export.story
        can.rating = status == .drank ? export.rating : 0
        can.tasteRating = status == .drank ? export.tasteRating : nil
        can.canDesignRating = status == .drank ? export.canDesignRating : nil
        can.chaosRating = status == .drank ? export.chaosRating : nil
        can.emotionalAttachmentRating = status == .drank ? export.emotionalAttachmentRating : nil
        if can.replacePhotoData(with: photoData) {
            // Replacement imports receive a fresh cache revision and discard obsolete on-disk variants.
            ThumbnailCache.invalidate(for: can.persistentModelID)
        }
        can.dateAdded = export.dateAdded
        can.dateBought = export.dateBought
        can.dateDrank = status == .drank ? export.dateDrank : nil
        can.customPrice = export.customPrice
        can.customCaffeineMilligrams = export.customCaffeineMilligrams
        can.customTaurineMilligrams = export.customTaurineMilligrams
        can.customSugarGrams = export.customSugarGrams
        can.customSizeMilliliters = export.customSizeMilliliters
        can.isFavourite = export.isFavourite
        can.displayShelfNames = export.shelfNames
        can.displayContextTags = status == .drank ? export.contextTags : []
        can.occasionTag = try occasion(from: export.occasionTag)
        can.moodTag = try mood(from: export.moodTag)
        can.displayOccasionTags = status == .drank ? export.occasionTags : []
        can.displayMoodTags = status == .drank ? export.moodTags : []
        can.temperature = try temperature(from: export.temperature, status: status)
        can.displaySize = try size(from: export.size)
        can.flavourTags = export.flavourTags.map { tagResolver($0, .flavour) }
        can.editionTags = export.editionTags.map { tagResolver($0, .edition) }
        can.specialTags = export.specialTags.map { tagResolver($0, .special) }
        can.normalizeForStatus()
    }

    private static func validate(_ export: CanExport, requiresStableID: Bool) throws {
        guard !export.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ImportError.invalidFormat("A can has no name.")
        }
        guard !requiresStableID || export.id != nil else {
            throw ImportError.invalidFormat("A version \(CollectionExporter.currentVersion) can is missing its stable ID.")
        }
        _ = try status(from: export.status)
        _ = try size(from: export.size)
        _ = try buyAgain(from: export.buyAgain, status: try status(from: export.status))
        _ = try temperature(from: export.temperature, status: try status(from: export.status))
        _ = try occasion(from: export.occasionTag)
        _ = try mood(from: export.moodTag)
        for value in [export.customPrice, export.rating, export.tasteRating, export.canDesignRating, export.chaosRating, export.emotionalAttachmentRating] {
            guard value.map({ $0.isFinite && $0 >= 0 }) ?? true else {
                throw ImportError.invalidFormat("A can contains an invalid numeric value.")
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
            ?? "legacy-\(legacyCanKey(name: export.name, date: export.dateAdded))"
    }

    private static func legacyCanKey(name: String, date: Date) -> String {
        "\(name.trimmingCharacters(in: .whitespacesAndNewlines).localizedLowercase)|\(Int(date.timeIntervalSince1970))"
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
        guard status == .drank else { return nil }
        guard let rawValue else { return .unsure }
        guard let value = BuyAgain(rawValue: rawValue) else {
            throw ImportError.invalidFormat("Unknown buy-again value '\(rawValue)'.")
        }
        return value
    }

    private static func temperature(from rawValue: String?, status: CanStatus) throws -> DrinkTemperature? {
        guard status == .drank else { return nil }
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
