import XCTest

@testable import Sipped

final class StatsSectionLayoutTests: XCTestCase {
  func testDefaultLayoutKeepsIssue269OrderAndEnablesEverySection() {
    let layout = StatsSectionLayoutDocument.defaultDocument

    XCTAssertEqual(layout.orderedSections, [.taste, .activity, .collection, .comparisons])
    XCTAssertEqual(layout.enabledSections, StatsSectionGroup.allCases)
  }

  func testMoveAndVisibilityRoundTripThroughStoredData() {
    var layout = StatsSectionLayoutDocument.defaultDocument
    layout.move(.comparisons, by: -1)
    layout.move(.comparisons, by: -1)
    layout.setEnabled(false, for: .taste)

    let restored = StatsSectionLayoutDocument.decode(layout.encoded())

    XCTAssertEqual(restored.orderedSections, [.taste, .comparisons, .activity, .collection])
    XCTAssertEqual(restored.enabledSections, [.comparisons, .activity, .collection])
    XCTAssertFalse(restored.isEnabled(.taste))
  }

  func testRepairDropsUnknownAndDuplicateRecordsThenAppendsMissingSections() throws {
    let malformed = StatsSectionLayoutDocument(
      records: [
        .init(section: .collection, isEnabled: false),
        StatsSectionLayoutRecord(sectionRaw: "future-group", isEnabled: false),
        .init(section: .collection),
        .init(section: .taste),
      ]
    )

    let repaired = malformed.repaired()

    XCTAssertEqual(repaired.orderedSections, [.collection, .taste, .activity, .comparisons])
    XCTAssertFalse(repaired.isEnabled(.collection))
    XCTAssertTrue(repaired.isEnabled(.activity))
    XCTAssertTrue(repaired.isEnabled(.comparisons))
  }

  func testDragToBeginningAndEndPreservesHiddenGroupsAfterRelaunch() {
    var layout = StatsSectionLayoutDocument.defaultDocument
    layout.setEnabled(false, for: .comparisons)

    // Native List offsets refer to the order before the dragged record is removed.
    layout.move(fromOffsets: IndexSet(integer: 3), toOffset: 0)
    XCTAssertEqual(layout.orderedSections, [.comparisons, .taste, .activity, .collection])
    layout.move(fromOffsets: IndexSet(integer: 0), toOffset: 4)

    let restored = StatsSectionLayoutDocument.decode(layout.encoded())
    XCTAssertEqual(restored.orderedSections, StatsSectionGroup.allCases)
    XCTAssertFalse(restored.isEnabled(.comparisons))
  }

  func testDragMultipleGroupsAndNoOpDestinations() {
    var layout = StatsSectionLayoutDocument.defaultDocument
    layout.move(fromOffsets: IndexSet([0, 2]), toOffset: 4)
    XCTAssertEqual(layout.orderedSections, [.activity, .comparisons, .taste, .collection])

    let unchanged = layout
    layout.move(fromOffsets: IndexSet(integer: 1), toOffset: 2)
    layout.move(fromOffsets: IndexSet(integer: 8), toOffset: 0)
    layout.move(fromOffsets: IndexSet(integer: 0), toOffset: 5)
    XCTAssertEqual(layout, unchanged)
  }

  func testInvalidOrFutureDataFallsBackToDefault() throws {
    XCTAssertEqual(StatsSectionLayoutDocument.decode(Data([0xFF])), .defaultDocument)

    let future = StatsSectionLayoutDocument(
      formatVersion: StatsSectionLayoutDocument.currentFormatVersion + 1,
      records: [.init(section: .collection, isEnabled: false)]
    )
    let data = try JSONEncoder().encode(future)
    XCTAssertEqual(StatsSectionLayoutDocument.decode(data), .defaultDocument)
  }
}
