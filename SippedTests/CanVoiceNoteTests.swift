import SwiftData
import XCTest
import AVFoundation

@testable import Sipped

@MainActor
final class CanVoiceNoteTests: XCTestCase {
  private var sampleM4A = Data()

  override func setUpWithError() throws {
    // Success fixtures contain fixed PCM samples encoded as genuine AAC, without microphone input.
    sampleM4A = try makeAudio(duration: 1.25)
  }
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

  func testPolicyRejectsHeaderOnlyTruncatedAndStreamlessContainers() throws {
    // A plausible container header and an empty movie box still contain no usable audio stream.
    let streamless = headerOnlyM4A + Data([0, 0, 0, 8]) + Data("moov".utf8)
    for bytes in [headerOnlyM4A, streamless, Data(sampleM4A.prefix(sampleM4A.count / 2)),
                  Data(sampleM4A.dropLast(128))] {
      XCTAssertThrowsError(try CanVoiceNotePolicy.validated(data: bytes, duration: 1.25))
    }
  }

  func testPolicyRejectsMisleadingAndNonFiniteDurationMetadata() throws {
    for duration in [0.01, 0.9, 1.6, 299, .nan, .infinity, -.infinity] {
      XCTAssertThrowsError(try CanVoiceNotePolicy.validated(data: sampleM4A, duration: duration))
    }
    // Preserve valid older recorder metadata rather than turning an exact re-import into a conflict.
    XCTAssertEqual(try CanVoiceNotePolicy.validated(data: sampleM4A, duration: 1.35).1, 1_350)
  }

  func testBoundaryDurationDecodesAndHiddenOverlongAudioIsRejected() async throws {
    let boundary = try makeAudio(duration: CanVoiceNotePolicy.maximumDuration)
    let validated = try CanVoiceNotePolicy.validated(data: boundary, duration: 300.1)
    XCTAssertEqual(validated.1, 300_000)
    XCTAssertEqual(try AVAudioPlayer(data: validated.0).duration, 300, accuracy: 0.05)
    let overlong = try makeAudio(duration: 301)
    // A short declared duration cannot disguise media whose actual stream exceeds the limit.
    XCTAssertThrowsError(try CanVoiceNotePolicy.validated(data: overlong, duration: 1.25))
    XCTAssertThrowsError(try CanVoiceNotePolicy.validated(data: overlong, duration: 300))
    // Older persisted timer metadata also uses the normalized duration when exported, so an
    // accepted boundary recording cannot produce an archive rejected by its own restore.
    let can = Can(name: "Boundary recording", brandIDRaw: BrandID.redBull.rawValue)
    let attachment = CanVoiceNoteAttachment(syncID: CanVoiceNotePolicy.stableIdentity(canSyncID: can.syncID),
      ownerCanSyncID: can.syncID, audioData: boundary, durationMilliseconds: 300_100)
    let snapshot = CollectionExporter.makeSnapshot(from: [can], tags: [], voiceNoteAttachments: [attachment])
    let url = try writeArchive(snapshot: snapshot, version: 18)
    defer { try? FileManager.default.removeItem(at: url) }
    let analysis = try BackupRestorer.analyze(at: url, existingCans: [])
    XCTAssertEqual(analysis.export.cans.first?.voiceNote?.durationMilliseconds, 300_000)
    let destination = try SippedStoreConfiguration.makeV9TestContainer()
    let plan = try analysis.makeCommitPlan(replacingIDs: [], replacingExpeditionPackIDs: [], mode: .merge)
    try await BackupRestorer.validateVoiceNotesInBackground(plan)
    _ = try await BackupRestorer.commitInBackground(plan, container: destination)
    let saved = try XCTUnwrap(CanVoiceNoteStore.value(for: can.syncID, in: ModelContext(destination)))
    XCTAssertEqual(saved.data, boundary)
    XCTAssertEqual(saved.durationMilliseconds, 300_000)
    XCTAssertEqual(try AVAudioPlayer(data: XCTUnwrap(saved.playableData)).duration, 300, accuracy: 0.05)
  }

  func testVeryShortAudioAndRecorderPreparationUseDecodedDuration() async throws {
    let short = try makeAudio(duration: 0.05)
    // Even metadata inside the timing tolerance must not round to a forbidden zero duration.
    XCTAssertThrowsError(try CanVoiceNotePolicy.validated(data: short, duration: 0.0001))
    let validated = try CanVoiceNotePolicy.validated(data: short, duration: 0.05)
    XCTAssertEqual(validated.1, 50)
    XCTAssertEqual(try AVAudioPlayer(data: short).duration, 0.05, accuracy: 0.025)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-short-\(UUID()).m4a")
    try short.write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    let prepared = try await CanVoiceNotePolicy.prepareRecording(at: url)
    // No elapsed UI timer is needed, including instant stop or a delayed automatic-stop callback.
    XCTAssertEqual(prepared.durationMilliseconds, 50)
    let can = Can(name: "Short voice", brandIDRaw: BrandID.redBull.rawValue)
    let attachment = CanVoiceNoteAttachment(syncID: CanVoiceNotePolicy.stableIdentity(canSyncID: can.syncID),
      ownerCanSyncID: can.syncID, audioData: short, durationMilliseconds: 50)
    let archive = try writeArchive(snapshot: CollectionExporter.makeSnapshot(from: [can], tags: [],
      voiceNoteAttachments: [attachment]), version: 18)
    defer { try? FileManager.default.removeItem(at: archive) }
    let analysis = try BackupRestorer.analyze(at: archive, existingCans: [])
    let destination = try SippedStoreConfiguration.makeV9TestContainer()
    let plan = try analysis.makeCommitPlan(replacingIDs: [], replacingExpeditionPackIDs: [], mode: .merge)
    _ = try await BackupRestorer.commitInBackground(plan, container: destination)
    XCTAssertEqual(try CanVoiceNoteStore.value(for: can.syncID, in: ModelContext(destination))?.data, short)
  }

  func testEveryLegacyBackupVersionPreservesHealthyLocalVoiceNoteOnReplacement() async throws {
    for version in 13...17 {
      let container = try SippedStoreConfiguration.makeV9TestContainer()
      let target = Can(name: "Keep original voice", brandIDRaw: BrandID.redBull.rawValue)
      container.mainContext.insert(target)
      let original = try CanVoiceNoteStore.stagedReplacement(data: sampleM4A, duration: 1.25, replacing: nil)
      try CanVoiceNoteStore.replace(for: target.syncID, with: original, in: container.mainContext)
      try container.mainContext.save()
      let incoming = Can(syncID: target.syncID, name: "Legacy replacement", backupID: target.backupID,
                         brandIDRaw: target.brandIDRaw)
      let snapshot = CollectionExporter.makeSnapshot(from: [incoming], tags: [])
      let url = try writeArchive(snapshot: snapshot, version: version)
      defer { try? FileManager.default.removeItem(at: url) }
      let analysis = try BackupRestorer.analyze(at: url, existingCans: [target],
        existingVoiceNoteAttachments: try container.mainContext.fetch(FetchDescriptor<CanVoiceNoteAttachment>()))
      let plan = try analysis.makeCommitPlan(replacingIDs: Set(analysis.duplicates.map(\.id)),
        replacingExpeditionPackIDs: [], mode: .merge)
      try await BackupRestorer.validateVoiceNotesInBackground(plan)
      _ = try await BackupRestorer.commitInBackground(plan, container: container)
      let reread = ModelContext(container)
      XCTAssertEqual(try reread.fetch(FetchDescriptor<Can>()).map(\.name), ["Legacy replacement"])
      XCTAssertEqual(try CanVoiceNoteStore.value(for: target.syncID, in: reread), original,
                     "Version \(version) carries no voice-note intent")
    }
  }

  func testPreparedRecordingDecodesOffMainActorAndPropagatesCancellation() async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-prepare-\(UUID()).m4a")
    try makeAudio(duration: 300).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    var ticks = 0
    let ticker = Task { @MainActor in
      while !Task.isCancelled {
        ticks += 1
        await Task.yield()
      }
    }
    let recording = try await CanVoiceNotePolicy.prepareRecording(at: url)
    ticker.cancel()
    await ticker.value
    XCTAssertGreaterThan(ticks, 0, "The main actor must remain available while audio is decoded")
    XCTAssertEqual(recording.durationMilliseconds, 300_000)
    let cancelled = Task { try await CanVoiceNotePolicy.prepareRecording(at: url) }
    cancelled.cancel()
    do {
      _ = try await cancelled.value
      XCTFail("Cancelled validation must not publish prepared audio")
    } catch { XCTAssertTrue(error is CancellationError) }
  }

  func testRejectedReplacementPreservesCommittedPlayableNoteAndMetadata() throws {
    let container = try SippedStoreConfiguration.makeV9TestContainer()
    let can = Can(name: "Keep this drink", brandIDRaw: BrandID.redBull.rawValue)
    container.mainContext.insert(can)
    let original = try CanVoiceNoteStore.stagedReplacement(data: sampleM4A, duration: 1.25, replacing: nil)
    try CanVoiceNoteStore.replace(for: can.syncID, with: original, in: container.mainContext)
    try container.mainContext.save()
    XCTAssertThrowsError(try CanVoiceNoteStore.stagedReplacement(
      data: headerOnlyM4A, duration: 1.25, replacing: original
    ))
    let saved = try CanVoiceNoteStore.value(for: can.syncID, in: container.mainContext)
    XCTAssertEqual(saved, original)
    XCTAssertEqual(can.name, "Keep this drink")
    XCTAssertFalse(container.mainContext.hasChanges)
    XCTAssertEqual(try AVAudioPlayer(data: XCTUnwrap(saved?.playableData)).duration, 1.25, accuracy: 0.05)
  }

  func testCorruptBackupsAndForgedPlansFailBeforeCollectionOrPreferencesMutation() async throws {
    let container = try SippedStoreConfiguration.makeV9TestContainer()
    let context = container.mainContext
    let target = Can(name: "Keep target", brandIDRaw: BrandID.redBull.rawValue)
    let preference = SippedSchemaV4.PortableBrandPreference(brandIDRaw: BrandID.redBull.rawValue,
                                                          isEnabled: false, displayName: "Keep preference")
    context.insert(target)
    context.insert(preference)
    let healthy = try CanVoiceNoteStore.stagedReplacement(data: sampleM4A, duration: 1.25, replacing: nil)
    try CanVoiceNoteStore.replace(for: target.syncID, with: healthy, in: context)
    try context.save()

    for (bytes, milliseconds) in [(headerOnlyM4A, Int64(1_250)),
                                  (Data(sampleM4A.dropLast(128)), 1_250), (sampleM4A, 20_000)] {
      let url = try writeVoiceArchive(can: target, audio: bytes, durationMilliseconds: milliseconds)
      defer { try? FileManager.default.removeItem(at: url) }
      XCTAssertThrowsError(try BackupRestorer.analyze(at: url, existingCans: [target]))
      let entries = try StoredZipArchive.readEntries(from: Data(contentsOf: url))
      let decoder = JSONDecoder()
      decoder.dateDecodingStrategy = .iso8601
      let export = try decoder.decode(CollectionExport.self, from: XCTUnwrap(entries["collection.json"]))
      let descriptor = try XCTUnwrap(export.cans.first?.voiceNote)
      let forged = CanVoiceNoteValue(revision: descriptor.revision,
        mutationRevision: descriptor.mutationRevision, data: bytes,
        durationMilliseconds: milliseconds, isRemoved: false)
      let analysis = BackupRestoreAnalysis(export: export, scope: try XCTUnwrap(export.backupScope),
        newCans: export.cans.map { ($0, nil) }, duplicates: [], voiceNotesByCanID: [target.syncID: forged])
      let plan = try analysis.makeCommitPlan(replacingIDs: [], replacingExpeditionPackIDs: [], mode: .replace)
      do {
        try await BackupRestorer.validateVoiceNotesInBackground(plan)
        XCTFail("Corrupt audio must fail before imported preferences can be published")
      } catch { XCTAssertTrue(error is BackupRestorer.BackupRestoreError) }
      XCTAssertThrowsError(try BackupRestorer.restore(analysis, replacingIDs: [], mode: .replace,
                                                     context: context, existingTags: []))
      do {
        _ = try await BackupRestorer.commitInBackground(plan, container: container)
        XCTFail("Forged plans must fail before any save")
      } catch { XCTAssertTrue(error is BackupRestorer.BackupRestoreError) }
      let reread = ModelContext(container)
      XCTAssertEqual(try reread.fetch(FetchDescriptor<Can>()).map(\.name), ["Keep target"])
      XCTAssertEqual(try CanVoiceNoteStore.value(for: target.syncID, in: reread), healthy)
      let savedPreference = try XCTUnwrap(reread.fetch(FetchDescriptor<SippedSchemaV4.PortableBrandPreference>()).first)
      XCTAssertEqual(savedPreference.displayName, "Keep preference")
      XCTAssertFalse(savedPreference.isEnabled)
      XCTAssertFalse(context.hasChanges)
    }
  }

  func testMissingStagedAudioCannotSilentlyRemoveHealthyNote() async throws {
    let can = Can(name: "Missing staged asset", brandIDRaw: BrandID.redBull.rawValue)
    let url = try writeVoiceArchive(can: can, audio: sampleM4A, durationMilliseconds: 1_250)
    defer { try? FileManager.default.removeItem(at: url) }
    let valid = try BackupRestorer.analyze(at: url, existingCans: [])
    let forged = BackupRestoreAnalysis(export: valid.export, scope: valid.scope,
      newCans: valid.newCans, duplicates: [], voiceNotesByCanID: [:])
    let plan = try forged.makeCommitPlan(replacingIDs: [], replacingExpeditionPackIDs: [], mode: .merge)
    do {
      try await BackupRestorer.validateVoiceNotesInBackground(plan)
      XCTFail("A missing staged note must fail closed")
    } catch { XCTAssertTrue(error is BackupRestorer.BackupRestoreError) }
  }

  func testPermissionDenialDoesNotStartOrStageARecording() async {
    let controller = VoiceNoteSessionController(permissionRequest: { false })
    var stagedRecording = false
    controller.onRecordingPrepared = { _ in stagedRecording = true }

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
      data: try makeAudio(duration: 1.1, frequency: 330),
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
      data: try makeAudio(duration: 1.2, frequency: 440),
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

  func testVoiceNoteAdoptionAndV18BackupRoundTripPreserveBytesAndTombstoneMetadata() async throws {
    let source = try SippedStoreConfiguration.makeV9TestContainer()
    let can = Can(name: "Backup voice", brandIDRaw: BrandID.redBull.rawValue)
    source.mainContext.insert(can)
    let value = try CanVoiceNoteStore.stagedReplacement(
      data: sampleM4A,
      duration: 1.25,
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
    let plan = try analysis.makeCommitPlan(replacingIDs: [], replacingExpeditionPackIDs: [], mode: .merge)
    try await BackupRestorer.validateVoiceNotesInBackground(plan)
    _ = try await BackupRestorer.commitInBackground(plan, container: destination)
    let restoredCan = try XCTUnwrap(destination.mainContext.fetch(FetchDescriptor<Can>()).first)
    XCTAssertEqual(
      try CanVoiceNoteStore.value(for: restoredCan.syncID, in: destination.mainContext),
      value
    )
    XCTAssertEqual(try AVAudioPlayer(data: XCTUnwrap(value.playableData)).duration, 1.25, accuracy: 0.05)

    // A metadata-only deletion round-trips without asking the decoder to read absent audio.
    let removal = try XCTUnwrap(CanVoiceNoteStore.stagedRemoval(replacing: value))
    try CanVoiceNoteStore.replace(for: can.syncID, with: removal, in: source.mainContext)
    try source.mainContext.save()
    let removedSnapshot = CollectionExporter.makeSnapshot(from: [can], tags: [],
      voiceNoteAttachments: try source.mainContext.fetch(FetchDescriptor<CanVoiceNoteAttachment>()))
    let removedURL = try writeArchive(snapshot: removedSnapshot, version: 18)
    defer { try? FileManager.default.removeItem(at: removedURL) }
    let removedAnalysis = try BackupRestorer.analyze(at: removedURL, existingCans: [restoredCan],
      existingVoiceNoteAttachments: try destination.mainContext.fetch(FetchDescriptor<CanVoiceNoteAttachment>()))
    let removedPlan = try removedAnalysis.makeCommitPlan(replacingIDs: Set(removedAnalysis.duplicates.map(\.id)),
      replacingExpeditionPackIDs: [], mode: .merge)
    try await BackupRestorer.validateVoiceNotesInBackground(removedPlan)
    _ = try await BackupRestorer.commitInBackground(removedPlan, container: destination)
    XCTAssertEqual(try CanVoiceNoteStore.value(for: restoredCan.syncID, in: ModelContext(destination)), removal)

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

  private var headerOnlyM4A: Data {
    // Keep the original audit reproducer explicitly corrupt; it has no stream to decode.
    Data([0, 0, 0, 12]) + Data("ftypM4A ".utf8)
  }

  private func writeVoiceArchive(can: Can, audio: Data, durationMilliseconds: Int64) throws -> URL {
    let attachment = CanVoiceNoteAttachment(syncID: CanVoiceNotePolicy.stableIdentity(canSyncID: can.syncID),
      ownerCanSyncID: can.syncID, audioData: sampleM4A, durationMilliseconds: 1_250)
    let snapshot = CollectionExporter.makeSnapshot(from: [can], tags: [], voiceNoteAttachments: [attachment])
    var entries = try StoredZipArchive.readEntries(from: CollectionExporter.makeZipData(snapshot: snapshot, version: 18))
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    var export = try decoder.decode(CollectionExport.self, from: XCTUnwrap(entries["collection.json"]))
    let filename = try XCTUnwrap(export.cans[0].voiceNote?.filename)
    // Rebuild CRCs after changing bytes, so rejection exercises media validation inside a valid ZIP.
    entries[filename] = audio
    export.cans[0].voiceNote?.durationMilliseconds = durationMilliseconds
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    entries["collection.json"] = try encoder.encode(export)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("sipped-corrupt-voice-\(UUID()).zip")
    try StoredZipArchive.makeData(entries: entries.map { ($0.key, $0.value) }).write(to: url)
    return url
  }

  private func makeAudio(duration: TimeInterval, frequency: Double = 220) throws -> Data {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-test-aac-\(UUID().uuidString).m4a")
    defer { try? FileManager.default.removeItem(at: url) }
    // Close the encoder before reading bytes, so the container's final sample tables are present.
    try autoreleasepool {
      let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                             sampleRate: 44_100, channels: 1, interleaved: false))
      let file = try AVAudioFile(forWriting: url, settings: [
        AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 44_100,
        AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 96_000,
      ])
      let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_096))
      let samples = try XCTUnwrap(buffer.floatChannelData)[0]
      let frameCount = Int((duration * format.sampleRate).rounded())
      var position = 0
      while position < frameCount {
        let count = min(Int(buffer.frameCapacity), frameCount - position)
        buffer.frameLength = AVAudioFrameCount(count)
        for offset in 0..<count {
          samples[offset] = Float(sin(Double(position + offset) * 2 * .pi * frequency / format.sampleRate) * 0.1)
        }
        try file.write(from: buffer)
        position += count
      }
    }
    return try Data(contentsOf: url)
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
