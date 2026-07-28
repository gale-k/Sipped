import XCTest

@testable import Sipped

final class SippedCanEditConflictTests: XCTestCase {
  func testNonOverlappingLocalAndRemoteEditsMergeAutomatically() throws {
    let base = makeValues(name: "Original", notes: "Original notes")
    var local = base
    local.name = "My renamed can"
    var remote = base
    remote.notes = "Notes from Mac"
    let session = SippedCanEditSession(
      syncID: UUID(),
      baseRevision: 4,
      baseValues: base
    )

    let evaluation = session.evaluate(
      currentRevision: 5,
      currentValues: remote,
      draftValues: local
    )
    guard case .ready(let merge) = evaluation else {
      return XCTFail("Expected a merge result")
    }

    XCTAssertTrue(merge.didObserveRemoteChange)
    XCTAssertTrue(merge.conflictingFields.isEmpty)
    XCTAssertEqual(merge.valuesKeepingMine.name, "My renamed can")
    XCTAssertEqual(merge.valuesKeepingMine.notes, "Notes from Mac")
  }

  func testOverlappingFieldEditsRequireReviewAndPrepareKeepMineResult() throws {
    let base = makeValues(name: "Original", notes: "Shared")
    var local = base
    local.name = "iPhone name"
    local.rating = 4
    var remote = base
    remote.name = "Mac name"
    remote.notes = "Remote-only note"
    let session = SippedCanEditSession(
      syncID: UUID(),
      baseRevision: 7,
      baseValues: base
    )

    let evaluation = session.evaluate(
      currentRevision: 8,
      currentValues: remote,
      draftValues: local
    )
    guard case .ready(let merge) = evaluation else {
      return XCTFail("Expected a merge result")
    }

    XCTAssertEqual(merge.conflictingFields, [.name])
    XCTAssertEqual(merge.valuesKeepingMine.name, "iPhone name")
    XCTAssertEqual(merge.valuesKeepingMine.rating, 4)
    XCTAssertEqual(merge.valuesKeepingMine.notes, "Remote-only note")
    XCTAssertEqual(merge.remoteValues.name, "Mac name")
  }

  func testRemoteDeletionWinsUntilDraftIsExplicitlyRecreated() {
    let base = makeValues()
    let session = SippedCanEditSession(
      syncID: UUID(),
      baseRevision: 2,
      baseValues: base
    )

    XCTAssertEqual(
      session.evaluate(
        currentRevision: nil,
        currentValues: nil,
        draftValues: base
      ),
      .deleted
    )
  }

  func testEqualConcurrentValueDoesNotCreateFalseConflict() throws {
    let base = makeValues(name: "Original")
    var local = base
    local.name = "Same final name"
    var remote = base
    remote.name = "Same final name"
    let session = SippedCanEditSession(
      syncID: UUID(),
      baseRevision: 1,
      baseValues: base
    )

    let evaluation = session.evaluate(
      currentRevision: 2,
      currentValues: remote,
      draftValues: local
    )
    guard case .ready(let merge) = evaluation else {
      return XCTFail("Expected a merge result")
    }

    XCTAssertTrue(merge.conflictingFields.isEmpty)
    XCTAssertEqual(merge.valuesKeepingMine.name, "Same final name")
  }

  private func makeValues(
    name: String = "Original",
    notes: String = ""
  ) -> SippedCanEditValues {
    SippedCanEditValues(
      name: name,
      aliases: nil,
      manuallyStoredBarcodes: nil,
      statusRaw: CanStatus.drank.rawValue,
      notes: notes,
      rating: 0,
      tasteRating: nil,
      canDesignRating: nil,
      chaosRating: nil,
      emotionalAttachmentRating: nil,
      photo: SippedCanEditPhoto(revision: UUID(), data: nil),
      dateAdded: Date(timeIntervalSince1970: 1_700_000_000),
      dateBought: nil,
      dateDrank: nil,
      customPrice: nil,
      customCaffeineMilligrams: nil,
      customTaurineMilligrams: nil,
      customSugarGrams: nil,
      customSizeMilliliters: nil,
      occasionTags: nil,
      moodTags: nil,
      temperatureRaw: nil,
      sizeRaw: CanSize.ml500.rawValue,
      buyAgainRaw: nil,
      flavourTagSyncIDs: [],
      editionTagSyncIDs: [],
      specialTagSyncIDs: []
    )
  }
}
