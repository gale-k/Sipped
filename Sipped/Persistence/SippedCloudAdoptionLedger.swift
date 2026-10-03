import Foundation

// Adoption checkpoints can be only milliseconds apart. Numeric Date encoding preserves that
// ordering across relaunches; the decoder also accepts the ISO-8601 strings written by earlier
// development builds so their recovery evidence is not discarded.
nonisolated enum SippedCloudOperationalJSON {
  static func makeEncoder() -> JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .secondsSince1970
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return encoder
  }

  static func makeDecoder() -> JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .custom { decoder in
      let container = try decoder.singleValueContainer()
      if let seconds = try? container.decode(Double.self) {
        return Date(timeIntervalSince1970: seconds)
      }
      let value = try container.decode(String.self)
      let fractionalFormatter = ISO8601DateFormatter()
      fractionalFormatter.formatOptions = [
        .withInternetDateTime, .withFractionalSeconds,
      ]
      if let date = fractionalFormatter.date(from: value) {
        return date
      }
      let formatter = ISO8601DateFormatter()
      formatter.formatOptions = [.withInternetDateTime]
      guard let date = formatter.date(from: value) else {
        throw DecodingError.dataCorruptedError(
          in: container,
          debugDescription: "Expected a numeric or ISO-8601 adoption timestamp."
        )
      }
      return date
    }
    return decoder
  }
}

// The ledger lives outside SwiftData, so a terminated store transaction cannot falsely advance the
// adoption state. Every transition is atomically written and read back before the next side effect.
nonisolated enum SippedCloudAdoptionState: String, Codable, Sendable {
  case preparingLocal
  case creatingSafetyBackup
  case buildingLocalV4
  case verifyingLocalV4
  case localOnly
  case awaitingAuthority
  case checkingAccount
  case waitingForInitialHydration
  case claimingInitialSeed
  case seeding
  case verifyingCloudCopy
  case waitingForCloudExport
  case additionalLocalData
  case available
  case paused
  case restoringPreviousLocal
}

nonisolated enum SippedCloudActiveStore: String, Codable, Sendable {
  case localV4
  case cloudV4
}

nonisolated enum SippedCloudAdoptionPauseReason: String, Codable, Sendable {
  case cloudUnavailable
  case accountChanged
  case anotherDeviceIsSeeding
  case migrationFailed
  case safetyBackupFailed
  case verificationFailed
  case initialHydrationFailed
  case cloudExportFailed
  case userCancelled
  case unknown
}

nonisolated struct SippedAdoptionSafetyBackupEvidence: Codable, Equatable, Sendable {
  let filename: String
  let sha256: String
  let byteCount: Int
  let createdAt: Date
  let sourceVerificationHash: String
}

nonisolated struct SippedCloudAdoptionLedger: Codable, Equatable, Sendable {
  static let currentFormatVersion = 1
  static let adoptionID = "sipped-v3-or-v4-to-cloud-v4"

  let formatVersion: Int
  let adoptionID: String
  let operationID: UUID
  let installationID: UUID
  let createdAt: Date
  let migrationDate: Date
  var updatedAt: Date
  var state: SippedCloudAdoptionState
  var activeStore: SippedCloudActiveStore
  var pauseReason: SippedCloudAdoptionPauseReason?
  var failureMessage: String?

  // Paths are device-local recovery evidence. They are never placed in a backup or CloudKit.
  // iOS can relocate an app's complete data container, so these values may be rebased only by the
  // adoption controller after it proves that the same store family moved together.
  var preservedV3StorePath: String
  var localV4StorePath: String
  var cloudV4StorePath: String
  var legacySafetyBackupPath: String?
  var preservedV3StoreEvidence: SippedPreservedStoreEvidence?
  var safetyBackup: SippedAdoptionSafetyBackupEvidence?
  var identityAssignments: SippedV4MigrationIdentityAssignments
  var expectedVerification: SippedV4VerificationSnapshot?

  // The one-way account fingerprint distinguishes a return to the original account from a switch.
  // It is never displayed, exported or written to the remote seed lease.
  var accountFingerprint: String?
  var authorityConfirmedAt: Date?
  // A local-only choice is distinct from a launch that simply could not check iCloud while
  // offline. Only the explicit choice suppresses automatic discovery on a later online launch.
  var cloudDiscoveryOptedOutAt: Date?
  var seedLeaseOperationID: UUID?
  var seedAttemptCount: Int
  var initialHydrationObservedAt: Date?
  // Managed CloudKit notifications are journalled outside SwiftData. Persisting the start
  // checkpoints lets a relaunched process reuse the matching setup, import or export evidence.
  var seedSetupCheckpointAt: Date?
  var seedExportCheckpointAt: Date?
  var hydrationCheckpointAt: Date?
  var seedStartedAt: Date?
  var seedWrittenAt: Date?
  var cloudVerifiedAt: Date?
  var exportObservedAt: Date?
  var completedAt: Date?
  var lastCloudActivityAt: Date?
  // Unlike the broader legacy activity checkpoint, this value is written only from the endedAt
  // evidence of a successful managed import or export observed by this installation.
  var lastSuccessfulManagedTransferAt: Date?
  var hasIndependentLocalData: Bool

  // A reviewed second-device import is a separate resumable operation. These optional checkpoints
  // let a terminated retry recognise exact rows it already inserted without treating them as an
  // unrelated stable-identity collision.
  var reviewedLocalImportVerification: SippedV4VerificationSnapshot?
  var reviewedLocalImportReplacesPortable: Bool?
  // A shelves-only reviewed import must not gain permission to copy overlapping drinks on retry.
  // Nil preserves the earlier ledger contract, which always resumed its content transaction.
  var reviewedLocalImportAddsContent: Bool?
  var reviewedLocalImportStartedAt: Date?
  var reviewedLocalContentWrittenAt: Date?
  var reviewedLocalPortableWrittenAt: Date?

  init(
    operationID: UUID = UUID(),
    installationID: UUID = UUID(),
    now: Date = .now,
    preservedV3StoreURL: URL,
    localV4StoreURL: URL,
    cloudV4StoreURL: URL
  ) {
    formatVersion = Self.currentFormatVersion
    adoptionID = Self.adoptionID
    self.operationID = operationID
    self.installationID = installationID
    createdAt = now
    migrationDate = now
    updatedAt = now
    state = .preparingLocal
    activeStore = .localV4
    pauseReason = nil
    failureMessage = nil
    preservedV3StorePath = preservedV3StoreURL.path
    localV4StorePath = localV4StoreURL.path
    cloudV4StorePath = cloudV4StoreURL.path
    legacySafetyBackupPath = nil
    preservedV3StoreEvidence = nil
    safetyBackup = nil
    identityAssignments = SippedV4MigrationIdentityAssignments()
    expectedVerification = nil
    accountFingerprint = nil
    authorityConfirmedAt = nil
    cloudDiscoveryOptedOutAt = nil
    seedLeaseOperationID = nil
    seedAttemptCount = 0
    initialHydrationObservedAt = nil
    seedSetupCheckpointAt = nil
    seedExportCheckpointAt = nil
    hydrationCheckpointAt = nil
    seedStartedAt = nil
    seedWrittenAt = nil
    cloudVerifiedAt = nil
    exportObservedAt = nil
    completedAt = nil
    lastCloudActivityAt = nil
    lastSuccessfulManagedTransferAt = nil
    hasIndependentLocalData = false
    reviewedLocalImportVerification = nil
    reviewedLocalImportReplacesPortable = nil
    reviewedLocalImportAddsContent = nil
    reviewedLocalImportStartedAt = nil
    reviewedLocalContentWrittenAt = nil
    reviewedLocalPortableWrittenAt = nil
  }

  mutating func rebaseStorePaths(
    preservedV3StoreURL: URL,
    localV4StoreURL: URL,
    cloudV4StoreURL: URL,
    at date: Date = .now
  ) {
    let previousStoreDirectory = URL(
      fileURLWithPath: preservedV3StorePath
    ).deletingLastPathComponent().standardizedFileURL
    let replacementStoreDirectory =
      preservedV3StoreURL.deletingLastPathComponent().standardizedFileURL

    // Legacy migration backups are local recovery evidence too. Preserve their relative location
    // when the path belongs to the relocated Application Support tree; unrelated absolute paths
    // remain untouched so the controller never guesses at a different recovery file.
    if let legacySafetyBackupPath,
      let relativePath = Self.relativePath(
        legacySafetyBackupPath,
        beneath: previousStoreDirectory.path
      )
    {
      self.legacySafetyBackupPath = replacementStoreDirectory
        .appendingPathComponent(relativePath)
        .path
    }

    preservedV3StorePath = preservedV3StoreURL.path
    localV4StorePath = localV4StoreURL.path
    cloudV4StorePath = cloudV4StoreURL.path
    updatedAt = date
  }

  private static func relativePath(
    _ path: String,
    beneath directoryPath: String
  ) -> String? {
    let normalisedDirectory = URL(fileURLWithPath: directoryPath).standardizedFileURL.path
    let normalisedPath = URL(fileURLWithPath: path).standardizedFileURL.path
    guard normalisedPath != normalisedDirectory else { return "" }
    let prefix = normalisedDirectory.hasSuffix("/")
      ? normalisedDirectory
      : normalisedDirectory + "/"
    guard normalisedPath.hasPrefix(prefix) else { return nil }
    return String(normalisedPath.dropFirst(prefix.count))
  }

  var hasSupportedContract: Bool {
    formatVersion == Self.currentFormatVersion && adoptionID == Self.adoptionID
  }

  mutating func transition(
    to state: SippedCloudAdoptionState,
    at date: Date = .now
  ) {
    self.state = state
    updatedAt = date
    if state != .paused {
      pauseReason = nil
      failureMessage = nil
    }
  }

  mutating func pause(
    reason: SippedCloudAdoptionPauseReason,
    message: String,
    at date: Date = .now
  ) {
    state = .paused
    pauseReason = reason
    failureMessage = message
    updatedAt = date
  }
}

nonisolated struct SippedCloudAdoptionLedgerStore: Sendable {
  private static let ledgerFilename = "icloud-adoption-v1.json"
  let directoryURL: URL

  init(directoryURL: URL? = nil) throws {
    self.directoryURL = try directoryURL ?? Self.defaultDirectoryURL()
  }

  var ledgerURL: URL {
    directoryURL.appendingPathComponent(Self.ledgerFilename)
  }

  func read() throws -> SippedCloudAdoptionLedger? {
    guard FileManager.default.fileExists(atPath: ledgerURL.path) else { return nil }
    let ledger = try Self.decoder().decode(
      SippedCloudAdoptionLedger.self,
      from: Data(contentsOf: ledgerURL)
    )
    guard ledger.hasSupportedContract else {
      throw SippedCloudAdoptionLedgerError.unsupportedContract
    }
    return ledger
  }

  func write(_ ledger: SippedCloudAdoptionLedger) throws {
    guard ledger.hasSupportedContract else {
      throw SippedCloudAdoptionLedgerError.unsupportedContract
    }
    try FileManager.default.createDirectory(
      at: directoryURL,
      withIntermediateDirectories: true
    )
    let data = try Self.encoder().encode(ledger)
    try data.write(to: ledgerURL, options: .atomic)

    // Verify the exact encoded document so a successful return always means the published
    // recovery record can be decoded and reproduced without a partial field write.
    guard let published = try read(), try Self.encoder().encode(published) == data else {
      throw SippedCloudAdoptionLedgerError.writeVerificationFailed
    }
  }

  static func defaultDirectoryURL() throws -> URL {
    guard let applicationSupport = FileManager.default.urls(
      for: .applicationSupportDirectory,
      in: .userDomainMask
    ).first else {
      throw SippedCloudAdoptionLedgerError.missingApplicationSupportDirectory
    }
    return applicationSupport
      .appendingPathComponent("Sipped", isDirectory: true)
      .appendingPathComponent("CloudAdoption", isDirectory: true)
  }

  private static func encoder() -> JSONEncoder {
    SippedCloudOperationalJSON.makeEncoder()
  }

  private static func decoder() -> JSONDecoder {
    SippedCloudOperationalJSON.makeDecoder()
  }
}

nonisolated enum SippedCloudAdoptionLedgerError: LocalizedError, Equatable {
  case missingApplicationSupportDirectory
  case unsupportedContract
  case writeVerificationFailed

  var errorDescription: String? {
    switch self {
    case .missingApplicationSupportDirectory:
      "Sipped could not find its local iCloud adoption folder."
    case .unsupportedContract:
      "The saved iCloud adoption recovery record uses an unsupported format."
    case .writeVerificationFailed:
      "Sipped could not verify its iCloud adoption recovery record."
    }
  }
}
