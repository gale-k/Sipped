import Combine
import Foundation
import Observation
import os
import SwiftData

// The immutable capture is the only payload sent from SwiftData-backed views to the collection
// results actor. Cache metadata makes cold and unchanged re-entry work independently measurable.
nonisolated struct BrandCollectionRecordCapture: Sendable {
  let records: [BrandCollectionRecordSnapshot]
  let wasCacheHit: Bool
  let captureMilliseconds: Double
}

// One observer owns one record, so a mutation rebuilds only that record's value snapshot. The
// observer intentionally tracks photoRevision rather than photoData: full image bytes are loaded
// only by an actually visible card, or once for the single record whose photo was just changed.
@MainActor
private final class BrandCollectionRecordObserver {
  weak var owner: BrandCollectionDerivedRecords?
  let can: Can
  private(set) var snapshot: BrandCollectionRecordSnapshot?

  init(owner: BrandCollectionDerivedRecords, can: Can) {
    self.owner = owner
    self.can = can
  }

  func install(initialHasPhoto: Bool?) {
    snapshot = capture(hasPhoto: initialHasPhoto)
  }

  func refreshPhotoPresence(_ hasPhoto: Bool) {
    guard snapshot?.hasPhoto != hasPhoto else { return }
    snapshot = capture(hasPhoto: hasPhoto)
  }

  private func capture(hasPhoto: Bool?) -> BrandCollectionRecordSnapshot? {
    guard can.modelContext != nil, !can.isDeleted else { return nil }
    let launchInvalidation = owner?.launchInvalidation
    return withObservationTracking {
      // The revision changes whenever the image is added, replaced or removed, without faulting
      // the external-storage Data value merely to establish Observation.
      _ = can.photoRevision
      return BrandCollectionRecordSnapshot(can: can, hasPhoto: hasPhoto)
    } onChange: { [weak self] in
      // Observation fires before the setter completes; invalidate synchronously, publish later.
      launchInvalidation?.withLock { $0 = true }
      Task { @MainActor [weak self] in
        self?.recordObservedMutation()
      }
    }
  }

  private func recordObservedMutation() {
    guard let owner else { return }
    let previousBrandID = snapshot?.brandID
    // This is the only off-screen photo-data read after installation, and it is limited to the
    // exact record whose revision changed rather than every record in the collection.
    let hasPhoto = can.modelContext != nil && !can.isDeleted && can.photoData != nil
    snapshot = capture(hasPhoto: hasPhoto)
    owner.recordObservedMutation(
      previousBrandID: previousBrandID,
      currentBrandID: snapshot?.brandID
    )
  }
}

// A save can replace a temporary SwiftData identifier without replacing its model reference.
// Keep that boundary synchronous; the immutable observer token lives exactly as long as the cache.
nonisolated private final class BrandCollectionMembershipSaveObserver: @unchecked Sendable {
  private let generation = OSAllocatedUnfairLock(initialState: UInt64(0))
  private var observer: NSObjectProtocol?

  init() {
    observer = NotificationCenter.default.addObserver(
      forName: ModelContext.didSave, object: nil, queue: nil
    ) { [weak self] _ in
      self?.generation.withLock { $0 &+= 1 }
    }
  }

  var revision: UInt64 { generation.withLock { $0 } }

  deinit {
    if let observer { NotificationCenter.default.removeObserver(observer) }
  }
}

// Root owns this store, so pushed Collection destinations can disappear without discarding their
// immutable snapshots or one-shot field observers. Captures are chunked to keep relationship
// faulting out of any single complete display frame, and the observer dictionary is bounded by the
// current SwiftData membership.
@MainActor
final class BrandCollectionDerivedRecords: ObservableObject {
  private static let captureChunkSize = 40
  let expeditionSummaries = CollectionExpeditionSummaryCache()

  @Published private(set) var brandRevisions: [BrandID: UInt64] = [:]

  private var observers: [PersistentIdentifier: BrandCollectionRecordObserver] = [:]
  private var captureGeneration = UUID()
  private var launchPresentations: [BrandScope: BrandCollectionInitialPresentation] = [:]
  private var launchPreferences: [BrandPreference] = []
  private var launchWishlistEnabled = true
  private var launchCans: [Can] = []
  private var launchRecordIDs: Set<PersistentIdentifier> = []
  fileprivate let launchInvalidation = OSAllocatedUnfairLock(initialState: false)
  private var launchPackagingRevision = 0
  @Published private var packagingChanges: UInt64 = 0
  private var packagingFamilies: [DrinkFamily] = []
  private var packagingVariants: [PackagingVariant] = []
  private var packagingLinks: [PackagingVariantLink] = []
  private var packagingInvalidation = OSAllocatedUnfairLock(initialState: true)
  private var cachedPackagingRevision = 0
  private(set) var packagingCaptureCount = 0

  // Query arrays supply membership. Reference comparisons avoid fetching, sorting or reading
  // every field on unchanged renders; Observation invalidates unsaved scalar/link changes too.
  func packagingRevision(
    families: [DrinkFamily], variants: [PackagingVariant], links: [PackagingVariantLink]
  ) -> Int {
    _ = packagingChanges
    if !packagingInvalidation.withLock({ $0 }),
       families.elementsEqual(packagingFamilies, by: { $0 === $1 }),
       variants.elementsEqual(packagingVariants, by: { $0 === $1 }),
       links.elementsEqual(packagingLinks, by: { $0 === $1 }) {
      return cachedPackagingRevision
    }
    packagingFamilies = families
    packagingVariants = variants
    packagingLinks = links
    let invalidation = OSAllocatedUnfairLock(initialState: false)
    packagingInvalidation = invalidation
    cachedPackagingRevision = withObservationTracking {
      BrandCollectionPackagingProjection.revision(families: families, variants: variants, links: links)
    } onChange: { [weak self] in
      invalidation.withLock { $0 = true }
      Task { @MainActor [weak self] in
        self?.packagingChanges &+= 1
      }
    }
    packagingCaptureCount += 1
    return cachedPackagingRevision
  }
  private let membershipSaves = BrandCollectionMembershipSaveObserver()
  private var membershipCans: [Can] = []
  private var membershipGeneration: UInt64 = 0
  private var membershipSaveRevision: UInt64 = 0
  private var launchSaveRevision: UInt64 = 0

  func membershipRevision(cans: [Can]) -> UInt64 {
    let savedRevision = membershipSaves.revision
    if savedRevision != membershipSaveRevision || !cans.elementsEqual(membershipCans, by: { $0 === $1 }) {
      membershipSaveRevision = savedRevision
      membershipCans = cans
      membershipGeneration &+= 1
    }
    return membershipGeneration
  }

  private var deferredThumbnailRecords: [Can] = []
  private var thumbnailGeneration = UUID()
  private var thumbnailVariant = "grid"
  // Leave room in the 64-entry shared cache for visible detail and viewer images.
  static let maximumLaunchThumbnails = 12
  static let maximumTotalWarmThumbnails = 36
  typealias ThumbnailLoader = (ThumbnailCache.Request) async -> Void

  private static func loadThumbnail(_ request: ThumbnailCache.Request) async {
    _ = await ThumbnailCache.image(
      for: request.photoData, key: request.key, maxPixelSize: CGFloat(request.maxPixelSize)
    )
  }

  func warmDeferredThumbnails(loader: ThumbnailLoader? = nil) async {
    let records = deferredThumbnailRecords
    deferredThumbnailRecords.removeAll()
    await warmThumbnails(records, generation: thumbnailGeneration, loader: loader)
  }

  private func warmThumbnails(
    _ records: [Can], generation: UUID, loader: ThumbnailLoader?
  ) async {
    for can in records {
      guard !Task.isCancelled, thumbnailGeneration == generation else { return }
      guard can.modelContext != nil, !can.isDeleted, let data = can.photoData,
            let key = ThumbnailCache.key(
              for: can.persistentModelID, photoRevision: can.photoRevision,
              photoData: data, variant: thumbnailVariant
            ) else { continue }
      // Read each payload only when its bounded turn arrives; never retain a whole brand's bytes.
      let request = ThumbnailCache.Request(photoData: data, key: key, maxPixelSize: 360)
      if let loader { await loader(request) } else { await Self.loadThumbnail(request) }
      await Task.yield()
    }
  }

  func prepareForLaunch(
    in context: ModelContext,
    preferences: BrandPreferencesDocument,
    wishlistFeaturesEnabled: Bool,
    shelfEnabled: Bool,
    priorityScope: BrandScope? = nil,
    thumbnailLoader: ThumbnailLoader? = nil
  ) async throws {
    launchPresentations.removeAll()
    launchInvalidation.withLock { $0 = false }
    launchSaveRevision = membershipSaves.revision
    deferredThumbnailRecords.removeAll()
    thumbnailGeneration = UUID()
    let generation = thumbnailGeneration
    thumbnailVariant = shelfEnabled ? "collection-shelf" : "grid"
    let cans = try context.fetch(FetchDescriptor<Can>())
    let allIDs = Set(cans.map(\.persistentModelID))
    guard var captured = await capture(cans: cans, allRecordIDs: allIDs, photoRecordIDs: nil) else {
      throw CancellationError()
    }
    if launchInvalidation.withLock({ $0 }) {
      // SwiftData query hydration or an edit may notify observers during the chunked capture.
      // Re-read their refreshed values once instead of permanently rejecting a now-settled graph.
      // A second change still invalidates preparation below; stale rows are never published.
      launchInvalidation.withLock { $0 = false }
      guard let refreshed = await capture(cans: cans, allRecordIDs: allIDs, photoRecordIDs: nil) else {
        throw CancellationError()
      }
      captured = refreshed
    }
    let families = try context.fetch(FetchDescriptor<DrinkFamily>())
    let variants = try context.fetch(FetchDescriptor<PackagingVariant>())
    let links = try context.fetch(FetchDescriptor<PackagingVariantLink>())
    let records = BrandCollectionPackagingProjection.apply(
      to: captured.records, families: families, variants: variants, links: links
    )
    launchPreferences = preferences.brands
    launchWishlistEnabled = wishlistFeaturesEnabled
    launchCans = cans
    launchRecordIDs = allIDs
    launchPackagingRevision = packagingRevision(
      families: families, variants: variants, links: links
    )
    let liveIndex = BrandCollectionLiveRecordIndex(cans: cans)
    let packs = try context.fetch(FetchDescriptor<ExpeditionPack>())
    let associations = try context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
    // Matching a large active pack belongs under the launch cover, not in the push's first frame.
    for brand in preferences.orderedBrands where brand.isEnabled {
      if let pack = ExpeditionStore.activePack(for: brand.id, among: packs) {
        _ = expeditionSummaries.summary(pack: pack,
          cans: cans.filter { $0.resolvedBrandID == brand.id }, associations: associations)
      }
    }
    let scopes = preferences.orderedBrands.filter(\.isEnabled).map { BrandScope.brand($0.id) }
      + [.allEnabled]
    let startingRevisions = brandRevisions
    for scope in scopes {
      try Task.checkCancellation()
      let catalogue = await CatalogueRepository.shared.load(scope: scope, preferences: preferences)
      let scopedRecords = records.filter { scope.includes(brandID: $0.brandID, preferences: preferences) }
      let results = await BrandCollectionResultsRepository.shared.results(
        scope: scope, preferences: preferences, records: scopedRecords,
        cataloguePacks: catalogue.packsByBrand, catalogueErrorsByBrand: catalogue.errorsByBrand,
        filter: BrandCollectionFilter(), searchText: "",
        wishlistFeaturesEnabled: wishlistFeaturesEnabled
      )
      try Task.checkCancellation()
      // Observation may run while image decoding is suspended. Never publish an old capture over
      // an edit or import that has already invalidated its source records.
      guard brandRevisions == startingRevisions, !launchInvalidation.withLock({ $0 }),
            membershipSaves.revision == launchSaveRevision else {
        launchPresentations.removeAll()
        return
      }
      launchPresentations[scope] = BrandCollectionInitialPresentation(
        catalogue: catalogue, records: scopedRecords, results: results, liveRecordIndex: liveIndex
      )
      await Task.yield()
    }
    // Prioritise the actual restored scope, then deduplicate a globally bounded background queue.
    // Metadata for every brand is ready, but only the first destination's images delay launch.
    let preferred = priorityScope.flatMap { scopes.contains($0) ? $0 : nil } ?? scopes.first
    let orderedScopes = preferred.map { first in [first] + scopes.filter { $0 != first } } ?? scopes
    var seen: Set<PersistentIdentifier> = []
    var immediate: [Can] = []
    for scope in orderedScopes {
      for entry in launchPresentations[scope]?.results.visibleEntries.prefix(Self.maximumLaunchThumbnails) ?? [] {
        guard seen.count < Self.maximumTotalWarmThumbnails else { break }
        guard let can = liveIndex.record(for: entry), seen.insert(can.persistentModelID).inserted else { continue }
        if scope == preferred { immediate.append(can) } else { deferredThumbnailRecords.append(can) }
      }
    }
    await warmThumbnails(immediate, generation: generation, loader: thumbnailLoader)
    try Task.checkCancellation()
  }

  private func matchesLaunchMembership(_ cans: [Can]) -> Bool {
    if cans.elementsEqual(launchCans, by: { $0 === $1 }) { return true }
    // Fetch and Query ordering can differ. Pay for identity comparison only when their retained
    // arrays differ, then remember that order for subsequent unchanged destination renders.
    guard Set(cans.map(\.persistentModelID)) == launchRecordIDs else { return false }
    launchCans = cans
    return true
  }

  func initialPresentation(
    scope: BrandScope,
    cans: [Can],
    preferences: BrandPreferencesDocument,
    wishlistFeaturesEnabled: Bool,
    packagingFamilies: [DrinkFamily],
    packagingVariants: [PackagingVariant],
    packagingLinks: [PackagingVariantLink]
  ) -> BrandCollectionInitialPresentation? {
    guard let prepared = launchPresentations[scope],
          preferences.brands == launchPreferences,
          wishlistFeaturesEnabled == launchWishlistEnabled,
          !launchInvalidation.withLock({ $0 }),
          membershipSaves.revision == launchSaveRevision,
          matchesLaunchMembership(cans),
          packagingRevision(
            families: packagingFamilies, variants: packagingVariants, links: packagingLinks
          ) == launchPackagingRevision else { return nil }
    // Navigation-only preferences intentionally do not invalidate the prepared results. Brand,
    // membership, packaging and record edits do; the ordinary live pipeline handles those misses.
    return prepared
  }

  func revision(
    for scope: BrandScope,
    preferences: BrandPreferencesDocument
  ) -> Int {
    var hasher = Hasher()
    switch scope {
    case .brand(let brandID):
      hasher.combine(brandID)
      hasher.combine(brandRevisions[brandID, default: 0])
    case .allEnabled:
      for brandID in preferences.orderedBrands.filter(\.isEnabled).map(\.id) {
        hasher.combine(brandID)
        hasher.combine(brandRevisions[brandID, default: 0])
      }
    case .allIncludingDisabled:
      for brandID in brandRevisions.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
        hasher.combine(brandID)
        hasher.combine(brandRevisions[brandID, default: 0])
      }
    }
    return hasher.finalize()
  }

  func capture(
    cans: [Can],
    allRecordIDs: Set<PersistentIdentifier>,
    photoRecordIDs: Set<PersistentIdentifier>?
  ) async -> BrandCollectionRecordCapture? {
    let generation = UUID()
    captureGeneration = generation
    let startedAt = CFAbsoluteTimeGetCurrent()

    // Records outside the active brand remain cached for a later scope switch, while deleted rows
    // are dropped immediately so repeated navigation cannot grow this store without bound.
    observers = observers.filter { allRecordIDs.contains($0.key) }
    let wasCacheHit = cans.allSatisfy { can in
      guard let snapshot = observers[can.persistentModelID]?.snapshot else { return false }
      guard let photoRecordIDs else { return true }
      return snapshot.hasPhoto == photoRecordIDs.contains(can.persistentModelID)
    }
    var records: [BrandCollectionRecordSnapshot] = []
    records.reserveCapacity(cans.count)

    for start in stride(from: 0, to: cans.count, by: Self.captureChunkSize) {
      guard captureGeneration == generation, !Task.isCancelled else { return nil }
      let end = min(start + Self.captureChunkSize, cans.count)
      for can in cans[start..<end] {
        let persistentID = can.persistentModelID
        let observer: BrandCollectionRecordObserver
        if let existing = observers[persistentID], existing.can === can {
          observer = existing
          // Predicate membership can settle before the Observation callback. Updating from that
          // lightweight membership keeps Missing Data filtering correct without touching the blob.
          if let photoRecordIDs {
            observer.refreshPhotoPresence(photoRecordIDs.contains(persistentID))
          }
        } else {
          observer = BrandCollectionRecordObserver(owner: self, can: can)
          observer.install(initialHasPhoto: photoRecordIDs?.contains(persistentID))
          observers[persistentID] = observer
        }
        if let snapshot = observer.snapshot { records.append(snapshot) }
      }
      // Yield between bounded batches so Core Animation receives a submission opportunity while
      // a 1,000-record collection faults relationship metadata in the background of its loader.
      await Task.yield()
    }

    guard captureGeneration == generation, !Task.isCancelled else { return nil }
    return BrandCollectionRecordCapture(
      records: records,
      wasCacheHit: wasCacheHit,
      captureMilliseconds: (CFAbsoluteTimeGetCurrent() - startedAt) * 1_000
    )
  }

  fileprivate func recordObservedMutation(
    previousBrandID: BrandID?,
    currentBrandID: BrandID?
  ) {
    thumbnailGeneration = UUID()
    deferredThumbnailRecords.removeAll()
    // A prepared first frame is never allowed to outlive an observed edit, including a photo change.
    launchPresentations.removeAll()
    // A brand move invalidates both old and new components; an ordinary edit invalidates only its
    // current brand. UInt64 wrapping keeps this monotonic token safe for a process lifetime.
    for brandID in Set([previousBrandID, currentBrandID].compactMap { $0 }) {
      brandRevisions[brandID, default: 0] &+= 1
    }
  }
}

// Prepared values and their shared live lookup remain on MainActor for this container epoch.
// Reusing the lookup avoids rebuilding two record dictionaries for each destination initializer.
@MainActor
struct BrandCollectionInitialPresentation {
  let catalogue: CollectionCatalogueLoad
  let records: [BrandCollectionRecordSnapshot]
  let results: BrandCollectionComputedResults
  let liveRecordIndex: BrandCollectionLiveRecordIndex
}
