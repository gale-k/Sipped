import XCTest
@testable import Sipped

@MainActor
final class AchievementNotificationHistoryTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        // Each test owns its history values; reloading a tracker reuses the same memory store.
        defaults = InMemoryUserDefaults()
    }

    override func tearDown() {
        defaults = nil
        super.tearDown()
    }

    func testFirstSnapshotSilentlyBaselinesExistingUnlocks() {
        let tracker = makeTracker()
        let firstSip = instance(.firstSip, scope: .global)
        XCTAssertTrue(tracker.newlyEligibleAchievements(in: snapshot(unlocked: [firstSip])).isEmpty)
        XCTAssertTrue(tracker.newlyEligibleAchievements(in: snapshot(unlocked: [firstSip])).isEmpty)
    }

    func testNotificationAnalysisRunsOnlyWhenAtLeastOneCategoryIsEnabled() {
        // A disabled observer must not scan the complete collection, while either independently
        // configurable category still requires the shared achievement truth calculation.
        XCTAssertFalse(AchievementNotificationAnalysisPolicy.shouldAnalyse(
            normalEnabled: false,
            sillyEnabled: false
        ))
        XCTAssertTrue(AchievementNotificationAnalysisPolicy.shouldAnalyse(
            normalEnabled: true,
            sillyEnabled: false
        ))
        XCTAssertTrue(AchievementNotificationAnalysisPolicy.shouldAnalyse(
            normalEnabled: false,
            sillyEnabled: true
        ))
    }

    func testReusableAchievementUnlocksIndependentlyForTwoBrands() {
        let tracker = makeTracker()
        let monster = instance(.collector, scope: .brand(.monsterEnergy))
        let redBull = instance(.collector, scope: .brand(.redBull))
        _ = tracker.newlyEligibleAchievements(in: snapshot(unlocked: []))

        XCTAssertEqual(
            tracker.newlyEligibleAchievements(in: snapshot(unlocked: [monster])).map(\.id),
            [monster]
        )
        XCTAssertEqual(
            tracker.newlyEligibleAchievements(in: snapshot(unlocked: [monster, redBull])).map(\.id),
            [redBull]
        )
        _ = tracker.newlyEligibleAchievements(in: snapshot(unlocked: []))
        XCTAssertTrue(
            tracker.newlyEligibleAchievements(in: snapshot(unlocked: [monster, redBull])).isEmpty
        )
    }

    func testImportRebaselineSuppressesEveryAffectedInstance() {
        let tracker = makeTracker()
        let global = instance(.firstSip, scope: .global)
        let redBull = instance(.collector, scope: .brand(.redBull))
        _ = tracker.newlyEligibleAchievements(in: snapshot(unlocked: []))
        tracker.rebaseline(snapshot(unlocked: [global, redBull]))
        XCTAssertTrue(
            tracker.newlyEligibleAchievements(in: snapshot(unlocked: [global, redBull])).isEmpty
        )
    }

    func testV1MigrationCanonicalisesKnownScopesAndPreservesUnknownUnscoped() throws {
        defaults.set(1, forKey: "test.history.version")
        defaults.set(
            [
                AchievementID.firstSip.rawValue,
                AchievementID.collector.rawValue,
                AchievementID.editionHunter.rawValue,
                "future-achievement",
            ],
            forKey: "test.history.handledIDs"
        )

        let history = AchievementNotificationHistory(defaults: defaults, keyPrefix: "test.history")
        let identities = history.handledIdentities

        XCTAssertEqual(
            identities,
            [
                .global(achievementIDRaw: AchievementID.firstSip.rawValue),
                .legacyUnscoped(achievementIDRaw: AchievementID.collector.rawValue),
                .brand(achievementIDRaw: AchievementID.editionHunter.rawValue, brandID: .monsterEnergy),
                .legacyUnscoped(achievementIDRaw: "future-achievement"),
            ]
        )
        XCTAssertTrue(history.contains(instance(.collector, scope: .brand(.monsterEnergy))))
        XCTAssertTrue(history.contains(instance(.collector, scope: .brand(.redBull))))
        XCTAssertEqual(try storedDocument().version, 3)
        XCTAssertEqual(defaults.integer(forKey: "test.history.version"), 3)
    }

    func testV2SyntheticPairsCollapseButDocumentOnlyRedBullIdentitySurvives() throws {
        let v2 = AchievementNotificationHistoryDocument(
            version: 2,
            handledIdentities: [
                .global(achievementIDRaw: AchievementID.collector.rawValue),
                .brand(achievementIDRaw: AchievementID.collector.rawValue, brandID: .monsterEnergy),
                .brand(achievementIDRaw: AchievementID.collector.rawValue, brandID: .redBull),
                .global(achievementIDRaw: AchievementID.firstSip.rawValue),
                .brand(achievementIDRaw: AchievementID.firstSip.rawValue, brandID: .monsterEnergy),
            ]
        )
        defaults.set(try JSONEncoder().encode(v2), forKey: "test.history.document")
        defaults.set(
            [AchievementID.collector.rawValue, AchievementID.firstSip.rawValue],
            forKey: "test.history.handledIDs"
        )
        defaults.set(2, forKey: "test.history.version")

        let history = AchievementNotificationHistory(defaults: defaults, keyPrefix: "test.history")
        XCTAssertEqual(
            history.handledIdentities,
            [
                .global(achievementIDRaw: AchievementID.firstSip.rawValue),
                .legacyUnscoped(achievementIDRaw: AchievementID.collector.rawValue),
                .brand(achievementIDRaw: AchievementID.collector.rawValue, brandID: .redBull),
            ]
        )
        XCTAssertTrue(history.contains(instance(.collector, scope: .brand(.monsterEnergy))))
        XCTAssertTrue(history.contains(instance(.collector, scope: .brand(.redBull))))
    }

    func testV3MigrationIsByteStableAndNeverWidensRedBullHistory() throws {
        let history = AchievementNotificationHistory(defaults: defaults, keyPrefix: "test.history")
        let redBull = instance(.collector, scope: .brand(.redBull))
        history.markHandled([redBull])
        let firstData = try XCTUnwrap(defaults.data(forKey: "test.history.document"))

        let reloaded = AchievementNotificationHistory(defaults: defaults, keyPrefix: "test.history")
        let secondData = try XCTUnwrap(defaults.data(forKey: "test.history.document"))

        XCTAssertEqual(secondData, firstData)
        XCTAssertTrue(reloaded.contains(redBull))
        XCTAssertFalse(reloaded.contains(instance(.collector, scope: .brand(.monsterEnergy))))
        XCTAssertEqual(defaults.stringArray(forKey: "test.history.handledIDs") ?? [], [])
    }

    func testInterruptedDocumentFirstMigrationRepairsVersionMarker() throws {
        let v3 = AchievementNotificationHistoryDocument(
            version: 3,
            handledIdentities: [
                .brand(achievementIDRaw: AchievementID.collector.rawValue, brandID: .redBull)
            ]
        )
        defaults.set(try JSONEncoder().encode(v3), forKey: "test.history.document")
        defaults.set(2, forKey: "test.history.version")

        _ = AchievementNotificationHistory(defaults: defaults, keyPrefix: "test.history")

        XCTAssertEqual(defaults.integer(forKey: "test.history.version"), 3)
        XCTAssertEqual(try storedDocument(), v3)
    }

    private func makeTracker() -> AchievementUnlockTracker {
        AchievementUnlockTracker(
            history: AchievementNotificationHistory(defaults: defaults, keyPrefix: "test.history")
        )
    }

    private func instance(
        _ id: AchievementID,
        scope: AchievementInstanceScope
    ) -> AchievementInstanceID {
        AchievementInstanceID(achievementID: id, scope: scope)
    }

    private func snapshot(unlocked ids: Set<AchievementInstanceID>) -> AchievementSnapshot {
        AchievementSnapshot(achievements: ids.map { instanceID in
            Achievement(
                id: instanceID.achievementID,
                name: instanceID.achievementID.rawValue,
                description: "Test",
                systemImage: "star",
                unlockedAt: .now,
                scope: instanceID.scope
            )
        })
    }

    private func storedDocument() throws -> AchievementNotificationHistoryDocument {
        let data = try XCTUnwrap(defaults.data(forKey: "test.history.document"))
        return try JSONDecoder().decode(AchievementNotificationHistoryDocument.self, from: data)
    }
}
