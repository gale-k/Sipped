import CryptoKit
import Foundation
import SwiftData

extension SippedSchemaV9 {
  // One stable row per Can keeps replacement and removal ordered by mutation metadata. A removed
  // row remains as a tombstone so a delayed older CloudKit asset cannot resurrect deleted audio.
  @Model
  final class VoiceNoteAttachment {
    private(set) var syncID: UUID = UUID()
    var ownerCanSyncID: UUID = UUID()
    @Attribute(.externalStorage) var audioData: Data? = nil
    var durationMilliseconds: Int64 = 0
    var revision: UUID = UUID()
    var mutationRevision: Int64 = 0
    var isRemoved: Bool = false
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    init(
      syncID: UUID,
      ownerCanSyncID: UUID,
      audioData: Data?,
      durationMilliseconds: Int64,
      revision: UUID = UUID(),
      mutationRevision: Int64 = 0,
      isRemoved: Bool = false,
      createdAt: Date = .now,
      updatedAt: Date = .now
    ) {
      self.syncID = syncID
      self.ownerCanSyncID = ownerCanSyncID
      self.audioData = audioData
      self.durationMilliseconds = durationMilliseconds
      self.revision = revision
      self.mutationRevision = mutationRevision
      self.isRemoved = isRemoved
      self.createdAt = createdAt
      self.updatedAt = updatedAt
    }
  }
}

typealias CanVoiceNoteAttachment = SippedSchemaV9.VoiceNoteAttachment

nonisolated struct CanVoiceNoteValue: Equatable, Sendable {
  let revision: UUID
  let mutationRevision: Int64
  let data: Data?
  let durationMilliseconds: Int64
  let isRemoved: Bool

  var playableData: Data? { isRemoved ? nil : data }
  var duration: TimeInterval { TimeInterval(durationMilliseconds) / 1_000 }
}

nonisolated enum CanVoiceNotePolicy {
  static let maximumDuration: TimeInterval = 5 * 60
  static let maximumEncodedByteCount = 8 * 1_024 * 1_024
  static let fileExtension = "m4a"

  static func validated(data: Data, duration: TimeInterval) throws -> (Data, Int64) {
    guard !data.isEmpty, duration > 0 else { throw CanVoiceNoteError.emptyRecording }
    guard duration <= maximumDuration + 0.25 else { throw CanVoiceNoteError.tooLong }
    guard data.count <= maximumEncodedByteCount else { throw CanVoiceNoteError.tooLarge }
    // Recorder output and imported backup assets must be MPEG-4 audio containers. Checking the
    // standard box marker rejects empty/arbitrary bytes before they can reach AVAudioPlayer.
    guard data.count >= 12, data.subdata(in: 4..<8) == Data("ftyp".utf8) else {
      throw CanVoiceNoteError.corruptRecording
    }
    return (Data(data), Int64((duration * 1_000).rounded()))
  }

  static func stableIdentity(canSyncID: UUID) -> UUID {
    let digest = SHA256.hash(
      data: Data("gale-k.sipped.voice-note.v1|\(canSyncID.uuidString.lowercased())".utf8)
    )
    var bytes = Array(digest.prefix(16))
    bytes[6] = (bytes[6] & 0x0F) | 0x50
    bytes[8] = (bytes[8] & 0x3F) | 0x80
    return UUID(uuid: (
      bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
      bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
    ))
  }
}

nonisolated enum CanVoiceNoteError: LocalizedError, Equatable {
  case emptyRecording
  case tooLong
  case tooLarge
  case corruptRecording

  var errorDescription: String? {
    switch self {
    case .emptyRecording: "The voice note did not contain any playable audio."
    case .tooLong: "Voice notes can be up to five minutes long."
    case .tooLarge: "The encoded voice note is too large to store safely."
    case .corruptRecording: "The voice note could not be played."
    }
  }
}

@MainActor
enum CanVoiceNoteStore {
  static func value(for canSyncID: UUID, in context: ModelContext) throws -> CanVoiceNoteValue? {
    guard context.container.schema.entitiesByName["VoiceNoteAttachment"] != nil else { return nil }
    let descriptor = FetchDescriptor<CanVoiceNoteAttachment>(
      predicate: #Predicate<CanVoiceNoteAttachment> { $0.ownerCanSyncID == canSyncID }
    )
    return try context.fetch(descriptor).max(by: precedes).map(value(for:))
  }

  static func replace(
    for canSyncID: UUID,
    with value: CanVoiceNoteValue,
    in context: ModelContext
  ) throws {
    let descriptor = FetchDescriptor<CanVoiceNoteAttachment>(
      predicate: #Predicate<CanVoiceNoteAttachment> { $0.ownerCanSyncID == canSyncID }
    )
    let rows = try context.fetch(descriptor)
    let latest = rows.max(by: precedes)
    let identity = CanVoiceNotePolicy.stableIdentity(canSyncID: canSyncID)
    let row = rows.first(where: { $0.syncID == identity }) ?? CanVoiceNoteAttachment(
      syncID: identity,
      ownerCanSyncID: canSyncID,
      audioData: value.data,
      durationMilliseconds: value.durationMilliseconds,
      revision: value.revision,
      mutationRevision: value.mutationRevision,
      isRemoved: value.isRemoved
    )
    let resolved: CanVoiceNoteValue
    if let latest, Self.value(for: latest) != value,
       value.mutationRevision <= latest.mutationRevision {
      // A person explicitly chose this staged value over a newer local/CloudKit value. Rebase the
      // mutation clock so a delayed duplicate cannot later make that older value visible again.
      resolved = CanVoiceNoteValue(
        revision: UUID(),
        mutationRevision: latest.mutationRevision + 1,
        data: value.data,
        durationMilliseconds: value.durationMilliseconds,
        isRemoved: value.isRemoved
      )
    } else {
      resolved = value
    }
    // Even a malformed duplicate imported with a random ID converges back to the one deterministic
    // row after the chosen value has been rebased against every currently visible mutation.
    for duplicate in rows where duplicate !== row { context.delete(duplicate) }
    if row.modelContext == nil { context.insert(row) }
    row.audioData = resolved.isRemoved ? nil : resolved.data
    row.durationMilliseconds = resolved.isRemoved ? 0 : resolved.durationMilliseconds
    row.revision = resolved.revision
    row.mutationRevision = resolved.mutationRevision
    row.isRemoved = resolved.isRemoved
    row.updatedAt = .now
  }

  static func stagedReplacement(
    data: Data,
    duration: TimeInterval,
    replacing current: CanVoiceNoteValue?
  ) throws -> CanVoiceNoteValue {
    let validated = try CanVoiceNotePolicy.validated(data: data, duration: duration)
    if current?.playableData == validated.0,
       current?.durationMilliseconds == validated.1 { return current! }
    return CanVoiceNoteValue(
      revision: UUID(),
      mutationRevision: (current?.mutationRevision ?? -1) + 1,
      data: validated.0,
      durationMilliseconds: validated.1,
      isRemoved: false
    )
  }

  static func stagedRemoval(replacing current: CanVoiceNoteValue?) -> CanVoiceNoteValue? {
    guard let current, current.playableData != nil else { return current }
    return CanVoiceNoteValue(
      revision: UUID(),
      mutationRevision: current.mutationRevision + 1,
      data: nil,
      durationMilliseconds: 0,
      isRemoved: true
    )
  }

  static func removeRows(for canSyncID: UUID, in context: ModelContext) throws {
    guard context.container.schema.entitiesByName["VoiceNoteAttachment"] != nil else { return }
    let descriptor = FetchDescriptor<CanVoiceNoteAttachment>(
      predicate: #Predicate<CanVoiceNoteAttachment> { $0.ownerCanSyncID == canSyncID }
    )
    for row in try context.fetch(descriptor) { context.delete(row) }
  }

  private static func value(for row: CanVoiceNoteAttachment) -> CanVoiceNoteValue {
    CanVoiceNoteValue(
      revision: row.revision,
      mutationRevision: row.mutationRevision,
      data: row.audioData.map { Data($0) },
      durationMilliseconds: row.durationMilliseconds,
      isRemoved: row.isRemoved
    )
  }

  private static func precedes(_ lhs: CanVoiceNoteAttachment, _ rhs: CanVoiceNoteAttachment) -> Bool {
    if lhs.mutationRevision != rhs.mutationRevision {
      return lhs.mutationRevision < rhs.mutationRevision
    }
    if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt < rhs.updatedAt }
    return lhs.revision.uuidString < rhs.revision.uuidString
  }
}
