import Foundation

// Counts cover every V1 SwiftData entity so a verified archive cannot be mistaken for a complete
// safety backup when its expedition or association payload is missing.
nonisolated struct V1SafetyBackupCounts: Codable, Equatable, Sendable {
  let cans: Int
  let tags: Int
  let expeditionPacks: Int
  let expeditionItems: Int
  let globalDrinkAssociations: Int
  let images: Int
}

// The manifest is committed only after the ZIP has been reparsed and hashed. Its presence is the
// durable completion marker used to distinguish a published backup from an interrupted partial.
nonisolated struct V1SafetyBackupManifest: Codable, Equatable, Sendable {
  // Version 2 requires the frozen lossless recovery document added alongside collection.json.
  static let currentManifestVersion = 2
  static let sourceSchemaVersion = "1.0.0"
  static let backupFormatVersion = 12

  let manifestVersion: Int
  let sourceSchemaVersion: String
  let backupFormatVersion: Int
  let createdAt: Date
  let backupFilename: String
  let sha256: String
  let byteCount: Int
  let counts: V1SafetyBackupCounts
  let backupIDHash: String

  init(
    createdAt: Date,
    backupFilename: String,
    sha256: String,
    byteCount: Int,
    counts: V1SafetyBackupCounts,
    backupIDHash: String
  ) {
    self.manifestVersion = Self.currentManifestVersion
    self.sourceSchemaVersion = Self.sourceSchemaVersion
    self.backupFormatVersion = Self.backupFormatVersion
    self.createdAt = createdAt
    self.backupFilename = backupFilename
    self.sha256 = sha256
    self.byteCount = byteCount
    self.counts = counts
    self.backupIDHash = backupIDHash
  }

  var hasSupportedFormat: Bool {
    manifestVersion == Self.currentManifestVersion
      && sourceSchemaVersion == Self.sourceSchemaVersion
      && backupFormatVersion == Self.backupFormatVersion
  }
}

// Launch records whether it reused a byte-for-byte verified backup or atomically published a new
// one. The URL is retained for #36's recovery screen and the pre-migration user export gate.
nonisolated struct V1SafetyBackupResult: Equatable, Sendable {
  let backupURL: URL
  let manifest: V1SafetyBackupManifest
  let wasCreated: Bool
}
