import CryptoKit
import Foundation

// SQLite may have committed bytes in its WAL beside the main store. The SHM file contains
// rebuildable coordination metadata rather than user pages, so evidence deliberately covers only
// the main store and any data-bearing WAL after V3 has closed.
nonisolated struct SippedPreservedStoreEvidence: Codable, Equatable, Sendable {
  struct File: Codable, Equatable, Sendable {
    let suffix: String
    let byteCount: Int
    let sha256: String
  }

  let files: [File]
  let combinedHash: String

  static func capture(storeURL: URL) throws -> Self {
    let files = try candidateURLs(for: storeURL).compactMap { candidate -> File? in
      guard FileManager.default.fileExists(atPath: candidate.url.path) else { return nil }
      let attributes = try FileManager.default.attributesOfItem(atPath: candidate.url.path)
      guard let byteCount = attributes[.size] as? NSNumber else {
        throw SippedPreservedStoreEvidenceError.missingFileSize(candidate.suffix)
      }
      return File(
        suffix: candidate.suffix,
        byteCount: byteCount.intValue,
        sha256: try sha256Hex(of: candidate.url)
      )
    }.sorted { $0.suffix < $1.suffix }
    guard files.contains(where: { $0.suffix.isEmpty }) else {
      throw SippedPreservedStoreEvidenceError.mainStoreMissing
    }
    return try Self(
      files: files,
      combinedHash: canonicalHash(files)
    )
  }

  func verify(storeURL: URL) throws {
    let actual = try Self.capture(storeURL: storeURL)
    guard actual == self else {
      throw SippedPreservedStoreEvidenceError.storeChanged
    }
  }

  private static func candidateURLs(
    for storeURL: URL
  ) -> [(suffix: String, url: URL)] {
    ["", "-wal"].map { suffix in
      (
        suffix,
        URL(fileURLWithPath: storeURL.path + suffix)
      )
    }
  }

  private static func sha256Hex(of url: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var hasher = SHA256()
    while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
      hasher.update(data: chunk)
    }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
  }

  private static func canonicalHash<Value: Encodable>(_ value: Value) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return SHA256.hash(data: try encoder.encode(value))
      .map { String(format: "%02x", $0) }
      .joined()
  }
}

nonisolated enum SippedPreservedStoreEvidenceError: LocalizedError, Equatable {
  case mainStoreMissing
  case missingFileSize(String)
  case storeChanged

  var errorDescription: String? {
    switch self {
    case .mainStoreMissing:
      "The preserved V3 store is missing."
    case .missingFileSize(let suffix):
      "Sipped could not inspect the preserved V3 store component \(suffix)."
    case .storeChanged:
      "The preserved V3 store changed after the V4 adoption copy was created."
    }
  }
}
