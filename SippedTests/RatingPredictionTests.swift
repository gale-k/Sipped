import XCTest
@testable import Sipped

final class RatingPredictionTests: XCTestCase {
  private let brand = BrandID(rawValue: "test-energy")
  private let citrus = UUID(uuidString: "10000000-0000-4000-8000-000000000001")!
  private let berry = UUID(uuidString: "10000000-0000-4000-8000-000000000002")!
  private let ultra = UUID(uuidString: "20000000-0000-4000-8000-000000000001")!
  private let original = UUID(uuidString: "20000000-0000-4000-8000-000000000002")!

  func testRequiresFifteenEligibleRatings() async throws {
    let outcome = try await RatingPredictionIndex(records: Array(history().prefix(14)))
      .prediction(for: candidate())
    XCTAssertEqual(outcome, .unavailable("Not enough rated history"))
  }

  func testRequiresTwoExplicitCandidateFeaturesBeyondBrand() async throws {
    let sparse = RatingPredictionCandidate(
      id: "sparse",
      brandID: brand,
      displayName: "Ignored Name",
      features: [.brand(brand.rawValue), .flavour(citrus)]
    )
    let outcome = try await RatingPredictionIndex(records: history()).prediction(for: sparse)
    XCTAssertEqual(outcome, .unavailable("Not enough explicit drink details"))
  }

  func testRequiresThreeSufficientlySimilarNeighbours() async throws {
    var records = history()
    records = records.enumerated().map { index, record in
      guard index > 1 else { return record }
      return RatingPredictionRecord(
        id: record.id,
        brandID: record.brandID,
        displayName: record.displayName,
        rating: record.rating,
        features: [.brand(brand.rawValue), .flavour(berry), .edition(original), .size("large")]
      )
    }
    let outcome = try await RatingPredictionIndex(records: records).prediction(for: candidate())
    XCTAssertEqual(outcome, .unavailable("Not enough matching history"))
  }

  func testPredictionIsBoundedRoundedAndExplained() async throws {
    let prediction = try prediction(from: await RatingPredictionIndex(records: history()).prediction(for: candidate()))
    XCTAssertEqual(prediction.rating, 4.5)
    XCTAssertGreaterThanOrEqual(prediction.lowerBound, 0.5)
    XCTAssertLessThanOrEqual(prediction.upperBound, 5)
    XCTAssertFalse(prediction.reasons.isEmpty)
    XCTAssertEqual(prediction.contributors.count, 5)
    XCTAssertEqual(prediction.eligibleHistoryCount, 16)
    XCTAssertEqual(prediction.rating * 2, (prediction.rating * 2).rounded())
  }

  func testTieOrderingAndGenerationAreDeterministic() async throws {
    let index = RatingPredictionIndex(records: history().shuffled())
    let first = try prediction(from: await index.prediction(for: candidate()))
    let second = try prediction(from: await index.prediction(for: candidate()))
    XCTAssertEqual(first, second)
    XCTAssertEqual(first.contributors.map(\.id), first.contributors.map(\.id).sorted { $0.uuidString < $1.uuidString })
  }

  func testBoundedNeighboursPreserveSimilarityRatingAndUUIDPriority() async throws {
    // More than eight matches force eviction. Exact matches outrank higher-rated partial
    // matches; equal similarities use rating, then UUID, regardless of input order.
    let records = (0..<32).map { index in
      let base = history()[index % 16]
      var features = base.features
      if index % 4 == 2 { features.insert(.caffeine("extra")) }
      return RatingPredictionRecord(
        id: UUID(uuidString: String(format: "50000000-0000-4000-8000-%012d", index))!,
        brandID: base.brandID,
        displayName: "Priority \(index)",
        rating: index.isMultiple(of: 2) ? (index.isMultiple(of: 8) || index % 4 == 2 ? 5 : 4.5) : 1.5,
        features: features
      )
    }
    let first = try prediction(from: await RatingPredictionIndex(records: records.reversed())
      .prediction(for: candidate()))
    let second = try prediction(from: await RatingPredictionIndex(records: records)
      .prediction(for: candidate()))
    XCTAssertEqual(first, second)
    XCTAssertEqual(first.contributors.map(\.id), [0, 8, 16, 24, 4].map { records[$0].id })
    XCTAssertEqual(first.rating, 5)
  }

  func testDisplayNamesDoNotAffectPredictionIdentityOrScore() async throws {
    let renamed = RatingPredictionCandidate(
      id: "candidate",
      brandID: brand,
      displayName: "Completely Different Marketing Name",
      features: candidate().features
    )
    let first = try prediction(from: await RatingPredictionIndex(records: history()).prediction(for: candidate()))
    let second = try prediction(from: await RatingPredictionIndex(records: history()).prediction(for: renamed))
    XCTAssertEqual(first.rating, second.rating)
    XCTAssertEqual(first.dataGeneration, second.dataGeneration)
  }

  func testSameFeatureNamesAcrossBrandsCannotMergeWithoutSharedStableIDs() async throws {
    let otherBrand = BrandID(rawValue: "other-energy")
    let other = RatingPredictionCandidate(
      id: "other",
      brandID: otherBrand,
      displayName: "Citrus Ultra",
      features: [.brand(otherBrand.rawValue), .flavour(UUID()), .edition(UUID()), .size("medium")]
    )
    let outcome = try await RatingPredictionIndex(records: history()).prediction(for: other)
    XCTAssertEqual(outcome, .unavailable("Not enough matching history"))
  }

  func testWeakModelIsSuppressedWhenItDoesNotBeatPersonalMean() async throws {
    let noisy = history().enumerated().map { index, record in
      RatingPredictionRecord(
        id: record.id,
        brandID: record.brandID,
        displayName: record.displayName,
        // Each feature cluster contains an even high/low split. Leave-one-out neighbours then
        // lean away from the held-out value while the personal mean remains the better baseline.
        rating: (index / 2).isMultiple(of: 2) ? 4.5 : 1.5,
        features: record.features
      )
    }
    let outcome = try await RatingPredictionIndex(records: noisy).prediction(for: candidate())
    XCTAssertEqual(outcome, .unavailable("Your matching history is not reliable enough yet"))
  }

  func testCachedValidationExcludesEveryRowWithTheHeldOutIdentity() async throws {
    // Each feature cluster has equally many high/low ratings. Holding out both copies must
    // still reveal the weak model; retaining the held-out rows would leak their own ratings.
    let outcome = try await RatingPredictionIndex(records: duplicatedNoisyHistory(copies: 2))
      .prediction(for: candidate())
    XCTAssertEqual(outcome, .unavailable("Your matching history is not reliable enough yet"))
  }

  func testHighlyDuplicatedIdentitiesRetainExactBoundedFallbackOutcome() async throws {
    // Nine copies exceed the cache's extra-neighbour bound. This fixture's original full-scan
    // result must survive the fallback, including duplicate contributors and stable ordering.
    let records = duplicatedNoisyHistory(copies: 9)
    let first = try prediction(from: await RatingPredictionIndex(records: records)
      .prediction(for: candidate()))
    let second = try prediction(from: await RatingPredictionIndex(records: records.reversed())
      .prediction(for: candidate()))
    XCTAssertEqual(first, second)
    XCTAssertEqual(first.rating, 4.5)
    XCTAssertEqual(first.lowerBound, 4)
    XCTAssertEqual(first.upperBound, 5)
    XCTAssertEqual(first.confidence, .high)
    XCTAssertEqual(first.baselineRating, 3)
    XCTAssertEqual(first.eligibleHistoryCount, 144)
    XCTAssertEqual(first.contributors.map(\.id), Array(repeating: records[0].id, count: 5))
  }

  func testCancelledPredictionDoesNotPublishAResult() async {
    let task = Task {
      try await RatingPredictionIndex(records: largeHistory(count: 5_000)).prediction(for: candidate())
    }
    task.cancel()
    do {
      _ = try await task.value
      XCTFail("Expected cancellation")
    } catch is CancellationError {
      // Cancellation is the contract: an obsolete destination never receives a stale prediction.
    } catch {
      XCTFail("Unexpected error: \(error)")
    }
  }

  func testThousandAndFiveThousandRecordDatasetsRemainBounded() async throws {
    for count in [1_000, 5_000] {
      let start = ContinuousClock.now
      let result = try await RatingPredictionIndex(records: largeHistory(count: count))
        .prediction(for: candidate())
      _ = try prediction(from: result)
      XCTAssertLessThan(start.duration(to: .now), .seconds(2))
    }
  }

  private func history() -> [RatingPredictionRecord] {
    (0..<16).map { index in
      let likesCitrus = index.isMultiple(of: 2)
      return RatingPredictionRecord(
        id: UUID(uuidString: String(format: "30000000-0000-4000-8000-%012d", index))!,
        brandID: brand,
        displayName: "History \(index)",
        rating: likesCitrus ? 4.5 : 1.5,
        features: likesCitrus
          ? [.brand(brand.rawValue), .flavour(citrus), .edition(ultra), .size("medium")]
          : [.brand(brand.rawValue), .flavour(berry), .edition(original), .size("large")]
      )
    }
  }

  private func duplicatedNoisyHistory(copies: Int) -> [RatingPredictionRecord] {
    // Repeated records intentionally share IDs, as preserved historical duplicate rows can.
    history().enumerated().flatMap { index, record in
      Array(repeating: RatingPredictionRecord(
        id: record.id,
        brandID: record.brandID,
        displayName: record.displayName,
        rating: (index / 2).isMultiple(of: 2) ? 4.5 : 1.5,
        features: record.features
      ), count: copies)
    }
  }

  private func largeHistory(count: Int) -> [RatingPredictionRecord] {
    (0..<count).map { index in
      let base = history()[index % 16]
      return RatingPredictionRecord(
        id: UUID(uuidString: String(format: "40000000-%04X-4000-8000-%012X", index / 65_536, index))!,
        brandID: base.brandID,
        displayName: "Large \(index)",
        rating: base.rating,
        features: base.features
      )
    }
  }

  private func candidate() -> RatingPredictionCandidate {
    .init(
      id: "candidate",
      brandID: brand,
      displayName: "Candidate",
      features: [.brand(brand.rawValue), .flavour(citrus), .edition(ultra), .size("medium")]
    )
  }

  private func prediction(from outcome: RatingPredictionOutcome) throws -> RatingPrediction {
    guard case .prediction(let prediction) = outcome else {
      XCTFail("Expected a prediction, got \(outcome)")
      throw NSError(domain: "RatingPredictionTests", code: 1)
    }
    return prediction
  }
}
