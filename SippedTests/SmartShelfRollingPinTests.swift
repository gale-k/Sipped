import SwiftData
import XCTest

@testable import Sipped

@MainActor
final class SmartShelfRollingPinTests: XCTestCase {
  private func context(_ text: String, zone: String = "Europe/London",
                       identifier: Calendar.Identifier = .gregorian) throws -> SmartShelfDateContext {
    var calendar = Calendar(identifier: identifier)
    calendar.timeZone = try XCTUnwrap(TimeZone(identifier: zone))
    return SmartShelfDateContext(now: try XCTUnwrap(ISO8601DateFormatter().date(from: text)), calendar: calendar)
  }

  private func shelf(_ name: String = "Same name", rule: SmartShelfDateRule? = .today,
                     scope: BrandScope = .allEnabled) throws -> SmartShelfDefinition {
    var recipe = SmartShelfCriteria(scope: scope, query: "")
    recipe.rollingDateRule = rule
    return SmartShelfDefinition(id: UUID(), name: name, order: 0, criteriaData: try recipe.encoded())
  }

  private func container() throws -> ModelContainer {
    try SippedStoreConfiguration.makeV10TestContainer()
  }

  func testCalendarDayWindowsCoverLeapYearMidnightMonthAndYearBoundaries() throws {
    for (before, after) in [
      ("2024-02-28T23:59:59Z", "2024-02-29T00:00:00Z"),
      ("2024-02-29T23:59:59Z", "2024-03-01T00:00:00Z"),
      ("2025-12-31T23:59:59Z", "2026-01-01T00:00:00Z")
    ] {
      let first = try context(before)
      let next = try context(after)
      let today = try XCTUnwrap(first.window(for: .today))
      XCTAssertEqual(today.end, next.window(for: .today)?.start)
      XCTAssertTrue(today.contains(first.now))
      XCTAssertFalse(today.contains(next.now))
      let thirty = try XCTUnwrap(next.window(for: .last30Days))
      XCTAssertEqual(next.calendar.dateComponents([.day], from: thirty.start, to: thirty.end).day, 30)
      let month = try XCTUnwrap(next.window(for: .thisMonth))
      XCTAssertEqual(next.calendar.component(.day, from: month.start), 1)
      XCTAssertEqual(next.calendar.component(.day, from: month.end), 1)
      XCTAssertTrue(month.contains(next.now))
    }
    let leap = try context("2024-02-29T12:00:00Z")
    let month = try XCTUnwrap(leap.window(for: .thisMonth))
    XCTAssertEqual(leap.calendar.dateComponents([.day], from: month.start, to: month.end).day, 29)
  }

  func testDSTUsesCalendarDaysRatherThanFixedHours() throws {
    for (instant, hours) in [("2026-03-29T12:00:00Z", 23.0), ("2026-10-25T12:00:00Z", 25.0)] {
      let dates = try context(instant)
      let today = try XCTUnwrap(dates.window(for: .today))
      XCTAssertEqual(today.end.timeIntervalSince(today.start) / 3600, hours)
      let thirty = try XCTUnwrap(dates.window(for: .last30Days))
      XCTAssertEqual(dates.calendar.dateComponents([.day], from: thirty.start, to: thirty.end).day, 30)
      XCTAssertNotEqual(thirty.end.timeIntervalSince(thirty.start), 720 * 3600)
    }
  }

  func testTimeZoneAndCalendarChangesResolveNewWindowsWithoutChangingRecipe() throws {
    let london = try context("2026-01-01T00:30:00Z")
    let losAngeles = try context("2026-01-01T00:30:00Z", zone: "America/Los_Angeles")
    XCTAssertNotEqual(london.window(for: .today), losAngeles.window(for: .today))
    let hebrew = try context("2026-01-01T00:30:00Z", identifier: .hebrew)
    XCTAssertNotEqual(london.window(for: .thisMonth), hebrew.window(for: .thisMonth))
    let saved = try shelf()
    let bytes = saved.criteriaData
    for dates in [london, losAngeles, hebrew] {
      let recipe = try XCTUnwrap(saved.criteria)
      XCTAssertEqual(recipe.scalarFilter.rollingDateRule, .today)
      XCTAssertNotNil(dates.window(for: .today))
    }
    XCTAssertEqual(saved.criteriaData, bytes)
  }

  func testLegacyAbsoluteCriteriaAndAbsentPinsDecodeUnchanged() throws {
    var legacy = SmartShelfCriteria(scope: .allEnabled, query: "old")
    legacy.version = 1
    legacy.dateDrankAfter = Date(timeIntervalSince1970: 100)
    legacy.dateDrankBefore = Date(timeIntervalSince1970: 200)
    XCTAssertEqual(try SmartShelfCriteria.decode(legacy.encoded()), legacy)
    XCTAssertNil(try SmartShelfCriteria.decode(legacy.encoded()).rollingDateRule)
    var definition = try shelf(rule: nil)
    definition.criteriaData = try legacy.encoded()
    let decoded = try JSONDecoder().decode(SmartShelfDefinition.self, from: definition.encoded())
    XCTAssertNil(decoded.fridgePinOrder)
    XCTAssertEqual(decoded.criteria, legacy)
    let environment = SmartShelfReferenceEnvironment(preferences: .legacySeedDocument(), tags: [], contexts: [],
      variants: [], catalogueFacts: [], catalogueBrandIDs: [], wishlistEnabled: true)
    XCTAssertTrue(environment.summary(legacy).contains("Custom dates"))
    XCTAssertTrue(environment.summary(SmartShelfCriteria(scope: .allEnabled, query: "")).contains("Any time"))
    for rule in SmartShelfDateRule.allCases {
      let definition = try shelf(rule: rule)
      XCTAssertEqual(try SmartShelfCriteria.decode(definition.criteriaData).rollingDateRule, rule)
    }
    // Mutually exclusive representations and v1 payloads with v2 rules fail visibly.
    legacy.rollingDateRule = .today
    XCTAssertThrowsError(try legacy.encoded())
    legacy.version = 2
    XCTAssertThrowsError(try legacy.encoded())
  }

  func testRollingFilterUsesOnlyConsumptionDateAndExactExclusiveEnd() throws {
    let dates = try context("2026-11-06T15:00:00Z")
    let window = try XCTUnwrap(dates.window(for: .today))
    let datesToTest: [Date?] = [nil, window.start.addingTimeInterval(-1), window.start,
      window.end.addingTimeInterval(-1), window.end]
    let records = datesToTest.map {
      BrandCollectionRecordSnapshot(brandID: .monsterEnergy, backupID: UUID(), name: "Can",
        status: .drank, dateAdded: dates.now, dateDrank: $0)
    }
    let overlay = BrandCollectionOverlayBuilder.build(scope: .allEnabled,
      preferences: .legacySeedDocument(), records: records, cataloguePacks: [:])
    let filter = BrandCollectionFilter(rollingDateRule: .today)
    XCTAssertEqual(filter.apply(to: overlay.entries, dates: dates).count, 2)
    XCTAssertEqual(filter.activeFilterCount, 1)
    XCTAssertTrue(filter.isActive)
    let invalid = SmartShelfDateContext(now: Date(timeIntervalSince1970: .infinity), calendar: dates.calendar)
    XCTAssertTrue(filter.apply(to: overlay.entries, dates: invalid).isEmpty)
  }

  func testFiveThousandRecordsReuseComponentsAndInvalidateOnlyResolvedWindows() async throws {
    let dates = try context("2026-11-06T15:00:00Z")
    let next = try context("2026-11-07T00:00:00Z")
    let start = try XCTUnwrap(dates.window(for: .today)).start
    let records = (0..<5_000).map { index in
      BrandCollectionRecordSnapshot(brandID: .monsterEnergy, backupID: UUID(), name: "Can \(index)",
        status: .drank, dateDrank: start.addingTimeInterval(Double(index % 60) * -86400))
    }
    let repository = BrandCollectionResultsRepository()
    let filter = BrandCollectionFilter(rollingDateRule: .last30Days)
    func evaluate(_ dates: SmartShelfDateContext) async -> BrandCollectionComputedResults {
      await repository.results(scope: .allEnabled, preferences: .legacySeedDocument(), records: records,
        cataloguePacks: [:], catalogueErrorsByBrand: [:], filter: filter, searchText: "",
        preservesCriteria: true, dates: dates)
    }
    let initial = await evaluate(dates)
    XCTAssertFalse(initial.wasCacheHit)
    for _ in 0..<8 {
      let repeated = await evaluate(dates)
      XCTAssertTrue(repeated.wasCacheHit)
      XCTAssertEqual(repeated.visibleEntries.count, initial.visibleEntries.count)
    }
    let advanced = await evaluate(next)
    XCTAssertFalse(advanced.wasCacheHit)
    XCTAssertLessThan(advanced.visibleEntries.count, initial.visibleEntries.count)
    let builds = await repository.buildCount(for: .monsterEnergy)
    XCTAssertEqual(builds, 1)
    print("5,000-record rolling evaluation: initial \(initial.calculationMilliseconds) ms; rollover \(advanced.calculationMilliseconds) ms")
    XCTAssertLessThan(initial.calculationMilliseconds, 2_000)
    XCTAssertLessThan(advanced.calculationMilliseconds, 2_000)
  }

  func testPinReorderRenameUnpinAndTombstonePreserveLatestDefinitions() throws {
    let container = try container()
    let context = container.mainContext
    let first = try shelf()
    let second = try shelf()
    try SmartShelfStore.save(first, in: context)
    try SmartShelfStore.save(second, in: context)
    try SmartShelfStore.setPinned(true, shelfID: first.id, in: context)
    try SmartShelfStore.setPinned(true, shelfID: second.id, in: context)
    func rows() throws -> [SmartShelfMutationValue] { try SmartShelfStore.rows(in: ModelContext(container)) }
    XCTAssertEqual(SmartShelfMerge.pinnedShelves(try rows()).map(\.id), [first.id, second.id])
    var renamed = try XCTUnwrap(SmartShelfMerge.pinnedShelves(try rows()).first)
    renamed.name = "Latest name"
    try SmartShelfStore.save(renamed, in: context)
    try SmartShelfStore.reorderPins([second.id, first.id], in: context)
    let pins = SmartShelfMerge.pinnedShelves(try rows())
    XCTAssertEqual(pins.map(\.id), [second.id, first.id])
    XCTAssertEqual(pins.last?.name, "Latest name")
    XCTAssertEqual(pins.map(\.order), [0, 0])
    let history = try rows()
    XCTAssertEqual(SmartShelfMerge.pinnedShelves(history.reversed()), pins)
    try SmartShelfStore.setPinned(false, shelfID: first.id, in: context)
    XCTAssertEqual(SmartShelfMerge.shelves(try rows()).count, 2)
    XCTAssertEqual(SmartShelfMerge.pinnedShelves(try rows()).map(\.id), [second.id])
    try SmartShelfStore.save(second, deleted: true, in: context)
    XCTAssertTrue(SmartShelfMerge.pinnedShelves(try rows()).isEmpty)
    XCTAssertThrowsError(try SmartShelfStore.setPinned(true, shelfID: second.id, in: context))
    // A higher-generation offline pin edit cannot resurrect a confirmed deletion.
    let stale = try SmartShelfMutationValue(shelfID: second.id, generation: 999,
      definitionData: pins[0].encoded()).validated()
    XCTAssertTrue(SmartShelfMerge.pinnedShelves(try rows() + [stale]).isEmpty)
  }

  func testPinsRoundTripThroughV19BackupAndManagedCopyWithScopeProjection() throws {
    let source = try container()
    let definition = try shelf(scope: .brand(.monsterEnergy))
    try SmartShelfStore.save(definition, in: source.mainContext)
    try SmartShelfStore.setPinned(true, shelfID: definition.id, in: source.mainContext)
    let history = try SmartShelfStore.rows(in: ModelContext(source))
    let rows = SmartShelfMerge.winners(history)
    let scope = BackupExportScope(kind: .selectedBrand, selectedBrandIDRaw: BrandID.monsterEnergy.rawValue)
    XCTAssertEqual(SmartShelfBackup.projected(rows, scope: scope), rows)
    let destination = try container()
    // Codable backup payload and normal restore preserve the pin without a new source of truth.
    let restored = try JSONDecoder().decode([SmartShelfMutationValue].self, from: JSONEncoder().encode(rows))
    try SmartShelfBackup.validate(restored, version: 19, scope: scope)
    try SmartShelfBackup.restore(restored, in: destination.mainContext)
    try destination.mainContext.save()
    XCTAssertEqual(SmartShelfMerge.pinnedShelves(try SmartShelfStore.rows(in: ModelContext(destination))),
      SmartShelfMerge.pinnedShelves(rows))
    try SmartShelfBackup.restore(nil, in: destination.mainContext)
    XCTAssertEqual(SmartShelfMerge.pinnedShelves(try SmartShelfStore.rows(in: destination.mainContext)).count, 1)
    let copy = try XCTUnwrap(SippedV10SmartShelfAdoptionSnapshot.capture(from: source))
    XCTAssertEqual(Set(copy.rows.map(\.id)), Set(history.map(\.id)))
  }

  func testPinLimitUnknownRecipesHydrationAndStaleEditsFailClosed() throws {
    let container = try container()
    let context = container.mainContext
    for _ in 0..<SmartShelfStore.maximumLocalPins {
      let definition = try shelf()
      try SmartShelfStore.save(definition, in: context)
      try SmartShelfStore.setPinned(true, shelfID: definition.id, in: context)
    }
    var future = try shelf()
    var recipe = SmartShelfCriteria(scope: .allEnabled, query: "")
    recipe.version = 999
    future.criteriaData = try JSONEncoder().encode(recipe)
    try SmartShelfStore.save(future, in: context)
    XCTAssertThrowsError(try SmartShelfStore.setPinned(true, shelfID: future.id, in: context))
    let first = try XCTUnwrap(SmartShelfMerge.pinnedShelves(try SmartShelfStore.rows(in: context)).first)
    try SmartShelfStore.setPinned(false, shelfID: first.id, in: context)
    try SmartShelfStore.setPinned(true, shelfID: future.id, in: context)
    let session = SmartShelfSession()
    session.requestedShelfID = UUID()
    let environment = SmartShelfReferenceEnvironment(preferences: .legacySeedDocument(), tags: [], contexts: [],
      variants: [], catalogueFacts: [], catalogueBrandIDs: [], wishlistEnabled: true)
    XCTAssertTrue(session.isActive)
    XCTAssertFalse(session.issues(environment: environment, rows: []).isEmpty)
    let row = try XCTUnwrap(SmartShelfMerge.winners(try SmartShelfStore.rows(in: context)).first { $0.shelfID == future.id })
    session.apply(row)
    XCTAssertNil(session.working)
    XCTAssertFalse(session.issues(environment: environment, rows: [row]).isEmpty)
    XCTAssertEqual(row.definition?.criteriaData, future.criteriaData)
  }
}
