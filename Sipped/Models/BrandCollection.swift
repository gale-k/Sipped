import Foundation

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
  let hasPhoto: Bool
  let hasStory: Bool
  let hasNotes: Bool
  let sizeMillilitres: Int
  let flavourNames: [String]
  let editionNames: [String]
  let specialTagNames: [String]
  let dateAdded: Date
  let dateBought: Date?
  let dateDrank: Date?

  var catalogueKey: DrinkKey? {
    guard let catalogueDrinkID, !catalogueDrinkID.isEmpty else { return nil }
    return DrinkKey(brandID: brandID, catalogueDrinkID: catalogueDrinkID)
  }

  init(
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
    hasPhoto: Bool = false,
    hasStory: Bool = false,
    hasNotes: Bool = false,
    sizeMillilitres: Int = 0,
    flavourNames: [String] = [],
    editionNames: [String] = [],
    specialTagNames: [String] = [],
    dateAdded: Date = .distantPast,
    dateBought: Date? = nil,
    dateDrank: Date? = nil
  ) {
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
    self.hasNotes = hasNotes
    self.sizeMillilitres = sizeMillilitres
    self.flavourNames = flavourNames
    self.editionNames = editionNames
    self.specialTagNames = specialTagNames
    self.dateAdded = dateAdded
    self.dateBought = dateBought
    self.dateDrank = dateDrank
  }
}

extension BrandCollectionRecordSnapshot {
  @MainActor
  init(can: Can) {
    self.init(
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
      hasPhoto: can.photoData != nil,
      hasStory: !can.story.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      hasNotes: !can.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      sizeMillilitres: can.displaySizeMilliliters,
      flavourNames: can.flavourTags.map(\.name),
      editionNames: can.editionTags.map(\.name),
      specialTagNames: can.specialTags.map(\.name),
      dateAdded: can.dateAdded,
      dateBought: can.displayDateBought,
      dateDrank: can.dateDrank
    )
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

  var sizeMillilitres: [Int] {
    if let record, record.sizeMillilitres > 0 { return [record.sizeMillilitres] }
    return definition?.supportedSizesMillilitres ?? []
  }

  var hasMissingUserData: Bool {
    guard let record else { return false }
    return !record.hasPhoto
      || (record.status == .drank && record.rating <= 0)
      || !record.hasNotes
      || !record.hasStory
  }

  var searchableText: String {
    ([displayName]
      + aliases
      + flavourNames
      + editionNames
      + specialTagNames
      + (record?.manuallyStoredBarcodes ?? []))
      .joined(separator: " ")
      .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
      .lowercased()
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
  let eligibleCatalogueCount: Int?
  let completedCatalogueCount: Int
  let customRecordCount: Int

  var completionFraction: Double? {
    guard let eligibleCatalogueCount, eligibleCatalogueCount > 0 else { return nil }
    return min(Double(completedCatalogueCount) / Double(eligibleCatalogueCount), 1)
  }
}

// Flavour and edition names are brand-local catalogue semantics. Qualifying their filter token by
// brand keeps equal visible names independent in a combined collection; special tags remain global.
nonisolated struct BrandCollectionTagToken: Hashable, Sendable, Identifiable {
  let brandID: BrandID
  let name: String

  var id: String { "\(brandID.rawValue):\(name)" }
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
      var completedCatalogueKeys: Set<DrinkKey> = []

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
            if definition.availability != .discontinued,
              matches.contains(where: { $0.1.status == .drank })
            {
              completedCatalogueKeys.insert(key)
            }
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

      let eligibleCount = pack?.drinks.lazy.filter { $0.availability != .discontinued }.count
      progress.append(
        BrandCollectionProgress(
          id: brandID,
          trackedCount: brandRecords.count,
          drankCount: brandRecords.lazy.filter { $0.status == .drank }.count,
          eligibleCatalogueCount: eligibleCount,
          completedCatalogueCount: completedCatalogueKeys.count,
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
    return lhs.backupID.uuidString < rhs.backupID.uuidString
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
}

// Results are partitioned per brand and immutable pack/record revision. In All Enabled scope a Red
// Bull edit therefore rebuilds only Red Bull while the cached Monster component is reused. Actor
// execution keeps grouping and sorting off the main actor and remains structured/cancellable.
actor BrandCollectionResultsRepository {
  static let shared = BrandCollectionResultsRepository()

  private struct ComponentKey: Hashable {
    let brandID: BrandID
    let recordsRevision: Int
    let packID: String?
    let packVersion: String?
    let catalogueError: String?
  }

  private var components: [ComponentKey: BrandCollectionOverlay] = [:]
  private var buildCounts: [BrandID: Int] = [:]

  func results(
    scope: BrandScope,
    preferences: BrandPreferencesDocument,
    records: [BrandCollectionRecordSnapshot],
    cataloguePacks: [BrandID: CataloguePack],
    catalogueErrorsByBrand: [BrandID: String],
    filter: BrandCollectionFilter,
    searchText: String
  ) -> BrandCollectionComputedResults {
    let brandIDs = includedBrandIDs(scope: scope, preferences: preferences, records: records)
    var entries: [BrandCollectionEntry] = []
    var progress: [BrandCollectionProgress] = []
    var errors: [BrandID: String] = [:]

    for brandID in brandIDs {
      guard !Task.isCancelled else {
        return BrandCollectionComputedResults(
          overlay: BrandCollectionOverlay(entries: [], progress: [], catalogueErrorsByBrand: [:]),
          visibleEntries: [],
          reconciledFilter: filter
        )
      }
      let brandRecords = records.filter { $0.brandID == brandID }
      let pack = cataloguePacks[brandID]
      let error = catalogueErrorsByBrand[brandID]
      let key = ComponentKey(
        brandID: brandID,
        recordsRevision: recordsRevision(brandRecords),
        packID: pack?.packID,
        packVersion: pack?.catalogueVersion,
        catalogueError: error
      )
      let component: BrandCollectionOverlay
      if let cached = components[key] {
        component = cached
      } else {
        component = BrandCollectionOverlayBuilder.build(
          scope: .brand(brandID),
          preferences: preferences,
          records: brandRecords,
          cataloguePacks: pack.map { [brandID: $0] } ?? [:],
          catalogueErrorsByBrand: error.map { [brandID: $0] } ?? [:]
        )
        // Retain only the newest revision for a brand so repeated edits cannot grow memory without
        // bound while unrelated brands continue to benefit from their cached component.
        components = components.filter { $0.key.brandID != brandID }
        components[key] = component
        buildCounts[brandID, default: 0] += 1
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
    let reconciled = filter.reconciled(
      scope: scope,
      availableBrandIDs: availableIDs,
      availableFlavourTokens: availableFlavours,
      availableEditionTokens: availableEditions
    )
    let visible = reconciled
      .apply(to: entries, searchText: searchText)
    return BrandCollectionComputedResults(
      overlay: overlay,
      visibleEntries: visible,
      reconciledFilter: reconciled
    )
  }

  func buildCount(for brandID: BrandID) -> Int { buildCounts[brandID, default: 0] }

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

nonisolated struct BrandCollectionFilter: Hashable, Sendable {
  var brandIDs: Set<BrandID> = []
  var statuses: Set<CanStatus> = []
  var availabilities: Set<DrinkAvailability> = []
  var buyAgainRaw: String?
  var flavourTokens: Set<BrandCollectionTagToken> = []
  var editionTokens: Set<BrandCollectionTagToken> = []
  var specialTagNames: Set<String> = []
  var minimumRating: Double = 0
  var dateDrankAfter: Date?
  var dateDrankBefore: Date?
  var favouritesOnly = false
  var missingDataOnly = false
  var includesUntracked = true
  var sortField: CollectionSortField = .name
  var sortDirection: CollectionSortDirection = .ascending

  var isActive: Bool {
    !brandIDs.isEmpty || !statuses.isEmpty || !availabilities.isEmpty || buyAgainRaw != nil
      || !flavourTokens.isEmpty || !editionTokens.isEmpty || !specialTagNames.isEmpty
      || minimumRating > 0 || dateDrankAfter != nil || dateDrankBefore != nil || favouritesOnly
      || missingDataOnly || !includesUntracked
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
    availableEditionTokens: Set<BrandCollectionTagToken>? = nil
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
    return copy
  }

  func apply(to entries: [BrandCollectionEntry], searchText: String) -> [BrandCollectionEntry] {
    let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
      .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
      .lowercased()
    let filtered = entries.filter { entry in
      if !query.isEmpty, !entry.searchableText.contains(query) { return false }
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
      if !specialTagNames.isEmpty, specialTagNames.isDisjoint(with: entry.specialTagNames) {
        return false
      }
      if minimumRating > 0, entry.rating < minimumRating { return false }
      if let dateDrankAfter {
        guard let drank = entry.record?.dateDrank, drank >= dateDrankAfter else { return false }
      }
      if let dateDrankBefore {
        let startOfDay = Calendar.current.startOfDay(for: dateDrankBefore)
        let exclusiveEnd = Calendar.current.date(byAdding: .day, value: 1, to: startOfDay)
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
    sortDirection == .ascending
      ? ascendingPrecedes(lhs, rhs)
      : ascendingPrecedes(rhs, lhs)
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
    case .dateDrank:
      return optionalDatePrecedes(lhs.record?.dateDrank, rhs.record?.dateDrank, lhs, rhs)
    case .dateBought:
      return optionalDatePrecedes(lhs.record?.dateBought, rhs.record?.dateBought, lhs, rhs)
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

  private func optionalDatePrecedes(
    _ lhsDate: Date?,
    _ rhsDate: Date?,
    _ lhs: BrandCollectionEntry,
    _ rhs: BrandCollectionEntry
  ) -> Bool {
    switch (lhsDate, rhsDate) {
    case let (lhsDate?, rhsDate?):
      return lhsDate == rhsDate ? namePrecedes(lhs, rhs) : lhsDate < rhsDate
    case (_?, nil): return true
    case (nil, _?): return false
    case (nil, nil): return namePrecedes(lhs, rhs)
    }
  }
}
