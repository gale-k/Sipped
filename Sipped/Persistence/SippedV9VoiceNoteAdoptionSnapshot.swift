import Foundation
import SwiftData

// Voice notes cross the local-to-CloudKit adoption boundary as values, never managed objects. The
// tombstone and mutation fields are included so delayed assets cannot be mistaken for newer audio.
nonisolated struct SippedV9VoiceNoteAdoptionSnapshot: Codable, Equatable, Sendable {
  struct Row: Codable, Equatable, Sendable {
    let syncID: UUID
    let ownerCanSyncID: UUID
    let audioData: Data?
    let durationMilliseconds: Int64
    let revision: UUID
    let mutationRevision: Int64
    let isRemoved: Bool
    let createdAt: Date
    let updatedAt: Date
  }

  let rows: [Row]

  @MainActor
  static func capture(from container: ModelContainer) throws -> Self? {
    guard container.schema.entitiesByName["VoiceNoteAttachment"] != nil else { return nil }
    guard !container.mainContext.hasChanges else {
      throw SippedV9VoiceNoteAdoptionError.sourceHasPendingChanges
    }
    return try capture(from: ModelContext(container))
  }

  // The caller owns this context on its executor; no managed objects cross actors.
  static func capture(from context: ModelContext) throws -> Self? {
    let entities = context.container.schema.entitiesByName
    guard entities["VoiceNoteAttachment"] != nil else { return nil }
    let rows = try context.fetch(FetchDescriptor<CanVoiceNoteAttachment>())
      .map(row(for:)).sorted(by: precedes)
    return rows.isEmpty ? nil : Self(rows: rows)
  }

  @MainActor
  func preflight(in destination: ModelContainer, incomingCanIDs: Set<UUID> = []) throws -> Int {
    guard destination.schema.entitiesByName["VoiceNoteAttachment"] != nil else {
      throw SippedV9VoiceNoteAdoptionError.unsupportedDestination
    }
    let context = ModelContext(destination)
    let canIDs = Set(try context.fetch(FetchDescriptor<Can>()).map(\.syncID))
      .union(incomingCanIDs)
    guard rows.allSatisfy({ canIDs.contains($0.ownerCanSyncID) }) else {
      throw SippedV9VoiceNoteAdoptionError.missingOwner
    }
    guard Set(rows.map(\.syncID)).count == rows.count,
          Set(rows.map(\.ownerCanSyncID)).count == rows.count,
          rows.allSatisfy({ $0.syncID == CanVoiceNotePolicy.stableIdentity(canSyncID: $0.ownerCanSyncID) })
    else {
      throw SippedV9VoiceNoteAdoptionError.invalidIdentity
    }
    let expected = Dictionary(uniqueKeysWithValues: rows.map { ($0.syncID, $0) })
    var matching = 0
    for stored in try context.fetch(FetchDescriptor<CanVoiceNoteAttachment>()) {
      guard let expectedRow = expected[stored.syncID] else { continue }
      guard expectedRow == Self.row(for: stored) else {
        throw SippedV9VoiceNoteAdoptionError.conflictingDestinationRecord
      }
      matching += 1
    }
    return matching
  }

  @MainActor
  func copy(to destination: ModelContainer) throws {
    _ = try preflight(in: destination)
    let context = ModelContext(destination)
    let existing = Set(try context.fetch(FetchDescriptor<CanVoiceNoteAttachment>()).map(\.syncID))
    for row in rows where !existing.contains(row.syncID) {
      context.insert(CanVoiceNoteAttachment(
        syncID: row.syncID,
        ownerCanSyncID: row.ownerCanSyncID,
        audioData: row.audioData,
        durationMilliseconds: row.durationMilliseconds,
        revision: row.revision,
        mutationRevision: row.mutationRevision,
        isRemoved: row.isRemoved,
        createdAt: row.createdAt,
        updatedAt: row.updatedAt
      ))
    }
    try context.saveWithRollback()
    let stored = Dictionary(uniqueKeysWithValues:
      try context.fetch(FetchDescriptor<CanVoiceNoteAttachment>()).map {
        ($0.syncID, Self.row(for: $0))
      })
    guard rows.allSatisfy({ stored[$0.syncID] == $0 }) else {
      throw SippedV9VoiceNoteAdoptionError.verificationMismatch
    }
  }

  private static func row(for note: CanVoiceNoteAttachment) -> Row {
    Row(
      syncID: note.syncID,
      ownerCanSyncID: note.ownerCanSyncID,
      audioData: note.audioData.map { Data($0) },
      durationMilliseconds: note.durationMilliseconds,
      revision: note.revision,
      mutationRevision: note.mutationRevision,
      isRemoved: note.isRemoved,
      createdAt: note.createdAt,
      updatedAt: note.updatedAt
    )
  }

  private static func precedes(_ lhs: Row, _ rhs: Row) -> Bool {
    lhs.ownerCanSyncID.uuidString < rhs.ownerCanSyncID.uuidString
  }
}

nonisolated enum SippedV9VoiceNoteAdoptionError: LocalizedError, Equatable {
  case sourceHasPendingChanges
  case unsupportedDestination
  case missingOwner
  case invalidIdentity
  case conflictingDestinationRecord
  case verificationMismatch

  var errorDescription: String? {
    switch self {
    case .sourceHasPendingChanges: "Voice-note adoption requires a committed source store."
    case .unsupportedDestination: "The destination store does not support voice notes."
    case .missingOwner: "A voice note has no matching physical drink."
    case .invalidIdentity: "A voice note does not use its stable one-per-drink identity."
    case .conflictingDestinationRecord: "A voice-note sync identity already contains different data."
    case .verificationMismatch: "The copied voice notes could not be verified."
    }
  }
}
