import XCTest
@testable import Sipped

actor MockAchievementNotificationCentre: AchievementNotificationCentreClient {
    var status: AchievementNotificationAuthorisationStatus
    var requestCount = 0
    var scheduledIDs: [AchievementID] = []
    var requestIdentifiers: [String?] = []
    var schedulingError: Error?

    init(status: AchievementNotificationAuthorisationStatus) {
        self.status = status
    }

    func authorisationStatus() async -> AchievementNotificationAuthorisationStatus { status }

    func requestAuthorisation() async throws -> Bool {
        requestCount += 1
        status = .authorised
        return true
    }

    func schedule(achievement: Achievement, requestIdentifier: String?) async throws {
        if let schedulingError { throw schedulingError }
        // Achievement metadata is MainActor-isolated by the app target, so cross that boundary explicitly.
        let achievementID = await MainActor.run { achievement.id }
        scheduledIDs.append(achievementID)
        requestIdentifiers.append(requestIdentifier)
    }
}

@MainActor
final class AchievementNotificationIntegrationTests: XCTestCase {
    func testAllPreferenceCombinationsFilterCategoriesIndependently() async {
        let combinations = [(false, false, 0), (true, false, 1), (false, true, 1), (true, true, 2)]

        for (normalEnabled, sillyEnabled, expectedCount) in combinations {
            let centre = MockAchievementNotificationCentre(status: .authorised)
            let service = AchievementNotificationService(client: centre)
            await service.deliver(achievement(.firstSip), categoryEnabled: normalEnabled)
            await service.deliver(achievement(.chaosResearcher), categoryEnabled: sillyEnabled)
            let scheduledCount = await centre.scheduledIDs.count
            XCTAssertEqual(scheduledCount, expectedCount)
        }
    }

    func testPermissionRequestOnlyOccursWhenStatusIsUndecided() async {
        let undecided = MockAchievementNotificationCentre(status: .notDetermined)
        let service = AchievementNotificationService(client: undecided)
        await service.requestAuthorisationIfNeeded()
        await service.requestAuthorisationIfNeeded()
        let requestCount = await undecided.requestCount
        XCTAssertEqual(requestCount, 1)

        let denied = MockAchievementNotificationCentre(status: .denied)
        let deniedService = AchievementNotificationService(client: denied)
        await deniedService.requestAuthorisationIfNeeded()
        let deniedRequestCount = await denied.requestCount
        XCTAssertEqual(deniedRequestCount, 0)
    }

    func testDeniedPermissionAndSchedulingFailureNeverThrow() async {
        let denied = MockAchievementNotificationCentre(status: .denied)
        let deniedService = AchievementNotificationService(client: denied)
        await deniedService.deliver(achievement(.firstSip), categoryEnabled: true)
        let deniedScheduledIDs = await denied.scheduledIDs
        XCTAssertTrue(deniedScheduledIDs.isEmpty)

        let failing = MockAchievementNotificationCentre(status: .authorised)
        await failing.setSchedulingError(TestError.failed)
        let failingService = AchievementNotificationService(client: failing)
        await failingService.deliver(achievement(.firstSip), categoryEnabled: true)
        XCTAssertNotNil(failingService.permissionError)
    }

    func testDebugNotificationUsesPermissionFlowAndUniqueRequest() async {
        // A first test tap must request permission, schedule the chosen style, and avoid the stable production request ID.
        let centre = MockAchievementNotificationCentre(status: .notDetermined)
        let service = AchievementNotificationService(client: centre)

        let sent = await service.sendTestNotification(for: .silly)
        let requestCount = await centre.requestCount
        let scheduledIDs = await centre.scheduledIDs
        let requestIdentifiers = await centre.requestIdentifiers
        XCTAssertTrue(sent)
        XCTAssertEqual(requestCount, 1)
        XCTAssertEqual(scheduledIDs, [.chaosResearcher])
        XCTAssertTrue(requestIdentifiers.compactMap { $0 }.first?.hasPrefix("achievement.test.") == true)
    }

    private func achievement(_ id: AchievementID) -> Achievement {
        Achievement(id: id, name: "Test", description: "Test description", systemImage: "star", unlockedAt: .now)
    }

    private enum TestError: Error { case failed }
}

private extension MockAchievementNotificationCentre {
    func setSchedulingError(_ error: Error) {
        schedulingError = error
    }
}
