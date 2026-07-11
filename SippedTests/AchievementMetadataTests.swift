import XCTest
@testable import Sipped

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
}
