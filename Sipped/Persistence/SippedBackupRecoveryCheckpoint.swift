import CryptoKit
import Foundation

// A destructive replacement is recoverable even if the app terminates after SwiftData commits.
// The ZIP is device-local, content-addressed and verified before the caller may mutate the store.
nonisolated struct SippedBackupRecoveryCheckpoint: Sendable {
  struct Result: Equatable, Sendable {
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
  private let now: @Sendable () -> Date

  private static var durableWritingOptions: Data.WritingOptions {
    #if os(macOS)
      // macOS 26 exposes the iOS file-protection option but an app without Data Protection can no
      // longer reopen its own file (NSCocoaErrorDomain 257). FileVault and the app sandbox protect
      // this app-local directory on macOS, while atomic replacement still prevents partial files.
      return [.atomic]
    #else
      // On iPhone, keep the recovery copy readable while Sipped is open and protected afterwards.
      return [.atomic, .completeFileProtectionUnlessOpen]
    #endif
  }

  init(directoryURL: URL? = nil, now: @escaping @Sendable () -> Date = Date.init) {
    self.directoryURL =
      directoryURL
      ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Sipped/BackupRecovery", isDirectory: true)
    self.now = now
  }

  func create(snapshot: CollectionExporter.Snapshot) throws -> Result {
    let operationID = UUID()
    let manifestURL = directoryURL.appendingPathComponent(
      "sipped-recovery-\(operationID.uuidString.lowercased()).json"
    )
    var backupURL: URL?

    do {
      try Task.checkCancellation()
      let archive = try CollectionExporter.makeCancellableZipData(snapshot: snapshot)
      try Task.checkCancellation()
      let hash = SHA256.hash(data: archive).map { String(format: "%02x", $0) }.joined()
      // The manifest's ISO-8601 contract stores whole seconds. Canonicalize before constructing
      // either value so its exact read-back check does not reject a valid fractional Date.now.
      let createdAt = Date(timeIntervalSince1970: now().timeIntervalSince1970.rounded(.down))
      let filename =
        "sipped-recovery-\(operationID.uuidString.lowercased())-\(hash.prefix(12)).zip"
      let publishedBackupURL = directoryURL.appendingPathComponent(filename)
      backupURL = publishedBackupURL

      try FileManager.default.createDirectory(
        at: directoryURL,
        withIntermediateDirectories: true
      )
      try Task.checkCancellation()
      try archive.write(
        to: publishedBackupURL,
        options: Self.durableWritingOptions
      )
      try Task.checkCancellation()
      let published = try Data(contentsOf: publishedBackupURL)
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
        options: Self.durableWritingOptions
      )

      try Task.checkCancellation()
      let decoder = JSONDecoder()
      decoder.dateDecodingStrategy = .iso8601
      let readBack = try decoder.decode(Manifest.self, from: Data(contentsOf: manifestURL))
      guard readBack == manifest else {
        throw SippedBackupRecoveryCheckpointError.verificationFailed
      }
      return Result(
        operationID: operationID,
        backupURL: publishedBackupURL,
        sha256: hash,
        createdAt: createdAt
      )
    } catch {
      // A cancelled or failed preflight must not leave an orphaned archive that looks like a
      // valid recovery point even though no replacement was authorised.
      if let backupURL { try? FileManager.default.removeItem(at: backupURL) }
      try? FileManager.default.removeItem(at: manifestURL)
      throw error
    }
  }

  func discard(_ result: Result) {
    let manifestURL = directoryURL.appendingPathComponent(
      "sipped-recovery-\(result.operationID.uuidString.lowercased()).json"
    )
    try? FileManager.default.removeItem(at: result.backupURL)
    try? FileManager.default.removeItem(at: manifestURL)
  }
}

nonisolated enum SippedBackupRecoveryCheckpointError: LocalizedError, Equatable {
  case verificationFailed

  var errorDescription: String? {
    "Sipped could not verify the local recovery backup, so no data was replaced."
  }
}
