import AVFoundation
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
  // Recorder timers and AAC packet padding can differ slightly from the decoded frame duration.
  static let durationTolerance: TimeInterval = 0.25

  // Only this policy can create a prepared recording. The editor can stage it on MainActor
  // without decoding the same file again or exposing an unchecked bytes/duration shortcut.
  struct PreparedRecording: Sendable {
    let data: Data
    let durationMilliseconds: Int64
    fileprivate init(data: Data, durationMilliseconds: Int64) {
      self.data = data
      self.durationMilliseconds = durationMilliseconds
    }
  }

  static func prepareRecording(at url: URL) async throws -> PreparedRecording {
    // Read and decode on a worker; propagate cancellation so a dismissed editor cannot publish
    // late audio. The caller owns the recorder file until this worker has finished reading it.
    let worker = Task.detached(priority: .userInitiated) {
      let data = try Data(contentsOf: url)
      try validateEncodedData(data)
      try Task.checkCancellation()
      // Recorder timer updates can lag during automatic completion. The closed media, rather
      // than the last UI timer tick, determines a newly recorded note's saved duration.
      let duration = try decodedDuration(data: data)
      guard duration <= maximumDuration + durationTolerance else { throw CanVoiceNoteError.tooLong }
      return PreparedRecording(data: data,
        durationMilliseconds: try storedDurationMilliseconds(duration))
    }
    return try await withTaskCancellationHandler {
      let recording = try await worker.value
      try Task.checkCancellation()
      return recording
    } onCancel: { worker.cancel() }
  }

  static func validated(data: Data, duration: TimeInterval) throws -> (Data, Int64) {
    guard duration.isFinite else { throw CanVoiceNoteError.corruptRecording }
    guard duration > 0 else { throw CanVoiceNoteError.emptyRecording }
    guard duration <= maximumDuration + durationTolerance else { throw CanVoiceNoteError.tooLong }
    try validateEncodedData(data)
    try Task.checkCancellation()
    let actualDuration = try decodedDuration(data: data)
    guard actualDuration <= maximumDuration + durationTolerance else { throw CanVoiceNoteError.tooLong }
    guard abs(actualDuration - duration) <= durationTolerance else {
      throw CanVoiceNoteError.corruptRecording
    }
    // Keep compatible recorder metadata within the tolerance so old valid backups remain exact
    // imports. Clamp a timer's tiny limit overrun to the five-minute portable backup boundary.
    return (Data(data), try storedDurationMilliseconds(duration))
  }

  private static func storedDurationMilliseconds(_ duration: TimeInterval) throws -> Int64 {
    // Active backup notes require a positive millisecond duration. Reject sub-millisecond values
    // that round to zero rather than staging audio that cannot later round-trip through a backup.
    let milliseconds = Int64((min(duration, maximumDuration) * 1_000).rounded())
    guard milliseconds > 0 else { throw CanVoiceNoteError.emptyRecording }
    return milliseconds
  }

  private static func validateEncodedData(_ data: Data) throws {
    guard !data.isEmpty else { throw CanVoiceNoteError.emptyRecording }
    guard data.count <= maximumEncodedByteCount else { throw CanVoiceNoteError.tooLarge }
    // The marker is only a cheap format preflight. A header alone proves nothing about audio.
    guard data.count >= 12, data.subdata(in: 4..<8) == Data("ftyp".utf8) else {
      throw CanVoiceNoteError.corruptRecording
    }
  }

  private static func decodedDuration(data: Data) throws -> TimeInterval {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-voice-validation-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                              attributes: [.posixPermissions: 0o700])
      let url = directory.appendingPathComponent("audio.m4a")
      try data.write(to: url, options: .atomic)
      let file = try AVAudioFile(forReading: url)
      let format = file.processingFormat
      guard file.fileFormat.streamDescription.pointee.mFormatID == kAudioFormatMPEG4AAC,
            format.sampleRate.isFinite, format.sampleRate > 0,
            format.channelCount > 0, format.channelCount <= 2,
            file.length > 0,
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_096) else {
        throw CanVoiceNoteError.corruptRecording
      }
      let maximumFrames = (maximumDuration + durationTolerance) * format.sampleRate
      guard Double(file.length) <= maximumFrames else { throw CanVoiceNoteError.tooLong }
      var decodedFrames: Int64 = 0
      // Decode the entire stream in bounded buffers: opening a player or decoding just its first
      // packet can miss truncation or corrupt packets later in a recording. Never play the audio.
      while decodedFrames < file.length {
        try Task.checkCancellation()
        // AVAudioFile can throw a nil-error wrapper when read after its final frame. Request only
        // the remaining frames and treat an early zero-frame read as truncation instead of EOF.
        let remaining = AVAudioFrameCount(min(Int64(buffer.frameCapacity), file.length - decodedFrames))
        try file.read(into: buffer, frameCount: remaining)
        guard buffer.frameLength > 0 else { throw CanVoiceNoteError.corruptRecording }
        decodedFrames += Int64(buffer.frameLength)
        guard Double(decodedFrames) <= maximumFrames else { throw CanVoiceNoteError.tooLong }
      }
      guard decodedFrames > 0, decodedFrames == file.length else {
        throw CanVoiceNoteError.corruptRecording
      }
      return Double(decodedFrames) / format.sampleRate
    } catch let error as CanVoiceNoteError {
      throw error
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      throw CanVoiceNoteError.corruptRecording
    }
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
    return stagedReplacement(
      CanVoiceNotePolicy.PreparedRecording(data: validated.0, durationMilliseconds: validated.1),
      replacing: current
    )
  }

  static func stagedReplacement(
    _ recording: CanVoiceNotePolicy.PreparedRecording,
    replacing current: CanVoiceNoteValue?
  ) -> CanVoiceNoteValue {
    // Prepared audio has already passed the background decoder; only mutation metadata is staged.
    if current?.playableData == recording.data,
       current?.durationMilliseconds == recording.durationMilliseconds { return current! }
    return CanVoiceNoteValue(
      revision: UUID(),
      mutationRevision: (current?.mutationRevision ?? -1) + 1,
      data: recording.data,
      durationMilliseconds: recording.durationMilliseconds,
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
