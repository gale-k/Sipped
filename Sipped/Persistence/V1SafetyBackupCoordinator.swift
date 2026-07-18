import CryptoKit
import Foundation
import SwiftData

// The coordinator snapshots V1 on the model actor, then performs ZIP, hash and file work away from
// the main actor. No V2 ModelContainer may be created until this method returns successfully.
struct V1SafetyBackupCoordinator {
  nonisolated private static let manifestFilename = "sipped-v1-safety-backup-manifest.json"

  private let recoveryDirectoryURL: URL?
  private let creationDate: Date?

  init(recoveryDirectoryURL: URL? = nil, creationDate: Date? = nil) {
    self.recoveryDirectoryURL = recoveryDirectoryURL
    self.creationDate = creationDate
  }

  @MainActor
  func ensureVerifiedBackup(
    for container: ModelContainer,
    forceRefresh: Bool = false
  ) async throws -> V1SafetyBackupResult {
    let directory = try recoveryDirectoryURL ?? Self.defaultRecoveryDirectoryURL()
    if !forceRefresh,
      let existing = try await Task.detached(
        priority: .utility,
        operation: {
          try Self.verifiedExistingBackup(in: directory)
        }
      ).value
    {
      // #35 needs one durable snapshot, not a full photo re-export on every launch. #36
      // forces a refresh immediately before opening V2 so the migration backup is current.
      return existing
    }

    let context = container.mainContext
    // Explicit V1 model names keep this code valid after #36 moves global aliases to V2.
    let cans = try context.fetch(FetchDescriptor<SippedSchemaV1.Can>())
    let tags = try context.fetch(FetchDescriptor<SippedSchemaV1.Tag>())
    let packs = try context.fetch(FetchDescriptor<SippedSchemaV1.ExpeditionPack>())
    let items = try context.fetch(FetchDescriptor<SippedSchemaV1.ExpeditionItem>())
    let associations = try context.fetch(FetchDescriptor<SippedSchemaV1.GlobalDrinkAssociation>())

    // Copy every external photo byte while the V1 container is live; the immutable snapshot is
    // the only model-derived value allowed to cross into detached archive work.
    let snapshot = try V1SafetyBackupArchive.makeSnapshot(
      cans: cans,
      tags: tags,
      expeditionPacks: packs,
      expeditionItems: items,
      associations: associations
    )
    let counts = V1SafetyBackupCounts(
      cans: cans.count,
      tags: tags.count,
      expeditionPacks: packs.count,
      expeditionItems: items.count,
      globalDrinkAssociations: associations.count,
      images: snapshot.images.count
    )
    let expectedBackupIDs = snapshot.cans.map { $0.backupID.uuidString }.sorted()
    let requestedCreationDate = creationDate

    return try await Task.detached(priority: .utility) {
      try Self.ensureVerifiedBackup(
        snapshot: snapshot,
        counts: counts,
        expectedBackupIDs: expectedBackupIDs,
        recoveryDirectoryURL: directory,
        requestedCreationDate: requestedCreationDate
      )
    }.value
  }

  nonisolated private static func ensureVerifiedBackup(
    snapshot: V1SafetyBackupArchive.Snapshot,
    counts: V1SafetyBackupCounts,
    expectedBackupIDs: [String],
    recoveryDirectoryURL: URL,
    requestedCreationDate: Date?
  ) throws -> V1SafetyBackupResult {
    let fileManager = FileManager.default
    try fileManager.createDirectory(
      at: recoveryDirectoryURL,
      withIntermediateDirectories: true
    )
    removeStalePartialFiles(in: recoveryDirectoryURL, fileManager: fileManager)

    let manifestURL = recoveryDirectoryURL.appendingPathComponent(manifestFilename)
    let existingManifest = try? readManifest(at: manifestURL)
    let backupIDHash = sha256Hex(Data(expectedBackupIDs.joined(separator: "\n").utf8))

    if let existingManifest,
      existingManifest.hasSupportedFormat,
      existingManifest.counts == counts,
      existingManifest.backupIDHash == backupIDHash,
      isPlainFilename(existingManifest.backupFilename)
    {
      // Rebuild deterministic bytes using the manifest's original export date. Any field,
      // relationship, image or expedition change therefore invalidates the previous SHA.
      let candidateData = try V1SafetyBackupArchive.makeZipData(
        snapshot: snapshot,
        exportDate: existingManifest.createdAt
      )
      let existingURL = recoveryDirectoryURL.appendingPathComponent(existingManifest.backupFilename)
      if sha256Hex(candidateData) == existingManifest.sha256,
        try verifyPublishedBackup(
          at: existingURL,
          manifest: existingManifest,
          expectedBackupIDs: expectedBackupIDs
        )
      {
        return V1SafetyBackupResult(
          backupURL: existingURL,
          manifest: existingManifest,
          wasCreated: false
        )
      }
    }

    // JSON's ISO-8601 strategy stores whole seconds. Canonicalising before hashing and writing
    // makes the in-memory manifest equal the version read back from disk on a normal launch.
    let createdAt = try canonicalISO8601Date(requestedCreationDate ?? .now)
    let archiveData = try V1SafetyBackupArchive.makeZipData(
      snapshot: snapshot,
      exportDate: createdAt
    )
    let archiveSHA = sha256Hex(archiveData)
    try verifyArchive(
      archiveData,
      counts: counts,
      expectedBackupIDs: expectedBackupIDs
    )

    let filename = safetyBackupFilename(createdAt: createdAt, sha256: archiveSHA)
    let finalURL = recoveryDirectoryURL.appendingPathComponent(filename)
    let partialURL = recoveryDirectoryURL.appendingPathComponent(".\(filename).partial")
    try? fileManager.removeItem(at: partialURL)
    defer { try? fileManager.removeItem(at: partialURL) }

    // The partial is written and reparsed before a single move publishes it at the final URL.
    try archiveData.write(to: partialURL, options: .atomic)
    let partialData = try Data(contentsOf: partialURL)
    guard partialData == archiveData else { throw V1SafetyBackupError.partialWriteMismatch }
    try verifyArchive(
      partialData,
      counts: counts,
      expectedBackupIDs: expectedBackupIDs
    )

    if fileManager.fileExists(atPath: finalURL.path) {
      try fileManager.removeItem(at: finalURL)
    }
    try fileManager.moveItem(at: partialURL, to: finalURL)

    let manifest = V1SafetyBackupManifest(
      createdAt: createdAt,
      backupFilename: filename,
      sha256: archiveSHA,
      byteCount: archiveData.count,
      counts: counts,
      backupIDHash: backupIDHash
    )
    guard
      try verifyPublishedBackup(
        at: finalURL,
        manifest: manifest,
        expectedBackupIDs: expectedBackupIDs
      )
    else {
      throw V1SafetyBackupError.publishedBackupMismatch
    }

    // The atomic manifest write is deliberately last: only this marker makes the backup valid.
    let manifestData = try makeManifestEncoder().encode(manifest)
    try manifestData.write(to: manifestURL, options: .atomic)
    guard try readManifest(at: manifestURL) == manifest else {
      throw V1SafetyBackupError.manifestWriteMismatch
    }

    // Once the manifest points at the new verified archive, the prior generation is no longer
    // needed. Best-effort pruning bounds disk use without endangering the newly published copy.
    if let previousFilename = existingManifest?.backupFilename,
      previousFilename != filename,
      isPlainFilename(previousFilename)
    {
      try? fileManager.removeItem(
        at: recoveryDirectoryURL.appendingPathComponent(previousFilename)
      )
    }

    return V1SafetyBackupResult(backupURL: finalURL, manifest: manifest, wasCreated: true)
  }

  nonisolated private static func verifyPublishedBackup(
    at url: URL,
    manifest: V1SafetyBackupManifest,
    expectedBackupIDs: [String]
  ) throws -> Bool {
    guard FileManager.default.fileExists(atPath: url.path) else { return false }
    let data = try Data(contentsOf: url)
    guard data.count == manifest.byteCount, sha256Hex(data) == manifest.sha256 else {
      return false
    }
    try verifyArchive(data, counts: manifest.counts, expectedBackupIDs: expectedBackupIDs)
    return true
  }

  // Launch recovery can expose the most recent manifest-verified archive even when a later
  // migration step fails. This check does not need the live V1 store or rebuild large photos.
  nonisolated static func verifiedExistingBackup(
    in recoveryDirectoryURL: URL
  ) throws -> V1SafetyBackupResult? {
    let manifestURL = recoveryDirectoryURL.appendingPathComponent(manifestFilename)
    guard let manifest = try? readManifest(at: manifestURL),
      manifest.hasSupportedFormat,
      isPlainFilename(manifest.backupFilename)
    else {
      return nil
    }
    let backupURL = recoveryDirectoryURL.appendingPathComponent(manifest.backupFilename)
    guard FileManager.default.fileExists(atPath: backupURL.path),
      let fileSize = try? backupURL.resourceValues(forKeys: [.fileSizeKey]).fileSize,
      fileSize == manifest.byteCount,
      try sha256Hex(fileAt: backupURL) == manifest.sha256
    else {
      return nil
    }
    // Initial publication already hashes and reparses every byte. Subsequent #35 launches use
    // a streaming hash without rebuilding model or image snapshots; #36 forces a full current-
    // store rebuild and validation immediately before migration.
    return V1SafetyBackupResult(
      backupURL: backupURL,
      manifest: manifest,
      wasCreated: false
    )
  }

  nonisolated private static func verifyArchive(
    _ data: Data,
    counts: V1SafetyBackupCounts,
    expectedBackupIDs: [String]
  ) throws {
    try V1SafetyBackupArchive.validate(
      entries: StoredZipArchive.readEntries(from: data),
      counts: counts,
      expectedBackupIDs: expectedBackupIDs
    )
  }

  nonisolated private static func readManifest(at url: URL) throws -> V1SafetyBackupManifest {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(V1SafetyBackupManifest.self, from: Data(contentsOf: url))
  }

  nonisolated private static func makeManifestEncoder() -> JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return encoder
  }

  nonisolated private static func canonicalISO8601Date(_ date: Date) throws -> Date {
    let data = try makeManifestEncoder().encode(date)
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(Date.self, from: data)
  }

  nonisolated static func defaultRecoveryDirectoryURL() throws -> URL {
    guard
      let applicationSupport = FileManager.default.urls(
        for: .applicationSupportDirectory,
        in: .userDomainMask
      ).first
    else {
      throw V1SafetyBackupError.missingApplicationSupportDirectory
    }
    return
      applicationSupport
      .appendingPathComponent("Sipped", isDirectory: true)
      .appendingPathComponent("Recovery", isDirectory: true)
  }

  nonisolated private static func safetyBackupFilename(createdAt: Date, sha256: String) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyyMMdd-HHmmss"
    return "sipped-v1-safety-\(formatter.string(from: createdAt))-\(sha256.prefix(12)).zip"
  }

  nonisolated private static func sha256Hex(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  nonisolated private static func sha256Hex(fileAt url: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var hasher = SHA256()
    while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
      // Chunked hashing validates byte-for-byte reuse without retaining a second full ZIP.
      hasher.update(data: chunk)
    }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
  }

  nonisolated private static func isPlainFilename(_ value: String) -> Bool {
    // A manifest may never escape the dedicated recovery directory through path traversal.
    !value.isEmpty && value == URL(fileURLWithPath: value).lastPathComponent
  }

  nonisolated private static func removeStalePartialFiles(
    in directory: URL,
    fileManager: FileManager
  ) {
    guard
      let files = try? fileManager.contentsOfDirectory(
        at: directory,
        includingPropertiesForKeys: nil
      )
    else { return }
    for file in files where file.lastPathComponent.hasSuffix(".partial") {
      try? fileManager.removeItem(at: file)
    }
  }
}

nonisolated enum V1SafetyBackupError: LocalizedError {
  case missingApplicationSupportDirectory
  case missingCollectionDocument
  case missingRecoveryDocument
  case unexpectedBackupVersion(Int)
  case unexpectedRecoveryVersion
  case backupIdentityMismatch
  case recordCountMismatch
  case imageCountMismatch
  case invalidRecoveryRelationship
  case partialWriteMismatch
  case publishedBackupMismatch
  case manifestWriteMismatch

  var errorDescription: String? {
    switch self {
    case .missingApplicationSupportDirectory:
      "Sipped could not find a safe local folder for the migration backup."
    case .missingCollectionDocument:
      "The migration backup is missing collection.json."
    case .missingRecoveryDocument:
      "The migration backup is missing its lossless V1 recovery document."
    case .unexpectedBackupVersion(let version):
      "The migration backup used unsupported format version \(version)."
    case .unexpectedRecoveryVersion:
      "The migration backup used an unsupported V1 recovery format."
    case .backupIdentityMismatch:
      "The migration backup does not contain the expected drink identities."
    case .recordCountMismatch:
      "The migration backup does not contain every local record."
    case .imageCountMismatch:
      "The migration backup does not contain every referenced image."
    case .invalidRecoveryRelationship:
      "The migration backup contains an invalid V1 relationship."
    case .partialWriteMismatch:
      "The migration backup changed while it was being written."
    case .publishedBackupMismatch:
      "The published migration backup failed its final verification."
    case .manifestWriteMismatch:
      "The migration backup completion record failed verification."
    }
  }
}
