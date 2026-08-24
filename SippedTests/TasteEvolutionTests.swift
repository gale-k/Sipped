import SwiftData
import XCTest

@testable import Sipped

@MainActor
final class TasteEvolutionTests: XCTestCase {
  func testEligibilityRequiresTwentyRatingsAndSixCalendarMonths() {
    let calendar = utcCalendar()
    let start = date(2025, 1, 1, calendar: calendar)
    let eligible = (0..<20).map { index in
      makeRecord(index: index, rating: 3.5, date: calendar.date(byAdding: .day, value: index * 12, to: start)!)
    }
    let short = (0..<20).map { index in
      makeRecord(index: 100 + index, rating: 4, date: calendar.date(byAdding: .day, value: index * 3, to: start)!)
    }

    let eligibleProfile = calculate(eligible, calendar: calendar).profile(for: .allHistory)
    let shortProfile = calculate(short, calendar: calendar).profile(for: .allHistory)

    XCTAssertTrue(eligibleProfile.isEligible)
    XCTAssertGreaterThanOrEqual(eligibleProfile.spanMonths, 6)
    XCTAssertFalse(shortProfile.isEligible)
    XCTAssertLessThan(shortProfile.spanMonths, 6)
  }

  func testCalendarTimeZoneAssignsTheSameInstantToItsLocalPeriod() {
    let utc = utcCalendar()
    var pacific = utcCalendar()
    pacific.timeZone = TimeZone(secondsFromGMT: -8 * 3_600)!
    let boundary = ISO8601DateFormatter().date(from: "2026-04-01T01:00:00Z")!
    let records = (0..<100).map { makeRecord(index: $0, rating: 4, date: boundary) }

    let utcPeriod = calculate(records, calendar: utc).profile(for: .allHistory).periods.first!
    let pacificPeriod = calculate(records, calendar: pacific).profile(for: .allHistory).periods.first!

    XCTAssertEqual(utc.component(.month, from: utcPeriod.startDate), 4)
    XCTAssertEqual(pacific.component(.month, from: pacificPeriod.startDate), 3)
    XCTAssertNotEqual(utcPeriod.startDate, pacificPeriod.startDate)
  }

  func testAdaptiveMonthlyQuarterlyAndYearlyRulesAreDeterministic() {
    let calendar = utcCalendar()
    let start = date(2020, 1, 15, calendar: calendar)
    let monthly = (0..<60).map {
      makeRecord(index: $0, rating: 3, date: calendar.date(byAdding: .month, value: $0 / 5, to: start)!)
    }
    let quarterly = (0..<20).map {
      makeRecord(index: 100 + $0, rating: 3, date: calendar.date(byAdding: .day, value: $0 * 18, to: start)!)
    }
    let yearly = (0..<20).map {
      makeRecord(index: 200 + $0, rating: 3, date: calendar.date(byAdding: .month, value: $0 * 4, to: start)!)
    }

    XCTAssertEqual(calculate(monthly, calendar: calendar).profile(for: .allHistory).granularity, .month)
    XCTAssertEqual(calculate(quarterly, calendar: calendar).profile(for: .allHistory).granularity, .quarter)
    XCTAssertEqual(calculate(yearly, calendar: calendar).profile(for: .allHistory).granularity, .year)
  }

  func testSparsePeriodsRemainUnavailableInsteadOfBecomingZeroEvidence() {
    let calendar = utcCalendar()
    let start = date(2025, 1, 1, calendar: calendar)
    let records = (0..<20).map { index in
      let yearOffset = index < 10 ? 0 : 5
      return makeRecord(
        index: index,
        rating: 4,
        date: calendar.date(byAdding: .year, value: yearOffset, to: start)!
      )
    }
    let profile = calculate(records, calendar: calendar).profile(for: .allHistory)

    XCTAssertTrue(profile.periods.contains { $0.drankCount == 0 && $0.meanRating == nil })
    XCTAssertTrue(profile.periods.filter { $0.ratedCount < 5 }.allSatisfy { !$0.isComparable })
    XCTAssertTrue(profile.changes.isEmpty)
  }

  func testCompositionChangeStaysSeparateFromRatingChange() {
    let calendar = utcCalendar()
    let citrus = TasteDNATagValue(
      syncID: UUID(uuidString: "23500000-0000-4000-8000-000000000001")!,
      name: "Citrus",
      brandID: .redBull
    )
    let earlyDate = date(2025, 1, 10, calendar: calendar)
    let recentDate = date(2025, 7, 10, calendar: calendar)
    var records: [TasteEvolutionRecord] = []
    for index in 0..<10 {
      records.append(makeRecord(
        index: index,
        rating: 3,
        date: earlyDate.addingTimeInterval(Double(index)),
        flavours: index < 3 ? [citrus] : []
      ))
      records.append(makeRecord(
        index: 100 + index,
        rating: 3,
        date: recentDate.addingTimeInterval(Double(index)),
        flavours: index < 8 ? [citrus] : []
      ))
    }

    let changes = calculate(records, calendar: calendar).profile(for: .allHistory).changes
    let citrusChanges = changes.filter { $0.label == "Citrus" }
    XCTAssertEqual(citrusChanges.map(\.kind), [.composition])
    XCTAssertEqual(citrusChanges.first?.earlierCount, 3)
    XCTAssertEqual(citrusChanges.first?.recentCount, 8)
  }

  func testTraitRatingShiftShowsBothCountsWithoutCompositionClaim() {
    let calendar = utcCalendar()
    let berry = TasteDNATagValue(
      syncID: UUID(uuidString: "23500000-0000-4000-8000-000000000002")!,
      name: "Berry",
      brandID: .redBull
    )
    let earlyDate = date(2025, 1, 10, calendar: calendar)
    let recentDate = date(2025, 7, 10, calendar: calendar)
    var records: [TasteEvolutionRecord] = []
    for index in 0..<10 {
      records.append(makeRecord(index: index, rating: index < 5 ? 2 : 3, date: earlyDate.addingTimeInterval(Double(index)), flavours: index < 5 ? [berry] : []))
      records.append(makeRecord(index: 100 + index, rating: index < 5 ? 4 : 3, date: recentDate.addingTimeInterval(Double(index)), flavours: index < 5 ? [berry] : []))
    }

    let changes = calculate(records, calendar: calendar).profile(for: .allHistory).changes
    let berryChanges = changes.filter { $0.label == "Berry" }
    XCTAssertEqual(berryChanges.map(\.kind), [.rating])
    XCTAssertEqual(berryChanges.first?.earlierCount, 5)
    XCTAssertEqual(berryChanges.first?.recentCount, 5)
  }

  func testStableCrossBrandTraitsAndRepeatedContextDoNotMergeOrDoubleCount() {
    let calendar = utcCalendar()
    let sameNameAurora = TasteDNATagValue(syncID: UUID(), name: "Citrus", brandID: .redBull)
    let sameNameSummit = TasteDNATagValue(syncID: UUID(), name: "Citrus", brandID: .monsterEnergy)
    let date = date(2025, 1, 1, calendar: calendar)
    let records = [
      makeRecord(index: 0, rating: 4, date: date, brandID: .redBull, flavours: [sameNameAurora], moods: ["Focused", "Focused"]),
      makeRecord(index: 1, rating: 4, date: date, brandID: .monsterEnergy, flavours: [sameNameSummit], moods: ["Focused"]),
    ]

    let period = calculate(records, calendar: calendar).profile(for: .allHistory).periods.first!
    let citrus = period.traits.filter { $0.label == "Citrus" }
    XCTAssertEqual(citrus.count, 2)
    XCTAssertEqual(Set(citrus.compactMap(\.ownerBrandName)), Set(["Aurora", "Summit"]))
    XCTAssertEqual(period.traits.first { $0.label == "Focused" }?.count, 2)
  }

  func testEqualCountShiftAndExactPhysicalIdentitiesReuseCalibrationContract() throws {
    let calendar = utcCalendar()
    let start = date(2025, 1, 1, calendar: calendar)
    let records = (0..<20).map { index in
      makeRecord(
        index: index,
        rating: index < 10 ? 2 : 4,
        date: calendar.date(byAdding: .day, value: index * 12, to: start)!,
        stableID: index < 2
          ? UUID(uuidString: "23500000-0000-4000-8000-000000000099")!
          : nil
      )
    }
    let shift = try XCTUnwrap(calculate(records, calendar: calendar).profile(for: .allHistory).equalCountShift)

    XCTAssertEqual(shift.cohortSize, 10)
    XCTAssertEqual(shift.direction, .higher)
    XCTAssertEqual(Set(shift.earlyRecordIDs).count, 10)
    XCTAssertEqual(Set(shift.recentRecordIDs).count, 10)
    XCTAssertTrue(Set(shift.earlyRecordIDs).isDisjoint(with: Set(shift.recentRecordIDs)))
  }

  func testTenYearFiveThousandRecordOutputIsDeterministicAndResponsive() {
    let calendar = utcCalendar()
    let start = date(2016, 1, 1, calendar: calendar)
    let records = (0..<5_000).map { index in
      makeRecord(
        index: index,
        rating: Double((index % 10) + 1) / 2,
        date: calendar.date(byAdding: .day, value: index % 3_650, to: start)!,
        brandID: index.isMultiple(of: 2) ? .redBull : .monsterEnergy,
        moods: [index.isMultiple(of: 3) ? "Focused" : "Social"]
      )
    }
    let started = CFAbsoluteTimeGetCurrent()
    let first = calculate(records, calendar: calendar)
    let elapsed = CFAbsoluteTimeGetCurrent() - started
    let second = calculate(records, calendar: calendar)

    XCTAssertEqual(first, second)
    XCTAssertLessThan(elapsed, 3)
    XCTAssertEqual(first.profile(for: .allHistory).ratedCount, 5_000)
    XCTAssertEqual(first.profile(for: .allHistory).granularity, .year)
  }

  func testPresetRangesAndCancellationAreExplicit() {
    let calendar = utcCalendar()
    let start = date(2020, 1, 1, calendar: calendar)
    let records = (0..<30).map { index in
      makeRecord(
        index: index,
        rating: 4,
        date: calendar.date(byAdding: .month, value: index * 2, to: start)!
      )
    }
    let analysis = calculate(records, calendar: calendar)
    XCTAssertGreaterThan(
      analysis.profile(for: .allHistory).ratedCount,
      analysis.profile(for: .oneYear).ratedCount
    )

    var checks = 0
    let cancelled = TasteEvolutionCalculator.calculate(
      records: records,
      scope: .allEnabled,
      brandNames: [.redBull: "Aurora"],
      calendar: calendar,
      referenceDay: date(2026, 8, 24, calendar: calendar)
    ) {
      checks += 1
      return checks > 1
    }
    XCTAssertEqual(cancelled, .empty)
  }

  private func calculate(
    _ records: [TasteEvolutionRecord],
    calendar: Calendar
  ) -> TasteEvolutionAnalysis {
    TasteEvolutionCalculator.calculate(
      records: records,
      scope: .allEnabled,
      brandNames: [.redBull: "Aurora", .monsterEnergy: "Summit"],
      calendar: calendar,
      referenceDay: date(2026, 8, 24, calendar: calendar)
    )
  }

  private func makeRecord(
    index: Int,
    rating: Double,
    date: Date,
    brandID: BrandID = .redBull,
    flavours: [TasteDNATagValue] = [],
    moods: [String] = [],
    stableID suppliedStableID: UUID? = nil
  ) -> TasteEvolutionRecord {
    let stableID = suppliedStableID ?? UUID(
      uuidString: "23500000-0000-4000-8000-\(String(format: "%012d", index))"
    )!
    let can = Can(
      syncID: UUID(),
      name: "Evolution \(index)",
      backupID: stableID,
      brandIDRaw: brandID.rawValue,
      status: .drank,
      rating: rating,
      dateDrank: date
    )
    return TasteEvolutionRecord(
      persistentModelID: can.persistentModelID,
      tasteDNARecord: TasteDNARecord(
        stableID: stableID,
        brandID: brandID,
        eventDate: date,
        status: .drank,
        rating: rating,
        isFavourite: index.isMultiple(of: 4),
        buyAgain: index.isMultiple(of: 2) ? .yes : .no,
        tasteRating: nil,
        canDesignRating: nil,
        chaosRating: nil,
        emotionalAttachmentRating: nil,
        flavourTags: flavours,
        editionTags: [],
        specialTags: [],
        sizeMillilitres: nil,
        sizeSource: nil,
        temperature: nil,
        price: nil,
        priceSource: nil,
        caffeineMilligrams: nil,
        caffeineSource: nil,
        sugarGrams: nil,
        sugarSource: nil,
        taurineMilligrams: nil,
        taurineSource: nil,
        moodNames: moods,
        occasionNames: []
      )
    )
  }

  private func utcCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    return calendar
  }

  private func date(
    _ year: Int,
    _ month: Int,
    _ day: Int,
    calendar: Calendar
  ) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day))!
  }
}
