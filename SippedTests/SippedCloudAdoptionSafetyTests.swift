import Foundation
import SwiftData
import XCTest

@testable import Sipped

@MainActor
final class SippedCloudAdoptionSafetyTests: XCTestCase {
  func testSuccessfulManagedImportIsJournalledBeforeCompletionDelivery() async throws {
    let directory = try makeTemporaryDirectory(named: "managed-import-delivery")
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try SippedCloudEventJournalStore(directoryURL: directory)
    let observer = SippedCloudEventObserver(
      notificationCenter: NotificationCenter(),
      journalStore: store
    )
    let evidence = SippedCloudManagedEventEvidence(
      type: .import,
      startedAt: Date(timeIntervalSince1970: 1_800_000_000),
      endedAt: Date(timeIntervalSince1970: 1_800_000_010),
      succeeded: true,
      errorDescription: nil
    )
    let delivered = expectation(description: "Managed import delivered")
    observer.setCompletionHandler { event in
      // The callback may schedule destructive logical repair, so the event must already survive
      // process restart in the device-local journal when it is delivered.
      XCTAssertEqual(try? store.read(), [evidence])
      XCTAssertEqual(event, evidence)
      delivered.fulfill()
    }

    observer.record(evidence)

    await fulfillment(of: [delivered], timeout: 1)
    let events = try await observer.events(since: evidence.startedAt)
    XCTAssertEqual(events, [evidence])
  }

  func testAdoptionLedgerAtomicallyRoundTripsTransitionsAndRejectsCorruption() throws {
    let directory = try makeTemporaryDirectory(named: "ledger")
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try SippedCloudAdoptionLedgerStore(directoryURL: directory)
    let fixedDate = Date(timeIntervalSince1970: 1_800_000_000)
    var ledger = SippedCloudAdoptionLedger(
      operationID: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!,
      installationID: UUID(uuidString: "00000000-0000-4000-8000-000000000002")!,
      now: fixedDate,
      preservedV3StoreURL: directory.appendingPathComponent("preserved-v3.store"),
      localV4StoreURL: directory.appendingPathComponent("local-v4.store"),
      cloudV4StoreURL: directory.appendingPathComponent("cloud-v4.store")
    )

    // Two verified writes exercise the interruption ledger's replacement path rather than only
    // its first publication. The public file is always a complete decodable transition.
    try store.write(ledger)
    ledger.transition(to: .creatingSafetyBackup, at: fixedDate.addingTimeInterval(1))
    ledger.seedAttemptCount = 1
    try store.write(ledger)

    XCTAssertEqual(try store.read(), ledger)
    XCTAssertEqual(
      try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted(),
      [store.ledgerURL.lastPathComponent],
      "Atomic replacement must not leave a partial ledger beside the published file"
    )

    let corruptBytes = Data(#"{"formatVersion":"not-an-integer"}"#.utf8)
    try corruptBytes.write(to: store.ledgerURL, options: .atomic)
    XCTAssertThrowsError(try store.read()) { error in
      XCTAssertTrue(error is DecodingError)
    }
    XCTAssertEqual(
      try Data(contentsOf: store.ledgerURL),
      corruptBytes,
      "A corrupt recovery record must be reported without being silently replaced"
    )
  }

  func testAdoptionLedgerReadsLegacyDocumentWithoutExactTransferEvidence() throws {
    let directory = try makeTemporaryDirectory(named: "legacy-transfer-ledger")
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try SippedCloudAdoptionLedgerStore(directoryURL: directory)
    let legacyActivityAt = Date(timeIntervalSince1970: 1_800_000_050)
    var ledger = SippedCloudAdoptionLedger(
      now: Date(timeIntervalSince1970: 1_800_000_000),
      preservedV3StoreURL: directory.appendingPathComponent("preserved-v3.store"),
      localV4StoreURL: directory.appendingPathComponent("local-v4.store"),
      cloudV4StoreURL: directory.appendingPathComponent("cloud-v4.store")
    )
    ledger.lastCloudActivityAt = legacyActivityAt
    ledger.lastSuccessfulManagedTransferAt = legacyActivityAt
    try store.write(ledger)

    // Remove only the additive field to reproduce a ledger written by an older Sipped build. Its
    // broader activity checkpoint must survive, but it must not be promoted to exact UI evidence.
    var legacyObject = try XCTUnwrap(
      JSONSerialization.jsonObject(with: Data(contentsOf: store.ledgerURL))
        as? [String: Any]
    )
    legacyObject.removeValue(forKey: "lastSuccessfulManagedTransferAt")
    try JSONSerialization.data(withJSONObject: legacyObject, options: [.sortedKeys])
      .write(to: store.ledgerURL, options: .atomic)

    let decoded = try XCTUnwrap(try store.read())
    XCTAssertEqual(decoded.lastCloudActivityAt, legacyActivityAt)
    XCTAssertNil(decoded.lastSuccessfulManagedTransferAt)
  }

  func testAdoptionLedgerRejectsAWellFormedUnsupportedContract() throws {
    let directory = try makeTemporaryDirectory(named: "unsupported-ledger")
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try SippedCloudAdoptionLedgerStore(directoryURL: directory)
    let ledger = SippedCloudAdoptionLedger(
      now: Date(timeIntervalSince1970: 1_800_000_000),
      preservedV3StoreURL: directory.appendingPathComponent("preserved-v3.store"),
      localV4StoreURL: directory.appendingPathComponent("local-v4.store"),
      cloudV4StoreURL: directory.appendingPathComponent("cloud-v4.store")
    )
    try store.write(ledger)

    // Preserve every other encoded field while changing only the contract version. This proves a
    // future or damaged format cannot be mistaken for resumable current adoption state.
    var object = try XCTUnwrap(
      JSONSerialization.jsonObject(with: Data(contentsOf: store.ledgerURL))
        as? [String: Any]
    )
    object["formatVersion"] = SippedCloudAdoptionLedger.currentFormatVersion + 1
    try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
      .write(to: store.ledgerURL, options: .atomic)

    XCTAssertThrowsError(try store.read()) { error in
      XCTAssertEqual(error as? SippedCloudAdoptionLedgerError, .unsupportedContract)
    }
  }

  func testLedgerRebasesStoreAndLegacyRecoveryPathsTogether() {
    let previousRoot = URL(
      fileURLWithPath:
        "/var/mobile/Containers/Data/Application/OLD/Library/Application Support"
    )
    let replacementRoot = URL(
      fileURLWithPath:
        "/var/mobile/Containers/Data/Application/NEW/Library/Application Support"
    )
    var ledger = SippedCloudAdoptionLedger(
      now: Date(timeIntervalSince1970: 100),
      preservedV3StoreURL: previousRoot.appendingPathComponent("default.store"),
      localV4StoreURL: previousRoot.appendingPathComponent("SippedLocalV4.store"),
      cloudV4StoreURL: previousRoot.appendingPathComponent("SippedCloudV4.store")
    )
    ledger.legacySafetyBackupPath = previousRoot
      .appendingPathComponent("Sipped/Recovery/legacy.zip")
      .path

    // Once the controller has verified the relocation, every recovery path must describe the same
    // replacement sandbox. Leaving the legacy archive on the old UUID would create a false restore
    // target even though the ZIP moved with the rest of Application Support.
    ledger.rebaseStorePaths(
      preservedV3StoreURL: replacementRoot.appendingPathComponent("default.store"),
      localV4StoreURL: replacementRoot.appendingPathComponent("SippedLocalV4.store"),
      cloudV4StoreURL: replacementRoot.appendingPathComponent("SippedCloudV4.store"),
      at: Date(timeIntervalSince1970: 200)
    )

    XCTAssertEqual(
      ledger.preservedV3StorePath,
      replacementRoot.appendingPathComponent("default.store").path
    )
    XCTAssertEqual(
      ledger.localV4StorePath,
      replacementRoot.appendingPathComponent("SippedLocalV4.store").path
    )
    XCTAssertEqual(
      ledger.cloudV4StorePath,
      replacementRoot.appendingPathComponent("SippedCloudV4.store").path
    )
    XCTAssertEqual(
      ledger.legacySafetyBackupPath,
      replacementRoot.appendingPathComponent("Sipped/Recovery/legacy.zip").path
    )
    XCTAssertEqual(ledger.updatedAt, Date(timeIntervalSince1970: 200))
  }

  func testManagedCloudEventJournalPersistsAndDeduplicatesEvidence() throws {
    let directory = try makeTemporaryDirectory(named: "cloud-event-journal")
    defer { try? FileManager.default.removeItem(at: directory) }
    let event = SippedCloudManagedEventEvidence(
      type: .export,
      // Subsecond precision prevents a pre-checkpoint callback from becoming indistinguishable
      // from the new operation when both managed events start within the same wall-clock second.
      startedAt: Date(timeIntervalSince1970: 1_800_000_100.125),
      endedAt: Date(timeIntervalSince1970: 1_800_000_100.875),
      succeeded: true,
      errorDescription: nil
    )
    let firstStore = try SippedCloudEventJournalStore(directoryURL: directory)
    try firstStore.append(event)

    // Recreate the value-type store to prove evidence survives process/controller recreation, then
    // append the same callback again to model duplicate managed-event notifications after resume.
    let reopenedStore = try SippedCloudEventJournalStore(directoryURL: directory)
    XCTAssertEqual(try reopenedStore.read(), [event])
    try reopenedStore.append(event)
    XCTAssertEqual(try reopenedStore.read(), [event])
  }

  func testManagedCloudEventJournalRejectsUnsupportedAndCorruptDocuments() throws {
    let directory = try makeTemporaryDirectory(named: "invalid-cloud-event-journal")
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try SippedCloudEventJournalStore(directoryURL: directory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

    // A syntactically valid future document must stop adoption instead of being treated as an
    // empty history, because that could repeat an already completed initial export.
    try Data(#"{"events":[],"formatVersion":2}"#.utf8)
      .write(to: store.journalURL, options: .atomic)
    XCTAssertThrowsError(try store.read()) { error in
      XCTAssertEqual(error as? SippedCloudEventJournalError, .unsupportedContract)
    }

    try Data(#"{"events":"truncated"}"#.utf8)
      .write(to: store.journalURL, options: .atomic)
    XCTAssertThrowsError(try store.read()) { error in
      XCTAssertTrue(error is DecodingError)
    }
  }

  func testOperationalJSONRetainsPreciseCheckpointsAndReadsLegacyISO8601() throws {
    let preciseDate = Date(timeIntervalSince1970: 1_800_000_100.123_456)
    let encoded = try SippedCloudOperationalJSON.makeEncoder().encode(preciseDate)

    // Recovery ordering depends on the persisted timestamp, so numeric round-trip must not collapse
    // two callbacks into one second. The legacy string keeps pre-release ledgers recoverable.
    XCTAssertEqual(
      try SippedCloudOperationalJSON.makeDecoder().decode(Date.self, from: encoded),
      preciseDate
    )
    XCTAssertEqual(
      try SippedCloudOperationalJSON.makeDecoder().decode(
        Date.self,
        from: Data(#""2027-01-15T08:01:40Z""#.utf8)
      ),
      Date(timeIntervalSince1970: 1_800_000_100)
    )
  }

  func testPreservedV3StoreEvidenceDetectsComponentTampering() throws {
    let directory = try makeTemporaryDirectory(named: "preserved-v3")
    defer { try? FileManager.default.removeItem(at: directory) }
    let storeURL = directory.appendingPathComponent("Sipped.store")
    let walURL = URL(fileURLWithPath: storeURL.path + "-wal")
    let originalStoreBytes = Data([0x53, 0x51, 0x4C, 0x69, 0x74, 0x65])
    try originalStoreBytes.write(to: storeURL)
    try Data([0x57, 0x41, 0x4C]).write(to: walURL)

    // SQLite may hold committed V3 bytes in the WAL, so evidence must include and protect both
    // components while remaining completely independent from any CloudKit configuration.
    let evidence = try SippedPreservedStoreEvidence.capture(storeURL: storeURL)
    XCTAssertEqual(evidence.files.map(\.suffix), ["", "-wal"])
    XCTAssertEqual(evidence.combinedHash.count, 64)
    XCTAssertNoThrow(try evidence.verify(storeURL: storeURL))

    try Data([0x54, 0x41, 0x4D, 0x50, 0x45, 0x52]).write(to: walURL)
    XCTAssertThrowsError(try evidence.verify(storeURL: storeURL)) { error in
      XCTAssertEqual(error as? SippedPreservedStoreEvidenceError, .storeChanged)
    }
    XCTAssertEqual(
      try Data(contentsOf: storeURL),
      originalStoreBytes,
      "Checking rollback evidence must never modify the preserved V3 main store"
    )
  }

  func testBackgroundLaunchCaptureMatchesDurableProofAndDetectsMediaChanges() async throws {
    let fixture = try makeVerificationFixture(reverseRelationshipOrder: false)
    let durable = try SippedV4AdoptionSnapshot.capture(from: fixture.container)
    let launch = try await SippedV4AdoptionSnapshot.captureForLaunch(from: fixture.container)
    let local = try await SippedV4VerificationSnapshot.captureForLaunch(from: fixture.container)
    XCTAssertEqual(launch.verification, durable.verification)
    XCTAssertEqual(local, durable.verification)
    XCTAssertEqual(launch.portable, durable.portable)
    XCTAssertEqual(launch.content.cans.first?.photoData, fixture.can.photoData)

    // Asset hydration may replace bytes without changing the scalar revision. Every new launch
    // must hash committed bytes again rather than trusting an earlier revision-keyed proof.
    fixture.can.photoData = Data(repeating: 0xA7, count: 256 * 1024)
    try fixture.container.mainContext.save()
    let changed = try await SippedV4AdoptionSnapshot.captureForLaunch(from: fixture.container)
    XCTAssertNotEqual(changed.verification.photoHash, durable.verification.photoHash)
    XCTAssertEqual(changed.verification,
      try SippedV4VerificationSnapshot.capture(from: fixture.container))
  }

  func testBackgroundLaunchRejectsPendingWritesAndIncompleteGraph() async throws {
    let fixture = try makeVerificationFixture(reverseRelationshipOrder: false)
    fixture.can.notes = "Unsaved"
    do {
      _ = try await SippedV4AdoptionSnapshot.captureForLaunch(from: fixture.container)
      XCTFail("Unsaved values cannot certify a committed replica")
    } catch {
      XCTAssertEqual(error as? SippedV4VerificationError, .destinationHasPendingChanges)
    }
    fixture.container.mainContext.rollback()
    let association = try XCTUnwrap(fixture.container.mainContext.fetch(
      FetchDescriptor<SippedSchemaV4.GlobalDrinkAssociation>()).first)
    association.targetCanSyncID = UUID()
    try fixture.container.mainContext.save()
    do {
      _ = try await SippedV4AdoptionSnapshot.captureForLaunch(from: fixture.container)
      XCTFail("An incomplete replica must still wait for hydration")
    } catch {
      XCTAssertEqual(error as? SippedV4VerificationError,
        .incompleteRelationship(entityName: "global drink association"))
    }
  }

  func testV4VerificationHashesAreDeterministicAndPartitionExactChanges() throws {
    let first = try makeVerificationFixture(reverseRelationshipOrder: false)
    let second = try makeVerificationFixture(reverseRelationshipOrder: true)

    // Both stores are the explicit in-memory test role with CloudKit disabled. Their insertion and
    // relationship order differs, but canonical sorting must yield the exact same persisted proof.
    let initial = try SippedV4VerificationSnapshot.capture(from: first.container)
    let reordered = try SippedV4VerificationSnapshot.capture(from: second.container)
    XCTAssertEqual(initial, reordered)
    XCTAssertEqual(
      initial.counts,
      SippedV4VerificationSnapshot.Counts(
        cans: 1,
        tags: 2,
        expeditionPacks: 1,
        expeditionItems: 1,
        associations: 1,
        portableBrands: 1,
        portableAppPreferences: 1,
        fridgeLayouts: 1,
        photos: 1
      )
    )
    for hash in [
      initial.identityHash,
      initial.payloadHash,
      initial.relationshipHash,
      initial.photoHash,
      initial.portableHash,
      initial.combinedHash,
    ] {
      XCTAssertEqual(hash.count, 64)
      XCTAssertNotNil(UInt64(hash.prefix(16), radix: 16))
    }

    first.can.notes = "A payload-only edit"
    try first.container.mainContext.save()
    let payloadChanged = try SippedV4VerificationSnapshot.capture(from: first.container)
    XCTAssertEqual(payloadChanged.identityHash, initial.identityHash)
    XCTAssertNotEqual(payloadChanged.payloadHash, initial.payloadHash)
    XCTAssertEqual(payloadChanged.relationshipHash, initial.relationshipHash)
    XCTAssertEqual(payloadChanged.photoHash, initial.photoHash)
    XCTAssertEqual(payloadChanged.portableHash, initial.portableHash)

    // Assign the asset fields directly so this is a photo-only hydration change rather than a
    // local user edit that would also advance scalar revision metadata.
    first.can.photoData = Data([0x50, 0x48, 0x4F, 0x54, 0x4F])
    first.can.photoRevision = UUID(uuidString: "20000000-0000-4000-8000-000000000004")!
    try first.container.mainContext.save()
    let photoChanged = try SippedV4VerificationSnapshot.capture(from: first.container)
    XCTAssertEqual(photoChanged.identityHash, payloadChanged.identityHash)
    XCTAssertEqual(photoChanged.payloadHash, payloadChanged.payloadHash)
    XCTAssertNotEqual(photoChanged.photoHash, payloadChanged.photoHash)
    XCTAssertEqual(photoChanged.relationshipHash, payloadChanged.relationshipHash)
    XCTAssertEqual(photoChanged.portableHash, payloadChanged.portableHash)

    first.can.flavourTagRecords = [first.tags[0]]
    try first.container.mainContext.save()
    let relationshipChanged = try SippedV4VerificationSnapshot.capture(from: first.container)
    XCTAssertEqual(relationshipChanged.identityHash, photoChanged.identityHash)
    XCTAssertEqual(relationshipChanged.payloadHash, photoChanged.payloadHash)
    XCTAssertNotEqual(relationshipChanged.relationshipHash, photoChanged.relationshipHash)
    XCTAssertEqual(relationshipChanged.photoHash, photoChanged.photoHash)
    XCTAssertEqual(relationshipChanged.portableHash, photoChanged.portableHash)

    try first.appPreference.setValue(.text("ocean"), at: fixtureDate.addingTimeInterval(10))
    try first.container.mainContext.save()
    let portableChanged = try SippedV4VerificationSnapshot.capture(from: first.container)
    XCTAssertEqual(portableChanged.identityHash, relationshipChanged.identityHash)
    XCTAssertEqual(portableChanged.payloadHash, relationshipChanged.payloadHash)
    XCTAssertEqual(portableChanged.relationshipHash, relationshipChanged.relationshipHash)
    XCTAssertEqual(portableChanged.photoHash, relationshipChanged.photoHash)
    XCTAssertNotEqual(portableChanged.portableHash, relationshipChanged.portableHash)
  }

  func testV4VerificationRejectsDuplicateSyncIDs() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let duplicateSyncID = UUID(uuidString: "00000000-0000-4000-8000-000000000010")!
    container.mainContext.insert(
      SippedSchemaV4.Can(
        syncID: duplicateSyncID,
        name: "First physical row",
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        flavourTagRecords: [],
        editionTagRecords: [],
        specialTagRecords: []
      )
    )
    container.mainContext.insert(
      SippedSchemaV4.Can(
        syncID: duplicateSyncID,
        name: "Second physical row",
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        flavourTagRecords: [],
        editionTagRecords: [],
        specialTagRecords: []
      )
    )
    try container.mainContext.save()

    // V4 deliberately has no unsupported SwiftData uniqueness constraint. The verifier therefore
    // has to reject duplicate stable identities deterministically at the application boundary.
    XCTAssertThrowsError(try SippedV4VerificationSnapshot.capture(from: container)) { error in
      XCTAssertEqual(
        error as? SippedV4VerificationError,
        .duplicateSyncID(entityName: "can", syncID: duplicateSyncID)
      )
    }
  }

  func testV4VerificationRejectsIncompleteStableRelationships() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let missingCanSyncID = UUID(uuidString: "00000000-0000-4000-8000-000000000020")!
    container.mainContext.insert(
      SippedSchemaV4.GlobalDrinkAssociation(
        syncID: UUID(uuidString: "00000000-0000-4000-8000-000000000021")!,
        globalDrinkKey: "monster-energy:missing",
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        targetCanSyncID: missingCanSyncID,
        lastKnownDrinkName: "Still hydrating",
        requiresResolution: false
      )
    )
    try container.mainContext.save()

    // A scalar target ID without its relationship cannot be called a verified cloud copy. This is
    // intentionally stricter than ordinary partial hydration, where requiresResolution stays true.
    XCTAssertThrowsError(try SippedV4VerificationSnapshot.capture(from: container)) { error in
      XCTAssertEqual(
        error as? SippedV4VerificationError,
        .incompleteRelationship(entityName: "global drink association")
      )
    }

    let partiallyHydratedContainer = try SippedStoreConfiguration.makeV4TestContainer()
    let partiallyHydratedCan = SippedSchemaV4.Can(
      syncID: UUID(uuidString: "00000000-0000-4000-8000-000000000024")!,
      name: "Relationship fields have not arrived",
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    partiallyHydratedContainer.mainContext.insert(partiallyHydratedCan)

    // SwiftData may expose an unsaved optional to-many as nil or an empty proxy depending on the
    // runtime. The durable rule is invariant: pending changes cannot be certified as a hydrated
    // store, while complete fixtures below explicitly persist their relationship arrays.
    XCTAssertThrowsError(
      try SippedV4VerificationSnapshot.capture(from: partiallyHydratedContainer)
    ) { error in
      XCTAssertEqual(
        error as? SippedV4VerificationError,
        .destinationHasPendingChanges
      )
    }

    let missingPackSyncID = UUID(uuidString: "00000000-0000-4000-8000-000000000022")!
    let content = SippedV3ToV4Snapshot(
      cans: [],
      tags: [],
      expeditionPacks: [],
      expeditionItems: [
        SippedV3ToV4Snapshot.ExpeditionItemRecord(
          syncID: UUID(uuidString: "00000000-0000-4000-8000-000000000023")!,
          createdAt: fixtureDate,
          updatedAt: fixtureDate,
          revision: 0,
          itemID: "orphaned-item",
          globalDrinkKey: "monster-energy:orphaned-item",
          brandIDRaw: BrandID.monsterEnergy.rawValue,
          canonicalName: "Orphaned item",
          brand: "Monster Energy",
          aliases: [String](),
          availability: "current",
          rarity: "common",
          priority: 1,
          bestStores: [String](),
          itemNotes: "",
          originalOrder: 0,
          packSyncID: missingPackSyncID
        )
      ],
      associations: []
    )
    XCTAssertThrowsError(
      try SippedV4VerificationSnapshot.expected(
        content: content,
        portable: makeEmptyPortableSnapshot()
      )
    ) { error in
      XCTAssertEqual(
        error as? SippedV4VerificationError,
        .incompleteRelationship(entityName: "expedition item")
      )
    }
  }

  func testCurrentV13SafetyBackupReadBackReuseAndTamperDetection() throws {
    let directory = try makeTemporaryDirectory(named: "v13-safety-backup")
    defer { try? FileManager.default.removeItem(at: directory) }
    let source = try makeSafetyBackupSource()
    let stalePartial = directory.appendingPathComponent("interrupted.partial")
    try Data([0x50, 0x41, 0x52, 0x54]).write(to: stalePartial)
    let coordinator = SippedV13AdoptionSafetyBackupCoordinator(
      directoryURL: directory,
      now: fixtureDate
    )

    // The coordinator parses the just-written ZIP through BackupRestorer before publishing its
    // manifest, giving this test real v13 read-back coverage without touching a live user store.
    let created = try coordinator.ensureVerifiedBackup(for: source)
    XCTAssertTrue(created.wasCreated)
    XCTAssertFalse(FileManager.default.fileExists(atPath: stalePartial.path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: created.backupURL.path))
    XCTAssertEqual(created.evidence.byteCount, try Data(contentsOf: created.backupURL).count)
    XCTAssertEqual(created.evidence.sha256.count, 64)
    XCTAssertEqual(
      try coordinator.verifiedBackupURL(matching: created.evidence),
      created.backupURL
    )
    XCTAssertFalse(
      try FileManager.default.contentsOfDirectory(atPath: directory.path)
        .contains(where: { $0.hasSuffix(".partial") })
    )

    let reused = try SippedV13AdoptionSafetyBackupCoordinator(
      directoryURL: directory,
      now: fixtureDate.addingTimeInterval(60)
    ).ensureVerifiedBackup(for: source)
    XCTAssertFalse(reused.wasCreated)
    XCTAssertEqual(reused.backupURL, created.backupURL)
    XCTAssertEqual(reused.evidence, created.evidence)

    var tampered = try Data(contentsOf: created.backupURL)
    tampered[0] ^= 0xFF
    try tampered.write(to: created.backupURL, options: .atomic)
    XCTAssertThrowsError(
      try coordinator.verifiedBackupURL(matching: created.evidence)
    ) { error in
      XCTAssertEqual(
        error as? SippedV13AdoptionSafetyBackupError,
        .publishedBackupMismatch
      )
    }
    XCTAssertThrowsError(try coordinator.ensureVerifiedBackup(for: source)) { error in
      XCTAssertEqual(error as? SippedV13AdoptionSafetyBackupError, .filenameCollision)
    }
  }

  func testCurrentV13SafetyBackupRefreshesWhenLocalOnlyPayloadChanges() throws {
    let directory = try makeTemporaryDirectory(named: "v13-local-only-refresh")
    defer { try? FileManager.default.removeItem(at: directory) }
    let source = try makeSafetyBackupSource()
    let originalCoordinator = SippedV13AdoptionSafetyBackupCoordinator(
      directoryURL: directory,
      now: fixtureDate
    )
    let original = try originalCoordinator.ensureVerifiedBackup(for: source)

    // Cloud verification deliberately excludes device-local v13 settings and notification
    // history. If either changes before the seed lease is claimed, adoption must retain the old
    // verified generation and create a fresh exact archive instead of pausing on a stale manifest.
    var changedSettings = source.appSettings
    changedSettings.globalThemeRaw = "changed-after-local-conversion"
    let refreshedSource = SippedV13AdoptionSafetyBackupCoordinator.Source(
      content: source.content,
      brandPreferences: source.brandPreferences,
      fridgeLayout: source.fridgeLayout,
      appSettings: changedSettings,
      achievementHistory: AchievementNotificationHistoryDocument(
        version: AchievementNotificationHistoryDocument.currentVersion,
        handledIdentities: [
          .global(achievementIDRaw: AchievementID.firstSip.rawValue)
        ]
      ),
      verification: source.verification
    )
    XCTAssertEqual(
      refreshedSource.verification.combinedHash,
      source.verification.combinedHash,
      "Local-only v13 payload changes must not alter the CloudKit source identity"
    )

    let refreshed = try SippedV13AdoptionSafetyBackupCoordinator(
      directoryURL: directory,
      now: fixtureDate.addingTimeInterval(60)
    ).ensureVerifiedBackup(for: refreshedSource)

    XCTAssertTrue(refreshed.wasCreated)
    XCTAssertNotEqual(refreshed.backupURL, original.backupURL)
    XCTAssertTrue(FileManager.default.fileExists(atPath: original.backupURL.path))
    XCTAssertEqual(
      try originalCoordinator.verifiedBackupURL(matching: refreshed.evidence),
      refreshed.backupURL
    )
    // Both generations remain byte-faithful to the source they were created from.
    try originalCoordinator.verifyArchive(
      Data(contentsOf: original.backupURL),
      source: source
    )
    try originalCoordinator.verifyArchive(
      Data(contentsOf: refreshed.backupURL),
      source: refreshedSource
    )
  }

  func testCurrentV13SafetyBackupRejectsValidButDifferentPayloadFields() throws {
    let directory = try makeTemporaryDirectory(named: "v13-payload-fidelity")
    defer { try? FileManager.default.removeItem(at: directory) }
    let source = try makeSafetyBackupSource()
    let coordinator = SippedV13AdoptionSafetyBackupCoordinator(
      directoryURL: directory,
      now: fixtureDate
    )
    let result = try coordinator.ensureVerifiedBackup(for: source)
    let archive = try Data(contentsOf: result.backupURL)

    // Each variant remains a structurally valid v13 archive. Exact read-back must still reject
    // changes in an ordinary can field, a projected relationship, portable personalisation, and
    // notification history instead of treating matching record counts as sufficient proof.
    let payloadChanged = try replacingCollectionDocument(in: archive) { export in
      export.cans[0].notes = "Different but valid notes"
    }
    assertPayloadMismatch(payloadChanged, coordinator: coordinator, source: source)

    let relationshipChanged = try replacingCollectionDocument(in: archive) { export in
      export.cans[0].flavourTags = ["Different but valid relationship"]
    }
    assertPayloadMismatch(relationshipChanged, coordinator: coordinator, source: source)

    let personalisationChanged = try replacingCollectionDocument(in: archive) { export in
      export.personalisation?.appSettings?.globalThemeRaw = "different-theme"
    }
    assertPayloadMismatch(personalisationChanged, coordinator: coordinator, source: source)

    let historyChanged = try replacingCollectionDocument(in: archive) { export in
      export.achievementNotificationHistory?.handledIdentities = [
        .global(achievementIDRaw: AchievementID.firstSip.rawValue)
      ]
    }
    assertPayloadMismatch(historyChanged, coordinator: coordinator, source: source)
  }

  func testCurrentV13SafetyBackupRejectsDifferentPhotoReferenceAndContent() throws {
    let directory = try makeTemporaryDirectory(named: "v13-photo-fidelity")
    defer { try? FileManager.default.removeItem(at: directory) }
    let source = try makeSafetyBackupSource()
    let coordinator = SippedV13AdoptionSafetyBackupCoordinator(
      directoryURL: directory,
      now: fixtureDate
    )
    let result = try coordinator.ensureVerifiedBackup(for: source)
    let archive = try Data(contentsOf: result.backupURL)
    let originalEntries = try StoredZipArchive.readEntries(from: archive)
    let originalExport = try decodeCollectionDocument(in: originalEntries)
    let originalPhotoPath = try XCTUnwrap(originalExport.cans.first?.photoFilename)

    // BackupRestorer accepts any safe images/ path, so the adoption verifier separately proves
    // that the reference is the deterministic content-addressed path emitted for this source.
    var renamedEntries = originalEntries
    let renamedPhotoData = try XCTUnwrap(renamedEntries.removeValue(forKey: originalPhotoPath))
    let renamedPath = "images/valid-but-not-deterministic.bin"
    renamedEntries[renamedPath] = renamedPhotoData
    let renamedReference = try replacingCollectionDocument(
      in: archive,
      additionalEntries: renamedEntries
    ) { export in
      export.cans[0].photoFilename = renamedPath
    }
    assertPayloadMismatch(renamedReference, coordinator: coordinator, source: source)

    // Keeping the original safe reference while changing its bytes also remains parseable and
    // preserves the photo count, but it must not qualify as a byte-faithful safety backup.
    var changedContentEntries = originalEntries
    changedContentEntries[originalPhotoPath] = Data([0x44, 0x49, 0x46, 0x46])
    let changedContent = try StoredZipArchive.makeData(
      entries: changedContentEntries.sorted(by: { $0.key < $1.key })
        .map { (name: $0.key, data: $0.value) }
    )
    assertPayloadMismatch(changedContent, coordinator: coordinator, source: source)
  }

  private let fixtureDate = Date(timeIntervalSince1970: 1_800_000_000)

  private struct VerificationFixture {
    let container: ModelContainer
    let can: SippedSchemaV4.Can
    let tags: [SippedSchemaV4.Tag]
    let appPreference: SippedSchemaV4.PortableAppPreference
  }

  private func makeVerificationFixture(
    reverseRelationshipOrder: Bool
  ) throws -> VerificationFixture {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = container.mainContext
    let firstTag = SippedSchemaV4.Tag(
      syncID: UUID(uuidString: "10000000-0000-4000-8000-000000000001")!,
      createdAt: fixtureDate,
      updatedAt: fixtureDate,
      name: "Citrus",
      kind: .flavour,
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    let secondTag = SippedSchemaV4.Tag(
      syncID: UUID(uuidString: "10000000-0000-4000-8000-000000000002")!,
      createdAt: fixtureDate,
      updatedAt: fixtureDate,
      name: "Tropical",
      kind: .flavour,
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    let can = SippedSchemaV4.Can(
      syncID: UUID(uuidString: "20000000-0000-4000-8000-000000000001")!,
      backupID: UUID(uuidString: "20000000-0000-4000-8000-000000000002")!,
      createdAt: fixtureDate,
      updatedAt: fixtureDate,
      name: "Deterministic can",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      notes: "Original payload",
      photoData: Data([0x43, 0x4C, 0x4F, 0x55, 0x44]),
      photoRevision: UUID(uuidString: "20000000-0000-4000-8000-000000000003")!,
      dateAdded: fixtureDate,
      flavourTagRecords: [],
      editionTagRecords: [],
      specialTagRecords: []
    )
    let pack = SippedSchemaV4.ExpeditionPack(
      syncID: UUID(uuidString: "30000000-0000-4000-8000-000000000001")!,
      createdAt: fixtureDate,
      updatedAt: fixtureDate,
      packID: "deterministic-pack",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      packType: .custom,
      title: "Deterministic pack",
      lastUpdated: fixtureDate,
      importedAt: fixtureDate,
      isActive: true
    )
    let item = SippedSchemaV4.ExpeditionItem(
      syncID: UUID(uuidString: "30000000-0000-4000-8000-000000000002")!,
      createdAt: fixtureDate,
      updatedAt: fixtureDate,
      itemID: "deterministic-item",
      globalDrinkKey: "monster-energy:deterministic-item",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      canonicalName: "Deterministic item",
      brand: "Monster Energy",
      aliasValues: [],
      availability: "current",
      rarity: "common",
      priority: 1,
      bestStoreValues: [],
      itemNotes: "",
      originalOrder: 0,
      pack: pack
    )
    let association = SippedSchemaV4.GlobalDrinkAssociation(
      syncID: UUID(uuidString: "40000000-0000-4000-8000-000000000001")!,
      createdAt: fixtureDate,
      updatedAt: fixtureDate,
      globalDrinkKey: "monster-energy:deterministic-item",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      targetDrinkBackupID: can.backupID,
      lastKnownDrinkName: can.name,
      source: .manual,
      requiresResolution: false,
      targetCan: can
    )
    let brandPreference = SippedSchemaV4.PortableBrandPreference(
      syncID: SippedPortablePreferenceIdentity.brand(
        BrandID.monsterEnergy.rawValue
      ),
      createdAt: fixtureDate,
      updatedAt: fixtureDate,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      isEnabled: true,
      isVisibleInFridge: true
    )
    let appPreference = SippedSchemaV4.PortableAppPreference(
      syncID: SippedPortablePreferenceIdentity.appPreference(SippedAppTheme.storageKey),
      createdAt: fixtureDate,
      updatedAt: fixtureDate,
      keyRaw: SippedAppTheme.storageKey,
      valueData: try PortablePreferenceValueDocument.text("classic").encoded()
    )
    let layoutEncoder = JSONEncoder()
    layoutEncoder.outputFormatting = [.sortedKeys]
    let layout = SippedSchemaV4.FridgeLayout(
      syncID: SippedPortablePreferenceIdentity.fridgeLayout(),
      createdAt: fixtureDate,
      updatedAt: fixtureDate,
      placementsData: try layoutEncoder.encode([
        FridgePlacement(
          brandIDRaw: BrandID.monsterEnergy.rawValue,
          shelf: 0,
          slot: 0
        )
      ])
    )
    let models: [any PersistentModel] = [
      firstTag,
      secondTag,
      can,
      pack,
      item,
      association,
      brandPreference,
      appPreference,
      layout,
    ]
    for model in reverseRelationshipOrder ? models.reversed() : models {
      context.insert(model)
    }
    can.flavourTagRecords =
      reverseRelationshipOrder ? [secondTag, firstTag] : [firstTag, secondTag]
    try context.save()
    return VerificationFixture(
      container: container,
      can: can,
      tags: [firstTag, secondTag],
      appPreference: appPreference
    )
  }

  private func makeEmptyPortableSnapshot() -> SippedV4PortablePreferencesSnapshot {
    SippedV4PortablePreferencesSnapshot(
      brands: [],
      appPreferences: [],
      layout: SippedV4PortablePreferencesSnapshot.LayoutRecord(
        syncID: SippedPortablePreferenceIdentity.fridgeLayout(),
        createdAt: fixtureDate,
        updatedAt: fixtureDate,
        revision: 0,
        roleRaw: "primary",
        formatVersion: FridgeLayoutDocument.currentFormatVersion,
        layoutVersion: FridgeLayoutDocument.currentLayoutVersion,
        placementsData: Data("[]".utf8)
      ),
      migrationDate: fixtureDate
    )
  }

  private func makeSafetyBackupSource() throws
    -> SippedV13AdoptionSafetyBackupCoordinator.Source
  {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    container.mainContext.insert(
      SippedSchemaV4.Can(
        syncID: UUID(uuidString: "60000000-0000-4000-8000-000000000001")!,
        backupID: UUID(uuidString: "60000000-0000-4000-8000-000000000002")!,
        createdAt: fixtureDate,
        updatedAt: fixtureDate,
        name: "Safety backup can",
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        notes: "Must survive adoption",
        photoData: Data([0x50, 0x4E, 0x47]),
        photoRevision: UUID(uuidString: "60000000-0000-4000-8000-000000000003")!,
        dateAdded: fixtureDate,
        flavourTagRecords: [],
        editionTagRecords: [],
        specialTagRecords: []
      )
    )
    try container.mainContext.save()
    let content = try SippedV4VerificationSnapshot.contentSnapshot(from: container)
    let preferences = BrandPreferencesDocument.defaultDocument()
    let layout = FridgeLayoutDocument.defaultDocument(preferences: preferences)
    let suiteName = "SippedCloudAdoptionSafetyTests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let portable = try SippedV4PortablePreferencesSnapshot.capture(
      preferences: preferences,
      layout: layout,
      defaults: defaults,
      migrationDate: fixtureDate
    )
    return SippedV13AdoptionSafetyBackupCoordinator.Source(
      content: content,
      brandPreferences: preferences,
      fridgeLayout: layout,
      appSettings: BackupAppSettings.snapshot(defaults: defaults),
      achievementHistory: AchievementNotificationHistoryDocument(
        version: AchievementNotificationHistoryDocument.currentVersion,
        handledIdentities: []
      ),
      verification: try SippedV4VerificationSnapshot.expected(
        content: content,
        portable: portable
      )
    )
  }

  private func replacingCollectionDocument(
    in archive: Data,
    additionalEntries: [String: Data]? = nil,
    mutate: (inout CollectionExport) throws -> Void
  ) throws -> Data {
    let sourceEntries: [String: Data]
    if let additionalEntries {
      sourceEntries = additionalEntries
    } else {
      sourceEntries = try StoredZipArchive.readEntries(from: archive)
    }
    var entries = sourceEntries
    var export = try decodeCollectionDocument(in: entries)
    try mutate(&export)
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    entries["collection.json"] = try encoder.encode(export)
    return try StoredZipArchive.makeData(
      entries: entries.sorted(by: { $0.key < $1.key })
        .map { (name: $0.key, data: $0.value) }
    )
  }

  private func decodeCollectionDocument(
    in entries: [String: Data]
  ) throws -> CollectionExport {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(
      CollectionExport.self,
      from: XCTUnwrap(entries["collection.json"])
    )
  }

  private func assertPayloadMismatch(
    _ archive: Data,
    coordinator: SippedV13AdoptionSafetyBackupCoordinator,
    source: SippedV13AdoptionSafetyBackupCoordinator.Source,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    XCTAssertThrowsError(
      try coordinator.verifyArchive(archive, source: source),
      file: file,
      line: line
    ) { error in
      XCTAssertEqual(
        error as? SippedV13AdoptionSafetyBackupError,
        .payloadMismatch,
        file: file,
        line: line
      )
    }
  }

  private func makeTemporaryDirectory(named name: String) throws -> URL {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent(
        "SippedCloudAdoptionSafetyTests-\(name)-\(UUID().uuidString)",
        isDirectory: true
      )
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }
}
