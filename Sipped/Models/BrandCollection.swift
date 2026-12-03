import Foundation
import SwiftData

// A collection entry can be owned by an immutable catalogue definition or by one user record.
// Keeping the cases explicit prevents a catalogue row from masquerading as a persisted Can.
nonisolated enum BrandCollectionEntryID: Hashable, Sendable {
  case catalogue(DrinkKey)
  case record(brandID: BrandID, backupID: UUID)
  // The occurrence is a UI-only discriminator. Duplicate durable IDs are never made routable by
  // inventing a replacement identity, but each preserved row still needs a distinct SwiftUI ID.
  case ambiguousRecord(brandID: BrandID, backupID: UUID, occurrence: Int)
}

// The collection pipeline copies only lightweight display and filter values from SwiftData. The
// snapshot is safe to sort and search away from the main actor and never becomes a second record.
nonisolated struct BrandCollectionRecordSnapshot: Hashable, Sendable {
  // Store-local identity never becomes a URL or backup key. It only lets the current process map
  // a value snapshot back to the exact live record when malformed legacy backup IDs collide.
  let persistentModelID: PersistentIdentifier?
  let syncID: UUID?
  let brandID: BrandID
  let backupID: UUID
  let catalogueDrinkID: String?
  let name: String
  let aliases: [String]
  let manuallyStoredBarcodes: [String]
  let status: CanStatus
  let buyAgainRaw: String?
  let rating: Double
  let isFavourite: Bool
  // Nil means photo presence has not been requested. Default Collection entry never needs this
  // field; the Missing Data filter resolves it after the first frame through a predicate fetch.
  var hasPhoto: Bool?
  let hasStory: Bool
  let storyApplies: Bool
  let hasNotes: Bool
  let hasTexture: Bool
  // Private text remains only in transient snapshots/search indexes; it is never persisted to a
  // second file or copied into notification payloads.
  let notes: String
  let story: String
  let occasionNames: [String]
  let moodNames: [String]
  let sizeMillilitres: Int
  let flavourNames: [String]
  let editionNames: [String]
  let specialTagNames: [String]
  let dateAdded: Date
  let dateBought: Date?
  let dateDrank: Date?
  // Packaging metadata remains a subtitle/filter/search fact on the exact physical row. A live
  // link can be present while its definition is still hydrating, so presence and label are separate.
  var packagingFamilyIDRaw: String?
  var packagingVariantID: UUID?
  var packagingVariantLabel: String?
  var packagingVariantNote: String?
  var hasPackagingVariant: Bool

  var catalogueKey: DrinkKey? {
    guard let catalogueDrinkID, !catalogueDrinkID.isEmpty else { return nil }
    return DrinkKey(brandID: brandID, catalogueDrinkID: catalogueDrinkID)
  }

  init(
    persistentModelID: PersistentIdentifier? = nil,
    syncID: UUID? = nil,
    brandID: BrandID,
    backupID: UUID,
    catalogueDrinkID: String? = nil,
    name: String,
    aliases: [String] = [],
    manuallyStoredBarcodes: [String] = [],
    status: CanStatus,
    buyAgainRaw: String? = nil,
    rating: Double = 0,
    isFavourite: Bool = false,
    hasPhoto: Bool? = nil,
    hasStory: Bool = false,
    storyApplies: Bool = true,
    hasNotes: Bool = false,
    hasTexture: Bool = false,
    notes: String = "",
    story: String = "",
    occasionNames: [String] = [],
    moodNames: [String] = [],
    sizeMillilitres: Int = 0,
    flavourNames: [String] = [],
    editionNames: [String] = [],
    specialTagNames: [String] = [],
    dateAdded: Date = .distantPast,
    dateBought: Date? = nil,
    dateDrank: Date? = nil,
    packagingFamilyIDRaw: String? = nil,
    packagingVariantID: UUID? = nil,
    packagingVariantLabel: String? = nil,
    packagingVariantNote: String? = nil,
    hasPackagingVariant: Bool = false
  ) {
    self.persistentModelID = persistentModelID
    self.syncID = syncID
    self.brandID = brandID
    self.backupID = backupID
    self.catalogueDrinkID = catalogueDrinkID
    self.name = name
    self.aliases = aliases
    self.manuallyStoredBarcodes = manuallyStoredBarcodes
    self.status = status
    self.buyAgainRaw = buyAgainRaw
    self.rating = rating
    self.isFavourite = isFavourite
    self.hasPhoto = hasPhoto
    self.hasStory = hasStory
    self.storyApplies = storyApplies
    self.hasNotes = hasNotes
    self.hasTexture = hasTexture
    self.notes = notes
    self.story = story
    self.occasionNames = occasionNames
    self.moodNames = moodNames
    self.sizeMillilitres = sizeMillilitres
    self.flavourNames = flavourNames
    self.editionNames = editionNames
    self.specialTagNames = specialTagNames
    self.dateAdded = dateAdded
    self.dateBought = dateBought
    self.dateDrank = dateDrank
    self.packagingFamilyIDRaw = packagingFamilyIDRaw
    self.packagingVariantID = packagingVariantID
    self.packagingVariantLabel = packagingVariantLabel
    self.packagingVariantNote = packagingVariantNote
    self.hasPackagingVariant = hasPackagingVariant
  }
}

extension BrandCollectionRecordSnapshot {
  @MainActor
  init(can: Can, hasPhoto: Bool?) {
    self.init(
      persistentModelID: can.persistentModelID,
      syncID: can.syncID,
      brandID: can.resolvedBrandID,
      backupID: can.backupID,
      catalogueDrinkID: can.catalogueDrinkIDRaw,
      name: can.name,
      aliases: can.aliases ?? [],
      manuallyStoredBarcodes: can.manuallyStoredBarcodes ?? [],
      status: can.status,
      buyAgainRaw: can.buyAgain?.rawValue,
      rating: can.rating,
      isFavourite: can.isFavourite,
      // Photo presence is supplied by a lightweight SwiftData predicate query. Reading the
      // external-storage value here would fault every full-resolution blob during Collection entry.
      hasPhoto: hasPhoto,
      hasStory: !can.story.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      storyApplies: can.hasStory,
      hasNotes: !can.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      hasTexture: can.hasTexture,
      notes: can.notes,
      story: can.story,
      occasionNames: can.displayOccasionTags,
      moodNames: can.displayMoodTags,
      sizeMillilitres: can.displaySizeMilliliters,
      flavourNames: can.flavourTags.map(\.name),
      editionNames: can.editionTags.map(\.name),
      specialTagNames: can.specialTags.map(\.name),
      dateAdded: can.dateAdded,
      dateBought: can.displayDateBought,
      dateDrank: can.dateDrank
    )
  }

  // Collection derives packaging joins after its bounded Can capture. This avoids making every
  // retained Can observer depend on three global queries while still invalidating through one
  // explicit packaging revision in the owning view.
  @MainActor
  func applyingPackaging(
    link: PackagingVariantLink?,
    variant: PackagingVariant?,
    family: DrinkFamily?
  ) -> BrandCollectionRecordSnapshot {
    var copy = self
    copy.hasPackagingVariant = link?.isLinked == true
    copy.packagingFamilyIDRaw = link?.isLinked == true ? link?.familyIDRaw : nil
    copy.packagingVariantID = link?.isLinked == true ? link?.variantID : nil
    if let link, link.isLinked,
       !link.requiresResolution,
       let variant,
       let family,
       !variant.isTombstoned,
       !family.isTombstoned,
       variant.syncID == link.variantID,
       variant.familyIDRaw == link.familyIDRaw,
       variant.brandIDRaw == link.brandIDRaw,
       family.familyIDRaw == link.familyIDRaw,
       family.brandIDRaw == link.brandIDRaw {
      copy.packagingVariantLabel = variant.displayLabel
      copy.packagingVariantNote = variant.distinguishingNote
    } else {
      copy.packagingVariantLabel = nil
      copy.packagingVariantNote = nil
    }
    return copy
  }
}

// The live index is rebuilt only when Observation reports a record mutation. Lazy cards therefore
// resolve exact records in O(1), including duplicate durable IDs, without rescanning SwiftData in
// every body evaluation or making the store-local identity part of a shareable route.
@MainActor
struct BrandCollectionLiveRecordIndex {
  private struct DurableIdentity: Hashable {
    let brandID: BrandID
    let backupID: UUID
  }

  private let byPersistentID: [PersistentIdentifier: Can]
  private let uniqueByDurableIdentity: [DurableIdentity: Can]

  init(cans: [Can]) {
    byPersistentID = Dictionary(uniqueKeysWithValues: cans.map {
      ($0.persistentModelID, $0)
    })
    uniqueByDurableIdentity = Dictionary(
      grouping: cans,
      by: { DurableIdentity(brandID: $0.resolvedBrandID, backupID: $0.backupID) }
    ).compactMapValues { matches in
      // A durable route remains usable only when it identifies exactly one saved record.
      matches.count == 1 ? matches[0] : nil
    }
  }

  func record(for entry: BrandCollectionEntry) -> Can? {
    if let persistentModelID = entry.record?.persistentModelID,
      let exactRecord = byPersistentID[persistentModelID],
      exactRecord.resolvedBrandID == entry.brandID,
      exactRecord.backupID == entry.record?.backupID
    {
      return exactRecord
    }
    guard case .record(let brandID, let backupID) = entry.id else { return nil }
    return uniqueByDurableIdentity[
      DurableIdentity(brandID: brandID, backupID: backupID)
    ]
  }
}

// One entry overlays an optional user record onto immutable catalogue facts. Duplicate records are
// represented separately by record identity so no user data disappears behind a guessed merge.
nonisolated struct BrandCollectionEntry: Identifiable, Hashable, Sendable {
  let id: BrandCollectionEntryID
  let brandID: BrandID
  let definition: DrinkDefinition?
  let record: BrandCollectionRecordSnapshot?
  let isAdditionalRecordForCatalogueDrink: Bool

  var displayName: String { record?.name ?? definition?.factualName ?? "Unnamed drink" }
  var status: CanStatus? { record?.status }
  var rating: Double { record?.rating ?? 0 }
  var isFavourite: Bool { record?.isFavourite ?? false }
  var availability: DrinkAvailability? { definition?.availability }
  var hasAmbiguousRecordIdentity: Bool {
    if case .ambiguousRecord = id { return true }
    return false
  }

  var aliases: [String] {
    Self.unique((definition?.aliases ?? []) + (record?.aliases ?? []))
  }

  var flavourNames: [String] {
    Self.unique([definition?.flavour].compactMap { $0 } + (record?.flavourNames ?? []))
  }

  var editionNames: [String] {
    Self.unique([definition?.edition].compactMap { $0 } + (record?.editionNames ?? []))
  }

  var specialTagNames: [String] { Self.unique(record?.specialTagNames ?? []) }

  // Context filtering follows the active Quick Context fields rather than the dormant legacy
  // contextTags array, matching the can editor and Missing Data behaviour.
  var contextTagNames: [String] {
    Self.unique((record?.occasionNames ?? []) + (record?.moodNames ?? []))
  }

  var sizeMillilitres: [Int] {
    if let record, record.sizeMillilitres > 0 { return [record.sizeMillilitres] }
    return definition?.supportedSizesMillilitres ?? []
  }

  var hasMissingUserData: Bool {
    guard let record else { return false }
    return record.hasPhoto == false
      || (record.status == .drank && record.rating <= 0)
      || !record.hasNotes
      || (record.storyApplies && !record.hasStory)
  }

  private static func unique(_ values: [String]) -> [String] {
    var seen: Set<String> = []
    return values.filter {
      let key = $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
      return seen.insert(key).inserted
    }
  }
}

nonisolated struct BrandCollectionProgress: Identifiable, Equatable, Sendable {
  let id: BrandID
  let trackedCount: Int
  let drankCount: Int
  let customRecordCount: Int
}

// Flavour and edition names are brand-local catalogue semantics. Qualifying their filter token by
// brand keeps equal visible names independent in a combined collection; special tags remain global.
nonisolated struct BrandCollectionTagToken: Hashable, Sendable, Identifiable {
  let brandID: BrandID
  let name: String

  // Equal names are one choice within a brand, even when stored capitalisation differs.
  var id: String { "\(brandID.rawValue):\(BrandCollectionFilterNames.key(name))" }

  static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.brandID == rhs.brandID && BrandCollectionFilterNames.key(lhs.name) == BrandCollectionFilterNames.key(rhs.name)
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(brandID)
    hasher.combine(BrandCollectionFilterNames.key(name))
  }
}

// Use the same name equivalence for displayed choices, selection and matching. Keep the
// original spelling in storage and choose a deterministic existing spelling for the UI.
nonisolated enum BrandCollectionFilterNames {
  static func key(_ name: String) -> String {
    name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
  }

  static func options(_ names: [String]) -> [String] {
    var seen: Set<String> = []
    return names.sorted {
      let comparison = $0.localizedCaseInsensitiveCompare($1)
      return comparison == .orderedSame ? $0 < $1 : comparison == .orderedAscending
    }.filter { seen.insert(key($0)).inserted }
  }

  static func contains(_ names: Set<String>, _ name: String) -> Bool {
    names.contains { key($0) == key(name) }
  }

  static func matches(_ selected: Set<String>, _ names: [String]) -> Bool {
    let keys = Set(selected.map(key))
    return names.contains { keys.contains(key($0)) }
  }
}

nonisolated struct BrandCollectionOverlay: Equatable, Sendable {
  let entries: [BrandCollectionEntry]
  let progress: [BrandCollectionProgress]
  let catalogueErrorsByBrand: [BrandID: String]
}

// Overlay construction is pure and deterministic. It consumes only catalogues explicitly loaded
// for the requested scope and preserves every record, including unknown brands and bad references.
nonisolated enum BrandCollectionOverlayBuilder {
  static func build(
    scope: BrandScope,
    preferences: BrandPreferencesDocument,
    records: [BrandCollectionRecordSnapshot],
    cataloguePacks: [BrandID: CataloguePack],
    catalogueErrorsByBrand: [BrandID: String] = [:]
  ) -> BrandCollectionOverlay {
    let includedBrandIDs = includedBrands(
      scope: scope,
      preferences: preferences,
      records: records
    )
    let includedSet = Set(includedBrandIDs)
    let scopedRecords = records.filter { includedSet.contains($0.brandID) }
    let recordsByBrand = Dictionary(grouping: scopedRecords, by: \.brandID)
    var entries: [BrandCollectionEntry] = []
    var progress: [BrandCollectionProgress] = []

    for brandID in includedBrandIDs {
      let brandRecords = (recordsByBrand[brandID] ?? []).sorted(by: recordPrecedes)
      let pack = cataloguePacks[brandID]
      let indexedRecords = Array(brandRecords.enumerated())
      let recordsByKey = Dictionary(grouping: indexedRecords.compactMap { index, record in
        record.catalogueKey.map { ($0, index, record) }
      }, by: \.0)
      let backupIDCounts = Dictionary(grouping: indexedRecords, by: { $0.element.backupID })
        .mapValues(\.count)
      var consumedRecordIndexes: Set<Int> = []

      if let pack {
        for definition in pack.drinks {
          let key = DrinkKey(brandID: brandID, catalogueDrinkID: definition.id)
          let matches = (recordsByKey[key] ?? []).map { ($0.1, $0.2) }.sorted {
            recordPrecedes($0.1, $1.1)
          }
          if matches.isEmpty {
            entries.append(
              BrandCollectionEntry(
                id: .catalogue(key),
                brandID: brandID,
                definition: definition,
                record: nil,
                isAdditionalRecordForCatalogueDrink: false
              )
            )
          } else {
            // Every Can remains a separate collection/tracking row. A shared DrinkKey attaches
            // the same immutable facts but never merges histories or stable backup IDs.
            for (catalogueIndex, indexedRecord) in matches.enumerated() {
              let (recordIndex, record) = indexedRecord
              consumedRecordIndexes.insert(recordIndex)
              entries.append(
                BrandCollectionEntry(
                  id: entryID(
                    brandID: brandID,
                    record: record,
                    recordIndex: recordIndex,
                    backupIDCounts: backupIDCounts
                  ),
                  brandID: brandID,
                  definition: definition,
                  record: record,
                  isAdditionalRecordForCatalogueDrink: catalogueIndex > 0
                )
              )
            }
          }
        }
      }

      // Custom records, broken catalogue references and partially imported catalogue rows remain
      // independently visible rather than falling back to another brand or disappearing.
      for (recordIndex, record) in indexedRecords where !consumedRecordIndexes.contains(recordIndex) {
        entries.append(
          BrandCollectionEntry(
            id: entryID(
              brandID: brandID,
              record: record,
              recordIndex: recordIndex,
              backupIDCounts: backupIDCounts
            ),
            brandID: brandID,
            definition: nil,
            record: record,
            isAdditionalRecordForCatalogueDrink: false
          )
        )
      }

      progress.append(
        BrandCollectionProgress(
          id: brandID,
          trackedCount: brandRecords.count,
          drankCount: brandRecords.lazy.filter { $0.status == .drank }.count,
          customRecordCount: brandRecords.lazy.filter { record in
            guard let pack, let catalogueID = record.catalogueDrinkID else { return true }
            return !pack.drinks.contains { $0.id == catalogueID }
          }.count
        )
      )
    }

    return BrandCollectionOverlay(
      entries: entries,
      progress: progress,
      catalogueErrorsByBrand: catalogueErrorsByBrand.filter { includedSet.contains($0.key) }
    )
  }

  private static func includedBrands(
    scope: BrandScope,
    preferences: BrandPreferencesDocument,
    records: [BrandCollectionRecordSnapshot]
  ) -> [BrandID] {
    switch scope {
    case .brand(let brandID):
      return [brandID]
    case .allEnabled:
      return preferences.orderedBrands.filter(\.isEnabled).map(\.id)
    case .allIncludingDisabled:
      let preferenceIDs = preferences.orderedBrands.map(\.id)
      let additionalIDs = Set(records.map(\.brandID)).subtracting(preferenceIDs)
      return preferenceIDs + additionalIDs.sorted { $0.rawValue < $1.rawValue }
    }
  }

  private static func recordPrecedes(
    _ lhs: BrandCollectionRecordSnapshot,
    _ rhs: BrandCollectionRecordSnapshot
  ) -> Bool {
    if lhs.dateAdded != rhs.dateAdded { return lhs.dateAdded < rhs.dateAdded }
    if lhs.backupID != rhs.backupID {
      return lhs.backupID.uuidString < rhs.backupID.uuidString
    }
    // Live duplicate records need deterministic ordering inside one store. Pure fixtures without
    // SwiftData identity are still kept distinct by the overlay's occurrence discriminator.
    return String(describing: lhs.persistentModelID) < String(describing: rhs.persistentModelID)
  }

  private static func entryID(
    brandID: BrandID,
    record: BrandCollectionRecordSnapshot,
    recordIndex: Int,
    backupIDCounts: [UUID: Int]
  ) -> BrandCollectionEntryID {
    if backupIDCounts[record.backupID] == 1 {
      return .record(brandID: brandID, backupID: record.backupID)
    }
    return .ambiguousRecord(
      brandID: brandID,
      backupID: record.backupID,
      occurrence: recordIndex
    )
  }
}

nonisolated struct BrandCollectionComputedResults: Sendable {
  let overlay: BrandCollectionOverlay
  let visibleEntries: [BrandCollectionEntry]
  let reconciledFilter: BrandCollectionFilter
  let searchResponse: BrandSearchResponse
  let wasCacheHit: Bool
  let calculationMilliseconds: Double
}

// Results are partitioned per brand and immutable pack/record revision. In All Enabled scope a Red
// Bull edit therefore rebuilds only Red Bull while the cached Monster component is reused. Actor
// execution keeps grouping and sorting off the main actor and remains structured/cancellable.
actor BrandCollectionResultsRepository {
  static let shared = BrandCollectionResultsRepository()

  private static let maximumResultCacheEntries = 24

  private struct ComponentKey: Hashable {
    let brandID: BrandID
    let recordsRevision: Int
    let packID: String?
    let packVersion: String?
    let catalogueError: String?
  }

  private struct ResultsKey: Hashable {
    let scope: BrandScope
    let preferencesRevision: Int
    let components: [ComponentKey]
    let filter: BrandCollectionFilter
    let searchText: String
    let searchBrandNames: [BrandID: String]
    let wishlistFeaturesEnabled: Bool
    let preservesCriteria: Bool
    // A daily rule reuses results within its window, then invalidates at the local boundary.
    let dateWindow: SmartShelfDateWindow?
    let dateCalendar: Calendar?
  }

  private var components: [ComponentKey: BrandCollectionOverlay] = [:]
  private var buildCounts: [BrandID: Int] = [:]
  private var resultCache: [ResultsKey: BrandCollectionComputedResults] = [:]
  private var resultCacheOrder: [ResultsKey] = []

  func results(
    scope: BrandScope,
    preferences: BrandPreferencesDocument,
    records: [BrandCollectionRecordSnapshot],
    cataloguePacks: [BrandID: CataloguePack],
    catalogueErrorsByBrand: [BrandID: String],
    filter: BrandCollectionFilter,
    searchText: String,
    wishlistFeaturesEnabled: Bool = WishlistFeaturePreference.defaultValue,
    preferencesRevision: Int = 0,
    preservesCriteria: Bool = false,
    dates: SmartShelfDateContext = .init()
  ) async -> BrandCollectionComputedResults {
    let startedAt = CFAbsoluteTimeGetCurrent()
    let brandIDs = includedBrandIDs(scope: scope, preferences: preferences, records: records)
    let hasSearch = !BrandSearchNormaliser.text(searchText).isEmpty
    // Names affect search results but not the cached overlay of records and stable identities.
    let includedIDs = Set(brandIDs)
    let searchBrandNames = hasSearch ? Dictionary(
      preferences.brands.filter { $0.hasUserManagedIdentity && includedIDs.contains($0.id) }
        .map { ($0.id, $0.resolvedDisplayName()) },
      uniquingKeysWith: { first, _ in first }
    ) : [:]
    let componentInputs = brandIDs.map { brandID in
      let brandRecords = records.filter { $0.brandID == brandID }
      let pack = cataloguePacks[brandID]
      let error = catalogueErrorsByBrand[brandID]
      return (
        brandID: brandID,
        records: brandRecords,
        pack: pack,
        error: error,
        key: ComponentKey(
          brandID: brandID,
          recordsRevision: recordsRevision(brandRecords),
          packID: pack?.packID,
          packVersion: pack?.catalogueVersion,
          catalogueError: error
        )
      )
    }
    let resultsKey = ResultsKey(
      scope: scope,
      preferencesRevision: preferencesRevision,
      components: componentInputs.map(\.key),
      filter: filter,
      searchText: searchText,
      searchBrandNames: searchBrandNames,
      wishlistFeaturesEnabled: wishlistFeaturesEnabled,
      preservesCriteria: preservesCriteria,
      dateWindow: filter.rollingDateRule.flatMap { dates.window(for: $0) },
      dateCalendar: filter.dateDrankBefore != nil ? dates.calendar : nil
    )
    if let cached = resultCache[resultsKey] {
      touchResultCacheKey(resultsKey)
      return BrandCollectionComputedResults(
        overlay: cached.overlay,
        visibleEntries: cached.visibleEntries,
        reconciledFilter: cached.reconciledFilter,
        searchResponse: cached.searchResponse,
        wasCacheHit: true,
        calculationMilliseconds: (CFAbsoluteTimeGetCurrent() - startedAt) * 1_000
      )
    }

    var entries: [BrandCollectionEntry] = []
    var progress: [BrandCollectionProgress] = []
    var errors: [BrandID: String] = [:]

    for input in componentInputs {
      guard !Task.isCancelled else {
        return BrandCollectionComputedResults(
          overlay: BrandCollectionOverlay(entries: [], progress: [], catalogueErrorsByBrand: [:]),
          visibleEntries: [],
          reconciledFilter: filter,
          searchResponse: .empty,
          wasCacheHit: false,
          calculationMilliseconds: (CFAbsoluteTimeGetCurrent() - startedAt) * 1_000
        )
      }
      let component: BrandCollectionOverlay
      if let cached = components[input.key] {
        component = cached
      } else {
        component = BrandCollectionOverlayBuilder.build(
          scope: .brand(input.brandID),
          preferences: preferences,
          records: input.records,
          cataloguePacks: input.pack.map { [input.brandID: $0] } ?? [:],
          catalogueErrorsByBrand: input.error.map { [input.brandID: $0] } ?? [:]
        )
        // Retain only the newest revision for a brand so repeated edits cannot grow memory without
        // bound while unrelated brands continue to benefit from their cached component.
        components = components.filter { $0.key.brandID != input.brandID }
        components[input.key] = component
        buildCounts[input.brandID, default: 0] += 1
      }
      entries.append(contentsOf: component.entries)
      progress.append(contentsOf: component.progress)
      errors.merge(component.catalogueErrorsByBrand, uniquingKeysWith: { _, newest in newest })
    }

    let overlay = BrandCollectionOverlay(
      entries: entries,
      progress: progress,
      catalogueErrorsByBrand: errors
    )
    let availableIDs = Set(progress.map(\.id))
    let availableFlavours = Set(entries.flatMap { entry in
      entry.flavourNames.map { BrandCollectionTagToken(brandID: entry.brandID, name: $0) }
    })
    let availableEditions = Set(entries.flatMap { entry in
      entry.editionNames.map { BrandCollectionTagToken(brandID: entry.brandID, name: $0) }
    })
    let availableContextTags = Set(entries.flatMap(\.contextTagNames))
    let availableAvailabilities = Set(entries.compactMap(\.availability))
    let availablePackagingVariantIDs = Set(
      entries.compactMap { $0.record?.packagingVariantID }
    )
    let packagingFamilyIDs = Set(
      entries.compactMap { entry in
        entry.record?.hasPackagingVariant == true
          ? entry.record?.packagingFamilyIDRaw
          : nil
      }
    )
    var visibleFilter = filter
    // Repository-level sanitising protects restored/deep-linked state before SwiftUI has a chance
    // to reconcile its local draft and prevents an invisible wishlist-only filter.
    visibleFilter.statuses = WishlistFeatureVisibility.sanitisedStatuses(
      visibleFilter.statuses,
      isEnabled: wishlistFeaturesEnabled
    )
    // Saved recipes have already passed durable-reference resolution. A zero-result selection
    // must not be intersected away; ordinary transient browsing retains its existing policy.
    let reconciled = preservesCriteria ? filter : visibleFilter.reconciled(
      scope: scope,
      availableBrandIDs: availableIDs,
      availableFlavourTokens: availableFlavours,
      availableEditionTokens: availableEditions,
      availableContextTagNames: availableContextTags,
      availableAvailabilities: availableAvailabilities,
      supportsTextureFilter: brandIDs.contains {
        preferences.displaySettings(for: $0).showsCanTexture
      },
      supportsStoryFilter: brandIDs.contains {
        preferences.displaySettings(for: $0).showsStories
      },
      hasCatalogueEntries: entries.contains { $0.definition != nil },
      availablePackagingVariantIDs: availablePackagingVariantIDs,
      allowsExactPackagingVariant: packagingFamilyIDs.count == 1
    )
    // Filters run independently from relevance. With no query the existing explicit sort remains
    // authoritative; with a query the search index ranks the already-eligible stable identities.
    let filtered = reconciled.apply(to: entries, dates: dates)
    let activeBrandID: BrandID? = if case .brand(let brandID) = scope { brandID } else { nil }
    let searchResponse: BrandSearchResponse
    let visible: [BrandCollectionEntry]
    if !hasSearch {
      searchResponse = .empty
      visible = filtered
    } else {
      let documents = entries.map {
        BrandSearchDocument(
          entry: $0,
          savedBrandName: searchBrandNames[$0.brandID],
          wishlistFeaturesEnabled: wishlistFeaturesEnabled
        )
      }
      searchResponse = await BrandSearchIndexRepository.shared.search(
        query: searchText,
        documents: documents,
        activeBrandID: activeBrandID
      )
      let filteredByIdentity = Dictionary(
        uniqueKeysWithValues: filtered.map { entry in
          let document = BrandSearchDocument(
            entry: entry,
            wishlistFeaturesEnabled: wishlistFeaturesEnabled
          )
          return (document.identity, entry)
        }
      )
      visible = searchResponse.results.compactMap { filteredByIdentity[$0.id] }
    }
    let computed = BrandCollectionComputedResults(
      overlay: overlay,
      visibleEntries: visible,
      reconciledFilter: reconciled,
      searchResponse: searchResponse,
      wasCacheHit: false,
      calculationMilliseconds: (CFAbsoluteTimeGetCurrent() - startedAt) * 1_000
    )
    insertResult(computed, for: resultsKey)
    return computed
  }

  func buildCount(for brandID: BrandID) -> Int { buildCounts[brandID, default: 0] }

  private func insertResult(
    _ result: BrandCollectionComputedResults,
    for key: ResultsKey
  ) {
    if resultCache[key] == nil,
      resultCache.count >= Self.maximumResultCacheEntries,
      let oldest = resultCacheOrder.first
    {
      resultCache[oldest] = nil
      resultCacheOrder.removeFirst()
    }
    resultCache[key] = result
    touchResultCacheKey(key)
  }

  private func touchResultCacheKey(_ key: ResultsKey) {
    resultCacheOrder.removeAll { $0 == key }
    resultCacheOrder.append(key)
  }

  private func recordsRevision(_ records: [BrandCollectionRecordSnapshot]) -> Int {
    var hasher = Hasher()
    records.sorted(by: { $0.backupID.uuidString < $1.backupID.uuidString }).forEach {
      hasher.combine($0)
    }
    return hasher.finalize()
  }

  private func includedBrandIDs(
    scope: BrandScope,
    preferences: BrandPreferencesDocument,
    records: [BrandCollectionRecordSnapshot]
  ) -> [BrandID] {
    switch scope {
    case .brand(let brandID):
      return [brandID]
    case .allEnabled:
      return preferences.orderedBrands.filter(\.isEnabled).map(\.id)
    case .allIncludingDisabled:
      let preferenceIDs = preferences.orderedBrands.map(\.id)
      let additional = Set(records.map(\.brandID)).subtracting(preferenceIDs)
      return preferenceIDs + additional.sorted { $0.rawValue < $1.rawValue }
    }
  }
}

// One shared presence enum keeps each three-way attribute filter mutually exclusive while making
// its default "Any" state explicit.
nonisolated enum BrandCollectionPresenceFilter: Hashable, Sendable {
  case any
  case hasValue
  case hasNoValue
}

nonisolated struct BrandCollectionFilter: Hashable, Sendable {
  var brandIDs: Set<BrandID> = []
  var statuses: Set<CanStatus> = []
  var availabilities: Set<DrinkAvailability> = []
  var buyAgainRaw: String?
  var flavourTokens: Set<BrandCollectionTagToken> = []
  var editionTokens: Set<BrandCollectionTagToken> = []
  var specialTagNames: Set<String> = []
  var contextTagNames: Set<String> = []
  var minimumRating: Double = 0
  var dateDrankAfter: Date?
  var dateDrankBefore: Date?
  var rollingDateRule: SmartShelfDateRule?
  var favouritesOnly = false
  var missingDataOnly = false
  var textureFilter: BrandCollectionPresenceFilter = .any
  var storyFilter: BrandCollectionPresenceFilter = .any
  var packagingVariantFilter: BrandCollectionPresenceFilter = .any
  var exactPackagingVariantID: UUID?
  var includesUntracked = true
  // New collection screens start with the most recently drunk cans, matching the established
  // collection default while leaving the controls free to select another field or direction.
  var sortField: CollectionSortField = .dateDrank
  var sortDirection: CollectionSortDirection = .descending

  var isActive: Bool {
    !brandIDs.isEmpty || !statuses.isEmpty || !availabilities.isEmpty || buyAgainRaw != nil
      || !flavourTokens.isEmpty || !editionTokens.isEmpty || !specialTagNames.isEmpty
      || !contextTagNames.isEmpty
      || minimumRating > 0 || dateDrankAfter != nil || dateDrankBefore != nil || rollingDateRule != nil || favouritesOnly
      || missingDataOnly || textureFilter != .any || storyFilter != .any
      || packagingVariantFilter != .any || exactPackagingVariantID != nil || !includesUntracked
  }

  var activeFilterCount: Int {
    var count = 0
    if !brandIDs.isEmpty { count += 1 }
    if !statuses.isEmpty { count += 1 }
    if !availabilities.isEmpty { count += 1 }
    if buyAgainRaw != nil { count += 1 }
    if !flavourTokens.isEmpty { count += 1 }
    if !editionTokens.isEmpty { count += 1 }
    if !specialTagNames.isEmpty { count += 1 }
    if !contextTagNames.isEmpty { count += 1 }
    if minimumRating > 0 { count += 1 }
    if dateDrankAfter != nil { count += 1 }
    if dateDrankBefore != nil { count += 1 }
    if rollingDateRule != nil { count += 1 }
    if favouritesOnly { count += 1 }
    if missingDataOnly { count += 1 }
    if textureFilter != .any { count += 1 }
    if storyFilter != .any { count += 1 }
    if packagingVariantFilter != .any { count += 1 }
    if exactPackagingVariantID != nil { count += 1 }
    if !includesUntracked { count += 1 }
    return count
  }

  var hasInvalidDateRange: Bool {
    guard let dateDrankAfter, let dateDrankBefore else { return false }
    return Calendar.current.startOfDay(for: dateDrankAfter)
      > Calendar.current.startOfDay(for: dateDrankBefore)
  }

  func reconciled(
    scope: BrandScope,
    availableBrandIDs: Set<BrandID>,
    availableFlavourTokens: Set<BrandCollectionTagToken>? = nil,
    availableEditionTokens: Set<BrandCollectionTagToken>? = nil,
    availableContextTagNames: Set<String>? = nil,
    availableAvailabilities: Set<DrinkAvailability>? = nil,
    supportsTextureFilter: Bool? = nil,
    supportsStoryFilter: Bool? = nil,
    hasCatalogueEntries: Bool? = nil,
    availablePackagingVariantIDs: Set<UUID>? = nil,
    allowsExactPackagingVariant: Bool? = nil
  ) -> BrandCollectionFilter {
    var copy = self
    switch scope {
    case .brand:
      copy.brandIDs = []
    case .allEnabled, .allIncludingDisabled:
      copy.brandIDs.formIntersection(availableBrandIDs)
    }
    copy.flavourTokens = copy.flavourTokens.filter { availableBrandIDs.contains($0.brandID) }
    copy.editionTokens = copy.editionTokens.filter { availableBrandIDs.contains($0.brandID) }
    if let availableFlavourTokens { copy.flavourTokens.formIntersection(availableFlavourTokens) }
    if let availableEditionTokens { copy.editionTokens.formIntersection(availableEditionTokens) }
    if let availableContextTagNames {
      copy.contextTagNames = copy.contextTagNames.filter { BrandCollectionFilterNames.contains(availableContextTagNames, $0) }
    }
    if let availableAvailabilities { copy.availabilities.formIntersection(availableAvailabilities) }
    if supportsTextureFilter == false { copy.textureFilter = .any }
    if supportsStoryFilter == false { copy.storyFilter = .any }
    if hasCatalogueEntries == false { copy.includesUntracked = true }
    if let availablePackagingVariantIDs {
      if availablePackagingVariantIDs.isEmpty { copy.packagingVariantFilter = .any }
      if let exactPackagingVariantID = copy.exactPackagingVariantID,
         !availablePackagingVariantIDs.contains(exactPackagingVariantID) {
        copy.exactPackagingVariantID = nil
      }
    }
    if allowsExactPackagingVariant == false { copy.exactPackagingVariantID = nil }
    return copy
  }

  func apply(to entries: [BrandCollectionEntry], dates: SmartShelfDateContext = .init()) -> [BrandCollectionEntry] {
    // Resolve once, outside the record loop. A failed rolling window matches nothing.
    let window = rollingDateRule.flatMap { dates.window(for: $0) }
    let filtered = entries.filter { entry in
      if !brandIDs.isEmpty, !brandIDs.contains(entry.brandID) { return false }
      if !includesUntracked, entry.record == nil { return false }
      if !statuses.isEmpty {
        guard let status = entry.status, statuses.contains(status) else { return false }
      }
      if !availabilities.isEmpty {
        guard let availability = entry.availability, availabilities.contains(availability)
        else { return false }
      }
      if let buyAgainRaw, entry.record?.buyAgainRaw != buyAgainRaw { return false }
      let entryFlavours = entry.flavourNames.map {
        BrandCollectionTagToken(brandID: entry.brandID, name: $0)
      }
      let entryEditions = entry.editionNames.map {
        BrandCollectionTagToken(brandID: entry.brandID, name: $0)
      }
      if !flavourTokens.isEmpty, flavourTokens.isDisjoint(with: entryFlavours) { return false }
      if !editionTokens.isEmpty, editionTokens.isDisjoint(with: entryEditions) { return false }
      if !specialTagNames.isEmpty, !BrandCollectionFilterNames.matches(specialTagNames, entry.specialTagNames) {
        return false
      }
      if !contextTagNames.isEmpty, !BrandCollectionFilterNames.matches(contextTagNames, entry.contextTagNames) {
        return false
      }
      // Texture choices apply only to tracked cans because catalogue-only entries do not have
      // a saved per-can texture value to compare.
      switch textureFilter {
      case .any:
        break
      case .hasValue:
        if entry.record?.hasTexture != true { return false }
      case .hasNoValue:
        if entry.record?.hasTexture != false { return false }
      }
      // Story presence comes from trimmed saved text, so whitespace-only stories count as absent.
      switch storyFilter {
      case .any:
        break
      case .hasValue:
        if entry.record?.storyApplies != true || entry.record?.hasStory != true { return false }
      case .hasNoValue:
        if entry.record?.storyApplies != true || entry.record?.hasStory != false { return false }
      }
      switch packagingVariantFilter {
      case .any:
        break
      case .hasValue:
        if entry.record?.hasPackagingVariant != true { return false }
      case .hasNoValue:
        if entry.record?.hasPackagingVariant != false { return false }
      }
      if let exactPackagingVariantID,
         entry.record?.packagingVariantID != exactPackagingVariantID {
        return false
      }
      if minimumRating > 0, entry.rating < minimumRating { return false }
      if rollingDateRule != nil {
        guard let window, let drank = entry.record?.dateDrank, window.contains(drank) else { return false }
      }
      if let dateDrankAfter {
        guard let drank = entry.record?.dateDrank, drank >= dateDrankAfter else { return false }
      }
      if let dateDrankBefore {
        let startOfDay = dates.calendar.startOfDay(for: dateDrankBefore)
        let exclusiveEnd = dates.calendar.date(byAdding: .day, value: 1, to: startOfDay)
          ?? dateDrankBefore
        guard let drank = entry.record?.dateDrank, drank < exclusiveEnd else { return false }
      }
      if favouritesOnly, !entry.isFavourite { return false }
      if missingDataOnly, !entry.hasMissingUserData { return false }
      return true
    }
    return filtered.sorted(by: sortPrecedes)
  }

  private func sortPrecedes(_ lhs: BrandCollectionEntry, _ rhs: BrandCollectionEntry) -> Bool {
    // Missing dates always follow real dates; reversing the whole comparison for descending order
    // would otherwise place untracked and undrunk entries ahead of the most recently drunk cans.
    switch sortField {
    case .dateDrank:
      return datePrecedes(lhs.record?.dateDrank, rhs.record?.dateDrank, lhs, rhs)
    case .dateBought:
      return datePrecedes(lhs.record?.dateBought, rhs.record?.dateBought, lhs, rhs)
    case .name, .rating:
      break
    }
    return sortDirection == .ascending
      ? ascendingPrecedes(lhs, rhs)
      : ascendingPrecedes(rhs, lhs)
  }

  private func datePrecedes(
    _ lhsDate: Date?,
    _ rhsDate: Date?,
    _ lhs: BrandCollectionEntry,
    _ rhs: BrandCollectionEntry
  ) -> Bool {
    switch (lhsDate, rhsDate) {
    case let (lhsDate?, rhsDate?):
      if lhsDate == rhsDate { return namePrecedes(lhs, rhs) }
      return sortDirection == .ascending ? lhsDate < rhsDate : lhsDate > rhsDate
    case (_?, nil): return true
    case (nil, _?): return false
    case (nil, nil): return namePrecedes(lhs, rhs)
    }
  }

  private func ascendingPrecedes(
    _ lhs: BrandCollectionEntry,
    _ rhs: BrandCollectionEntry
  ) -> Bool {
    switch sortField {
    case .rating:
      if lhs.rating != rhs.rating {
        return lhs.rating < rhs.rating
      }
      return namePrecedes(lhs, rhs)
    case .dateDrank, .dateBought:
      return namePrecedes(lhs, rhs)
    case .name:
      return namePrecedes(lhs, rhs)
    }
  }

  private func namePrecedes(_ lhs: BrandCollectionEntry, _ rhs: BrandCollectionEntry) -> Bool {
    let comparison = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
    if comparison != .orderedSame { return comparison == .orderedAscending }
    if lhs.brandID != rhs.brandID { return lhs.brandID.rawValue < rhs.brandID.rawValue }
    return String(describing: lhs.id) < String(describing: rhs.id)
  }
}
