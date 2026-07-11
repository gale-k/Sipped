import XCTest
@testable import Sipped

@MainActor
final class AchievementNotificationHistoryTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: "AchievementNotificationHistoryTests")
        defaults.removePersistentDomain(forName: "AchievementNotificationHistoryTests")
    }

    func testFirstSnapshotSilentlyBaselinesExistingUnlocks() {
        let tracker = makeTracker()
        XCTAssertTrue(tracker.newlyEligibleAchievements(in: snapshot(unlocked: [.firstSip])).isEmpty)
        XCTAssertTrue(tracker.newlyEligibleAchievements(in: snapshot(unlocked: [.firstSip])).isEmpty)
    }

    func testNewUnlockIsReturnedOnceAndSurvivesRelocking() {
        let tracker = makeTracker()
        _ = tracker.newlyEligibleAchievements(in: snapshot(unlocked: []))
        XCTAssertEqual(tracker.newlyEligibleAchievements(in: snapshot(unlocked: [.firstSip])).map(\.id), [.firstSip])
        _ = tracker.newlyEligibleAchievements(in: snapshot(unlocked: []))
        XCTAssertTrue(tracker.newlyEligibleAchievements(in: snapshot(unlocked: [.firstSip])).isEmpty)
    }

    func testImportRebaselineSuppressesImportedUnlocks() {
        let tracker = makeTracker()
        _ = tracker.newlyEligibleAchievements(in: snapshot(unlocked: []))
        tracker.rebaseline(snapshot(unlocked: [.collector]))
        XCTAssertTrue(tracker.newlyEligibleAchievements(in: snapshot(unlocked: [.collector])).isEmpty)
    }

    private func makeTracker() -> AchievementUnlockTracker {
        AchievementUnlockTracker(history: AchievementNotificationHistory(defaults: defaults, keyPrefix: "test.history"))
    }

    private func snapshot(unlocked ids: Set<AchievementID>) -> AchievementSnapshot {
        AchievementSnapshot(achievements: ids.map { id in
            Achievement(id: id, name: id.rawValue, description: "Test", systemImage: "star", unlockedAt: .now)
        })
    }
}
