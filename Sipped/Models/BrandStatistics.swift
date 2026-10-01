import Foundation
import SwiftData

// Time filtering applies to consumption logs, not to the lifetime collection footprint. Each
// relative case resolves through the caller's calendar so locale, time zone and week rules match
// the rest of Sipped instead of being frozen into persisted UTC boundaries.
nonisolated enum BrandStatisticsTimeRange: Hashable, Sendable {
  case allTime
  case year(Int)
  case month(year: Int, month: Int)
  case week(containing: Date)
  case custom(start: Date, end: Date)

  func resolvedInterval(calendar: Calendar, now: Date) -> DateInterval? {
    switch self {
    case .allTime:
      return nil
    case .year(let year):
      guard let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
            let end = calendar.date(byAdding: .year, value: 1, to: start) else { return nil }
      return DateInterval(start: start, end: end)
    case .month(let year, let month):
      guard let start = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
            let end = calendar.date(byAdding: .month, value: 1, to: start) else { return nil }
      return DateInterval(start: start, end: end)
    case .week(let date):
      guard let interval = calendar.dateInterval(of: .weekOfYear, for: date) else { return nil }
      return interval
    case .custom(let first, let second):
      let start = calendar.startOfDay(for: min(first, second))
      let finalDay = calendar.startOfDay(for: max(first, second))
      guard let end = calendar.date(byAdding: .day, value: 1, to: finalDay) else { return nil }
      return DateInterval(start: start, end: end)
    }
  }

  func contains(_ date: Date?, calendar: Calendar, now: Date) -> Bool {
    guard let interval = resolvedInterval(calendar: calendar, now: now) else { return true }
    guard let date else { return false }
    // DateInterval's public `contains` contract includes its end; statistics use half-open calendar
    // boundaries so midnight belongs to the following day, week, month or year only.
    return date >= interval.start && date < interval.end
  }

  var displayName: String {
    switch self {
    case .allTime: "All Time"
    case .year(let year): String(year)
    case .month(let year, let month):
      DateComponents(calendar: .current, year: year, month: month).date?
        .formatted(.dateTime.month(.wide).year()) ?? "Month"
    case .week: "This Week"
    case .custom: "Custom Range"
    }
  }
}

// Filters are value-semantic cache inputs. Tag names are brand-local, so the calculator applies
// them only after scope has selected the correct records.
nonisolated struct BrandStatisticsFilter: Hashable, Sendable {
  var status: CanStatus?
  var editionName: String?
  var editionBrandID: BrandID?
  var flavourName: String?
  var flavourBrandID: BrandID?
  var specialName: String?
  var favouritesOnly: Bool

  static let all = BrandStatisticsFilter()

  init(
    status: CanStatus? = nil,
    editionName: String? = nil,
    editionBrandID: BrandID? = nil,
    flavourName: String? = nil,
    flavourBrandID: BrandID? = nil,
    specialName: String? = nil,
    favouritesOnly: Bool = false
  ) {
    self.status = status
    self.editionName = editionName
    self.editionBrandID = editionBrandID
    self.flavourName = flavourName
    self.flavourBrandID = flavourBrandID
    self.specialName = specialName
    self.favouritesOnly = favouritesOnly
  }

  func includes(_ record: BrandStatisticsRecordSnapshot) -> Bool {
    if let status, record.status != status { return false }
    if favouritesOnly, !record.isFavourite { return false }
    if let editionName,
       editionBrandID.map({ $0 != record.brandID }) == true
        || !record.editionNames.contains(editionName) { return false }
    if let flavourName,
       flavourBrandID.map({ $0 != record.brandID }) == true
        || !record.flavourNames.contains(flavourName) { return false }
    if let specialName, !record.specialNames.contains(specialName) { return false }
    return true
  }
}

// The snapshot contains only scalars and arrays. SwiftData objects are never retained by the
// repository actor, which keeps model isolation and background calculation boundaries explicit.
nonisolated struct BrandStatisticsRecordSnapshot: Hashable, Sendable {
  // Store identity distinguishes malformed migrated rows whose portable backup IDs collide. It is
  // used only for live analytics and never exported or substituted for backup identity.
  let persistentModelID: PersistentIdentifier?
  let brandID: BrandID
  let backupID: UUID
  let catalogueDrinkID: String?
  let name: String
  let status: CanStatus
  let rating: Double
  let isFavourite: Bool
  let dateAdded: Date
  let dateBought: Date?
  let dateDrank: Date?
  let price: Double?
  let caffeineMilligrams: Int?
  let taurineMilligrams: Int?
  let sugarGrams: Int?
  let sizeMillilitres: Int?
  let editionNames: [String]
  let flavourNames: [String]
  let specialNames: [String]
  let moodNames: [String]
  let occasionNames: [String]

  var uniqueDrinkIdentity: BrandStatisticsDrinkIdentity {
    if let persistentModelID {
      // SwiftData's record ID is the only non-mutating discriminator when an older migration gave
      // several real rows the same backup UUID. Brand remains explicit for scoped identity.
      return .storedRecord(brandID: brandID, persistentModelID: persistentModelID)
    }
    // Value-only fixtures and records outside a store retain the portable brand + backup fallback.
    return .portableRecord(brandID: brandID, backupID: backupID)
  }
}

// Stats prefer exact store rows but retain a portable fallback for value-only calculations. Neither
// case relies on editable names or shared catalogue identifiers.
nonisolated enum BrandStatisticsDrinkIdentity: Hashable, Sendable {
  case storedRecord(brandID: BrandID, persistentModelID: PersistentIdentifier)
  case portableRecord(brandID: BrandID, backupID: UUID)
}

#if !BRAND_STATISTICS_STANDALONE
extension BrandStatisticsRecordSnapshot {
  @MainActor
  init(can: Can) {
    let brandID = can.resolvedBrandID
    let nutritionTag = can.editionTags
      .filter { $0.resolvedBrandID == brandID }
      .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
      .first
    let usesLegacyMonsterDefaults = brandID == .monsterEnergy

    self.init(
      persistentModelID: can.persistentModelID,
      brandID: brandID,
      backupID: can.backupID,
      catalogueDrinkID: can.catalogueDrinkIDRaw,
      name: can.name,
      status: can.status,
      rating: can.rating,
      isFavourite: can.isFavourite,
      dateAdded: can.dateAdded,
      dateBought: can.dateBought,
      dateDrank: can.dateDrank,
      // Overall price is now brand-scoped. Nutrition remains explicit per edition for every brand,
      // with Monster alone retaining its historical constant fallback.
      price: can.estimatedPrice,
      caffeineMilligrams: can.customCaffeineMilligrams
        ?? nutritionTag?.caffeineMilligrams
        ?? (usesLegacyMonsterDefaults ? can.caffeineMilligrams : nil),
      taurineMilligrams: can.customTaurineMilligrams
        ?? nutritionTag?.taurineMilligrams
        ?? (usesLegacyMonsterDefaults ? can.taurineMilligrams : nil),
      sugarGrams: can.customSugarGrams
        ?? nutritionTag?.sugarGrams
        ?? (usesLegacyMonsterDefaults ? can.sugarGrams : nil),
      sizeMillilitres: can.customSizeMilliliters
        ?? can.size?.volumeMilliliters
        ?? (usesLegacyMonsterDefaults ? Can.defaultSize.volumeMilliliters : nil),
      editionNames: can.editionTags.map(\.name).sorted(),
      flavourNames: can.flavourTags.map(\.name).sorted(),
      specialNames: can.specialTags.map(\.name).sorted(),
      moodNames: can.displayMoodTags.sorted(),
      occasionNames: can.displayOccasionTags.sorted()
    )
  }
}
#endif

nonisolated struct BrandStatisticsDataRevision: Hashable, Sendable {
  let records: Int
  let brandRecords: [BrandStatisticsBrandRevision]
  let preferences: Int
  let expeditions: Int

  init(
    records: Int,
    brandRecords: [BrandStatisticsBrandRevision] = [],
    preferences: Int,
    expeditions: Int = 0
  ) {
    self.records = records
    self.brandRecords = brandRecords.sorted { $0.brandID.rawValue < $1.brandID.rawValue }
    self.preferences = preferences
    self.expeditions = expeditions
  }

  func recordsRevision(for brandID: BrandID) -> Int {
    brandRecords.first { $0.brandID == brandID }?.records ?? records
  }
}

nonisolated struct BrandStatisticsBrandRevision: Hashable, Sendable {
  let brandID: BrandID
  let records: Int
}

// Preference changes that affect which comparison cards exist, their order, or their visible names
// form a dedicated revision. Appearance-only and navigation-only settings remain outside Stats.
nonisolated enum BrandStatisticsPreferencesRevision {
  static func value(for preferences: BrandPreferencesDocument) -> Int {
    var hasher = Hasher()
    let brands = preferences.orderedBrands
    hasher.combine(brands.count)
    for preference in brands {
      hasher.combine(preference.brandIDRaw)
      hasher.combine(preference.isEnabled)
      hasher.combine(preference.logicalOrder)
      // Hash the resolved name so custom names and future registry fallbacks refresh every Stats
      // label, while nil and an explicit identical fallback do not cause needless recalculation.
      hasher.combine(preference.resolvedDisplayName())
    }
    return hasher.finalize()
  }
}

nonisolated struct BrandStatisticsCacheKey: Hashable, Sendable {
  let scope: BrandScope
  let selectedBrandID: BrandID?
  let includedBrandIDs: [BrandID]
  let timeRange: BrandStatisticsTimeRange
  let filter: BrandStatisticsFilter
  let revision: BrandStatisticsDataRevision
  let calendarIdentifier: String
  let timeZoneIdentifier: String
  let firstWeekday: Int
  let minimumDaysInFirstWeek: Int
}

private nonisolated struct BrandStatisticsBrandCacheKey: Hashable, Sendable {
  let brandID: BrandID
  let timeRange: BrandStatisticsTimeRange
  let filter: BrandStatisticsFilter
  let recordsRevision: Int
  let expeditionRevision: Int
  let expeditionProgress: BrandStatisticsProgress?
  let calendarIdentifier: String
  let timeZoneIdentifier: String
  let firstWeekday: Int
  let minimumDaysInFirstWeek: Int
}

nonisolated struct BrandStatisticsProgress: Hashable, Sendable {
  let completed: Int
  let total: Int
}

nonisolated struct BrandStatisticsBrandSummary: Hashable, Sendable, Identifiable {
  let brandID: BrandID
  let trackedCount: Int
  let uniqueCollectedCount: Int
  let drankCount: Int
  let uniqueConsumedCount: Int
  let boughtCount: Int
  let wishlistCount: Int
  let favouriteCount: Int
  let unratedDrankCount: Int
  let ratedCount: Int
  let averageRating: Double?
  let knownSpend: Double
  let spendSampleCount: Int
  let averagePrice: Double?
  // Unavailable nutrition does not invalidate unrelated counts, ratings, prices, or navigation.
  let knownCaffeineMilligrams: Int?
  let caffeineSampleCount: Int
  let knownTaurineMilligrams: Int?
  let taurineSampleCount: Int
  let knownSugarGrams: Int?
  let sugarSampleCount: Int
  let loggingDayCount: Int
  let longestLoggingStreak: Int
  let mostConsumedDrinkName: String?
  let mostConsumedDrinkCount: Int
  let mostConsumedSizeMillilitres: Int?
  let mostConsumedSizeCount: Int
  let recentActivityDate: Date?
  let topMoodName: String?
  let topOccasionName: String?
  let missingNutritionOrPriceCount: Int
  let expeditionProgress: BrandStatisticsProgress?

  var id: BrandID { brandID }
}

nonisolated struct BrandStatisticsResult: Hashable, Sendable {
  let key: BrandStatisticsCacheKey
  let brandSummaries: [BrandStatisticsBrandSummary]

  var trackedCount: Int { brandSummaries.reduce(0) { $0 + $1.trackedCount } }
  var drankCount: Int { brandSummaries.reduce(0) { $0 + $1.drankCount } }
  var favouriteCount: Int { brandSummaries.reduce(0) { $0 + $1.favouriteCount } }
  var knownSpend: Double { brandSummaries.reduce(0) { $0 + $1.knownSpend } }
  var knownCaffeineMilligrams: Int? {
    // A bad brand subtotal must not vanish when the combined scope sums its summaries.
    NutritionTotals.combine(brandSummaries.map(\.knownCaffeineMilligrams))
  }
}

nonisolated enum BrandStatisticsCalculator {
  static func calculate(
    key: BrandStatisticsCacheKey,
    records: [BrandStatisticsRecordSnapshot],
    calendar: Calendar,
    now: Date,
    expeditionProgress: [BrandID: BrandStatisticsProgress]
  ) -> BrandStatisticsResult {
    let included = Set(key.includedBrandIDs)
    let scopedRecords = records.filter {
      included.contains($0.brandID) && key.filter.includes($0)
    }
    let grouped = Dictionary(grouping: scopedRecords, by: \.brandID)
    let summaries = key.includedBrandIDs.map { brandID in
      calculateBrandSummary(
        brandID: brandID,
        records: grouped[brandID, default: []],
        timeRange: key.timeRange,
        calendar: calendar,
        now: now,
        expeditionProgress: expeditionProgress[brandID]
      )
    }
    return BrandStatisticsResult(key: key, brandSummaries: summaries)
  }

  static func calculateBrandSummary(
    brandID: BrandID,
    records: [BrandStatisticsRecordSnapshot],
    timeRange: BrandStatisticsTimeRange,
    calendar: Calendar,
    now: Date,
    expeditionProgress: BrandStatisticsProgress?
  ) -> BrandStatisticsBrandSummary {
    let consumed = records.filter {
      $0.status == .drank && timeRange.contains($0.dateDrank, calendar: calendar, now: now)
    }
    let ratings = consumed.map(\.rating).filter { $0 > 0 }
    let prices = consumed.compactMap(\.price)
    let caffeine = consumed.compactMap(\.caffeineMilligrams)
    let taurine = consumed.compactMap(\.taurineMilligrams)
    let sugar = consumed.compactMap(\.sugarGrams)
    let loggingDays = Set(consumed.compactMap(\.dateDrank).map { calendar.startOfDay(for: $0) })
    let drinksByIdentity = Dictionary(grouping: consumed, by: \.uniqueDrinkIdentity)
    let mostConsumedDrink = drinksByIdentity.values
      .map { records in (name: records[0].name, count: records.count) }
      .sorted {
        if $0.count != $1.count { return $0.count > $1.count }
        return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
      }
      .first
    let sizeCounts = Dictionary(grouping: consumed.compactMap(\.sizeMillilitres), by: { $0 })
      .mapValues(\.count)
    let mostConsumedSize = sizeCounts.sorted {
      if $0.value != $1.value { return $0.value > $1.value }
      return $0.key < $1.key
    }.first

    return BrandStatisticsBrandSummary(
      brandID: brandID,
      trackedCount: records.count,
      uniqueCollectedCount: Set(records.map(\.uniqueDrinkIdentity)).count,
      drankCount: consumed.count,
      uniqueConsumedCount: Set(consumed.map(\.uniqueDrinkIdentity)).count,
      boughtCount: records.count { $0.status == .bought },
      wishlistCount: records.count { $0.status == .wishlist },
      favouriteCount: records.count(where: \.isFavourite),
      unratedDrankCount: consumed.count { $0.rating <= 0 },
      ratedCount: ratings.count,
      averageRating: ratings.isEmpty ? nil : ratings.reduce(0, +) / Double(ratings.count),
      knownSpend: prices.reduce(0, +),
      spendSampleCount: prices.count,
      averagePrice: prices.isEmpty ? nil : prices.reduce(0, +) / Double(prices.count),
      // All nutrition metrics use the same bounds and reporting-overflow arithmetic as Stats.
      knownCaffeineMilligrams: NutritionMetric.caffeine.total(caffeine.map { Optional($0) }),
      caffeineSampleCount: caffeine.count,
      knownTaurineMilligrams: NutritionMetric.taurine.total(taurine.map { Optional($0) }),
      taurineSampleCount: taurine.count,
      knownSugarGrams: NutritionMetric.sugar.total(sugar.map { Optional($0) }),
      sugarSampleCount: sugar.count,
      loggingDayCount: loggingDays.count,
      longestLoggingStreak: longestStreak(days: loggingDays, calendar: calendar),
      mostConsumedDrinkName: mostConsumedDrink?.name,
      mostConsumedDrinkCount: mostConsumedDrink?.count ?? 0,
      mostConsumedSizeMillilitres: mostConsumedSize?.key,
      mostConsumedSizeCount: mostConsumedSize?.value ?? 0,
      recentActivityDate: consumed.compactMap(\.dateDrank).max(),
      topMoodName: mostFrequentLabel(in: consumed.flatMap(\.moodNames)),
      topOccasionName: mostFrequentLabel(in: consumed.flatMap(\.occasionNames)),
      missingNutritionOrPriceCount: consumed.count {
        $0.price == nil || $0.caffeineMilligrams == nil || $0.taurineMilligrams == nil
          || $0.sugarGrams == nil
      },
      expeditionProgress: expeditionProgress
    )
  }

  private static func longestStreak(days: Set<Date>, calendar: Calendar) -> Int {
    let sortedDays = days.sorted()
    guard !sortedDays.isEmpty else { return 0 }
    var longest = 1
    var current = 1
    for index in sortedDays.indices.dropFirst() {
      let previous = sortedDays[sortedDays.index(before: index)]
      if calendar.date(byAdding: .day, value: 1, to: previous) == sortedDays[index] {
        current += 1
        longest = max(longest, current)
      } else {
        current = 1
      }
    }
    return longest
  }

  private static func mostFrequentLabel(in labels: [String]) -> String? {
    Dictionary(grouping: labels, by: { $0 }).mapValues(\.count).sorted {
      if $0.value != $1.value { return $0.value > $1.value }
      return $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending
    }.first?.key
  }
}

// Cache entries are immutable and Sendable. The repository may be called from multiple screens or
// tasks without serialising SwiftData models through the actor boundary.
actor BrandStatisticsRepository {
  static let shared = BrandStatisticsRepository()

  private static let maximumResultEntries = 24
  private static let maximumBrandEntries = 64
  private var resultCache: [BrandStatisticsCacheKey: BrandStatisticsResult] = [:]
  private var brandCache: [BrandStatisticsBrandCacheKey: BrandStatisticsBrandSummary] = [:]
  private var brandCalculationCounter = 0

  func statistics(
    scope: BrandScope,
    preferences: BrandPreferencesDocument,
    records: [BrandStatisticsRecordSnapshot],
    timeRange: BrandStatisticsTimeRange,
    filter: BrandStatisticsFilter,
    revision: BrandStatisticsDataRevision,
    calendar: Calendar = .current,
    now: Date = .now,
    expeditionProgress: [BrandID: BrandStatisticsProgress] = [:]
  ) -> BrandStatisticsResult {
    let brandIDs = includedBrandIDs(scope: scope, preferences: preferences, records: records)
    let key = BrandStatisticsCacheKey(
      scope: scope,
      selectedBrandID: scope.brandID,
      includedBrandIDs: brandIDs,
      timeRange: timeRange,
      filter: filter,
      revision: revision,
      // Calendar identity is part of the data query, not appearance. A time-zone or week-rule
      // change must never reuse boundaries calculated under the previous local calendar.
      calendarIdentifier: String(describing: calendar.identifier),
      timeZoneIdentifier: calendar.timeZone.identifier,
      firstWeekday: calendar.firstWeekday,
      minimumDaysInFirstWeek: calendar.minimumDaysInFirstWeek
    )
    if let cached = resultCache[key] { return cached }

    let groupedRecords = Dictionary(grouping: records.filter { brandIDs.contains($0.brandID) }, by: \.brandID)
    let summaries = brandIDs.map { brandID in
      let progress = expeditionProgress[brandID]
      let brandKey = BrandStatisticsBrandCacheKey(
        brandID: brandID,
        timeRange: timeRange,
        filter: filter,
        recordsRevision: revision.recordsRevision(for: brandID),
        expeditionRevision: revision.expeditions,
        expeditionProgress: progress,
        calendarIdentifier: key.calendarIdentifier,
        timeZoneIdentifier: key.timeZoneIdentifier,
        firstWeekday: key.firstWeekday,
        minimumDaysInFirstWeek: key.minimumDaysInFirstWeek
      )
      if let cached = brandCache[brandKey] { return cached }

      let filteredRecords = groupedRecords[brandID, default: []].filter(filter.includes)
      let summary = BrandStatisticsCalculator.calculateBrandSummary(
        brandID: brandID,
        records: filteredRecords,
        timeRange: timeRange,
        calendar: calendar,
        now: now,
        expeditionProgress: progress
      )
      removeSupersededBrandEntries(matching: brandKey)
      if brandCache.count >= Self.maximumBrandEntries, let oldest = brandCache.keys.first {
        brandCache.removeValue(forKey: oldest)
      }
      brandCache[brandKey] = summary
      brandCalculationCounter += 1
      return summary
    }
    let result = BrandStatisticsResult(key: key, brandSummaries: summaries)
    if resultCache.count >= Self.maximumResultEntries, let oldest = resultCache.keys.first {
      resultCache.removeValue(forKey: oldest)
    }
    resultCache[key] = result
    return result
  }

  func invalidate(brandID: BrandID) {
    // Combined entries mention every contributing brand, so invalidating one brand also removes
    // only the combined partitions that could contain it.
    resultCache = resultCache.filter { !$0.key.includedBrandIDs.contains(brandID) }
    brandCache = brandCache.filter { $0.key.brandID != brandID }
  }

  func removeAll() {
    resultCache.removeAll()
    brandCache.removeAll()
  }

  func cachedEntryCount() -> Int { resultCache.count }
  func cachedBrandEntryCount() -> Int { brandCache.count }
  func brandCalculationCount() -> Int { brandCalculationCounter }

  private func removeSupersededBrandEntries(matching key: BrandStatisticsBrandCacheKey) {
    brandCache = brandCache.filter { existing, _ in
      // Keep other brands and genuinely different queries, but replace old revisions for the same
      // component partition so repeated edits cannot grow the cache without bound.
      existing.brandID != key.brandID
        || existing.timeRange != key.timeRange
        || existing.filter != key.filter
        || existing.expeditionRevision != key.expeditionRevision
        || existing.expeditionProgress != key.expeditionProgress
        || existing.calendarIdentifier != key.calendarIdentifier
        || existing.timeZoneIdentifier != key.timeZoneIdentifier
        || existing.firstWeekday != key.firstWeekday
        || existing.minimumDaysInFirstWeek != key.minimumDaysInFirstWeek
    }
  }

  private func includedBrandIDs(
    scope: BrandScope,
    preferences: BrandPreferencesDocument,
    records: [BrandStatisticsRecordSnapshot]
  ) -> [BrandID] {
    let ids: Set<BrandID>
    switch scope {
    case .brand(let brandID):
      // Disabled data remains preserved but is visible only through the explicit historical scope.
      ids = preferences.preference(for: brandID)?.isEnabled == true ? [brandID] : []
    case .allEnabled:
      ids = Set(preferences.orderedBrands.filter(\.isEnabled).map(\.id))
    case .allIncludingDisabled:
      ids = Set(preferences.orderedBrands.map(\.id)).union(records.map(\.brandID))
    }
    let order = Dictionary(uniqueKeysWithValues: preferences.orderedBrands.enumerated().map {
      ($0.element.id, $0.offset)
    })
    return ids.sorted {
      let lhsOrder = order[$0] ?? Int.max
      let rhsOrder = order[$1] ?? Int.max
      if lhsOrder != rhsOrder { return lhsOrder < rhsOrder }
      return $0.rawValue < $1.rawValue
    }
  }
}
