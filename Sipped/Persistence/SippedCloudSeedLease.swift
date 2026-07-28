import CloudKit
import Foundation

// One account-private coordination record is the documented exception to managed SwiftData. It
// contains no Sipped content or account identifier and exists solely because managed SwiftData
// cannot atomically guarantee that two devices do not both perform the one-time initial seed.
nonisolated struct SippedCloudSeedLease: Equatable, Sendable {
  enum State: String, Sendable {
    case seeding
    case seedWritten
    case verified
  }

  let operationID: UUID
  let sourceVerificationHash: String
  let state: State
  let createdAt: Date
  let updatedAt: Date
}

nonisolated enum SippedCloudSeedLeaseClaim: Equatable, Sendable {
  case claimed(SippedCloudSeedLease)
  case resumed(SippedCloudSeedLease)
  case heldByAnotherDevice(SippedCloudSeedLease)
}

nonisolated protocol SippedCloudSeedLeaseProviding: Sendable {
  func currentLease() async throws -> SippedCloudSeedLease?
  func claim(
    operationID: UUID,
    sourceVerificationHash: String,
    now: Date
  ) async throws -> SippedCloudSeedLeaseClaim
  func mark(
    operationID: UUID,
    state: SippedCloudSeedLease.State,
    now: Date
  ) async throws -> SippedCloudSeedLease
}

// This adapter never handles user records and never uses CKSyncEngine. All user data continues to
// be owned by the managed SwiftData private-database configuration.
nonisolated struct SippedCloudKitSeedLeaseStore: SippedCloudSeedLeaseProviding {
  private enum Field {
    static let operationID = "operationID"
    static let sourceVerificationHash = "sourceVerificationHash"
    static let state = "state"
    static let createdAt = "createdAt"
    static let updatedAt = "updatedAt"
  }

  private static let recordType = "SippedInitialSeedLeaseV1"
  private static let recordName = "sipped-initial-seed-v1"
  let containerIdentifier: String

  init(containerIdentifier: String = SippedCloudContainer.identifier) {
    self.containerIdentifier = containerIdentifier
  }

  func currentLease() async throws -> SippedCloudSeedLease? {
    do {
      return try Self.decode(try await database.record(for: Self.recordID))
    } catch let error as CKError where error.code == .unknownItem {
      return nil
    }
  }

  func claim(
    operationID: UUID,
    sourceVerificationHash: String,
    now: Date
  ) async throws -> SippedCloudSeedLeaseClaim {
    if let existing = try await currentLease() {
      return Self.classify(existing, operationID: operationID)
    }

    let record = CKRecord(recordType: Self.recordType, recordID: Self.recordID)
    record[Field.operationID] = operationID.uuidString as CKRecordValue
    record[Field.sourceVerificationHash] = sourceVerificationHash as CKRecordValue
    record[Field.state] = SippedCloudSeedLease.State.seeding.rawValue as CKRecordValue
    record[Field.createdAt] = now as CKRecordValue
    record[Field.updatedAt] = now as CKRecordValue

    do {
      let saved = try await database.save(record)
      let lease = try Self.decode(saved)
      return .claimed(lease)
    } catch let error as CKError where error.code == .serverRecordChanged {
      // Two devices can observe a missing record concurrently. A conditional create gives exactly
      // one winner; the loser re-fetches and must never proceed with its local upload.
      guard let winner = try await currentLease() else {
        throw SippedCloudSeedLeaseError.missingAfterCreateConflict
      }
      return Self.classify(winner, operationID: operationID)
    }
  }

  func mark(
    operationID: UUID,
    state: SippedCloudSeedLease.State,
    now: Date
  ) async throws -> SippedCloudSeedLease {
    let record: CKRecord
    do {
      record = try await database.record(for: Self.recordID)
    } catch let error as CKError where error.code == .unknownItem {
      throw SippedCloudSeedLeaseError.missingLease
    }
    let current = try Self.decode(record)
    guard current.operationID == operationID else {
      throw SippedCloudSeedLeaseError.leaseOwnedByAnotherDevice
    }
    guard Self.canTransition(from: current.state, to: state) else {
      throw SippedCloudSeedLeaseError.invalidStateTransition(
        from: current.state,
        to: state
      )
    }

    record[Field.state] = state.rawValue as CKRecordValue
    record[Field.updatedAt] = now as CKRecordValue
    do {
      return try Self.decode(try await database.save(record))
    } catch let error as CKError where error.code == .serverRecordChanged {
      guard let winner = try await currentLease() else {
        throw SippedCloudSeedLeaseError.missingAfterUpdateConflict
      }
      guard winner.operationID == operationID else {
        throw SippedCloudSeedLeaseError.leaseOwnedByAnotherDevice
      }
      // A retry can race the previous successful callback. Treat an already-advanced lease as
      // idempotent, but never move a verified lease backwards.
      guard Self.canTransition(from: state, to: winner.state) else {
        throw SippedCloudSeedLeaseError.invalidStateTransition(
          from: state,
          to: winner.state
        )
      }
      return winner
    }
  }

  private var database: CKDatabase {
    CKContainer(identifier: containerIdentifier).privateCloudDatabase
  }

  private static var recordID: CKRecord.ID {
    CKRecord.ID(recordName: recordName)
  }

  private static func classify(
    _ lease: SippedCloudSeedLease,
    operationID: UUID
  ) -> SippedCloudSeedLeaseClaim {
    lease.operationID == operationID
      ? .resumed(lease)
      : .heldByAnotherDevice(lease)
  }

  private static func decode(_ record: CKRecord) throws -> SippedCloudSeedLease {
    guard
      let operationRaw = record[Field.operationID] as? String,
      let operationID = UUID(uuidString: operationRaw),
      let sourceVerificationHash = record[Field.sourceVerificationHash] as? String,
      let stateRaw = record[Field.state] as? String,
      let state = SippedCloudSeedLease.State(rawValue: stateRaw),
      let createdAt = record[Field.createdAt] as? Date,
      let updatedAt = record[Field.updatedAt] as? Date,
      !sourceVerificationHash.isEmpty
    else {
      throw SippedCloudSeedLeaseError.invalidRemoteLease
    }
    return SippedCloudSeedLease(
      operationID: operationID,
      sourceVerificationHash: sourceVerificationHash,
      state: state,
      createdAt: createdAt,
      updatedAt: updatedAt
    )
  }

  private static func canTransition(
    from current: SippedCloudSeedLease.State,
    to proposed: SippedCloudSeedLease.State
  ) -> Bool {
    let rank: [SippedCloudSeedLease.State: Int] = [
      .seeding: 0,
      .seedWritten: 1,
      .verified: 2,
    ]
    return (rank[proposed] ?? -1) >= (rank[current] ?? Int.max)
  }
}

nonisolated enum SippedCloudSeedLeaseError: LocalizedError, Equatable {
  case invalidRemoteLease
  case missingLease
  case missingAfterCreateConflict
  case missingAfterUpdateConflict
  case leaseOwnedByAnotherDevice
  case invalidStateTransition(
    from: SippedCloudSeedLease.State,
    to: SippedCloudSeedLease.State
  )

  var errorDescription: String? {
    switch self {
    case .invalidRemoteLease:
      "The private iCloud seed marker is incomplete or uses an unsupported format."
    case .missingLease:
      "The private iCloud seed marker is no longer available."
    case .missingAfterCreateConflict:
      "Another device claimed the initial iCloud upload, but its marker could not be read."
    case .missingAfterUpdateConflict:
      "The initial iCloud upload marker changed before it could be verified."
    case .leaseOwnedByAnotherDevice:
      "Another device owns the initial iCloud upload."
    case .invalidStateTransition(let current, let proposed):
      "The iCloud seed marker cannot move from \(current.rawValue) to \(proposed.rawValue)."
    }
  }
}
