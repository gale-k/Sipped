import Foundation

// Search indexes are deliberately in-memory. This keeps private notes and stories out of another
// persisted file while the version still gives every cache entry an explicit invalidation boundary.
nonisolated enum BrandSearchIndexVersion {
  // V3 separates literal legacy codes from validated GTIN identity and preserves known symbology.
  static let current = 3
}

// The first search release renders drink results, but the stable kind vocabulary leaves room for
// grouped expedition, achievement, brand and settings results without changing drink identity.
nonisolated enum BrandSearchResultKind: String, Codable, Hashable, Sendable {
  case catalogueDrink = "catalogue-drink"
  case trackedDrink = "tracked-drink"
  case consumptionRecord = "consumption-record"
  case wishlistItem = "wishlist-item"
  case expeditionItem = "expedition-item"
  case achievement
  case brand
  case settingsDestination = "settings-destination"
}

// Search identity never depends on visible text or result order. Ambiguous records remain visible
// but intentionally have no route, matching collection recovery behaviour for duplicate backup IDs.
nonisolated enum BrandSearchIdentity: Hashable, Sendable {
  case catalogue(DrinkKey)
  case record(brandID: BrandID, backupID: UUID)
  case ambiguousRecord(brandID: BrandID, backupID: UUID, occurrence: Int)

  var brandID: BrandID {
    switch self {
    case .catalogue(let key): key.brandID
    case .record(let brandID, _), .ambiguousRecord(let brandID, _, _): brandID
    }
  }

  var route: AppRoute? {
    switch self {
    case .catalogue(let key): .catalogueDrink(key)
    case .record(let brandID, let backupID): .drink(brandID: brandID, backupID: backupID)
    case .ambiguousRecord: nil
    }
  }

  fileprivate var stableSortKey: String {
    switch self {
    case .catalogue(let key):
      "catalogue|\(key.brandID.rawValue)|\(key.catalogueDrinkID)"
    case .record(let brandID, let backupID):
      "record|\(brandID.rawValue)|\(backupID.uuidString.lowercased())"
    case .ambiguousRecord(let brandID, let backupID, let occurrence):
      "ambiguous|\(brandID.rawValue)|\(backupID.uuidString.lowercased())|\(occurrence)"
    }
  }
}

// Documents contain only lightweight values copied at the model boundary. `privateTerms` may hold
// notes or stories, so documents never leave process memory and are never used in notifications.
nonisolated struct BrandSearchDocument: Hashable, Sendable, Identifiable {
  let identity: BrandSearchIdentity
  let kind: BrandSearchResultKind
  let canonicalName: String
  let aliases: [String]
  let brandTerms: [String]
  let detailTerms: [String]
  let privateTerms: [String]
  let barcodes: [String]
  let isCollected: Bool
  let isFavourite: Bool
  let verifiedBarcodes: [VerifiedBarcode]

  // Existing projections keep passing unlabelled manual strings. Catalogue projections carry
  // their format separately so an eight-digit UPC-E is never indexed as an EAN-8 by length.
  init(
    identity: BrandSearchIdentity,
    kind: BrandSearchResultKind,
    canonicalName: String,
    aliases: [String],
    brandTerms: [String],
    detailTerms: [String],
    privateTerms: [String],
    barcodes: [String],
    isCollected: Bool,
    isFavourite: Bool,
    verifiedBarcodes: [VerifiedBarcode] = []
  ) {
    self.identity = identity
    self.kind = kind
    self.canonicalName = canonicalName
    self.aliases = aliases
    self.brandTerms = brandTerms
    self.detailTerms = detailTerms
    self.privateTerms = privateTerms
    self.barcodes = barcodes
    self.isCollected = isCollected
    self.isFavourite = isFavourite
    self.verifiedBarcodes = verifiedBarcodes
  }

  var id: BrandSearchIdentity { identity }
  var brandID: BrandID { identity.brandID }

  // Identification and ordinary search must derive exactly the same barcode keys. Keeping this
  // projection shared also lets a selected destination be rechecked without text matching.
  var barcodeComparisonKeys: Set<BarcodeComparisonKey> {
    var keys = Set(barcodes.flatMap { BarcodeComparisonPolicy.storedKeys($0) })
    for barcode in verifiedBarcodes {
      if let format = RetailBarcodeSymbology(catalogueValue: barcode.symbology) {
        keys.formUnion(BarcodeComparisonPolicy.storedKeys(barcode.value, symbology: format))
      } else {
        keys.formUnion(BarcodeComparisonPolicy.legacyKeys(barcode.value))
      }
    }
    return keys
  }
  var route: AppRoute? { identity.route }
}

nonisolated enum BrandSearchMatchKind: String, Codable, Hashable, Sendable {
  case exactBarcode = "exact-barcode"
  case exactCanonicalName = "exact-canonical-name"
  case exactAlias = "exact-alias"
  case canonicalPrefix = "canonical-prefix"
  case aliasPrefix = "alias-prefix"
  case brand = "brand"
  case text
}

nonisolated struct BrandSearchResult: Hashable, Sendable, Identifiable {
  let document: BrandSearchDocument
  let matchKind: BrandSearchMatchKind
  let score: Int

  var id: BrandSearchIdentity { document.identity }
  var brandID: BrandID { document.brandID }
  var route: AppRoute? { document.route }

  fileprivate static func precedes(_ lhs: BrandSearchResult, _ rhs: BrandSearchResult) -> Bool {
    if lhs.score != rhs.score { return lhs.score > rhs.score }
    let lhsName = BrandSearchNormaliser.text(lhs.document.canonicalName)
    let rhsName = BrandSearchNormaliser.text(rhs.document.canonicalName)
    if lhsName != rhsName { return lhsName < rhsName }
    if lhs.brandID != rhs.brandID { return lhs.brandID.rawValue < rhs.brandID.rawValue }
    return lhs.id.stableSortKey < rhs.id.stableSortKey
  }
}

// A conflict is informational rather than an error: every candidate stays separately visible and
// the UI never opens one automatically simply because it happened to sort first.
nonisolated struct BrandBarcodeConflict: Hashable, Sendable {
  let normalisedBarcode: String
  let results: [BrandSearchResult]
}

nonisolated struct BrandSearchResponse: Hashable, Sendable {
  let indexVersion: Int
  let normalisedQuery: String
  let results: [BrandSearchResult]
  let barcodeConflict: BrandBarcodeConflict?

  static let empty = BrandSearchResponse(
    indexVersion: BrandSearchIndexVersion.current,
    normalisedQuery: "",
    results: [],
    barcodeConflict: nil
  )
}

// Normalisation is intentionally conservative: punctuation, spacing, apostrophes and hyphens are
// made equivalent, but no edit-distance or phonetic fuzzy match can collapse unrelated drinks.
nonisolated enum BrandSearchNormaliser {
  static func text(_ value: String) -> String {
    let folded = value.replacingOccurrences(of: "'", with: "")
      .replacingOccurrences(of: "’", with: "")
      .folding(
      options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
      locale: Locale(identifier: "en_GB")
    ).lowercased()
    return folded.components(separatedBy: CharacterSet.alphanumerics.inverted)
      .filter { !$0.isEmpty }
      .joined(separator: " ")
  }

  static func compact(_ value: String) -> String {
    text(value).replacingOccurrences(of: " ", with: "")
  }
}

// One immutable index owns one brand only. Combined search queries several brand components rather
// than copying their documents into a second global index.
nonisolated struct BrandSearchIndex: Hashable, Sendable {
  let version: Int
  let brandID: BrandID
  let revision: Int
  private let documents: [IndexedDocument]

  fileprivate init(brandID: BrandID, revision: Int, source: [BrandSearchDocument]) {
    version = BrandSearchIndexVersion.current
    self.brandID = brandID
    self.revision = revision
    documents = source.filter { $0.brandID == brandID }.map(IndexedDocument.init)
  }

  fileprivate func search(
    _ rawQuery: String,
    activeBrandID: BrandID?,
    barcodeKeys: Set<BarcodeComparisonKey>,
    barcodeOnly: Bool
  ) -> [BrandSearchResult] {
    let query = BrandSearchNormaliser.text(rawQuery)
    guard !Task.isCancelled else { return [] }
    return documents.compactMap { document in
      guard !Task.isCancelled,
        let match = document.match(query: query, barcodeKeys: barcodeKeys, barcodeOnly: barcodeOnly)
      else { return nil }
      var score = match.score
      if document.source.isCollected { score += 20 }
      if document.source.brandID == activeBrandID { score += 10 }
      if document.source.isFavourite { score += 5 }
      return BrandSearchResult(document: document.source, matchKind: match.kind, score: score)
    }.sorted(by: BrandSearchResult.precedes)
  }

  private struct IndexedDocument: Hashable, Sendable {
    let source: BrandSearchDocument
    let canonical: String
    let aliases: [String]
    let brandTerms: [String]
    let searchableText: String
    let searchableTokens: [String]
    let barcodes: Set<BarcodeComparisonKey>

    init(_ source: BrandSearchDocument) {
      self.source = source
      canonical = BrandSearchNormaliser.text(source.canonicalName)
      aliases = source.aliases.map(BrandSearchNormaliser.text).filter { !$0.isEmpty }
      brandTerms = source.brandTerms.map(BrandSearchNormaliser.text).filter { !$0.isEmpty }
      let allTerms = [source.canonicalName]
        + source.aliases
        + source.brandTerms
        + source.detailTerms
        + source.privateTerms
      searchableText = allTerms.map(BrandSearchNormaliser.text)
        .filter { !$0.isEmpty }
        .joined(separator: " ")
      searchableTokens = searchableText.split(separator: " ").map(String.init)
      barcodes = source.barcodeComparisonKeys
    }

    func match(
      query: String,
      barcodeKeys: Set<BarcodeComparisonKey>,
      barcodeOnly: Bool
    ) -> (kind: BrandSearchMatchKind, score: Int)? {
      if !barcodes.isDisjoint(with: barcodeKeys) { return (.exactBarcode, 1_000) }
      // A supplied scanner format requests barcode identity, never a similarly named text result.
      // Empty text also must not become a prefix match when looking up a punctuation-only legacy ID.
      guard !barcodeOnly, !query.isEmpty else { return nil }
      if canonical == query { return (.exactCanonicalName, 900) }
      if aliases.contains(query) { return (.exactAlias, 850) }
      if canonical.hasPrefix(query) { return (.canonicalPrefix, 700) }
      if aliases.contains(where: { $0.hasPrefix(query) }) { return (.aliasPrefix, 650) }
      if brandTerms.contains(query) || brandTerms.contains(where: { $0.hasPrefix(query) }) {
        return (.brand, 600)
      }
      if searchableText.contains(query) { return (.text, 450) }

      // Multi-word queries may span non-adjacent factual/private fields, but every query token must
      // still be an exact token or prefix. This stays predictable without edit-distance guessing.
      let queryTokens = query.split(separator: " ").map(String.init)
      if !queryTokens.isEmpty,
        queryTokens.allSatisfy({ queryToken in
          searchableTokens.contains { $0 == queryToken || $0.hasPrefix(queryToken) }
        })
      {
        return (.text, 400)
      }
      return nil
    }
  }
}

// The actor cache is partitioned by brand and source revision. Updating one Red Bull record cannot
// rebuild Monster's index, and cancellation is checked between brand components and documents.
actor BrandSearchIndexRepository {
  static let shared = BrandSearchIndexRepository()

  private struct CachedComponent {
    let revision: Int
    let index: BrandSearchIndex
  }

  private var components: [BrandID: CachedComponent] = [:]
  private var buildCounts: [BrandID: Int] = [:]

  func search(
    query: String,
    documents: [BrandSearchDocument],
    activeBrandID: BrandID? = nil,
    barcodeSymbology: RetailBarcodeSymbology? = nil
  ) -> BrandSearchResponse {
    let normalisedQuery = BrandSearchNormaliser.text(query)
    let barcodeKeys = BarcodeComparisonPolicy.queryKeys(query, symbology: barcodeSymbology)
    guard !normalisedQuery.isEmpty || !barcodeKeys.isEmpty, !Task.isCancelled else {
      return BrandSearchResponse(
        indexVersion: BrandSearchIndexVersion.current,
        normalisedQuery: normalisedQuery,
        results: [],
        barcodeConflict: nil
      )
    }

    let grouped = Dictionary(grouping: documents, by: \.brandID)
    var results: [BrandSearchResult] = []
    for brandID in grouped.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
      guard !Task.isCancelled, let brandDocuments = grouped[brandID] else {
        return BrandSearchResponse(
          indexVersion: BrandSearchIndexVersion.current,
          normalisedQuery: normalisedQuery,
          results: [],
          barcodeConflict: nil
        )
      }
      let revision = sourceRevision(brandDocuments)
      let index: BrandSearchIndex
      if let cached = components[brandID],
        cached.revision == revision,
        cached.index.version == BrandSearchIndexVersion.current
      {
        index = cached.index
      } else {
        index = BrandSearchIndex(brandID: brandID, revision: revision, source: brandDocuments)
        components[brandID] = CachedComponent(revision: revision, index: index)
        buildCounts[brandID, default: 0] += 1
      }
      results.append(contentsOf: index.search(
        query,
        activeBrandID: activeBrandID,
        barcodeKeys: barcodeKeys,
        barcodeOnly: barcodeSymbology != nil
      ))
    }
    results.sort(by: BrandSearchResult.precedes)

    let exactBarcodeResults = results.filter { $0.matchKind == .exactBarcode }
    let conflict = exactBarcodeResults.count > 1
      ? BrandBarcodeConflict(
        normalisedBarcode: BarcodeComparisonPolicy.displayValue(query),
        results: exactBarcodeResults
      )
      : nil
    return BrandSearchResponse(
      indexVersion: BrandSearchIndexVersion.current,
      normalisedQuery: normalisedQuery,
      results: results,
      barcodeConflict: conflict
    )
  }

  func buildCount(for brandID: BrandID) -> Int { buildCounts[brandID, default: 0] }

  func invalidate(brandID: BrandID? = nil) {
    if let brandID { components.removeValue(forKey: brandID) }
    else { components.removeAll() }
  }

  private func sourceRevision(_ documents: [BrandSearchDocument]) -> Int {
    // Swift's process-seeded hash is intentional here: revisions never leave this in-memory actor,
    // so they only need to detect changes during the current launch rather than survive restarts.
    var hasher = Hasher()
    hasher.combine(BrandSearchIndexVersion.current)
    documents.sorted { $0.id.stableSortKey < $1.id.stableSortKey }.forEach { hasher.combine($0) }
    return hasher.finalize()
  }
}

extension BrandSearchDocument {
  nonisolated init(
    entry: BrandCollectionEntry,
    registry: BrandRegistry = .supported,
    savedBrandName: String? = nil,
    wishlistFeaturesEnabled: Bool = WishlistFeaturePreference.defaultValue
  ) {
    let identity: BrandSearchIdentity
    switch entry.id {
    case .catalogue(let key):
      identity = .catalogue(key)
    case .record(let brandID, let backupID):
      identity = .record(brandID: brandID, backupID: backupID)
    case .ambiguousRecord(let brandID, let backupID, let occurrence):
      identity = .ambiguousRecord(
        brandID: brandID,
        backupID: backupID,
        occurrence: occurrence
      )
    }

    let brand = registry.definition(for: entry.brandID)
    let sizes = entry.sizeMillilitres.flatMap { ["\($0) ml", "\($0)ml"] }
    let availability = entry.availability.map { [$0.rawValue] } ?? []
    // Hidden wishlist terminology is excluded from the in-memory search corpus as well as the
    // rendered result, so typing the hidden feature name cannot reveal preserved record state.
    let status: [String]
    if let entryStatus = entry.status,
      WishlistFeatureVisibility.presents(
        status: entryStatus,
        isEnabled: wishlistFeaturesEnabled
      )
    {
      status = [entryStatus.rawValue]
    } else {
      status = []
    }
    // User-created names live in preferences. Keep compatibility registry terms for callers that
    // explicitly supply a registry, while preferring the saved display name when available.
    let brandTerms = [entry.brandID.rawValue, savedBrandName ?? brand?.displayName, brand?.shortDisplayName]
      .compactMap { $0 } + (brand?.aliases ?? [])
    var detailTerms: [String] = entry.flavourNames
    detailTerms.append(contentsOf: entry.editionNames)
    detailTerms.append(contentsOf: entry.specialTagNames)
    detailTerms.append(contentsOf: sizes)
    detailTerms.append(contentsOf: availability)
    detailTerms.append(contentsOf: status)
    // Variant labels are public metadata; distinguishing notes remain in the private in-memory
    // corpus beside personal notes and never leave the process search index.
    if let variantLabel = entry.record?.packagingVariantLabel {
      detailTerms.append(variantLabel)
    }
    var privateTerms = [entry.record?.notes].compactMap { $0 }
    if entry.record?.storyApplies == true, let story = entry.record?.story {
      // A dormant preserved story is deliberately excluded while this physical can is opted out;
      // search must not route to content which its detail screen intentionally keeps hidden.
      privateTerms.append(story)
    }
    if let variantNote = entry.record?.packagingVariantNote {
      privateTerms.append(variantNote)
    }
    privateTerms.append(contentsOf: entry.record?.occasionNames ?? [])
    privateTerms.append(contentsOf: entry.record?.moodNames ?? [])
    self.init(
      identity: identity,
      kind: entry.record == nil ? .catalogueDrink : .trackedDrink,
      canonicalName: entry.displayName,
      aliases: entry.aliases,
      brandTerms: brandTerms,
      detailTerms: detailTerms,
      privateTerms: privateTerms,
      barcodes: entry.record?.manuallyStoredBarcodes ?? [],
      isCollected: entry.record != nil,
      isFavourite: entry.isFavourite,
      verifiedBarcodes: entry.definition?.verifiedBarcodes ?? []
    )
  }
}
