import Foundation

// Minimal stored ZIP support keeps collection import/export independent of third-party packages.
enum StoredZipArchive {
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

    nonisolated static func makeData(entries: [(name: String, data: Data)]) throws -> Data {
        var output = Data()
        var centralEntries: [CentralEntry] = []
        output.reserveCapacity(estimatedArchiveSize(for: entries))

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

    nonisolated private static func estimatedArchiveSize(for entries: [(name: String, data: Data)]) -> Int {
        // Reserve close to the final ZIP size so large photo exports avoid repeated Data reallocations.
        entries.reduce(22) { total, entry in
            total + 76 + (entry.name.utf8.count * 2) + entry.data.count
        }
    }

    nonisolated static func readEntries(from data: Data) throws -> [String: Data] {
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

    nonisolated private static func findEndOfCentralDirectory(in data: Data) -> Int? {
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
    nonisolated private static let table: [UInt32] = {
        (0..<256).map { byte -> UInt32 in
            var value = UInt32(byte)
            for _ in 0..<8 {
                value = value & 1 == 1 ? (value >> 1) ^ 0xedb88320 : value >> 1
            }
            return value
        }
    }()

    nonisolated static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xffffffff
        for byte in data {
            // A table lookup does the same CRC32 math as the bit loop, but once per byte instead of eight branchy steps.
            crc = (crc >> 8) ^ table[Int((crc ^ UInt32(byte)) & 0xff)]
        }
        return crc ^ 0xffffffff
    }
}

private extension Data {
    nonisolated mutating func appendUInt16(_ value: UInt16) {
        append(UInt8(value & 0xff))
        append(UInt8((value >> 8) & 0xff))
    }

    nonisolated mutating func appendUInt32(_ value: UInt32) {
        append(UInt8(value & 0xff))
        append(UInt8((value >> 8) & 0xff))
        append(UInt8((value >> 16) & 0xff))
        append(UInt8((value >> 24) & 0xff))
    }

    nonisolated func uint16(at offset: Int) -> UInt16 {
        UInt16(self[offset]) | (UInt16(self[offset + 1]) << 8)
    }

    nonisolated func uint32(at offset: Int) -> UInt32 {
        UInt32(self[offset])
            | (UInt32(self[offset + 1]) << 8)
            | (UInt32(self[offset + 2]) << 16)
            | (UInt32(self[offset + 3]) << 24)
    }
}
