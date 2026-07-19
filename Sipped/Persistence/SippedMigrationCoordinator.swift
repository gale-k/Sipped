import CryptoKit
import Foundation
import SwiftData

// Launch receives a container only after both SwiftData and the independent evidence ledger agree
// that the store is complete. The backup URL remains available for recovery and Settings.
nonisolated struct SippedMigrationResult: Sendable {
  let container: ModelContainer
  let safetyBackupURL: URL
  let didCompleteMigration: Bool
}

// This error is deliberately richer than a string so the recovery screen can offer the verified
// archive without ever mounting RootView over an unverified store.
nonisolated struct SippedMigrationLaunchError: LocalizedError {
  let underlyingDescription: String
  let safetyBackupURL: URL?

  var errorDescription: String? { underlyingDescription }
}

@MainActor
struct SippedMigrationCoordinator {
  private let storeURL: URL?
  private let recoveryDirectoryURL: URL?
  private let migrationDirectoryURL: URL?
  private let userDefaults: UserDefaults

  // Explicit URLs keep destructive/interrupted migration tests isolated from the user's store.
  init(
    storeURL: URL? = nil,
    recoveryDirectoryURL: URL? = nil,
    migrationDirectoryURL: URL? = nil,
    userDefaults: UserDefaults = .standard
  ) {
    self.storeURL = storeURL
    self.recoveryDirectoryURL = recoveryDirectoryURL
    self.migrationDirectoryURL = migrationDirectoryURL
    self.userDefaults = userDefaults
  }

  func prepareContainer() async throws -> SippedMigrationResult {
    do {
      let recoveryDirectory = try recoveryDirectoryURL
        ?? V1SafetyBackupCoordinator.defaultRecoveryDirectoryURL()
      let ledgerStore = try SippedMigrationLedgerStore(
        directoryURL: migrationDirectoryURL
      )
      var ledger = try ledgerStore.read()
      var createdLedgerThisLaunch = false

      if ledger == nil {
        // Returning from this helper releases every V1 container reference before V2 opens. No
        // SwiftData model instance crosses the schema boundary.
        let evidence = try await prepareLegacyEvidence(
          recoveryDirectory: recoveryDirectory
        )
        ledger = SippedMigrationLedger(
          preparedAt: .now,
          safetyBackupFilename: evidence.backup.manifest.backupFilename,
          safetyBackupSHA256: evidence.backup.manifest.sha256,
          before: evidence.before,
          preservedDefaultsBefore: try SippedDefaultsSnapshot.capture(
            SippedDefaultsSnapshot.preservedKeys,
            from: userDefaults
          ),
          notificationHistoryBefore: try SippedDefaultsSnapshot.capture(
            SippedDefaultsSnapshot.notificationHistoryKeys,
            from: userDefaults
          )
        )
        try ledgerStore.write(ledger!)
        createdLedgerThisLaunch = true
        await Task.yield()
      }

      guard var ledger else {
        throw SippedMigrationVerificationError.unsupportedLedger
      }
      let backupURL = recoveryDirectory.appendingPathComponent(
        ledger.safetyBackupFilename
      )
      try Self.verifySafetyBackup(
        at: backupURL,
        expectedSHA256: ledger.safetyBackupSHA256
      )

      if ledger.state == .verified {
        // Historical before/after hashes must not be rechecked after completion because ordinary
        // user edits legitimately change the current store on later launches.
        let container = try await makeCurrentContainer()
        return SippedMigrationResult(
          container: container,
          safetyBackupURL: backupURL,
          didCompleteMigration: false
        )
      }

      ledger.state = .migrating
      ledger.attemptCount += 1
      ledger.migrationStartedAt = ledger.migrationStartedAt ?? .now
      try ledgerStore.write(ledger)
      try Task.checkCancellation()

      // SwiftData migrations are transactional. If a previous launch stopped here, opening the current schema
      // either resumes the source migration or opens the already-committed destination store.
      let container = try await makeCurrentContainer()
      try Task.checkCancellation()

      let after = try SippedMigrationIdentitySnapshot.makeAfterMigration(from: container)
      guard ledger.before == after else {
        throw SippedMigrationVerificationError.beforeAndAfterMismatch
      }
      try SippedMigrationIdentitySnapshot.validateBrandMetadata(in: container)

      let preservedDefaultsAfter = try SippedDefaultsSnapshot.capture(
        SippedDefaultsSnapshot.preservedKeys,
        from: userDefaults
      )
      guard ledger.preservedDefaultsBefore == preservedDefaultsAfter else {
        throw SippedMigrationVerificationError.preservedDefaultsChanged
      }

      // Side-state migrations run only after the complete store has been verified and must remain
      // idempotent because a process can stop before the final ledger write.
      AchievementNotificationHistory.migrateLegacyDocumentIfNeeded(defaults: userDefaults)

      ledger.after = after
      ledger.preservedDefaultsAfter = preservedDefaultsAfter
      ledger.notificationHistoryAfter = try SippedDefaultsSnapshot.capture(
        SippedDefaultsSnapshot.notificationHistoryKeys,
        from: userDefaults
      )
      ledger.state = .verified
      ledger.verifiedAt = .now
      try ledgerStore.write(ledger)

      return SippedMigrationResult(
        container: container,
        safetyBackupURL: backupURL,
        didCompleteMigration: createdLedgerThisLaunch || ledger.attemptCount > 0
      )
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      // Best-effort lookup exposes only a manifest/hash-verified archive, never an arbitrary ZIP.
      let backupURL = try? latestVerifiedBackupURL()
      throw SippedMigrationLaunchError(
        underlyingDescription: error.localizedDescription,
        safetyBackupURL: backupURL
      )
    }
  }

  private func prepareLegacyEvidence(
    recoveryDirectory: URL
  ) async throws -> (
    backup: V1SafetyBackupResult,
    before: SippedMigrationIdentitySnapshot
  ) {
    let sourceStoreURL = storeURL
    let container = try await Task.detached(priority: .userInitiated) {
      if let sourceStoreURL {
        return try SippedStoreConfiguration.makeV1Container(at: sourceStoreURL)
      }
      return try SippedStoreConfiguration.makeV1Container()
    }.value
    try Task.checkCancellation()

    // Force-refresh is essential: #35's fast launch path may reuse an older but valid snapshot,
    // whereas migration needs evidence of the exact store about to move to V2.
    let backup = try await V1SafetyBackupCoordinator(
      recoveryDirectoryURL: recoveryDirectory
    ).ensureVerifiedBackup(for: container, forceRefresh: true)
    let backupURL = backup.backupURL
    let before = try await Task.detached(priority: .utility) {
      try SippedMigrationIdentitySnapshot.makeBeforeMigration(
        fromSafetyBackupAt: backupURL
      )
    }.value
    return (backup, before)
  }

  private func makeCurrentContainer() async throws -> ModelContainer {
    let destinationStoreURL = storeURL
    return try await Task.detached(priority: .userInitiated) {
      if let destinationStoreURL {
        return try SippedStoreConfiguration.makeCurrentContainer(at: destinationStoreURL)
      }
      return try SippedStoreConfiguration.makeCurrentContainer()
    }.value
  }

  private func latestVerifiedBackupURL() throws -> URL? {
    let directory = try recoveryDirectoryURL
      ?? V1SafetyBackupCoordinator.defaultRecoveryDirectoryURL()
    return try V1SafetyBackupCoordinator.verifiedExistingBackup(in: directory)?.backupURL
  }

  nonisolated private static func verifySafetyBackup(
    at url: URL,
    expectedSHA256: String
  ) throws {
    guard FileManager.default.fileExists(atPath: url.path) else {
      throw SippedMigrationVerificationError.safetyBackupUnavailable
    }
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var hasher = SHA256()
    while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
      // Streaming avoids retaining a second image-heavy archive merely to verify resume safety.
      hasher.update(data: chunk)
    }
    let actual = hasher.finalize().map { String(format: "%02x", $0) }.joined()
    guard actual == expectedSHA256 else {
      throw SippedMigrationVerificationError.safetyBackupHashMismatch
    }
  }
}
