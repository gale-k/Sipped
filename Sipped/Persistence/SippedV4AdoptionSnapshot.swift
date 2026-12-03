import Foundation
import SwiftData

// A complete value-only V4 snapshot is the bridge between the explicitly local application store
// and the separately named CloudKit store. No managed object or ModelContext crosses that boundary.
nonisolated struct SippedV4AdoptionSnapshot: Sendable {
  let content: SippedV3ToV4Snapshot
  let portable: SippedV4PortablePreferencesSnapshot
  let packaging: SippedV5PackagingAdoptionSnapshot?
  let photos: SippedV8PhotoAdoptionSnapshot?
  let voiceNotes: SippedV9VoiceNoteAdoptionSnapshot?
  var smartShelves: SippedV10SmartShelfAdoptionSnapshot? = nil
  let verification: SippedV4VerificationSnapshot

  @MainActor
  static func capture(from container: ModelContainer) throws -> Self {
    let content = try SippedV4VerificationSnapshot.contentSnapshot(from: container)
    let portable = try SippedV4PortablePreferencesSnapshot.capture(from: container)
    let packaging = try SippedV5PackagingAdoptionSnapshot.capture(from: container)
    let photos = try SippedV8PhotoAdoptionSnapshot.capture(from: container)
    let voiceNotes = try SippedV9VoiceNoteAdoptionSnapshot.capture(from: container)
    let smartShelves = try SippedV10SmartShelfAdoptionSnapshot.capture(from: container)
    let verification = try SippedV4VerificationSnapshot.expected(
      content: content,
      portable: portable,
      packaging: packaging,
      photoAttachments: photos,
      voiceNotes: voiceNotes,
      smartShelves: smartShelves
    )
    try SippedV4VerificationSnapshot.capture(from: container).verify(
      matches: verification
    )
    return Self(
      content: content,
      portable: portable,
      packaging: packaging,
      photos: photos,
      voiceNotes: voiceNotes,
      smartShelves: smartShelves,
      verification: verification
    )
  }

  @MainActor
  static func captureForLaunch(from container: ModelContainer) async throws -> Self {
    guard !container.mainContext.hasChanges else {
      throw SippedV4VerificationError.destinationHasPendingChanges
    }
    let result = try await Task.detached(priority: .userInitiated) {
      // One independently owned context captures each media domain once. Only immutable values
      // leave this worker; adoption/copy still use the separate durable read-back above/below.
      let context = ModelContext(container)
      let content = try SippedV4VerificationSnapshot.contentSnapshot(from: context)
      let portable = try SippedV4PortablePreferencesSnapshot.capture(from: context)
      let packaging = try SippedV5PackagingAdoptionSnapshot.capture(from: context)
      let photos = try SippedV8PhotoAdoptionSnapshot.capture(from: context)
      let voiceNotes = try SippedV9VoiceNoteAdoptionSnapshot.capture(from: context)
      let smartShelves = try SippedV10SmartShelfAdoptionSnapshot.capture(from: context)
      let verification = try SippedV4VerificationSnapshot.verifiedCapture(
        content: content, portable: portable, packaging: packaging, photos: photos,
        voiceNotes: voiceNotes, smartShelves: smartShelves, context: context
      )
      return Self(content: content, portable: portable, packaging: packaging,
        photos: photos, voiceNotes: voiceNotes, smartShelves: smartShelves, verification: verification)
    }.value
    try Task.checkCancellation()
    guard !container.mainContext.hasChanges else {
      throw SippedV4VerificationError.destinationHasPendingChanges
    }
    return result
  }

  @MainActor
  func copy(to destination: ModelContainer) throws {
    // Both domains are preflighted before either writer mutates the managed store. This prevents a
    // portable conflict discovered second from leaving content changes committed first.
    try SippedV3ToV4Copy.preflightInitialSeed(content, in: destination)
    try SippedV4PortablePreferencesCopy.preflightInitialSeed(
      portable,
      in: destination
    )
    try packaging?.preflightInitialSeed(
      in: destination,
      incomingCanIdentities: content.cans.map { ($0.syncID, $0.brandIDRaw) }
    )
    _ = try photos?.preflight(
      in: destination,
      incomingCanIDs: Set(content.cans.map(\.syncID))
    )
    _ = try voiceNotes?.preflight(
      in: destination,
      incomingCanIDs: Set(content.cans.map(\.syncID))
    )
    try smartShelves?.preflight(in: destination)
    _ = try SippedV3ToV4Copy.copy(
      content,
      to: destination,
      existingRecordPolicy: .insertOnly
    )
    _ = try SippedV4PortablePreferencesCopy.copy(
      portable,
      to: destination,
      existingRecordPolicy: .insertOnly
    )
    try packaging?.copy(to: destination)
    try photos?.copy(to: destination)
    try voiceNotes?.copy(to: destination)
    try smartShelves?.copy(to: destination)
    try SippedV4VerificationSnapshot.capture(from: destination).verify(
      matches: verification
    )
  }
}

// Initial hydration projects only portable records back into the established file/default stores.
// Device-local navigation, notification, cache and temporary UI keys are absent from the snapshot
// and consequently cannot be overwritten by another device.
@MainActor
enum SippedV4PortablePreferencesHydrator {
  static func apply(
    _ snapshot: SippedV4PortablePreferencesSnapshot,
    brandPreferencesController: BrandPreferencesController,
    fridgeLayoutController: FridgeLayoutController,
    defaults: UserDefaults
  ) throws {
    // Hydration replaces only portable brands. Preserve this device's startup and navigation
    // choices, and do not echo imported rows back into the managed store as fresh local edits.
    var brandDocument = brandPreferencesController.document
    brandDocument.brands = snapshot.brands.map(\.preference)
    brandDocument = brandDocument.repaired()
    let placements = try JSONDecoder().decode(
      [FridgePlacement].self,
      from: snapshot.layout.placementsData
    )
    let layoutDocument = try FridgeLayoutDocument(
      formatVersion: snapshot.layout.formatVersion,
      layoutVersion: snapshot.layout.layoutVersion,
      placements: placements
    ).validated()

    // Missing known rows select the app default. Prepare that complete projection before either
    // file is changed, and leave all device-local defaults outside the replacement set.
    let appPreferences = try PortableAppPreferences.prepare(
      snapshot.appPreferences.map { try $0.seed },
      removingScalarKeys: PortableAppPreferenceKey.scalarKeys,
      replacesBrandDefaults: true,
      defaults: defaults
    )
    let previousBrands = brandPreferencesController.document
    let previousLayout = fridgeLayoutController.document
    try brandPreferencesController.preflightCommit(expectedSource: previousBrands)
    try fridgeLayoutController.preflightCommit(expectedSource: previousLayout)

    var committedBrands = false
    var committedLayout = false
    do {
      if brandDocument != previousBrands {
        try brandPreferencesController.commit(
          brandDocument,
          expectedSource: previousBrands,
          updatesPortableStore: false
        )
        committedBrands = true
      }
      if layoutDocument != previousLayout {
        try fridgeLayoutController.commit(
          layoutDocument,
          expectedSource: previousLayout,
          updatesPortableStore: false
        )
        committedLayout = true
      }
      appPreferences.publish(to: defaults)
    } catch {
      if committedLayout {
        try? fridgeLayoutController.commit(
          previousLayout,
          expectedSource: layoutDocument,
          updatesPortableStore: false
        )
      }
      if committedBrands {
        try? brandPreferencesController.commit(
          previousBrands,
          expectedSource: brandDocument,
          updatesPortableStore: false
        )
      }
      throw error
    }
  }

}
