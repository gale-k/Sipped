import Foundation
import SwiftData

nonisolated struct CollectionExport: Codable, Sendable {
    var version: Int
    var exportDate: Date
    var cans: [CanExport]
    var tagNutrition: [TagNutritionExport]

    enum CodingKeys: String, CodingKey {
        case version, exportDate, cans, tagNutrition
    }

    init(version: Int, exportDate: Date, cans: [CanExport], tagNutrition: [TagNutritionExport] = []) {
        self.version = version
        self.exportDate = exportDate
        self.cans = cans
        self.tagNutrition = tagNutrition
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        exportDate = try c.decode(Date.self, forKey: .exportDate)
        cans = try c.decode([CanExport].self, forKey: .cans)
        tagNutrition = try c.decodeIfPresent([TagNutritionExport].self, forKey: .tagNutrition) ?? []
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
    var temperature: String?
    var size: String?
    var photoFilename: String?
    var photoBase64: String?

    // Support importing archives written with the old "varietyTags" key
    enum CodingKeys: String, CodingKey {
        case name, flavourTags, editionTags, specialTags, status, buyAgain, rating
        case tasteRating, canDesignRating, chaosRating, emotionalAttachmentRating
        case notes
        case dateAdded, dateBought, dateDrank, customPrice, customCaffeineMilligrams, customTaurineMilligrams, customSugarGrams, customSizeMilliliters, isFavourite, shelfNames, contextTags, occasionTag, moodTag, temperature, size, photoFilename, photoBase64
        case legacyVarietyTags = "varietyTags"
    }

    init(name: String, flavourTags: [String], editionTags: [String], specialTags: [String], status: String,
         buyAgain: String?, rating: Double, tasteRating: Double?, canDesignRating: Double?,
         chaosRating: Double?, emotionalAttachmentRating: Double?, notes: String, dateAdded: Date,
         dateBought: Date?, dateDrank: Date?, customPrice: Double?, customCaffeineMilligrams: Int?, customTaurineMilligrams: Int?, customSugarGrams: Int?, customSizeMilliliters: Int?, isFavourite: Bool, shelfNames: [String],
         contextTags: [String], occasionTag: String?, moodTag: String?, temperature: String?, size: String?, photoFilename: String?, photoBase64: String?) {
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
        self.temperature = temperature
        self.size = size
        self.photoFilename = photoFilename
        self.photoBase64 = photoBase64
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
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
        temperature = try c.decodeIfPresent(String.self, forKey: .temperature)
        size = try c.decodeIfPresent(String.self, forKey: .size)
        photoFilename = try c.decodeIfPresent(String.self, forKey: .photoFilename)
        photoBase64 = try c.decodeIfPresent(String.self, forKey: .photoBase64)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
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
        try c.encode(dateAdded, forKey: .dateAdded)
        try c.encodeIfPresent(dateBought, forKey: .dateBought)
        try c.encodeIfPresent(dateDrank, forKey: .dateDrank)
        try c.encodeIfPresent(customPrice, forKey: .customPrice)
        try c.encodeIfPresent(customSugarGrams, forKey: .customSugarGrams)
        try c.encode(isFavourite, forKey: .isFavourite)
        try c.encode(shelfNames, forKey: .shelfNames)
        try c.encode(contextTags, forKey: .contextTags)
        try c.encodeIfPresent(occasionTag, forKey: .occasionTag)
        try c.encodeIfPresent(moodTag, forKey: .moodTag)
        try c.encodeIfPresent(temperature, forKey: .temperature)
        try c.encodeIfPresent(size, forKey: .size)
        try c.encodeIfPresent(photoFilename, forKey: .photoFilename)
        try c.encodeIfPresent(photoBase64, forKey: .photoBase64)
    }
}

enum CollectionExporter {
    struct Snapshot: Sendable {
        var cans: [CanSnapshot]
        var tagNutrition: [TagNutritionExport]
    }

    struct CanSnapshot: Sendable {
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
        var temperature: String?
        var size: String?
        var photoData: Data?
    }

    static func makeJSONData(cans: [Can]) throws -> Data {
        let snapshot = makeSnapshot(from: cans)
        let exportCans = snapshot.cans.map { canExport(for: $0, includeInlinePhoto: true) }
        let export = CollectionExport(version: 8, exportDate: .now, cans: exportCans, tagNutrition: snapshot.tagNutrition)
        return try makeJSONEncoder().encode(export)
    }

    static func makeZipData(cans: [Can]) throws -> Data {
        try makeZipData(snapshot: makeSnapshot(from: cans))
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

        let export = CollectionExport(version: 8, exportDate: .now, cans: exportCans, tagNutrition: snapshot.tagNutrition)

        var entries: [(name: String, data: Data)] = [
            ("collection.json", try makeJSONEncoder().encode(export))
        ]
        entries.append(contentsOf: imageEntries)
        return try StoredZipArchive.makeData(entries: entries)
    }

    static func writeExportFile(cans: [Can]) throws -> URL {
        try writeExportFile(snapshot: makeSnapshot(from: cans))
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

    static func makeSnapshot(from cans: [Can]) -> Snapshot {
        // Snapshot SwiftData models on the main actor before export work moves to a background task.
        Snapshot(
            cans: cans.map { can in
                CanSnapshot(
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
                    temperature: can.status == .drank ? can.temperature?.rawValue : nil,
                    size: can.displaySize.rawValue,
                    photoData: can.photoData.map { Data($0) }
                )
            },
            tagNutrition: tagNutrition(from: cans)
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
            temperature: can.temperature,
            size: can.size,
            photoFilename: photoFilename,
            photoBase64: includeInlinePhoto ? can.photoData?.base64EncodedString() : nil
        )
    }

    private static func tagNutrition(from cans: [Can]) -> [TagNutritionExport] {
        var seenIDs: Set<PersistentIdentifier> = []
        var nutrition: [TagNutritionExport] = []

        for tag in cans.flatMap(\.editionTags) {
            guard !seenIDs.contains(tag.persistentModelID) else { continue }
            seenIDs.insert(tag.persistentModelID)
            nutrition.append(
                TagNutritionExport(
                    name: tag.name,
                    kind: tag.kind.rawValue,
                    caffeineMilligrams: tag.caffeineMilligrams,
                    taurineMilligrams: tag.taurineMilligrams,
                    sugarGrams: tag.sugarGrams,
                    completionTotal: tag.completionTotal
                )
            )
        }

        return nutrition.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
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

    @discardableResult
    static func importFile(at url: URL, context: ModelContext, existingTags: [Tag], existingCans: [Can] = []) throws -> Int {
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch { throw ImportError.unreadableFile }

        let archiveDataByName: [String: Data]
        let exportData: Data
        if url.pathExtension.localizedCaseInsensitiveCompare("zip") == .orderedSame {
            do {
                archiveDataByName = try StoredZipArchive.readEntries(from: data)
                guard let jsonData = archiveDataByName["collection.json"] else {
                    throw ImportError.missingCollectionJSON
                }
                exportData = jsonData
            } catch let error as ImportError {
                throw error
            } catch {
                throw ImportError.invalidFormat(error.localizedDescription)
            }
        } else {
            archiveDataByName = [:]
            exportData = data
        }

        let export: CollectionExport
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do { export = try decoder.decode(CollectionExport.self, from: exportData) }
        catch { throw ImportError.invalidFormat(error.localizedDescription) }

        let existingCanKeys = Set(existingCans.map { canKey($0.name, $0.dateAdded) })

        var tagCache: [TagKind: [String: Tag]] = [.flavour: [:], .edition: [:], .special: [:]]
        for tag in existingTags {
            tagCache[tag.kind, default: [:]][tag.name.lowercased()] = tag
        }

        func findOrCreateTag(name: String, kind: TagKind) -> Tag {
            let key = name.lowercased()
            if let existing = tagCache[kind]?[key] { return existing }
            let tag = Tag(name: name, kind: kind)
            context.insert(tag)
            tagCache[kind, default: [:]][key] = tag
            return tag
        }

        for nutrition in export.tagNutrition {
            let kind = TagKind(rawValue: nutrition.kind) ?? .edition
            let tag = findOrCreateTag(name: nutrition.name, kind: kind)
            if kind == .edition {
                tag.caffeineMilligrams = nutrition.caffeineMilligrams
                tag.taurineMilligrams = nutrition.taurineMilligrams
                tag.sugarGrams = nutrition.sugarGrams
                tag.completionTotal = nutrition.completionTotal
            }
        }

        var imported = 0
        for canExport in export.cans {
            guard !existingCanKeys.contains(canKey(canExport.name, canExport.dateAdded)) else { continue }
            let flavourTags = canExport.flavourTags.map { findOrCreateTag(name: $0, kind: .flavour) }
            let editionTags = canExport.editionTags.map { findOrCreateTag(name: $0, kind: .edition) }
            let specialTags = canExport.specialTags.map { findOrCreateTag(name: $0, kind: .special) }
            let status = CanStatus(rawValue: canExport.status) ?? .drank
            let photoData: Data? = canExport.photoFilename.flatMap { archiveDataByName[$0] }
                ?? canExport.photoBase64.flatMap { Data(base64Encoded: $0) }
            let buyAgain = status == .drank ? (canExport.buyAgain.flatMap { BuyAgain(rawValue: $0) } ?? .unsure) : nil
            let can = Can(
                name: canExport.name,
                status: status,
                buyAgain: buyAgain,
                notes: canExport.notes,
                rating: status == .drank ? canExport.rating : 0,
                tasteRating: status == .drank ? canExport.tasteRating : nil,
                canDesignRating: status == .drank ? canExport.canDesignRating : nil,
                chaosRating: status == .drank ? canExport.chaosRating : nil,
                emotionalAttachmentRating: status == .drank ? canExport.emotionalAttachmentRating : nil,
                photoData: photoData,
                dateAdded: canExport.dateAdded,
                dateBought: importDateBought(from: canExport, status: status),
                dateDrank: status == .drank ? canExport.dateDrank : nil,
                customPrice: canExport.customPrice,
                customCaffeineMilligrams: canExport.customCaffeineMilligrams,
                customTaurineMilligrams: canExport.customTaurineMilligrams,
                customSugarGrams: canExport.customSugarGrams,
                customSizeMilliliters: canExport.customSizeMilliliters,
                isFavourite: canExport.isFavourite,
                shelfNames: canExport.shelfNames,
                contextTags: status == .drank ? canExport.contextTags : [],
                temperature: status == .drank ? canExport.temperature.flatMap { DrinkTemperature(rawValue: $0) } : nil,
                size: canExport.size.flatMap { CanSize(rawValue: $0) } ?? .ml500,
                flavourTags: flavourTags,
                editionTags: editionTags,
                specialTags: specialTags
            )
            context.insert(can)
            imported += 1
        }
        return imported
    }

    static func analyze(at url: URL, existingCans: [Can]) throws -> ImportAnalysis {
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch { throw ImportError.unreadableFile }

        let archiveDataByName: [String: Data]
        let exportData: Data
        if url.pathExtension.localizedCaseInsensitiveCompare("zip") == .orderedSame {
            do {
                archiveDataByName = try StoredZipArchive.readEntries(from: data)
                guard let jsonData = archiveDataByName["collection.json"] else {
                    throw ImportError.missingCollectionJSON
                }
                exportData = jsonData
            } catch let error as ImportError {
                throw error
            } catch {
                throw ImportError.invalidFormat(error.localizedDescription)
            }
        } else {
            archiveDataByName = [:]
            exportData = data
        }

        let export: CollectionExport
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do { export = try decoder.decode(CollectionExport.self, from: exportData) }
        catch { throw ImportError.invalidFormat(error.localizedDescription) }

        var existingCanMap: [String: Can] = [:]
        for can in existingCans {
            existingCanMap[canKey(can.name, can.dateAdded)] = can
        }

        var newCans: [(CanExport, Data?)] = []
        var duplicates: [ImportDuplicateItem] = []
        for canExport in export.cans {
            let photoData: Data? = canExport.photoFilename.flatMap { archiveDataByName[$0] }
                ?? canExport.photoBase64.flatMap { Data(base64Encoded: $0) }
            if let existing = existingCanMap[canKey(canExport.name, canExport.dateAdded)] {
                duplicates.append(ImportDuplicateItem(existing: existing, incoming: canExport, photoData: photoData))
            } else {
                newCans.append((canExport, photoData))
            }
        }

        return ImportAnalysis(export: export, newCans: newCans, duplicates: duplicates)
    }

    @discardableResult
    static func execute(_ analysis: ImportAnalysis, replacingIDs: Set<UUID>, context: ModelContext, existingTags: [Tag]) -> Int {
        var tagCache: [TagKind: [String: Tag]] = [.flavour: [:], .edition: [:], .special: [:]]
        for tag in existingTags {
            tagCache[tag.kind, default: [:]][tag.name.lowercased()] = tag
        }

        func findOrCreateTag(name: String, kind: TagKind) -> Tag {
            let key = name.lowercased()
            if let existing = tagCache[kind]?[key] { return existing }
            let tag = Tag(name: name, kind: kind)
            context.insert(tag)
            tagCache[kind, default: [:]][key] = tag
            return tag
        }

        for nutrition in analysis.export.tagNutrition {
            let kind = TagKind(rawValue: nutrition.kind) ?? .edition
            let tag = findOrCreateTag(name: nutrition.name, kind: kind)
            if kind == .edition {
                tag.caffeineMilligrams = nutrition.caffeineMilligrams
                tag.taurineMilligrams = nutrition.taurineMilligrams
                tag.sugarGrams = nutrition.sugarGrams
                tag.completionTotal = nutrition.completionTotal
            }
        }

        var count = 0
        for (canExport, photoData) in analysis.newCans {
            context.insert(buildCan(canExport, photoData: photoData, tagResolver: { findOrCreateTag(name: $0, kind: $1) }))
            count += 1
        }

        for item in analysis.duplicates where replacingIDs.contains(item.id) {
            applyExport(item.incoming, photoData: item.photoData, to: item.existing, tagResolver: { findOrCreateTag(name: $0, kind: $1) })
            count += 1
        }

        return count
    }

    private static func buildCan(_ export: CanExport, photoData: Data?, tagResolver: (String, TagKind) -> Tag) -> Can {
        let status = CanStatus(rawValue: export.status) ?? .drank
        return Can(
            name: export.name,
            status: status,
            buyAgain: status == .drank ? (export.buyAgain.flatMap { BuyAgain(rawValue: $0) } ?? .unsure) : nil,
            notes: export.notes,
            rating: status == .drank ? export.rating : 0,
            tasteRating: status == .drank ? export.tasteRating : nil,
            canDesignRating: status == .drank ? export.canDesignRating : nil,
            chaosRating: status == .drank ? export.chaosRating : nil,
            emotionalAttachmentRating: status == .drank ? export.emotionalAttachmentRating : nil,
            photoData: photoData,
            dateAdded: export.dateAdded,
            dateBought: importDateBought(from: export, status: status),
            dateDrank: status == .drank ? export.dateDrank : nil,
            customPrice: export.customPrice,
            customSugarGrams: export.customSugarGrams,
            isFavourite: export.isFavourite,
            shelfNames: export.shelfNames,
            contextTags: status == .drank ? export.contextTags : [],
            occasionTag: export.occasionTag.flatMap(CanOccasion.init(rawValue:)),
            moodTag: export.moodTag.flatMap(CanMood.init(rawValue:)),
            temperature: status == .drank ? export.temperature.flatMap { DrinkTemperature(rawValue: $0) } : nil,
            size: export.size.flatMap { CanSize(rawValue: $0) } ?? .ml500,
            flavourTags: export.flavourTags.map { tagResolver($0, .flavour) },
            editionTags: export.editionTags.map { tagResolver($0, .edition) },
            specialTags: export.specialTags.map { tagResolver($0, .special) }
        )
    }

    private static func applyExport(_ export: CanExport, photoData: Data?, to can: Can, tagResolver: (String, TagKind) -> Tag) {
        let status = CanStatus(rawValue: export.status) ?? .drank
        can.name = export.name
        can.status = status
        can.buyAgain = status == .drank ? (export.buyAgain.flatMap { BuyAgain(rawValue: $0) } ?? .unsure) : nil
        can.notes = export.notes
        can.rating = status == .drank ? export.rating : 0
        can.tasteRating = status == .drank ? export.tasteRating : nil
        can.canDesignRating = status == .drank ? export.canDesignRating : nil
        can.chaosRating = status == .drank ? export.chaosRating : nil
        can.emotionalAttachmentRating = status == .drank ? export.emotionalAttachmentRating : nil
        can.photoData = photoData
        can.dateAdded = export.dateAdded
        can.dateBought = importDateBought(from: export, status: status)
        can.dateDrank = status == .drank ? export.dateDrank : nil
        can.customPrice = export.customPrice
        can.customCaffeineMilligrams = export.customCaffeineMilligrams
        can.customTaurineMilligrams = export.customTaurineMilligrams
        can.customSugarGrams = export.customSugarGrams
        can.customSizeMilliliters = export.customSizeMilliliters
        can.isFavourite = export.isFavourite
        can.displayShelfNames = export.shelfNames
        can.displayContextTags = status == .drank ? export.contextTags : []
        can.occasionTag = export.occasionTag.flatMap(CanOccasion.init(rawValue:))
        can.moodTag = export.moodTag.flatMap(CanMood.init(rawValue:))
        can.temperature = status == .drank ? export.temperature.flatMap { DrinkTemperature(rawValue: $0) } : nil
        can.displaySize = export.size.flatMap { CanSize(rawValue: $0) } ?? .ml500
        can.flavourTags = export.flavourTags.map { tagResolver($0, .flavour) }
        can.editionTags = export.editionTags.map { tagResolver($0, .edition) }
        can.specialTags = export.specialTags.map { tagResolver($0, .special) }
    }

    private static func importDateBought(from export: CanExport, status: CanStatus) -> Date? {
        status == .wishlist ? nil : export.dateBought ?? export.dateAdded
    }

    private static func canKey(_ name: String, _ date: Date) -> String {
        "\(name)|\(Int(date.timeIntervalSince1970))"
    }
}
