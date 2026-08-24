import SwiftData
import XCTest
@testable import Sipped

@MainActor
final class StatsAnalysisPipelineTests: XCTestCase {
  nonisolated private static let allTagSelection = "All"
  private static let auroraID = BrandID(rawValue: "11111111-1111-4111-8111-111111111111")
  private static let summitID = BrandID(rawValue: "22222222-2222-4222-8222-222222222222")
  private static let dormantID = BrandID(rawValue: "99999999-9999-4999-8999-999999999999")

  func testCanonicalCalculatorPreservesScopesAndCombinedFilters() throws {
    let fixture = makeFixture()

    let aurora = calculate(fixture: fixture, scope: .brand(Self.auroraID))
    XCTAssertEqual(names(for: aurora.filteredCanIDs, in: fixture.cans), ["Aurora Drank", "Aurora Bought"])
    XCTAssertEqual(aurora.flavourNames, ["Berry", "Citrus"])
    XCTAssertEqual(aurora.editionNames, ["Reserve"])
    XCTAssertEqual(aurora.specialNames, ["Limited"])
    XCTAssertEqual(aurora.drankCount, 1)
    XCTAssertEqual(aurora.boughtCount, 1)
    XCTAssertEqual(aurora.wishlistCount, 0)
    XCTAssertEqual(aurora.totalCaffeineMilligrams, 80)
    XCTAssertEqual(aurora.totalTaurineMilligrams, 1_000)
    XCTAssertEqual(aurora.totalSugarGrams, 25)
    XCTAssertEqual(aurora.totalEstimatedSpend, 4, accuracy: 0.001)

    let allEnabled = calculate(fixture: fixture, scope: .allEnabled)
    XCTAssertEqual(
      Set(names(for: allEnabled.filteredCanIDs, in: fixture.cans)),
      ["Aurora Drank", "Aurora Bought", "Summit Drank"]
    )
    XCTAssertEqual(
      allEnabled.flavourNames,
      ["Aurora Energy · Berry", "Aurora Energy · Citrus", "Summit Charge · Citrus"]
    )
    XCTAssertEqual(allEnabled.drankCount, 2)
    XCTAssertEqual(allEnabled.boughtCount, 1)
    XCTAssertEqual(allEnabled.wishlistCount, 0)

    let includingDisabled = calculate(fixture: fixture, scope: .allIncludingDisabled)
    XCTAssertEqual(includingDisabled.filteredCanIDs.count, 4)
    XCTAssertEqual(includingDisabled.wishlistCount, 1)
    XCTAssertTrue(includingDisabled.flavourNames.contains("Dormant Charge · Herbal"))

    let wishlistHidden = calculate(
      fixture: fixture,
      scope: .allIncludingDisabled,
      wishlistFeaturesEnabled: false
    )
    XCTAssertEqual(wishlistHidden.filteredCanIDs.count, 3)
    XCTAssertEqual(wishlistHidden.wishlistCount, 0)

    let combinedFilters = calculate(
      fixture: fixture,
      scope: .allEnabled,
      selectedStatus: .drank,
      selectedEditionName: "Aurora Energy · Reserve",
      selectedSpecialName: "Limited",
      selectedFlavourName: "Aurora Energy · Citrus"
    )
    XCTAssertEqual(names(for: combinedFilters.filteredCanIDs, in: fixture.cans), ["Aurora Drank"])
    XCTAssertEqual(combinedFilters.drankCount, 1)
    XCTAssertEqual(combinedFilters.boughtCount, 0)
    XCTAssertEqual(combinedFilters.wishlistCount, 0)
    XCTAssertEqual(combinedFilters.flavourTagCount, 1)
    XCTAssertEqual(combinedFilters.editionTagCount, 1)
    XCTAssertEqual(combinedFilters.specialTagCount, 1)
    XCTAssertEqual(combinedFilters.totalCaffeineMilligrams, 80)
    XCTAssertEqual(combinedFilters.totalTaurineMilligrams, 1_000)
    XCTAssertEqual(combinedFilters.totalSugarGrams, 25)
    XCTAssertEqual(combinedFilters.totalEstimatedSpend, 2.5, accuracy: 0.001)
    XCTAssertEqual(combinedFilters.statusBreakdown.first { $0.status == .drank }?.count, 1)
    XCTAssertEqual(combinedFilters.ratingHistogram.first { $0.rating == 4 }?.count, 1)
    XCTAssertEqual(combinedFilters.contextInsights.topMood?.name, "Focused")
    XCTAssertEqual(combinedFilters.contextInsights.topOccasion?.name, "Testing")
  }

  func testPersistentColdCalculationThenUnchangedUpdateReusesCachedOutput() async throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = ModelContext(container)
    let fixture = makeFixture()

    // Insert both relationship ends explicitly so the test exercises the same V4 SwiftData models
    // that Stats reads on a device, rather than relying on transient model-only fixtures.
    fixture.tags.forEach(context.insert)
    fixture.cans.forEach(context.insert)
    try context.save()

    let allCans = try context.fetch(FetchDescriptor<Can>()).sorted { $0.name < $1.name }
    let allTags = try context.fetch(FetchDescriptor<Tag>()).sorted { lhs, rhs in
      if lhs.kindRaw != rhs.kindRaw { return lhs.kindRaw < rhs.kindRaw }
      return lhs.name < rhs.name
    }
    let scope = BrandScope.allEnabled
    let scopedCans = scopedCans(
      allCans,
      scope: scope,
      preferences: fixture.preferences,
      wishlistFeaturesEnabled: true
    )
    let scopedTags = scopedTags(allTags, scope: scope, preferences: fixture.preferences)
    let results = StatsDerivedResults()
    let request = makeRequest(
      scope: scope,
      sourceRevision: results.sourceRevision(cans: scopedCans, tags: scopedTags)
    )
    let input = makeInput(
      request: request,
      cans: scopedCans,
      tags: scopedTags,
      brandNames: fixture.brandNames
    )
    let canonical = StatsAnalysisCalculator.calculate(input)

    await results.update(
      request: request,
      scopedCans: scopedCans,
      scopedTags: scopedTags,
      allCans: allCans,
      allTags: allTags,
      brandNames: fixture.brandNames,
      allTagSelection: Self.allTagSelection
    )

    let coldSnapshot = try XCTUnwrap(results.snapshot)
    XCTAssertEqual(results.calculationCount, 1)
    XCTAssertEqual(results.cacheHitCount, 0)
    XCTAssertFalse(coldSnapshot.wasCacheHit)
    XCTAssertGreaterThanOrEqual(coldSnapshot.sourceCaptureMilliseconds, 0)
    XCTAssertGreaterThanOrEqual(coldSnapshot.analysisMilliseconds, 0)
    assertSnapshot(coldSnapshot, matches: canonical)

    // Exercise the explicit teardown path: ordinary tab switches now retain the publication, but a
    // caller that abandons it must not erase the mounted view's last frame or immutable cache entry.
    results.deactivatePresentation()
    XCTAssertNil(results.snapshot)
    XCTAssertEqual(
      StatsView.resolvedPresentationSnapshot(
        activeRequest: request,
        publishedSnapshot: results.snapshot,
        retainedSnapshot: coldSnapshot
      )?.request,
      request,
      "The mounted frame must keep its last complete cards after explicit store teardown."
    )
    let refreshingRequest = makeRequest(
      scope: scope,
      sourceRevision: request.sourceRevision,
      selectedStatus: .drank
    )
    XCTAssertEqual(
      StatsView.resolvedPresentationSnapshot(
        activeRequest: refreshingRequest,
        publishedSnapshot: results.snapshot,
        retainedSnapshot: coldSnapshot
      )?.request,
      request,
      "A replacement request must keep the complete previous frame instead of showing cold loading."
    )
    await results.update(
      request: request,
      scopedCans: scopedCans,
      scopedTags: scopedTags,
      allCans: allCans,
      allTags: allTags,
      brandNames: fixture.brandNames,
      allTagSelection: Self.allTagSelection
    )

    let cachedSnapshot = try XCTUnwrap(results.snapshot)
    XCTAssertEqual(results.calculationCount, 1, "An unchanged request must not recalculate Stats.")
    XCTAssertEqual(results.cacheHitCount, 1)
    XCTAssertTrue(cachedSnapshot.wasCacheHit)
    XCTAssertEqual(cachedSnapshot.analysisMilliseconds, 0)
    assertSnapshot(cachedSnapshot, matches: canonical)
  }

  func testBrandStatisticsTaskGateRejectsNilAndStaleMountTasks() {
    let current = makeBrandStatisticsRequest(recordsRevision: 1)
    let stale = makeBrandStatisticsRequest(recordsRevision: 0)

    // SwiftUI launches `.task(id:)` even for a nil optional ID. Neither that mount task nor a
    // cancelled task carrying an older identity may adopt the newly published current request.
    XCTAssertNil(BrandStatisticsTaskGate.acceptedRequest(captured: nil, current: current))
    XCTAssertNil(BrandStatisticsTaskGate.acceptedRequest(captured: stale, current: current))
    XCTAssertEqual(
      BrandStatisticsTaskGate.acceptedRequest(captured: current, current: current),
      current
    )
  }

  func testCoreAnalysisRequestIncludesCalendarZoneAndReferenceDay() {
    let london = makeRequest(scope: .allEnabled)
    let utc = makeRequest(scope: .allEnabled, timeZoneIdentifier: "UTC")
    let followingDay = makeRequest(
      scope: .allEnabled,
      calendarReferenceDate: Date(timeIntervalSince1970: 1_786_211_200)
    )

    // Calendar projections live in the cached output, so both dimensions must invalidate the key
    // even when collection membership and filters are unchanged.
    XCTAssertNotEqual(london, utc)
    XCTAssertNotEqual(london, followingDay)
  }

  func testRootBrandStatisticsCacheIsRequestExactAndBoundedLRU() {
    let results = StatsDerivedResults()
    let requests = (0...16).map { makeBrandStatisticsRequest(recordsRevision: $0) }

    for request in requests.prefix(16) {
      results.cacheBrandStatistics(makeBrandStatisticsResult(for: request), for: request)
    }
    // Touch the original oldest key so inserting a seventeenth entry must evict revision 1.
    XCTAssertNotNil(results.cachedBrandStatistics(for: requests[0]))
    results.cacheBrandStatistics(makeBrandStatisticsResult(for: requests[16]), for: requests[16])

    XCTAssertNotNil(results.cachedBrandStatistics(for: requests[0]))
    XCTAssertNil(results.cachedBrandStatistics(for: requests[1]))
    XCTAssertNotNil(results.cachedBrandStatistics(for: requests[16]))
    XCTAssertNil(
      results.cachedBrandStatistics(for: makeBrandStatisticsRequest(recordsRevision: 99)),
      "A changed source revision must never reuse a stale Scoped Overview value."
    )
    XCTAssertNil(
      results.cachedBrandStatistics(
        for: makeBrandStatisticsRequest(recordsRevision: 16, timeZoneIdentifier: "UTC")
      ),
      "A changed calendar or time zone must never reuse stale day and streak boundaries."
    )
  }

  func testTimelineRenderingProjectionIsBoundedAndPreservesExactEndpoints() {
    let points = (0..<1_000).map { index in
      GrowthPoint(
        id: "point-\(index)",
        date: Date(timeIntervalSince1970: Double(index * 86_400)),
        count: index + 1
      )
    }

    let sampled = StatsTimelineRenderer.sampledPoints(points)

    // Rendering is bounded to phone-resolution work, while the first and final values keep the
    // chart's exact date range and collection total. Source arrays remain untouched for selection.
    XCTAssertEqual(sampled.count, StatsTimelineRenderer.maximumPointsPerSeries)
    XCTAssertEqual(sampled.first, points.first)
    XCTAssertEqual(sampled.last, points.last)
    XCTAssertTrue(zip(sampled, sampled.dropFirst()).allSatisfy { pair in
      pair.0.count < pair.1.count
    })
    XCTAssertEqual(
      StatsTimelineRenderer.sampledPoints(Array(points.prefix(20))),
      Array(points.prefix(20)),
      "Small timelines should not lose any visible point."
    )
  }

  func testCalendarProjectionPrecomputesSelectableYearsAndUniqueDayMembership() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/London"))
    let referenceDate = try XCTUnwrap(
      calendar.date(from: DateComponents(year: 2026, month: 8, day: 8, hour: 12))
    )
    let sharedDay = try XCTUnwrap(
      calendar.date(from: DateComponents(year: 2026, month: 8, day: 3, hour: 18))
    )
    let historicalDay = try XCTUnwrap(
      calendar.date(from: DateComponents(year: 2024, month: 12, day: 31, hour: 22))
    )
    let fixture = makeFixture()
    let records = [
      StatsCalendarRecord(
        persistentModelID: fixture.cans[0].persistentModelID,
        date: sharedDay
      ),
      StatsCalendarRecord(
        persistentModelID: fixture.cans[1].persistentModelID,
        date: sharedDay
      ),
      StatsCalendarRecord(
        persistentModelID: fixture.cans[2].persistentModelID,
        date: historicalDay
      )
    ]

    let projections = StatsCalendarProjector.makeProjections(
      records: records,
      referenceDate: referenceDate,
      calendar: calendar
    )

    // Every year between the first drink and today remains selectable, including an empty year.
    XCTAssertEqual(projections.keys.sorted(), [2024, 2025, 2026])
    let current = try XCTUnwrap(projections[2026])
    let projectedSharedDay = try XCTUnwrap(
      current.weeks.flatMap(\.days).first {
        calendar.isDate($0.date, inSameDayAs: sharedDay)
      }
    )
    XCTAssertEqual(projectedSharedDay.count, 2)
    XCTAssertEqual(Set(projectedSharedDay.canIDs), Set(records.prefix(2).map(\.persistentModelID)))
    XCTAssertTrue(calendar.isDate(current.latestVisibleDay, inSameDayAs: referenceDate))

    let emptyYear = try XCTUnwrap(projections[2025])
    XCTAssertTrue(
      emptyYear.weeks
        .flatMap(\.days)
        .filter { $0.date >= emptyYear.yearStart }
        .allSatisfy { $0.count == 0 },
      "The leading Monday padding may retain a hidden prior-year count; 2025 itself stays empty."
    )
  }

  func testObservationInvalidatesOnlyTheMutatedBrandAndPreservesUnchangedScopeCache() async throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = ModelContext(container)
    let fixture = makeFixture()
    fixture.tags.forEach(context.insert)
    fixture.cans.forEach(context.insert)
    try context.save()

    let allCans = try context.fetch(FetchDescriptor<Can>()).sorted { $0.name < $1.name }
    let allTags = try context.fetch(FetchDescriptor<Tag>()).sorted { lhs, rhs in
      if lhs.kindRaw != rhs.kindRaw { return lhs.kindRaw < rhs.kindRaw }
      return lhs.name < rhs.name
    }
    let scope = BrandScope.brand(Self.auroraID)
    let auroraCans = scopedCans(
      allCans,
      scope: scope,
      preferences: fixture.preferences,
      wishlistFeaturesEnabled: true
    )
    let auroraTags = scopedTags(allTags, scope: scope, preferences: fixture.preferences)
    let results = StatsDerivedResults()
    let originalRequest = makeRequest(
      scope: scope,
      sourceRevision: results.sourceRevision(cans: auroraCans, tags: auroraTags)
    )

    // The cold Aurora calculation receives every model solely for observer installation. This is
    // what lets an off-scope Summit edit advance Summit's component without invalidating Aurora.
    await results.update(
      request: originalRequest,
      scopedCans: auroraCans,
      scopedTags: auroraTags,
      allCans: allCans,
      allTags: allTags,
      brandNames: fixture.brandNames,
      allTagSelection: Self.allTagSelection
    )
    XCTAssertEqual(results.calculationCount, 1)
    XCTAssertEqual(results.sourceCaptureCount, 1)
    XCTAssertEqual(results.observationInstallationCount, 1)

    await results.update(
      request: originalRequest,
      scopedCans: auroraCans,
      scopedTags: auroraTags,
      allCans: allCans,
      allTags: allTags,
      brandNames: fixture.brandNames,
      allTagSelection: Self.allTagSelection
    )
    XCTAssertEqual(results.cacheHitCount, 1)
    XCTAssertEqual(results.sourceCaptureCount, 1, "An unchanged cache hit must skip value capture.")
    XCTAssertEqual(
      results.observationInstallationCount,
      1,
      "Unchanged membership must reuse the installed observation chunks."
    )

    let initialAllRevision = results.sourceRevision(cans: allCans, tags: allTags)
    let initialAuroraComponent = try brandComponent(Self.auroraID, in: initialAllRevision)
    let initialSummitComponent = try brandComponent(Self.summitID, in: initialAllRevision)
    let summit = try XCTUnwrap(allCans.first { $0.resolvedBrandID == Self.summitID })
    summit.rating = 2.5
    let observedSummitRevision = await observedRevision(
      for: Self.summitID,
      in: results,
      atLeast: 1
    )
    XCTAssertEqual(observedSummitRevision, 1)

    let afterSummitRevision = results.sourceRevision(cans: allCans, tags: allTags)
    XCTAssertEqual(try brandComponent(Self.auroraID, in: afterSummitRevision), initialAuroraComponent)
    XCTAssertNotEqual(try brandComponent(Self.summitID, in: afterSummitRevision), initialSummitComponent)
    XCTAssertEqual(results.brandObservedRevisions[Self.auroraID, default: 0], 0)
    XCTAssertEqual(results.brandObservedRevisions[Self.summitID, default: 0], 1)

    // The chunk must already be rearmed when its first published revision wakes SwiftUI. A second
    // immediate Taste DNA-only mutation therefore cannot fall into an observation gap or leave the
    // profile cache stale while ordinary headline Stats values remain unchanged.
    summit.buyAgain = .yes
    let rearmedSummitRevision = await observedRevision(
      for: Self.summitID,
      in: results,
      atLeast: 2
    )
    XCTAssertEqual(rearmedSummitRevision, 2)
    let rearmedSummitSourceRevision = results.sourceRevision(cans: allCans, tags: allTags)

    let requestAfterSummit = makeRequest(
      scope: scope,
      sourceRevision: results.sourceRevision(cans: auroraCans, tags: auroraTags)
    )
    XCTAssertEqual(requestAfterSummit, originalRequest)
    await results.update(
      request: requestAfterSummit,
      scopedCans: auroraCans,
      scopedTags: auroraTags,
      allCans: allCans,
      allTags: allTags,
      brandNames: fixture.brandNames,
      allTagSelection: Self.allTagSelection
    )
    XCTAssertEqual(results.cacheHitCount, 2)
    XCTAssertEqual(results.calculationCount, 1)
    XCTAssertEqual(results.sourceCaptureCount, 1)
    XCTAssertEqual(results.observationInstallationCount, 1)

    let aurora = try XCTUnwrap(auroraCans.first { $0.name == "Aurora Drank" })
    aurora.rating = 4.5
    let observedAuroraRevision = await observedRevision(
      for: Self.auroraID,
      in: results,
      atLeast: 1
    )
    XCTAssertEqual(observedAuroraRevision, 1)

    let afterAuroraRevision = results.sourceRevision(cans: allCans, tags: allTags)
    XCTAssertNotEqual(try brandComponent(Self.auroraID, in: afterAuroraRevision), initialAuroraComponent)
    XCTAssertEqual(
      try brandComponent(Self.summitID, in: afterAuroraRevision),
      try brandComponent(Self.summitID, in: rearmedSummitSourceRevision)
    )
    let requestAfterAurora = makeRequest(
      scope: scope,
      sourceRevision: results.sourceRevision(cans: auroraCans, tags: auroraTags)
    )
    XCTAssertNotEqual(requestAfterAurora, originalRequest)

    await results.update(
      request: requestAfterAurora,
      scopedCans: auroraCans,
      scopedTags: auroraTags,
      allCans: allCans,
      allTags: allTags,
      brandNames: fixture.brandNames,
      allTagSelection: Self.allTagSelection
    )
    XCTAssertEqual(results.calculationCount, 2)
    XCTAssertEqual(results.sourceCaptureCount, 2)
    XCTAssertEqual(results.observationInstallationCount, 1)
    XCTAssertFalse(try XCTUnwrap(results.snapshot).wasCacheHit)
    XCTAssertEqual(results.snapshot?.ratingHistogram.first { $0.rating == 4.5 }?.count, 1)
  }

  func testMembershipDetectsPersistentRowReplacementWithTheSameSyncIdentity() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = ModelContext(container)
    let sharedSyncID = uuid("30000000-0000-4000-8000-000000000001")
    let original = Can(
      syncID: sharedSyncID,
      name: "Original Row",
      brandIDRaw: Self.auroraID.rawValue,
      status: .drank,
      dateAdded: date(day: 0),
      dateDrank: date(day: 1)
    )
    context.insert(original)
    try context.save()

    let results = StatsDerivedResults()
    let originalPersistentID = original.persistentModelID
    let originalRevision = results.sourceRevision(cans: [original], tags: [])
    context.delete(original)
    try context.save()

    let replacement = Can(
      syncID: sharedSyncID,
      name: "Recovered Replacement Row",
      brandIDRaw: Self.auroraID.rawValue,
      status: .drank,
      dateAdded: date(day: 0),
      dateDrank: date(day: 1)
    )
    context.insert(replacement)
    try context.save()
    let replacementRevision = results.sourceRevision(cans: [replacement], tags: [])

    // Sync identity and count deliberately match; the persistent fold is what prevents an output
    // containing the deleted row's PersistentIdentifier from being activated for its replacement.
    XCTAssertNotEqual(originalPersistentID, replacement.persistentModelID)
    XCTAssertNotEqual(originalRevision, replacementRevision)
  }

  private func brandComponent(
    _ brandID: BrandID,
    in revision: StatsSourceRevision,
    file: StaticString = #filePath,
    line: UInt = #line
  ) throws -> StatsBrandSourceRevision {
    try XCTUnwrap(
      revision.brands.first { $0.brandID == brandID },
      "Missing source component for \(brandID.rawValue)",
      file: file,
      line: line
    )
  }

  // Observation callbacks hop back to the main actor. A bounded yield loop makes the integration
  // assertion deterministic without introducing a wall-clock delay or exposing production hooks.
  private func observedRevision(
    for brandID: BrandID,
    in results: StatsDerivedResults,
    atLeast expected: UInt64
  ) async -> UInt64 {
    for _ in 0..<100 where results.brandObservedRevisions[brandID, default: 0] < expected {
      await Task.yield()
    }
    return results.brandObservedRevisions[brandID, default: 0]
  }

  private func makeBrandStatisticsRequest(
    recordsRevision: Int,
    timeZoneIdentifier: String = "Europe/London"
  ) -> BrandStatisticsRequestIdentity {
    BrandStatisticsRequestIdentity(
      scope: .allEnabled,
      timeRange: .allTime,
      filter: .all,
      recordsRevision: recordsRevision,
      preferencesRevision: 1,
      calendarIdentifier: "gregorian",
      timeZoneIdentifier: timeZoneIdentifier,
      firstWeekday: 2,
      minimumDaysInFirstWeek: 4
    )
  }

  private func makeBrandStatisticsResult(
    for request: BrandStatisticsRequestIdentity
  ) -> BrandStatisticsResult {
    // Empty summaries are sufficient here: this test proves exact cache identity and eviction,
    // while the repository's calculator tests own the contents of each aggregate value.
    BrandStatisticsResult(
      key: BrandStatisticsCacheKey(
        scope: request.scope,
        selectedBrandID: nil,
        includedBrandIDs: [Self.auroraID, Self.summitID],
        timeRange: request.timeRange,
        filter: request.filter,
        revision: BrandStatisticsDataRevision(
          records: request.recordsRevision,
          preferences: request.preferencesRevision
        ),
        calendarIdentifier: "gregorian",
        timeZoneIdentifier: "Europe/London",
        firstWeekday: 2,
        minimumDaysInFirstWeek: 4
      ),
      brandSummaries: []
    )
  }

  // This comparison covers every value projected into StatsSnapshot, proving that a cache hit does
  // not silently lose chart, context, completion, or navigation data from the cold calculation.
  private func assertSnapshot(
    _ snapshot: StatsSnapshot,
    matches output: StatsAnalysisOutput,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    XCTAssertEqual(snapshot.request, output.request, file: file, line: line)
    XCTAssertEqual(snapshot.scope, output.request.scope, file: file, line: line)
    XCTAssertEqual(snapshot.filteredCans.map(\.persistentModelID), output.filteredCanIDs, file: file, line: line)
    XCTAssertEqual(snapshot.drankCansForStats.map(\.persistentModelID), output.drankCanIDs, file: file, line: line)
    XCTAssertEqual(snapshot.flavourNames, output.flavourNames, file: file, line: line)
    XCTAssertEqual(snapshot.editionNames, output.editionNames, file: file, line: line)
    XCTAssertEqual(snapshot.specialNames, output.specialNames, file: file, line: line)
    XCTAssertEqual(snapshot.drankCount, output.drankCount, file: file, line: line)
    XCTAssertEqual(snapshot.boughtCount, output.boughtCount, file: file, line: line)
    XCTAssertEqual(snapshot.wishlistCount, output.wishlistCount, file: file, line: line)
    XCTAssertEqual(snapshot.flavourTagCount, output.flavourTagCount, file: file, line: line)
    XCTAssertEqual(snapshot.editionTagCount, output.editionTagCount, file: file, line: line)
    XCTAssertEqual(snapshot.specialTagCount, output.specialTagCount, file: file, line: line)
    XCTAssertEqual(snapshot.totalCaffeineMilligrams, output.totalCaffeineMilligrams, file: file, line: line)
    XCTAssertEqual(snapshot.totalTaurineMilligrams, output.totalTaurineMilligrams, file: file, line: line)
    XCTAssertEqual(snapshot.totalSugarGrams, output.totalSugarGrams, file: file, line: line)
    XCTAssertEqual(snapshot.totalEstimatedSpend, output.totalEstimatedSpend, accuracy: 0.001, file: file, line: line)
    XCTAssertEqual(snapshot.statusBreakdown, output.statusBreakdown, file: file, line: line)
    XCTAssertEqual(snapshot.flavourBreakdown, output.flavourBreakdown, file: file, line: line)
    XCTAssertEqual(snapshot.editionRatingBreakdown, output.editionRatingBreakdown, file: file, line: line)
    XCTAssertEqual(snapshot.flavourRatingBreakdown, output.flavourRatingBreakdown, file: file, line: line)
    XCTAssertEqual(snapshot.growthTimeline, output.growthTimeline, file: file, line: line)
    XCTAssertEqual(snapshot.drankGrowthTimeline, output.drankGrowthTimeline, file: file, line: line)
    XCTAssertEqual(snapshot.ratingHistogram, output.ratingHistogram, file: file, line: line)
    XCTAssertEqual(snapshot.ratingCalibration, output.ratingCalibration, file: file, line: line)
    XCTAssertEqual(snapshot.tasteEvolution, output.tasteEvolution, file: file, line: line)
    XCTAssertEqual(snapshot.editionCompletionRows, output.editionCompletionRows, file: file, line: line)
    XCTAssertEqual(snapshot.contextInsights, output.contextInsights, file: file, line: line)
    XCTAssertEqual(snapshot.tasteDNA, output.tasteDNA, file: file, line: line)
    XCTAssertEqual(snapshot.brandStatisticsRecords, output.brandStatisticsRecords, file: file, line: line)
  }

  // Production applies scope and the optional Wishlist feature before it captures value records.
  // Keeping that boundary in the helper makes each calculator assertion mirror StatsView exactly.
  private func calculate(
    fixture: Fixture,
    scope: BrandScope,
    wishlistFeaturesEnabled: Bool = true,
    selectedStatus: CanStatus? = nil,
    selectedEditionName: String = allTagSelection,
    selectedSpecialName: String = allTagSelection,
    selectedFlavourName: String = allTagSelection
  ) -> StatsAnalysisOutput {
    let cans = scopedCans(
      fixture.cans,
      scope: scope,
      preferences: fixture.preferences,
      wishlistFeaturesEnabled: wishlistFeaturesEnabled
    )
    let tags = scopedTags(fixture.tags, scope: scope, preferences: fixture.preferences)
    let request = makeRequest(
      scope: scope,
      wishlistFeaturesEnabled: wishlistFeaturesEnabled,
      selectedStatus: selectedStatus,
      selectedEditionName: selectedEditionName,
      selectedSpecialName: selectedSpecialName,
      selectedFlavourName: selectedFlavourName
    )
    return StatsAnalysisCalculator.calculate(
      makeInput(request: request, cans: cans, tags: tags, brandNames: fixture.brandNames)
    )
  }

  private func scopedCans(
    _ cans: [Can],
    scope: BrandScope,
    preferences: BrandPreferencesDocument,
    wishlistFeaturesEnabled: Bool
  ) -> [Can] {
    cans.filter {
      scope.includes(brandID: $0.resolvedBrandID, preferences: preferences)
        && WishlistFeatureVisibility.presents(
          status: $0.status,
          isEnabled: wishlistFeaturesEnabled
        )
    }
  }

  private func scopedTags(
    _ tags: [Tag],
    scope: BrandScope,
    preferences: BrandPreferencesDocument
  ) -> [Tag] {
    tags.filter { tag in
      if tag.kind == .special { return true }
      guard let brandID = tag.resolvedBrandID else { return false }
      return scope.includes(brandID: brandID, preferences: preferences)
    }
  }

  // The revision is intentionally empty in pure calculator cases: revisions select cached values,
  // while the scoped value records and selected filters determine the canonical calculation itself.
  private func makeRequest(
    scope: BrandScope,
    sourceRevision: StatsSourceRevision? = nil,
    wishlistFeaturesEnabled: Bool = true,
    selectedStatus: CanStatus? = nil,
    selectedEditionName: String = allTagSelection,
    selectedSpecialName: String = allTagSelection,
    selectedFlavourName: String = allTagSelection,
    timeZoneIdentifier: String = "Europe/London",
    calendarReferenceDate: Date = Date(timeIntervalSince1970: 1_786_124_800)
  ) -> StatsAnalysisRequest {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? .current
    return StatsAnalysisRequest(
      scope: scope,
      sourceRevision: sourceRevision ?? StatsSourceRevision(
        brands: [],
        globalSpecialMembership: StatsMembershipFingerprint(),
        globalSpecialMutation: 0
      ),
      preferencesRevision: 1,
      defaultsRevision: 1,
      calendar: calendar,
      calendarReferenceDay: calendar.startOfDay(for: calendarReferenceDate),
      wishlistFeaturesEnabled: wishlistFeaturesEnabled,
      selectedStatus: selectedStatus,
      selectedEditionName: selectedEditionName,
      selectedSpecialName: selectedSpecialName,
      selectedFlavourName: selectedFlavourName
    )
  }

  // Capturing through the production adapters also verifies edition nutrition fallback, context
  // normalisation, and SwiftData relationship identity before the pure calculator runs.
  private func makeInput(
    request: StatsAnalysisRequest,
    cans: [Can],
    tags: [Tag],
    brandNames: [BrandID: String]
  ) -> StatsAnalysisInput {
    StatsAnalysisInput(
      request: request,
      records: cans.map(StatsAnalysisRecord.init(can:)),
      tags: tags.map(StatsAnalysisTag.init(tag:)),
      brandNames: brandNames,
      allTagSelection: Self.allTagSelection
    )
  }

  private func names(for identifiers: [PersistentIdentifier], in cans: [Can]) -> [String] {
    let namesByID = Dictionary(uniqueKeysWithValues: cans.map { ($0.persistentModelID, $0.name) })
    return identifiers.compactMap { namesByID[$0] }
  }

  // One disabled brand and two equal tag names exercise all three BrandScope modes and prove that
  // combined-scope labels remain brand-qualified instead of merging unrelated vocabularies.
  private func makeFixture() -> Fixture {
    let auroraEdition = Tag(
      syncID: uuid("00000000-0000-4000-8000-000000000101"),
      name: "Reserve",
      kind: .edition,
      brandIDRaw: Self.auroraID.rawValue,
      caffeineMilligrams: 80,
      taurineMilligrams: 1_000,
      sugarGrams: 25,
      completionTotal: 5
    )
    let auroraCitrus = Tag(
      syncID: uuid("00000000-0000-4000-8000-000000000102"),
      name: "Citrus",
      kind: .flavour,
      brandIDRaw: Self.auroraID.rawValue
    )
    let auroraBerry = Tag(
      syncID: uuid("00000000-0000-4000-8000-000000000103"),
      name: "Berry",
      kind: .flavour,
      brandIDRaw: Self.auroraID.rawValue
    )
    let summitEdition = Tag(
      syncID: uuid("00000000-0000-4000-8000-000000000201"),
      name: "Reserve",
      kind: .edition,
      brandIDRaw: Self.summitID.rawValue,
      caffeineMilligrams: 120,
      taurineMilligrams: 1_500,
      sugarGrams: 20,
      completionTotal: 4
    )
    let summitCitrus = Tag(
      syncID: uuid("00000000-0000-4000-8000-000000000202"),
      name: "Citrus",
      kind: .flavour,
      brandIDRaw: Self.summitID.rawValue
    )
    let dormantEdition = Tag(
      syncID: uuid("00000000-0000-4000-8000-000000000901"),
      name: "Archive",
      kind: .edition,
      brandIDRaw: Self.dormantID.rawValue,
      completionTotal: 2
    )
    let dormantHerbal = Tag(
      syncID: uuid("00000000-0000-4000-8000-000000000902"),
      name: "Herbal",
      kind: .flavour,
      brandIDRaw: Self.dormantID.rawValue
    )
    let limited = Tag(
      syncID: uuid("00000000-0000-4000-8000-000000000301"),
      name: "Limited",
      kind: .special
    )

    let auroraDrank = Can(
      syncID: uuid("10000000-0000-4000-8000-000000000001"),
      name: "Aurora Drank",
      backupID: uuid("20000000-0000-4000-8000-000000000001"),
      brandIDRaw: Self.auroraID.rawValue,
      status: .drank,
      rating: 4,
      dateAdded: date(day: 0),
      dateDrank: date(day: 1),
      customPrice: 2.5,
      occasionTags: ["testing"],
      moodTags: ["focused"],
      flavourTags: [auroraCitrus],
      editionTags: [auroraEdition],
      specialTags: [limited]
    )
    let auroraBought = Can(
      syncID: uuid("10000000-0000-4000-8000-000000000002"),
      name: "Aurora Bought",
      backupID: uuid("20000000-0000-4000-8000-000000000002"),
      brandIDRaw: Self.auroraID.rawValue,
      status: .bought,
      dateAdded: date(day: 2),
      dateBought: date(day: 2),
      customPrice: 1.5,
      flavourTags: [auroraBerry],
      editionTags: [auroraEdition],
      specialTags: [limited]
    )
    let summitDrank = Can(
      syncID: uuid("10000000-0000-4000-8000-000000000003"),
      name: "Summit Drank",
      backupID: uuid("20000000-0000-4000-8000-000000000003"),
      brandIDRaw: Self.summitID.rawValue,
      status: .drank,
      rating: 2,
      dateAdded: date(day: 31),
      dateDrank: date(day: 32),
      customPrice: 3,
      flavourTags: [summitCitrus],
      editionTags: [summitEdition],
      specialTags: [limited]
    )
    let dormantWishlist = Can(
      syncID: uuid("10000000-0000-4000-8000-000000000004"),
      name: "Dormant Wishlist",
      backupID: uuid("20000000-0000-4000-8000-000000000004"),
      brandIDRaw: Self.dormantID.rawValue,
      status: .wishlist,
      dateAdded: date(day: 62),
      customPrice: 4,
      flavourTags: [dormantHerbal],
      editionTags: [dormantEdition]
    )

    let preferences = BrandPreferencesDocument(brands: [
      preference(id: Self.auroraID, name: "Aurora Energy", enabled: true, order: 0),
      preference(id: Self.summitID, name: "Summit Charge", enabled: true, order: 1),
      preference(id: Self.dormantID, name: "Dormant Charge", enabled: false, order: 2),
    ])
    return Fixture(
      preferences: preferences,
      brandNames: [
        Self.auroraID: "Aurora Energy",
        Self.summitID: "Summit Charge",
        Self.dormantID: "Dormant Charge",
      ],
      cans: [auroraDrank, auroraBought, summitDrank, dormantWishlist],
      tags: [
        auroraEdition,
        auroraCitrus,
        auroraBerry,
        summitEdition,
        summitCitrus,
        dormantEdition,
        dormantHerbal,
        limited,
      ]
    )
  }

  private func preference(id: BrandID, name: String, enabled: Bool, order: Int) -> BrandPreference {
    BrandPreference(
      brandIDRaw: id.rawValue,
      isEnabled: enabled,
      isVisibleInFridge: enabled,
      logicalOrder: order,
      displayName: name
    )
  }

  private func date(day: Int) -> Date {
    Date(timeIntervalSince1970: 1_704_067_200 + Double(day * 86_400))
  }

  private func uuid(_ value: String) -> UUID {
    // Fixed UUIDs make membership fingerprints and relationship assertions repeatable.
    guard let uuid = UUID(uuidString: value) else {
      preconditionFailure("Invalid test UUID: \(value)")
    }
    return uuid
  }

  private struct Fixture {
    let preferences: BrandPreferencesDocument
    let brandNames: [BrandID: String]
    let cans: [Can]
    let tags: [Tag]
  }
}
