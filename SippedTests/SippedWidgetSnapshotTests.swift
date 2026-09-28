import SwiftData
import XCTest

@testable import Sipped

final class SippedWidgetSnapshotTests: XCTestCase {
  private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    return calendar
  }()

  func testBuilderUsesStatsSemanticsAndExcludesDisabledBrandsFromAllEnabled() throws {
    let now = try date(2026, 8, 15)
    let older = try date(2026, 6, 10)
    let enabledID = BrandID(rawValue: "enabled-brand")
    let disabledID = BrandID(rawValue: "disabled-brand")
    let preferences = BrandPreferencesDocument(brands: [
      preference(id: enabledID, name: "Enabled", order: 0, theme: .berry),
      preference(id: disabledID, name: "Disabled", order: 1, isEnabled: false),
    ])
    let enabledRecords = [
      record("a", brandID: enabledID, name: "Latest", logged: true, rating: 4, favourite: true, date: now),
      record("b", brandID: enabledID, name: "Older", logged: true, rating: 2, date: older),
      record("c", brandID: enabledID, name: "Tracked", logged: false, favourite: true),
    ]
    let disabledRecord = record(
      "d",
      brandID: disabledID,
      name: "Excluded",
      logged: true,
      rating: 5,
      favourite: true,
      date: now
    )

    let snapshot = SippedWidgetSnapshotBuilder.make(
      records: enabledRecords + [disabledRecord],
      preferences: preferences,
      themeMode: .perBrand,
      globalThemeID: .classic,
      now: now,
      calendar: calendar
    )
    let metrics = snapshot.allEnabledMetrics

    XCTAssertEqual(metrics.trackedCount, 3)
    XCTAssertEqual(metrics.loggedCount, 2)
    XCTAssertEqual(metrics.favouriteCount, 2)
    XCTAssertEqual(metrics.averageRating, 3)
    XCTAssertEqual(metrics.loggedThisMonthCount, 1)
    XCTAssertEqual(metrics.recentDrink, SippedWidgetRecentDrink(name: "Latest", date: now))
    XCTAssertEqual(snapshot.brands.map(\.id), [enabledID.rawValue, disabledID.rawValue])
    XCTAssertEqual(snapshot.brands[0].accentHex, "#C72961")
    XCTAssertEqual(snapshot.brands[0].metrics, metrics)
    XCTAssertNil(snapshot.brands[1].metrics)

    // Compare the widget projection directly with both all-time and current-month Stats results.
    let statsRecords = [
      statisticsRecord("a", brandID: enabledID, name: "Latest", status: .drank, rating: 4, favourite: true, date: now),
      statisticsRecord("b", brandID: enabledID, name: "Older", status: .drank, rating: 2, date: older),
      statisticsRecord("c", brandID: enabledID, name: "Tracked", status: .bought, rating: 0, favourite: true, date: nil),
    ]
    let allTime = BrandStatisticsCalculator.calculateBrandSummary(
      brandID: enabledID,
      records: statsRecords,
      timeRange: .allTime,
      calendar: calendar,
      now: now,
      expeditionProgress: nil
    )
    let month = BrandStatisticsCalculator.calculateBrandSummary(
      brandID: enabledID,
      records: statsRecords,
      timeRange: .month(year: 2026, month: 8),
      calendar: calendar,
      now: now,
      expeditionProgress: nil
    )
    XCTAssertEqual(metrics.trackedCount, allTime.trackedCount)
    XCTAssertEqual(metrics.loggedCount, allTime.drankCount)
    XCTAssertEqual(metrics.favouriteCount, allTime.favouriteCount)
    XCTAssertEqual(metrics.averageRating, allTime.averageRating)
    XCTAssertEqual(metrics.recentDrink?.date, allTime.recentActivityDate)
    XCTAssertEqual(metrics.loggedThisMonthCount, month.drankCount)
  }

  func testNavigationOnlyPreferencesLeaveWidgetSnapshotUnchanged() throws {
    let now = try date(2026, 9, 26)
    let brandID = BrandID(rawValue: "widget-brand")
    var preferences = BrandPreferencesDocument(brands: [
      preference(id: brandID, name: "Before", order: 0)
    ])
    let records = [record("a", brandID: brandID, name: "Drink", logged: true, date: now)]
    func snapshot(_ document: BrandPreferencesDocument) -> SippedWidgetSnapshot {
      SippedWidgetSnapshotBuilder.make(records: records, preferences: document,
        themeMode: .perBrand, globalThemeID: .classic, now: now, calendar: calendar)
    }
    let initial = snapshot(preferences)
    let widgetPreferences = preferences.brands
    preferences.recordNavigationSnapshot(AppNavigationSnapshot(selectedTab: .home,
      scope: .brand(brandID), path: [.brandCollection(brandID)]))
    XCTAssertEqual(preferences.brands, widgetPreferences)
    XCTAssertEqual(snapshot(preferences), initial)
    // Actual brand content remains an input and still requires a fresh widget projection.
    preferences.brands[0].displayName = "After"
    XCTAssertNotEqual(preferences.brands, widgetPreferences)
    XCTAssertNotEqual(snapshot(preferences), initial)
  }

  func testResolverDistinguishesConfirmedZeroFromMissingStaleAndUnavailableData() throws {
    let now = try date(2026, 8, 15)
    let brand = SippedWidgetBrandSnapshot(
      id: "zero-brand",
      displayName: "Zero Brand",
      isEnabled: true,
      isAvailable: true,
      accentHex: "#33D161",
      metrics: .zero
    )
    let snapshot = SippedWidgetSnapshot(
      generatedAt: now,
      monthIdentifier: "2026-08",
      globalAccentHex: "#33D161",
      allEnabledMetrics: .zero,
      brands: [brand]
    )

    XCTAssertEqual(
      SippedWidgetSnapshotResolver.resolve(
        scopeID: SippedWidgetScopeID.allEnabled,
        loadResult: .available(snapshot),
        now: now,
        calendar: calendar
      ),
      .ready(
        SippedWidgetResolvedContent(
          scopeID: SippedWidgetScopeID.allEnabled,
          title: "All Enabled",
          metrics: .zero,
          accentHex: "#33D161"
        )
      )
    )
    XCTAssertEqual(
      SippedWidgetSnapshotResolver.resolve(
        scopeID: SippedWidgetScopeID.allEnabled,
        loadResult: .missing,
        now: now,
        calendar: calendar
      ),
      .unavailableData
    )
    XCTAssertEqual(
      SippedWidgetSnapshotResolver.resolve(
        scopeID: SippedWidgetScopeID.allEnabled,
        loadResult: .available(snapshot),
        now: now.addingTimeInterval(SippedWidgetSnapshotResolver.maximumAge + 1),
        calendar: calendar
      ),
      .staleData
    )
    XCTAssertEqual(
      SippedWidgetSnapshotResolver.resolve(
        scopeID: SippedWidgetScopeID.brand("removed-brand"),
        loadResult: .available(snapshot),
        now: now,
        calendar: calendar
      ),
      .unavailableBrand(nil)
    )
  }

  func testResolverClearsOnlyCurrentMonthAtMonthRollover() throws {
    let generated = try date(2026, 8, 31)
    let september = try date(2026, 9, 1)
    let metrics = SippedWidgetMetrics(
      trackedCount: 8,
      loggedCount: 6,
      favouriteCount: 2,
      averageRating: 4,
      loggedThisMonthCount: 3,
      recentDrink: SippedWidgetRecentDrink(name: "August", date: generated)
    )
    let snapshot = SippedWidgetSnapshot(
      generatedAt: generated,
      monthIdentifier: "2026-08",
      globalAccentHex: "#33D161",
      allEnabledMetrics: metrics,
      brands: [
        SippedWidgetBrandSnapshot(
          id: "brand",
          displayName: "Brand",
          isEnabled: true,
          isAvailable: true,
          accentHex: "#33D161",
          metrics: metrics
        )
      ]
    )
    let state = SippedWidgetSnapshotResolver.resolve(
      scopeID: SippedWidgetScopeID.allEnabled,
      loadResult: .available(snapshot),
      now: september,
      calendar: calendar
    )
    guard case .ready(let content) = state else {
      return XCTFail("Expected valid all-enabled content after month rollover.")
    }
    XCTAssertEqual(content.metrics.loggedCount, 6)
    XCTAssertEqual(content.metrics.loggedThisMonthCount, 0)
    XCTAssertEqual(content.metrics.recentDrink?.name, "August")
  }

  func testSnapshotStoreRoundTripsAndFailsClosedForCorruptAndFutureDocuments() throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("SippedWidgetSnapshotTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let fileURL = directory.appendingPathComponent("snapshot.json")
    let store = SippedWidgetSnapshotStore(fileURL: fileURL)
    let snapshot = SippedWidgetSnapshot(
      generatedAt: try date(2026, 8, 15),
      monthIdentifier: "2026-08",
      globalAccentHex: "#33D161",
      allEnabledMetrics: .zero,
      brands: []
    )

    XCTAssertTrue(try store.write(snapshot))
    XCTAssertEqual(store.load(), .available(snapshot))
    try Data("not-json".utf8).write(to: fileURL, options: .atomic)
    XCTAssertEqual(store.load(), .corrupt)

    let future = SippedWidgetSnapshot(
      formatVersion: 99,
      generatedAt: snapshot.generatedAt,
      monthIdentifier: snapshot.monthIdentifier,
      globalAccentHex: snapshot.globalAccentHex,
      allEnabledMetrics: snapshot.allEnabledMetrics,
      brands: snapshot.brands
    )
    XCTAssertTrue(try store.write(future))
    XCTAssertEqual(store.load(), .unsupportedVersion)
  }

  func testDeepLinksPreserveExplicitScopeAndVersionedDestinations() {
    XCTAssertEqual(
      SippedWidgetDeepLink.url(for: .newDrink, scopeID: SippedWidgetScopeID.allEnabled)?.absoluteString,
      "sipped://v1/global/new-drink"
    )
    XCTAssertEqual(
      SippedWidgetDeepLink.url(
        for: .timeline,
        scopeID: SippedWidgetScopeID.brand("red-bull")
      )?.absoluteString,
      "sipped://v1/brand/red-bull/log"
    )
    XCTAssertEqual(
      SippedWidgetDeepLink.url(
        for: .stats,
        scopeID: SippedWidgetScopeID.brand("red-bull")
      )?.absoluteString,
      "sipped://v1/brand/red-bull/stats"
    )
  }

  func testNewDrinkPolicyUsesStableConfiguredBrandAndDeterministicAllEnabledOrder() throws {
    let first = BrandID(rawValue: "first-brand")
    let second = BrandID(rawValue: "second-brand")
    let disabled = BrandID(rawValue: "disabled-brand")
    let preferences = BrandPreferencesDocument(brands: [
      preference(id: second, name: "Second", order: 1),
      preference(id: disabled, name: "Disabled", order: 2, isEnabled: false),
      preference(id: first, name: "First", order: 0),
    ])

    let all = try XCTUnwrap(NewDrinkBrandPolicy.request(for: .allEnabled, preferences: preferences))
    XCTAssertEqual(all.brandID, first)
    XCTAssertEqual(all.selectableBrandIDs, [first, second])

    let specific = try XCTUnwrap(
      NewDrinkBrandPolicy.request(for: .brand(second), preferences: preferences)
    )
    XCTAssertEqual(specific.brandID, second)
    XCTAssertEqual(specific.selectableBrandIDs, [second])
    XCTAssertNil(NewDrinkBrandPolicy.request(for: .brand(disabled), preferences: preferences))
  }

  private func preference(
    id: BrandID,
    name: String,
    order: Int,
    isEnabled: Bool = true,
    theme: ThemeID? = nil
  ) -> BrandPreference {
    BrandPreference(
      brandIDRaw: id.rawValue,
      isEnabled: isEnabled,
      isVisibleInFridge: true,
      logicalOrder: order,
      selectedThemeRawID: theme?.rawValue,
      displayName: name
    )
  }

  private func record(
    _ id: String,
    brandID: BrandID,
    name: String,
    logged: Bool,
    rating: Double = 0,
    favourite: Bool = false,
    date: Date? = nil
  ) -> SippedWidgetRecordProjection {
    SippedWidgetRecordProjection(
      stableID: id,
      brandIDRaw: brandID.rawValue,
      name: name,
      isLogged: logged,
      rating: rating,
      isFavourite: favourite,
      dateDrank: date
    )
  }

  private func statisticsRecord(
    _ id: String,
    brandID: BrandID,
    name: String,
    status: CanStatus,
    rating: Double,
    favourite: Bool = false,
    date: Date?
  ) -> BrandStatisticsRecordSnapshot {
    BrandStatisticsRecordSnapshot(
      persistentModelID: nil,
      brandID: brandID,
      backupID: UUID(uuidString: "00000000-0000-4000-8000-\(id.padding(toLength: 12, withPad: "0", startingAt: 0))")!,
      catalogueDrinkID: nil,
      name: name,
      status: status,
      rating: rating,
      isFavourite: favourite,
      dateAdded: date ?? Date(timeIntervalSince1970: 0),
      dateBought: nil,
      dateDrank: date,
      price: nil,
      caffeineMilligrams: nil,
      taurineMilligrams: nil,
      sugarGrams: nil,
      sizeMillilitres: nil,
      editionNames: [],
      flavourNames: [],
      specialNames: [],
      moodNames: [],
      occasionNames: []
    )
  }

  private func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
    try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: day)))
  }
}
