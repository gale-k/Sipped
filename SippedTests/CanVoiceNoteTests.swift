import SwiftData
import XCTest

#if os(iOS)
import AVFoundation
#endif

@testable import Sipped

@MainActor
final class CanVoiceNoteTests: XCTestCase {
  func testV9SchemaAddsCloudKitSafeVoiceNoteAttachment() throws {
    let schema = SippedStoreConfiguration.v9Schema
    XCTAssertEqual(schema.version, Schema.Version(9, 0, 0))
    XCTAssertEqual(
      Set(schema.entities.map(\.name)),
      Set(SippedStoreConfiguration.v8Schema.entities.map(\.name)).union(["VoiceNoteAttachment"])
    )

    let entity = try XCTUnwrap(schema.entitiesByName["VoiceNoteAttachment"])
    XCTAssertTrue(entity.relationships.isEmpty)
    for attribute in entity.attributes where !attribute.isOptional {
      XCTAssertNotNil(attribute.defaultValue, "\(attribute.name) needs a CloudKit-safe default")
    }
    XCTAssertNotNil(entity.attributes.first(where: { $0.name == "audioData" }))
  }

  func testPolicyRejectsEmptyCorruptOversizedAndLongRecordings() throws {
    XCTAssertThrowsError(try CanVoiceNotePolicy.validated(data: Data(), duration: 1))
    XCTAssertThrowsError(try CanVoiceNotePolicy.validated(data: Data("not-audio".utf8), duration: 1))
    XCTAssertThrowsError(try CanVoiceNotePolicy.validated(
      data: sampleM4A,
      duration: CanVoiceNotePolicy.maximumDuration + 1
    ))
    let oversized = sampleM4A + Data(
      repeating: 0,
      count: CanVoiceNotePolicy.maximumEncodedByteCount
    )
    XCTAssertThrowsError(try CanVoiceNotePolicy.validated(data: oversized, duration: 1))

    let valid = try CanVoiceNotePolicy.validated(data: sampleM4A, duration: 1.25)
    XCTAssertEqual(valid.0, sampleM4A)
    XCTAssertEqual(valid.1, 1_250)
  }

  func testPermissionDenialDoesNotStartOrStageARecording() async {
    let controller = VoiceNoteSessionController(permissionRequest: { false })
    var stagedRecording = false
    controller.onRecordingPrepared = { _, _ in stagedRecording = true }

    await controller.startRecording()

    XCTAssertEqual(controller.recordingState, .idle)
    XCTAssertFalse(stagedRecording)
    XCTAssertNotNil(controller.message)
  }

  func testResolvedRecordingDurationPreservesPreStopTimeWhenRecorderResets() {
    // AVAudioRecorder.currentTime is not valid after stop(), so the pre-stop elapsed value must
    // remain available when the final callback reports a zero currentTime.
    XCTAssertEqual(
      VoiceNoteSessionController.resolvedRecordingDuration(
        recorderCurrentTime: 0,
        elapsed: 5.02,
        capturedDuration: 5.01
      ),
      5.02,
      accuracy: 0.001
    )
    XCTAssertEqual(
      VoiceNoteSessionController.resolvedRecordingDuration(
        recorderCurrentTime: 4.98,
        elapsed: 4.75,
        capturedDuration: nil
      ),
      4.98,
      accuracy: 0.001
    )
  }

  #if os(iOS)
  func testAudioNotificationFilteringIgnoresRecordingSetupAndEndedInterruptions() {
    let categoryChange = Notification(
      name: AVAudioSession.routeChangeNotification,
      userInfo: [
        AVAudioSessionRouteChangeReasonKey:
          NSNumber(value: AVAudioSession.RouteChangeReason.categoryChange.rawValue),
      ]
    )
    let lostInput = Notification(
      name: AVAudioSession.routeChangeNotification,
      userInfo: [
        AVAudioSessionRouteChangeReasonKey:
          NSNumber(value: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue),
      ]
    )
    let interruptionEnded = Notification(
      name: AVAudioSession.interruptionNotification,
      userInfo: [
        AVAudioSessionInterruptionTypeKey:
          NSNumber(value: AVAudioSession.InterruptionType.ended.rawValue),
      ]
    )
    let interruptionBegan = Notification(
      name: AVAudioSession.interruptionNotification,
      userInfo: [
        AVAudioSessionInterruptionTypeKey:
          NSNumber(value: AVAudioSession.InterruptionType.began.rawValue),
      ]
    )

    // Session setup changes its own category before recording. That expected notification and an
    // already-ended interruption must not immediately stop the recorder the user just started.
    XCTAssertFalse(VoiceNoteSessionController.routeChangeRequiresStoppingRecording(categoryChange))
    XCTAssertTrue(VoiceNoteSessionController.routeChangeRequiresStoppingRecording(lostInput))
    XCTAssertFalse(VoiceNoteSessionController.interruptionRequiresStoppingRecording(interruptionEnded))
    XCTAssertTrue(VoiceNoteSessionController.interruptionRequiresStoppingRecording(interruptionBegan))
  }
  #endif

  func testV8ToV9MigrationPreservesExistingCollectionAndPhotoRows() throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-v9-voice-migration-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let storeURL = directory.appendingPathComponent("store.sqlite")
    let canSyncID = UUID()

    do {
      let v8 = try SippedStoreConfiguration.makeV8LocalApplicationContainer(at: storeURL)
      let can = Can(
        syncID: canSyncID,
        name: "Migrated",
        brandIDRaw: BrandID.redBull.rawValue
      )
      v8.mainContext.insert(can)
      try CanPhotoGalleryStore.replaceGallery(
        for: can,
        with: [CanPhotoDraft(data: Data("photo".utf8), isPrimary: true)],
        in: v8.mainContext
      )
      try v8.mainContext.save()
    }

    let v9 = try SippedStoreConfiguration.makeV9LocalApplicationContainer(at: storeURL)
    XCTAssertEqual(try v9.mainContext.fetch(FetchDescriptor<Can>()).map(\.syncID), [canSyncID])
    XCTAssertEqual(try v9.mainContext.fetch(FetchDescriptor<CanPhotoAttachment>()).count, 1)
    XCTAssertTrue(try v9.mainContext.fetch(FetchDescriptor<CanVoiceNoteAttachment>()).isEmpty)
  }

  func testStoreReplacementNoOpRemovalAndDelayedOlderRowReconciliation() throws {
    let container = try SippedStoreConfiguration.makeV9TestContainer()
    let context = container.mainContext
    let can = Can(name: "Voice", brandIDRaw: BrandID.redBull.rawValue)
    context.insert(can)

    let first = try CanVoiceNoteStore.stagedReplacement(
      data: sampleM4A,
      duration: 1.25,
      replacing: nil
    )
    try CanVoiceNoteStore.replace(for: can.syncID, with: first, in: context)
    try context.save()
    XCTAssertEqual(try CanVoiceNoteStore.value(for: can.syncID, in: context), first)

    let noOp = try CanVoiceNoteStore.stagedReplacement(
      data: sampleM4A,
      duration: 1.25,
      replacing: first
    )
    XCTAssertEqual(noOp, first)

    let stale = CanVoiceNoteAttachment(
      syncID: UUID(),
      ownerCanSyncID: can.syncID,
      audioData: sampleM4A,
      durationMilliseconds: 900,
      mutationRevision: 0,
      createdAt: .distantPast,
      updatedAt: .distantPast
    )
    context.insert(stale)
    try context.save()
    XCTAssertEqual(try CanVoiceNoteStore.value(for: can.syncID, in: context), first)

    let removal = try XCTUnwrap(CanVoiceNoteStore.stagedRemoval(replacing: first))
    try CanVoiceNoteStore.replace(for: can.syncID, with: removal, in: context)
    try context.save()
    let stored = try XCTUnwrap(CanVoiceNoteStore.value(for: can.syncID, in: context))
    XCTAssertTrue(stored.isRemoved)
    XCTAssertNil(stored.data)
    XCTAssertEqual(stored.mutationRevision, first.mutationRevision + 1)
    XCTAssertEqual(try context.fetch(FetchDescriptor<CanVoiceNoteAttachment>()).count, 1)

    // An explicit choice of an older value is still a new local mutation, so it must advance past
    // the tombstone instead of allowing delayed CloudKit data to resurrect the removed value.
    try CanVoiceNoteStore.replace(for: can.syncID, with: first, in: context)
    try context.save()
    let rebased = try XCTUnwrap(CanVoiceNoteStore.value(for: can.syncID, in: context))
    XCTAssertEqual(rebased.data, first.data)
    XCTAssertEqual(rebased.mutationRevision, stored.mutationRevision + 1)
  }

  func testVoiceNoteThreeWayMergePreservesNonOverlappingCanEditAndSurfacesConflict() throws {
    let can = Can(name: "Merge", brandIDRaw: BrandID.monsterEnergy.rawValue)
    let baseNote = try CanVoiceNoteStore.stagedReplacement(
      data: sampleM4A,
      duration: 1,
      replacing: nil
    )
    let base = SippedCanEditValues(can: can, voiceNote: baseNote)
    var local = base
    local.notes = "Local note"
    var remote = base
    remote.voiceNote = try CanVoiceNoteStore.stagedReplacement(
      data: sampleM4A + Data([1]),
      duration: 1.1,
      replacing: baseNote
    )
    let session = SippedCanEditSession(syncID: can.syncID, baseRevision: 0, baseValues: base)

    guard case .ready(let nonOverlapping) = session.evaluate(
      currentRevision: 1,
      currentValues: remote,
      draftValues: local
    ) else { return XCTFail("Expected merge") }
    XCTAssertTrue(nonOverlapping.conflictingFields.isEmpty)
    XCTAssertEqual(nonOverlapping.valuesKeepingMine.notes, "Local note")
    XCTAssertEqual(nonOverlapping.valuesKeepingMine.voiceNote, remote.voiceNote)

    var localVoice = base
    localVoice.voiceNote = try CanVoiceNoteStore.stagedReplacement(
      data: sampleM4A + Data([2]),
      duration: 1.2,
      replacing: baseNote
    )
    guard case .ready(let conflicting) = session.evaluate(
      currentRevision: 1,
      currentValues: remote,
      draftValues: localVoice
    ) else { return XCTFail("Expected merge") }
    XCTAssertEqual(conflicting.conflictingFields, [.voiceNote])
  }

  func testVoiceNoteAdoptionAndV18BackupRoundTripPreserveBytesAndTombstoneMetadata() throws {
    let source = try SippedStoreConfiguration.makeV9TestContainer()
    let can = Can(name: "Backup voice", brandIDRaw: BrandID.redBull.rawValue)
    source.mainContext.insert(can)
    let value = try CanVoiceNoteStore.stagedReplacement(
      data: sampleM4A,
      duration: 2.5,
      replacing: nil
    )
    try CanVoiceNoteStore.replace(for: can.syncID, with: value, in: source.mainContext)
    try source.mainContext.save()

    let adoption = try XCTUnwrap(SippedV9VoiceNoteAdoptionSnapshot.capture(from: source))
    let adopted = try SippedStoreConfiguration.makeV9TestContainer()
    adopted.mainContext.insert(Can(
      syncID: can.syncID,
      name: can.name,
      brandIDRaw: can.brandIDRaw
    ))
    try adopted.mainContext.save()
    try adoption.copy(to: adopted)
    XCTAssertEqual(try CanVoiceNoteStore.value(for: can.syncID, in: adopted.mainContext), value)

    let attachments = try source.mainContext.fetch(FetchDescriptor<CanVoiceNoteAttachment>())
    let snapshot = CollectionExporter.makeSnapshot(
      from: [can],
      tags: [],
      voiceNoteAttachments: attachments
    )
    let v18URL = try writeArchive(snapshot: snapshot, version: 18)
    let v17URL = try writeArchive(snapshot: snapshot, version: 17)
    defer {
      try? FileManager.default.removeItem(at: v18URL)
      try? FileManager.default.removeItem(at: v17URL)
    }

    let exact = try BackupRestorer.analyze(
      at: v18URL,
      existingCans: [can],
      existingVoiceNoteAttachments: attachments
    )
    XCTAssertEqual(exact.exactDuplicateCount, 1)

    let destination = try SippedStoreConfiguration.makeV9TestContainer()
    let analysis = try BackupRestorer.analyze(at: v18URL, existingCans: [])
    _ = try BackupRestorer.restore(
      analysis,
      replacingIDs: [],
      context: destination.mainContext,
      existingTags: []
    )
    let restoredCan = try XCTUnwrap(destination.mainContext.fetch(FetchDescriptor<Can>()).first)
    XCTAssertEqual(
      try CanVoiceNoteStore.value(for: restoredCan.syncID, in: destination.mainContext),
      value
    )

    let legacyDestination = try SippedStoreConfiguration.makeV9TestContainer()
    let legacyAnalysis = try BackupRestorer.analyze(at: v17URL, existingCans: [])
    _ = try BackupRestorer.restore(
      legacyAnalysis,
      replacingIDs: [],
      context: legacyDestination.mainContext,
      existingTags: []
    )
    XCTAssertTrue(try legacyDestination.mainContext.fetch(
      FetchDescriptor<CanVoiceNoteAttachment>()
    ).isEmpty)
  }

  private var sampleM4A: Data {
    // The minimum deterministic MPEG-4 box used by policy tests; runtime recordings are decoded
    // by AVAudioPlayer before playback and real AAC bytes are exercised by device verification.
    Data([0, 0, 0, 12]) + Data("ftypM4A ".utf8)
  }

  private func writeArchive(
    snapshot: CollectionExporter.Snapshot,
    version: Int
  ) throws -> URL {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-voice-note-\(version)-\(UUID().uuidString).zip")
    try CollectionExporter.makeZipData(snapshot: snapshot, version: version)
      .write(to: url, options: .atomic)
    return url
  }
}
