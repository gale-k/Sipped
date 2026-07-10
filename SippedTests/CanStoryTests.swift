import XCTest
@testable import Sipped

final class CanStoryTests: XCTestCase {
    @MainActor
    func testSnapshotKeepsStorySeparateFromNotes() {
        let can = Can(name: "Monster Example", notes: "My tasting note", story: "The legend on the can")

        let snapshot = CollectionExporter.makeSnapshot(from: [can], tags: [])

        XCTAssertEqual(snapshot.cans.first?.story, "The legend on the can")
        XCTAssertEqual(snapshot.cans.first?.notes, "My tasting note")
    }

    func testOlderCanExportDefaultsToEmptyStory() throws {
        // Version 10 records have no story key; decoding one proves older collection backups remain importable.
        let json = """
        {
          "name": "Monster Example",
          "status": "Drank",
          "dateAdded": "2026-07-10T12:00:00Z"
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let decoded = try decoder.decode(CanExport.self, from: Data(json.utf8))

        XCTAssertEqual(decoded.story, "")
    }
}
