import Foundation
import SwiftData

// Calibration consumes only immutable values already captured for Stats. Store-local identity is
// retained solely so a visible bucket can reopen the exact contributing record, even after a
// legacy import produced duplicate durable UUIDs.
nonisolated struct RatingCalibrationRecord: Hashable, Sendable {
  let persistentModelID: PersistentIdentifier
  let stableID: UUID
  let brandID: BrandID
  let eventDate: Date?
  let status: CanStatus
  let rating: Double
  let isFavourite: Bool
  let buyAgain: BuyAgain?
}

nonisolated struct RatingCalibrationBucket: Identifiable, Hashable, Sendable {
  let rating: Double
  let count: Int
  let proportion: Double
  let recordIDs: [PersistentIdentifier]
  var id: Double { rating }
}

nonisolated struct RatingCalibrationSummary: Hashable, Sendable {
  let mean: Double
  let median: Double
  let modes: [Double]
  let minimum: Double
  let maximum: Double
  let lowerQuartile: Double
  let upperQuartile: Double
  let interquartileRange: Double
  let standardDeviation: Double
  let integerCount: Int
  let halfStarCount: Int
  let otherPrecisionCount: Int
  let atOrBelowThreeProportion: Double
  let atOrBelowFourProportion: Double
  let atOrBelowFiveProportion: Double

  var concentration: RatingCalibrationConcentration {
    if interquartileRange <= RatingCalibrationProfile.concentratedIQRMaximum {
      return .concentrated
    }
    if interquartileRange >= RatingCalibrationProfile.broadIQRMinimum { return .broad }
    return .mixed
  }
}

nonisolated enum RatingCalibrationConcentration: String, Hashable, Sendable {
  case concentrated
  case mixed
  case broad
}

nonisolated enum RatingCalibrationIntentKind: String, CaseIterable, Hashable, Sendable {
  case buyAgainYes
  case buyAgainNo
  case buyAgainUnsure
  case favourite
  case notFavourite

  var title: String {
    switch self {
    case .buyAgainYes: String(localized: "Buy Again: Yes")
    case .buyAgainNo: String(localized: "Buy Again: No")
    case .buyAgainUnsure: String(localized: "Buy Again: Unsure")
    case .favourite: String(localized: "Favourite")
    case .notFavourite: String(localized: "Not Favourite")
    }
  }
}

nonisolated struct RatingCalibrationIntentGroup: Identifiable, Hashable, Sendable {
  let kind: RatingCalibrationIntentKind
  let sampleCount: Int
  let averageRating: Double?
  let medianRating: Double?
  let recordIDs: [PersistentIdentifier]
  var id: RatingCalibrationIntentKind { kind }
  var isAvailable: Bool { sampleCount >= RatingCalibrationProfile.minimumSubgroupCount }
}

nonisolated enum RatingCalibrationShiftDirection: String, Hashable, Sendable {
  case lower
  case stable
  case higher
}

nonisolated struct RatingCalibrationTimeShift: Hashable, Sendable {
  let cohortSize: Int
  let earlyAverage: Double
  let recentAverage: Double
  let difference: Double
  let direction: RatingCalibrationShiftDirection
  let earlyRecordIDs: [PersistentIdentifier]
  let recentRecordIDs: [PersistentIdentifier]
  let comparableBrandCount: Int
  let mixAdjustedDifference: Double?
}

nonisolated struct RatingCalibrationProfile: Hashable, Sendable {
  static let minimumRatedCount = 10
  static let minimumSubgroupCount = 5
  static let minimumCohortCount = 5
  static let shiftedMeanDifference = 0.5
  static let concentratedIQRMaximum = 0.5
  static let broadIQRMinimum = 1.5

  let drankCount: Int
  let ratedCount: Int
  let unratedCount: Int
  let ratedCoverage: Double
  let buckets: [RatingCalibrationBucket]
  let summary: RatingCalibrationSummary?
  let intentGroups: [RatingCalibrationIntentGroup]
  let timeShift: RatingCalibrationTimeShift?

  var isEligible: Bool { ratedCount >= Self.minimumRatedCount }

  var typicalRangeDescription: String? {
    guard isEligible, let summary else { return nil }
    let lower = summary.lowerQuartile.formatted(.number.precision(.fractionLength(1)))
    let upper = summary.upperQuartile.formatted(.number.precision(.fractionLength(1)))
    return String(localized: "Most of your ratings fall between \(lower) and \(upper) stars (the middle 50%, n = \(ratedCount)).")
  }

  static let empty = RatingCalibrationProfile(
    drankCount: 0,
    ratedCount: 0,
    unratedCount: 0,
    ratedCoverage: 0,
    buckets: RatingCalibrationCalculator.bucketValues.map {
      RatingCalibrationBucket(rating: $0, count: 0, proportion: 0, recordIDs: [])
    },
    summary: nil,
    intentGroups: [],
    timeShift: nil
  )
}

// The calculator shares the canonical Stats half-star values and performs no persistence, network,
// model inference or comparison with other people. Every interpretation threshold is fixed above.
nonisolated enum RatingCalibrationCalculator {
  static let bucketValues = Array(stride(from: 0.5, through: 5.0, by: 0.5))
  private static let tolerance = 0.000_1

  static func calculate(records source: [RatingCalibrationRecord]) -> RatingCalibrationProfile {
    let drank = source.filter { $0.status == .drank }
    let rated = drank.filter { $0.rating > 0 }
    let buckets = bucketValues.map { value in
      let matching = rated.filter { abs($0.rating - value) < tolerance }
      return RatingCalibrationBucket(
        rating: value,
        count: matching.count,
        proportion: Double(matching.count) / Double(max(rated.count, 1)),
        recordIDs: sortedIDs(matching)
      )
    }
    let summary = rated.isEmpty ? nil : makeSummary(rated.map(\.rating))
    return RatingCalibrationProfile(
      drankCount: drank.count,
      ratedCount: rated.count,
      unratedCount: drank.count - rated.count,
      ratedCoverage: Double(rated.count) / Double(max(drank.count, 1)),
      buckets: buckets,
      summary: summary,
      intentGroups: makeIntentGroups(rated),
      timeShift: makeTimeShift(rated)
    )
  }

  private static func makeSummary(_ values: [Double]) -> RatingCalibrationSummary {
    let sorted = values.sorted()
    let average = mean(sorted)
    let counts = Dictionary(grouping: sorted, by: { $0 }).mapValues(\.count)
    let maximumCount = counts.values.max() ?? 0
    let modes = counts.filter { $0.value == maximumCount }.map(\.key).sorted()
    let lowerHalf = Array(sorted.prefix(sorted.count / 2))
    let upperHalf = Array(sorted.suffix(sorted.count / 2))
    let lowerQuartile = median(lowerHalf.isEmpty ? sorted : lowerHalf)
    let upperQuartile = median(upperHalf.isEmpty ? sorted : upperHalf)
    let variance = sorted.reduce(0) { $0 + pow($1 - average, 2) } / Double(sorted.count)
    let integerCount = sorted.count { abs($0.rounded() - $0) < tolerance }
    let halfStarCount = sorted.count {
      abs(($0 * 2).rounded() - ($0 * 2)) < tolerance
        && abs($0.rounded() - $0) >= tolerance
    }
    return RatingCalibrationSummary(
      mean: average,
      median: median(sorted),
      modes: modes,
      minimum: sorted.first ?? 0,
      maximum: sorted.last ?? 0,
      lowerQuartile: lowerQuartile,
      upperQuartile: upperQuartile,
      interquartileRange: upperQuartile - lowerQuartile,
      standardDeviation: sqrt(variance),
      integerCount: integerCount,
      halfStarCount: halfStarCount,
      otherPrecisionCount: sorted.count - integerCount - halfStarCount,
      atOrBelowThreeProportion: proportion(atOrBelow: 3, in: sorted),
      atOrBelowFourProportion: proportion(atOrBelow: 4, in: sorted),
      atOrBelowFiveProportion: proportion(atOrBelow: 5, in: sorted)
    )
  }

  private static func makeIntentGroups(
    _ records: [RatingCalibrationRecord]
  ) -> [RatingCalibrationIntentGroup] {
    RatingCalibrationIntentKind.allCases.map { kind in
      let matching = records.filter { record in
        switch kind {
        case .buyAgainYes: record.buyAgain == .yes
        case .buyAgainNo: record.buyAgain == .no
        case .buyAgainUnsure: record.buyAgain == .unsure
        case .favourite: record.isFavourite
        case .notFavourite: !record.isFavourite
        }
      }
      return RatingCalibrationIntentGroup(
        kind: kind,
        sampleCount: matching.count,
        averageRating: matching.count >= RatingCalibrationProfile.minimumSubgroupCount
          ? mean(matching.map(\.rating)) : nil,
        medianRating: matching.count >= RatingCalibrationProfile.minimumSubgroupCount
          ? median(matching.map(\.rating).sorted()) : nil,
        recordIDs: sortedIDs(matching)
      )
    }
  }

  private static func makeTimeShift(
    _ records: [RatingCalibrationRecord]
  ) -> RatingCalibrationTimeShift? {
    let dated = records.filter { $0.eventDate != nil }.sorted(by: recordPrecedes)
    let cohortSize = dated.count / 2
    guard cohortSize >= RatingCalibrationProfile.minimumCohortCount else { return nil }
    let early = Array(dated.prefix(cohortSize))
    let recent = Array(dated.suffix(cohortSize))
    let earlyAverage = mean(early.map(\.rating))
    let recentAverage = mean(recent.map(\.rating))
    let difference = recentAverage - earlyAverage
    let direction: RatingCalibrationShiftDirection = if
      difference >= RatingCalibrationProfile.shiftedMeanDifference {
      .higher
    } else if difference <= -RatingCalibrationProfile.shiftedMeanDifference {
      .lower
    } else {
      .stable
    }

    // Equal weighting across brands represented at least twice in each cohort gives a practical
    // check against a changed brand mix without claiming causal adjustment.
    let earlyByBrand = Dictionary(grouping: early, by: \.brandID)
    let recentByBrand = Dictionary(grouping: recent, by: \.brandID)
    let comparableBrands = Set(earlyByBrand.keys).intersection(recentByBrand.keys).filter {
      (earlyByBrand[$0]?.count ?? 0) >= 2 && (recentByBrand[$0]?.count ?? 0) >= 2
    }.sorted { $0.rawValue < $1.rawValue }
    // Stable brand ordering avoids tiny floating-point changes between launches when more than
    // two comparable brands contribute to the equal-weighted diagnostic.
    let adjusted = comparableBrands.isEmpty ? nil : mean(comparableBrands.map { brandID in
      mean((recentByBrand[brandID] ?? []).map(\.rating))
        - mean((earlyByBrand[brandID] ?? []).map(\.rating))
    })
    return RatingCalibrationTimeShift(
      cohortSize: cohortSize,
      earlyAverage: earlyAverage,
      recentAverage: recentAverage,
      difference: difference,
      direction: direction,
      earlyRecordIDs: sortedIDs(early),
      recentRecordIDs: sortedIDs(recent),
      comparableBrandCount: comparableBrands.count,
      mixAdjustedDifference: adjusted
    )
  }

  private static func mean(_ values: [Double]) -> Double {
    values.reduce(0, +) / Double(max(values.count, 1))
  }

  private static func median(_ sorted: [Double]) -> Double {
    guard !sorted.isEmpty else { return 0 }
    let middle = sorted.count / 2
    return sorted.count.isMultiple(of: 2)
      ? (sorted[middle - 1] + sorted[middle]) / 2
      : sorted[middle]
  }

  private static func proportion(atOrBelow threshold: Double, in values: [Double]) -> Double {
    Double(values.count { $0 <= threshold }) / Double(max(values.count, 1))
  }

  private static func sortedIDs(
    _ records: [RatingCalibrationRecord]
  ) -> [PersistentIdentifier] {
    records.sorted(by: recordPrecedes).map(\.persistentModelID)
  }

  private static func recordPrecedes(
    _ lhs: RatingCalibrationRecord,
    _ rhs: RatingCalibrationRecord
  ) -> Bool {
    if lhs.eventDate != rhs.eventDate {
      return (lhs.eventDate ?? .distantPast) < (rhs.eventDate ?? .distantPast)
    }
    if lhs.stableID != rhs.stableID { return lhs.stableID.uuidString < rhs.stableID.uuidString }
    return String(describing: lhs.persistentModelID) < String(describing: rhs.persistentModelID)
  }
}
