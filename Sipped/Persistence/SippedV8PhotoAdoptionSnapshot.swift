import Foundation
import SwiftData

// Photo attachments extend the established V4 adoption boundary without moving managed models
// between containers. The value rows keep every external byte and mutation field verifiable.
nonisolated struct SippedV8PhotoAdoptionSnapshot: Codable, Equatable, Sendable {
  struct Row: Codable, Equatable, Sendable {
    let syncID: UUID
    let ownerCanSyncID: UUID
    let photoData: Data
    let revision: UUID
    let order: Int
    let isPrimary: Bool
    let createdAt: Date
    let updatedAt: Date
    let mutationRevision: Int64
  }

  let rows: [Row]

  @MainActor
  static func capture(from container: ModelContainer) throws -> Self? {
    guard container.schema.entitiesByName["PhotoAttachment"] != nil else { return nil }
    guard !container.mainContext.hasChanges else {
      throw SippedV8PhotoAdoptionError.sourceHasPendingChanges
    }
    return try capture(from: ModelContext(container))
  }

  // The caller owns this context on its executor; no managed objects cross actors.
  static func capture(from context: ModelContext) throws -> Self? {
    let entities = context.container.schema.entitiesByName
    guard entities["PhotoAttachment"] != nil else { return nil }
    let rows = try context.fetch(FetchDescriptor<CanPhotoAttachment>()).map(row(for:)).sorted(by: precedes)
    return rows.isEmpty ? nil : Self(rows: rows)
  }

  @MainActor
  func preflight(
    in destination: ModelContainer,
    incomingCanIDs: Set<UUID> = []
  ) throws -> Int {
    guard destination.schema.entitiesByName["PhotoAttachment"] != nil else {
      throw SippedV8PhotoAdoptionError.unsupportedDestination
    }
    let context = ModelContext(destination)
    let cans = try context.fetch(FetchDescriptor<Can>())
    let canIDs = Set(cans.map(\.syncID)).union(incomingCanIDs)
    guard rows.allSatisfy({ canIDs.contains($0.ownerCanSyncID) }) else {
      throw SippedV8PhotoAdoptionError.missingOwner
    }
    let expected = Dictionary(uniqueKeysWithValues: rows.map { ($0.syncID, $0) })
    var matching = 0
    for stored in try context.fetch(FetchDescriptor<CanPhotoAttachment>()) {
      // Reviewed local data can be copied into a cloud store that already contains unrelated
      // galleries. Only a shared sync identity is a conflict; unrelated cloud rows are preserved.
      guard let expectedRow = expected[stored.syncID] else { continue }
      guard expectedRow == Self.row(for: stored) else {
        throw SippedV8PhotoAdoptionError.conflictingDestinationRecord
      }
      matching += 1
    }
    return matching
  }

  @MainActor
  func copy(to destination: ModelContainer) throws {
    _ = try preflight(in: destination)
    let context = ModelContext(destination)
    let existing = Set(try context.fetch(FetchDescriptor<CanPhotoAttachment>()).map(\.syncID))
    for row in rows where !existing.contains(row.syncID) {
      context.insert(CanPhotoAttachment(
        syncID: row.syncID,
        ownerCanSyncID: row.ownerCanSyncID,
        photoData: row.photoData,
        revision: row.revision,
        order: row.order,
        isPrimary: row.isPrimary,
        createdAt: row.createdAt,
        updatedAt: row.updatedAt,
        mutationRevision: row.mutationRevision
      ))
    }
    try context.saveWithRollback()
    let storedRows = try context.fetch(FetchDescriptor<CanPhotoAttachment>())
    let storedByID = Dictionary(uniqueKeysWithValues: storedRows.map {
      ($0.syncID, Self.row(for: $0))
    })
    // Verify the copied subset exactly while allowing pre-existing cloud-only attachments.
    guard rows.allSatisfy({ storedByID[$0.syncID] == $0 }) else {
      throw SippedV8PhotoAdoptionError.verificationMismatch
    }
  }

  private static func row(for photo: CanPhotoAttachment) -> Row {
    Row(
      syncID: photo.syncID,
      ownerCanSyncID: photo.ownerCanSyncID,
      photoData: Data(photo.photoData),
      revision: photo.revision,
      order: photo.order,
      isPrimary: photo.isPrimary,
      createdAt: photo.createdAt,
      updatedAt: photo.updatedAt,
      mutationRevision: photo.mutationRevision
    )
  }

  private static func precedes(_ lhs: Row, _ rhs: Row) -> Bool {
    if lhs.ownerCanSyncID != rhs.ownerCanSyncID {
      return lhs.ownerCanSyncID.uuidString < rhs.ownerCanSyncID.uuidString
    }
    if lhs.order != rhs.order { return lhs.order < rhs.order }
    return lhs.syncID.uuidString < rhs.syncID.uuidString
  }
}

nonisolated enum SippedV8PhotoAdoptionError: LocalizedError, Equatable {
  case sourceHasPendingChanges
  case unsupportedDestination
  case missingOwner
  case conflictingDestinationRecord
  case verificationMismatch

  var errorDescription: String? {
    switch self {
    case .sourceHasPendingChanges: "Photo adoption requires a committed source store."
    case .unsupportedDestination: "The destination store does not support photo galleries."
    case .missingOwner: "A photo attachment has no matching physical drink."
    case .conflictingDestinationRecord: "A photo sync identity already contains different data."
    case .verificationMismatch: "The copied photo gallery could not be verified."
    }
  }
}
