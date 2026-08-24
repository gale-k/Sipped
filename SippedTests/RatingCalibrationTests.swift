import SwiftData
import XCTest

@testable import Sipped

@MainActor
final class RatingCalibrationTests: XCTestCase {
  func testEligibilityCoverageAndEveryCanonicalBucket() {
    let ratings = Array(stride(from: 0.5, through: 5.0, by: 0.5)) + [4.5, 5]
    var records = makeRecords(ratings: ratings)
    records.append(makeRecord(index: 100, rating: 0, status: .drank))
    records.append(makeRecord(index: 101, rating: 0, status: .drank))
    records.append(makeRecord(index: 102, rating: 5, status: .bought))

    let profile = RatingCalibrationCalculator.calculate(records: records)

    XCTAssertTrue(profile.isEligible)
    XCTAssertEqual(profile.drankCount, 14)
    XCTAssertEqual(profile.ratedCount, 12)
    XCTAssertEqual(profile.unratedCount, 2)
    XCTAssertEqual(profile.ratedCoverage, 12.0 / 14.0, accuracy: 0.000_1)
    XCTAssertEqual(profile.buckets.map(\.rating), RatingCalibrationCalculator.bucketValues)
    XCTAssertEqual(profile.buckets.map(\.count), [1, 1, 1, 1, 1, 1, 1, 1, 2, 2])
  }

  func testMeanMedianMultimodeRangeSpreadAndScaleUsage() throws {
    let profile = RatingCalibrationCalculator.calculate(
      records: makeRecords(ratings: [3.5, 3.5, 3.5, 3.5, 3.5, 4, 4, 4, 4, 4])
    )
    let summary = try XCTUnwrap(profile.summary)

    XCTAssertEqual(summary.mean, 3.75, accuracy: 0.000_1)
    XCTAssertEqual(summary.median, 3.75, accuracy: 0.000_1)
    XCTAssertEqual(summary.modes, [3.5, 4])
    XCTAssertEqual(summary.minimum, 3.5)
    XCTAssertEqual(summary.maximum, 4)
    XCTAssertEqual(summary.lowerQuartile, 3.5)
    XCTAssertEqual(summary.upperQuartile, 4)
    XCTAssertEqual(summary.interquartileRange, 0.5)
    XCTAssertEqual(summary.standardDeviation, 0.25, accuracy: 0.000_1)
    XCTAssertEqual(summary.integerCount, 5)
    XCTAssertEqual(summary.halfStarCount, 5)
    XCTAssertEqual(summary.otherPrecisionCount, 0)
    XCTAssertEqual(summary.concentration, .concentrated)
    XCTAssertEqual(summary.atOrBelowThreeProportion, 0)
    XCTAssertEqual(summary.atOrBelowFourProportion, 1)
  }

  func testSkewedAndBroadDatasetsKeepDescriptiveThresholdsDeterministic() throws {
    let skewed = RatingCalibrationCalculator.calculate(
      records: makeRecords(ratings: [1, 1, 1, 1, 1, 1, 1, 4.5, 5, 5])
    )
    let broad = RatingCalibrationCalculator.calculate(
      records: makeRecords(ratings: [0.5, 1, 1.5, 2, 2.5, 3, 3.5, 4, 4.5, 5])
    )

    let skewedSummary = try XCTUnwrap(skewed.summary)
    XCTAssertEqual(skewedSummary.modes, [1])
    XCTAssertLessThan(skewedSummary.mean, skewedSummary.maximum)
    XCTAssertEqual(skewedSummary.atOrBelowThreeProportion, 0.7, accuracy: 0.000_1)
    XCTAssertEqual(try XCTUnwrap(broad.summary).concentration, .broad)
  }

  func testPageAndSubgroupMinimumsRemainExplicit() {
    let sparse = RatingCalibrationCalculator.calculate(
      records: makeRecords(ratings: Array(repeating: 4, count: 9))
    )
    XCTAssertFalse(sparse.isEligible)
    XCTAssertNil(sparse.typicalRangeDescription)

    var records = makeRecords(ratings: Array(repeating: 4, count: 10))
    for index in records.indices {
      records[index] = makeRecord(
        index: index,
        rating: 4,
        buyAgain: index < 5 ? .yes : (index < 9 ? .no : nil)
      )
    }
    let profile = RatingCalibrationCalculator.calculate(records: records)
    let yes = profile.intentGroups.first { $0.kind == .buyAgainYes }
    let no = profile.intentGroups.first { $0.kind == .buyAgainNo }
    XCTAssertTrue(yes?.isAvailable == true)
    XCTAssertNotNil(yes?.averageRating)
    XCTAssertTrue(no?.isAvailable == false)
    XCTAssertNil(no?.averageRating)
  }

  func testEqualCountEarlyRecentCohortsUseDeterministicTiesAndShiftThreshold() throws {
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    var records: [RatingCalibrationRecord] = []
    for index in 0..<11 {
      let rating: Double = index < 5 ? 2 : (index == 5 ? 3 : 4)
      let brandID: BrandID = index.isMultiple(of: 2) ? .redBull : .monsterEnergy
      records.append(makeRecord(
        index: index,
        rating: rating,
        date: base.addingTimeInterval(Double(index / 2) * 86_400),
        brandID: brandID
      ))
    }
    let shift = try XCTUnwrap(
      RatingCalibrationCalculator.calculate(records: records).timeShift
    )

    XCTAssertEqual(shift.cohortSize, 5)
    XCTAssertEqual(shift.earlyAverage, 2, accuracy: 0.000_1)
    XCTAssertEqual(shift.recentAverage, 4, accuracy: 0.000_1)
    XCTAssertEqual(shift.difference, 2, accuracy: 0.000_1)
    XCTAssertEqual(shift.direction, RatingCalibrationShiftDirection.higher)
    XCTAssertEqual(Set(shift.earlyRecordIDs).count, 5)
    XCTAssertEqual(Set(shift.recentRecordIDs).count, 5)
    XCTAssertTrue(Set(shift.earlyRecordIDs).isDisjoint(with: Set(shift.recentRecordIDs)))
    XCTAssertNotNil(shift.mixAdjustedDifference)
  }

  func testBuyAgainAndFavouriteStaySeparateIntentSignals() {
    let records = (0..<10).map { index in
      makeRecord(
        index: index,
        rating: index < 5 ? 2 : 5,
        isFavourite: index < 5,
        buyAgain: index < 5 ? .no : .yes
      )
    }
    let profile = RatingCalibrationCalculator.calculate(records: records)
    let favourite = profile.intentGroups.first { $0.kind == .favourite }
    let buyAgainNo = profile.intentGroups.first { $0.kind == .buyAgainNo }
    let buyAgainYes = profile.intentGroups.first { $0.kind == .buyAgainYes }

    XCTAssertEqual(favourite?.averageRating, 2)
    XCTAssertEqual(buyAgainNo?.averageRating, 2)
    XCTAssertEqual(buyAgainYes?.averageRating, 5)
    XCTAssertEqual(favourite?.recordIDs, buyAgainNo?.recordIDs)
    XCTAssertNotEqual(favourite?.recordIDs, buyAgainYes?.recordIDs)
  }

  func testCalibrationBucketsMatchCanonicalStatsHistogramAndRetainExactDuplicateIDs() {
    var cans: [Can] = []
    for index in 0..<12 {
      let backupID = index < 2
        ? UUID(uuidString: "23600000-0000-4000-8000-000000000001")!
        : UUID()
      cans.append(Can(
        syncID: UUID(),
        name: "Drink \(index)",
        backupID: backupID,
        brandIDRaw: BrandID.redBull.rawValue,
        status: .drank,
        rating: Double((index % 10) + 1) / 2,
        dateDrank: Date(timeIntervalSince1970: Double(index))
      ))
    }
    let records = cans.map(StatsAnalysisRecord.init(can:))
    let request = makeStatsRequest()
    let output = StatsAnalysisCalculator.calculate(StatsAnalysisInput(
      request: request,
      records: records,
      tags: [],
      brandNames: [.redBull: "Aurora"],
      allTagSelection: "All"
    ))

    let calibrationCounts = output.ratingCalibration.buckets.map { $0.count }
    let histogramCounts = output.ratingHistogram.map { $0.count }
    XCTAssertEqual(calibrationCounts, histogramCounts)
    let oneStar = output.ratingCalibration.buckets.first { $0.rating == 1 }
    XCTAssertEqual(oneStar?.count, 2)
    let oneStarIDs: [PersistentIdentifier] = oneStar?.recordIDs ?? []
    XCTAssertEqual(Set(oneStarIDs).count, 2)
  }

  func testFiveThousandRecordCalculationIsDeterministicResponsiveAndTextMatchesData() throws {
    let records = (0..<5_000).map { index in
      makeRecord(
        index: index,
        rating: Double((index % 10) + 1) / 2,
        date: Date(timeIntervalSince1970: Double(index)),
        brandID: index.isMultiple(of: 2) ? .redBull : .monsterEnergy
      )
    }
    let started = CFAbsoluteTimeGetCurrent()
    let first = RatingCalibrationCalculator.calculate(records: records)
    let elapsed = CFAbsoluteTimeGetCurrent() - started
    let second = RatingCalibrationCalculator.calculate(records: records)

    XCTAssertEqual(first, second)
    XCTAssertLessThan(elapsed, 2)
    XCTAssertEqual(first.ratedCount, 5_000)
    let description = try XCTUnwrap(first.typicalRangeDescription)
    let formattedCount = first.ratedCount.formatted(.number.grouping(.automatic))
    XCTAssertTrue(description.contains("n = \(formattedCount)"))
    XCTAssertTrue(description.contains(
      first.summary!.lowerQuartile.formatted(.number.precision(.fractionLength(1)))
    ))
    XCTAssertTrue(description.contains(
      first.summary!.upperQuartile.formatted(.number.precision(.fractionLength(1)))
    ))
  }

  private func makeRecords(ratings: [Double]) -> [RatingCalibrationRecord] {
    ratings.enumerated().map { makeRecord(index: $0.offset, rating: $0.element) }
  }

  private func makeRecord(
    index: Int,
    rating: Double,
    status: CanStatus = .drank,
    isFavourite: Bool = false,
    buyAgain: BuyAgain? = nil,
    date: Date? = nil,
    brandID: BrandID = .redBull
  ) -> RatingCalibrationRecord {
    let stableID = UUID(
      uuidString: "23600000-0000-4000-8000-\(String(format: "%012d", index))"
    )!
    let can = Can(
      syncID: UUID(),
      name: "Calibration \(index)",
      backupID: stableID,
      brandIDRaw: brandID.rawValue,
      status: status,
      buyAgain: buyAgain,
      rating: rating,
      dateDrank: date,
      isFavourite: isFavourite
    )
    return RatingCalibrationRecord(
      persistentModelID: can.persistentModelID,
      stableID: stableID,
      brandID: brandID,
      eventDate: date,
      status: status,
      rating: rating,
      isFavourite: isFavourite,
      buyAgain: buyAgain
    )
  }

  private func makeStatsRequest() -> StatsAnalysisRequest {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    return StatsAnalysisRequest(
      scope: .brand(.redBull),
      sourceRevision: StatsSourceRevision(
        brands: [],
        globalSpecialMembership: StatsMembershipFingerprint(),
        globalSpecialMutation: 0
      ),
      preferencesRevision: 0,
      defaultsRevision: 0,
      calendar: calendar,
      calendarReferenceDay: Date(timeIntervalSince1970: 0),
      wishlistFeaturesEnabled: true,
      selectedStatus: nil,
      selectedEditionName: "All",
      selectedSpecialName: "All",
      selectedFlavourName: "All"
    )
  }
}
