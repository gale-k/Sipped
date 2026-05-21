import Foundation
import SwiftData

struct CollectionExport: Codable {
    var version: Int
    var exportDate: Date
    var cans: [CanExport]
}

struct CanExport: Codable {
    var name: String
    var flavourTags: [String]
    var editionTags: [String]
    var status: String
    var rating: Double
    var notes: String
    var dateAdded: Date
    var dateBought: Date?
    var dateDrank: Date?
    var photoFilename: String?
    var photoBase64: String?

    // Support importing archives written with the old "varietyTags" key
    enum CodingKeys: String, CodingKey {
        case name, flavourTags, editionTags, status, rating, notes
        case dateAdded, dateBought, dateDrank, photoFilename, photoBase64
        case legacyVarietyTags = "varietyTags"
    }

    init(name: String, flavourTags: [String], editionTags: [String], status: String,
         rating: Double, notes: String, dateAdded: Date, dateBought: Date?, dateDrank: Date?,
         photoFilename: String?, photoBase64: String?) {
        self.name = name
        self.flavourTags = flavourTags
        self.editionTags = editionTags
        self.status = status
        self.rating = rating
        self.notes = notes
        self.dateAdded = dateAdded
        self.dateBought = dateBought
        self.dateDrank = dateDrank
        self.photoFilename = photoFilename
        self.photoBase64 = photoBase64
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        flavourTags = try c.decodeIfPresent([String].self, forKey: .flavourTags) ?? []
        editionTags = try c.decodeIfPresent([String].self, forKey: .editionTags)
            ?? (try c.decodeIfPresent([String].self, forKey: .legacyVarietyTags) ?? [])
        status = try c.decode(String.self, forKey: .status)
        rating = try c.decodeIfPresent(Double.self, forKey: .rating) ?? 0
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        dateAdded = try c.decode(Date.self, forKey: .dateAdded)
        dateBought = try c.decodeIfPresent(Date.self, forKey: .dateBought)
        dateDrank = try c.decodeIfPresent(Date.self, forKey: .dateDrank)
        photoFilename = try c.decodeIfPresent(String.self, forKey: .photoFilename)
        photoBase64 = try c.decodeIfPresent(String.self, forKey: .photoBase64)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(flavourTags, forKey: .flavourTags)
        try c.encode(editionTags, forKey: .editionTags)
        try c.encode(status, forKey: .status)
        try c.encode(rating, forKey: .rating)
        try c.encode(notes, forKey: .notes)
        try c.encode(dateAdded, forKey: .dateAdded)
        try c.encodeIfPresent(dateBought, forKey: .dateBought)
        try c.encodeIfPresent(dateDrank, forKey: .dateDrank)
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
                status: can.status.rawValue,
                rating: can.rating,
                notes: can.notes,
                dateAdded: can.dateAdded,
                dateBought: can.dateBought,
                dateDrank: can.dateDrank,
                photoFilename: nil,
                photoBase64: can.photoData.map { Data($0).base64EncodedString() }
            )
        }
        let export = CollectionExport(version: 3, exportDate: .now, cans: exportCans)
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
                status: can.status.rawValue,
                rating: can.rating,
                notes: can.notes,
                dateAdded: can.dateAdded,
                dateBought: can.dateBought,
                dateDrank: can.dateDrank,
                photoFilename: photoFilename,
                photoBase64: nil
            )
        }

        let export = CollectionExport(version: 3, exportDate: .now, cans: exportCans)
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
        let timestamp = ISO8601DateFormatter().string(from: .now).replacingOccurrences(of: ":", with: "-")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sipped-collection-\(timestamp).zip")
        try data.write(to: url, options: .atomic)
        return url
    }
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
    static func importFile(at url: URL, context: ModelContext, existingTags: [Tag]) throws -> Int {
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

        var tagCache: [TagKind: [String: Tag]] = [.flavour: [:], .edition: [:]]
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

        for canExport in export.cans {
            let flavourTags = canExport.flavourTags.map { findOrCreateTag(name: $0, kind: .flavour) }
            let editionTags = canExport.editionTags.map { findOrCreateTag(name: $0, kind: .edition) }
            let status = CanStatus(rawValue: canExport.status) ?? .drank
            let photoData: Data? = canExport.photoFilename.flatMap { archiveDataByName[$0] }
                ?? canExport.photoBase64.flatMap { Data(base64Encoded: $0) }
            let can = Can(
                name: canExport.name,
                status: status,
                notes: canExport.notes,
                rating: canExport.rating,
                photoData: photoData,
                dateAdded: canExport.dateAdded,
                dateBought: canExport.dateBought,
                dateDrank: canExport.dateDrank,
                flavourTags: flavourTags,
                editionTags: editionTags
            )
            context.insert(can)
        }
        return export.cans.count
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
