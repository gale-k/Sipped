import Foundation
import SwiftData

struct CollectionExport: Codable {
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

struct TagNutritionExport: Codable {
    var name: String
    var kind: String
    var caffeineMilligrams: Int?
    var taurineMilligrams: Int?
    var sugarGrams: Int?
    var completionTotal: Int?
}

struct CanExport: Codable {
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
    var customSugarGrams: Int?
    var shelfNames: [String]
    var contextTags: [String]
    var temperature: String?
    var size: String?
    var photoFilename: String?
    var photoBase64: String?

    // Support importing archives written with the old "varietyTags" key
    enum CodingKeys: String, CodingKey {
        case name, flavourTags, editionTags, specialTags, status, buyAgain, rating
        case tasteRating, canDesignRating, chaosRating, emotionalAttachmentRating
        case notes
        case dateAdded, dateBought, dateDrank, customPrice, customSugarGrams, shelfNames, contextTags, temperature, size, photoFilename, photoBase64
        case legacyVarietyTags = "varietyTags"
    }

    init(name: String, flavourTags: [String], editionTags: [String], specialTags: [String], status: String,
         buyAgain: String?, rating: Double, tasteRating: Double?, canDesignRating: Double?,
         chaosRating: Double?, emotionalAttachmentRating: Double?, notes: String, dateAdded: Date,
         dateBought: Date?, dateDrank: Date?, customPrice: Double?, customSugarGrams: Int?, shelfNames: [String],
         contextTags: [String], temperature: String?, size: String?, photoFilename: String?, photoBase64: String?) {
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
        self.customSugarGrams = customSugarGrams
        self.shelfNames = shelfNames
        self.contextTags = contextTags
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
        customSugarGrams = try c.decodeIfPresent(Int.self, forKey: .customSugarGrams)
        shelfNames = try c.decodeIfPresent([String].self, forKey: .shelfNames) ?? []
        contextTags = try c.decodeIfPresent([String].self, forKey: .contextTags) ?? []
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
        try c.encode(shelfNames, forKey: .shelfNames)
        try c.encode(contextTags, forKey: .contextTags)
        try c.encodeIfPresent(temperature, forKey: .temperature)
        try c.encodeIfPresent(size, forKey: .size)
        try c.encodeIfPresent(photoFilename, forKey: .photoFilename)
        try c.encodeIfPresent(photoBase64, forKey: .photoBase64)
    }
}

enum CollectionExporter {
    static func makeJSONData(cans: [Can]) throws -> Data {
        let exportCans = cans.map { can in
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
                customSugarGrams: can.customSugarGrams,
                shelfNames: can.displayShelfNames,
                contextTags: can.status == .drank ? can.displayContextTags : [],
                temperature: can.status == .drank ? can.temperature?.rawValue : nil,
                size: can.displaySize.rawValue,
                photoFilename: nil,
                photoBase64: can.photoData.map { Data($0).base64EncodedString() }
            )
        }
        let export = CollectionExport(version: 6, exportDate: .now, cans: exportCans, tagNutrition: tagNutrition(from: cans))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(export)
    }

    static func makeZipData(cans: [Can]) throws -> Data {
        var imageEntries: [(name: String, data: Data)] = []
        let exportCans = cans.enumerated().map { index, can in
            let photoFilename: String?
            if let photoData = can.photoData {
                let filename = "images/can-\(index + 1).bin"
                imageEntries.append((filename, photoData))
                photoFilename = filename
            } else {
                photoFilename = nil
            }

            return CanExport(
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
                customSugarGrams: can.customSugarGrams,
                shelfNames: can.displayShelfNames,
                contextTags: can.status == .drank ? can.displayContextTags : [],
                temperature: can.status == .drank ? can.temperature?.rawValue : nil,
                size: can.displaySize.rawValue,
                photoFilename: photoFilename,
                photoBase64: nil
            )
        }

        let export = CollectionExport(version: 6, exportDate: .now, cans: exportCans, tagNutrition: tagNutrition(from: cans))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        var entries: [(name: String, data: Data)] = [
            ("collection.json", try encoder.encode(export))
        ]
        entries.append(contentsOf: imageEntries)
        return try StoredZipArchive.makeData(entries: entries)
    }

    static func writeExportFile(cans: [Can]) throws -> URL {
        let data = try makeZipData(cans: cans)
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

    private static func exportDateBought(for can: Can) -> Date? {
        can.displayDateBought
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
                customSugarGrams: canExport.customSugarGrams,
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
            shelfNames: export.shelfNames,
            contextTags: status == .drank ? export.contextTags : [],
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
        can.customSugarGrams = export.customSugarGrams
        can.displayShelfNames = export.shelfNames
        can.displayContextTags = status == .drank ? export.contextTags : []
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

private enum StoredZipArchive {
    private struct CentralEntry {
        let name: String
        let data: Data
        let crc: UInt32
        let offset: UInt32
    }

    enum ZipError: LocalizedError {
        case invalidArchive
        case unsupportedCompression
        case entryTooLarge

        var errorDescription: String? {
            switch self {
            case .invalidArchive: "The zip archive is invalid."
            case .unsupportedCompression: "Only uncompressed zip entries are supported."
            case .entryTooLarge: "A zip entry is too large."
            }
        }
    }

    static func makeData(entries: [(name: String, data: Data)]) throws -> Data {
        var output = Data()
        var centralEntries: [CentralEntry] = []

        for entry in entries {
            guard let nameData = entry.name.data(using: .utf8),
                  entry.data.count <= UInt32.max,
                  output.count <= UInt32.max else {
                throw ZipError.entryTooLarge
            }

            let crc = CRC32.checksum(entry.data)
            let offset = UInt32(output.count)
            output.appendUInt32(0x04034b50)
            output.appendUInt16(20)
            output.appendUInt16(0)
            output.appendUInt16(0)
            output.appendUInt16(0)
            output.appendUInt16(0)
            output.appendUInt32(crc)
            output.appendUInt32(UInt32(entry.data.count))
            output.appendUInt32(UInt32(entry.data.count))
            output.appendUInt16(UInt16(nameData.count))
            output.appendUInt16(0)
            output.append(nameData)
            output.append(entry.data)

            centralEntries.append(CentralEntry(name: entry.name, data: entry.data, crc: crc, offset: offset))
        }

        guard output.count <= UInt32.max else { throw ZipError.entryTooLarge }
        let centralDirectoryOffset = UInt32(output.count)

        for entry in centralEntries {
            guard let nameData = entry.name.data(using: .utf8) else { throw ZipError.invalidArchive }
            output.appendUInt32(0x02014b50)
            output.appendUInt16(20)
            output.appendUInt16(20)
            output.appendUInt16(0)
            output.appendUInt16(0)
            output.appendUInt16(0)
            output.appendUInt16(0)
            output.appendUInt32(entry.crc)
            output.appendUInt32(UInt32(entry.data.count))
            output.appendUInt32(UInt32(entry.data.count))
            output.appendUInt16(UInt16(nameData.count))
            output.appendUInt16(0)
            output.appendUInt16(0)
            output.appendUInt16(0)
            output.appendUInt16(0)
            output.appendUInt32(0)
            output.appendUInt32(entry.offset)
            output.append(nameData)
        }

        guard output.count <= UInt32.max else { throw ZipError.entryTooLarge }
        let centralDirectorySize = UInt32(output.count) - centralDirectoryOffset

        output.appendUInt32(0x06054b50)
        output.appendUInt16(0)
        output.appendUInt16(0)
        output.appendUInt16(UInt16(centralEntries.count))
        output.appendUInt16(UInt16(centralEntries.count))
        output.appendUInt32(centralDirectorySize)
        output.appendUInt32(centralDirectoryOffset)
        output.appendUInt16(0)

        return output
    }

    static func readEntries(from data: Data) throws -> [String: Data] {
        guard let endOffset = findEndOfCentralDirectory(in: data) else {
            throw ZipError.invalidArchive
        }

        let entryCount = Int(data.uint16(at: endOffset + 10))
        let centralDirectoryOffset = Int(data.uint32(at: endOffset + 16))
        var cursor = centralDirectoryOffset
        var entries: [String: Data] = [:]

        for _ in 0..<entryCount {
            guard data.uint32(at: cursor) == 0x02014b50 else { throw ZipError.invalidArchive }
            let method = data.uint16(at: cursor + 10)
            guard method == 0 else { throw ZipError.unsupportedCompression }

            let compressedSize = Int(data.uint32(at: cursor + 20))
            let nameLength = Int(data.uint16(at: cursor + 28))
            let extraLength = Int(data.uint16(at: cursor + 30))
            let commentLength = Int(data.uint16(at: cursor + 32))
            let localHeaderOffset = Int(data.uint32(at: cursor + 42))
            let nameStart = cursor + 46
            let nameEnd = nameStart + nameLength
            guard nameEnd <= data.count,
                  let name = String(data: data[nameStart..<nameEnd], encoding: .utf8),
                  data.uint32(at: localHeaderOffset) == 0x04034b50 else {
                throw ZipError.invalidArchive
            }

            let localNameLength = Int(data.uint16(at: localHeaderOffset + 26))
            let localExtraLength = Int(data.uint16(at: localHeaderOffset + 28))
            let dataStart = localHeaderOffset + 30 + localNameLength + localExtraLength
            let dataEnd = dataStart + compressedSize
            guard dataEnd <= data.count else { throw ZipError.invalidArchive }
            entries[name] = Data(data[dataStart..<dataEnd])

            cursor = nameEnd + extraLength + commentLength
        }

        return entries
    }

    private static func findEndOfCentralDirectory(in data: Data) -> Int? {
        guard data.count >= 22 else { return nil }
        let minimumOffset = max(0, data.count - 65_557)
        var cursor = data.count - 22
        while cursor >= minimumOffset {
            if data.uint32(at: cursor) == 0x06054b50 {
                return cursor
            }
            cursor -= 1
        }
        return nil
    }
}

private enum CRC32 {
    static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xffffffff
        for byte in data {
            var value = (crc ^ UInt32(byte)) & 0xff
            for _ in 0..<8 {
                if value & 1 == 1 {
                    value = (value >> 1) ^ 0xedb88320
                } else {
                    value >>= 1
                }
            }
            crc = (crc >> 8) ^ value
        }
        return crc ^ 0xffffffff
    }
}

private extension Data {
    mutating func appendUInt16(_ value: UInt16) {
        append(UInt8(value & 0xff))
        append(UInt8((value >> 8) & 0xff))
    }

    mutating func appendUInt32(_ value: UInt32) {
        append(UInt8(value & 0xff))
        append(UInt8((value >> 8) & 0xff))
        append(UInt8((value >> 16) & 0xff))
        append(UInt8((value >> 24) & 0xff))
    }

    func uint16(at offset: Int) -> UInt16 {
        UInt16(self[offset]) | (UInt16(self[offset + 1]) << 8)
    }

    func uint32(at offset: Int) -> UInt32 {
        UInt32(self[offset])
            | (UInt32(self[offset + 1]) << 8)
            | (UInt32(self[offset + 2]) << 16)
            | (UInt32(self[offset + 3]) << 24)
    }
}
