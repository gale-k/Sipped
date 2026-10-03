import Combine
import Foundation
import SwiftData

extension Notification.Name {
  // LaunchLoadingView owns the mounted ModelContainer. Adoption requests a controlled remount only
  // after the ledger has durably selected and verified the replacement store.
  static let sippedCloudAdoptionRequestsStoreReload = Notification.Name(
    "SippedCloudAdoptionRequestsStoreReload"
  )
}

@MainActor
struct SippedCloudAdoptionConfiguration {
  let v3StoreURL: URL
  let localV4StoreURL: URL
  let cloudV4StoreURL: URL
  let adoptionDirectoryURL: URL
  let safetyBackupDirectoryURL: URL
  let legacyMigrationCoordinator: SippedMigrationCoordinator
  let cloudPermitted: Bool
  let makeLocalV4Container: @MainActor () throws -> ModelContainer
  let makeCloudV4Container: @MainActor () throws -> ModelContainer

  static func production() throws -> Self {
    let adoptionDirectory = try SippedCloudAdoptionLedgerStore.defaultDirectoryURL()
    return Self(
      v3StoreURL: SippedStoreConfiguration.currentStoreURL,
      // V10 migrates the established V4-V9 URLs in place, so the durable adoption ledger and rollback
      // evidence continue referring to the same physical stores.
      localV4StoreURL: SippedStoreConfiguration.v10LocalApplicationStoreURL,
      cloudV4StoreURL: SippedStoreConfiguration.v10ProductionCloudStoreURL,
      adoptionDirectoryURL: adoptionDirectory,
      safetyBackupDirectoryURL: adoptionDirectory.appendingPathComponent(
        "SafetyBackups",
        isDirectory: true
      ),
      legacyMigrationCoordinator: SippedMigrationCoordinator(),
      cloudPermitted: SippedCloudPlatformPolicy.usesPrivateCloudDatabase,
      makeLocalV4Container: {
        try SippedStoreConfiguration.makeV10LocalApplicationContainer()
      },
      makeCloudV4Container: {
        try SippedStoreConfiguration.makeV10ProductionCloudContainer()
      }
    )
  }

  // Tests and UI automation provide explicit URLs and local-only factories. Even a test that drives
  // every adoption transition therefore cannot discover the production CloudKit entitlement.
  static func localTesting(
    v3StoreURL: URL,
    localV4StoreURL: URL,
    cloudV4StoreURL: URL,
    adoptionDirectoryURL: URL,
    safetyBackupDirectoryURL: URL,
    legacyMigrationCoordinator: SippedMigrationCoordinator
  ) -> Self {
    Self(
      v3StoreURL: v3StoreURL,
      localV4StoreURL: localV4StoreURL,
      cloudV4StoreURL: cloudV4StoreURL,
      adoptionDirectoryURL: adoptionDirectoryURL,
      safetyBackupDirectoryURL: safetyBackupDirectoryURL,
      legacyMigrationCoordinator: legacyMigrationCoordinator,
      cloudPermitted: false,
      makeLocalV4Container: {
        try SippedStoreConfiguration.makeV10LocalApplicationContainer(at: localV4StoreURL)
      },
      makeCloudV4Container: {
        // This factory exists for injected coordinator tests only and remains explicitly local.
        try SippedStoreConfiguration.makeV10RecoveryContainer(at: cloudV4StoreURL)
      }
    )
  }
}

nonisolated struct SippedCloudAdoptionLaunchResult: Sendable {
  let container: ModelContainer
  let safetyBackupURL: URL?
  let isHydrating: Bool
}

nonisolated struct SippedCloudAdoptionLaunchError: LocalizedError {
  let underlyingDescription: String
  let safetyBackupURL: URL?

  var errorDescription: String? { underlyingDescription }
}

nonisolated struct SippedAdditionalLocalDataReview: Equatable, Identifiable, Sendable {
  let id: UUID
  let canCount: Int
  let tagCount: Int
  let expeditionPackCount: Int
  let expeditionItemCount: Int
  let associationCount: Int
  let drinkFamilyCount: Int
  let packagingVariantCount: Int
  let packagingLinkCount: Int
  let photoAttachmentCount: Int
  let voiceNoteCount: Int
  var smartShelfCount: Int = 0
  let portablePreferenceCount: Int
  let portableConflictCount: Int
  let duplicateBackupIDCount: Int
  let overlappingSyncIDCount: Int
  let resumesInterruptedImport: Bool
  var addsContentOnResume: Bool = true
  let replacesPortablePreferencesOnResume: Bool
  let safetyBackupURL: URL?

  var hasLocalContent: Bool {
    canCount + tagCount + expeditionPackCount + expeditionItemCount + associationCount
      + drinkFamilyCount + packagingVariantCount + packagingLinkCount + photoAttachmentCount
      + voiceNoteCount + smartShelfCount > 0
  }

  var canAddDistinctContent: Bool {
    let hasCollectionContent = canCount + tagCount + expeditionPackCount + expeditionItemCount
      + associationCount + drinkFamilyCount + packagingVariantCount + packagingLinkCount
      + photoAttachmentCount + voiceNoteCount > 0
    return hasCollectionContent && (resumesInterruptedImport
      ? addsContentOnResume : overlappingSyncIDCount == 0)
  }
}

// Initial hydration can finish from a complete cached replica or from a managed import. Keeping
// that provenance beside the snapshot prevents cached verification time becoming sync evidence.
private struct SippedHydratedCloudSnapshot {
  let snapshot: SippedV4AdoptionSnapshot
  let successfulImportEndedAt: Date?
}

@MainActor
final class SippedCloudAdoptionController: ObservableObject {
  @Published private(set) var ledger: SippedCloudAdoptionLedger?
  @Published private(set) var accountSnapshot: SippedCloudAccountSnapshot =
    .couldNotDetermine
  @Published private(set) var isPerformingAction = false
  // Account refreshes are intentionally tracked separately from adoption. A read-only account
  // check must never gain the cancellation or store-transition semantics of a setup action.
  @Published private(set) var isRefreshingAccount = false
  // The historical check result stays paired so a later live account update cannot relabel it.
  @Published private(set) var lastAccountCheck: SippedCloudAccountCheckResult?
  @Published private(set) var additionalLocalDataReview: SippedAdditionalLocalDataReview?
  @Published private(set) var remoteReconciliationFailureMessage: String?
  @Published private(set) var managedExportFailureMessage: String?
  // A successful managed import is a persistent-store event, not necessarily a ModelContext save.
  // Consumers use this monotonic signal to invalidate value caches even when reconciliation is a no-op.
  @Published private(set) var managedImportRevision: UInt64 = 0

  private let accountMonitor: SippedCloudAccountMonitor
  private let seedLeaseStore: any SippedCloudSeedLeaseProviding
  private let eventObserver: any SippedCloudEventObserving
  private let notificationCenter: NotificationCenter

  private var configuration: SippedCloudAdoptionConfiguration?
  private var runtimeContainer: ModelContainer? {
    didSet {
      // Keep ordinary brand saves on the mounted local/cloud replica across launch, adoption and
      // account fallback. Clearing the runtime also detaches the previous account's write target.
      brandPreferencesController?.portablePreferencesContainer = runtimeContainer
    }
  }
  private var launchPreparation:
    (id: UUID, task: Task<SippedCloudAdoptionLaunchResult, Error>)?
  private var activeActionTask: Task<Void, Never>?
  private var remoteReconciliationTask: Task<Void, Never>?
  private var pendingRemoteImportEndedAt: Date?
  private var accountSnapshotCancellable: AnyCancellable?
  private weak var brandPreferencesController: BrandPreferencesController?
  private weak var fridgeLayoutController: FridgeLayoutController?
  private var defaults: UserDefaults = .standard

  init(
    accountMonitor: SippedCloudAccountMonitor? = nil,
    seedLeaseStore: any SippedCloudSeedLeaseProviding = SippedCloudKitSeedLeaseStore(),
    eventObserver: (any SippedCloudEventObserving)? = nil,
    notificationCenter: NotificationCenter = .default
  ) {
    self.accountMonitor = accountMonitor ?? SippedCloudAccountMonitor()
    self.seedLeaseStore = seedLeaseStore
    self.eventObserver = eventObserver ?? SippedCloudEventObserver()
    self.notificationCenter = notificationCenter
    accountSnapshotCancellable = self.accountMonitor.$snapshot
      .dropFirst()
      .sink { [weak self] _ in
        Task { @MainActor [weak self] in
          guard let self else { return }
          // Delivery is deferred to a task. Read live authority now so a queued older publication
          // cannot undo an account change that completed before this task ran.
          self.handleAccountSnapshot(self.accountMonitor.snapshot)
        }
      }
    self.eventObserver.setCompletionHandler { [weak self] evidence in
      self?.scheduleRemoteReconciliation(for: evidence)
    }
  }

  var state: SippedCloudAdoptionState {
    ledger?.state ?? .preparingLocal
  }

  var safetyBackupURL: URL? {
    guard let configuration, let evidence = ledger?.safetyBackup else { return nil }
    return try? SippedV13AdoptionSafetyBackupCoordinator(
      directoryURL: configuration.safetyBackupDirectoryURL
    ).verifiedBackupURL(matching: evidence)
  }

  var isPerformingCloudAction: Bool {
    // A single presentation value keeps the status spinner accurate for both adoption and the
    // lighter-weight account check without conflating their underlying task lifecycles.
    isPerformingAction || isRefreshingAccount
  }

  var lastSuccessfulCloudTransferAt: Date? {
    // This exact, device-local field excludes cached replica verification and never claims that a
    // successful transfer has already reached every other installation.
    ledger?.lastSuccessfulManagedTransferAt
  }

  var statusTitle: String {
    if managedExportFailureMessage != nil,
      ledger?.activeStore == .cloudV4,
      ledger?.state == .available || ledger?.state == .additionalLocalData
    {
      return "Saved on this device · Sync delayed"
    }
    if state == .available {
      // The headline describes the live account snapshot. Historical manual-check evidence remains
      // paired separately and must never prevent a newer CKAccountChanged state being surfaced.
      switch accountSnapshot {
      case .available:
        break
      case .noAccount:
        return "iCloud is signed out"
      case .restricted:
        return "iCloud account is restricted"
      case .temporarilyUnavailable:
        return "iCloud is temporarily unavailable"
      case .couldNotDetermine:
        return "iCloud account could not be verified"
      }
    }
    return switch state {
    case .preparingLocal, .buildingLocalV4:
      "Preparing your Sipped data"
    case .creatingSafetyBackup:
      "Creating safety backup"
    case .verifyingLocalV4, .verifyingCloudCopy:
      "Verifying the cloud copy"
    case .localOnly, .awaitingAuthority:
      "On this device"
    case .checkingAccount:
      "Checking iCloud"
    case .waitingForInitialHydration:
      "Restoring from iCloud"
    case .claimingInitialSeed, .seeding, .waitingForCloudExport:
      "Adding your Sipped data to iCloud"
    case .additionalLocalData:
      "Local data needs review"
    case .available:
      "iCloud sync is available"
    case .paused:
      "Sync setup paused"
    case .restoringPreviousLocal:
      "Restoring previous local copy"
    }
  }

  var statusDetail: String {
    if let managedExportFailureMessage,
      ledger?.activeStore == .cloudV4,
      ledger?.state == .available || ledger?.state == .additionalLocalData
    {
      return managedExportFailureMessage
    }
    if let remoteReconciliationFailureMessage,
      ledger?.activeStore == .cloudV4,
      ledger?.state == .available || ledger?.state == .additionalLocalData
    {
      return remoteReconciliationFailureMessage
    }
    if let failureMessage = ledger?.failureMessage, !failureMessage.isEmpty {
      return failureMessage
    }
    if state == .available, !accountSnapshot.isAvailable {
      if let lastAccountCheck, lastAccountCheck.snapshot == accountSnapshot {
        // When the manual result is still the live result, include its concrete completion time.
        return accountRefreshDetail(lastAccountCheck)
      }
      switch accountSnapshot {
      case .noAccount:
        return "iCloud is signed out. The last local cloud replica remains readable, but Sipped cannot verify new synchronisation."
      case .restricted:
        return "This account is restricted from CloudKit. The last verified local replica remains available."
      case .temporarilyUnavailable:
        return "iCloud is temporarily unavailable. Sipped keeps the local replica and will recheck later."
      case .couldNotDetermine:
        return "Sipped has not yet verified the current iCloud account."
      case .available:
        break
      }
    }
    if state == .available, let lastAccountCheck {
      return accountRefreshDetail(lastAccountCheck)
    }
    return switch state {
    case .localOnly, .awaitingAuthority:
      "Your verified V4 copy remains local. Confirm this device before the first iCloud upload."
    case .additionalLocalData:
      "This device had separate local records. They will not upload until you review and confirm them."
    case .available:
      "Sipped uses your private iCloud database. Manual ZIP backups remain available separately."
    case .waitingForInitialHydration:
      "Cloud records and relationships may arrive in stages. Sipped will not present an empty collection as complete."
    case .paused:
      "Your preserved local store and verified v13 backup remain available."
    default:
      "Sipped is preserving the V3 store and verifying each adoption checkpoint before continuing."
    }
  }

  func prepareForLaunch(
    configuration: SippedCloudAdoptionConfiguration,
    brandPreferencesController: BrandPreferencesController,
    fridgeLayoutController: FridgeLayoutController,
    defaults: UserDefaults
  ) async throws -> SippedCloudAdoptionLaunchResult {
    if let launchPreparation {
      return try await launchPreparation.task.value
    }
    let preparationID = UUID()
    let task = Task { @MainActor [weak self] in
      guard let self else { throw CancellationError() }
      return try await self.performPrepareForLaunch(
        configuration: configuration,
        brandPreferencesController: brandPreferencesController,
        fridgeLayoutController: fridgeLayoutController,
        defaults: defaults
      )
    }
    launchPreparation = (preparationID, task)
    do {
      let result = try await task.value
      if launchPreparation?.id == preparationID {
        launchPreparation = nil
      }
      return result
    } catch is CancellationError {
      if launchPreparation?.id == preparationID {
        launchPreparation = nil
      }
      // Account monitoring can cancel a long managed hydration immediately. Once its durable
      // handler has selected local V4, launch falls back to that verified store instead of showing
      // a transient cancellation failure or allowing the stale cloud task to finish.
      if ledger?.activeStore == .localV4, self.configuration != nil {
        return try openVerifiedLocalV4()
      }
      throw CancellationError()
    } catch {
      if launchPreparation?.id == preparationID {
        launchPreparation = nil
      }
      throw error
    }
  }

  private func performPrepareForLaunch(
    configuration: SippedCloudAdoptionConfiguration,
    brandPreferencesController: BrandPreferencesController,
    fridgeLayoutController: FridgeLayoutController,
    defaults: UserDefaults
  ) async throws -> SippedCloudAdoptionLaunchResult {
    // A requested remount first releases the controller's previous strong reference. The loading
    // host has already removed RootView, so the newly selected store opens across a clean boundary.
    runtimeContainer = nil
    self.configuration = configuration
    self.brandPreferencesController = brandPreferencesController
    self.fridgeLayoutController = fridgeLayoutController
    self.defaults = defaults

    do {
      let store = try ledgerStore()
      if let existing = try store.read() {
        let validated = try validatedPaths(
          in: existing,
          configuration: configuration
        )
        if validated != existing {
          // Publish the relocated paths before opening any store. A process termination after this
          // write therefore resumes against the same verified files instead of repeating an
          // ambiguous absolute-path mismatch.
          try store.write(validated)
        }
        ledger = validated
      } else {
        ledger = SippedCloudAdoptionLedger(
          preservedV3StoreURL: configuration.v3StoreURL,
          localV4StoreURL: configuration.localV4StoreURL,
          cloudV4StoreURL: configuration.cloudV4StoreURL
        )
        try persistCurrentLedger()
      }

      guard let current = ledger else {
        throw SippedCloudAdoptionError.missingLedger
      }
      let result: SippedCloudAdoptionLaunchResult
      switch current.state {
      case .preparingLocal, .creatingSafetyBackup, .buildingLocalV4,
        .verifyingLocalV4:
        result = try await prepareInitialLocalV4()
      case .checkingAccount, .claimingInitialSeed, .seeding, .verifyingCloudCopy,
        .waitingForCloudExport:
        // A terminated seed resumes from its durable operation ID and exact local snapshot.
        result = try await resumeInterruptedSeedForLaunch()
      case .waitingForInitialHydration:
        result = try await resumeInterruptedHydrationForLaunch()
      case .available where current.activeStore == .cloudV4,
        .additionalLocalData where current.activeStore == .cloudV4:
        result = try await openCloudForExistingAdoption()
      case .localOnly
      where configuration.cloudPermitted
        && current.cloudDiscoveryOptedOutAt == nil:
        // An offline first launch is not an authoritative local-only decision. Recheck the
        // private seed marker on later launches before this installation can offer an upload.
        let local = try await openVerifiedLocalV4ForLaunch()
        runtimeContainer = local.container
        result =
          try await discoverExistingCloudIfAvailable(local: local.container)
          ?? local
      case .restoringPreviousLocal:
        result = try completeInterruptedLocalRestore()
      default:
        result = try await openVerifiedLocalV4ForLaunch()
      }

      runtimeContainer = result.container
      return result
    } catch is CancellationError {
      throw CancellationError()
    } catch let launchError as SippedCloudAdoptionLaunchError {
      throw launchError
    } catch {
      throw SippedCloudAdoptionLaunchError(
        underlyingDescription: error.localizedDescription,
        safetyBackupURL: safetyBackupURL
      )
    }
  }

  func refreshAccount(source: SippedCloudAccountRefreshSource = .automatic) async {
    // Settings refreshes on appearance and foreground activation as well as explicit taps. Coalesce
    // overlapping requests so repeated taps cannot create competing CloudKit account queries.
    guard !isRefreshingAccount else { return }
    isRefreshingAccount = true
    defer { isRefreshingAccount = false }

    guard let result = await accountMonitor.refresh(), !Task.isCancelled else { return }
    if source == .userInitiated {
      // Automatic appearance and foreground refreshes update only the live account state. This
      // historical pair belongs to the exact manual request, even if a notification superseded it.
      lastAccountCheck = result.check
    }
    // Protect the direct-result path as well as publication: obsolete manual/lifecycle responses
    // must never pause adoption, switch stores or retry discovery using their historical snapshot.
    guard accountMonitor.isCurrent(result) else { return }
    handleAccountSnapshot(result.check.snapshot)
    retryExistingCloudDiscoveryIfNeeded()
  }

  private func accountRefreshDetail(_ result: SippedCloudAccountCheckResult) -> String {
    let checkedTime = result.completedAt.formatted(date: .omitted, time: .shortened)
    return switch result.snapshot {
    case .available:
      "The manual check verified the iCloud account at \(checkedTime). This confirms account availability; it does not force a sync or claim that every device is up to date."
    case .noAccount:
      "iCloud was signed out when checked at \(checkedTime). The last local cloud replica remains readable."
    case .restricted:
      "This account was restricted from CloudKit when checked at \(checkedTime). The last verified local replica remains available."
    case .temporarilyUnavailable:
      "iCloud was temporarily unavailable when checked at \(checkedTime). Sipped keeps the local replica and will recheck later."
    case .couldNotDetermine:
      "Sipped could not verify the current iCloud account when checked at \(checkedTime). The last local cloud replica remains readable."
    }
  }

  func requestAuthorityConfirmation() {
    guard var ledger, ledger.state == .localOnly || ledger.state == .paused else {
      return
    }
    // Re-entering setup reverses a previous local-only choice, but no upload occurs until the
    // separate confirmation action records authority.
    ledger.cloudDiscoveryOptedOutAt = nil
    ledger.transition(to: .awaitingAuthority)
    try? persist(ledger)
  }

  func confirmThisDeviceIsAuthoritative() {
    startUserAction {
      guard var ledger = self.ledger else {
        throw SippedCloudAdoptionError.missingLedger
      }
      ledger.cloudDiscoveryOptedOutAt = nil
      ledger.authorityConfirmedAt = .now
      try self.persist(ledger)
      try await self.performCloudAdoption()
    }
  }

  func resume() {
    startUserAction {
      guard let ledger = self.ledger else {
        throw SippedCloudAdoptionError.missingLedger
      }
      if ledger.state == .additionalLocalData {
        self.prepareAdditionalLocalDataReview()
      } else if try await self.resumeExistingCloudHydrationIfPresent() {
        self.requestStoreReload()
      } else if ledger.authorityConfirmedAt != nil {
        try await self.performCloudAdoption()
      } else {
        self.requestAuthorityConfirmation()
      }
    }
  }

  func cancel() {
    activeActionTask?.cancel()
    guard var ledger else { return }
    ledger.activeStore = .localV4
    if !isPerformingAction, ledger.state == .awaitingAuthority {
      // Declining the initial upload is a stable local-only choice, not a failed adoption.
      ledger.cloudDiscoveryOptedOutAt = .now
      ledger.transition(to: .localOnly)
      try? persist(ledger)
      return
    }
    ledger.pause(
      reason: .userCancelled,
      message: "iCloud setup was cancelled before cutover. No cloud records were deleted."
    )
    try? persist(ledger)
  }

  func restorePreviousLocalCopy() {
    startUserAction {
      guard var ledger = self.ledger, let configuration = self.configuration else {
        throw SippedCloudAdoptionError.missingLedger
      }
      ledger.transition(to: .restoringPreviousLocal)
      try self.persist(ledger)
      try ledger.preservedV3StoreEvidence?.verify(storeURL: configuration.v3StoreURL)
      let local = try configuration.makeLocalV4Container()
      _ = try SippedV4AdoptionSnapshot.capture(from: local)
      // Keep the durable state at restoringPreviousLocal until both halves of the rollback copy
      // are live. A terminated projection is therefore retried before localOnly is published.
      try self.restorePortablePreferences(from: local)
      ledger.activeStore = .localV4
      ledger.transition(to: .localOnly)
      try self.persist(ledger)
      self.runtimeContainer = local
      self.requestStoreReload()
    }
  }

  func prepareAdditionalLocalDataReview() {
    do {
      guard let configuration, let cloud = runtimeContainer else {
        throw SippedCloudAdoptionError.missingRuntimeContainer
      }
      let local = try configuration.makeLocalV4Container()
      let localSnapshot = try SippedV4AdoptionSnapshot.capture(from: local)
      let cloudSnapshot = try SippedV4AdoptionSnapshot.capture(from: cloud)
      let cloudContent = cloudSnapshot.content
      let localSyncIDs = Self.allSyncIDs(in: localSnapshot.content)
      let cloudSyncIDs = Self.allSyncIDs(in: cloudContent)
      let localPackagingIDs = Self.packagingIdentityKeys(in: localSnapshot.packaging)
      let cloudPackagingIDs = Self.packagingIdentityKeys(in: cloudSnapshot.packaging)
      let localPhotoIDs = Set(localSnapshot.photos?.rows.map(\.syncID) ?? [])
      let cloudPhotoIDs = Set(cloudSnapshot.photos?.rows.map(\.syncID) ?? [])
      let localVoiceNoteIDs = Set(localSnapshot.voiceNotes?.rows.map(\.syncID) ?? [])
      let cloudVoiceNoteIDs = Set(cloudSnapshot.voiceNotes?.rows.map(\.syncID) ?? [])
      try localSnapshot.smartShelves?.preflight(in: cloud)
      let localPortableSyncIDs = Self.portableSyncIDs(in: localSnapshot.portable)
      let cloudPortableSyncIDs = Self.portableSyncIDs(in: cloudSnapshot.portable)
      let cloudBackupIDs = Set(cloudContent.cans.map(\.backupID))
      let duplicateBackupIDs = localSnapshot.content.cans.count {
        cloudBackupIDs.contains($0.backupID)
      }
      let hasPendingReviewedImport =
        ledger?.reviewedLocalImportStartedAt != nil
      let resumesInterruptedImport: Bool
      if hasPendingReviewedImport {
        guard
          ledger?.reviewedLocalImportVerification
            == localSnapshot.verification
        else {
          throw SippedCloudAdoptionError.reviewedLocalSourceChanged
        }
        // Exact overlaps are permitted only after the user's durable approval checkpoint exists.
        // Any differing row still fails closed and remains in the preserved local store.
        if ledger?.reviewedLocalImportAddsContent != false {
          _ = try SippedV3ToV4Copy.preflightReviewedInsert(
            localSnapshot.content,
            in: cloud
          )
          _ = try localSnapshot.packaging?.preflightReviewedInsert(
            in: cloud,
            incomingCanIdentities: localSnapshot.content.cans.map {
              ($0.syncID, $0.brandIDRaw)
            }
          )
          _ = try localSnapshot.photos?.preflight(
            in: cloud,
            incomingCanIDs: Set(localSnapshot.content.cans.map(\.syncID))
          )
          _ = try localSnapshot.voiceNotes?.preflight(
            in: cloud,
            incomingCanIDs: Set(localSnapshot.content.cans.map(\.syncID))
          )
        }
        resumesInterruptedImport = true
      } else {
        resumesInterruptedImport = false
      }
      additionalLocalDataReview = SippedAdditionalLocalDataReview(
        id: UUID(),
        canCount: localSnapshot.content.cans.count,
        tagCount: localSnapshot.content.tags.count,
        expeditionPackCount: localSnapshot.content.expeditionPacks.count,
        expeditionItemCount: localSnapshot.content.expeditionItems.count,
        associationCount: localSnapshot.content.associations.count,
        drinkFamilyCount: localSnapshot.packaging?.payload.families.count ?? 0,
        packagingVariantCount: localSnapshot.packaging?.payload.variants.count ?? 0,
        packagingLinkCount: localSnapshot.packaging?.payload.links.count ?? 0,
        photoAttachmentCount: localSnapshot.photos?.rows.count ?? 0,
        voiceNoteCount: localSnapshot.voiceNotes?.rows.count ?? 0,
        smartShelfCount: localSnapshot.smartShelves?.rows.filter { row in
          !(cloudSnapshot.smartShelves?.rows.contains(where: { $0.id == row.id }) ?? false)
        }.count ?? 0,
        portablePreferenceCount: localPortableSyncIDs.count,
        portableConflictCount:
          localPortableSyncIDs.intersection(cloudPortableSyncIDs).count,
        duplicateBackupIDCount: duplicateBackupIDs,
        overlappingSyncIDCount: localSyncIDs.intersection(cloudSyncIDs).count
          + localPackagingIDs.intersection(cloudPackagingIDs).count
          + localPhotoIDs.intersection(cloudPhotoIDs).count
          + localVoiceNoteIDs.intersection(cloudVoiceNoteIDs).count,
        resumesInterruptedImport: resumesInterruptedImport,
        addsContentOnResume: ledger?.reviewedLocalImportAddsContent ?? true,
        replacesPortablePreferencesOnResume:
          ledger?.reviewedLocalImportReplacesPortable ?? false,
        safetyBackupURL: safetyBackupURL
      )
    } catch {
      pause(
        reason: .verificationFailed,
        message: error.localizedDescription
      )
    }
  }

  func dismissAdditionalLocalDataReview() {
    additionalLocalDataReview = nil
  }

  func importReviewedAdditionalLocalData(
    replacingPortablePreferences: Bool
  ) {
    startUserAction {
      guard let review = self.additionalLocalDataReview else {
        throw SippedCloudAdoptionError.missingAdditionalLocalReview
      }
      guard var ledger = self.ledger, let configuration = self.configuration,
        let cloud = self.runtimeContainer
      else {
        throw SippedCloudAdoptionError.missingRuntimeContainer
      }
      try ledger.preservedV3StoreEvidence?.verify(
        storeURL: configuration.v3StoreURL
      )
      let local = try configuration.makeLocalV4Container()
      let localSnapshot = try SippedV4AdoptionSnapshot.capture(from: local)
      let resumesInterruptedImport =
        ledger.reviewedLocalImportStartedAt != nil
      if resumesInterruptedImport {
        guard ledger.reviewedLocalImportVerification == localSnapshot.verification else {
          throw SippedCloudAdoptionError.reviewedLocalSourceChanged
        }
      } else {
        // Persist the user's exact reviewed source and portable choice before the first managed
        // write. A terminated retry can then distinguish its own exact rows from an unrelated
        // stable-identity collision.
        ledger.reviewedLocalImportVerification = localSnapshot.verification
        ledger.reviewedLocalImportReplacesPortable = replacingPortablePreferences
        ledger.reviewedLocalImportAddsContent = review.canAddDistinctContent
        ledger.reviewedLocalImportStartedAt = .now
        try self.persist(ledger)
      }
      try localSnapshot.smartShelves?.preflight(in: cloud)
      let writesContent = ledger.reviewedLocalImportAddsContent ?? review.canAddDistinctContent
      let writesPortable =
        ledger.reviewedLocalImportReplacesPortable
        ?? replacingPortablePreferences
      try await self.requireBoundAccount(for: ledger)

      if writesContent {
        let matchingExistingCount: Int
        do {
          let matchingV4Count = try SippedV3ToV4Copy.preflightReviewedInsert(
            localSnapshot.content,
            in: cloud
          )
          let matchingPackagingCount = try localSnapshot.packaging?.preflightReviewedInsert(
            in: cloud,
            incomingCanIdentities: localSnapshot.content.cans.map {
              ($0.syncID, $0.brandIDRaw)
            }
          ) ?? 0
          let matchingPhotoCount = try localSnapshot.photos?.preflight(
            in: cloud,
            incomingCanIDs: Set(localSnapshot.content.cans.map(\.syncID))
          ) ?? 0
          let matchingVoiceNoteCount = try localSnapshot.voiceNotes?.preflight(
            in: cloud,
            incomingCanIDs: Set(localSnapshot.content.cans.map(\.syncID))
          ) ?? 0
          matchingExistingCount = matchingV4Count + matchingPackagingCount + matchingPhotoCount
            + matchingVoiceNoteCount
          if !resumesInterruptedImport, matchingExistingCount > 0 {
            throw SippedCloudAdoptionError.overlappingAdditionalLocalSyncIDs
          }
          // Insert-only writes safely resume an approved operation by skipping exact rows. A
          // differing row is rejected by the preflight and backupID never selects an overwrite.
          _ = try SippedV3ToV4Copy.copy(
            localSnapshot.content,
            to: cloud,
            existingRecordPolicy: .insertOnly
          )
          try localSnapshot.packaging?.copyReviewedInsert(to: cloud)
          try localSnapshot.photos?.copy(to: cloud)
          try localSnapshot.voiceNotes?.copy(to: cloud)
          try SippedV3ToV4Copy.verifyExactSubset(
            localSnapshot.content,
            in: cloud
          )
        } catch SippedV3ToV4CopyError.conflictingDestinationRecord(_, _) {
          throw SippedCloudAdoptionError.overlappingAdditionalLocalSyncIDs
        } catch SippedV5PackagingAdoptionError.conflictingDestinationRecord(_) {
          throw SippedCloudAdoptionError.overlappingAdditionalLocalSyncIDs
        } catch SippedV8PhotoAdoptionError.conflictingDestinationRecord {
          throw SippedCloudAdoptionError.overlappingAdditionalLocalSyncIDs
        } catch SippedV9VoiceNoteAdoptionError.conflictingDestinationRecord {
          throw SippedCloudAdoptionError.overlappingAdditionalLocalSyncIDs
        }
        ledger.reviewedLocalContentWrittenAt = .now
        try self.persist(ledger)
      }
      // Shelf events have their own immutable IDs and deterministic union policy. Explicit review
      // may import them even when overlapping drink identities keep collection content held back.
      try await self.requireBoundAccount(for: ledger)
      try localSnapshot.smartShelves?.copy(to: cloud)
      if writesPortable {
        try await self.requireBoundAccount(for: ledger)
        // Portable identities intentionally converge by logical key. This explicit review choice
        // mirrors Backup & Restore's opt-in personalisation replacement.
        _ = try SippedV4PortablePreferencesCopy.copy(
          localSnapshot.portable,
          to: cloud
        )
        ledger.reviewedLocalPortableWrittenAt = .now
        try self.persist(ledger)
      }
      _ = try SippedV4VerificationSnapshot.capture(from: cloud)
      try await self.requireBoundAccount(for: ledger)
      if writesPortable,
        let brandPreferencesController = self.brandPreferencesController,
        let fridgeLayoutController = self.fridgeLayoutController
      {
        try SippedV4PortablePreferencesHydrator.apply(
          localSnapshot.portable,
          brandPreferencesController: brandPreferencesController,
          fridgeLayoutController: fridgeLayoutController,
          defaults: self.defaults
        )
      }
      ledger.hasIndependentLocalData = false
      // The reviewed local snapshot becomes the new comparison baseline whether the user added it
      // or explicitly kept the cloud copy. Only subsequent local edits should trigger review again.
      ledger.expectedVerification = localSnapshot.verification
      ledger.completedAt = .now
      ledger.reviewedLocalImportVerification = nil
      ledger.reviewedLocalImportReplacesPortable = nil
      ledger.reviewedLocalImportAddsContent = nil
      ledger.reviewedLocalImportStartedAt = nil
      ledger.reviewedLocalContentWrittenAt = nil
      ledger.reviewedLocalPortableWrittenAt = nil
      ledger.transition(to: .available)
      try self.persist(ledger)
      self.additionalLocalDataReview = nil
    }
  }

  // MARK: - Initial local conversion

  private struct LegacyCapture {
    let content: SippedV3ToV4Snapshot
    let portable: SippedV4PortablePreferencesSnapshot
    let verification: SippedV4VerificationSnapshot
    let safetyBackup: SippedV13AdoptionSafetyBackupCoordinator.Result
    let legacySafetyBackupURL: URL
    let identityAssignments: SippedV4MigrationIdentityAssignments
    let hasIndependentLocalData: Bool
  }

  private func prepareInitialLocalV4() async throws -> SippedCloudAdoptionLaunchResult {
    guard var ledger, let configuration, let brandPreferencesController,
      let fridgeLayoutController
    else {
      throw SippedCloudAdoptionError.missingLedger
    }
    ledger.transition(to: .preparingLocal)
    try persist(ledger)

    let capture = try await captureLegacySource(
      ledger: ledger,
      configuration: configuration,
      brandPreferencesController: brandPreferencesController,
      fridgeLayoutController: fridgeLayoutController
    )
    // The LegacyCapture contains values only. Returning from the helper releases its V3 container
    // before this fresh V4 store is opened.
    await Task.yield()
    let preservedEvidence = try SippedPreservedStoreEvidence.capture(
      storeURL: configuration.v3StoreURL
    )

    guard var updated = self.ledger else {
      throw SippedCloudAdoptionError.missingLedger
    }
    updated.identityAssignments = capture.identityAssignments
    updated.expectedVerification = capture.verification
    updated.safetyBackup = capture.safetyBackup.evidence
    updated.legacySafetyBackupPath = capture.legacySafetyBackupURL.path
    updated.preservedV3StoreEvidence = preservedEvidence
    updated.hasIndependentLocalData = capture.hasIndependentLocalData
    updated.transition(to: .buildingLocalV4)
    try persist(updated)

    let local = try configuration.makeLocalV4Container()
    _ = try SippedV3ToV4Copy.copy(capture.content, to: local)
    _ = try SippedV4PortablePreferencesCopy.copy(capture.portable, to: local)
    updated.transition(to: .verifyingLocalV4)
    try persist(updated)
    try SippedV4VerificationSnapshot.capture(from: local).verify(
      matches: capture.verification
    )
    try preservedEvidence.verify(storeURL: configuration.v3StoreURL)
    _ = try SippedV13AdoptionSafetyBackupCoordinator(
      directoryURL: configuration.safetyBackupDirectoryURL
    ).verifiedBackupURL(matching: capture.safetyBackup.evidence)

    updated.activeStore = .localV4
    updated.transition(to: .localOnly)
    try persist(updated)
    runtimeContainer = local

    // A verified seed marker means this is a later installation. Hydrate before treating the local
    // collection as authoritative; transient discovery failures leave the safe local copy mounted.
    if configuration.cloudPermitted,
      let hydrated = try await discoverExistingCloudIfAvailable(local: local)
    {
      return hydrated
    }
    return SippedCloudAdoptionLaunchResult(
      container: local,
      safetyBackupURL: capture.safetyBackup.backupURL,
      isHydrating: false
    )
  }

  private func captureLegacySource(
    ledger: SippedCloudAdoptionLedger,
    configuration: SippedCloudAdoptionConfiguration,
    brandPreferencesController: BrandPreferencesController,
    fridgeLayoutController: FridgeLayoutController
  ) async throws -> LegacyCapture {
    let migration = try await configuration.legacyMigrationCoordinator.prepareContainer()
    var assignments = ledger.identityAssignments
    let content = try SippedV3ToV4Copy.snapshot(
      from: migration.container,
      identityAssignments: &assignments,
      migrationDate: ledger.migrationDate
    )
    let portable = try SippedV4PortablePreferencesSnapshot.capture(
      preferences: brandPreferencesController.document,
      layout: fridgeLayoutController.document,
      defaults: defaults,
      migrationDate: ledger.migrationDate
    )
    let verification = try SippedV4VerificationSnapshot.expected(
      content: content,
      portable: portable
    )

    var updated = self.ledger ?? ledger
    // Identities and the expected hash are durable before any V4 insert. An interrupted retry must
    // therefore reuse exactly the same record IDs.
    updated.identityAssignments = assignments
    updated.expectedVerification = verification
    updated.legacySafetyBackupPath = migration.safetyBackupURL.path
    updated.transition(to: .creatingSafetyBackup)
    try persist(updated)

    let safetySource = SippedV13AdoptionSafetyBackupCoordinator.Source(
      content: content,
      brandPreferences: brandPreferencesController.document,
      fridgeLayout: fridgeLayoutController.document,
      appSettings: BackupAppSettings.snapshot(defaults: defaults),
      achievementHistory: AchievementNotificationHistory(
        defaults: defaults
      ).backupDocument,
      verification: verification
    )
    let safety = try SippedV13AdoptionSafetyBackupCoordinator(
      directoryURL: configuration.safetyBackupDirectoryURL
    ).ensureVerifiedBackup(for: safetySource)
    return LegacyCapture(
      content: content,
      portable: portable,
      verification: verification,
      safetyBackup: safety,
      legacySafetyBackupURL: migration.safetyBackupURL,
      identityAssignments: assignments,
      hasIndependentLocalData: Self.hasIndependentLocalData(
        content: content,
        portable: portable,
        brandPreferences: brandPreferencesController.document,
        fridgeLayout: fridgeLayoutController.document
      )
    )
  }

  // MARK: - Cloud adoption

  private func performCloudAdoption() async throws {
    guard var ledger, let configuration, configuration.cloudPermitted else {
      throw SippedCloudAdoptionError.cloudUnavailableOnPlatform
    }
    try ledger.preservedV3StoreEvidence?.verify(storeURL: configuration.v3StoreURL)
    let source: SippedV4AdoptionSnapshot
    if ledger.seedStartedAt != nil || ledger.seedLeaseOperationID != nil {
      // Once a lease may exist remotely, its exact source is immutable. Re-reading current files
      // could otherwise replace the ledger hash while a partial cloud copy represents the earlier
      // source.
      source = try captureFrozenLocalSource(using: ledger)
    } else {
      source = try refreshAndCaptureLocalSource()
      let safety = try ensureCurrentSafetyBackup(for: source)
      ledger.expectedVerification = source.verification
      ledger.safetyBackup = safety.evidence
    }
    ledger.transition(to: .checkingAccount)
    try persist(ledger)

    let fingerprint = try await requireAvailableAccount()
    try Task.checkCancellation()
    ledger = try requireUnchangedAccount(fingerprint: fingerprint, ledger: ledger)
    // Recheck the staged values immediately before freezing the operation. A UI edit during the
    // asynchronous account lookup must not produce a lease for a different source hash.
    try requireSeedSourceStillCurrent(source)
    ledger.seedStartedAt = ledger.seedStartedAt ?? .now
    ledger.transition(to: .claimingInitialSeed)
    ledger.seedAttemptCount += 1
    try persist(ledger)

    try await requireBoundAccount(for: ledger)
    let claim = try await seedLeaseStore.claim(
      operationID: ledger.operationID,
      sourceVerificationHash: source.verification.combinedHash,
      now: .now
    )
    try Task.checkCancellation()
    switch claim {
    case .heldByAnotherDevice(let lease):
      if lease.state == .verified {
        _ = try await hydrateExistingCloud(
          lease: lease,
          local: runtimeContainer
        )
        try Task.checkCancellation()
        requestStoreReload()
        return
      }
      throw SippedCloudAdoptionError.anotherDeviceIsSeeding
    case .claimed(let lease), .resumed(let lease):
      guard lease.sourceVerificationHash == source.verification.combinedHash else {
        throw SippedCloudAdoptionError.seedSourceChangedAfterClaim
      }
      ledger.seedLeaseOperationID = lease.operationID
      ledger.transition(to: .seeding)
      try persist(ledger)
      try await seedClaimedCloudStore(
        source: source,
        lease: lease,
        ledger: ledger
      )
    }
  }

  private func seedClaimedCloudStore(
    source: SippedV4AdoptionSnapshot,
    lease: SippedCloudSeedLease,
    ledger sourceLedger: SippedCloudAdoptionLedger
  ) async throws {
    guard let configuration else {
      throw SippedCloudAdoptionError.missingConfiguration
    }
    var ledger = sourceLedger
    try requireSeedSourceStillCurrent(source)
    if ledger.seedSetupCheckpointAt == nil {
      ledger.seedSetupCheckpointAt = .now
      try persist(ledger)
    }
    let setupCheckpoint = try requiredDate(
      ledger.seedSetupCheckpointAt,
      error: .missingManagedEventCheckpoint
    )
    if lease.state == .verified, ledger.hydrationCheckpointAt == nil {
      ledger.hydrationCheckpointAt = .now
      try persist(ledger)
    }
    let verifiedLeaseHydrationCheckpoint = ledger.hydrationCheckpointAt
    let cloud = try configuration.makeCloudV4Container()

    if lease.state == .verified {
      // A verified lease is durable evidence that a previous attempt already observed a managed
      // export. Resume must not wait for a second export that an unchanged store will never emit.
      let recovery: SippedHydratedCloudSnapshot
      if let completeLocalReplica = try? SippedV4AdoptionSnapshot.capture(from: cloud) {
        // A complete local replica proves recovery can continue, but it is not evidence that a
        // managed transfer completed during this launch.
        recovery = SippedHydratedCloudSnapshot(
          snapshot: completeLocalReplica,
          successfulImportEndedAt: nil
        )
      } else {
        recovery = try await waitForHydratedSnapshot(
          in: cloud,
          lease: lease,
          after: try requiredDate(
            verifiedLeaseHydrationCheckpoint,
            error: .missingManagedEventCheckpoint
          )
        )
      }
      try await requireBoundAccount(for: ledger)
      try requireSeedSourceStillCurrent(source)
      try recovery.snapshot.verification.verify(matches: source.verification)
      ledger.cloudVerifiedAt = ledger.cloudVerifiedAt ?? .now
      ledger.exportObservedAt = ledger.exportObservedAt ?? lease.updatedAt
      ledger.completedAt = .now
      ledger.lastCloudActivityAt = .now
      if let successfulImportEndedAt = recovery.successfulImportEndedAt {
        mergeSuccessfulManagedTransfer(at: successfulImportEndedAt, into: &ledger)
      }
      ledger.activeStore = .cloudV4
      ledger.hasIndependentLocalData = false
      ledger.hydrationCheckpointAt = nil
      ledger.transition(to: .available)
      try persist(ledger)
      runtimeContainer = cloud
      requestStoreReload()
      return
    }

    // Setup/import evidence proves the managed container had an opportunity to inspect the private
    // database before local seed records are inserted.
    if lease.state == .seeding {
      _ = try await eventObserver.waitForSuccessfulEvent(
        type: .setup,
        after: setupCheckpoint,
        timeout: .seconds(20)
      )
      try Task.checkCancellation()
      ledger.initialHydrationObservedAt = .now
      try persist(ledger)
    }

    if ledger.seedExportCheckpointAt == nil {
      // Publish the checkpoint before the transaction that can trigger export. The durable event
      // journal can then recover a callback even if the process ends before the ledger advances.
      ledger.seedExportCheckpointAt = .now
      try persist(ledger)
    }
    let exportCheckpoint = try requiredDate(
      ledger.seedExportCheckpointAt,
      error: .missingManagedEventCheckpoint
    )
    if lease.state != .verified {
      try await requireBoundAccount(for: ledger)
      try requireSeedSourceStillCurrent(source)
      // Copy is transactional and idempotent by immutable syncID. This safely completes a partial
      // same-operation write but never deletes unexpected records from the private database.
      try source.copy(to: cloud)
      ledger.seedWrittenAt = .now
      ledger.transition(to: .verifyingCloudCopy)
      try persist(ledger)
      try SippedV4VerificationSnapshot.capture(from: cloud).verify(
        matches: source.verification
      )
      try await requireBoundAccount(for: ledger)
      try requireSeedSourceStillCurrent(source)
      _ = try await seedLeaseStore.mark(
        operationID: ledger.operationID,
        state: .seedWritten,
        now: .now
      )
    }

    ledger.cloudVerifiedAt = .now
    ledger.transition(to: .waitingForCloudExport)
    try persist(ledger)
    if lease.state == .seedWritten, let exportObservedAt = ledger.exportObservedAt {
      // The managed export callback is persisted before the remote lease is advanced. If the app
      // terminated in that narrow gap, this same installation can finish without waiting for an
      // export that an unchanged store will never emit.
      try await requireBoundAccount(for: ledger)
      try requireSeedSourceStillCurrent(source)
      _ = try await seedLeaseStore.mark(
        operationID: ledger.operationID,
        state: .verified,
        now: .now
      )
      try Task.checkCancellation()
      try await requireBoundAccount(for: ledger)
      try requireSeedSourceStillCurrent(source)
      ledger.completedAt = .now
      mergeSuccessfulManagedTransfer(at: exportObservedAt, into: &ledger)
      ledger.activeStore = .cloudV4
      ledger.hasIndependentLocalData = false
      ledger.transition(to: .available)
      try persist(ledger)
      runtimeContainer = cloud
      requestStoreReload()
      return
    }

    let exportEvent = try await eventObserver.waitForSuccessfulEvent(
      type: .export,
      after: exportCheckpoint,
      timeout: .seconds(30)
    )
    try Task.checkCancellation()
    try await requireBoundAccount(for: ledger)
    try requireSeedSourceStillCurrent(source)
    // Publish the callback evidence locally first. A failed lease update can then be retried
    // idempotently without manufacturing a second user-data mutation solely to trigger export.
    ledger.exportObservedAt = exportEvent.endedAt
    mergeSuccessfulManagedTransfer(at: exportEvent.endedAt, into: &ledger)
    try persist(ledger)
    _ = try await seedLeaseStore.mark(
      operationID: ledger.operationID,
      state: .verified,
      now: .now
    )
    try Task.checkCancellation()
    try await requireBoundAccount(for: ledger)
    try requireSeedSourceStillCurrent(source)
    ledger.completedAt = .now
    ledger.activeStore = .cloudV4
    ledger.hasIndependentLocalData = false
    ledger.transition(to: .available)
    try persist(ledger)
    runtimeContainer = cloud
    requestStoreReload()
  }

  private func refreshAndCaptureLocalSource() throws -> SippedV4AdoptionSnapshot {
    guard let configuration, let brandPreferencesController,
      let fridgeLayoutController, let ledger
    else {
      throw SippedCloudAdoptionError.missingConfiguration
    }
    let local: ModelContainer
    if self.ledger?.activeStore == .localV4, let runtimeContainer {
      local = runtimeContainer
    } else {
      local = try configuration.makeLocalV4Container()
    }
    if local.mainContext.hasChanges {
      try local.mainContext.saveWithRollback()
    }
    // Capture current portable files/defaults immediately before adoption, then stage those values
    // into local V4 so edits made since first conversion are part of the verified source.
    let portable = try SippedV4PortablePreferencesSnapshot.captureRefreshing(
      preferences: brandPreferencesController.document,
      layout: fridgeLayoutController.document,
      defaults: defaults,
      existingIn: local,
      migrationDate: ledger.migrationDate
    )
    _ = try SippedV4PortablePreferencesCopy.replaceLocalSnapshot(
      portable,
      in: local
    )
    return try SippedV4AdoptionSnapshot.capture(from: local)
  }

  private func captureCurrentLocalV4Source() throws -> SippedV4AdoptionSnapshot {
    guard let configuration else {
      throw SippedCloudAdoptionError.missingConfiguration
    }
    let local: ModelContainer
    if self.ledger?.activeStore == .localV4, let runtimeContainer {
      local = runtimeContainer
    } else {
      local = try configuration.makeLocalV4Container()
    }
    return try SippedV4AdoptionSnapshot.capture(from: local)
  }

  private func captureFrozenLocalSource(
    using ledger: SippedCloudAdoptionLedger
  ) throws -> SippedV4AdoptionSnapshot {
    guard let expected = ledger.expectedVerification,
      let safetyEvidence = ledger.safetyBackup,
      let configuration
    else {
      throw SippedCloudAdoptionError.missingFrozenSeedEvidence
    }
    let source = try captureCurrentLocalV4Source()
    guard source.verification == expected else {
      throw SippedCloudAdoptionError.seedSourceChangedAfterClaim
    }
    _ = try SippedV13AdoptionSafetyBackupCoordinator(
      directoryURL: configuration.safetyBackupDirectoryURL
    ).verifiedBackupURL(matching: safetyEvidence)
    return source
  }

  private func requireSeedSourceStillCurrent(
    _ frozen: SippedV4AdoptionSnapshot
  ) throws {
    guard let ledger, let brandPreferencesController, let fridgeLayoutController else {
      throw SippedCloudAdoptionError.missingConfiguration
    }
    let current = try captureCurrentLocalV4Source()
    guard current.verification == frozen.verification else {
      throw SippedCloudAdoptionError.seedSourceChangedAfterClaim
    }
    let currentPortableValues = try SippedV4PortablePreferencesSnapshot.capture(
      preferences: brandPreferencesController.document,
      layout: fridgeLayoutController.document,
      defaults: defaults,
      migrationDate: ledger.migrationDate
    )
    guard currentPortableValues.hasSameUserValues(as: frozen.portable) else {
      throw SippedCloudAdoptionError.seedSourceChangedAfterClaim
    }
  }

  private func ensureCurrentSafetyBackup(
    for source: SippedV4AdoptionSnapshot
  ) throws -> SippedV13AdoptionSafetyBackupCoordinator.Result {
    guard let configuration, let brandPreferencesController,
      let fridgeLayoutController
    else {
      throw SippedCloudAdoptionError.missingConfiguration
    }
    return try SippedV13AdoptionSafetyBackupCoordinator(
      directoryURL: configuration.safetyBackupDirectoryURL
    ).ensureVerifiedBackup(
      for: .init(
        content: source.content,
        brandPreferences: brandPreferencesController.document,
        fridgeLayout: fridgeLayoutController.document,
        appSettings: BackupAppSettings.snapshot(defaults: defaults),
        achievementHistory: AchievementNotificationHistory(
          defaults: defaults
        ).backupDocument,
        // The historical adoption archive remains the frozen v13 physical-collection contract.
        // Packaging participates in the verified seed and stays recoverable in the preserved V5
        // local store plus ordinary v16 backups, but is not falsely claimed by this v13 manifest.
        verification: try SippedV4VerificationSnapshot.expected(
          content: source.content,
          portable: source.portable
        )
      ))
  }

  // MARK: - Ongoing managed-import reconciliation

  private func scheduleRemoteReconciliation(
    for evidence: SippedCloudManagedEventEvidence
  ) {
    if evidence.type == .export {
      guard ledger?.activeStore == .cloudV4,
        ledger?.state == .available || ledger?.state == .additionalLocalData
      else { return }
      if evidence.succeeded {
        // A later successful managed export is the only evidence used to clear the delayed-sync
        // warning. Sipped never claims that every device has already observed the change.
        managedExportFailureMessage = nil
        // A journal or ledger write failure leaves the previous honest timestamp visible.
        try? persistSuccessfulOngoingTransfer(at: evidence.endedAt)
      } else {
        let detail = evidence.errorDescription.map { " \($0)" } ?? ""
        // SwiftData keeps the local transaction after quota, network or asset upload failures.
        // Reporting that fact avoids prompting a destructive photo removal as a recovery step.
        managedExportFailureMessage =
          "The latest iCloud upload was delayed. Your photo and other edits remain saved on this device, and the system will retry automatically.\(detail)"
      }
      return
    }
    guard evidence.type == .import else { return }
    guard evidence.succeeded else {
      if ledger?.activeStore == .cloudV4,
        ledger?.state == .available || ledger?.state == .additionalLocalData
      {
        remoteReconciliationFailureMessage =
          evidence.errorDescription
          ?? "The latest iCloud import failed. Your existing local replica remains available."
      }
      return
    }
    guard ledger?.activeStore == .cloudV4,
      ledger?.state == .available || ledger?.state == .additionalLocalData
    else { return }
    // Only the mounted cloud replica can invalidate Root-owned derived indexes. Managed imports
    // from a dormant or pre-cutover container are irrelevant to the currently displayed store.
    managedImportRevision &+= 1
    pendingRemoteImportEndedAt = max(
      pendingRemoteImportEndedAt ?? evidence.endedAt,
      evidence.endedAt
    )
    guard remoteReconciliationTask == nil else { return }

    remoteReconciliationTask = Task { @MainActor [weak self] in
      guard let self else { return }
      defer { self.remoteReconciliationTask = nil }
      // Import notifications can arrive back-to-back. Coalescing them keeps reconciliation
      // idempotent and avoids repeatedly projecting the same portable preference snapshot.
      await Task.yield()
      while let endedAt = self.pendingRemoteImportEndedAt {
        self.pendingRemoteImportEndedAt = nil
        await self.reconcileCompletedRemoteImport(endedAt: endedAt)
      }
    }
  }

  private func reconcileCompletedRemoteImport(endedAt: Date) async {
    guard ledger?.activeStore == .cloudV4,
      ledger?.state == .available || ledger?.state == .additionalLocalData,
      let cloud = runtimeContainer
    else { return }

    // Reconciliation can produce managed writes (for example, removing a duplicate tag). Refresh
    // the account binding first so no repair is ever exported under a different iCloud account.
    // Store decisions require the newest completed query, including a notification that overtook
    // this refresh. Cancellation stops reconciliation without applying an older account binding.
    guard let snapshot = try? await accountMonitor.refreshCurrentSnapshot() else { return }
    accountSnapshot = snapshot
    guard case .available(let fingerprint) = accountSnapshot else { return }
    // The account refresh suspends this MainActor method. Re-read the ledger afterwards so a newer
    // managed export or state transition cannot be overwritten by a stale pre-await copy.
    guard let currentLedger = ledger,
      currentLedger.activeStore == .cloudV4,
      currentLedger.state == .available || currentLedger.state == .additionalLocalData
    else { return }
    guard currentLedger.accountFingerprint == fingerprint else {
      handleAccountSnapshot(accountSnapshot)
      return
    }

    do {
      _ = try SippedV4Reconciler.reconcile(in: cloud, scope: .completeGraph)
      try PackagingVariantStore.reconcile(in: cloud.mainContext)
      if let brandPreferencesController, let fridgeLayoutController,
        let portable = try? SippedV4PortablePreferencesSnapshot.capture(from: cloud)
      {
        // A partial portable document is an expected hydration state. Apply only a complete,
        // validated snapshot and let a later managed import retry otherwise.
        try SippedV4PortablePreferencesHydrator.apply(
          portable,
          brandPreferencesController: brandPreferencesController,
          fridgeLayoutController: fridgeLayoutController,
          defaults: defaults
        )
      }
      try persistSuccessfulOngoingTransfer(at: endedAt)
      remoteReconciliationFailureMessage = nil
    } catch {
      // The managed local replica remains mounted and readable. A failed repair never falls back
      // by overwriting either cloud data or the preserved local V4 recovery copy.
      remoteReconciliationFailureMessage =
        "Sipped received iCloud changes but could not reconcile them safely. \(error.localizedDescription)"
    }
  }

  // MARK: - Existing cloud hydration and launch

  private func discoverExistingCloudIfAvailable(
    local: ModelContainer
  ) async throws -> SippedCloudAdoptionLaunchResult? {
    // Discovery must await a superseding notification rather than trust the preceding snapshot.
    accountSnapshot = try await accountMonitor.refreshCurrentSnapshot()
    guard case .available(let fingerprint) = accountSnapshot else { return nil }
    guard var ledger else { throw SippedCloudAdoptionError.missingLedger }
    if let savedFingerprint = ledger.accountFingerprint,
      savedFingerprint != fingerprint
    {
      pause(
        reason: .accountChanged,
        message: "The iCloud account changed. Sipped kept the verified local copy and did not inspect or merge the new account."
      )
      return nil
    }
    let lease: SippedCloudSeedLease
    do {
      guard let current = try await seedLeaseStore.currentLease() else { return nil }
      lease = current
    } catch is CancellationError {
      return nil
    } catch {
      pause(reason: .cloudUnavailable, message: error.localizedDescription)
      return nil
    }
    guard lease.state == .verified else {
      pause(
        reason: .anotherDeviceIsSeeding,
        message: "Another device is still preparing the first iCloud copy."
      )
      return nil
    }
    ledger = try requireUnchangedAccount(fingerprint: fingerprint, ledger: ledger)
    try persist(ledger)
    do {
      return try await hydrateExistingCloud(lease: lease, local: local)
    } catch is CancellationError {
      // Account monitoring or the explicit Cancel action has already persisted the authoritative
      // reason. Returning local must not relabel that cancellation as a verification failure.
      return nil
    } catch {
      // A second device stays on its independently verified local V4 copy until managed
      // hydration can be proven. No local record is uploaded by this fallback.
      pause(
        reason: pauseReason(for: error),
        message: error.localizedDescription
      )
      return nil
    }
  }

  private func retryExistingCloudDiscoveryIfNeeded() {
    guard !isPerformingAction,
      let ledger,
      ledger.state == .localOnly,
      ledger.activeStore == .localV4,
      ledger.cloudDiscoveryOptedOutAt == nil,
      configuration?.cloudPermitted == true,
      let local = runtimeContainer
    else { return }

    startUserAction {
      if let hydrated = try await self.discoverExistingCloudIfAvailable(
        local: local
      ) {
        self.runtimeContainer = hydrated.container
        self.requestStoreReload()
      }
    }
  }

  private func hydrateExistingCloud(
    lease: SippedCloudSeedLease,
    local: ModelContainer?
  ) async throws -> SippedCloudAdoptionLaunchResult {
    guard var ledger, let configuration, let brandPreferencesController,
      let fridgeLayoutController
    else {
      throw SippedCloudAdoptionError.missingConfiguration
    }
    try ledger.preservedV3StoreEvidence?.verify(storeURL: configuration.v3StoreURL)
    if let local {
      runtimeContainer = local
      let currentLocal = try refreshAndCaptureLocalSource()
      let changedSinceBaseline =
        ledger.expectedVerification.map { $0 != currentLocal.verification }
        ?? true
      ledger.hasIndependentLocalData =
        ledger.hasIndependentLocalData || changedSinceBaseline
      if ledger.hasIndependentLocalData {
        // A local edit made while discovery was offline must receive a fresh verified v13 archive
        // before cloud becomes primary. The older archive and local V4 store remain untouched.
        ledger.safetyBackup = try ensureCurrentSafetyBackup(
          for: currentLocal
        ).evidence
        ledger.expectedVerification = currentLocal.verification
      }
    }
    if ledger.hydrationCheckpointAt == nil {
      // Persist before opening the managed store so an import that completes just before process
      // termination can be recovered from the device-local event journal.
      ledger.hydrationCheckpointAt = .now
    }
    ledger.transition(to: .waitingForInitialHydration)
    try persist(ledger)
    let hydrationCheckpoint = try requiredDate(
      ledger.hydrationCheckpointAt,
      error: .missingManagedEventCheckpoint
    )
    let cloud = try configuration.makeCloudV4Container()
    let hydration = try await waitForHydratedSnapshot(
      in: cloud,
      lease: lease,
      after: hydrationCheckpoint
    )
    try Task.checkCancellation()
    // Hydration may span several managed imports. Revalidate the bound account immediately before
    // committing the cloud store as primary.
    try await requireBoundAccount(for: ledger)
    ledger.initialHydrationObservedAt = .now
    ledger.lastCloudActivityAt = .now
    if let successfulImportEndedAt = hydration.successfulImportEndedAt {
      mergeSuccessfulManagedTransfer(at: successfulImportEndedAt, into: &ledger)
    }
    ledger.activeStore = .cloudV4
    ledger.hydrationCheckpointAt = nil
    if ledger.hasIndependentLocalData, local != nil {
      ledger.transition(to: .additionalLocalData)
    } else {
      ledger.completedAt = .now
      ledger.transition(to: .available)
    }
    // Commit the selected store before projecting its portable values. If termination happens
    // between these steps, the next cloud launch deterministically reapplies the same snapshot;
    // the ledger can never claim local V4 while external files/defaults contain cloud values.
    try persist(ledger)
    try SippedV4PortablePreferencesHydrator.apply(
      hydration.snapshot.portable,
      brandPreferencesController: brandPreferencesController,
      fridgeLayoutController: fridgeLayoutController,
      defaults: defaults
    )
    runtimeContainer = cloud
    return SippedCloudAdoptionLaunchResult(
      container: cloud,
      safetyBackupURL: safetyBackupURL,
      isHydrating: false
    )
  }

  private func waitForHydratedSnapshot(
    in cloud: ModelContainer,
    lease: SippedCloudSeedLease,
    after startedAt: Date
  ) async throws -> SippedHydratedCloudSnapshot {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(30))
    while clock.now < deadline {
      try Task.checkCancellation()
      let events = try await eventObserver.events(since: startedAt)
      let importEvents = events.filter { $0.type == .import }.sorted {
        $0.endedAt < $1.endedAt
      }
      if let latestImport = importEvents.last {
        if !latestImport.succeeded {
          throw SippedCloudAdoptionError.initialHydrationFailed(
            latestImport.errorDescription ?? "The managed import failed."
          )
        }
      }
      if let snapshot = try? SippedV4AdoptionSnapshot.capture(from: cloud) {
        if snapshot.verification.combinedHash == lease.sourceVerificationHash {
          return SippedHydratedCloudSnapshot(
            snapshot: snapshot,
            successfulImportEndedAt: importEvents.last?.succeeded == true
              ? importEvents.last?.endedAt
              : nil
          )
        }
      }
      if importEvents.last?.succeeded == true {
        // A different complete hash after a successful managed import is a legitimate evolved
        // replica, not evidence that this device may seed its independent local copy. Run the
        // same idempotent repair used for ongoing imports, then verify the complete result.
        _ = try SippedV4Reconciler.reconcile(in: cloud, scope: .completeGraph)
        try PackagingVariantStore.reconcile(in: cloud.mainContext)
        if let reconciled = try? SippedV4AdoptionSnapshot.capture(from: cloud) {
          return SippedHydratedCloudSnapshot(
            snapshot: reconciled,
            successfulImportEndedAt: importEvents.last?.endedAt
          )
        }
      }
      try await Task.sleep(for: .milliseconds(200))
    }
    throw SippedCloudAdoptionError.initialHydrationTimedOut
  }

  private func openCloudForExistingAdoption() async throws -> SippedCloudAdoptionLaunchResult {
    guard var ledger, let configuration else {
      throw SippedCloudAdoptionError.missingConfiguration
    }
    try ledger.preservedV3StoreEvidence?.verify(storeURL: configuration.v3StoreURL)
    // A notification may overtake the launch check. Await its authority before choosing a store.
    accountSnapshot = try await accountMonitor.refreshCurrentSnapshot()
    let hasVerifiedAvailableAccount: Bool
    switch accountSnapshot {
    case .available(let fingerprint):
      do {
        ledger = try requireUnchangedAccount(
          fingerprint: fingerprint,
          ledger: ledger
        )
        try persist(ledger)
        hasVerifiedAvailableAccount = true
      } catch SippedCloudAdoptionError.accountChanged {
        return try pauseAndOpenVerifiedLocalV4(
          reason: .accountChanged,
          message: "The iCloud account changed. Sipped restored the preserved local copy and did not merge either account."
        )
      }
    case .noAccount, .restricted:
      return try pauseAndOpenVerifiedLocalV4(
        reason: .cloudUnavailable,
        message: "iCloud is signed out or restricted. Sipped restored the preserved local copy without changing cloud records."
      )
    case .temporarilyUnavailable, .couldNotDetermine:
      // Offline launch is allowed only from an already complete managed local replica. No lease,
      // import or cloud write is attempted until the saved account can be verified again.
      hasVerifiedAvailableAccount = false
    }

    if ledger.hydrationCheckpointAt == nil {
      ledger.hydrationCheckpointAt = .now
      try persist(ledger)
    }
    let hydrationCheckpoint = try requiredDate(
      ledger.hydrationCheckpointAt,
      error: .missingManagedEventCheckpoint
    )
    let cloud = try configuration.makeCloudV4Container()
    let available: SippedHydratedCloudSnapshot
    if let completeSnapshot = try? await SippedV4AdoptionSnapshot.captureForLaunch(from: cloud) {
      try Task.checkCancellation()
      // A complete cached graph can contain logical duplicates imported while Sipped was not
      // running. Repair it before projecting portable values or presenting the collection.
      let reconciliation = try SippedV4Reconciler.reconcile(in: cloud, scope: .completeGraph)
      let packagingChanged = try PackagingVariantStore.reconcile(in: cloud.mainContext)
      let snapshot: SippedV4AdoptionSnapshot
      if reconciliation.totalChanges == 0 && !packagingChanged {
        // Both repair passes were no-ops, so the verified immutable capture remains current. This
        // avoids repeating the complete graph fetch and consistency verification on every launch.
        snapshot = completeSnapshot
      } else {
        snapshot = try await SippedV4AdoptionSnapshot.captureForLaunch(from: cloud)
      }
      available = SippedHydratedCloudSnapshot(
        snapshot: snapshot,
        successfulImportEndedAt: nil
      )
      // A complete cached replica needs no import evidence. Clear any checkpoint left by a process
      // that terminated after the store became complete but before it advanced the ledger.
      ledger.hydrationCheckpointAt = nil
      try persist(ledger)
    } else {
      try Task.checkCancellation()
      guard hasVerifiedAvailableAccount else {
        return try pauseAndOpenVerifiedLocalV4(
          reason: .cloudUnavailable,
          message: "The cached iCloud copy is incomplete while the account is unavailable. Sipped restored the preserved local copy."
        )
      }
      guard let lease = try await seedLeaseStore.currentLease(),
        lease.state == .verified
      else {
        throw SippedCloudAdoptionError.initialHydrationTimedOut
      }
      let previousState = ledger.state
      ledger.transition(to: .waitingForInitialHydration)
      try persist(ledger)
      available = try await waitForHydratedSnapshot(
        in: cloud,
        lease: lease,
        after: hydrationCheckpoint
      )
      try await requireBoundAccount(for: ledger)
      ledger.initialHydrationObservedAt = .now
      if let successfulImportEndedAt = available.successfulImportEndedAt {
        mergeSuccessfulManagedTransfer(at: successfulImportEndedAt, into: &ledger)
      }
      ledger.hydrationCheckpointAt = nil
      ledger.transition(to: previousState)
      try persist(ledger)
    }
    if let brandPreferencesController, let fridgeLayoutController {
      // Reapply on every cloud launch. This is the compensation step for termination after the
      // ledger selected cloud V4 but before its portable projection reached JSON/UserDefaults.
      try SippedV4PortablePreferencesHydrator.apply(
        available.snapshot.portable,
        brandPreferencesController: brandPreferencesController,
        fridgeLayoutController: fridgeLayoutController,
        defaults: defaults
      )
    }
    runtimeContainer = cloud
    return SippedCloudAdoptionLaunchResult(
      container: cloud,
      safetyBackupURL: safetyBackupURL,
      isHydrating: false
    )
  }

  private func resumeInterruptedSeedForLaunch() async throws -> SippedCloudAdoptionLaunchResult {
    guard let configuration else {
      throw SippedCloudAdoptionError.missingConfiguration
    }
    let local = try configuration.makeLocalV4Container()
    runtimeContainer = local
    do {
      try await performCloudAdoption()
      if self.ledger?.activeStore == .cloudV4 {
        return try await openCloudForExistingAdoption()
      }
    } catch is CancellationError {
      // The account-change handler publishes the local fallback before cancelling this launch.
      // Preserve that durable reason and return the already verified local container.
    } catch {
      pause(reason: pauseReason(for: error), message: error.localizedDescription)
    }
    return SippedCloudAdoptionLaunchResult(
      container: local,
      safetyBackupURL: safetyBackupURL,
      isHydrating: false
    )
  }

  private func resumeInterruptedHydrationForLaunch()
    async throws -> SippedCloudAdoptionLaunchResult
  {
    guard var ledger, let configuration else {
      throw SippedCloudAdoptionError.missingConfiguration
    }
    let local = try configuration.makeLocalV4Container()
    runtimeContainer = local
    do {
      let fingerprint = try await requireAvailableAccount()
      ledger = try requireUnchangedAccount(fingerprint: fingerprint, ledger: ledger)
      try persist(ledger)
      guard let lease = try await seedLeaseStore.currentLease(),
        lease.state == .verified
      else {
        throw SippedCloudAdoptionError.anotherDeviceIsSeeding
      }
      return try await hydrateExistingCloud(lease: lease, local: local)
    } catch is CancellationError {
      // A concurrent account update has already selected and described the local fallback.
      return SippedCloudAdoptionLaunchResult(
        container: local,
        safetyBackupURL: safetyBackupURL,
        isHydrating: false
      )
    } catch {
      pause(reason: pauseReason(for: error), message: error.localizedDescription)
      return SippedCloudAdoptionLaunchResult(
        container: local,
        safetyBackupURL: safetyBackupURL,
        isHydrating: false
      )
    }
  }

  private func completeInterruptedLocalRestore() throws
    -> SippedCloudAdoptionLaunchResult
  {
    guard var ledger else {
      throw SippedCloudAdoptionError.missingLedger
    }
    let result = try openVerifiedLocalV4()
    // This state is itself the recovery marker. Reapply idempotently before completing it so a
    // process death can never leave local V4 selected with the former cloud projection.
    try restorePortablePreferences(from: result.container)
    ledger.activeStore = .localV4
    ledger.transition(to: .localOnly)
    try persist(ledger)
    return result
  }

  private func resumeExistingCloudHydrationIfPresent() async throws -> Bool {
    guard var ledger, let local = runtimeContainer,
      let lease = try await seedLeaseStore.currentLease(),
      lease.state == .verified
    else { return false }
    let fingerprint = try await requireAvailableAccount()
    ledger = try requireUnchangedAccount(fingerprint: fingerprint, ledger: ledger)
    try persist(ledger)
    _ = try await hydrateExistingCloud(lease: lease, local: local)
    return true
  }

  private func openVerifiedLocalV4ForLaunch() async throws -> SippedCloudAdoptionLaunchResult {
    guard let configuration, let ledger else {
      throw SippedCloudAdoptionError.missingConfiguration
    }
    try ledger.preservedV3StoreEvidence?.verify(storeURL: configuration.v3StoreURL)
    let local = try configuration.makeLocalV4Container()
    let actual = try await SippedV4VerificationSnapshot.captureForLaunch(from: local)
    return try verifiedLocalV4Result(local, actual: actual)
  }

  private func openVerifiedLocalV4() throws -> SippedCloudAdoptionLaunchResult {
    guard let configuration, let ledger else {
      throw SippedCloudAdoptionError.missingConfiguration
    }
    try ledger.preservedV3StoreEvidence?.verify(storeURL: configuration.v3StoreURL)
    let local = try configuration.makeLocalV4Container()
    let actual = try SippedV4VerificationSnapshot.capture(from: local)
    return try verifiedLocalV4Result(local, actual: actual)
  }

  private func verifiedLocalV4Result(
    _ local: ModelContainer, actual: SippedV4VerificationSnapshot
  ) throws -> SippedCloudAdoptionLaunchResult {
    guard let ledger else { throw SippedCloudAdoptionError.missingLedger }
    if ledger.state != .localOnly && ledger.state != .paused
      && ledger.state != .awaitingAuthority
    {
      try ledger.expectedVerification.map { try actual.verify(matches: $0) }
    }
    runtimeContainer = local
    return SippedCloudAdoptionLaunchResult(
      container: local,
      safetyBackupURL: safetyBackupURL,
      isHydrating: false
    )
  }

  private func pauseAndOpenVerifiedLocalV4(
    reason: SippedCloudAdoptionPauseReason,
    message: String
  ) throws -> SippedCloudAdoptionLaunchResult {
    guard var ledger else {
      throw SippedCloudAdoptionError.missingLedger
    }
    let result = try openVerifiedLocalV4()
    // Restore the complete local projection while the ledger still points at cloud. If the process
    // ends here, the next account check repeats this compensation before publishing the pause.
    try restorePortablePreferences(from: result.container)
    ledger.pause(reason: reason, message: message)
    ledger.activeStore = .localV4
    try persist(ledger)
    return result
  }

  private func restorePortablePreferences(from local: ModelContainer) throws {
    guard let brandPreferencesController, let fridgeLayoutController else {
      throw SippedCloudAdoptionError.missingConfiguration
    }
    let portable = try SippedV4PortablePreferencesSnapshot.capture(from: local)
    try SippedV4PortablePreferencesHydrator.apply(
      portable,
      brandPreferencesController: brandPreferencesController,
      fridgeLayoutController: fridgeLayoutController,
      defaults: defaults
    )
  }

  private func mergeSuccessfulManagedTransfer(
    at endedAt: Date,
    into ledger: inout SippedCloudAdoptionLedger
  ) {
    // Both fields remain monotonic, but only the new evidence-specific field is shown as an exact
    // transfer time. The legacy activity value retains its broader recovery semantics.
    ledger.lastCloudActivityAt = max(ledger.lastCloudActivityAt ?? endedAt, endedAt)
    ledger.lastSuccessfulManagedTransferAt = max(
      ledger.lastSuccessfulManagedTransferAt ?? endedAt,
      endedAt
    )
  }

  private func persistSuccessfulOngoingTransfer(at endedAt: Date) throws {
    guard var currentLedger = ledger,
      currentLedger.activeStore == .cloudV4,
      currentLedger.state == .available || currentLedger.state == .additionalLocalData
    else { return }

    // Read self.ledger at the commit point. Import reconciliation crosses an async account check,
    // so carrying its earlier value here could erase a newer export callback.
    mergeSuccessfulManagedTransfer(at: endedAt, into: &currentLedger)
    try persist(currentLedger)
  }

  // MARK: - Durable state helpers

  private func requireAvailableAccount() async throws -> String {
    // Every lease/copy boundary waits for current evidence so a superseded fingerprint cannot
    // authorise a write or turn an unrelated refresh into a user-cancelled adoption.
    accountSnapshot = try await accountMonitor.refreshCurrentSnapshot()
    guard case .available(let fingerprint) = accountSnapshot else {
      throw SippedCloudAdoptionError.accountUnavailable(accountSnapshot)
    }
    return fingerprint
  }

  private func requireUnchangedAccount(
    fingerprint: String,
    ledger: SippedCloudAdoptionLedger
  ) throws -> SippedCloudAdoptionLedger {
    var updated = ledger
    if let saved = updated.accountFingerprint, saved != fingerprint {
      throw SippedCloudAdoptionError.accountChanged
    }
    updated.accountFingerprint = fingerprint
    return updated
  }

  private func requireBoundAccount(
    for ledger: SippedCloudAdoptionLedger
  ) async throws {
    guard ledger.accountFingerprint != nil else {
      throw SippedCloudAdoptionError.accountChanged
    }
    let fingerprint = try await requireAvailableAccount()
    _ = try requireUnchangedAccount(fingerprint: fingerprint, ledger: ledger)
    try Task.checkCancellation()
  }

  private func requiredDate(
    _ date: Date?,
    error: SippedCloudAdoptionError
  ) throws -> Date {
    guard let date else { throw error }
    return date
  }

  private func ledgerStore() throws -> SippedCloudAdoptionLedgerStore {
    guard let configuration else {
      throw SippedCloudAdoptionError.missingConfiguration
    }
    return try SippedCloudAdoptionLedgerStore(
      directoryURL: configuration.adoptionDirectoryURL
    )
  }

  private func persistCurrentLedger() throws {
    guard let ledger else { throw SippedCloudAdoptionError.missingLedger }
    try persist(ledger)
  }

  private func persist(_ ledger: SippedCloudAdoptionLedger) throws {
    try ledgerStore().write(ledger)
    self.ledger = ledger
  }

  private func validatedPaths(
    in ledger: SippedCloudAdoptionLedger,
    configuration: SippedCloudAdoptionConfiguration
  ) throws -> SippedCloudAdoptionLedger {
    if ledger.preservedV3StorePath == configuration.v3StoreURL.path,
      ledger.localV4StorePath == configuration.localV4StoreURL.path,
      ledger.cloudV4StorePath == configuration.cloudV4StoreURL.path
    {
      return ledger
    }

    let savedStoreURLs = [
      URL(fileURLWithPath: ledger.preservedV3StorePath),
      URL(fileURLWithPath: ledger.localV4StorePath),
      URL(fileURLWithPath: ledger.cloudV4StorePath),
    ].map(\.standardizedFileURL)
    let configuredStoreURLs = [
      configuration.v3StoreURL,
      configuration.localV4StoreURL,
      configuration.cloudV4StoreURL,
    ].map(\.standardizedFileURL)
    let savedDirectories = Set(
      savedStoreURLs.map { $0.deletingLastPathComponent().path }
    )
    let configuredDirectories = Set(
      configuredStoreURLs.map { $0.deletingLastPathComponent().path }
    )
    let storeNamesMatch = zip(savedStoreURLs, configuredStoreURLs).allSatisfy {
      $0.lastPathComponent == $1.lastPathComponent
    }
    guard savedDirectories.count == 1,
      configuredDirectories.count == 1,
      savedDirectories != configuredDirectories,
      storeNamesMatch,
      let configuredDirectory = configuredDirectories.first,
      Self.isDescendant(
        configuration.adoptionDirectoryURL,
        ofDirectoryAtPath: configuredDirectory
      ),
      Self.isDescendant(
        configuration.safetyBackupDirectoryURL,
        ofDirectoryAtPath: configuredDirectory
      ),
      savedStoreURLs.allSatisfy({ !Self.storeFamilyExists(at: $0) })
    else {
      throw SippedCloudAdoptionError.storePathMismatch
    }

    let hasCompletedLocalConversion: Bool
    switch ledger.state {
    case .preparingLocal, .creatingSafetyBackup, .buildingLocalV4,
      .verifyingLocalV4:
      hasCompletedLocalConversion = false
    default:
      hasCompletedLocalConversion = true
    }
    if hasCompletedLocalConversion {
      // A completed adoption record is accepted at its new sandbox location only when both the
      // immutable V3 source evidence and the expected local V4 store are present. This permits an
      // OS container move while rejecting a copied ledger pointed at a different store family.
      guard let preservedEvidence = ledger.preservedV3StoreEvidence,
        FileManager.default.fileExists(
          atPath: configuration.localV4StoreURL.path
        )
      else {
        throw SippedCloudAdoptionError.storePathMismatch
      }
      try preservedEvidence.verify(storeURL: configuration.v3StoreURL)
    } else if let preservedEvidence = ledger.preservedV3StoreEvidence {
      try preservedEvidence.verify(storeURL: configuration.v3StoreURL)
    }

    var rebased = ledger
    rebased.rebaseStorePaths(
      preservedV3StoreURL: configuration.v3StoreURL,
      localV4StoreURL: configuration.localV4StoreURL,
      cloudV4StoreURL: configuration.cloudV4StoreURL
    )
    return rebased
  }

  private static func isDescendant(
    _ url: URL,
    ofDirectoryAtPath directoryPath: String
  ) -> Bool {
    let directory = URL(fileURLWithPath: directoryPath).standardizedFileURL.path
    let candidate = url.standardizedFileURL.path
    let prefix = directory.hasSuffix("/") ? directory : directory + "/"
    return candidate == directory || candidate.hasPrefix(prefix)
  }

  private static func storeFamilyExists(at storeURL: URL) -> Bool {
    // Main, WAL and SHM files all belong to one SQLite store family. Any surviving old component
    // makes the relocation ambiguous, so adoption continues to fail closed.
    ["", "-wal", "-shm"].contains { suffix in
      FileManager.default.fileExists(atPath: storeURL.path + suffix)
    }
  }

  private func pause(
    reason: SippedCloudAdoptionPauseReason,
    message: String
  ) {
    guard var ledger else { return }
    let wasCloudActive = ledger.activeStore == .cloudV4
    do {
      if wasCloudActive {
        // Restore both halves before the durable ledger says local. A terminated compensation
        // leaves the previous cloud state, whose launch path retries the same verified fallback.
        let local = try openVerifiedLocalV4()
        try restorePortablePreferences(from: local.container)
      }
      ledger.pause(reason: reason, message: message)
      ledger.activeStore = .localV4
      try persist(ledger)
      guard wasCloudActive else { return }
      runtimeContainer = nil
      requestStoreReload()
    } catch {
      // Keep the cloud runtime quarantined even when local verification itself fails. The next
      // launch will surface the durable failure instead of accepting more ambiguous cloud edits.
      runtimeContainer = nil
      requestStoreReload()
    }
  }

  private func startUserAction(
    _ action: @escaping @MainActor () async throws -> Void
  ) {
    guard !isPerformingAction else { return }
    isPerformingAction = true
    activeActionTask = Task { @MainActor [weak self] in
      guard let self else { return }
      defer {
        self.isPerformingAction = false
        self.activeActionTask = nil
      }
      do {
        try await action()
      } catch is CancellationError {
        // Account monitoring and explicit cancellation persist their reason before cancelling the
        // task. Preserve that durable explanation instead of relabelling every cancellation as a
        // user action when the cancelled task reaches this handler.
        if self.ledger?.state != .paused {
          self.pause(reason: .userCancelled, message: "iCloud setup was cancelled.")
        }
      } catch {
        self.pause(
          reason: self.pauseReason(for: error),
          message: error.localizedDescription
        )
      }
    }
  }

  private func handleAccountSnapshot(_ snapshot: SippedCloudAccountSnapshot) {
    accountSnapshot = snapshot
    guard var ledger else { return }

    if !snapshot.isAvailable,
      [
        .checkingAccount, .waitingForInitialHydration, .claimingInitialSeed,
        .seeding, .verifyingCloudCopy, .waitingForCloudExport,
      ].contains(ledger.state)
    {
      activeActionTask?.cancel()
      launchPreparation?.task.cancel()
      ledger.pause(
        reason: .cloudUnavailable,
        message: "iCloud became unavailable. The verified local copy remains selected."
      )
      ledger.activeStore = .localV4
      try? persist(ledger)
      return
    }

    if ledger.activeStore == .cloudV4,
      ledger.state == .available || ledger.state == .additionalLocalData,
      snapshot == .noAccount || snapshot == .restricted
    {
      // During launch, openCloudForExistingAdoption performs the same fallback and returns its
      // container directly. A mounted runtime must be quarantined immediately so signed-out edits
      // can never queue against a subsequently selected account.
      guard runtimeContainer != nil else { return }
      activeActionTask?.cancel()
      launchPreparation?.task.cancel()
      do {
        _ = try pauseAndOpenVerifiedLocalV4(
          reason: .cloudUnavailable,
          message: "iCloud is signed out or restricted. Sipped restored the preserved local copy without changing cloud records."
        )
      } catch {
        pause(reason: .verificationFailed, message: error.localizedDescription)
      }
      runtimeContainer = nil
      requestStoreReload()
      return
    }

    guard let saved = ledger.accountFingerprint,
      case .available(let current) = snapshot, saved != current
    else { return }

    // A launch with no mounted runtime handles the changed fingerprint inside
    // openCloudForExistingAdoption and can return the local fallback without cancellation.
    guard runtimeContainer != nil else { return }
    activeActionTask?.cancel()
    launchPreparation?.task.cancel()
    let wasCloudActive = ledger.activeStore == .cloudV4
    let alreadyPausedForChange =
      ledger.state == .paused && ledger.pauseReason == .accountChanged
    if wasCloudActive {
      do {
        _ = try pauseAndOpenVerifiedLocalV4(
          reason: .accountChanged,
          message: "The iCloud account changed. Sipped restored the preserved local copy and did not merge either account."
        )
      } catch {
        pause(reason: .verificationFailed, message: error.localizedDescription)
      }
    } else {
      ledger.pause(
        reason: .accountChanged,
        message: "The iCloud account changed. Sipped will not merge data from different accounts."
      )
      ledger.activeStore = .localV4
      try? persist(ledger)
    }
    if wasCloudActive {
      runtimeContainer = nil
    }
    if wasCloudActive && !alreadyPausedForChange {
      requestStoreReload()
    }
  }

  private func pauseReason(for error: Error) -> SippedCloudAdoptionPauseReason {
    if let adoptionError = error as? SippedCloudAdoptionError {
      switch adoptionError {
      case .accountChanged:
        return .accountChanged
      case .accountUnavailable, .cloudUnavailableOnPlatform:
        return .cloudUnavailable
      case .anotherDeviceIsSeeding:
        return .anotherDeviceIsSeeding
      case .initialHydrationFailed, .initialHydrationTimedOut:
        return .initialHydrationFailed
      default:
        return .verificationFailed
      }
    }
    if error is SippedCloudManagedEventError {
      return .cloudExportFailed
    }
    return .unknown
  }

  private func requestStoreReload() {
    notificationCenter.post(
      name: .sippedCloudAdoptionRequestsStoreReload,
      object: nil
    )
  }

  private static func allSyncIDs(in content: SippedV3ToV4Snapshot) -> Set<UUID> {
    Set(
      content.cans.map(\.syncID)
        + content.tags.map(\.syncID)
        + content.expeditionPacks.map(\.syncID)
        + content.expeditionItems.map(\.syncID)
        + content.associations.map(\.syncID)
    )
  }

  private static func portableSyncIDs(
    in portable: SippedV4PortablePreferencesSnapshot
  ) -> Set<UUID> {
    Set(
      portable.brands.map(\.syncID)
        + portable.appPreferences.map(\.syncID)
        + [portable.layout.syncID]
    )
  }

  private static func packagingIdentityKeys(
    in snapshot: SippedV5PackagingAdoptionSnapshot?
  ) -> Set<String> {
    guard let payload = snapshot?.payload else { return [] }
    // Prefixes keep UUID strings and arbitrary family IDs in separate logical namespaces.
    return Set(
      payload.families.map { "family|\($0.familyIDRaw)" }
        + payload.variants.map { "variant|\($0.syncID.uuidString.lowercased())" }
        + payload.links.map { "link|\($0.syncID.uuidString.lowercased())" }
    )
  }

  private static func hasIndependentLocalData(
    content: SippedV3ToV4Snapshot,
    portable: SippedV4PortablePreferencesSnapshot,
    brandPreferences: BrandPreferencesDocument,
    fridgeLayout: FridgeLayoutDocument
  ) -> Bool {
    let hasCollection = !content.cans.isEmpty || !content.tags.isEmpty
      || !content.expeditionPacks.isEmpty || !content.expeditionItems.isEmpty
      || !content.associations.isEmpty
    let baselinePreferences = BrandPreferencesDocument.newInstallDocument().repaired()
    let baselineLayout = FridgeLayoutDocument.defaultDocument(
      preferences: baselinePreferences
    )
    return hasCollection || !portable.appPreferences.isEmpty
      || brandPreferences.repaired() != baselinePreferences
      || fridgeLayout != baselineLayout
  }
}

nonisolated enum SippedCloudAdoptionError: LocalizedError, Equatable {
  case missingConfiguration
  case missingLedger
  case missingRuntimeContainer
  case storePathMismatch
  case cloudUnavailableOnPlatform
  case accountUnavailable(SippedCloudAccountSnapshot)
  case accountChanged
  case anotherDeviceIsSeeding
  case seedSourceChangedAfterClaim
  case missingFrozenSeedEvidence
  case missingManagedEventCheckpoint
  case initialHydrationFailed(String)
  case initialHydrationTimedOut
  case overlappingAdditionalLocalSyncIDs
  case missingAdditionalLocalReview
  case reviewedLocalSourceChanged

  var errorDescription: String? {
    switch self {
    case .missingConfiguration:
      "The iCloud adoption configuration is unavailable."
    case .missingLedger:
      "The iCloud adoption recovery record is unavailable."
    case .missingRuntimeContainer:
      "The verified Sipped store is not mounted."
    case .storePathMismatch:
      "The saved iCloud adoption record points to different store files."
    case .cloudUnavailableOnPlatform:
      "This Sipped release enables private iCloud sync on iPhone and macOS only."
    case .accountUnavailable(let snapshot):
      switch snapshot {
      case .noAccount:
        "Sign in to iCloud before enabling Sipped sync."
      case .restricted:
        "This iCloud account is restricted from using CloudKit."
      case .temporarilyUnavailable:
        "iCloud is temporarily unavailable. Your local copy remains safe."
      case .couldNotDetermine:
        "Sipped could not verify the current iCloud account."
      case .available:
        "Sipped could not verify the current iCloud account."
      }
    case .accountChanged:
      "The iCloud account changed. Sipped will not merge data from different accounts."
    case .anotherDeviceIsSeeding:
      "Another device owns the first iCloud upload. This device will not upload its local data."
    case .seedSourceChangedAfterClaim:
      "The local source changed while iCloud setup was in progress. Sipped kept the newer local copy selected and did not cut over to the older cloud snapshot."
    case .missingFrozenSeedEvidence:
      "Sipped cannot resume the initial seed because its frozen source evidence is incomplete."
    case .missingManagedEventCheckpoint:
      "Sipped cannot resume managed iCloud work because its durable event checkpoint is missing."
    case .initialHydrationFailed(let detail):
      "The initial iCloud restore failed. \(detail)"
    case .initialHydrationTimedOut:
      "Sipped is still waiting for the initial iCloud restore. You can resume later."
    case .overlappingAdditionalLocalSyncIDs:
      "The local and cloud copies share sync identities. Review is required before either copy can change."
    case .missingAdditionalLocalReview:
      "The separate local-data review is no longer available."
    case .reviewedLocalSourceChanged:
      "The preserved local copy changed after its reviewed import began. Sipped will not guess which version to upload."
    }
  }
}
