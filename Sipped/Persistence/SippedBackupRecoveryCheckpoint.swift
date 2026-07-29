import CryptoKit
import Foundation

// A destructive replacement is recoverable even if the app terminates after SwiftData commits.
// The ZIP is device-local, content-addressed and verified before the caller may mutate the store.
struct SippedBackupRecoveryCheckpoint {
  struct Result: Equatable {
    let operationID: UUID
    let backupURL: URL
    let sha256: String
    let createdAt: Date
  }

  private struct Manifest: Codable, Equatable {
    static let currentFormatVersion = 1

    let formatVersion: Int
    let operationID: UUID
    let backupFilename: String
    let sha256: String
    let byteCount: Int
    let createdAt: Date
  }

  private let directoryURL: URL
  private let now: () -> Date

  init(directoryURL: URL? = nil, now: @escaping () -> Date = Date.init) {
    self.directoryURL =
      directoryURL
      ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Sipped/BackupRecovery", isDirectory: true)
    self.now = now
  }

  func create(snapshot: CollectionExporter.Snapshot) throws -> Result {
    let archive = try CollectionExporter.makeZipData(snapshot: snapshot)
    let hash = SHA256.hash(data: archive).map { String(format: "%02x", $0) }.joined()
    let operationID = UUID()
    let createdAt = now()
    let filename = "sipped-recovery-\(operationID.uuidString.lowercased())-\(hash.prefix(12)).zip"
    let backupURL = directoryURL.appendingPathComponent(filename)
    let manifestURL = directoryURL.appendingPathComponent(
      "sipped-recovery-\(operationID.uuidString.lowercased()).json"
    )

    try FileManager.default.createDirectory(
      at: directoryURL,
      withIntermediateDirectories: true
    )
    try archive.write(to: backupURL, options: [.atomic, .completeFileProtectionUnlessOpen])
    let published = try Data(contentsOf: backupURL)
    guard published == archive else {
      throw SippedBackupRecoveryCheckpointError.verificationFailed
    }

    let manifest = Manifest(
      formatVersion: Manifest.currentFormatVersion,
      operationID: operationID,
      backupFilename: filename,
      sha256: hash,
      byteCount: archive.count,
      createdAt: createdAt
    )
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(manifest).write(
      to: manifestURL,
      options: [.atomic, .completeFileProtectionUnlessOpen]
    )

    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let readBack = try decoder.decode(Manifest.self, from: Data(contentsOf: manifestURL))
    guard readBack == manifest else {
      throw SippedBackupRecoveryCheckpointError.verificationFailed
    }
    return Result(
      operationID: operationID,
      backupURL: backupURL,
      sha256: hash,
      createdAt: createdAt
    )
  }
}

nonisolated enum SippedBackupRecoveryCheckpointError: LocalizedError, Equatable {
  case verificationFailed

  var errorDescription: String? {
    "Sipped could not verify the local recovery backup, so no data was replaced."
  }
}
