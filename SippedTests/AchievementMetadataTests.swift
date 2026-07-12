import XCTest
@testable import Sipped

@MainActor
final class AchievementMetadataTests: XCTestCase {
    func testAchievementIdentifiersAreUnique() {
        // Persisted notification history depends on every achievement retaining one unique stable key.
        XCTAssertEqual(Set(AchievementID.allCases.map(\.rawValue)).count, AchievementID.allCases.count)
    }

    func testSillyAchievementClassificationMatchesExistingSillyRatings() {
        let expectedSillyIDs: Set<AchievementID> = [
            .noSugarStillDramatic,
            .fiveStarFreak,
            .noSkipButton,
            .tasteProfessional,
            .graphicDesignIsMyPassion,
            .chaosResearcher,
            .sentimentalLittleGuy
        ]

        let actualSillyIDs = Set(AchievementID.allCases.filter { $0.notificationCategory == .silly })
        XCTAssertEqual(actualSillyIDs, expectedSillyIDs)
    }

    func testDisplayCategoryDependsOnStableIdentifierRatherThanName() {
        // A future copy edit must not move a tracking achievement into the fallback collection group.
        let renamed = Achievement(
            id: .receiptKeeper,
            name: "Receipts, Please",
            description: "Renamed for this regression test.",
            systemImage: "receipt.fill",
            unlockedAt: nil
        )

        XCTAssertEqual(renamed.category, .tracking)
    }

    func testDedicatedStreakCrossesFiftyTwoWeekYearBoundary() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        let formatter = ISO8601DateFormatter()
        let dates = try ["2025-12-15T12:00:00Z", "2025-12-22T12:00:00Z", "2025-12-29T12:00:00Z", "2026-01-05T12:00:00Z"]
            .map { try XCTUnwrap(formatter.date(from: $0)) }
        let cans = dates.enumerated().map { index, date in
            Can(name: "Week \(index + 1)", status: .drank, dateAdded: date, dateDrank: date)
        }

        let dedicated = try XCTUnwrap(
            AchievementEngine.makeSnapshot(cans: cans, allTags: [], calendar: calendar)
                .achievements.first(where: { $0.id == .dedicated })
        )

        XCTAssertTrue(dedicated.isUnlocked)
        // Achievement evidence is normalised to a calendar day, so time-of-day cannot make the
        // same drinking streak produce different persisted notification timestamps.
        XCTAssertEqual(dedicated.unlockedAt, dates.last.map { calendar.startOfDay(for: $0) })
    }
}
