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
    // A relaunched UI test should see only the recovery copies belonging to its isolated store.
    #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
      if directoryURL == nil, ProcessInfo.processInfo.environment["SIPPED_UI_TESTING"] == "1" {
        self.directoryURL = FileManager.default.temporaryDirectory
          .appendingPathComponent("Sipped-UI-Tests", isDirectory: true)
          .appendingPathComponent(SippedProcessDefaults.uiTestSessionID, isDirectory: true)
          .appendingPathComponent("BackupRecovery", isDirectory: true)
        self.now = now
        return
      }
    #endif
    self.directoryURL = directoryURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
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

      // Byte equality cannot prove restorability. Exercise the normal reader against a fresh
      // destination, including its photo, audio and relationship validation, before publication.
      do {
        _ = try BackupRestorer.prepareAnalysis(
          at: publishedBackupURL,
          input: BackupRestoreAnalysisInput(cans: [], expeditionPacks: [], expeditionAssociations: [])
        )
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        throw SippedBackupRecoveryCheckpointError.unrestorable(error.localizedDescription)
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

  func savedCheckpoints() throws -> [Result] {
    let files: [URL]
    do {
      files = try FileManager.default.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil)
    } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
      return []
    }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    // Enumerate small manifests after relaunch; hash only the archive the user actually opens.
    return files.compactMap { file -> Result? in
      guard file.pathExtension == "json",
            let data = try? Data(contentsOf: file),
            let manifest = try? decoder.decode(Manifest.self, from: data),
            manifest.formatVersion == Manifest.currentFormatVersion else { return nil }
      let stem = "sipped-recovery-\(manifest.operationID.uuidString.lowercased())"
      guard file.lastPathComponent == stem + ".json", manifest.sha256.count == 64,
            manifest.sha256.allSatisfy(\.isHexDigit),
            manifest.backupFilename == "\(stem)-\(manifest.sha256.prefix(12)).zip" else { return nil }
      let url = directoryURL.appendingPathComponent(manifest.backupFilename)
      guard FileManager.default.fileExists(atPath: url.path) else { return nil }
      return Result(operationID: manifest.operationID, backupURL: url, sha256: manifest.sha256,
                    createdAt: manifest.createdAt)
    }.sorted {
      ($0.createdAt, $0.backupURL.lastPathComponent) > ($1.createdAt, $1.backupURL.lastPathComponent)
    }
  }

  static func verifySavedArchive(_ checkpoint: Result) throws {
    let data = try Data(contentsOf: checkpoint.backupURL, options: .mappedIfSafe)
    guard SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == checkpoint.sha256 else {
      throw SippedBackupRecoveryCheckpointError.savedCopyChanged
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
  case unrestorable(String)
  case savedCopyChanged

  var errorDescription: String? {
    switch self {
    case .verificationFailed:
      "Sipped could not verify the local recovery backup, so no data was replaced."
    case .unrestorable(let reason):
      "Sipped could not restore a recovery copy of your current collection. No data was replaced. \(reason)"
    case .savedCopyChanged:
      "This recovery backup has changed since it was saved. Choose another recovery copy."
    }
  }
}
