import CryptoKit
import Foundation
import SwiftData

extension SippedSchemaV8 {
  // Each image is an independent CloudKit record. Scalar ownership avoids making the frozen Can
  // model mutable again, while the mirrored Can.photoData remains the fast legacy primary cache.
  @Model
  final class PhotoAttachment {
    private(set) var syncID: UUID = UUID()
    var ownerCanSyncID: UUID = UUID()
    @Attribute(.externalStorage) var photoData: Data = Data()
    var revision: UUID = UUID()
    var order: Int = 0
    var isPrimary: Bool = false
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var mutationRevision: Int64 = 0

    init(
      syncID: UUID = UUID(),
      ownerCanSyncID: UUID,
      photoData: Data,
      revision: UUID = UUID(),
      order: Int,
      isPrimary: Bool,
      createdAt: Date = .now,
      updatedAt: Date = .now,
      mutationRevision: Int64 = 0
    ) {
      self.syncID = syncID
      self.ownerCanSyncID = ownerCanSyncID
      self.photoData = photoData
      self.revision = revision
      self.order = order
      self.isPrimary = isPrimary
      self.createdAt = createdAt
      self.updatedAt = updatedAt
      self.mutationRevision = mutationRevision
    }

    // A single mutation clock keeps byte, order and primary edits attributable during sync merges.
    func recordMutation(at date: Date = .now) {
      revision = UUID()
      updatedAt = date
      mutationRevision += 1
    }
  }
}

typealias CanPhotoAttachment = SippedSchemaV8.PhotoAttachment

// Value drafts keep PhotosPicker work and merge tests independent from managed SwiftData objects.
nonisolated struct CanPhotoDraft: Identifiable, Equatable, Sendable {
  let id: UUID
  var revision: UUID
  var data: Data
  var isPrimary: Bool

  init(id: UUID = UUID(), revision: UUID = UUID(), data: Data, isPrimary: Bool = false) {
    self.id = id
    self.revision = revision
    self.data = data
    self.isPrimary = isPrimary
  }
}

nonisolated enum CanPhotoGalleryPolicy {
  static let maximumPhotoCount = 8

  // Normalisation is deterministic so every save has contiguous order and exactly one primary.
  static func normalised(_ photos: [CanPhotoDraft]) -> [CanPhotoDraft] {
    let bounded = Array(photos.prefix(maximumPhotoCount))
    guard !bounded.isEmpty else { return [] }
    let requestedPrimary = bounded.firstIndex(where: \.isPrimary) ?? 0
    return bounded.enumerated().map { index, photo in
      var value = photo
      value.isPrimary = index == requestedPrimary
      return value
    }
  }

  static func primary(in photos: [CanPhotoDraft]) -> CanPhotoDraft? {
    let normalised = normalised(photos)
    return normalised.first(where: \.isPrimary)
  }
}

nonisolated struct CanPhotoGalleryMergeResult: Equatable, Sendable {
  let photos: [CanPhotoDraft]
  let conflictingChanges: [String]
}

nonisolated enum CanPhotoGalleryMerge {
  static func evaluate(
    base: [CanPhotoDraft],
    draft: [CanPhotoDraft],
    current: [CanPhotoDraft]
  ) -> CanPhotoGalleryMergeResult {
    let base = CanPhotoGalleryPolicy.normalised(base)
    let draft = CanPhotoGalleryPolicy.normalised(draft)
    let current = CanPhotoGalleryPolicy.normalised(current)
    let baseByID = Dictionary(uniqueKeysWithValues: base.map { ($0.id, $0) })
    let draftByID = Dictionary(uniqueKeysWithValues: draft.map { ($0.id, $0) })
    let currentByID = Dictionary(uniqueKeysWithValues: current.map { ($0.id, $0) })
    let baseIDs = Set(baseByID.keys)
    let localChanged = changedIDs(base: baseByID, other: draftByID)
    let remoteChanged = changedIDs(base: baseByID, other: currentByID)
    var conflicts: [String] = []

    for id in localChanged.intersection(remoteChanged).sorted(by: uuidPrecedes) {
      if draftByID[id] != currentByID[id] {
        conflicts.append("Photo \(id.uuidString.lowercased()) changed on both devices")
      }
    }

    let localBaseOrder = draft.map(\.id).filter(baseIDs.contains)
    let remoteBaseOrder = current.map(\.id).filter(baseIDs.contains)
    let originalBaseOrder = base.map(\.id)
    let localReordered = localBaseOrder != originalBaseOrder.filter(Set(localBaseOrder).contains)
    let remoteReordered = remoteBaseOrder != originalBaseOrder.filter(Set(remoteBaseOrder).contains)
    if localReordered, remoteReordered, localBaseOrder != remoteBaseOrder {
      conflicts.append("Photo order changed differently on both devices")
    }

    let basePrimary = base.first(where: \.isPrimary)?.id
    let draftPrimary = draft.first(where: \.isPrimary)?.id
    let currentPrimary = current.first(where: \.isPrimary)?.id
    let localPrimaryChanged = draftPrimary != basePrimary
    let remotePrimaryChanged = currentPrimary != basePrimary
    if localPrimaryChanged, remotePrimaryChanged, draftPrimary != currentPrimary {
      conflicts.append("Primary photo changed differently on both devices")
    }
    guard conflicts.isEmpty else {
      return CanPhotoGalleryMergeResult(photos: current, conflictingChanges: conflicts)
    }

    // Begin with the current replica so independent remote additions are retained. Apply only
    // local changes whose base attachment did not also change remotely, then add local inserts.
    var mergedByID = currentByID
    for id in localChanged {
      if let local = draftByID[id] {
        mergedByID[id] = local
      } else {
        mergedByID[id] = nil
      }
    }
    for photo in draft where baseByID[photo.id] == nil {
      mergedByID[photo.id] = photo
    }

    // Each editor can be within the limit while their independent additions exceed it together.
    // Return the persisted gallery for review before normalisation can silently discard a photo.
    guard mergedByID.count <= CanPhotoGalleryPolicy.maximumPhotoCount else {
      return CanPhotoGalleryMergeResult(
        photos: current,
        conflictingChanges: ["The combined gallery exceeds the eight-photo limit"]
      )
    }

    let orderedIDs: [UUID]
    if localReordered && !remoteReordered {
      orderedIDs = draft.map(\.id) + current.map(\.id).filter { draftByID[$0] == nil }
    } else {
      orderedIDs = current.map(\.id) + draft.map(\.id).filter { currentByID[$0] == nil }
    }
    var merged = orderedIDs.compactMap { mergedByID[$0] }
    if localPrimaryChanged && !remotePrimaryChanged, let draftPrimary {
      for index in merged.indices { merged[index].isPrimary = merged[index].id == draftPrimary }
    } else if let currentPrimary {
      for index in merged.indices { merged[index].isPrimary = merged[index].id == currentPrimary }
    }
    return CanPhotoGalleryMergeResult(
      photos: CanPhotoGalleryPolicy.normalised(merged),
      conflictingChanges: []
    )
  }

  private static func changedIDs(
    base: [UUID: CanPhotoDraft],
    other: [UUID: CanPhotoDraft]
  ) -> Set<UUID> {
    Set(base.keys).union(other.keys).filter { base[$0] != other[$0] }
  }

  private static func uuidPrecedes(_ lhs: UUID, _ rhs: UUID) -> Bool {
    lhs.uuidString.lowercased() < rhs.uuidString.lowercased()
  }
}

// Viewer navigation carries scalar identity only; gallery bytes are requested per visible page.
nonisolated struct CanPhotoMetadata: Equatable, Sendable, Identifiable {
  let id: UUID
  let revision: UUID
  var isPrimary: Bool
}

@MainActor
enum CanPhotoGalleryStore {
  static func photos(for canSyncID: UUID, in context: ModelContext) throws -> [CanPhotoDraft] {
    let descriptor = FetchDescriptor<CanPhotoAttachment>(
      predicate: #Predicate<CanPhotoAttachment> { photo in
        photo.ownerCanSyncID == canSyncID
      },
      sortBy: [
        SortDescriptor(\CanPhotoAttachment.order),
        SortDescriptor(\CanPhotoAttachment.syncID),
      ]
    )
    let reconciled = Dictionary(grouping: try context.fetch(descriptor), by: \.syncID)
      .values.compactMap { group in group.max(by: modelPrecedes) }
      .sorted { lhs, rhs in
        if lhs.order != rhs.order { return lhs.order < rhs.order }
        return lhs.syncID.uuidString < rhs.syncID.uuidString
      }
    return CanPhotoGalleryPolicy.normalised(reconciled.map {
      CanPhotoDraft(
        id: $0.syncID,
        revision: $0.revision,
        data: Data($0.photoData),
        isPrimary: $0.isPrimary
      )
    })
  }

  static func metadata(for canSyncID: UUID, in context: ModelContext) throws -> [CanPhotoMetadata] {
    let descriptor = FetchDescriptor<CanPhotoAttachment>(predicate: #Predicate { $0.ownerCanSyncID == canSyncID })
    let rows = Dictionary(grouping: try context.fetch(descriptor), by: \.syncID)
      .values.compactMap { $0.max(by: modelPrecedes) }
      .sorted { $0.order == $1.order ? $0.syncID.uuidString < $1.syncID.uuidString : $0.order < $1.order }
      .prefix(CanPhotoGalleryPolicy.maximumPhotoCount)
    var metadata = rows.map { CanPhotoMetadata(id: $0.syncID, revision: $0.revision, isPrimary: $0.isPrimary) }
    let primaryID = metadata.first(where: \.isPrimary)?.id ?? metadata.first?.id
    for index in metadata.indices { metadata[index].isPrimary = metadata[index].id == primaryID }
    return metadata
  }

  nonisolated static func photoData(
    for metadata: CanPhotoMetadata, ownerID: UUID, container: ModelContainer
  ) async throws -> Data? {
    // A fresh worker-owned context reads only this committed attachment. No managed model crosses
    // actors, and changed/deleted identities cannot populate an obsolete revision's cache key.
    let worker = Task.detached(priority: .userInitiated) {
      try Task.checkCancellation()
      let context = ModelContext(container)
      let photoID = metadata.id
      let descriptor = FetchDescriptor<CanPhotoAttachment>(predicate: #Predicate {
        $0.ownerCanSyncID == ownerID && $0.syncID == photoID
      })
      guard let row = try context.fetch(descriptor).max(by: modelPrecedes),
            row.revision == metadata.revision else { return nil as Data? }
      try Task.checkCancellation()
      return Data(row.photoData)
    }
    return try await withTaskCancellationHandler {
      let data = try await worker.value
      try Task.checkCancellation()
      return data
    } onCancel: { worker.cancel() }
  }

  static func replaceGallery(
    for can: Can,
    with drafts: [CanPhotoDraft],
    in context: ModelContext
  ) throws {
    let normalised = CanPhotoGalleryPolicy.normalised(drafts)
    // Capture the scalar before building the predicate; predicate macros cannot traverse another
    // managed object's key path as the right-hand expression.
    let ownerCanSyncID = can.syncID
    let descriptor = FetchDescriptor<CanPhotoAttachment>(
      predicate: #Predicate<CanPhotoAttachment> { photo in
        photo.ownerCanSyncID == ownerCanSyncID
      }
    )
    let existing = try context.fetch(descriptor)
    var existingByID: [UUID: CanPhotoAttachment] = [:]
    for candidate in existing {
      if let stored = existingByID[candidate.syncID] {
        if modelPrecedes(stored, candidate) {
          context.delete(stored)
          existingByID[candidate.syncID] = candidate
        } else {
          context.delete(candidate)
        }
      } else {
        existingByID[candidate.syncID] = candidate
      }
    }
    let retainedIDs = Set(normalised.map(\.id))
    var resolvedPrimaryRevision: UUID?

    for stale in existing where !retainedIDs.contains(stale.syncID) {
      context.delete(stale)
    }
    for (order, draft) in normalised.enumerated() {
      if let stored = existingByID[draft.id] {
        let changed = stored.photoData != draft.data || stored.order != order
          || stored.isPrimary != draft.isPrimary
        stored.photoData = draft.data
        stored.order = order
        stored.isPrimary = draft.isPrimary
        if changed { stored.recordMutation() }
        if draft.isPrimary { resolvedPrimaryRevision = stored.revision }
      } else {
        let inserted = CanPhotoAttachment(
          syncID: draft.id,
          ownerCanSyncID: ownerCanSyncID,
          photoData: draft.data,
          revision: draft.revision,
          order: order,
          isPrimary: draft.isPrimary
        )
        context.insert(inserted)
        if draft.isPrimary { resolvedPrimaryRevision = inserted.revision }
      }
    }

    // Existing single-image consumers intentionally read this mirrored primary cache.
    let primary = CanPhotoGalleryPolicy.primary(in: normalised)
    let primaryRevision = resolvedPrimaryRevision ?? primary?.revision
    if can.photoData != primary?.data || can.photoRevision != primaryRevision {
      can.photoData = primary?.data
      can.photoRevision = primaryRevision ?? UUID()
      ThumbnailCache.invalidate(for: can.persistentModelID)
    }
  }

  static func removeGallery(for canSyncID: UUID, in context: ModelContext) throws {
    let descriptor = FetchDescriptor<CanPhotoAttachment>(
      predicate: #Predicate<CanPhotoAttachment> { photo in
        photo.ownerCanSyncID == canSyncID
      }
    )
    for photo in try context.fetch(descriptor) {
      context.delete(photo)
    }
  }

  // Legacy photos receive a deterministic identity so two devices independently upgrading the
  // same CloudKit Can converge instead of creating duplicate primary attachments.
  static func adoptLegacyPhotos(
    in context: ModelContext,
    readLegacyPhoto: (Can) -> Data? = { $0.photoData }
  ) throws -> Int {
    let cans = try context.fetch(FetchDescriptor<Can>())
    let attachments = try context.fetch(FetchDescriptor<CanPhotoAttachment>())
    let owners = Set(attachments.map(\.ownerCanSyncID))
    var insertedCount = 0
    // Ownership is scalar metadata. Exclude adopted records before touching external-storage
    // bytes; the reader also makes this I/O boundary observable in migration regression tests.
    for can in cans where !owners.contains(can.syncID) {
      guard let data = readLegacyPhoto(can) else { continue }
      context.insert(CanPhotoAttachment(
        syncID: legacyIdentity(canSyncID: can.syncID),
        ownerCanSyncID: can.syncID,
        photoData: Data(data),
        revision: can.photoRevision,
        order: 0,
        isPrimary: true,
        createdAt: can.createdAt,
        updatedAt: can.updatedAt,
        mutationRevision: can.revision
      ))
      insertedCount += 1
    }
    if insertedCount > 0 { try context.saveWithRollback() }
    return insertedCount
  }

  nonisolated static func legacyIdentity(canSyncID: UUID) -> UUID {
    let digest = SHA256.hash(
      data: Data("gale-k.sipped.photo-gallery.v1|legacy|\(canSyncID.uuidString.lowercased())".utf8)
    )
    var bytes = Array(digest.prefix(16))
    bytes[6] = (bytes[6] & 0x0F) | 0x50
    bytes[8] = (bytes[8] & 0x3F) | 0x80
    return UUID(uuid: (
      bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
      bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
    ))
  }

  nonisolated private static func modelPrecedes(
    _ lhs: CanPhotoAttachment,
    _ rhs: CanPhotoAttachment
  ) -> Bool {
    if lhs.mutationRevision != rhs.mutationRevision {
      return lhs.mutationRevision < rhs.mutationRevision
    }
    if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt < rhs.updatedAt }
    return lhs.revision.uuidString < rhs.revision.uuidString
  }
}
