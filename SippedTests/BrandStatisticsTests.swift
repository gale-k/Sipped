import XCTest
@testable import Sipped

final class BrandStatisticsTests: XCTestCase {
  private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    calendar.firstWeekday = 2
    return calendar
  }()

  func testAllEnabledExcludesDisabledAndRestoresWithoutDuplication() async {
    let repository = BrandStatisticsRepository()
    var preferences = enabledPreferences()
    preferences.setEnabled(false, for: .redBull)
    let records = [
      record(brandID: .monsterEnergy, name: "Original"),
      record(brandID: .redBull, name: "Original")
    ]

    let disabled = await repository.statistics(
      scope: .allEnabled,
      preferences: preferences,
      records: records,
      timeRange: .allTime,
      filter: .all,
      revision: .init(records: 1, preferences: 1)
    )
    XCTAssertEqual(disabled.brandSummaries.map(\.brandID), [.monsterEnergy])
    XCTAssertEqual(disabled.trackedCount, 1)

    preferences.setEnabled(true, for: .redBull)
    let reenabled = await repository.statistics(
      scope: .allEnabled,
      preferences: preferences,
      records: records,
      timeRange: .allTime,
      filter: .all,
      revision: .init(records: 1, preferences: 2)
    )
    XCTAssertEqual(Set(reenabled.brandSummaries.map(\.brandID)), [.monsterEnergy, .redBull])
    XCTAssertEqual(reenabled.trackedCount, 2)
  }

  func testEqualNamesAcrossBrandsRemainDistinct() async {
    let result = await BrandStatisticsRepository().statistics(
      scope: .allEnabled,
      preferences: enabledPreferences(),
      records: [
        record(brandID: .monsterEnergy, name: "Original"),
        record(brandID: .redBull, name: "Original")
      ],
      timeRange: .allTime,
      filter: .all,
      revision: .init(records: 1, preferences: 1)
    )

    XCTAssertEqual(result.brandSummaries.count, 2)
    XCTAssertEqual(result.brandSummaries.reduce(0) { $0 + $1.uniqueConsumedCount }, 2)
  }

  func testCombinedTagFilterRetainsBrandIdentityForEqualNames() async throws {
    let result = await BrandStatisticsRepository().statistics(
      scope: .allEnabled,
      preferences: enabledPreferences(),
      records: [
        record(brandID: .monsterEnergy, name: "Monster Cherry", editionNames: ["Cherry"]),
        record(brandID: .redBull, name: "Red Bull Cherry", editionNames: ["Cherry"])
      ],
      timeRange: .allTime,
      filter: .init(editionName: "Cherry", editionBrandID: .monsterEnergy),
      revision: .init(records: 1, preferences: 1)
    )

    XCTAssertEqual(
      try XCTUnwrap(result.brandSummaries.first { $0.brandID == .monsterEnergy }).trackedCount,
      1
    )
    XCTAssertEqual(
      try XCTUnwrap(result.brandSummaries.first { $0.brandID == .redBull }).trackedCount,
      0
    )
  }

  func testUnknownBrandOnlyAppearsInExplicitHistoricalScope() async {
    let repository = BrandStatisticsRepository()
    let unknown = BrandID(rawValue: "future-brand")
    let records = [record(brandID: unknown, name: "Future drink")]

    let enabled = await repository.statistics(
      scope: .allEnabled,
      preferences: enabledPreferences(),
      records: records,
      timeRange: .allTime,
      filter: .all,
      revision: .init(records: 1, preferences: 1)
    )
    XCTAssertFalse(enabled.brandSummaries.contains { $0.brandID == unknown })

    let historical = await repository.statistics(
      scope: .allIncludingDisabled,
      preferences: enabledPreferences(),
      records: records,
      timeRange: .allTime,
      filter: .all,
      revision: .init(records: 1, preferences: 1)
    )
    XCTAssertEqual(historical.brandSummaries.first { $0.brandID == unknown }?.drankCount, 1)
  }

  func testTimeRangeFiltersConsumptionButRetainsLifetimeTracking() async throws {
    let january = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 1, day: 12)))
    let february = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 2, day: 12)))
    let records = [
      record(brandID: .monsterEnergy, name: "January", drankAt: january),
      record(brandID: .monsterEnergy, name: "February", drankAt: february)
    ]

    let result = await BrandStatisticsRepository().statistics(
      scope: .brand(.monsterEnergy),
      preferences: enabledPreferences(),
      records: records,
      timeRange: .month(year: 2026, month: 1),
      filter: .all,
      revision: .init(records: 1, preferences: 1),
      calendar: calendar,
      now: february
    )
    let summary = try XCTUnwrap(result.brandSummaries.first)
    XCTAssertEqual(summary.trackedCount, 2)
    XCTAssertEqual(summary.drankCount, 1)
    XCTAssertEqual(summary.loggingDayCount, 1)
  }

  func testCustomRangeIncludesBothSelectedDaysAndCalculatesStreak() async throws {
    let first = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 7, day: 10)))
    let second = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 7, day: 11)))
    let third = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 7, day: 12)))
    let result = await BrandStatisticsRepository().statistics(
      scope: .brand(.monsterEnergy),
      preferences: enabledPreferences(),
      records: [
        record(brandID: .monsterEnergy, name: "One", drankAt: first),
        record(brandID: .monsterEnergy, name: "Two", drankAt: second),
        record(brandID: .monsterEnergy, name: "Three", drankAt: third)
      ],
      timeRange: .custom(start: second, end: third),
      filter: .all,
      revision: .init(records: 1, preferences: 1),
      calendar: calendar,
      now: third
    )
    let summary = try XCTUnwrap(result.brandSummaries.first)
    XCTAssertEqual(summary.drankCount, 2)
    XCTAssertEqual(summary.longestLoggingStreak, 2)
  }

  func testKnownValueTotalsExposeSampleSizesInsteadOfTreatingMissingAsZero() async throws {
    let records = [
      record(brandID: .redBull, name: "Known", price: 2.25, caffeine: 80),
      record(brandID: .redBull, name: "Unknown", price: nil, caffeine: nil)
    ]
    let result = await BrandStatisticsRepository().statistics(
      scope: .brand(.redBull),
      preferences: enabledPreferences(),
      records: records,
      timeRange: .allTime,
      filter: .all,
      revision: .init(records: 1, preferences: 1)
    )
    let summary = try XCTUnwrap(result.brandSummaries.first)
    XCTAssertEqual(summary.knownSpend, 2.25)
    XCTAssertEqual(summary.spendSampleCount, 1)
    XCTAssertEqual(summary.knownCaffeineMilligrams, 80)
    XCTAssertEqual(summary.caffeineSampleCount, 1)
  }

  @MainActor
  func testOnlyMonsterUsesLegacyGlobalNutritionAndPriceDefaults() {
    let monster = Can(name: "Monster", brandIDRaw: BrandID.monsterEnergy.rawValue)
    let redBull = Can(name: "Red Bull", brandIDRaw: BrandID.redBull.rawValue)

    let monsterSnapshot = BrandStatisticsRecordSnapshot(can: monster)
    let redBullSnapshot = BrandStatisticsRecordSnapshot(can: redBull)

    XCTAssertNotNil(monsterSnapshot.price)
    XCTAssertNotNil(monsterSnapshot.caffeineMilligrams)
    XCTAssertNil(redBullSnapshot.price)
    XCTAssertNil(redBullSnapshot.caffeineMilligrams)
    XCTAssertNil(redBullSnapshot.taurineMilligrams)
    XCTAssertNil(redBullSnapshot.sugarGrams)
  }

  func testCombinedCompletionIsUnavailableWhilePerBrandValuesRemainExplicit() async throws {
    let result = await BrandStatisticsRepository().statistics(
      scope: .allEnabled,
      preferences: enabledPreferences(),
      records: [record(brandID: .monsterEnergy, name: "One")],
      timeRange: .allTime,
      filter: .all,
      revision: .init(records: 1, preferences: 1),
      collectionProgress: [
        .monsterEnergy: .finite(collected: 1, total: 2),
        .redBull: .unavailable
      ]
    )

    XCTAssertNil(result.combinedCompletionFraction)
    XCTAssertEqual(
      try XCTUnwrap(result.brandSummaries.first { $0.brandID == .monsterEnergy }).completion.fraction,
      0.5
    )
    XCTAssertNil(result.brandSummaries.first { $0.brandID == .redBull }?.completion.fraction)
  }

  func testCachePartitionsByScopeRangeFilterAndRevisionAndInvalidatesOneBrand() async {
    let repository = BrandStatisticsRepository()
    let records = [record(brandID: .monsterEnergy, name: "One")]
    let preferences = enabledPreferences()

    _ = await repository.statistics(
      scope: .brand(.monsterEnergy), preferences: preferences, records: records,
      timeRange: .allTime, filter: .all,
      revision: .init(records: 1, preferences: 1)
    )
    // Appearance is deliberately not an input. Repeating the same data query represents a theme
    // switch or tab revisit and must reuse the existing entry.
    _ = await repository.statistics(
      scope: .brand(.monsterEnergy), preferences: preferences, records: records,
      timeRange: .allTime, filter: .all,
      revision: .init(records: 1, preferences: 1)
    )
    _ = await repository.statistics(
      scope: .brand(.monsterEnergy), preferences: preferences, records: records,
      timeRange: .year(2026), filter: .all,
      revision: .init(records: 1, preferences: 1)
    )
    _ = await repository.statistics(
      scope: .brand(.monsterEnergy), preferences: preferences, records: records,
      timeRange: .allTime, filter: .init(favouritesOnly: true),
      revision: .init(records: 1, preferences: 1)
    )
    _ = await repository.statistics(
      scope: .allEnabled, preferences: preferences, records: records,
      timeRange: .allTime, filter: .all,
      revision: .init(records: 2, preferences: 1)
    )
    let countBeforeInvalidation = await repository.cachedEntryCount()
    XCTAssertEqual(countBeforeInvalidation, 4)

    await repository.invalidate(brandID: .monsterEnergy)
    let countAfterInvalidation = await repository.cachedEntryCount()
    XCTAssertEqual(countAfterInvalidation, 0)
  }

  func testCachePartitionsCalendarAndTimeZoneBoundaries() async {
    let repository = BrandStatisticsRepository()
    let records = [record(brandID: .monsterEnergy, name: "One")]
    var london = calendar
    london.timeZone = TimeZone(identifier: "Europe/London")!
    var losAngeles = calendar
    losAngeles.timeZone = TimeZone(identifier: "America/Los_Angeles")!

    for activeCalendar in [london, losAngeles] {
      _ = await repository.statistics(
        scope: .brand(.monsterEnergy),
        preferences: enabledPreferences(),
        records: records,
        timeRange: .week(containing: records[0].dateDrank!),
        filter: .all,
        revision: .init(records: 1, preferences: 1),
        calendar: activeCalendar
      )
    }

    let count = await repository.cachedEntryCount()
    XCTAssertEqual(count, 2)
  }

  func testMonsterEditReusesUnchangedRedBullComponent() async {
    let repository = BrandStatisticsRepository()
    let preferences = enabledPreferences()
    let monster = record(brandID: .monsterEnergy, name: "Monster")
    let redBull = record(brandID: .redBull, name: "Red Bull")

    _ = await repository.statistics(
      scope: .allEnabled,
      preferences: preferences,
      records: [monster, redBull],
      timeRange: .allTime,
      filter: .all,
      revision: .init(
        records: 1,
        brandRecords: [
          .init(brandID: .monsterEnergy, records: 1),
          .init(brandID: .redBull, records: 1)
        ],
        preferences: 1
      )
    )
    let calculationsBeforeEdit = await repository.brandCalculationCount()
    XCTAssertEqual(calculationsBeforeEdit, 2)

    _ = await repository.statistics(
      scope: .allEnabled,
      preferences: preferences,
      records: [monster, redBull],
      timeRange: .allTime,
      filter: .all,
      revision: .init(
        records: 2,
        brandRecords: [
          .init(brandID: .monsterEnergy, records: 2),
          .init(brandID: .redBull, records: 1)
        ],
        preferences: 1
      )
    )
    let calculationsAfterEdit = await repository.brandCalculationCount()
    let cachedBrands = await repository.cachedBrandEntryCount()
    XCTAssertEqual(calculationsAfterEdit, 3)
    XCTAssertEqual(cachedBrands, 2)
  }

  func testThousandRecordTwoBrandStatisticsP95StaysBelowReleaseGate() async {
    let preferences = enabledPreferences()
    let records = (0..<1_000).map { index in
      record(
        brandID: index.isMultiple(of: 2) ? .monsterEnergy : .redBull,
        name: "Synthetic \(index)",
        status: index.isMultiple(of: 3) ? .wishlist : .drank
      )
    }
    var samples: [TimeInterval] = []
    for revision in 1...20 {
      // A unique revision forces a real two-brand calculation instead of timing a cache hit.
      let repository = BrandStatisticsRepository()
      let start = CFAbsoluteTimeGetCurrent()
      _ = await repository.statistics(
        scope: .allEnabled,
        preferences: preferences,
        records: records,
        timeRange: .allTime,
        filter: .all,
        revision: .init(records: revision, preferences: 1)
      )
      samples.append(CFAbsoluteTimeGetCurrent() - start)
    }
    let p95 = samples.sorted()[18]
    print("PERF BrandStatistics two-brand 1,000-record calculation p95=\(p95)s")
    XCTAssertLessThan(p95, 0.250, "Two-brand statistics p95 was \(p95)s")
  }

  private func enabledPreferences() -> BrandPreferencesDocument {
    BrandPreferencesDocument(brands: [
      BrandPreference(
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        isEnabled: true,
        isVisibleInFridge: true,
        logicalOrder: 0
      ),
      BrandPreference(
        brandIDRaw: BrandID.redBull.rawValue,
        isEnabled: true,
        isVisibleInFridge: true,
        logicalOrder: 1
      )
    ])
  }

  private func record(
    brandID: BrandID,
    name: String,
    status: CanStatus = .drank,
    drankAt: Date = Date(timeIntervalSince1970: 1_720_000_000),
    price: Double? = 2,
    caffeine: Int? = 100,
    editionNames: [String] = []
  ) -> BrandStatisticsRecordSnapshot {
    BrandStatisticsRecordSnapshot(
      brandID: brandID,
      backupID: UUID(),
      catalogueDrinkID: nil,
      name: name,
      status: status,
      rating: 4,
      isFavourite: false,
      dateAdded: drankAt,
      dateBought: drankAt,
      dateDrank: status == .drank ? drankAt : nil,
      price: price,
      caffeineMilligrams: caffeine,
      taurineMilligrams: nil,
      sugarGrams: nil,
      sizeMillilitres: 500,
      editionNames: editionNames,
      flavourNames: [],
      specialNames: [],
      moodNames: [],
      occasionNames: []
    )
  }
}
