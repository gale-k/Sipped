import Foundation
import zlib

// Minimal stored ZIP support keeps backup export and restore independent of third-party packages.
enum StoredZipArchive {
    // Backups are local and photos are downsampled before export, so these caps are generous for
    // real collections while preventing a malformed import from exhausting memory or looping forever.
    nonisolated private static let maximumEntryCount = 10_000
    nonisolated private static let maximumEntrySize = 64 * 1024 * 1024
    // The aggregate cap protects both the source Data and the per-entry copies retained by imports.
    nonisolated static let maximumArchiveSize = 512 * 1024 * 1024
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
        try makeData(entries: entries, cancellationCheck: {})
    }

    nonisolated static func makeData(
        entries: [(name: String, data: Data)],
        cancellationCheck: () throws -> Void
    ) throws -> Data {
        try cancellationCheck()
        guard entries.count <= maximumEntryCount,
              entries.allSatisfy({ $0.data.count <= maximumEntrySize }),
              entries.reduce(into: 0, { $0 += $1.data.count }) <= maximumArchiveSize else {
            throw ZipError.entryTooLarge
        }
        var output = Data()
        var centralEntries: [CentralEntry] = []
        output.reserveCapacity(estimatedArchiveSize(for: entries))

        for entry in entries {
            try cancellationCheck()
            guard let nameData = entry.name.data(using: .utf8),
                  nameData.count <= UInt16.max,
                  entry.data.count <= UInt32.max,
                  output.count <= UInt32.max else {
                throw ZipError.entryTooLarge
            }

            let crc = try CRC32.checksum(
                entry.data,
                cancellationCheck: cancellationCheck
            )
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

        guard centralEntries.count <= UInt16.max, output.count <= UInt32.max else { throw ZipError.entryTooLarge }
        let centralDirectoryOffset = UInt32(output.count)

        for entry in centralEntries {
            try cancellationCheck()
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

        try cancellationCheck()
        return output
    }

    nonisolated private static func estimatedArchiveSize(for entries: [(name: String, data: Data)]) -> Int {
        // Reserve close to the final ZIP size so large photo exports avoid repeated Data reallocations.
        entries.reduce(22) { total, entry in
            total + 76 + (entry.name.utf8.count * 2) + entry.data.count
        }
    }

    nonisolated static func readEntries(from data: Data) throws -> [String: Data] {
        try readEntries(from: data, cancellationCheck: {})
    }

    nonisolated static func readEntries(
        from data: Data,
        cancellationCheck: () throws -> Void
    ) throws -> [String: Data] {
        try cancellationCheck()
        guard data.count <= maximumArchiveSize else { throw ZipError.entryTooLarge }
        guard let endOffset = findEndOfCentralDirectory(in: data) else {
            throw ZipError.invalidArchive
        }

        guard endOffset + 22 <= data.count,
              let entryCountValue = data.uint16IfAvailable(at: endOffset + 10),
              let centralDirectorySizeValue = data.uint32IfAvailable(at: endOffset + 12),
              let centralDirectoryOffsetValue = data.uint32IfAvailable(at: endOffset + 16) else {
            throw ZipError.invalidArchive
        }

        let entryCount = Int(entryCountValue)
        let centralDirectorySize = Int(centralDirectorySizeValue)
        let centralDirectoryOffset = Int(centralDirectoryOffsetValue)
        guard entryCount <= maximumEntryCount,
              centralDirectoryOffset <= endOffset,
              centralDirectorySize <= endOffset - centralDirectoryOffset else {
            throw ZipError.invalidArchive
        }

        let centralDirectoryEnd = centralDirectoryOffset + centralDirectorySize
        var cursor = centralDirectoryOffset
        var entries: [String: Data] = [:]
        var totalEntrySize = 0

        for _ in 0..<entryCount {
            try cancellationCheck()
            guard cursor + 46 <= centralDirectoryEnd,
                  let signature = data.uint32IfAvailable(at: cursor),
                  signature == 0x02014b50,
                  let method = data.uint16IfAvailable(at: cursor + 10),
                  let expectedCRC = data.uint32IfAvailable(at: cursor + 16),
                  let compressedSizeValue = data.uint32IfAvailable(at: cursor + 20),
                  let nameLengthValue = data.uint16IfAvailable(at: cursor + 28),
                  let extraLengthValue = data.uint16IfAvailable(at: cursor + 30),
                  let commentLengthValue = data.uint16IfAvailable(at: cursor + 32),
                  let localHeaderOffsetValue = data.uint32IfAvailable(at: cursor + 42) else {
                throw ZipError.invalidArchive
            }
            guard method == 0 else { throw ZipError.unsupportedCompression }

            let compressedSize = Int(compressedSizeValue)
            let nameLength = Int(nameLengthValue)
            let extraLength = Int(extraLengthValue)
            let commentLength = Int(commentLengthValue)
            let localHeaderOffset = Int(localHeaderOffsetValue)
            guard compressedSize <= maximumEntrySize else { throw ZipError.entryTooLarge }
            guard totalEntrySize <= maximumArchiveSize - compressedSize else { throw ZipError.entryTooLarge }
            totalEntrySize += compressedSize
            let nameStart = cursor + 46
            let nameEnd = nameStart + nameLength
            let nextCursor = nameEnd + extraLength + commentLength
            guard nameEnd <= centralDirectoryEnd,
                  nextCursor <= centralDirectoryEnd,
                  let name = String(data: data[nameStart..<nameEnd], encoding: .utf8),
                  entries[name] == nil,
                  localHeaderOffset + 30 <= data.count,
                  let localSignature = data.uint32IfAvailable(at: localHeaderOffset),
                  localSignature == 0x04034b50,
                  let localNameLengthValue = data.uint16IfAvailable(at: localHeaderOffset + 26),
                  let localExtraLengthValue = data.uint16IfAvailable(at: localHeaderOffset + 28) else {
                throw ZipError.invalidArchive
            }

            let localNameLength = Int(localNameLengthValue)
            let localExtraLength = Int(localExtraLengthValue)
            let dataStart = localHeaderOffset + 30 + localNameLength + localExtraLength
            let dataEnd = dataStart + compressedSize
            guard dataStart <= data.count, dataEnd <= data.count else { throw ZipError.invalidArchive }
            let entryData = Data(data[dataStart..<dataEnd])
            guard try CRC32.checksum(
                entryData,
                cancellationCheck: cancellationCheck
            ) == expectedCRC else {
                throw ZipError.invalidArchive
            }
            entries[name] = entryData

            cursor = nextCursor
        }

        try cancellationCheck()
        guard cursor == centralDirectoryEnd else { throw ZipError.invalidArchive }
        return entries
    }

    nonisolated private static func findEndOfCentralDirectory(in data: Data) -> Int? {
        guard data.count >= 22 else { return nil }
        let minimumOffset = max(0, data.count - 65_557)
        var cursor = data.count - 22
        while cursor >= minimumOffset {
            if data.uint32IfAvailable(at: cursor) == 0x06054b50 {
                return cursor
            }
            cursor -= 1
        }
        return nil
    }
}

private enum CRC32 {
    nonisolated static func checksum(_ data: Data) -> UInt32 {
        // Non-cancellable migration and verification callers retain the original compact API.
        checksum(data, cancellationCheck: {})
    }

    nonisolated static func checksum(
        _ data: Data,
        cancellationCheck: () throws -> Void
    ) rethrows -> UInt32 {
        try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var crc: uLong = 0
            // The platform ZIP CRC routine processes bytes in optimized native code. Chunking
            // preserves the original 64 KiB cancellation frequency without a Swift loop per byte.
            for chunkStart in stride(from: 0, to: bytes.count, by: 64 * 1024) {
                try cancellationCheck()
                let count = min(64 * 1024, bytes.count - chunkStart)
                let start = bytes.baseAddress!.advanced(by: chunkStart)
                    .assumingMemoryBound(to: Bytef.self)
                crc = zlib.crc32(crc, start, uInt(count))
            }
            try cancellationCheck()
            return UInt32(crc)
        }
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

    // Archive offsets are untrusted input. Returning nil here turns malformed files into a normal
    // import error instead of a bounds trap which would terminate the app.
    nonisolated func uint16IfAvailable(at offset: Int) -> UInt16? {
        guard offset >= 0, offset <= count - 2 else { return nil }
        return UInt16(self[offset]) | (UInt16(self[offset + 1]) << 8)
    }

    nonisolated func uint32IfAvailable(at offset: Int) -> UInt32? {
        guard offset >= 0, offset <= count - 4 else { return nil }
        return UInt32(self[offset])
            | (UInt32(self[offset + 1]) << 8)
            | (UInt32(self[offset + 2]) << 16)
            | (UInt32(self[offset + 3]) << 24)
    }
}
