import Combine
import Foundation
import Observation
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
    return withObservationTracking {
      // The revision changes whenever the image is added, replaced or removed, without faulting
      // the external-storage Data value merely to establish Observation.
      _ = can.photoRevision
      return BrandCollectionRecordSnapshot(can: can, hasPhoto: hasPhoto)
    } onChange: { [weak self] in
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

// Root owns this store, so pushed Collection destinations can disappear without discarding their
// immutable snapshots or one-shot field observers. Captures are chunked to keep relationship
// faulting out of any single complete display frame, and the observer dictionary is bounded by the
// current SwiftData membership.
@MainActor
final class BrandCollectionDerivedRecords: ObservableObject {
  private static let captureChunkSize = 40

  @Published private(set) var brandRevisions: [BrandID: UInt64] = [:]

  private var observers: [PersistentIdentifier: BrandCollectionRecordObserver] = [:]
  private var captureGeneration = UUID()
  private var launchPresentations: [BrandScope: BrandCollectionInitialPresentation] = [:]
  private var launchPreferences: [BrandPreference] = []
  private var launchWishlistEnabled = true
  private var launchRecordIDs: Set<PersistentIdentifier> = []
  private var launchPackagingRevision = 0
  private weak var launchContext: ModelContext?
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
    deferredThumbnailRecords.removeAll()
    thumbnailGeneration = UUID()
    let generation = thumbnailGeneration
    thumbnailVariant = shelfEnabled ? "collection-shelf" : "grid"
    let cans = try context.fetch(FetchDescriptor<Can>())
    let allIDs = Set(cans.map(\.persistentModelID))
    guard let captured = await capture(cans: cans, allRecordIDs: allIDs, photoRecordIDs: nil) else {
      throw CancellationError()
    }
    let families = try context.fetch(FetchDescriptor<DrinkFamily>())
    let variants = try context.fetch(FetchDescriptor<PackagingVariant>())
    let links = try context.fetch(FetchDescriptor<PackagingVariantLink>())
    let records = BrandCollectionPackagingProjection.apply(
      to: captured.records, families: families, variants: variants, links: links
    )
    launchContext = context
    launchPreferences = preferences.brands
    launchWishlistEnabled = wishlistFeaturesEnabled
    launchRecordIDs = allIDs
    launchPackagingRevision = BrandCollectionPackagingProjection.revision(
      families: families, variants: variants, links: links
    )
    let liveIndex = BrandCollectionLiveRecordIndex(cans: cans)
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
      guard brandRevisions == startingRevisions else {
        launchPresentations.removeAll()
        return
      }
      launchPresentations[scope] = BrandCollectionInitialPresentation(
        catalogue: catalogue, records: scopedRecords, results: results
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

  func initialPresentation(
    scope: BrandScope,
    cans: [Can],
    preferences: BrandPreferencesDocument,
    wishlistFeaturesEnabled: Bool
  ) -> BrandCollectionInitialPresentation? {
    guard let prepared = launchPresentations[scope],
          preferences.brands == launchPreferences,
          wishlistFeaturesEnabled == launchWishlistEnabled,
          Set(cans.map(\.persistentModelID)) == launchRecordIDs,
          let context = launchContext,
          let families = try? context.fetch(FetchDescriptor<DrinkFamily>()),
          let variants = try? context.fetch(FetchDescriptor<PackagingVariant>()),
          let links = try? context.fetch(FetchDescriptor<PackagingVariantLink>()),
          BrandCollectionPackagingProjection.revision(
            families: families, variants: variants, links: links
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

// Immutable destination state is held only for this model-container epoch; it is never persisted.
nonisolated struct BrandCollectionInitialPresentation: Sendable {
  let catalogue: CollectionCatalogueLoad
  let records: [BrandCollectionRecordSnapshot]
  let results: BrandCollectionComputedResults
}
