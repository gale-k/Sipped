import XCTest
@testable import Sipped

final class ContextInsightsTests: XCTestCase {
    @MainActor
    func testCountsDeduplicateValuesAndUseCategoryDenominators() {
        let first = Can(name: "First", brandIDRaw: "test-context-brand", rating: 4, occasionTags: ["study", "study"], moodTags: ["focused", "focused"])
        let second = Can(name: "Second", brandIDRaw: "test-context-brand", rating: 5, occasionTags: ["study", "gaming"], moodTags: ["focused", "calm"])
        let occasionOnly = Can(name: "Third", brandIDRaw: "test-context-brand", occasionTags: ["gaming"])

        let summary = ContextInsightsBuilder.build(from: [first, second, occasionOnly])

        XCTAssertEqual(summary.topMood?.name, "Focused")
        XCTAssertEqual(summary.topMood?.count, 2)
        XCTAssertEqual(summary.topMood?.percentage, 100)
        XCTAssertEqual(summary.moods.first { $0.name == "Calm" }?.percentage, 50)
        XCTAssertEqual(summary.occasions.first { $0.name == "Gaming" }?.percentage ?? 0, 2.0 / 3.0 * 100, accuracy: 0.001)
    }

    @MainActor
    func testPairingsUseCartesianProductFromTheSameLog() {
        let log = Can(name: "Pairing", brandIDRaw: "test-context-brand", occasionTags: ["study", "gaming"], moodTags: ["focused", "calm"])

        let summary = ContextInsightsBuilder.build(from: [log])

        XCTAssertEqual(summary.pairings.count, 4)
        XCTAssertTrue(summary.pairings.allSatisfy { $0.count == 1 })
    }

    @MainActor
    func testHighestRatedPairingRequiresThreeRatedLogs() {
        let twoLogs = (0..<2).map { Can(name: "Two \($0)", brandIDRaw: "test-context-brand", rating: 5, occasionTags: ["study"], moodTags: ["focused"]) }
        XCTAssertNil(ContextInsightsBuilder.build(from: twoLogs).highestRatedPairing)

        let third = Can(name: "Third", brandIDRaw: "test-context-brand", rating: 4, occasionTags: ["study"], moodTags: ["focused"])
        XCTAssertEqual(ContextInsightsBuilder.build(from: twoLogs + [third]).highestRatedPairing?.name, "Focused + Study")
    }

    @MainActor
    func testLegacySingularValuesRemainEffective() {
        let legacy = Can(name: "Legacy", brandIDRaw: "test-context-brand", occasionTag: .gaming, moodTag: .sleepy)

        XCTAssertEqual(legacy.displayOccasionTags, ["gaming"])
        XCTAssertEqual(legacy.displayMoodTags, ["sleepy"])
    }

    @MainActor
    func testNonDrankRecordsAndMissingContextAreExcluded() {
        let bought = Can(name: "Bought", brandIDRaw: "test-context-brand", status: .bought, occasionTags: ["work"], moodTags: ["focused"])
        let missing = Can(name: "Missing", brandIDRaw: "test-context-brand", status: .drank)

        let summary = ContextInsightsBuilder.build(from: [bought, missing])

        XCTAssertEqual(summary.totalDrankLogs, 1)
        XCTAssertEqual(summary.logsWithContext, 0)
        XCTAssertEqual(summary.logsWithoutContext, 1)
    }

    func testVersionElevenSingularContextDecodesIntoArrays() throws {
        let json = """
        {
          "name": "Legacy",
          "status": "Drank",
          "dateAdded": "2026-07-11T12:00:00Z",
          "occasionTag": "gaming",
          "moodTag": "focused"
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let decoded = try decoder.decode(CanExport.self, from: Data(json.utf8))

        XCTAssertEqual(decoded.occasionTags, ["gaming"])
        XCTAssertEqual(decoded.moodTags, ["focused"])
    }
}
