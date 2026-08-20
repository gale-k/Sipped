import XCTest
@testable import Sipped

final class TasteDNAAnalysisTests: XCTestCase {
  private let auroraID = BrandID(rawValue: "11111111-1111-4111-8111-111111111111")
  private let summitID = BrandID(rawValue: "22222222-2222-4222-8222-222222222222")

  func testEligibilityUsesOnlyFinishedRecordsWithMainRatings() {
    var records = (0..<9).map { record(index: $0, rating: 4) }
    records.append(record(index: 9, status: .bought, rating: 5))
    records.append(record(index: 10, rating: 0))

    let insufficient = calculate(records)
    XCTAssertEqual(insufficient.eligibleRatingCount, 9)
    XCTAssertFalse(insufficient.isEligible)
    XCTAssertTrue(insufficient.signals.isEmpty)

    records.append(record(index: 11, rating: 3.5))
    let eligible = calculate(records)
    XCTAssertEqual(eligible.eligibleRatingCount, 10)
    XCTAssertTrue(eligible.isEligible)
    XCTAssertEqual(eligible.averageRating ?? .nan, 3.95, accuracy: 0.001)
  }

  func testEqualTagNamesRemainSeparateAcrossBrandsAndCarryOwnerLabels() throws {
    let auroraTag = tag(id: "10000000-0000-4000-8000-000000000001", name: "Citrus", brandID: auroraID)
    let summitTag = tag(id: "20000000-0000-4000-8000-000000000001", name: "Citrus", brandID: summitID)
    let records = (0..<5).map {
      record(index: $0, brandID: auroraID, rating: 5, flavours: [auroraTag])
    } + (5..<10).map {
      record(index: $0, brandID: summitID, rating: 1, flavours: [summitTag])
    }

    let profile = calculate(records)
    let citrus = profile.signals.filter { $0.kind == .flavour && $0.label == "Citrus" }
    XCTAssertEqual(citrus.count, 2)
    XCTAssertEqual(Set(citrus.map(\.ownerBrandName)), ["Aurora Energy", "Summit Charge"])
    XCTAssertEqual(Set(citrus.map(\.id)).count, 2)
    XCTAssertEqual(citrus.first { $0.ownerBrandName == "Aurora Energy" }?.difference ?? .nan, 2, accuracy: 0.001)
    XCTAssertEqual(citrus.first { $0.ownerBrandName == "Summit Charge" }?.difference ?? .nan, -2, accuracy: 0.001)
  }

  func testBrandScopeOmitsBrandTraitsAndOwnerQualifiers() throws {
    let citrus = tag(
      id: "10000000-0000-4000-8000-000000000001",
      name: "Citrus",
      brandID: auroraID
    )
    let records = (0..<3).map {
      record(index: $0, brandID: auroraID, rating: 5, flavours: [citrus])
    } + (3..<10).map {
      record(index: $0, brandID: auroraID, rating: 1)
    }

    let profile = calculate(records, scope: .brand(auroraID))
    let signal = try XCTUnwrap(profile.signals.first { $0.kind == .flavour })
    XCTAssertNil(signal.ownerBrandName)
    XCTAssertFalse(profile.signals.contains { $0.kind == .brand })
  }

  func testMinimumSampleEffectAndDeterministicTieOrdering() {
    let alpha = tag(id: "30000000-0000-4000-8000-000000000001", name: "Alpha", brandID: auroraID)
    let beta = tag(id: "30000000-0000-4000-8000-000000000002", name: "Beta", brandID: auroraID)
    let tiny = tag(id: "30000000-0000-4000-8000-000000000003", name: "Tiny", brandID: auroraID)
    var records = (0..<10).map { record(index: $0, rating: 1) }
    for index in 0..<3 {
      records[index] = record(index: index, rating: 5, flavours: [alpha])
    }
    for index in 3..<6 {
      records[index] = record(index: index, rating: 5, flavours: [beta])
    }
    records[6] = record(index: 6, rating: 5, flavours: [tiny])
    records[7] = record(index: 7, rating: 5, flavours: [tiny])

    let profile = calculate(records)
    let flavourSignals = profile.signals.filter { $0.kind == .flavour }
    XCTAssertEqual(flavourSignals.map(\.label), ["Alpha", "Beta"])
    XCTAssertFalse(flavourSignals.contains { $0.label == "Tiny" })
    XCTAssertEqual(profile, calculate(records), "Identical immutable input must produce identical output.")
  }

  func testContextValuesAreDeduplicatedPerRecordAndSupportingSignalsStaySeparate() throws {
    let records = (0..<10).map { index in
      record(
        index: index,
        rating: index < 3 ? 5 : 2,
        favourite: index == 0,
        buyAgain: index < 2 ? .yes : (index == 2 ? .no : nil),
        moods: index < 3 ? ["Focused", "Focused"] : []
      )
    }

    let signal = try XCTUnwrap(calculate(records).signals.first { $0.kind == .mood })
    XCTAssertEqual(signal.sampleCount, 3)
    XCTAssertEqual(signal.favouriteCount, 1)
    XCTAssertEqual(signal.buyAgainYesCount, 2)
    XCTAssertEqual(signal.buyAgainAnsweredCount, 3)
    XCTAssertEqual(signal.buyAgainRate ?? .nan, 2.0 / 3.0, accuracy: 0.001)
    XCTAssertEqual(signal.averageRating, 5, accuracy: 0.001)
  }

  func testDefaultServingValuesCannotManufactureAPreferenceAndProvenanceIsReported() throws {
    var records = (0..<10).map {
      record(
        index: $0,
        rating: $0 < 3 ? 5 : 2,
        caffeine: 160,
        caffeineSource: .brandDefault
      )
    }
    XCTAssertFalse(calculate(records).signals.contains { $0.kind == .caffeine })

    for index in 0..<3 {
      records[index] = record(
        index: index,
        rating: 5,
        caffeine: 160,
        caffeineSource: index == 0 ? .explicit : .edition
      )
    }
    let signal = try XCTUnwrap(calculate(records).signals.first { $0.kind == .caffeine })
    XCTAssertEqual(signal.provenance, [
      TasteDNAProvenanceCount(source: .edition, count: 2),
      TasteDNAProvenanceCount(source: .explicit, count: 1)
    ])
  }

  func testFixedRatingDimensionsRemainDescriptiveRatherThanPrimaryScores() throws {
    let records = (0..<10).map {
      record(index: $0, rating: 3, tasteRating: $0 < 4 ? 4.5 : nil)
    }
    let profile = calculate(records)
    let taste = try XCTUnwrap(profile.dimensions.first { $0.id == "taste" })
    XCTAssertEqual(taste.average, 4.5, accuracy: 0.001)
    XCTAssertEqual(taste.sampleCount, 4)
    XCTAssertTrue(profile.signals.isEmpty, "Dimension ratings must not become extra Main Rating points.")
  }

  func testNumericBucketBoundaryLabelsAreStable() {
    let records = (0..<10).map { index in
      record(
        index: index,
        rating: index < 3 ? 5 : 1,
        price: index < 3 ? 1.5 : nil,
        caffeine: index < 3 ? 100 : nil,
        caffeineSource: index < 3 ? .explicit : nil,
        sugar: index < 3 ? 20 : nil,
        taurine: index < 3 ? 1_000 : nil
      )
    }

    let labels = Set(calculate(records).signals.map(\.label))
    XCTAssertTrue(labels.contains("£1.50–£2.49"))
    XCTAssertTrue(labels.contains("100–199 mg caffeine"))
    XCTAssertTrue(labels.contains("20–39 g sugar"))
    XCTAssertTrue(labels.contains("1,000–1,999 mg taurine"))
  }

  func testCalculatorParityAtSupportedCollectionScales() {
    for count in [1, 100, 1_000, 5_000] {
      let records = (0..<count).map { index in
        record(
          index: index,
          rating: Double(index % 10 + 1) / 2,
          moods: index.isMultiple(of: 3) ? ["Focused"] : [],
          size: index.isMultiple(of: 2) ? 500 : 250,
          sizeSource: .explicit
        )
      }
      let first = calculate(records)
      let second = calculate(records)
      XCTAssertEqual(first, second, "Scale \(count) must preserve deterministic calculator parity.")
      XCTAssertEqual(first.eligibleRatingCount, count)
    }
  }

  private func calculate(
    _ records: [TasteDNARecord],
    scope: BrandScope = .allEnabled
  ) -> TasteDNAProfile {
    TasteDNACalculator.calculate(
      records: records,
      scope: scope,
      brandNames: [auroraID: "Aurora Energy", summitID: "Summit Charge"]
    )
  }

  private func tag(id: String, name: String, brandID: BrandID) -> TasteDNATagValue {
    TasteDNATagValue(syncID: UUID(uuidString: id)!, name: name, brandID: brandID)
  }

  private func record(
    index: Int,
    brandID: BrandID? = nil,
    status: CanStatus = .drank,
    rating: Double,
    favourite: Bool = false,
    buyAgain: BuyAgain? = nil,
    tasteRating: Double? = nil,
    flavours: [TasteDNATagValue] = [],
    price: Double? = nil,
    caffeine: Int? = nil,
    caffeineSource: TasteDNAValueSource? = nil,
    sugar: Int? = nil,
    taurine: Int? = nil,
    moods: [String] = [],
    size: Int? = nil,
    sizeSource: TasteDNAValueSource? = nil
  ) -> TasteDNARecord {
    // Deterministic UUID suffixes make failures reproducible without relying on random ordering.
    let suffix = String(format: "%012d", index + 1)
    return TasteDNARecord(
      stableID: UUID(uuidString: "40000000-0000-4000-8000-\(suffix)")!,
      brandID: brandID ?? auroraID,
      eventDate: nil,
      status: status,
      rating: rating,
      isFavourite: favourite,
      buyAgain: buyAgain,
      tasteRating: tasteRating,
      canDesignRating: nil,
      chaosRating: nil,
      emotionalAttachmentRating: nil,
      flavourTags: flavours,
      editionTags: [],
      specialTags: [],
      sizeMillilitres: size,
      sizeSource: sizeSource,
      temperature: nil,
      price: price,
      priceSource: price == nil ? nil : .explicit,
      caffeineMilligrams: caffeine,
      caffeineSource: caffeineSource,
      sugarGrams: sugar,
      sugarSource: sugar == nil ? nil : .explicit,
      taurineMilligrams: taurine,
      taurineSource: taurine == nil ? nil : .explicit,
      moodNames: moods,
      occasionNames: []
    )
  }
}
