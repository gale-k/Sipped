import Foundation
import SwiftData

nonisolated struct TasteEvolutionRecord: Hashable, Sendable {
  let persistentModelID: PersistentIdentifier
  let tasteDNARecord: TasteDNARecord
}

nonisolated enum TasteEvolutionRange: String, CaseIterable, Hashable, Sendable {
  case allHistory
  case oneYear
  case threeYears
  case fiveYears

  var title: String {
    switch self {
    case .allHistory: String(localized: "All history")
    case .oneYear: String(localized: "1 year")
    case .threeYears: String(localized: "3 years")
    case .fiveYears: String(localized: "5 years")
    }
  }
}

nonisolated enum TasteEvolutionGranularity: String, Hashable, Sendable {
  case month
  case quarter
  case year
}

nonisolated struct TasteEvolutionRatingBucket: Identifiable, Hashable, Sendable {
  let rating: Double
  let count: Int
  var id: Double { rating }
}

nonisolated struct TasteEvolutionTraitSummary: Identifiable, Hashable, Sendable {
  let id: String
  let kind: TasteDNATraitKind
  let label: String
  let ownerBrandName: String?
  let count: Int
  let ratedCount: Int
  let averageRating: Double?
  let recordIDs: [PersistentIdentifier]
  let ratedRecordIDs: [PersistentIdentifier]
}

nonisolated struct TasteEvolutionPeriod: Identifiable, Hashable, Sendable {
  let startDate: Date
  let endDate: Date
  let drankCount: Int
  let ratedCount: Int
  let meanRating: Double?
  let medianRating: Double?
  let distribution: [TasteEvolutionRatingBucket]
  let favouriteRate: Double?
  let buyAgainYesRate: Double?
  let buyAgainAnsweredCount: Int
  let traits: [TasteEvolutionTraitSummary]
  let recordIDs: [PersistentIdentifier]
  let ratedRecordIDs: [PersistentIdentifier]
  var id: Date { startDate }
  var isComparable: Bool { ratedCount >= TasteEvolutionProfile.minimumPeriodRatedCount }
}

nonisolated enum TasteEvolutionChangeKind: String, Hashable, Sendable {
  case rating
  case composition
}

nonisolated struct TasteEvolutionChange: Identifiable, Hashable, Sendable {
  let id: String
  let kind: TasteEvolutionChangeKind
  let traitKind: TasteDNATraitKind?
  let label: String
  let ownerBrandName: String?
  let earlierCount: Int
  let recentCount: Int
  let earlierValue: Double
  let recentValue: Double
  let earlierRecordIDs: [PersistentIdentifier]
  let recentRecordIDs: [PersistentIdentifier]
  var difference: Double { recentValue - earlierValue }
}

nonisolated struct TasteEvolutionProfile: Hashable, Sendable {
  static let minimumRatedCount = 20
  static let minimumSpanMonths = 6
  static let minimumPeriodRatedCount = 5
  static let minimumTraitPeriodCount = 3
  static let ratingEffectThreshold = 0.5
  static let compositionEffectThreshold = 0.15

  let range: TasteEvolutionRange
  let ratedCount: Int
  let earliestDate: Date?
  let latestDate: Date?
  let spanMonths: Int
  let granularity: TasteEvolutionGranularity
  let periods: [TasteEvolutionPeriod]
  let changes: [TasteEvolutionChange]
  let equalCountShift: RatingCalibrationTimeShift?

  var isEligible: Bool {
    ratedCount >= Self.minimumRatedCount && spanMonths >= Self.minimumSpanMonths
  }
}

nonisolated struct TasteEvolutionAnalysis: Hashable, Sendable {
  let rangeProfiles: [TasteEvolutionProfile]

  func profile(for range: TasteEvolutionRange) -> TasteEvolutionProfile {
    rangeProfiles.first { $0.range == range } ?? rangeProfiles[0]
  }

  static let empty = TasteEvolutionAnalysis(rangeProfiles: [
    TasteEvolutionProfile(
      range: .allHistory,
      ratedCount: 0,
      earliestDate: nil,
      latestDate: nil,
      spanMonths: 0,
      granularity: .quarter,
      periods: [],
      changes: [],
      equalCountShift: nil
    )
  ])
}

// The calculator receives only immutable Stats projections. It owns no model context, persistence,
// network, analytics or user-comparison path, and every threshold is fixed in the profile above.
nonisolated enum TasteEvolutionCalculator {
  private struct TraitAccumulator {
    let value: TasteDNATraitValue
    var records: [TasteEvolutionRecord]
  }

  static func calculate(
    records source: [TasteEvolutionRecord],
    scope: BrandScope,
    brandNames: [BrandID: String],
    calendar: Calendar,
    referenceDay: Date,
    isCancelled: () -> Bool = { false }
  ) -> TasteEvolutionAnalysis {
    var profiles: [TasteEvolutionProfile] = []
    for range in TasteEvolutionRange.allCases {
      guard !isCancelled() else { return .empty }
      profiles.append(makeProfile(
        range: range,
        records: records(in: range, from: source, calendar: calendar, referenceDay: referenceDay),
        scope: scope,
        brandNames: brandNames,
        calendar: calendar
      ))
    }
    return TasteEvolutionAnalysis(rangeProfiles: profiles)
  }

  private static func records(
    in range: TasteEvolutionRange,
    from source: [TasteEvolutionRecord],
    calendar: Calendar,
    referenceDay: Date
  ) -> [TasteEvolutionRecord] {
    guard range != .allHistory else { return source }
    let years: Int = switch range {
    case .oneYear: 1
    case .threeYears: 3
    case .fiveYears: 5
    case .allHistory: 0
    }
    let end = calendar.startOfDay(for: referenceDay)
    let start = calendar.date(byAdding: .year, value: -years, to: end) ?? .distantPast
    return source.filter { record in
      guard let date = record.tasteDNARecord.eventDate else { return false }
      let localDay = calendar.startOfDay(for: date)
      return localDay >= start && localDay <= end
    }
  }

  private static func makeProfile(
    range: TasteEvolutionRange,
    records source: [TasteEvolutionRecord],
    scope: BrandScope,
    brandNames: [BrandID: String],
    calendar: Calendar
  ) -> TasteEvolutionProfile {
    let datedDrank = source.filter {
      $0.tasteDNARecord.status == .drank && $0.tasteDNARecord.eventDate != nil
    }
    let rated = datedDrank.filter { $0.tasteDNARecord.rating > 0 }.sorted {
      recordPrecedes($0, $1, calendar: calendar)
    }
    let earliest = rated.first?.tasteDNARecord.eventDate.map(calendar.startOfDay(for:))
    let latest = rated.last?.tasteDNARecord.eventDate.map(calendar.startOfDay(for:))
    let spanMonths = monthDistance(from: earliest, to: latest, calendar: calendar)
    let granularity = chooseGranularity(
      ratedCount: rated.count,
      earliest: earliest,
      latest: latest,
      calendar: calendar
    )
    let periods = makePeriods(
      records: datedDrank,
      granularity: granularity,
      scope: scope,
      brandNames: brandNames,
      calendar: calendar
    )
    let comparable = periods.filter(\.isComparable)
    let changes: [TasteEvolutionChange] = if let earlier = comparable.first, let recent = comparable.last,
      earlier.id != recent.id {
      makeChanges(earlier: earlier, recent: recent)
    } else {
      []
    }
    let calibrationRecords = rated.map { record in
      let value = record.tasteDNARecord
      return RatingCalibrationRecord(
        persistentModelID: record.persistentModelID,
        stableID: value.stableID,
        brandID: value.brandID,
        eventDate: value.eventDate,
        status: value.status,
        rating: value.rating,
        isFavourite: value.isFavourite,
        buyAgain: value.buyAgain
      )
    }
    return TasteEvolutionProfile(
      range: range,
      ratedCount: rated.count,
      earliestDate: earliest,
      latestDate: latest,
      spanMonths: spanMonths,
      granularity: granularity,
      periods: periods,
      changes: changes,
      equalCountShift: RatingCalibrationCalculator.calculate(records: calibrationRecords).timeShift
    )
  }

  private static func makePeriods(
    records: [TasteEvolutionRecord],
    granularity: TasteEvolutionGranularity,
    scope: BrandScope,
    brandNames: [BrandID: String],
    calendar: Calendar
  ) -> [TasteEvolutionPeriod] {
    guard let firstDate = records.compactMap({ $0.tasteDNARecord.eventDate }).min(),
      let lastDate = records.compactMap({ $0.tasteDNARecord.eventDate }).max()
    else { return [] }
    let firstStart = periodStart(for: firstDate, granularity: granularity, calendar: calendar)
    let lastStart = periodStart(for: lastDate, granularity: granularity, calendar: calendar)
    let grouped = Dictionary(grouping: records) { record in
      periodStart(for: record.tasteDNARecord.eventDate!, granularity: granularity, calendar: calendar)
    }
    var periods: [TasteEvolutionPeriod] = []
    var start = firstStart
    while start <= lastStart {
      let end = nextPeriodStart(after: start, granularity: granularity, calendar: calendar)
      periods.append(makePeriod(
        start: start,
        end: end,
        records: grouped[start] ?? [],
        scope: scope,
        brandNames: brandNames,
        calendar: calendar
      ))
      start = end
    }
    return periods
  }

  private static func makePeriod(
    start: Date,
    end: Date,
    records: [TasteEvolutionRecord],
    scope: BrandScope,
    brandNames: [BrandID: String],
    calendar: Calendar
  ) -> TasteEvolutionPeriod {
    let rated = records.filter { $0.tasteDNARecord.rating > 0 }
    let ratings = rated.map { $0.tasteDNARecord.rating }.sorted()
    var traits: [String: TraitAccumulator] = [:]
    for record in records {
      for value in TasteDNATraitProjector.values(
        for: record.tasteDNARecord,
        scope: scope,
        brandNames: brandNames
      ) {
        if traits[value.id] == nil {
          traits[value.id] = TraitAccumulator(value: value, records: [])
        }
        traits[value.id]?.records.append(record)
      }
    }
    let summaries = traits.values.map { accumulator in
      let traitRated = accumulator.records.filter { $0.tasteDNARecord.rating > 0 }
      return TasteEvolutionTraitSummary(
        id: accumulator.value.id,
        kind: accumulator.value.kind,
        label: accumulator.value.label,
        ownerBrandName: accumulator.value.ownerBrandName,
        count: accumulator.records.count,
        ratedCount: traitRated.count,
        averageRating: traitRated.isEmpty ? nil : mean(traitRated.map { $0.tasteDNARecord.rating }),
        recordIDs: sortedIDs(accumulator.records, calendar: calendar),
        ratedRecordIDs: sortedIDs(traitRated, calendar: calendar)
      )
    }.sorted(by: traitPrecedes)
    let answered = rated.filter { $0.tasteDNARecord.buyAgain != nil }
    return TasteEvolutionPeriod(
      startDate: start,
      endDate: end,
      drankCount: records.count,
      ratedCount: rated.count,
      meanRating: ratings.isEmpty ? nil : mean(ratings),
      medianRating: ratings.isEmpty ? nil : median(ratings),
      distribution: RatingCalibrationCalculator.bucketValues.map { value in
        TasteEvolutionRatingBucket(
          rating: value,
          count: ratings.count { abs($0 - value) < 0.000_1 }
        )
      },
      favouriteRate: rated.isEmpty ? nil
        : Double(rated.count { $0.tasteDNARecord.isFavourite }) / Double(rated.count),
      buyAgainYesRate: answered.isEmpty ? nil
        : Double(answered.count { $0.tasteDNARecord.buyAgain == .yes }) / Double(answered.count),
      buyAgainAnsweredCount: answered.count,
      traits: summaries,
      recordIDs: sortedIDs(records, calendar: calendar),
      ratedRecordIDs: sortedIDs(rated, calendar: calendar)
    )
  }

  private static func makeChanges(
    earlier: TasteEvolutionPeriod,
    recent: TasteEvolutionPeriod
  ) -> [TasteEvolutionChange] {
    var changes: [TasteEvolutionChange] = []
    if let earlierMean = earlier.meanRating, let recentMean = recent.meanRating,
      abs(recentMean - earlierMean) >= TasteEvolutionProfile.ratingEffectThreshold {
      changes.append(TasteEvolutionChange(
        id: "rating:overall",
        kind: .rating,
        traitKind: nil,
        label: String(localized: "Overall Main Rating"),
        ownerBrandName: nil,
        earlierCount: earlier.ratedCount,
        recentCount: recent.ratedCount,
        earlierValue: earlierMean,
        recentValue: recentMean,
        earlierRecordIDs: earlier.ratedRecordIDs,
        recentRecordIDs: recent.ratedRecordIDs
      ))
    }
    let earlierTraits = Dictionary(uniqueKeysWithValues: earlier.traits.map { ($0.id, $0) })
    let recentTraits = Dictionary(uniqueKeysWithValues: recent.traits.map { ($0.id, $0) })
    for id in Set(earlierTraits.keys).intersection(recentTraits.keys).sorted() {
      guard let old = earlierTraits[id], let new = recentTraits[id] else { continue }
      if old.count >= TasteEvolutionProfile.minimumTraitPeriodCount,
        new.count >= TasteEvolutionProfile.minimumTraitPeriodCount {
        let oldShare = Double(old.count) / Double(max(earlier.drankCount, 1))
        let newShare = Double(new.count) / Double(max(recent.drankCount, 1))
        if abs(newShare - oldShare) >= TasteEvolutionProfile.compositionEffectThreshold {
          changes.append(change(
            id: "composition:\(id)",
            kind: .composition,
            old: old,
            new: new,
            earlierValue: oldShare,
            recentValue: newShare
          ))
        }
      }
      if old.ratedCount >= TasteEvolutionProfile.minimumTraitPeriodCount,
        new.ratedCount >= TasteEvolutionProfile.minimumTraitPeriodCount,
        let oldAverage = old.averageRating,
        let newAverage = new.averageRating,
        abs(newAverage - oldAverage) >= TasteEvolutionProfile.ratingEffectThreshold {
        changes.append(change(
          id: "rating:\(id)",
          kind: .rating,
          old: old,
          new: new,
          earlierValue: oldAverage,
          recentValue: newAverage
        ))
      }
    }
    return changes.sorted { lhs, rhs in
      let effect = abs(lhs.difference) - abs(rhs.difference)
      if abs(effect) > 0.000_1 { return effect > 0 }
      if lhs.label != rhs.label { return lhs.label.localizedStandardCompare(rhs.label) == .orderedAscending }
      return lhs.id < rhs.id
    }
  }

  private static func change(
    id: String,
    kind: TasteEvolutionChangeKind,
    old: TasteEvolutionTraitSummary,
    new: TasteEvolutionTraitSummary,
    earlierValue: Double,
    recentValue: Double
  ) -> TasteEvolutionChange {
    TasteEvolutionChange(
      id: id,
      kind: kind,
      traitKind: old.kind,
      label: old.label,
      ownerBrandName: old.ownerBrandName,
      earlierCount: kind == .rating ? old.ratedCount : old.count,
      recentCount: kind == .rating ? new.ratedCount : new.count,
      earlierValue: earlierValue,
      recentValue: recentValue,
      earlierRecordIDs: kind == .rating ? old.ratedRecordIDs : old.recordIDs,
      recentRecordIDs: kind == .rating ? new.ratedRecordIDs : new.recordIDs
    )
  }

  private static func chooseGranularity(
    ratedCount: Int,
    earliest: Date?,
    latest: Date?,
    calendar: Calendar
  ) -> TasteEvolutionGranularity {
    let months = max(monthDistance(from: earliest, to: latest, calendar: calendar) + 1, 1)
    if months <= 18 && Double(ratedCount) / Double(months) >= 5 { return .month }
    if months <= 48 { return .quarter }
    return .year
  }

  private static func monthDistance(
    from start: Date?,
    to end: Date?,
    calendar: Calendar
  ) -> Int {
    guard let start, let end else { return 0 }
    let startComponents = calendar.dateComponents([.year, .month], from: start)
    let endComponents = calendar.dateComponents([.year, .month], from: end)
    guard let startYear = startComponents.year, let startMonth = startComponents.month,
      let endYear = endComponents.year, let endMonth = endComponents.month
    else { return 0 }
    return max((endYear - startYear) * 12 + endMonth - startMonth, 0)
  }

  private static func periodStart(
    for date: Date,
    granularity: TasteEvolutionGranularity,
    calendar: Calendar
  ) -> Date {
    let components = calendar.dateComponents([.year, .month], from: date)
    let year = components.year ?? 1
    let month = components.month ?? 1
    let startMonth: Int = switch granularity {
    case .month: month
    case .quarter: ((month - 1) / 3) * 3 + 1
    case .year: 1
    }
    return calendar.date(from: DateComponents(year: year, month: startMonth, day: 1))!
  }

  private static func nextPeriodStart(
    after start: Date,
    granularity: TasteEvolutionGranularity,
    calendar: Calendar
  ) -> Date {
    switch granularity {
    case .month: calendar.date(byAdding: .month, value: 1, to: start)!
    case .quarter: calendar.date(byAdding: .month, value: 3, to: start)!
    case .year: calendar.date(byAdding: .year, value: 1, to: start)!
    }
  }

  private static func mean(_ values: [Double]) -> Double {
    values.reduce(0, +) / Double(max(values.count, 1))
  }

  private static func median(_ sorted: [Double]) -> Double {
    let middle = sorted.count / 2
    return sorted.count.isMultiple(of: 2)
      ? (sorted[middle - 1] + sorted[middle]) / 2
      : sorted[middle]
  }

  private static func traitPrecedes(
    _ lhs: TasteEvolutionTraitSummary,
    _ rhs: TasteEvolutionTraitSummary
  ) -> Bool {
    if lhs.count != rhs.count { return lhs.count > rhs.count }
    let labelOrder = lhs.label.localizedStandardCompare(rhs.label)
    if labelOrder != .orderedSame { return labelOrder == .orderedAscending }
    return lhs.id < rhs.id
  }

  private static func sortedIDs(
    _ records: [TasteEvolutionRecord],
    calendar: Calendar
  ) -> [PersistentIdentifier] {
    records.sorted { recordPrecedes($0, $1, calendar: calendar) }.map(\.persistentModelID)
  }

  private static func recordPrecedes(
    _ lhs: TasteEvolutionRecord,
    _ rhs: TasteEvolutionRecord,
    calendar: Calendar
  ) -> Bool {
    let lhsDate = lhs.tasteDNARecord.eventDate.map(calendar.startOfDay(for:)) ?? .distantPast
    let rhsDate = rhs.tasteDNARecord.eventDate.map(calendar.startOfDay(for:)) ?? .distantPast
    if lhsDate != rhsDate { return lhsDate < rhsDate }
    if lhs.tasteDNARecord.stableID != rhs.tasteDNARecord.stableID {
      return lhs.tasteDNARecord.stableID.uuidString < rhs.tasteDNARecord.stableID.uuidString
    }
    return String(describing: lhs.persistentModelID) < String(describing: rhs.persistentModelID)
  }
}
