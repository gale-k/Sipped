import Foundation

// Taste DNA never persists or synchronises this source marker. It exists only in an immutable
// Stats snapshot so the UI can distinguish values entered on a drink from inherited defaults.
nonisolated enum TasteDNAValueSource: String, Hashable, Sendable {
  case explicit
  case edition
  case brandDefault

  var explanation: String {
    switch self {
    case .explicit: String(localized: "saved on the drink")
    case .edition: String(localized: "resolved from its edition")
    case .brandDefault: String(localized: "resolved from the brand default")
    }
  }
}

nonisolated struct TasteDNATagValue: Hashable, Sendable {
  let syncID: UUID
  let name: String
  let brandID: BrandID?
}

// This is the complete, value-only analytical input. Free-form notes, stories, media, barcodes and
// inferred name tokens are deliberately absent, which keeps the feature private and explainable.
nonisolated struct TasteDNARecord: Hashable, Sendable {
  let stableID: UUID
  let brandID: BrandID
  let eventDate: Date?
  let status: CanStatus
  let rating: Double
  let isFavourite: Bool
  let buyAgain: BuyAgain?
  let tasteRating: Double?
  let canDesignRating: Double?
  let chaosRating: Double?
  let emotionalAttachmentRating: Double?
  let flavourTags: [TasteDNATagValue]
  let editionTags: [TasteDNATagValue]
  let specialTags: [TasteDNATagValue]
  let sizeMillilitres: Int?
  let sizeSource: TasteDNAValueSource?
  let temperature: DrinkTemperature?
  let price: Double?
  let priceSource: TasteDNAValueSource?
  let caffeineMilligrams: Int?
  let caffeineSource: TasteDNAValueSource?
  let sugarGrams: Int?
  let sugarSource: TasteDNAValueSource?
  let taurineMilligrams: Int?
  let taurineSource: TasteDNAValueSource?
  let moodNames: [String]
  let occasionNames: [String]
}

nonisolated enum TasteDNATraitKind: String, Hashable, Sendable {
  case flavour
  case edition
  case special
  case brand
  case size
  case temperature
  case price
  case caffeine
  case sugar
  case taurine
  case mood
  case occasion

  var section: TasteDNASectionKind {
    switch self {
    case .flavour, .edition, .special: .flavours
    case .brand: .brands
    case .size, .temperature, .price, .caffeine, .sugar, .taurine: .serving
    case .mood, .occasion: .context
    }
  }
}

// Taste DNA and Taste Evolution consume this one stable trait projection. Keeping identity,
// inherited-value exclusions and bucket boundaries here prevents the two features from describing
// the same saved record with subtly different semantics.
nonisolated struct TasteDNATraitValue: Hashable, Sendable {
  let id: String
  let kind: TasteDNATraitKind
  let label: String
  let ownerBrandName: String?
  let source: TasteDNAValueSource?
}

nonisolated enum TasteDNATraitProjector {
  static func values(
    for record: TasteDNARecord,
    scope: BrandScope,
    brandNames: [BrandID: String]
  ) -> [TasteDNATraitValue] {
    var values: [TasteDNATraitValue] = []
    appendTags(record.flavourTags, kind: .flavour, scope: scope, brandNames: brandNames, to: &values)
    appendTags(record.editionTags, kind: .edition, scope: scope, brandNames: brandNames, to: &values)
    appendTags(record.specialTags, kind: .special, scope: scope, brandNames: brandNames, to: &values)

    if scope.brandID == nil {
      values.append(TasteDNATraitValue(
        id: "brand:\(record.brandID.rawValue)",
        kind: .brand,
        label: brandNames[record.brandID] ?? String(localized: "Unknown brand"),
        ownerBrandName: nil,
        source: nil
      ))
    }
    if let size = record.sizeMillilitres, record.sizeSource != .brandDefault {
      values.append(value(id: "size:\(size)", kind: .size, label: String(localized: "\(size) ml"), source: record.sizeSource))
    }
    if let temperature = record.temperature {
      values.append(value(id: "temperature:\(temperature.rawValue)", kind: .temperature, label: temperatureLabel(temperature), source: .explicit))
    }
    if let price = record.price, record.priceSource != .brandDefault {
      values.append(bucketValue(priceBucket(price), kind: .price, source: record.priceSource))
    }
    if let caffeine = record.caffeineMilligrams, record.caffeineSource != .brandDefault {
      values.append(bucketValue(caffeineBucket(caffeine), kind: .caffeine, source: record.caffeineSource))
    }
    if let sugar = record.sugarGrams, record.sugarSource != .brandDefault {
      values.append(bucketValue(sugarBucket(sugar), kind: .sugar, source: record.sugarSource))
    }
    if let taurine = record.taurineMilligrams, record.taurineSource != .brandDefault {
      values.append(bucketValue(taurineBucket(taurine), kind: .taurine, source: record.taurineSource))
    }

    // One record contributes at most once to a repeated context value while visible spelling stays
    // verbatim. Sorting makes the projection deterministic even when Set iteration changes.
    for mood in Set(record.moodNames).filter({ !$0.isEmpty }).sorted() {
      values.append(value(id: "mood:\(mood)", kind: .mood, label: mood))
    }
    for occasion in Set(record.occasionNames).filter({ !$0.isEmpty }).sorted() {
      values.append(value(id: "occasion:\(occasion)", kind: .occasion, label: occasion))
    }
    return values.sorted { $0.id < $1.id }
  }

  private static func appendTags(
    _ tags: [TasteDNATagValue],
    kind: TasteDNATraitKind,
    scope: BrandScope,
    brandNames: [BrandID: String],
    to values: inout [TasteDNATraitValue]
  ) {
    for tag in Dictionary(grouping: tags, by: \.syncID).values.compactMap(\.first) {
      values.append(TasteDNATraitValue(
        id: "\(kind.rawValue):\(tag.brandID?.rawValue ?? "global"):\(tag.syncID.uuidString.lowercased())",
        kind: kind,
        label: tag.name,
        ownerBrandName: scope.brandID == nil
          ? tag.brandID.map { brandNames[$0] ?? String(localized: "Unknown brand") }
          : nil,
        source: nil
      ))
    }
  }

  private static func value(
    id: String,
    kind: TasteDNATraitKind,
    label: String,
    source: TasteDNAValueSource? = nil
  ) -> TasteDNATraitValue {
    TasteDNATraitValue(id: id, kind: kind, label: label, ownerBrandName: nil, source: source)
  }

  private static func bucketValue(
    _ bucket: (id: String, label: String),
    kind: TasteDNATraitKind,
    source: TasteDNAValueSource?
  ) -> TasteDNATraitValue {
    value(id: "\(kind.rawValue):\(bucket.id)", kind: kind, label: bucket.label, source: source)
  }

  private static func temperatureLabel(_ temperature: DrinkTemperature) -> String {
    switch temperature {
    case .cold: String(localized: "Cold")
    case .roomTemperature: String(localized: "Room Temp")
    case .iced: String(localized: "Iced")
    }
  }

  private static func priceBucket(_ value: Double) -> (String, String) {
    switch value {
    case ..<1.5: ("under-1.50", String(localized: "Under £1.50"))
    case ..<2.5: ("1.50-2.49", String(localized: "£1.50–£2.49"))
    default: ("2.50-plus", String(localized: "£2.50 or more"))
    }
  }

  private static func caffeineBucket(_ value: Int) -> (String, String) {
    switch value {
    case ..<100: ("under-100", String(localized: "Under 100 mg caffeine"))
    case ..<200: ("100-199", String(localized: "100–199 mg caffeine"))
    default: ("200-plus", String(localized: "200 mg caffeine or more"))
    }
  }

  private static func sugarBucket(_ value: Int) -> (String, String) {
    switch value {
    case 0: ("zero", String(localized: "0 g sugar"))
    case 1..<20: ("1-19", String(localized: "1–19 g sugar"))
    case 20..<40: ("20-39", String(localized: "20–39 g sugar"))
    default: ("40-plus", String(localized: "40 g sugar or more"))
    }
  }

  private static func taurineBucket(_ value: Int) -> (String, String) {
    switch value {
    case 0: ("zero", String(localized: "0 mg taurine"))
    case 1..<1_000: ("1-999", String(localized: "1–999 mg taurine"))
    case 1_000..<2_000: ("1000-1999", String(localized: "1,000–1,999 mg taurine"))
    default: ("2000-plus", String(localized: "2,000 mg taurine or more"))
    }
  }
}

nonisolated enum TasteDNASectionKind: String, CaseIterable, Hashable, Sendable {
  case flavours
  case brands
  case serving
  case context

  var title: String {
    switch self {
    case .flavours: String(localized: "Flavours")
    case .brands: String(localized: "Brands")
    case .serving: String(localized: "Serving preferences")
    case .context: String(localized: "Context")
    }
  }
}

nonisolated struct TasteDNAProvenanceCount: Hashable, Sendable {
  let source: TasteDNAValueSource
  let count: Int
}

nonisolated struct TasteDNASignal: Identifiable, Hashable, Sendable {
  let id: String
  let kind: TasteDNATraitKind
  let label: String
  let ownerBrandName: String?
  let sampleCount: Int
  let averageRating: Double
  let baselineRating: Double
  let difference: Double
  let favouriteCount: Int
  let buyAgainYesCount: Int
  let buyAgainAnsweredCount: Int
  let provenance: [TasteDNAProvenanceCount]

  var isPositive: Bool { difference > 0 }

  var favouriteRate: Double {
    Double(favouriteCount) / Double(max(sampleCount, 1))
  }

  var buyAgainRate: Double? {
    guard buyAgainAnsweredCount > 0 else { return nil }
    return Double(buyAgainYesCount) / Double(buyAgainAnsweredCount)
  }
}

nonisolated struct TasteDNADimensionSummary: Identifiable, Hashable, Sendable {
  let id: String
  let label: String
  let average: Double
  let sampleCount: Int
}

nonisolated struct TasteDNARatingBucket: Identifiable, Hashable, Sendable {
  let rating: Double
  let count: Int
  var id: Double { rating }
}

nonisolated struct TasteDNAProfile: Hashable, Sendable {
  static let minimumEligibleRatings = 10
  static let minimumTraitSample = 3
  static let minimumEffect = 0.25
  static let tieTolerance = 0.000_1

  let eligibleRatingCount: Int
  let averageRating: Double?
  let ratingDistribution: [TasteDNARatingBucket]
  let signals: [TasteDNASignal]
  let dimensions: [TasteDNADimensionSummary]

  var isEligible: Bool { eligibleRatingCount >= Self.minimumEligibleRatings }

  static let empty = TasteDNAProfile(
    eligibleRatingCount: 0,
    averageRating: nil,
    ratingDistribution: [],
    signals: [],
    dimensions: []
  )

  func signals(in section: TasteDNASectionKind) -> [TasteDNASignal] {
    signals.filter { $0.kind.section == section }
  }
}

// The calculator is deterministic and Sendable, and contains no model, persistence, network or
// analytics dependency. Every claimed association carries its sample and scoped baseline.
nonisolated enum TasteDNACalculator {
  private struct Candidate {
    let id: String
    let kind: TasteDNATraitKind
    let label: String
    let ownerBrandName: String?
    var records: [TasteDNARecord]
    var sources: [TasteDNAValueSource]
  }

  static func calculate(
    records source: [TasteDNARecord],
    scope: BrandScope,
    brandNames: [BrandID: String]
  ) -> TasteDNAProfile {
    // Main Rating is the sole primary score; missing dates remain eligible because this first
    // release has no time-based section and treats those records as timeless history.
    let records = source.filter { $0.status == .drank && $0.rating > 0 }
    guard !records.isEmpty else { return .empty }

    let average = records.map(\.rating).reduce(0, +) / Double(records.count)
    let distribution = stride(from: 0.5, through: 5.0, by: 0.5).map { value in
      TasteDNARatingBucket(
        rating: value,
        count: records.filter { abs($0.rating - value) < Self.ratingTolerance }.count
      )
    }
    let dimensions = makeDimensions(records)

    guard records.count >= TasteDNAProfile.minimumEligibleRatings else {
      return TasteDNAProfile(
        eligibleRatingCount: records.count,
        averageRating: average,
        ratingDistribution: distribution,
        signals: [],
        dimensions: dimensions
      )
    }

    var candidates: [String: Candidate] = [:]
    for record in records {
      for trait in TasteDNATraitProjector.values(
        for: record,
        scope: scope,
        brandNames: brandNames
      ) {
        add(
          id: trait.id,
          kind: trait.kind,
          label: trait.label,
          ownerBrandName: trait.ownerBrandName,
          record: record,
          source: trait.source,
          to: &candidates
        )
      }
    }

    let signals = candidates.values.compactMap { candidate -> TasteDNASignal? in
      guard candidate.records.count >= TasteDNAProfile.minimumTraitSample else { return nil }
      let traitAverage = candidate.records.map(\.rating).reduce(0, +) / Double(candidate.records.count)
      let difference = traitAverage - average
      guard abs(difference) + TasteDNAProfile.tieTolerance >= TasteDNAProfile.minimumEffect else {
        return nil
      }
      let sourceCounts = Dictionary(grouping: candidate.sources, by: { $0 })
        .map { TasteDNAProvenanceCount(source: $0.key, count: $0.value.count) }
        .sorted { $0.source.rawValue < $1.source.rawValue }
      return TasteDNASignal(
        id: candidate.id,
        kind: candidate.kind,
        label: candidate.label,
        ownerBrandName: candidate.ownerBrandName,
        sampleCount: candidate.records.count,
        averageRating: traitAverage,
        baselineRating: average,
        difference: difference,
        favouriteCount: candidate.records.filter(\.isFavourite).count,
        buyAgainYesCount: candidate.records.filter { $0.buyAgain == .yes }.count,
        buyAgainAnsweredCount: candidate.records.filter { $0.buyAgain != nil }.count,
        provenance: sourceCounts
      )
    }
    .sorted(by: signalPrecedes)

    return TasteDNAProfile(
      eligibleRatingCount: records.count,
      averageRating: average,
      ratingDistribution: distribution,
      signals: signals,
      dimensions: dimensions
    )
  }

  private static let ratingTolerance = 0.000_1

  private static func add(
    id: String,
    kind: TasteDNATraitKind,
    label: String,
    ownerBrandName: String? = nil,
    record: TasteDNARecord,
    source: TasteDNAValueSource? = nil,
    to candidates: inout [String: Candidate]
  ) {
    if candidates[id] == nil {
      candidates[id] = Candidate(id: id, kind: kind, label: label, ownerBrandName: ownerBrandName, records: [], sources: [])
    }
    candidates[id]?.records.append(record)
    if let source { candidates[id]?.sources.append(source) }
  }

  private static func makeDimensions(_ records: [TasteDNARecord]) -> [TasteDNADimensionSummary] {
    let definitions: [(String, String, KeyPath<TasteDNARecord, Double?>)] = [
      ("taste", String(localized: "Taste"), \.tasteRating),
      ("design", String(localized: "Can Design"), \.canDesignRating),
      ("chaos", String(localized: "Chaos"), \.chaosRating),
      ("attachment", String(localized: "Emotional Attachment"), \.emotionalAttachmentRating)
    ]
    return definitions.compactMap { id, label, keyPath in
      let values = records.compactMap { $0[keyPath: keyPath] }
      guard !values.isEmpty else { return nil }
      return TasteDNADimensionSummary(
        id: id,
        label: label,
        average: values.reduce(0, +) / Double(values.count),
        sampleCount: values.count
      )
    }
  }

  private static func signalPrecedes(_ lhs: TasteDNASignal, _ rhs: TasteDNASignal) -> Bool {
    let effectDifference = abs(lhs.difference) - abs(rhs.difference)
    if abs(effectDifference) > TasteDNAProfile.tieTolerance { return effectDifference > 0 }
    if lhs.sampleCount != rhs.sampleCount { return lhs.sampleCount > rhs.sampleCount }
    let labelOrder = lhs.label.localizedStandardCompare(rhs.label)
    if labelOrder != .orderedSame { return labelOrder == .orderedAscending }
    return lhs.id < rhs.id
  }

}
