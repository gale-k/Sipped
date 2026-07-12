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

    func testV1MigrationPreservesKnownAndUnknownRawIdentifiers() throws {
        defaults.set(1, forKey: "test.history.version")
        defaults.set([AchievementID.firstSip.rawValue, "future-achievement"], forKey: "test.history.handledIDs")

        let history = AchievementNotificationHistory(defaults: defaults, keyPrefix: "test.history")
        let document = try storedDocument()

        XCTAssertEqual(history.handledIDs, [.firstSip])
        XCTAssertEqual(
            history.handledAchievementIDRawValues,
            [AchievementID.firstSip.rawValue, "future-achievement"]
        )
        XCTAssertEqual(document.version, AchievementNotificationHistoryDocument.currentVersion)
        XCTAssertEqual(
            Set(document.handledIdentities),
            [
                .global(achievementIDRaw: AchievementID.firstSip.rawValue),
                .brand(achievementIDRaw: AchievementID.firstSip.rawValue, brandID: .monsterEnergy),
                .global(achievementIDRaw: "future-achievement"),
                .brand(achievementIDRaw: "future-achievement", brandID: .monsterEnergy),
            ]
        )
        XCTAssertEqual(defaults.integer(forKey: "test.history.version"), 2)
    }

    func testV2MigrationIsIdempotentAndDoesNotDuplicateIdentities() throws {
        defaults.set(
            [AchievementID.firstSip.rawValue, AchievementID.firstSip.rawValue, "future-achievement"],
            forKey: "test.history.handledIDs"
        )

        _ = AchievementNotificationHistory(defaults: defaults, keyPrefix: "test.history")
        let firstDocumentData = try XCTUnwrap(defaults.data(forKey: "test.history.document"))
        _ = AchievementNotificationHistory(defaults: defaults, keyPrefix: "test.history")
        let secondDocumentData = try XCTUnwrap(defaults.data(forKey: "test.history.document"))

        XCTAssertEqual(secondDocumentData, firstDocumentData)
        XCTAssertEqual(try storedDocument().handledIdentities.count, 4)
    }

    func testInterruptedMigrationMergesV1AndV2StateBeforeMarkingComplete() throws {
        let partialDocument = AchievementNotificationHistoryDocument(
            version: 2,
            handledIdentities: [
                .brand(achievementIDRaw: "v2-only-achievement", brandID: .redBull)
            ]
        )
        defaults.set(try JSONEncoder().encode(partialDocument), forKey: "test.history.document")
        defaults.set(1, forKey: "test.history.version")
        defaults.set([AchievementID.collector.rawValue], forKey: "test.history.handledIDs")

        let history = AchievementNotificationHistory(defaults: defaults, keyPrefix: "test.history")

        XCTAssertEqual(history.handledIDs, [.collector])
        XCTAssertEqual(
            history.handledAchievementIDRawValues,
            [AchievementID.collector.rawValue, "v2-only-achievement"]
        )
        XCTAssertEqual(try storedDocument().handledIdentities.count, 3)
        XCTAssertEqual(defaults.integer(forKey: "test.history.version"), 2)
    }

    func testMigratedV1UnlockCannotReplayThroughExistingTrackerAPI() {
        defaults.set(1, forKey: "test.history.version")
        defaults.set([AchievementID.firstSip.rawValue], forKey: "test.history.handledIDs")
        let tracker = makeTracker()

        _ = tracker.newlyEligibleAchievements(in: snapshot(unlocked: []))

        XCTAssertTrue(tracker.newlyEligibleAchievements(in: snapshot(unlocked: [.firstSip])).isEmpty)
    }

    func testMarkHandledRetainsUnknownMigratedIdentifiers() throws {
        defaults.set(["future-achievement"], forKey: "test.history.handledIDs")
        let history = AchievementNotificationHistory(defaults: defaults, keyPrefix: "test.history")

        history.markHandled([.collector])

        XCTAssertEqual(history.handledIDs, [.collector])
        XCTAssertEqual(
            history.handledAchievementIDRawValues,
            [AchievementID.collector.rawValue, "future-achievement"]
        )
        XCTAssertEqual(try storedDocument().handledIdentities.count, 4)
    }

    func testV1MigrationDoesNotCreateARedBullWildcard() throws {
        defaults.set([AchievementID.collector.rawValue], forKey: "test.history.handledIDs")

        AchievementNotificationHistory.migrateLegacyDocumentIfNeeded(
            defaults: defaults,
            keyPrefix: "test.history"
        )

        let identities = Set(try storedDocument().handledIdentities)
        XCTAssertTrue(
            identities.contains(.global(achievementIDRaw: AchievementID.collector.rawValue))
        )
        XCTAssertTrue(
            identities.contains(
                .brand(
                    achievementIDRaw: AchievementID.collector.rawValue,
                    brandID: .monsterEnergy
                )
            )
        )
        XCTAssertFalse(
            identities.contains(
                .brand(
                    achievementIDRaw: AchievementID.collector.rawValue,
                    brandID: .redBull
                )
            )
        )
    }

    private func makeTracker() -> AchievementUnlockTracker {
        AchievementUnlockTracker(history: AchievementNotificationHistory(defaults: defaults, keyPrefix: "test.history"))
    }

    private func snapshot(unlocked ids: Set<AchievementID>) -> AchievementSnapshot {
        AchievementSnapshot(achievements: ids.map { id in
            Achievement(id: id, name: id.rawValue, description: "Test", systemImage: "star", unlockedAt: .now)
        })
    }

    private func storedDocument() throws -> AchievementNotificationHistoryDocument {
        let data = try XCTUnwrap(defaults.data(forKey: "test.history.document"))
        return try JSONDecoder().decode(AchievementNotificationHistoryDocument.self, from: data)
    }
}
