import Foundation

// Prediction inputs are immutable values so the complete index can be built away from SwiftData's
// main-actor models without retaining live records or exposing private history to another process.
nonisolated struct RatingPredictionRecord: Hashable, Sendable {
  let id: UUID
  let brandID: BrandID
  let displayName: String
  let rating: Double
  let features: Set<RatingPredictionFeature>
}

nonisolated struct RatingPredictionCandidate: Hashable, Sendable {
  let id: String
  let brandID: BrandID
  let displayName: String
  let features: Set<RatingPredictionFeature>
}

// Feature values are stable IDs or coarse factual bands. Free text such as names, notes and
// stories is deliberately impossible to place in the model.
nonisolated enum RatingPredictionFeature: Hashable, Sendable, Comparable {
  case brand(String)
  case flavour(UUID)
  case edition(UUID)
  case special(UUID)
  case size(String)
  case caffeine(String)
  case taurine(String)
  case sugar(String)
  case temperature(String)

  static func < (lhs: Self, rhs: Self) -> Bool { lhs.stableID < rhs.stableID }

  var stableID: String {
    switch self {
    case .brand(let value): "brand:\(value)"
    case .flavour(let value): "flavour:\(value.uuidString.lowercased())"
    case .edition(let value): "edition:\(value.uuidString.lowercased())"
    case .special(let value): "special:\(value.uuidString.lowercased())"
    case .size(let value): "size:\(value)"
    case .caffeine(let value): "caffeine:\(value)"
    case .taurine(let value): "taurine:\(value)"
    case .sugar(let value): "sugar:\(value)"
    case .temperature(let value): "temperature:\(value)"
    }
  }

  fileprivate var weight: Double {
    switch self {
    case .brand: 3
    case .flavour, .edition: 2
    case .special: 1.5
    case .size: 1
    case .caffeine, .taurine, .sugar, .temperature: 0.75
    }
  }

  fileprivate var explanationLabel: String {
    switch self {
    case .brand: "same brand"
    case .flavour: "matching flavour"
    case .edition: "matching edition"
    case .special: "matching special tag"
    case .size: "similar size"
    case .caffeine: "similar caffeine"
    case .taurine: "similar taurine"
    case .sugar: "similar sugar"
    case .temperature: "same serving temperature"
    }
  }

  fileprivate var isBrand: Bool {
    if case .brand = self { return true }
    return false
  }
}

nonisolated struct RatingPrediction: Equatable, Sendable {
  enum Confidence: String, Sendable { case low = "Low", medium = "Medium", high = "High" }

  struct Contributor: Equatable, Sendable, Identifiable {
    let id: UUID
    let brandID: BrandID
    let displayName: String
    let rating: Double
  }

  static let modelIdentity = "personal-rating-prediction-v1"
  let modelIdentity: String
  let rating: Double
  let lowerBound: Double
  let upperBound: Double
  let confidence: Confidence
  let reasons: [String]
  let contributors: [Contributor]
  let eligibleHistoryCount: Int
  let baselineRating: Double
  let dataGeneration: String
}

nonisolated enum RatingPredictionOutcome: Equatable, Sendable {
  case prediction(RatingPrediction)
  case unavailable(String)
}

// The index performs one bounded feature projection for a source generation. Calls then score at
// most eight neighbours and never inspect user text, photos, voice notes or network resources.
nonisolated struct RatingPredictionIndex: Sendable {
  static let minimumHistoryCount = 15
  static let minimumNeighbourCount = 3
  static let maximumNeighbourCount = 8

  private struct Neighbour: Sendable {
    let record: RatingPredictionRecord
    let similarity: Double
    let shared: Set<RatingPredictionFeature>
  }

  private let records: [RatingPredictionRecord]
  private let recordWeights: [Double]
  private let maximumIdentityCount: Int
  private let generation: String

  init(records: [RatingPredictionRecord]) {
    // A stable order makes ties, validation and the generation identity reproducible after relaunch.
    self.records = records
      .filter { $0.rating > 0 && $0.rating <= 5 }
      .sorted { $0.id.uuidString < $1.id.uuidString }
    // The same immutable records are scored in every validation fold. Project their weights once.
    recordWeights = self.records.map { $0.features.reduce(0) { $0 + $1.weight } }
    maximumIdentityCount = Dictionary(grouping: self.records, by: \.id)
      .values.map(\.count).max() ?? 0
    generation = Self.fingerprint(records: self.records)
  }

  func prediction(for candidate: RatingPredictionCandidate) async throws -> RatingPredictionOutcome {
    try Task.checkCancellation()
    guard records.count >= Self.minimumHistoryCount else {
      return .unavailable("Not enough rated history")
    }
    guard candidate.features.filter({ !$0.isBrand }).count >= 2 else {
      return .unavailable("Not enough explicit drink details")
    }

    var neighbourCache: [Set<RatingPredictionFeature>: [Neighbour]] = [:]
    let neighbours = try nearest(to: candidate, cache: &neighbourCache)
    guard neighbours.count >= Self.minimumNeighbourCount else {
      return .unavailable("Not enough matching history")
    }
    try Task.checkCancellation()

    let baseline = records.map(\.rating).reduce(0, +) / Double(records.count)
    guard try validationBeatsBaseline(neighbourCache: &neighbourCache) else {
      return .unavailable("Your matching history is not reliable enough yet")
    }

    let weightTotal = neighbours.map(\.similarity).reduce(0, +)
    let raw = neighbours.reduce(0) { $0 + ($1.record.rating * $1.similarity) } / weightTotal
    let rounded = Self.halfStar(raw)
    let spread = sqrt(neighbours.reduce(0) {
      $0 + pow($1.record.rating - raw, 2) * $1.similarity
    } / weightTotal)
    let averageSimilarity = weightTotal / Double(neighbours.count)
    let confidence: RatingPrediction.Confidence = switch (averageSimilarity, spread) {
    case (0.62..., ...0.65): .high
    case (0.42..., ...1.0): .medium
    default: .low
    }
    let reasonFeatures = neighbours
      .flatMap(\.shared)
      .filter { !$0.isBrand }
      .reduce(into: [RatingPredictionFeature: Int]()) { $0[$1, default: 0] += 1 }
      .sorted { lhs, rhs in
        lhs.value == rhs.value ? lhs.key < rhs.key : lhs.value > rhs.value
      }
      .prefix(3)
      .map { $0.key.explanationLabel }

    return .prediction(RatingPrediction(
      modelIdentity: RatingPrediction.modelIdentity,
      rating: rounded,
      lowerBound: Self.halfStar(max(0.5, raw - max(0.5, spread))),
      upperBound: Self.halfStar(min(5, raw + max(0.5, spread))),
      confidence: confidence,
      reasons: reasonFeatures,
      contributors: neighbours.prefix(5).map {
        .init(
          id: $0.record.id,
          brandID: $0.record.brandID,
          displayName: $0.record.displayName,
          rating: $0.record.rating
        )
      },
      eligibleHistoryCount: records.count,
      baselineRating: Self.halfStar(baseline),
      dataGeneration: generation
    ))
  }

  private func nearest(
    to candidate: RatingPredictionCandidate,
    excludingID: UUID? = nil,
    cache: inout [Set<RatingPredictionFeature>: [Neighbour]]
  ) throws -> [Neighbour] {
    // Validation often holds out different records with identical feature profiles. Keep enough
    // extra neighbours to remove every row with the held-out UUID without rescoring the history.
    // Heavily duplicated identities use the ordinary bounded scan instead of growing the pool.
    guard maximumIdentityCount <= Self.maximumNeighbourCount else {
      return try neighbourPool(
        to: candidate,
        excludingID: excludingID,
        limit: Self.maximumNeighbourCount
      )
    }
    let pool: [Neighbour]
    if let cached = cache[candidate.features] {
      pool = cached
    } else {
      pool = try neighbourPool(
        to: candidate,
        excludingID: nil,
        limit: Self.maximumNeighbourCount + maximumIdentityCount
      )
      cache[candidate.features] = pool
    }
    return Array(pool.lazy.filter { $0.record.id != excludingID }
      .prefix(Self.maximumNeighbourCount))
  }

  private func neighbourPool(
    to candidate: RatingPredictionCandidate,
    excludingID: UUID?,
    limit: Int
  ) throws -> [Neighbour] {
    let candidateWeight = candidate.features.reduce(0) { $0 + $1.weight }
    var neighbours: [Neighbour] = []
    neighbours.reserveCapacity(limit)
    for (index, record) in records.enumerated() {
      if index.isMultiple(of: 256) { try Task.checkCancellation() }
      guard record.id != excludingID else { continue }
      var numerator = 0.0
      var sharesTasteFeature = false
      for feature in candidate.features where record.features.contains(feature) {
        numerator += feature.weight
        if !feature.isBrand { sharesTasteFeature = true }
      }
      // Brand alone is identity, not evidence of similar taste. Only retained neighbours need
      // their shared-feature Set materialized for explanations.
      guard sharesTasteFeature else { continue }
      // Inclusion-exclusion gives the same weighted union without allocating another Set for
      // every record in every validation fold. All feature weights are exact quarter units.
      let denominator = candidateWeight + recordWeights[index] - numerator
      let similarity = denominator == 0 ? 0 : numerator / denominator
      guard similarity >= 0.25 else { continue }

      // Keep only the requested bounded pool. The source already has stable UUID ordering (and
      // leave-one-out filtering preserves it), so equal score/rating ties keep the earlier UUID.
      let insertion = neighbours.firstIndex {
        similarity > $0.similarity
          || (similarity == $0.similarity && record.rating > $0.record.rating)
      } ?? neighbours.count
      guard insertion < limit else { continue }
      neighbours.insert(
        Neighbour(
          record: record,
          similarity: similarity,
          shared: candidate.features.intersection(record.features)
        ),
        at: insertion
      )
      if neighbours.count > limit { neighbours.removeLast() }
    }
    return neighbours
  }

  private func validationBeatsBaseline(
    neighbourCache: inout [Set<RatingPredictionFeature>: [Neighbour]]
  ) throws -> Bool {
    var predictedErrors: [Double] = []
    var baselineErrors: [Double] = []
    for record in records.prefix(60) {
      try Task.checkCancellation()
      let training = records.filter { $0.id != record.id }
      guard training.count >= Self.minimumHistoryCount - 1 else { continue }
      let candidate = RatingPredictionCandidate(
        id: record.id.uuidString,
        brandID: record.brandID,
        displayName: record.displayName,
        features: record.features
      )
      let neighbours = try nearest(
        to: candidate,
        excludingID: record.id,
        cache: &neighbourCache
      )
      guard neighbours.count >= Self.minimumNeighbourCount else { continue }
      let total = neighbours.map(\.similarity).reduce(0, +)
      let predicted = neighbours.reduce(0) { $0 + $1.record.rating * $1.similarity } / total
      let baseline = training.map(\.rating).reduce(0, +) / Double(training.count)
      predictedErrors.append(abs(predicted - record.rating))
      baselineErrors.append(abs(baseline - record.rating))
    }
    guard predictedErrors.count >= 8 else { return false }
    return predictedErrors.reduce(0, +) / Double(predictedErrors.count)
      <= baselineErrors.reduce(0, +) / Double(baselineErrors.count)
  }

  private static func halfStar(_ value: Double) -> Double {
    min(5, max(0.5, (value * 2).rounded() / 2))
  }

  private static func fingerprint(records: [RatingPredictionRecord]) -> String {
    // FNV-1a is intentionally simple and stable; this token identifies cache input, not security.
    var hash: UInt64 = 14_695_981_039_346_656_037
    let source = records.map { record in
      "\(record.id.uuidString)|\(record.rating)|\(record.features.sorted().map(\.stableID).joined(separator: ","))"
    }.joined(separator: ";")
    for byte in source.utf8 {
      hash ^= UInt64(byte)
      hash &*= 1_099_511_628_211
    }
    return String(hash, radix: 16)
  }
}

@MainActor
extension RatingPredictionRecord {
  init?(can: Can) {
    guard can.status == .drank, can.rating > 0, can.rating <= 5 else { return nil }
    self.init(
      id: can.backupID,
      brandID: can.resolvedBrandID,
      displayName: can.name,
      rating: can.rating,
      features: RatingPredictionFeatures.features(for: can)
    )
  }
}

@MainActor
enum RatingPredictionFeatures {
  static func candidate(for can: Can) -> RatingPredictionCandidate? {
    guard can.rating <= 0, can.status != .drank else { return nil }
    return .init(
      id: can.backupID.uuidString,
      brandID: can.resolvedBrandID,
      displayName: can.name,
      features: features(for: can)
    )
  }

  static func features(for can: Can) -> Set<RatingPredictionFeature> {
    var result: Set<RatingPredictionFeature> = [.brand(can.resolvedBrandID.rawValue)]
    result.formUnion(can.flavourTags.map { .flavour($0.syncID) })
    result.formUnion(can.editionTags.map { .edition($0.syncID) })
    result.formUnion(can.specialTags.map { .special($0.syncID) })
    result.insert(.size(sizeBand(can.displaySizeMilliliters)))
    if let value = can.customCaffeineMilligrams { result.insert(.caffeine(nutritionBand(value))) }
    if let value = can.customTaurineMilligrams { result.insert(.taurine(nutritionBand(value))) }
    if let value = can.customSugarGrams { result.insert(.sugar(nutritionBand(value))) }
    if let value = can.temperature { result.insert(.temperature(value.rawValue)) }
    return result
  }

  static func candidate(
    key: DrinkKey,
    definition: DrinkDefinition,
    tags: [Tag]
  ) -> RatingPredictionCandidate {
    var features: Set<RatingPredictionFeature> = [.brand(key.brandID.rawValue)]
    let scopedTags = tags.filter { $0.resolvedBrandID == key.brandID || $0.kind == .special }
    if let flavour = definition.flavour,
       let tag = exactTag(named: flavour, kind: .flavour, in: scopedTags) {
      features.insert(.flavour(tag.syncID))
    }
    if let edition = definition.edition,
       let tag = exactTag(named: edition, kind: .edition, in: scopedTags) {
      features.insert(.edition(tag.syncID))
    }
    if let size = definition.supportedSizesMillilitres.sorted().first {
      features.insert(.size(sizeBand(size)))
    }
    if let nutrition = definition.nutrition.sorted(by: { $0.sizeMillilitres < $1.sizeMillilitres }).first {
      if let value = nutrition.caffeineMilligrams { features.insert(.caffeine(nutritionBand(value))) }
      if let value = nutrition.taurineMilligrams { features.insert(.taurine(nutritionBand(value))) }
      if let value = nutrition.sugarGrams { features.insert(.sugar(nutritionBand(Int(value.rounded())))) }
    }
    return .init(
      id: "\(key.brandID.rawValue):\(key.catalogueDrinkID)",
      brandID: key.brandID,
      displayName: definition.factualName,
      features: features
    )
  }

  private static func exactTag(named name: String, kind: TagKind, in tags: [Tag]) -> Tag? {
    let normalised = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    return tags.first { $0.kind == kind && $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == normalised }
  }

  private static func sizeBand(_ value: Int) -> String {
    switch value { case ...299: "small"; case ...399: "medium"; case ...549: "large"; default: "extra-large" }
  }

  private static func nutritionBand(_ value: Int) -> String {
    String((value / 25) * 25)
  }
}
