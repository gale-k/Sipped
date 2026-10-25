import CloudKit
import Foundation
import SwiftData
import XCTest

@testable import Sipped

@MainActor
final class SippedCloudAdoptionControllerTests: XCTestCase {
  func testLaunchRebasesVerifiedStoresAfterSandboxContainerRelocation() async throws {
    let localCan = CanSeed(
      syncID: UUID(uuidString: "05000000-0000-4000-8000-000000000001")!,
      backupID: UUID(uuidString: "05000000-0000-4000-8000-000000000002")!,
      name: "Relocated local can"
    )
    let fixture = try makeFixture(localCans: [localCan])
    let relocatedRoot = fixture.rootURL.deletingLastPathComponent()
      .appendingPathComponent(
        "SippedCloudAdoptionControllerTests-relocated-\(UUID().uuidString)",
        isDirectory: true
      )
    defer {
      try? FileManager.default.removeItem(at: fixture.rootURL)
      try? FileManager.default.removeItem(at: relocatedRoot)
    }

    // Moving the entire test root models iOS assigning a new sandbox UUID while preserving every
    // Application Support file. The ledger still contains the former absolute paths at launch.
    try FileManager.default.moveItem(at: fixture.rootURL, to: relocatedRoot)
    let relocatedConfiguration = makeRelocatedConfiguration(
      fixture: fixture,
      rootURL: relocatedRoot
    )
    let controller = makeController(
      fixture: fixture,
      accountProvider: FakeCloudAccountProvider(snapshot: .noAccount),
      leaseStore: FakeCloudSeedLeaseStore(),
      eventObserver: FakeCloudManagedEventObserver()
    )

    let result = try await controller.prepareForLaunch(
      configuration: relocatedConfiguration,
      brandPreferencesController: fixture.preferencesController,
      fridgeLayoutController: fixture.layoutController,
      defaults: fixture.defaults
    )

    XCTAssertEqual(try fetchCans(from: result.container), [localCan])
    let persisted = try XCTUnwrap(
      try SippedCloudAdoptionLedgerStore(
        directoryURL: relocatedConfiguration.adoptionDirectoryURL
      ).read()
    )
    XCTAssertEqual(
      persisted.preservedV3StorePath,
      relocatedConfiguration.v3StoreURL.path
    )
    XCTAssertEqual(
      persisted.localV4StorePath,
      relocatedConfiguration.localV4StoreURL.path
    )
    XCTAssertEqual(
      persisted.cloudV4StorePath,
      relocatedConfiguration.cloudV4StoreURL.path
    )
    XCTAssertFalse(
      FileManager.default.fileExists(atPath: fixture.v3StoreURL.path),
      "The recovery path must be rebased only after the former store family disappeared."
    )
  }

  func testLaunchRejectsCopiedLedgerWhileOriginalStoreFamilyStillExists() async throws {
    let fixture = try makeFixture(localCans: [])
    let copiedRoot = fixture.rootURL.deletingLastPathComponent()
      .appendingPathComponent(
        "SippedCloudAdoptionControllerTests-copied-\(UUID().uuidString)",
        isDirectory: true
      )
    defer {
      fixture.cleanUp()
      try? FileManager.default.removeItem(at: copiedRoot)
    }

    // A copied recovery directory is not an OS relocation because the original stores remain
    // reachable. Failing closed prevents a copied ledger from authorising unrelated store files.
    try FileManager.default.copyItem(at: fixture.rootURL, to: copiedRoot)
    let copiedConfiguration = makeRelocatedConfiguration(
      fixture: fixture,
      rootURL: copiedRoot
    )
    let controller = makeController(
      fixture: fixture,
      accountProvider: FakeCloudAccountProvider(snapshot: .noAccount),
      leaseStore: FakeCloudSeedLeaseStore(),
      eventObserver: FakeCloudManagedEventObserver()
    )

    do {
      _ = try await controller.prepareForLaunch(
        configuration: copiedConfiguration,
        brandPreferencesController: fixture.preferencesController,
        fridgeLayoutController: fixture.layoutController,
        defaults: fixture.defaults
      )
      XCTFail("A copied ledger must not rebind while its original store family still exists.")
    } catch let error as SippedCloudAdoptionLaunchError {
      XCTAssertEqual(
        error.underlyingDescription,
        SippedCloudAdoptionError.storePathMismatch.localizedDescription
      )
    }
  }

  func testLaunchRejectsRelocationWhenPreservedV3EvidenceChanged() async throws {
    let fixture = try makeFixture(localCans: [])
    let relocatedRoot = fixture.rootURL.deletingLastPathComponent()
      .appendingPathComponent(
        "SippedCloudAdoptionControllerTests-tampered-\(UUID().uuidString)",
        isDirectory: true
      )
    defer {
      try? FileManager.default.removeItem(at: fixture.rootURL)
      try? FileManager.default.removeItem(at: relocatedRoot)
    }

    try FileManager.default.moveItem(at: fixture.rootURL, to: relocatedRoot)
    let relocatedConfiguration = makeRelocatedConfiguration(
      fixture: fixture,
      rootURL: relocatedRoot
    )
    // The absolute path shape still looks like a relocation, but changed immutable V3 bytes prove
    // that this is not the exact preserved source authorised by the ledger.
    try Data("different-v3-store".utf8).write(
      to: relocatedConfiguration.v3StoreURL,
      options: .atomic
    )
    let controller = makeController(
      fixture: fixture,
      accountProvider: FakeCloudAccountProvider(snapshot: .noAccount),
      leaseStore: FakeCloudSeedLeaseStore(),
      eventObserver: FakeCloudManagedEventObserver()
    )

    do {
      _ = try await controller.prepareForLaunch(
        configuration: relocatedConfiguration,
        brandPreferencesController: fixture.preferencesController,
        fridgeLayoutController: fixture.layoutController,
        defaults: fixture.defaults
      )
      XCTFail("Changed V3 evidence must not authorise rebasing the recovery ledger.")
    } catch let error as SippedCloudAdoptionLaunchError {
      XCTAssertEqual(
        error.underlyingDescription,
        SippedPreservedStoreEvidenceError.storeChanged.localizedDescription
      )
    }
  }

  func testExplicitAuthoritySeedsExactlyOnceAfterManagedSetupAndExport() async throws {
    let localCan = CanSeed(
      syncID: UUID(uuidString: "10000000-0000-4000-8000-000000000001")!,
      backupID: UUID(uuidString: "10000000-0000-4000-8000-000000000002")!,
      name: "Authoritative local can"
    )
    let fixture = try makeFixture(localCans: [localCan])
    defer { fixture.cleanUp() }
    let accountProvider = FakeCloudAccountProvider(
      snapshot: .available(fingerprint: "account-a")
    )
    let leaseStore = FakeCloudSeedLeaseStore()
    let eventObserver = FakeCloudManagedEventObserver()
    let controller = makeController(
      fixture: fixture,
      accountProvider: accountProvider,
      leaseStore: leaseStore,
      eventObserver: eventObserver
    )

    _ = try await prepare(controller, fixture: fixture)
    XCTAssertEqual(controller.state, .localOnly)
    var report = await leaseStore.report()
    XCTAssertEqual(report.claimCount, 0)

    // The local collection cannot seed until the user has passed through the explicit authority
    // state. Merely preparing or refreshing the local store performs no lease or cloud write.
    controller.requestAuthorityConfirmation()
    XCTAssertEqual(controller.state, .awaitingAuthority)
    report = await leaseStore.report()
    XCTAssertEqual(report.claimCount, 0)

    controller.confirmThisDeviceIsAuthoritative()
    try await waitUntilIdle(controller)

    report = await leaseStore.report()
    XCTAssertEqual(
      controller.state,
      .available,
      controller.ledger?.failureMessage ?? "No failure detail was recorded."
    )
    XCTAssertEqual(controller.ledger?.activeStore, .cloudV4)
    XCTAssertEqual(controller.ledger?.hasIndependentLocalData, false)
    XCTAssertNotNil(controller.ledger?.authorityConfirmedAt)
    XCTAssertEqual(controller.ledger?.accountFingerprint, "account-a")
    XCTAssertEqual(report.claimCount, 1)
    XCTAssertEqual(report.markedStates, [.seedWritten, .verified])
    XCTAssertEqual(report.lease?.state, .verified)
    XCTAssertEqual(eventObserver.waitedTypes, [.setup, .export])
    XCTAssertEqual(
      controller.lastSuccessfulCloudTransferAt,
      controller.ledger?.exportObservedAt
    )
    XCTAssertEqual(
      try fetchCans(at: fixture.cloudV4StoreURL).map(\.syncID),
      [localCan.syncID]
    )
  }

  func testVerifiedSameOperationLeaseResumesWithoutWaitingForAnotherExport() async throws {
    let sharedCan = CanSeed(
      syncID: UUID(uuidString: "20000000-0000-4000-8000-000000000001")!,
      backupID: UUID(uuidString: "20000000-0000-4000-8000-000000000002")!,
      name: "Already exported can"
    )
    let fixture = try makeFixture(
      localCans: [sharedCan],
      cloudCans: [sharedCan],
      ledgerState: .seeding,
      authorityConfirmed: true,
      accountFingerprint: "account-a"
    )
    defer { fixture.cleanUp() }
    let verifiedLease = SippedCloudSeedLease(
      operationID: fixture.operationID,
      sourceVerificationHash: try XCTUnwrap(fixture.cloudVerification).combinedHash,
      state: .verified,
      createdAt: fixture.fixedDate,
      updatedAt: fixture.fixedDate.addingTimeInterval(10)
    )
    let accountProvider = FakeCloudAccountProvider(
      snapshot: .available(fingerprint: "account-a")
    )
    let leaseStore = FakeCloudSeedLeaseStore(lease: verifiedLease)
    let eventObserver = FakeCloudManagedEventObserver()
    let controller = makeController(
      fixture: fixture,
      accountProvider: accountProvider,
      leaseStore: leaseStore,
      eventObserver: eventObserver
    )

    // Launch resumes the durable operation ID. A verified lease plus an exact local cloud replica
    // is sufficient evidence; demanding a fresh export would deadlock an unchanged managed store.
    let result = try await prepare(controller, fixture: fixture)

    let report = await leaseStore.report()
    XCTAssertEqual(
      controller.state,
      .available,
      controller.ledger?.failureMessage ?? "No failure detail was recorded."
    )
    XCTAssertEqual(controller.ledger?.activeStore, .cloudV4)
    XCTAssertNotNil(controller.ledger?.completedAt)
    XCTAssertEqual(report.claimCount, 1)
    XCTAssertEqual(report.markedStates, [])
    XCTAssertEqual(report.lease, verifiedLease)
    XCTAssertEqual(eventObserver.waitedTypes, [])
    XCTAssertNil(
      controller.lastSuccessfulCloudTransferAt,
      "A complete cached replica is recovery evidence, not a newly observed managed transfer."
    )
    XCTAssertEqual(try fetchCans(from: result.container).map(\.syncID), [sharedCan.syncID])
  }

  func testSuccessfulOngoingImportTriggersIdempotentReconciliation() async throws {
    let sharedCan = CanSeed(
      syncID: UUID(uuidString: "20500000-0000-4000-8000-000000000001")!,
      backupID: UUID(uuidString: "20500000-0000-4000-8000-000000000002")!,
      name: "Existing cloud can"
    )
    let fixture = try makeFixture(
      localCans: [sharedCan],
      cloudCans: [sharedCan],
      ledgerState: .seeding,
      authorityConfirmed: true,
      accountFingerprint: "account-a"
    )
    defer { fixture.cleanUp() }
    let verifiedLease = SippedCloudSeedLease(
      operationID: fixture.operationID,
      sourceVerificationHash: try XCTUnwrap(fixture.cloudVerification).combinedHash,
      state: .verified,
      createdAt: fixture.fixedDate,
      updatedAt: fixture.fixedDate.addingTimeInterval(10)
    )
    let eventObserver = FakeCloudManagedEventObserver()
    let controller = makeController(
      fixture: fixture,
      accountProvider: FakeCloudAccountProvider(
        snapshot: .available(fingerprint: "account-a")
      ),
      leaseStore: FakeCloudSeedLeaseStore(lease: verifiedLease),
      eventObserver: eventObserver
    )
    let launch = try await prepare(controller, fixture: fixture)
    eventObserver.emit(
      SippedCloudManagedEventEvidence(
        type: .import,
        startedAt: fixture.fixedDate.addingTimeInterval(18),
        endedAt: fixture.fixedDate.addingTimeInterval(19),
        succeeded: false,
        errorDescription: "Offline test import"
      )
    )
    XCTAssertEqual(controller.remoteReconciliationFailureMessage, "Offline test import")
    XCTAssertEqual(controller.managedImportRevision, 0)

    let context = launch.container.mainContext
    context.insert(
      Tag(
        createdAt: fixture.fixedDate,
        updatedAt: fixture.fixedDate,
        name: "Citrus",
        kind: .flavour,
        brandIDRaw: BrandID.monsterEnergy.rawValue
      )
    )
    context.insert(
      Tag(
        createdAt: fixture.fixedDate,
        updatedAt: fixture.fixedDate.addingTimeInterval(1),
        revision: 1,
        name: " citrus ",
        kind: .flavour,
        brandIDRaw: BrandID.monsterEnergy.rawValue
      )
    )
    try context.save()
    let evidence = SippedCloudManagedEventEvidence(
      type: .import,
      startedAt: fixture.fixedDate.addingTimeInterval(20),
      endedAt: fixture.fixedDate.addingTimeInterval(21),
      succeeded: true,
      errorDescription: nil
    )

    eventObserver.emit(evidence)
    XCTAssertEqual(controller.managedImportRevision, 1)
    try await waitUntil {
      controller.ledger?.lastCloudActivityAt == evidence.endedAt
    }

    XCTAssertEqual(
      try ModelContext(launch.container).fetchCount(FetchDescriptor<Tag>()),
      1
    )
    XCTAssertNil(controller.remoteReconciliationFailureMessage)
    XCTAssertEqual(controller.lastSuccessfulCloudTransferAt, evidence.endedAt)
    XCTAssertEqual(
      controller.ledger?.lastSuccessfulManagedTransferAt,
      evidence.endedAt
    )
    XCTAssertEqual(
      try SippedV4Reconciler.reconcile(in: launch.container, scope: .completeGraph)
        .totalChanges,
      0
    )
  }

  func testSuccessfulManagedExportPublishesAndPersistsLatestSyncActivity() async throws {
    let sharedCan = CanSeed(
      syncID: UUID(uuidString: "20550000-0000-4000-8000-000000000001")!,
      backupID: UUID(uuidString: "20550000-0000-4000-8000-000000000002")!,
      name: "Synced can"
    )
    let fixture = try makeFixture(
      localCans: [sharedCan],
      cloudCans: [sharedCan],
      ledgerState: .available,
      accountFingerprint: "account-a"
    )
    defer { fixture.cleanUp() }
    let ledgerStore = try SippedCloudAdoptionLedgerStore(
      directoryURL: fixture.adoptionDirectoryURL
    )
    var mountedCloudLedger = try XCTUnwrap(try ledgerStore.read())
    // The fixture writes recovery-role stores, so explicitly model an already adopted installation
    // whose complete cloud replica is mounted when ongoing managed events arrive.
    mountedCloudLedger.activeStore = .cloudV4
    try ledgerStore.write(mountedCloudLedger)

    let eventObserver = FakeCloudManagedEventObserver()
    let controller = makeController(
      fixture: fixture,
      accountProvider: FakeCloudAccountProvider(
        snapshot: .available(fingerprint: "account-a")
      ),
      leaseStore: FakeCloudSeedLeaseStore(),
      eventObserver: eventObserver
    )
    _ = try await prepare(controller, fixture: fixture)
    XCTAssertNil(controller.lastSuccessfulCloudTransferAt)

    let latestExport = SippedCloudManagedEventEvidence(
      type: .export,
      startedAt: fixture.fixedDate.addingTimeInterval(40),
      endedAt: fixture.fixedDate.addingTimeInterval(41),
      succeeded: true,
      errorDescription: nil
    )
    eventObserver.emit(latestExport)

    XCTAssertEqual(controller.lastSuccessfulCloudTransferAt, latestExport.endedAt)
    XCTAssertEqual(try ledgerStore.read()?.lastCloudActivityAt, latestExport.endedAt)
    XCTAssertEqual(
      try ledgerStore.read()?.lastSuccessfulManagedTransferAt,
      latestExport.endedAt
    )

    // A delayed older callback must not make the visible activity time move backwards.
    eventObserver.emit(
      SippedCloudManagedEventEvidence(
        type: .export,
        startedAt: fixture.fixedDate.addingTimeInterval(30),
        endedAt: fixture.fixedDate.addingTimeInterval(31),
        succeeded: true,
        errorDescription: nil
      )
    )
    XCTAssertEqual(controller.lastSuccessfulCloudTransferAt, latestExport.endedAt)
    XCTAssertEqual(try ledgerStore.read()?.lastCloudActivityAt, latestExport.endedAt)
    XCTAssertEqual(
      try ledgerStore.read()?.lastSuccessfulManagedTransferAt,
      latestExport.endedAt
    )
  }

  func testImportReconciliationPreservesNewerExportAcrossSuspendedAccountCheck() async throws {
    let sharedCan = CanSeed(
      syncID: UUID(uuidString: "20560000-0000-4000-8000-000000000001")!,
      backupID: UUID(uuidString: "20560000-0000-4000-8000-000000000002")!,
      name: "Concurrent transfer"
    )
    let fixture = try makeFixture(
      localCans: [sharedCan],
      cloudCans: [sharedCan],
      ledgerState: .available,
      accountFingerprint: "account-a"
    )
    defer { fixture.cleanUp() }
    let ledgerStore = try SippedCloudAdoptionLedgerStore(
      directoryURL: fixture.adoptionDirectoryURL
    )
    var mountedCloudLedger = try XCTUnwrap(try ledgerStore.read())
    mountedCloudLedger.activeStore = .cloudV4
    try ledgerStore.write(mountedCloudLedger)

    let accountProvider = FakeCloudAccountProvider(
      snapshot: .available(fingerprint: "account-a")
    )
    let eventObserver = FakeCloudManagedEventObserver()
    let controller = makeController(
      fixture: fixture,
      accountProvider: accountProvider,
      leaseStore: FakeCloudSeedLeaseStore(),
      eventObserver: eventObserver
    )
    _ = try await prepare(controller, fixture: fixture)

    // Seed a visible failure so its later removal is a deterministic completion signal for the
    // successful import reconciliation, rather than relying on an arbitrary test delay.
    eventObserver.emit(
      SippedCloudManagedEventEvidence(
        type: .import,
        startedAt: fixture.fixedDate.addingTimeInterval(20),
        endedAt: fixture.fixedDate.addingTimeInterval(21),
        succeeded: false,
        errorDescription: "Temporary import failure"
      )
    )
    XCTAssertNotNil(controller.remoteReconciliationFailureMessage)

    await accountProvider.setBlocking(true)
    let initialAccountCallCount = await accountProvider.snapshotCallCount
    let olderImport = SippedCloudManagedEventEvidence(
      type: .import,
      startedAt: fixture.fixedDate.addingTimeInterval(30),
      endedAt: fixture.fixedDate.addingTimeInterval(31),
      succeeded: true,
      errorDescription: nil
    )
    eventObserver.emit(olderImport)
    try await waitUntilAsync {
      await accountProvider.snapshotCallCount > initialAccountCallCount
    }

    let newerExport = SippedCloudManagedEventEvidence(
      type: .export,
      startedAt: fixture.fixedDate.addingTimeInterval(40),
      endedAt: fixture.fixedDate.addingTimeInterval(41),
      succeeded: true,
      errorDescription: nil
    )
    eventObserver.emit(newerExport)
    XCTAssertEqual(controller.lastSuccessfulCloudTransferAt, newerExport.endedAt)

    await accountProvider.resumeBlockedSnapshots()
    try await waitUntil { controller.remoteReconciliationFailureMessage == nil }

    XCTAssertEqual(controller.lastSuccessfulCloudTransferAt, newerExport.endedAt)
    XCTAssertEqual(try ledgerStore.read()?.lastCloudActivityAt, newerExport.endedAt)
    XCTAssertEqual(
      try ledgerStore.read()?.lastSuccessfulManagedTransferAt,
      newerExport.endedAt
    )
  }

  func testFailedManagedExportKeepsLocalPhotoAndSurfacesDelayedSync() async throws {
    let sharedCan = CanSeed(
      syncID: UUID(uuidString: "20600000-0000-4000-8000-000000000001")!,
      backupID: UUID(uuidString: "20600000-0000-4000-8000-000000000002")!,
      name: "Photo upload"
    )
    let fixture = try makeFixture(
      localCans: [sharedCan],
      cloudCans: [sharedCan],
      ledgerState: .seeding,
      authorityConfirmed: true,
      accountFingerprint: "account-a"
    )
    defer { fixture.cleanUp() }
    let verifiedLease = SippedCloudSeedLease(
      operationID: fixture.operationID,
      sourceVerificationHash: try XCTUnwrap(fixture.cloudVerification).combinedHash,
      state: .verified,
      createdAt: fixture.fixedDate,
      updatedAt: fixture.fixedDate.addingTimeInterval(10)
    )
    let eventObserver = FakeCloudManagedEventObserver()
    let controller = makeController(
      fixture: fixture,
      accountProvider: FakeCloudAccountProvider(
        snapshot: .available(fingerprint: "account-a")
      ),
      leaseStore: FakeCloudSeedLeaseStore(lease: verifiedLease),
      eventObserver: eventObserver
    )
    let launch = try await prepare(controller, fixture: fixture)
    let can = try XCTUnwrap(
      launch.container.mainContext.fetch(FetchDescriptor<Can>()).first
    )
    let localPhoto = Data([0xFF, 0xD8, 0x53, 0x49, 0x50, 0x50, 0x45, 0x44])
    XCTAssertTrue(can.replacePhotoData(with: localPhoto))
    let localRevision = can.photoRevision
    try launch.container.mainContext.save()

    eventObserver.emit(
      SippedCloudManagedEventEvidence(
        type: .export,
        startedAt: fixture.fixedDate.addingTimeInterval(30),
        endedAt: fixture.fixedDate.addingTimeInterval(31),
        succeeded: false,
        errorDescription: "iCloud storage is full."
      )
    )

    XCTAssertEqual(can.photoData, localPhoto)
    XCTAssertEqual(can.photoRevision, localRevision)
    XCTAssertEqual(controller.statusTitle, "Saved on this device · Sync delayed")
    XCTAssertTrue(controller.statusDetail.contains("remain saved on this device"))
    XCTAssertTrue(controller.statusDetail.contains("iCloud storage is full"))
    XCTAssertNil(controller.lastSuccessfulCloudTransferAt)

    eventObserver.emit(
      SippedCloudManagedEventEvidence(
        type: .export,
        startedAt: fixture.fixedDate.addingTimeInterval(32),
        endedAt: fixture.fixedDate.addingTimeInterval(33),
        succeeded: true,
        errorDescription: nil
      )
    )
    XCTAssertNil(controller.managedExportFailureMessage)
    XCTAssertEqual(controller.statusTitle, "iCloud sync is available")
    XCTAssertEqual(
      controller.lastSuccessfulCloudTransferAt,
      fixture.fixedDate.addingTimeInterval(33)
    )
    XCTAssertEqual(can.photoData, localPhoto)
  }

  func testSeedWrittenResumeUsesDurableExportEvidenceWithoutASecondExport() async throws {
    let sharedCan = CanSeed(
      syncID: UUID(uuidString: "21000000-0000-4000-8000-000000000001")!,
      backupID: UUID(uuidString: "21000000-0000-4000-8000-000000000002")!,
      name: "Exported before interruption"
    )
    let fixture = try makeFixture(
      localCans: [sharedCan],
      cloudCans: [sharedCan],
      ledgerState: .seeding,
      authorityConfirmed: true,
      accountFingerprint: "account-a"
    )
    defer { fixture.cleanUp() }
    let ledgerStore = try SippedCloudAdoptionLedgerStore(
      directoryURL: fixture.adoptionDirectoryURL
    )
    var interruptedLedger = try XCTUnwrap(try ledgerStore.read())
    interruptedLedger.state = .waitingForCloudExport
    interruptedLedger.exportObservedAt = fixture.fixedDate.addingTimeInterval(20)
    try ledgerStore.write(interruptedLedger)
    let seedWrittenLease = SippedCloudSeedLease(
      operationID: fixture.operationID,
      sourceVerificationHash: try XCTUnwrap(fixture.cloudVerification).combinedHash,
      state: .seedWritten,
      createdAt: fixture.fixedDate,
      updatedAt: fixture.fixedDate.addingTimeInterval(10)
    )
    let leaseStore = FakeCloudSeedLeaseStore(lease: seedWrittenLease)
    let eventObserver = FakeCloudManagedEventObserver()
    let controller = makeController(
      fixture: fixture,
      accountProvider: FakeCloudAccountProvider(
        snapshot: .available(fingerprint: "account-a")
      ),
      leaseStore: leaseStore,
      eventObserver: eventObserver
    )

    _ = try await prepare(controller, fixture: fixture)

    let report = await leaseStore.report()
    XCTAssertEqual(controller.state, .available)
    XCTAssertEqual(controller.ledger?.activeStore, .cloudV4)
    XCTAssertEqual(controller.ledger?.exportObservedAt, interruptedLedger.exportObservedAt)
    XCTAssertEqual(report.lease?.state, .verified)
    XCTAssertEqual(report.markedStates, [.seedWritten, .verified])
    XCTAssertEqual(eventObserver.waitedTypes, [])
  }

  func testSeedExportCheckpointReusesRecordedSuccessfulExportEvent() async throws {
    let sharedCan = CanSeed(
      syncID: UUID(uuidString: "22000000-0000-4000-8000-000000000001")!,
      backupID: UUID(uuidString: "22000000-0000-4000-8000-000000000002")!,
      name: "Journaled export"
    )
    let fixture = try makeFixture(
      localCans: [sharedCan],
      cloudCans: [sharedCan],
      ledgerState: .seeding,
      authorityConfirmed: true,
      accountFingerprint: "account-a"
    )
    defer { fixture.cleanUp() }
    let exportCheckpoint = Date(
      timeIntervalSince1970: floor(Date.now.timeIntervalSince1970) - 10
    )
    let recordedExport = SippedCloudManagedEventEvidence(
      type: .export,
      startedAt: exportCheckpoint.addingTimeInterval(1),
      endedAt: exportCheckpoint.addingTimeInterval(2),
      succeeded: true,
      errorDescription: nil
    )
    let ledgerStore = try SippedCloudAdoptionLedgerStore(
      directoryURL: fixture.adoptionDirectoryURL
    )
    var interruptedLedger = try XCTUnwrap(try ledgerStore.read())
    interruptedLedger.state = .waitingForCloudExport
    interruptedLedger.seedExportCheckpointAt = exportCheckpoint
    interruptedLedger.exportObservedAt = nil
    try ledgerStore.write(interruptedLedger)
    let seedWrittenLease = SippedCloudSeedLease(
      operationID: fixture.operationID,
      sourceVerificationHash: try XCTUnwrap(fixture.cloudVerification).combinedHash,
      state: .seedWritten,
      createdAt: fixture.fixedDate,
      updatedAt: fixture.fixedDate.addingTimeInterval(10)
    )
    let leaseStore = FakeCloudSeedLeaseStore(lease: seedWrittenLease)
    let eventObserver = FakeCloudManagedEventObserver(
      recordedEvents: [recordedExport],
      synthesizesWaitSuccess: false
    )
    let controller = makeController(
      fixture: fixture,
      accountProvider: FakeCloudAccountProvider(
        snapshot: .available(fingerprint: "account-a")
      ),
      leaseStore: leaseStore,
      eventObserver: eventObserver
    )

    // The export happened before this controller instance existed. Replaying it from the durable
    // journal proves restart recovery uses the persisted pre-write checkpoint.
    _ = try await prepare(controller, fixture: fixture)

    let report = await leaseStore.report()
    XCTAssertEqual(controller.state, .available)
    XCTAssertEqual(controller.ledger?.activeStore, .cloudV4)
    XCTAssertEqual(controller.ledger?.exportObservedAt, recordedExport.endedAt)
    XCTAssertEqual(controller.ledger?.seedExportCheckpointAt, exportCheckpoint)
    XCTAssertEqual(report.lease?.state, .verified)
    XCTAssertEqual(report.markedStates, [.seedWritten, .verified])
    XCTAssertEqual(eventObserver.waitedTypes, [.export])
    XCTAssertTrue(eventObserver.eventQueryDates.contains(exportCheckpoint))
    XCTAssertEqual(eventObserver.synthesizedWaitCount, 0)
  }

  func testCancellationPausesAdoptionAndNeverVerifiesTheSeedLease() async throws {
    let fixture = try makeFixture(
      localCans: [
        CanSeed(
          syncID: UUID(uuidString: "30000000-0000-4000-8000-000000000001")!,
          backupID: UUID(uuidString: "30000000-0000-4000-8000-000000000002")!,
          name: "Cancelled local can"
        )
      ]
    )
    defer { fixture.cleanUp() }
    let accountProvider = FakeCloudAccountProvider(
      snapshot: .available(fingerprint: "account-a")
    )
    let leaseStore = FakeCloudSeedLeaseStore()
    let eventObserver = FakeCloudManagedEventObserver(blocking: [.setup])
    let controller = makeController(
      fixture: fixture,
      accountProvider: accountProvider,
      leaseStore: leaseStore,
      eventObserver: eventObserver
    )

    _ = try await prepare(controller, fixture: fixture)
    controller.requestAuthorityConfirmation()
    controller.confirmThisDeviceIsAuthoritative()
    try await waitUntil { eventObserver.waitedTypes.contains(.setup) }

    // Cancellation occurs before source records are copied. The controller must select local V4,
    // persist a resumable pause and leave the coordination lease short of verified.
    controller.cancel()
    try await waitUntilIdle(controller)

    let report = await leaseStore.report()
    XCTAssertEqual(controller.state, .paused)
    XCTAssertEqual(controller.ledger?.pauseReason, .userCancelled)
    XCTAssertEqual(controller.ledger?.activeStore, .localV4)
    XCTAssertEqual(report.claimCount, 1)
    XCTAssertEqual(report.markedStates, [])
    XCTAssertEqual(report.lease?.state, .seeding)
    XCTAssertFalse(report.markedStates.contains(.verified))
    XCTAssertEqual(try fetchCans(at: fixture.cloudV4StoreURL), [])
  }

  func testAccountBecomingUnavailableWhileBlockedKeepsCloudUnavailablePause() async throws {
    let fixture = try makeFixture(
      localCans: [
        CanSeed(
          syncID: UUID(uuidString: "31000000-0000-4000-8000-000000000001")!,
          backupID: UUID(uuidString: "31000000-0000-4000-8000-000000000002")!,
          name: "Unavailable during setup"
        )
      ]
    )
    defer { fixture.cleanUp() }
    let accountProvider = FakeCloudAccountProvider(
      snapshot: .available(fingerprint: "account-a")
    )
    let leaseStore = FakeCloudSeedLeaseStore()
    let eventObserver = FakeCloudManagedEventObserver(blocking: [.setup])
    let controller = makeController(
      fixture: fixture,
      accountProvider: accountProvider,
      leaseStore: leaseStore,
      eventObserver: eventObserver
    )

    _ = try await prepare(controller, fixture: fixture)
    controller.requestAuthorityConfirmation()
    controller.confirmThisDeviceIsAuthoritative()
    try await waitUntil { eventObserver.waitedTypes.contains(.setup) }

    // Account monitoring persists the external cause before cancelling the blocked setup task.
    // The cancellation handler must not overwrite that durable reason as a user cancellation.
    await accountProvider.setSnapshot(.temporarilyUnavailable)
    await controller.refreshAccount()
    try await waitUntilIdle(controller)

    let report = await leaseStore.report()
    XCTAssertEqual(controller.state, .paused)
    XCTAssertEqual(controller.ledger?.pauseReason, .cloudUnavailable)
    XCTAssertEqual(controller.ledger?.activeStore, .localV4)
    XCTAssertEqual(report.lease?.state, .seeding)
    XCTAssertFalse(report.markedStates.contains(.verified))
    XCTAssertEqual(try fetchCans(at: fixture.cloudV4StoreURL), [])
  }

  func testAvailableAccountRefreshPublishesProgressCoalescesTapsAndShowsCompletion() async throws {
    let fixture = try makeFixture(
      localCans: [],
      ledgerState: .available,
      accountFingerprint: "account-a"
    )
    defer { fixture.cleanUp() }
    let accountProvider = FakeCloudAccountProvider(
      snapshot: .available(fingerprint: "account-a")
    )
    let controller = makeController(
      fixture: fixture,
      accountProvider: accountProvider,
      leaseStore: FakeCloudSeedLeaseStore(),
      eventObserver: FakeCloudManagedEventObserver()
    )

    _ = try await prepare(controller, fixture: fixture)
    XCTAssertNil(controller.lastAccountCheck)
    await controller.refreshAccount()
    XCTAssertNil(
      controller.lastAccountCheck,
      "Lifecycle refreshes must not masquerade as a user-requested account check."
    )
    let automaticCallCount = await accountProvider.snapshotCallCount
    await accountProvider.setBlocking(true)

    // Hold the provider response so the assertions observe the same progress state that Settings
    // renders while a real CloudKit account request is in flight.
    let firstRefresh = Task {
      await controller.refreshAccount(source: .userInitiated)
    }
    try await waitUntil { controller.isRefreshingAccount }
    XCTAssertTrue(controller.isPerformingCloudAction)

    // A second tap must return immediately instead of starting another account request.
    let overlappingRefresh = Task {
      await controller.refreshAccount(source: .userInitiated)
    }
    await overlappingRefresh.value
    let snapshotCallCount = await accountProvider.snapshotCallCount
    XCTAssertEqual(snapshotCallCount, automaticCallCount + 1)

    let refreshStartedAt = Date.now
    await accountProvider.resumeBlockedSnapshots()
    await firstRefresh.value

    XCTAssertFalse(controller.isRefreshingAccount)
    XCTAssertFalse(controller.isPerformingCloudAction)
    XCTAssertEqual(
      controller.accountSnapshot,
      .available(fingerprint: "account-a")
    )
    let completedCheck = try XCTUnwrap(controller.lastAccountCheck)
    XCTAssertEqual(completedCheck.snapshot, .available(fingerprint: "account-a"))
    XCTAssertGreaterThanOrEqual(completedCheck.completedAt, refreshStartedAt)
    XCTAssertTrue(controller.statusDetail.contains("manual check verified the iCloud account at"))
    XCTAssertTrue(controller.statusDetail.contains("does not force a sync"))
    XCTAssertNil(controller.lastSuccessfulCloudTransferAt)

    // Non-destructive temporary failures keep the cached replica mounted but must replace the
    // previously optimistic headline with the latest checked account result.
    await accountProvider.setSnapshot(.temporarilyUnavailable)
    await controller.refreshAccount(source: .userInitiated)
    XCTAssertEqual(controller.statusTitle, "iCloud is temporarily unavailable")
    XCTAssertEqual(controller.lastAccountCheck?.snapshot, .temporarilyUnavailable)
    XCTAssertTrue(controller.statusDetail.contains("temporarily unavailable when checked at"))
    XCTAssertNil(controller.lastSuccessfulCloudTransferAt)
  }

  func testBackgroundAccountChangeDoesNotRelabelCompletedManualCheck() async throws {
    let fixture = try makeFixture(
      localCans: [],
      ledgerState: .available,
      accountFingerprint: "account-a"
    )
    defer { fixture.cleanUp() }
    let accountProvider = FakeCloudAccountProvider(
      snapshot: .available(fingerprint: "account-a")
    )
    let notificationCenter = NotificationCenter()
    let controller = makeController(
      fixture: fixture,
      accountProvider: accountProvider,
      leaseStore: FakeCloudSeedLeaseStore(),
      eventObserver: FakeCloudManagedEventObserver(),
      notificationCenter: notificationCenter,
      observesAccountChanges: true
    )

    _ = try await prepare(controller, fixture: fixture)
    await controller.refreshAccount(source: .userInitiated)
    let completedCheck = try XCTUnwrap(controller.lastAccountCheck)

    // CKAccountChanged updates the live account state independently. The manual result remains a
    // truthful historical pair instead of combining its old time with this newer snapshot.
    await accountProvider.setSnapshot(.temporarilyUnavailable)
    notificationCenter.post(name: .CKAccountChanged, object: nil)
    try await waitUntil { controller.accountSnapshot == .temporarilyUnavailable }

    XCTAssertEqual(controller.lastAccountCheck, completedCheck)
    XCTAssertEqual(completedCheck.snapshot, .available(fingerprint: "account-a"))
    XCTAssertEqual(controller.statusTitle, "iCloud is temporarily unavailable")
    XCTAssertTrue(controller.statusDetail.contains("iCloud is temporarily unavailable"))
    XCTAssertFalse(controller.statusDetail.contains("manual check verified"))
  }

  func testManualRefreshOverlappingNotificationUsesNewestAccountInBothOrders() async throws {
    for olderCompletesFirst in [true, false] {
      try await verifyAccountNotificationOverlap(
        source: .userInitiated,
        newerSnapshot: .noAccount,
        olderCompletesFirst: olderCompletesFirst
      )
    }
  }

  func testLifecycleRefreshOverlappingNotificationUsesNewestAccountInBothOrders() async throws {
    for olderCompletesFirst in [true, false] {
      try await verifyAccountNotificationOverlap(
        source: .automatic,
        newerSnapshot: .available(fingerprint: "account-b"),
        olderCompletesFirst: olderCompletesFirst
      )
    }
  }

  private func verifyAccountNotificationOverlap(
    source: SippedCloudAccountRefreshSource,
    newerSnapshot: SippedCloudAccountSnapshot,
    olderCompletesFirst: Bool
  ) async throws {
    let fixture = try makeFixture(
      localCans: [], cloudCans: [], ledgerState: .available, activeStore: .cloudV4,
      accountFingerprint: "account-a"
    )
    defer { fixture.cleanUp() }
    let provider = ControlledCloudAccountProvider(
      initialSnapshot: .available(fingerprint: "account-a"), delaysRequests: false
    )
    let center = NotificationCenter()
    let controller = makeController(
      fixture: fixture, accountProvider: provider, leaseStore: FakeCloudSeedLeaseStore(),
      eventObserver: FakeCloudManagedEventObserver(), notificationCenter: center,
      observesAccountChanges: true
    )
    _ = try await prepare(controller, fixture: fixture)
    let baseline = await provider.callCount
    await provider.delayRequests()
    let startedAt = Date.now
    let older = Task { await controller.refreshAccount(source: source) }
    try await provider.waitForRequest(baseline + 1)
    center.post(name: .CKAccountChanged, object: nil)
    try await provider.waitForRequest(baseline + 2)
    if olderCompletesFirst {
      try await provider.complete(baseline + 1, with: .available(fingerprint: "account-a"))
      await older.value
      XCTAssertEqual(controller.state, .available)
      XCTAssertEqual(controller.ledger?.activeStore, .cloudV4)
    }
    try await provider.complete(baseline + 2, with: newerSnapshot)
    try await waitUntil { controller.accountSnapshot == newerSnapshot && controller.state == .paused }
    let pausedLedger = controller.ledger
    if !olderCompletesFirst {
      try await provider.complete(baseline + 1, with: .available(fingerprint: "account-a"))
    }
    await older.value
    // Both the queued subscription and refreshAccount's direct return must retain the latest
    // account and the resulting durable quarantine after the obsolete response settles.
    for _ in 0..<20 { await Task.yield() }
    XCTAssertEqual(controller.accountSnapshot, newerSnapshot)
    XCTAssertEqual(controller.ledger, pausedLedger)
    XCTAssertEqual(controller.ledger?.activeStore, .localV4)
    XCTAssertEqual(controller.ledger?.accountFingerprint, "account-a")
    XCTAssertFalse(controller.isRefreshingAccount)
    XCTAssertNil(fixture.preferencesController.portablePreferencesContainer)
    XCTAssertNil(fixture.layoutController.portablePreferencesContainer)
    if source == .userInitiated {
      let history = try XCTUnwrap(controller.lastAccountCheck)
      XCTAssertEqual(history.snapshot, .available(fingerprint: "account-a"))
      XCTAssertGreaterThanOrEqual(history.completedAt, startedAt)
    } else {
      XCTAssertNil(controller.lastAccountCheck)
    }
    XCTAssertEqual(try fetchCans(at: fixture.localV4StoreURL), [])
    XCTAssertEqual(try fetchCans(at: fixture.cloudV4StoreURL), [])
  }

  func testSupersededUnavailableOrDifferentAccountCannotQuarantineCurrentStore() async throws {
    for obsolete in [
      SippedCloudAccountSnapshot.noAccount, .restricted, .available(fingerprint: "account-b")
    ] {
      let fixture = try makeFixture(
        localCans: [], cloudCans: [], ledgerState: .available, activeStore: .cloudV4,
        accountFingerprint: "account-a"
      )
      defer { fixture.cleanUp() }
      let provider = ControlledCloudAccountProvider(
        initialSnapshot: .available(fingerprint: "account-a"), delaysRequests: false
      )
      let center = NotificationCenter()
      let controller = makeController(
        fixture: fixture, accountProvider: provider, leaseStore: FakeCloudSeedLeaseStore(),
        eventObserver: FakeCloudManagedEventObserver(), notificationCenter: center,
        observesAccountChanges: true
      )
      _ = try await prepare(controller, fixture: fixture)
      let mountedContainer = fixture.preferencesController.portablePreferencesContainer
      let baseline = await provider.callCount
      await provider.delayRequests()
      let older = Task { await controller.refreshAccount(source: .userInitiated) }
      try await provider.waitForRequest(baseline + 1)
      center.post(name: .CKAccountChanged, object: nil)
      try await provider.waitForRequest(baseline + 2)
      try await provider.complete(baseline + 2, with: .available(fingerprint: "account-a"))
      // Wait for the notification publication before releasing its obsolete predecessor.
      for _ in 0..<20 { await Task.yield() }
      try await provider.complete(baseline + 1, with: obsolete)
      await older.value
      for _ in 0..<20 { await Task.yield() }
      XCTAssertEqual(controller.accountSnapshot, .available(fingerprint: "account-a"))
      XCTAssertEqual(controller.state, .available)
      XCTAssertEqual(controller.ledger?.activeStore, .cloudV4)
      XCTAssertNil(controller.ledger?.pauseReason)
      XCTAssertTrue(fixture.preferencesController.portablePreferencesContainer === mountedContainer)
      XCTAssertTrue(fixture.layoutController.portablePreferencesContainer === mountedContainer)
      XCTAssertEqual(controller.lastAccountCheck?.snapshot, obsolete)
    }
  }

  func testLaunchWaitsForSupersedingNotificationWithoutFalseCancellation() async throws {
    for olderCompletesFirst in [true, false] {
      let fixture = try makeFixture(
        localCans: [], cloudCans: [], ledgerState: .available, activeStore: .cloudV4,
        accountFingerprint: "account-a"
      )
      defer { fixture.cleanUp() }
      let provider = ControlledCloudAccountProvider()
      let center = NotificationCenter()
      let controller = makeController(
        fixture: fixture, accountProvider: provider, leaseStore: FakeCloudSeedLeaseStore(),
        eventObserver: FakeCloudManagedEventObserver(), notificationCenter: center,
        observesAccountChanges: true
      )
      let launch = Task { try await prepare(controller, fixture: fixture) }
      try await provider.waitForRequest(1)
      center.post(name: .CKAccountChanged, object: nil)
      try await provider.waitForRequest(2)
      if olderCompletesFirst {
        try await provider.complete(1, with: .noAccount)
      }
      try await provider.complete(2, with: .available(fingerprint: "account-a"))
      if !olderCompletesFirst {
        try await provider.complete(1, with: .noAccount)
      }
      let result = try await launch.value
      // Supersession is not cancellation or sign-out. The verified cloud replica remains selected.
      XCTAssertFalse(result.isHydrating)
      XCTAssertEqual(controller.state, .available)
      XCTAssertEqual(controller.ledger?.activeStore, .cloudV4)
      XCTAssertNil(controller.ledger?.pauseReason)
      XCTAssertEqual(controller.accountSnapshot, .available(fingerprint: "account-a"))
      let calls = await provider.callCount
      XCTAssertEqual(calls, 2)
    }
  }

  func testCancelledManualRefreshClearsProgressWithoutRecordingOrApplyingReply() async throws {
    let provider = ControlledCloudAccountProvider()
    let monitor = SippedCloudAccountMonitor(provider: provider, observesAccountChanges: false)
    let controller = SippedCloudAdoptionController(
      accountMonitor: monitor, seedLeaseStore: FakeCloudSeedLeaseStore(),
      eventObserver: FakeCloudManagedEventObserver(), notificationCenter: NotificationCenter()
    )
    let check = Task { await controller.refreshAccount(source: .userInitiated) }
    try await provider.waitForRequest(1)
    XCTAssertTrue(controller.isRefreshingAccount)
    check.cancel()
    try await provider.complete(1, with: .available(fingerprint: "cancelled"))
    await check.value
    XCTAssertFalse(controller.isRefreshingAccount)
    XCTAssertFalse(controller.isPerformingCloudAction)
    XCTAssertNil(controller.lastAccountCheck)
    XCTAssertEqual(controller.accountSnapshot, .couldNotDetermine)
    XCTAssertEqual(monitor.snapshot, .couldNotDetermine)
  }

  func testAdoptionWaitsForNewestAccountBeforeClaimingLeaseInBothOrders() async throws {
    for olderCompletesFirst in [true, false] {
      let fixture = try makeFixture(localCans: [])
      defer { fixture.cleanUp() }
      let provider = ControlledCloudAccountProvider(
        initialSnapshot: .available(fingerprint: "account-a"), delaysRequests: false
      )
      let center = NotificationCenter()
      let leases = FakeCloudSeedLeaseStore()
      let controller = makeController(
        fixture: fixture, accountProvider: provider, leaseStore: leases,
        eventObserver: FakeCloudManagedEventObserver(), notificationCenter: center,
        observesAccountChanges: true
      )
      _ = try await prepare(controller, fixture: fixture)
      controller.requestAuthorityConfirmation()
      let baseline = await provider.callCount
      await provider.delayRequests()
      controller.confirmThisDeviceIsAuthoritative()
      try await provider.waitForRequest(baseline + 1)
      center.post(name: .CKAccountChanged, object: nil)
      try await provider.waitForRequest(baseline + 2)
      if olderCompletesFirst {
        try await provider.complete(baseline + 1, with: .noAccount)
        for _ in 0..<20 { await Task.yield() }
        let report = await leases.report()
        XCTAssertEqual(report.claimCount, 0)
        XCTAssertTrue(controller.isPerformingAction)
      }
      await provider.resumeAutomaticReplies()
      try await provider.complete(baseline + 2, with: .available(fingerprint: "account-a"))
      if !olderCompletesFirst {
        try await provider.complete(baseline + 1, with: .noAccount)
      }
      try await waitUntilIdle(controller)
      // The stale sign-out neither cancels setup nor authorises it. The latest account is bound
      // before claiming the lease, and normal later copy/export checks still complete.
      let report = await leases.report()
      XCTAssertEqual(report.claimCount, 1)
      XCTAssertEqual(report.lease?.state, .verified)
      XCTAssertEqual(controller.state, .available)
      XCTAssertEqual(controller.ledger?.activeStore, .cloudV4)
      XCTAssertEqual(controller.ledger?.accountFingerprint, "account-a")
      XCTAssertNil(controller.ledger?.pauseReason)
    }
  }

  func testAccountFingerprintChangePausesWithoutCopyingIntoTheNewAccount() async throws {
    let fixture = try makeFixture(
      localCans: [
        CanSeed(
          syncID: UUID(uuidString: "40000000-0000-4000-8000-000000000001")!,
          backupID: UUID(uuidString: "40000000-0000-4000-8000-000000000002")!,
          name: "Account A local can"
        )
      ]
    )
    defer { fixture.cleanUp() }
    let accountProvider = FakeCloudAccountProvider(
      snapshot: .available(fingerprint: "account-a")
    )
    let leaseStore = FakeCloudSeedLeaseStore()
    let eventObserver = FakeCloudManagedEventObserver(blocking: [.setup])
    let controller = makeController(
      fixture: fixture,
      accountProvider: accountProvider,
      leaseStore: leaseStore,
      eventObserver: eventObserver
    )

    _ = try await prepare(controller, fixture: fixture)
    controller.requestAuthorityConfirmation()
    controller.confirmThisDeviceIsAuthoritative()
    try await waitUntil { eventObserver.waitedTypes.contains(.setup) }
    XCTAssertEqual(controller.ledger?.accountFingerprint, "account-a")

    // The changed fingerprint is handled while setup is waiting, before any content copy. This
    // models a sign-out/sign-in race and proves Sipped never carries account A's seed into B.
    await accountProvider.setSnapshot(.available(fingerprint: "account-b"))
    await controller.refreshAccount()
    try await waitUntilIdle(controller)

    let report = await leaseStore.report()
    XCTAssertEqual(controller.state, .paused)
    XCTAssertEqual(controller.ledger?.pauseReason, .accountChanged)
    XCTAssertEqual(controller.ledger?.activeStore, .localV4)
    XCTAssertEqual(controller.ledger?.accountFingerprint, "account-a")
    XCTAssertEqual(report.markedStates, [])
    XCTAssertNotEqual(report.lease?.state, .verified)
    XCTAssertEqual(try fetchCans(at: fixture.cloudV4StoreURL), [])
  }

  func testHeldVerifiedLeaseHydratesCloudBeforeReviewingIndependentLocalData() async throws {
    let localCan = CanSeed(
      syncID: UUID(uuidString: "50000000-0000-4000-8000-000000000001")!,
      backupID: UUID(uuidString: "50000000-0000-4000-8000-000000000002")!,
      name: "Independent local can"
    )
    let cloudCan = CanSeed(
      syncID: UUID(uuidString: "50000000-0000-4000-8000-000000000003")!,
      backupID: UUID(uuidString: "50000000-0000-4000-8000-000000000004")!,
      name: "Existing cloud can"
    )
    let fixture = try makeFixture(
      localCans: [localCan],
      cloudCans: [cloudCan],
      hasIndependentLocalData: true
    )
    defer { fixture.cleanUp() }
    let heldLease = SippedCloudSeedLease(
      operationID: UUID(uuidString: "50000000-0000-4000-8000-000000000099")!,
      sourceVerificationHash: try XCTUnwrap(fixture.cloudVerification).combinedHash,
      state: .verified,
      createdAt: fixture.fixedDate,
      updatedAt: fixture.fixedDate.addingTimeInterval(20)
    )
    let accountProvider = FakeCloudAccountProvider(
      snapshot: .available(fingerprint: "account-a")
    )
    let leaseStore = FakeCloudSeedLeaseStore(lease: heldLease)
    let eventObserver = FakeCloudManagedEventObserver()
    let controller = makeController(
      fixture: fixture,
      accountProvider: accountProvider,
      leaseStore: leaseStore,
      eventObserver: eventObserver
    )

    let launch = try await prepare(controller, fixture: fixture)

    // A verified marker owned by the first device selects cloud as the primary replica. The
    // second device's graph remains untouched in local V4 until the separate review API is used.
    XCTAssertEqual(controller.state, .additionalLocalData)
    XCTAssertEqual(controller.ledger?.activeStore, .cloudV4)
    XCTAssertTrue(controller.ledger?.hasIndependentLocalData == true)
    let report = await leaseStore.report()
    XCTAssertEqual(report.claimCount, 0)
    XCTAssertEqual(eventObserver.waitedTypes, [])
    XCTAssertEqual(try fetchCans(from: launch.container).map(\.syncID), [cloudCan.syncID])
    XCTAssertEqual(
      try fetchCans(at: fixture.localV4StoreURL).map(\.syncID),
      [localCan.syncID],
      "Automatic discovery must preserve the independent local replica for review"
    )
    XCTAssertEqual(
      try fetchCans(at: fixture.cloudV4StoreURL).map(\.syncID),
      [cloudCan.syncID],
      "Hydration must not upload held-back local records"
    )

    controller.prepareAdditionalLocalDataReview()
    let review = try XCTUnwrap(controller.additionalLocalDataReview)
    XCTAssertEqual(review.canCount, 1)
    XCTAssertEqual(review.overlappingSyncIDCount, 0)
    XCTAssertTrue(review.canAddDistinctContent)
    XCTAssertEqual(controller.state, .additionalLocalData)
  }

  func testHydrationCheckpointAcceptsReconciledChangedSnapshotAfterSuccessfulImport() async throws {
    let cloudCan = CanSeed(
      syncID: UUID(uuidString: "51000000-0000-4000-8000-000000000001")!,
      backupID: UUID(uuidString: "51000000-0000-4000-8000-000000000002")!,
      name: "Imported before restart"
    )
    let fixture = try makeFixture(
      localCans: [],
      cloudCans: [cloudCan],
      ledgerState: .waitingForInitialHydration,
      accountFingerprint: "account-a"
    )
    defer { fixture.cleanUp() }
    let hydrationCheckpoint = Date(
      timeIntervalSince1970: floor(Date.now.timeIntervalSince1970) - 10
    )
    let recordedImport = SippedCloudManagedEventEvidence(
      type: .import,
      startedAt: hydrationCheckpoint.addingTimeInterval(1),
      endedAt: hydrationCheckpoint.addingTimeInterval(2),
      succeeded: true,
      errorDescription: nil
    )
    let ledgerStore = try SippedCloudAdoptionLedgerStore(
      directoryURL: fixture.adoptionDirectoryURL
    )
    var interruptedLedger = try XCTUnwrap(try ledgerStore.read())
    interruptedLedger.hydrationCheckpointAt = hydrationCheckpoint
    try ledgerStore.write(interruptedLedger)
    let localVerification = try XCTUnwrap(interruptedLedger.expectedVerification)
    let verifiedLease = SippedCloudSeedLease(
      operationID: UUID(uuidString: "51000000-0000-4000-8000-000000000099")!,
      sourceVerificationHash: localVerification.combinedHash,
      state: .verified,
      createdAt: fixture.fixedDate,
      updatedAt: fixture.fixedDate.addingTimeInterval(10)
    )
    let eventObserver = FakeCloudManagedEventObserver(
      recordedEvents: [recordedImport],
      synthesizesWaitSuccess: false
    )
    let accountProvider = FakeCloudAccountProvider(
      snapshot: .available(fingerprint: "account-a")
    )
    let controller = makeController(
      fixture: fixture,
      accountProvider: accountProvider,
      leaseStore: FakeCloudSeedLeaseStore(lease: verifiedLease),
      eventObserver: eventObserver
    )

    // #151 classifies a complete evolved replica after a successful managed import. It does not
    // require the immutable seed hash or use a quiet-time guess.
    let launch = try await prepare(controller, fixture: fixture)
    XCTAssertEqual(controller.state, .available)
    XCTAssertEqual(controller.ledger?.activeStore, .cloudV4)
    XCTAssertTrue(eventObserver.eventQueryDates.contains(hydrationCheckpoint))
    XCTAssertEqual(eventObserver.waitedTypes, [])
    XCTAssertEqual(eventObserver.synthesizedWaitCount, 0)
    XCTAssertEqual(controller.lastSuccessfulCloudTransferAt, recordedImport.endedAt)
    XCTAssertEqual(try fetchCans(from: launch.container).map(\.syncID), [cloudCan.syncID])
  }

  func testInterruptedSeedRejectsAChangedFrozenLocalSourceBeforeLeaseAccess() async throws {
    let fixture = try makeFixture(
      localCans: [
        CanSeed(
          syncID: UUID(uuidString: "60000000-0000-4000-8000-000000000001")!,
          backupID: UUID(uuidString: "60000000-0000-4000-8000-000000000002")!,
          name: "Frozen source"
        )
      ],
      ledgerState: .seeding,
      authorityConfirmed: true,
      accountFingerprint: "account-a"
    )
    defer { fixture.cleanUp() }
    let frozenLedger = try XCTUnwrap(
      try SippedCloudAdoptionLedgerStore(
        directoryURL: fixture.adoptionDirectoryURL
      ).read()
    )
    do {
      let local = try SippedStoreConfiguration.makeV4LocalApplicationContainer(
        at: fixture.localV4StoreURL
      )
      let can = try XCTUnwrap(
        try local.mainContext.fetch(FetchDescriptor<SippedSchemaV4.Can>()).first
      )
      can.name = "Changed after lease claim"
      can.recordMutation(at: fixture.fixedDate.addingTimeInterval(30))
      try local.mainContext.save()
    }
    let accountProvider = FakeCloudAccountProvider(
      snapshot: .available(fingerprint: "account-a")
    )
    let leaseStore = FakeCloudSeedLeaseStore()
    let controller = makeController(
      fixture: fixture,
      accountProvider: accountProvider,
      leaseStore: leaseStore,
      eventObserver: FakeCloudManagedEventObserver()
    )

    _ = try await prepare(controller, fixture: fixture)

    XCTAssertEqual(controller.state, .paused)
    XCTAssertEqual(controller.ledger?.pauseReason, .verificationFailed)
    XCTAssertEqual(controller.ledger?.activeStore, .localV4)
    XCTAssertEqual(
      controller.ledger?.expectedVerification,
      frozenLedger.expectedVerification,
      "A resume must not replace the lease-bound source hash with current local values"
    )
    let report = await leaseStore.report()
    XCTAssertEqual(report.claimCount, 0)
  }

  func testInterruptedSeedRejectsPortableEditsOutsideSwiftData() async throws {
    let fixture = try makeFixture(
      localCans: [],
      ledgerState: .seeding,
      authorityConfirmed: true,
      accountFingerprint: "account-a"
    )
    defer { fixture.cleanUp() }
    fixture.defaults.set("ocean", forKey: SippedAppTheme.storageKey)
    let leaseStore = FakeCloudSeedLeaseStore()
    let controller = makeController(
      fixture: fixture,
      accountProvider: FakeCloudAccountProvider(
        snapshot: .available(fingerprint: "account-a")
      ),
      leaseStore: leaseStore,
      eventObserver: FakeCloudManagedEventObserver()
    )

    _ = try await prepare(controller, fixture: fixture)

    XCTAssertEqual(controller.state, .paused)
    XCTAssertEqual(controller.ledger?.pauseReason, .verificationFailed)
    XCTAssertTrue(
      controller.ledger?.failureMessage?.contains(
        "local source changed while iCloud setup was in progress"
      ) == true
    )
    let report = await leaseStore.report()
    XCTAssertEqual(report.claimCount, 0)
  }

  func testConfirmedSignOutAfterCutoverRestoresLocalPortablePreferences() async throws {
    let localCan = CanSeed(
      syncID: UUID(uuidString: "70000000-0000-4000-8000-000000000001")!,
      backupID: UUID(uuidString: "70000000-0000-4000-8000-000000000002")!,
      name: "Preserved after sign-out"
    )
    let fixture = try makeFixture(localCans: [localCan])
    defer { fixture.cleanUp() }
    let accountProvider = FakeCloudAccountProvider(
      snapshot: .available(fingerprint: "account-a")
    )
    let controller = makeController(
      fixture: fixture,
      accountProvider: accountProvider,
      leaseStore: FakeCloudSeedLeaseStore(),
      eventObserver: FakeCloudManagedEventObserver()
    )

    _ = try await prepare(controller, fixture: fixture)
    controller.requestAuthorityConfirmation()
    controller.confirmThisDeviceIsAuthoritative()
    try await waitUntilIdle(controller)
    XCTAssertEqual(controller.state, .available)

    // Model a portable value received or edited while the cloud replica is mounted. Confirmed
    // sign-out must quarantine that store and restore the original local projection as one unit.
    fixture.defaults.set("ocean", forKey: SippedAppTheme.storageKey)
    await accountProvider.setSnapshot(.noAccount)
    await controller.refreshAccount()

    XCTAssertEqual(controller.state, .paused)
    XCTAssertEqual(controller.ledger?.pauseReason, .cloudUnavailable)
    XCTAssertEqual(controller.ledger?.activeStore, .localV4)
    XCTAssertNil(fixture.defaults.object(forKey: SippedAppTheme.storageKey))
    XCTAssertEqual(try fetchCans(at: fixture.localV4StoreURL), [localCan])
    XCTAssertEqual(try fetchCans(at: fixture.cloudV4StoreURL), [localCan])
  }

  func testOfflineAdoptedLaunchUsesCompleteCachedCloudReplica() async throws {
    let sharedCan = CanSeed(
      syncID: UUID(uuidString: "71000000-0000-4000-8000-000000000001")!,
      backupID: UUID(uuidString: "71000000-0000-4000-8000-000000000002")!,
      name: "Readable offline"
    )
    let fixture = try makeFixture(localCans: [sharedCan])
    defer { fixture.cleanUp() }
    let seedingAccountProvider = FakeCloudAccountProvider(
      snapshot: .available(fingerprint: "account-a")
    )
    var seedingController: SippedCloudAdoptionController? = makeController(
      fixture: fixture,
      accountProvider: seedingAccountProvider,
      leaseStore: FakeCloudSeedLeaseStore(),
      eventObserver: FakeCloudManagedEventObserver()
    )
    _ = try await prepare(try XCTUnwrap(seedingController), fixture: fixture)
    seedingController?.requestAuthorityConfirmation()
    seedingController?.confirmThisDeviceIsAuthoritative()
    try await waitUntilIdle(try XCTUnwrap(seedingController))
    XCTAssertEqual(seedingController?.state, .available)
    seedingController = nil

    let offlineController = makeController(
      fixture: fixture,
      accountProvider: FakeCloudAccountProvider(snapshot: .temporarilyUnavailable),
      leaseStore: FakeCloudSeedLeaseStore(),
      eventObserver: FakeCloudManagedEventObserver()
    )
    let launch = try await prepare(offlineController, fixture: fixture)

    XCTAssertEqual(offlineController.state, .available)
    XCTAssertEqual(offlineController.accountSnapshot, .temporarilyUnavailable)
    XCTAssertEqual(offlineController.ledger?.activeStore, .cloudV4)
    XCTAssertEqual(try fetchCans(from: launch.container), [sharedCan])
  }

  func testSavedNewBrandSurvivesManagedImportAndCloudRelaunch() async throws {
    let fixture = try makeFixture(
      localCans: [], cloudCans: [], ledgerState: .available,
      accountFingerprint: "account-a"
    )
    defer { fixture.cleanUp() }
    let ledgerStore = try SippedCloudAdoptionLedgerStore(
      directoryURL: fixture.adoptionDirectoryURL
    )
    var ledger = try XCTUnwrap(try ledgerStore.read())
    ledger.activeStore = .cloudV4
    try ledgerStore.write(ledger)
    let events = FakeCloudManagedEventObserver()
    let controller = makeController(
      fixture: fixture,
      accountProvider: FakeCloudAccountProvider(snapshot: .available(fingerprint: "account-a")),
      leaseStore: FakeCloudSeedLeaseStore(), eventObserver: events
    )
    let launch = try await prepare(controller, fixture: fixture)
    let source = fixture.preferencesController.document
    var draft = source
    let brandID = try draft.addBrand(UserBrandDraft(name: "Saved new brand"))
    draft.setStartupMode(.lastDestination)
    try fixture.preferencesController.commit(draft, expectedSource: source)
    let savedPortable = try SippedV4PortablePreferencesSnapshot.capture(from: launch.container)

    // Save Changes must update the same managed records that the next import and launch project
    // back into the settings file; otherwise an unrelated successful import erases this brand.
    let evidence = SippedCloudManagedEventEvidence(
      type: .import, startedAt: fixture.fixedDate.addingTimeInterval(20),
      endedAt: fixture.fixedDate.addingTimeInterval(21), succeeded: true,
      errorDescription: nil
    )
    events.emit(evidence)
    try await waitUntil { controller.ledger?.lastCloudActivityAt == evidence.endedAt }
    XCTAssertEqual(
      fixture.preferencesController.document.preference(for: brandID)?.displayName,
      "Saved new brand"
    )
    XCTAssertTrue(try SippedV4PortablePreferencesSnapshot.capture(from: launch.container)
      .brands.contains { $0.preference.id == brandID })
    XCTAssertEqual(fixture.preferencesController.document.startupMode, .lastDestination)
    XCTAssertEqual(
      try SippedV4PortablePreferencesSnapshot.capture(from: launch.container), savedPortable
    )

    // Reopen through the production adoption path, including its cached-cloud hydration step.
    let relaunched = makeController(
      fixture: fixture,
      accountProvider: FakeCloudAccountProvider(snapshot: .temporarilyUnavailable),
      leaseStore: FakeCloudSeedLeaseStore(), eventObserver: FakeCloudManagedEventObserver()
    )
    _ = try await prepare(relaunched, fixture: fixture)
    fixture.preferencesController.reload()
    XCTAssertEqual(
      fixture.preferencesController.document.preference(for: brandID)?.displayName,
      "Saved new brand"
    )
  }

  func testSavedFridgeOrderSurvivesManagedImportAndCloudRelaunch() async throws {
    let fixture = try makeFixture(
      localCans: [], cloudCans: [], ledgerState: .available, activeStore: .cloudV4,
      accountFingerprint: "account-a"
    )
    defer { fixture.cleanUp() }
    let events = FakeCloudManagedEventObserver()
    let controller = makeController(
      fixture: fixture,
      accountProvider: FakeCloudAccountProvider(snapshot: .available(fingerprint: "account-a")),
      leaseStore: FakeCloudSeedLeaseStore(), eventObserver: events
    )
    let launch = try await prepare(controller, fixture: fixture)
    var preferences = fixture.preferencesController.document
    preferences.setEnabled(true, for: .redBull)
    preferences.setVisibleInFridge(true, for: .redBull)
    try fixture.preferencesController.commit(preferences)
    let source = fixture.layoutController.document
    let reordered = FridgeLayoutDocument(placements: [
      FridgePlacement(brandIDRaw: BrandID.redBull.rawValue, shelf: 0, slot: 0),
      FridgePlacement(brandIDRaw: BrandID.monsterEnergy.rawValue, shelf: 0, slot: 1),
    ])

    // A drag changes only the layout. Done must persist it even when the brand draft is unchanged.
    try FridgeEditingCoordinator.commit(
      preferencesDraft: preferences, layoutDraft: reordered,
      expectedPreferences: preferences, expectedLayout: source,
      preferencesController: fixture.preferencesController, layoutController: fixture.layoutController
    )
    let saved = try SippedV4PortablePreferencesSnapshot.capture(from: launch.container)
    XCTAssertEqual(
      try JSONDecoder().decode([FridgePlacement].self, from: saved.layout.placementsData),
      reordered.placements
    )

    // An unrelated managed import used to hydrate the old layout over the successful local save.
    let evidence = SippedCloudManagedEventEvidence(
      type: .import, startedAt: fixture.fixedDate.addingTimeInterval(20),
      endedAt: fixture.fixedDate.addingTimeInterval(21), succeeded: true,
      errorDescription: nil
    )
    events.emit(evidence)
    try await waitUntil { controller.ledger?.lastCloudActivityAt == evidence.endedAt }
    XCTAssertEqual(fixture.layoutController.document, reordered)
    XCTAssertEqual(try SippedV4PortablePreferencesSnapshot.capture(from: launch.container), saved)

    // Reopen the on-disk replica through cached-cloud launch, then reload the projected JSON.
    let relaunched = makeController(
      fixture: fixture,
      accountProvider: FakeCloudAccountProvider(snapshot: .temporarilyUnavailable),
      leaseStore: FakeCloudSeedLeaseStore(), eventObserver: FakeCloudManagedEventObserver()
    )
    let reopened = try await prepare(relaunched, fixture: fixture)
    fixture.layoutController.reload(defaultDocument: source)
    XCTAssertEqual(fixture.layoutController.document, reordered)
    XCTAssertEqual(try SippedV4PortablePreferencesSnapshot.capture(from: reopened.container), saved)
  }

  func testCloudRelaunchRepairsInterruptedPortableProjection() async throws {
    let fixture = try makeFixture(
      localCans: [],
      cloudCans: [],
      ledgerState: .available,
      accountFingerprint: "account-a"
    )
    defer { fixture.cleanUp() }
    let ledgerStore = try SippedCloudAdoptionLedgerStore(
      directoryURL: fixture.adoptionDirectoryURL
    )
    var cutoverLedger = try XCTUnwrap(try ledgerStore.read())
    cutoverLedger.activeStore = .cloudV4
    try ledgerStore.write(cutoverLedger)

    // Build a cloud-only theme value, then remove it from UserDefaults to model termination after
    // the ledger selected cloud V4 but before its portable projection completed.
    fixture.defaults.set("ocean", forKey: SippedAppTheme.storageKey)
    let cloudPortable = try SippedV4PortablePreferencesSnapshot.capture(
      preferences: fixture.preferencesController.document,
      layout: fixture.layoutController.document,
      defaults: fixture.defaults,
      migrationDate: fixture.fixedDate
    )
    let cloud = try SippedStoreConfiguration.makeV4RecoveryContainer(
      at: fixture.cloudV4StoreURL
    )
    _ = try SippedV4PortablePreferencesCopy.copy(cloudPortable, to: cloud)
    fixture.defaults.removeObject(forKey: SippedAppTheme.storageKey)

    let controller = makeController(
      fixture: fixture,
      accountProvider: FakeCloudAccountProvider(
        snapshot: .available(fingerprint: "account-a")
      ),
      leaseStore: FakeCloudSeedLeaseStore(),
      eventObserver: FakeCloudManagedEventObserver()
    )
    _ = try await prepare(controller, fixture: fixture)

    XCTAssertEqual(controller.state, .available)
    XCTAssertEqual(controller.ledger?.activeStore, .cloudV4)
    XCTAssertEqual(fixture.defaults.string(forKey: SippedAppTheme.storageKey), "ocean")
  }

  func testInterruptedLocalRestoreReappliesPortableBeforeCompleting() async throws {
    let fixture = try makeFixture(
      localCans: [],
      cloudCans: [],
      ledgerState: .restoringPreviousLocal,
      accountFingerprint: "account-a"
    )
    defer { fixture.cleanUp() }
    let ledgerStore = try SippedCloudAdoptionLedgerStore(
      directoryURL: fixture.adoptionDirectoryURL
    )
    var interruptedLedger = try XCTUnwrap(try ledgerStore.read())
    interruptedLedger.activeStore = .cloudV4
    try ledgerStore.write(interruptedLedger)
    fixture.defaults.set("ocean", forKey: SippedAppTheme.storageKey)
    let controller = makeController(
      fixture: fixture,
      accountProvider: FakeCloudAccountProvider(snapshot: .temporarilyUnavailable),
      leaseStore: FakeCloudSeedLeaseStore(),
      eventObserver: FakeCloudManagedEventObserver()
    )

    // restoringPreviousLocal is the durable compensation marker. Relaunch must restore the local
    // portable projection before publishing localOnly, even when no iCloud account is reachable.
    _ = try await prepare(controller, fixture: fixture)

    XCTAssertEqual(controller.state, .localOnly)
    XCTAssertEqual(controller.ledger?.activeStore, .localV4)
    XCTAssertNil(fixture.defaults.object(forKey: SippedAppTheme.storageKey))
  }

  func testOfflineFirstLaunchRetriesDiscoveryAndHoldsNewerLocalEditForReview() async throws {
    let localCan = CanSeed(
      syncID: UUID(uuidString: "71100000-0000-4000-8000-000000000001")!,
      backupID: UUID(uuidString: "71100000-0000-4000-8000-000000000002")!,
      name: "Edited while offline"
    )
    let cloudCan = CanSeed(
      syncID: UUID(uuidString: "71100000-0000-4000-8000-000000000003")!,
      backupID: UUID(uuidString: "71100000-0000-4000-8000-000000000004")!,
      name: "Existing private record"
    )
    let fixture = try makeFixture(localCans: [], cloudCans: [cloudCan])
    defer { fixture.cleanUp() }
    let verifiedLease = SippedCloudSeedLease(
      operationID: UUID(uuidString: "71100000-0000-4000-8000-000000000099")!,
      sourceVerificationHash: try XCTUnwrap(fixture.cloudVerification).combinedHash,
      state: .verified,
      createdAt: fixture.fixedDate,
      updatedAt: fixture.fixedDate.addingTimeInterval(10)
    )
    let accountProvider = FakeCloudAccountProvider(snapshot: .temporarilyUnavailable)
    let leaseStore = FakeCloudSeedLeaseStore(lease: verifiedLease)
    let controller = makeController(
      fixture: fixture,
      accountProvider: accountProvider,
      leaseStore: leaseStore,
      eventObserver: FakeCloudManagedEventObserver()
    )

    let launch = try await prepare(controller, fixture: fixture)
    XCTAssertEqual(controller.state, .localOnly)
    XCTAssertEqual(controller.ledger?.activeStore, .localV4)
    let originalSafetyHash = controller.ledger?.safetyBackup?.sourceVerificationHash

    // This edit occurs after the inconclusive offline discovery attempt. The automatic online
    // retry must recapture local V4 and hold the record back instead of uploading it to the cloud.
    launch.container.mainContext.insert(
      SippedSchemaV4.Can(
        syncID: localCan.syncID,
        backupID: localCan.backupID,
        createdAt: fixture.fixedDate,
        updatedAt: fixture.fixedDate,
        name: localCan.name,
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        photoRevision: localCan.syncID,
        dateAdded: fixture.fixedDate,
        flavourTagRecords: [],
        editionTagRecords: [],
        specialTagRecords: []
      )
    )
    try launch.container.mainContext.save()
    let editedLocalVerification = try SippedV4AdoptionSnapshot.capture(
      from: launch.container
    ).verification
    await accountProvider.setSnapshot(.available(fingerprint: "account-a"))
    await controller.refreshAccount()
    try await waitUntilIdle(controller)

    let report = await leaseStore.report()
    XCTAssertEqual(controller.state, .additionalLocalData)
    XCTAssertEqual(controller.ledger?.activeStore, .cloudV4)
    XCTAssertTrue(controller.ledger?.hasIndependentLocalData == true)
    XCTAssertEqual(report.claimCount, 0)
    XCTAssertNotEqual(
      controller.ledger?.safetyBackup?.sourceVerificationHash,
      originalSafetyHash
    )
    XCTAssertEqual(
      controller.ledger?.safetyBackup?.sourceVerificationHash,
      editedLocalVerification.combinedHash,
      "The held-back local edit must receive its own verified current-v13 recovery archive"
    )
    XCTAssertNotNil(controller.safetyBackupURL)
    XCTAssertEqual(try fetchCans(at: fixture.localV4StoreURL), [localCan])
    XCTAssertEqual(
      try fetchCans(at: fixture.cloudV4StoreURL),
      [cloudCan],
      "Discovery must not upload the local edit before explicit review"
    )
  }

  func testReviewedSecondDeviceImportResumesAfterContentTransaction() async throws {
    let localCan = CanSeed(
      syncID: UUID(uuidString: "72000000-0000-4000-8000-000000000001")!,
      backupID: UUID(uuidString: "72000000-0000-4000-8000-000000000002")!,
      name: "Approved local addition"
    )
    let cloudCan = CanSeed(
      syncID: UUID(uuidString: "72000000-0000-4000-8000-000000000003")!,
      backupID: UUID(uuidString: "72000000-0000-4000-8000-000000000004")!,
      name: "Existing private record"
    )
    let fixture = try makeFixture(
      localCans: [localCan],
      cloudCans: [cloudCan],
      ledgerState: .additionalLocalData,
      accountFingerprint: "account-a",
      hasIndependentLocalData: true
    )
    defer { fixture.cleanUp() }
    let local = try SippedStoreConfiguration.makeV4LocalApplicationContainer(
      at: fixture.localV4StoreURL
    )
    let reviewedSnapshot = try SippedV4AdoptionSnapshot.capture(from: local)
    let cloud = try SippedStoreConfiguration.makeV4RecoveryContainer(
      at: fixture.cloudV4StoreURL
    )
    _ = try SippedV3ToV4Copy.copy(
      reviewedSnapshot.content,
      to: cloud,
      existingRecordPolicy: .insertOnly
    )
    try SippedV3ToV4Copy.verifyExactSubset(reviewedSnapshot.content, in: cloud)

    // This ledger state models termination after the approved content transaction committed but
    // before the controller could publish completion.
    let ledgerStore = try SippedCloudAdoptionLedgerStore(
      directoryURL: fixture.adoptionDirectoryURL
    )
    var interrupted = try XCTUnwrap(try ledgerStore.read())
    interrupted.activeStore = .cloudV4
    interrupted.reviewedLocalImportVerification = reviewedSnapshot.verification
    interrupted.reviewedLocalImportReplacesPortable = false
    interrupted.reviewedLocalImportStartedAt = fixture.fixedDate.addingTimeInterval(30)
    interrupted.reviewedLocalContentWrittenAt = fixture.fixedDate.addingTimeInterval(31)
    try ledgerStore.write(interrupted)

    let controller = makeController(
      fixture: fixture,
      accountProvider: FakeCloudAccountProvider(
        snapshot: .available(fingerprint: "account-a")
      ),
      leaseStore: FakeCloudSeedLeaseStore(),
      eventObserver: FakeCloudManagedEventObserver()
    )
    _ = try await prepare(controller, fixture: fixture)
    controller.prepareAdditionalLocalDataReview()
    let review = try XCTUnwrap(controller.additionalLocalDataReview)
    XCTAssertTrue(review.resumesInterruptedImport)
    XCTAssertTrue(review.canAddDistinctContent)
    XCTAssertEqual(review.overlappingSyncIDCount, 1)

    controller.importReviewedAdditionalLocalData(replacingPortablePreferences: false)
    try await waitUntilIdle(controller)

    XCTAssertEqual(controller.state, .available)
    XCTAssertFalse(controller.ledger?.hasIndependentLocalData == true)
    XCTAssertNil(controller.ledger?.reviewedLocalImportVerification)
    XCTAssertEqual(
      try fetchCans(at: fixture.cloudV4StoreURL),
      [localCan, cloudCan].sorted { $0.syncID.uuidString < $1.syncID.uuidString }
    )
  }

  // MARK: - Fixtures

  func testSavedShelvesSurviveManagedImportRelaunchAndAccountChange() async throws {
    let fixture = try makeFixture(localCans: [], cloudCans: [], ledgerState: .available,
      activeStore: .cloudV4, accountFingerprint: "account-a", usesCurrentSchema: true)
    defer { fixture.cleanUp() }
    let provider = FakeCloudAccountProvider(snapshot: .available(fingerprint: "account-a"))
    let events = FakeCloudManagedEventObserver()
    let controller = makeController(fixture: fixture, accountProvider: provider,
      leaseStore: FakeCloudSeedLeaseStore(), eventObserver: events)
    let launch = try await prepare(controller, fixture: fixture)
    let shelf = SmartShelfDefinition(id: UUID(), name: "Account A shelf", order: 0,
      criteriaData: try SmartShelfCriteria(scope: .allEnabled, query: "private query").encoded())
    try SmartShelfStore.save(shelf, in: launch.container.mainContext)
    let savedRows = try SmartShelfStore.rows(in: ModelContext(launch.container))
    let evidence = SippedCloudManagedEventEvidence(type: .import,
      startedAt: fixture.fixedDate.addingTimeInterval(20), endedAt: fixture.fixedDate.addingTimeInterval(21),
      succeeded: true, errorDescription: nil)
    events.emit(evidence)
    try await waitUntil { controller.ledger?.lastCloudActivityAt == evidence.endedAt }
    XCTAssertEqual(try SmartShelfStore.rows(in: ModelContext(launch.container)), savedRows)

    let relaunched = makeController(fixture: fixture, accountProvider: provider,
      leaseStore: FakeCloudSeedLeaseStore(), eventObserver: FakeCloudManagedEventObserver())
    let reopened = try await prepare(relaunched, fixture: fixture)
    XCTAssertEqual(SmartShelfMerge.shelves(try SmartShelfStore.rows(in: ModelContext(reopened.container))), [shelf])
    await provider.setSnapshot(.available(fingerprint: "account-b"))
    await relaunched.refreshAccount()
    XCTAssertEqual(relaunched.ledger?.activeStore, .localV4)
    XCTAssertEqual(relaunched.ledger?.pauseReason, .accountChanged)
    let local = try fixture.configuration.makeLocalV4Container()
    XCTAssertTrue(try SmartShelfStore.rows(in: ModelContext(local)).isEmpty)
    // The former account's replica stays intact; its private query is not copied into B's store.
    XCTAssertEqual(try SmartShelfStore.rows(in: ModelContext(reopened.container)), savedRows)
  }

  func testReviewedShelvesImportWithoutOverwritingOverlappingDrinksIncludingResume() async throws {
    for resumes in [false, true] {
      let id = UUID(), backupID = UUID()
      let fixture = try makeFixture(localCans: [.init(syncID: id, backupID: backupID, name: "Local version")],
        cloudCans: [.init(syncID: id, backupID: backupID, name: "Cloud version")],
        ledgerState: .additionalLocalData, activeStore: .cloudV4, accountFingerprint: "account-a",
        hasIndependentLocalData: true, usesCurrentSchema: true)
      defer { fixture.cleanUp() }
      let local = try fixture.configuration.makeLocalV4Container()
      let cloud = try fixture.configuration.makeCloudV4Container()
      let shelf = SmartShelfDefinition(id: UUID(), name: "Separate local shelf", order: 0,
        criteriaData: try SmartShelfCriteria(scope: .allEnabled, query: "").encoded())
      try SmartShelfStore.save(shelf, in: local.mainContext)
      if resumes {
        // Model termination immediately after the shelves-only transaction. A retry must never
        // promote that approval into permission to overwrite the conflicting drink graph.
        let snapshot = try SippedV4AdoptionSnapshot.capture(from: local)
        try snapshot.smartShelves?.copy(to: cloud)
        let store = try SippedCloudAdoptionLedgerStore(directoryURL: fixture.adoptionDirectoryURL)
        var ledger = try XCTUnwrap(try store.read())
        ledger.reviewedLocalImportVerification = snapshot.verification
        ledger.reviewedLocalImportAddsContent = false
        ledger.reviewedLocalImportReplacesPortable = false
        ledger.reviewedLocalImportStartedAt = fixture.fixedDate
        try store.write(ledger)
      }
      let controller = makeController(fixture: fixture,
        accountProvider: FakeCloudAccountProvider(snapshot: .available(fingerprint: "account-a")),
        leaseStore: FakeCloudSeedLeaseStore(), eventObserver: FakeCloudManagedEventObserver())
      _ = try await prepare(controller, fixture: fixture)
      controller.prepareAdditionalLocalDataReview()
      let review = try XCTUnwrap(controller.additionalLocalDataReview)
      XCTAssertFalse(review.canAddDistinctContent)
      XCTAssertEqual(review.smartShelfCount, resumes ? 0 : 1)
      controller.importReviewedAdditionalLocalData(replacingPortablePreferences: false)
      try await waitUntilIdle(controller)
      XCTAssertEqual(controller.state, .available)
      XCTAssertEqual(try fetchCans(from: cloud).map(\.name), ["Cloud version"])
      XCTAssertEqual(SmartShelfMerge.shelves(try SmartShelfStore.rows(in: ModelContext(cloud))), [shelf])
    }
  }

  private struct CanSeed: Equatable {
    let syncID: UUID
    let backupID: UUID
    let name: String
  }

  private struct Fixture {
    let rootURL: URL
    let v3StoreURL: URL
    let localV4StoreURL: URL
    let cloudV4StoreURL: URL
    let adoptionDirectoryURL: URL
    let safetyBackupDirectoryURL: URL
    let defaults: UserDefaults
    let preferencesController: BrandPreferencesController
    let layoutController: FridgeLayoutController
    let configuration: SippedCloudAdoptionConfiguration
    let operationID: UUID
    let fixedDate: Date
    let cloudVerification: SippedV4VerificationSnapshot?

    func cleanUp() {
      // Preference values live with the fixture; only the owned store files need deletion.
      try? FileManager.default.removeItem(at: rootURL)
    }
  }

  private func makeFixture(
    localCans: [CanSeed],
    cloudCans: [CanSeed]? = nil,
    ledgerState: SippedCloudAdoptionState = .localOnly,
    activeStore: SippedCloudActiveStore = .localV4,
    authorityConfirmed: Bool = false,
    accountFingerprint: String? = nil,
    hasIndependentLocalData: Bool = false,
    usesCurrentSchema: Bool = false
  ) throws -> Fixture {
    let rootURL = FileManager.default.temporaryDirectory
      .appendingPathComponent(
        "SippedCloudAdoptionControllerTests-\(UUID().uuidString)",
        isDirectory: true
      )
    try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
    let v3StoreURL = rootURL.appendingPathComponent("preserved-v3.store")
    let localV4StoreURL = rootURL.appendingPathComponent("local-v4.store")
    let cloudV4StoreURL = rootURL.appendingPathComponent("cloud-v4.store")
    let adoptionDirectoryURL = rootURL.appendingPathComponent(
      "Adoption",
      isDirectory: true
    )
    let safetyBackupDirectoryURL = rootURL.appendingPathComponent(
      "SafetyBackups",
      isDirectory: true
    )
    let preferenceDirectoryURL = rootURL.appendingPathComponent(
      "Preferences",
      isDirectory: true
    )
    let migrationDirectoryURL = rootURL.appendingPathComponent(
      "LegacyMigration",
      isDirectory: true
    )
    let recoveryDirectoryURL = rootURL.appendingPathComponent(
      "LegacyRecovery",
      isDirectory: true
    )
    // Simulated launches reuse this fixture; real migration/adoption stores remain file-backed.
    let defaults = InMemoryUserDefaults()
    let fixedDate = Date(timeIntervalSince1970: 1_800_000_000)
    let operationID = UUID()

    // Real file-backed controllers keep hydration compensation and source capture isolated from
    // the user's live JSON files. The legacy seed document is a complete, realistic portable set.
    let preferences = BrandPreferencesDocument.legacySeedDocument()
    let layout = FridgeLayoutDocument.defaultDocument(preferences: preferences)
    let preferenceStore = BrandPreferencesFileStore(directoryURL: preferenceDirectoryURL)
    let layoutStore = FridgeLayoutFileStore(directoryURL: preferenceDirectoryURL)
    try preferenceStore.save(preferences)
    try layoutStore.save(layout)
    let preferencesController = BrandPreferencesController(
      document: preferences,
      store: preferenceStore
    )
    let layoutController = FridgeLayoutController(
      document: layout,
      store: layoutStore
    )
    let portable = try SippedV4PortablePreferencesSnapshot.capture(
      preferences: preferences,
      layout: layout,
      defaults: defaults,
      migrationDate: fixedDate
    )

    let localVerification = try writeV4Store(
      at: localV4StoreURL,
      role: .localApplication,
      cans: localCans,
      portable: portable,
      fixedDate: fixedDate
    )
    let verifiedLocalContainer =
      try SippedStoreConfiguration.makeV4LocalApplicationContainer(
        at: localV4StoreURL
      )
    let verifiedLocalSnapshot = try SippedV4AdoptionSnapshot.capture(
      from: verifiedLocalContainer
    )
    // Real interrupted seeds always retain a current, reparsed v13 archive. Building it here makes
    // the resume fixture prove that invariant instead of bypassing frozen-source recovery.
    let safetyBackup = try SippedV13AdoptionSafetyBackupCoordinator(
      directoryURL: safetyBackupDirectoryURL,
      now: fixedDate
    ).ensureVerifiedBackup(
      for: .init(
        content: verifiedLocalSnapshot.content,
        brandPreferences: preferences,
        fridgeLayout: layout,
        appSettings: BackupAppSettings.snapshot(defaults: defaults),
        achievementHistory: AchievementNotificationHistoryDocument(
          version: AchievementNotificationHistoryDocument.currentVersion,
          handledIdentities: []
        ),
        verification: localVerification
      ))
    let cloudVerification: SippedV4VerificationSnapshot?
    if let cloudCans {
      cloudVerification = try writeV4Store(
        at: cloudV4StoreURL,
        role: .recoveryRollback,
        cans: cloudCans,
        portable: portable,
        fixedDate: fixedDate
      )
    } else {
      cloudVerification = nil
    }

    // Preserved-store evidence is deliberately content-agnostic in these controller tests. It
    // exercises the immutable rollback check without reopening this dummy file as SwiftData V3.
    try Data("preserved-v3-test-store".utf8).write(to: v3StoreURL)
    let preservedEvidence = try SippedPreservedStoreEvidence.capture(storeURL: v3StoreURL)
    var ledger = SippedCloudAdoptionLedger(
      operationID: operationID,
      installationID: UUID(),
      now: fixedDate,
      preservedV3StoreURL: v3StoreURL,
      localV4StoreURL: localV4StoreURL,
      cloudV4StoreURL: cloudV4StoreURL
    )
    ledger.state = ledgerState
    // Store role is independent of status, allowing overlap tests to mount the actual local-only
    // cloud stand-in without changing the historical fixtures' default local selection.
    ledger.activeStore = activeStore
    ledger.preservedV3StoreEvidence = preservedEvidence
    ledger.safetyBackup = safetyBackup.evidence
    ledger.expectedVerification = localVerification
    ledger.authorityConfirmedAt = authorityConfirmed ? fixedDate : nil
    ledger.accountFingerprint = accountFingerprint
    ledger.hasIndependentLocalData = hasIndependentLocalData
    if ledgerState == .seeding {
      ledger.seedLeaseOperationID = operationID
      ledger.seedAttemptCount = 1
      ledger.seedStartedAt = fixedDate
    }
    try SippedCloudAdoptionLedgerStore(directoryURL: adoptionDirectoryURL).write(ledger)

    let migrationCoordinator = SippedMigrationCoordinator(
      storeURL: v3StoreURL,
      recoveryDirectoryURL: recoveryDirectoryURL,
      migrationDirectoryURL: migrationDirectoryURL,
      userDefaults: defaults
    )
    let configuration = SippedCloudAdoptionConfiguration(
      v3StoreURL: v3StoreURL,
      localV4StoreURL: localV4StoreURL,
      cloudV4StoreURL: cloudV4StoreURL,
      adoptionDirectoryURL: adoptionDirectoryURL,
      safetyBackupDirectoryURL: safetyBackupDirectoryURL,
      legacyMigrationCoordinator: migrationCoordinator,
      cloudPermitted: true,
      makeLocalV4Container: {
        try usesCurrentSchema
          ? SippedStoreConfiguration.makeV10LocalApplicationContainer(at: localV4StoreURL)
          : SippedStoreConfiguration.makeV4LocalApplicationContainer(at: localV4StoreURL)
      },
      makeCloudV4Container: {
        // The tests deliberately exercise cloud state transitions over the explicit recovery role.
        // cloudKitDatabase remains .none even though cloudPermitted unlocks controller behaviour.
        return try usesCurrentSchema
          ? SippedStoreConfiguration.makeV10RecoveryContainer(at: cloudV4StoreURL)
          : SippedStoreConfiguration.makeV4RecoveryContainer(at: cloudV4StoreURL)
      }
    )
    return Fixture(
      rootURL: rootURL,
      v3StoreURL: v3StoreURL,
      localV4StoreURL: localV4StoreURL,
      cloudV4StoreURL: cloudV4StoreURL,
      adoptionDirectoryURL: adoptionDirectoryURL,
      safetyBackupDirectoryURL: safetyBackupDirectoryURL,
      defaults: defaults,
      preferencesController: preferencesController,
      layoutController: layoutController,
      configuration: configuration,
      operationID: operationID,
      fixedDate: fixedDate,
      cloudVerification: cloudVerification
    )
  }

  private func makeRelocatedConfiguration(
    fixture: Fixture,
    rootURL: URL
  ) -> SippedCloudAdoptionConfiguration {
    let v3StoreURL = rootURL.appendingPathComponent(
      fixture.v3StoreURL.lastPathComponent
    )
    let localV4StoreURL = rootURL.appendingPathComponent(
      fixture.localV4StoreURL.lastPathComponent
    )
    let cloudV4StoreURL = rootURL.appendingPathComponent(
      fixture.cloudV4StoreURL.lastPathComponent
    )
    let adoptionDirectoryURL = rootURL.appendingPathComponent(
      fixture.adoptionDirectoryURL.lastPathComponent,
      isDirectory: true
    )
    let safetyBackupDirectoryURL = rootURL.appendingPathComponent(
      fixture.safetyBackupDirectoryURL.lastPathComponent,
      isDirectory: true
    )
    let migrationCoordinator = SippedMigrationCoordinator(
      storeURL: v3StoreURL,
      recoveryDirectoryURL: rootURL.appendingPathComponent(
        "LegacyRecovery",
        isDirectory: true
      ),
      migrationDirectoryURL: rootURL.appendingPathComponent(
        "LegacyMigration",
        isDirectory: true
      ),
      userDefaults: fixture.defaults
    )
    return SippedCloudAdoptionConfiguration(
      v3StoreURL: v3StoreURL,
      localV4StoreURL: localV4StoreURL,
      cloudV4StoreURL: cloudV4StoreURL,
      adoptionDirectoryURL: adoptionDirectoryURL,
      safetyBackupDirectoryURL: safetyBackupDirectoryURL,
      legacyMigrationCoordinator: migrationCoordinator,
      // Relocation tests exercise only local recovery and cannot discover a managed cloud store.
      cloudPermitted: false,
      makeLocalV4Container: {
        try SippedStoreConfiguration.makeV4LocalApplicationContainer(
          at: localV4StoreURL
        )
      },
      makeCloudV4Container: {
        try SippedStoreConfiguration.makeV4RecoveryContainer(
          at: cloudV4StoreURL
        )
      }
    )
  }

  private func writeV4Store(
    at url: URL,
    role: SippedV4LocalStoreRole,
    cans: [CanSeed],
    portable: SippedV4PortablePreferencesSnapshot,
    fixedDate: Date
  ) throws -> SippedV4VerificationSnapshot {
    let container: ModelContainer
    switch role {
    case .localApplication:
      container = try SippedStoreConfiguration.makeV4LocalApplicationContainer(at: url)
    case .recoveryRollback:
      container = try SippedStoreConfiguration.makeV4RecoveryContainer(at: url)
    default:
      XCTFail("Controller fixtures use only explicit local application and recovery roles.")
      container = try SippedStoreConfiguration.makeV4RecoveryContainer(at: url)
    }
    for seed in cans {
      container.mainContext.insert(
        SippedSchemaV4.Can(
          syncID: seed.syncID,
          backupID: seed.backupID,
          createdAt: fixedDate,
          updatedAt: fixedDate,
          name: seed.name,
          brandIDRaw: BrandID.monsterEnergy.rawValue,
          photoRevision: seed.syncID,
          dateAdded: fixedDate,
          flavourTagRecords: [],
          editionTagRecords: [],
          specialTagRecords: []
        )
      )
    }
    try container.mainContext.save()
    _ = try SippedV4PortablePreferencesCopy.copy(portable, to: container)
    return try SippedV4AdoptionSnapshot.capture(from: container).verification
  }

  private func makeController(
    fixture: Fixture,
    accountProvider: any SippedCloudAccountProviding,
    leaseStore: FakeCloudSeedLeaseStore,
    eventObserver: FakeCloudManagedEventObserver,
    notificationCenter: NotificationCenter = NotificationCenter(),
    observesAccountChanges: Bool = false
  ) -> SippedCloudAdoptionController {
    let accountMonitor = SippedCloudAccountMonitor(
      provider: accountProvider,
      notificationCenter: notificationCenter,
      observesAccountChanges: observesAccountChanges
    )
    return SippedCloudAdoptionController(
      accountMonitor: accountMonitor,
      seedLeaseStore: leaseStore,
      eventObserver: eventObserver,
      notificationCenter: notificationCenter
    )
  }

  private func prepare(
    _ controller: SippedCloudAdoptionController,
    fixture: Fixture
  ) async throws -> SippedCloudAdoptionLaunchResult {
    try await controller.prepareForLaunch(
      configuration: fixture.configuration,
      brandPreferencesController: fixture.preferencesController,
      fridgeLayoutController: fixture.layoutController,
      defaults: fixture.defaults
    )
  }

  private func fetchCans(at url: URL) throws -> [CanSeed] {
    let container = try SippedStoreConfiguration.makeV4RecoveryContainer(at: url)
    return try fetchCans(from: container)
  }

  private func fetchCans(from container: ModelContainer) throws -> [CanSeed] {
    let context = ModelContext(container)
    return try context.fetch(FetchDescriptor<SippedSchemaV4.Can>())
      .map { CanSeed(syncID: $0.syncID, backupID: $0.backupID, name: $0.name) }
      .sorted { $0.syncID.uuidString < $1.syncID.uuidString }
  }

  private func waitUntilIdle(
    _ controller: SippedCloudAdoptionController
  ) async throws {
    try await waitUntil { !controller.isPerformingAction }
  }

  private func waitUntil(
    timeout: TimeInterval = 5,
    _ predicate: @MainActor () -> Bool
  ) async throws {
    let deadline = Date.now.addingTimeInterval(timeout)
    while Date.now < deadline {
      if predicate() { return }
      try await Task.sleep(for: .milliseconds(20))
    }
    throw ControllerTestError.timedOut
  }

  private func waitUntilAsync(
    timeout: TimeInterval = 5,
    _ predicate: () async -> Bool
  ) async throws {
    // Actor-backed fakes expose their state asynchronously, so this mirrors waitUntil without
    // weakening isolation solely for test polling.
    let deadline = Date.now.addingTimeInterval(timeout)
    while Date.now < deadline {
      if await predicate() { return }
      try await Task.sleep(for: .milliseconds(20))
    }
    throw ControllerTestError.timedOut
  }
}

private actor FakeCloudAccountProvider: SippedCloudAccountProviding {
  private var currentSnapshot: SippedCloudAccountSnapshot
  private var blocksSnapshots = false
  private var blockedSnapshotContinuations: [CheckedContinuation<Void, Never>] = []
  private(set) var snapshotCallCount = 0

  init(snapshot: SippedCloudAccountSnapshot) {
    currentSnapshot = snapshot
  }

  func snapshot() async -> SippedCloudAccountSnapshot {
    snapshotCallCount += 1
    if blocksSnapshots {
      // Tests can suspend the provider at the same async boundary as CKContainer.accountStatus(),
      // making progress and duplicate-request behaviour deterministic rather than timing-based.
      await withCheckedContinuation { continuation in
        blockedSnapshotContinuations.append(continuation)
      }
    }
    return currentSnapshot
  }

  func setSnapshot(_ snapshot: SippedCloudAccountSnapshot) {
    currentSnapshot = snapshot
  }

  func setBlocking(_ blocksSnapshots: Bool) {
    self.blocksSnapshots = blocksSnapshots
  }

  func resumeBlockedSnapshots() {
    blocksSnapshots = false
    let continuations = blockedSnapshotContinuations
    blockedSnapshotContinuations.removeAll()
    continuations.forEach { $0.resume() }
  }
}

private actor FakeCloudSeedLeaseStore: SippedCloudSeedLeaseProviding {
  struct Report: Sendable {
    let lease: SippedCloudSeedLease?
    let claimCount: Int
    let markedStates: [SippedCloudSeedLease.State]
  }

  private var lease: SippedCloudSeedLease?
  private var claimCount = 0
  private var markedStates: [SippedCloudSeedLease.State] = []

  init(lease: SippedCloudSeedLease? = nil) {
    self.lease = lease
  }

  func currentLease() async throws -> SippedCloudSeedLease? {
    lease
  }

  func claim(
    operationID: UUID,
    sourceVerificationHash: String,
    now: Date
  ) async throws -> SippedCloudSeedLeaseClaim {
    claimCount += 1
    if let lease {
      return lease.operationID == operationID
        ? .resumed(lease)
        : .heldByAnotherDevice(lease)
    }
    let created = SippedCloudSeedLease(
      operationID: operationID,
      sourceVerificationHash: sourceVerificationHash,
      state: .seeding,
      createdAt: now,
      updatedAt: now
    )
    lease = created
    return .claimed(created)
  }

  func mark(
    operationID: UUID,
    state: SippedCloudSeedLease.State,
    now: Date
  ) async throws -> SippedCloudSeedLease {
    guard let current = lease, current.operationID == operationID else {
      throw SippedCloudSeedLeaseError.leaseOwnedByAnotherDevice
    }
    let updated = SippedCloudSeedLease(
      operationID: current.operationID,
      sourceVerificationHash: current.sourceVerificationHash,
      state: state,
      createdAt: current.createdAt,
      updatedAt: now
    )
    lease = updated
    markedStates.append(state)
    return updated
  }

  func report() -> Report {
    Report(lease: lease, claimCount: claimCount, markedStates: markedStates)
  }
}

@MainActor
private final class FakeCloudManagedEventObserver: SippedCloudEventObserving {
  private let blockingTypes: [SippedCloudManagedEventType]
  private let synthesizesWaitSuccess: Bool
  private var recordedEvents: [SippedCloudManagedEventEvidence]
  private var completionHandler:
    (@MainActor @Sendable (SippedCloudManagedEventEvidence) -> Void)?
  private(set) var waitedTypes: [SippedCloudManagedEventType] = []
  private(set) var eventQueryDates: [Date] = []
  private(set) var synthesizedWaitCount = 0

  init(
    blocking: [SippedCloudManagedEventType] = [],
    recordedEvents: [SippedCloudManagedEventEvidence] = [],
    synthesizesWaitSuccess: Bool = true
  ) {
    blockingTypes = blocking
    self.recordedEvents = recordedEvents
    self.synthesizesWaitSuccess = synthesizesWaitSuccess
  }

  func events(since date: Date) async throws -> [SippedCloudManagedEventEvidence] {
    eventQueryDates.append(date)
    // Match the production journal's checkpoint semantics so tests exercise events that happened
    // before the current observer instance, including callbacks at the checkpoint boundary.
    return recordedEvents
      .filter { $0.startedAt >= date }
      .sorted { $0.endedAt < $1.endedAt }
  }

  func setCompletionHandler(
    _ handler: @escaping @MainActor @Sendable (SippedCloudManagedEventEvidence) -> Void
  ) {
    completionHandler = handler
  }

  func emit(_ evidence: SippedCloudManagedEventEvidence) {
    if !recordedEvents.contains(evidence) {
      recordedEvents.append(evidence)
    }
    completionHandler?(evidence)
  }

  func waitForSuccessfulEvent(
    type: SippedCloudManagedEventType,
    after date: Date,
    timeout: Duration
  ) async throws -> SippedCloudManagedEventEvidence {
    waitedTypes.append(type)
    while true {
      try Task.checkCancellation()
      if let recorded = try await events(since: date)
        .last(where: { $0.type == type && $0.succeeded })
      {
        return recorded
      }
      if !blockingTypes.contains(type), synthesizesWaitSuccess {
        let endedAt = max(Date.now, date)
        let generated = SippedCloudManagedEventEvidence(
          type: type,
          startedAt: date,
          endedAt: endedAt,
          succeeded: true,
          errorDescription: nil
        )
        // Retaining generated evidence makes subsequent calls behave like a durable local journal,
        // while the counter distinguishes a recovered callback from a newly simulated one.
        recordedEvents.append(generated)
        synthesizedWaitCount += 1
        return generated
      }
      // A short cancellation-aware sleep models a managed operation that has not yet completed.
      // Controller cancellation therefore unwinds the real async boundary instead of a test hook.
      try await Task.sleep(for: .milliseconds(20))
    }
  }
}

private enum ControllerTestError: Error {
  case timedOut
}
