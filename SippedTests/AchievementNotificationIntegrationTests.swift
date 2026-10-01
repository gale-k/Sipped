import XCTest
@testable import Sipped

// The production protocol inherits MainActor isolation. Keep this test double on the same actor
// so the complete unit target can compile while still exercising asynchronous notification calls.
@MainActor
final class MockAchievementNotificationCentre: AchievementNotificationCentreClient {
    var status: AchievementNotificationAuthorisationStatus
    var requestCount = 0
    var scheduledIDs: [AchievementInstanceID] = []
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
        // Achievement metadata and mock state now share the protocol's MainActor boundary.
        scheduledIDs.append(achievement.id)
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
        XCTAssertEqual(
            scheduledIDs,
            [AchievementInstanceID(achievementID: .chaosResearcher, scope: .global)]
        )
        XCTAssertTrue(requestIdentifiers.compactMap { $0 }.first?.hasPrefix("achievement.test.") == true)
    }

    func testProductionRequestsUseDistinctStableBrandIdentities() async {
        let centre = MockAchievementNotificationCentre(status: .authorised)
        let service = AchievementNotificationService(client: centre)
        let monster = achievement(.collector, scope: .brand(.monsterEnergy))
        let redBull = achievement(.collector, scope: .brand(.redBull))

        await service.deliver(monster, categoryEnabled: true)
        await service.deliver(redBull, categoryEnabled: true)
        await service.deliver(monster, categoryEnabled: true)

        let identifiers = await centre.requestIdentifiers.compactMap { $0 }
        XCTAssertEqual(identifiers[0], "achievement.brand.monster-energy.collector")
        XCTAssertEqual(identifiers[1], "achievement.brand.red-bull.collector")
        XCTAssertEqual(identifiers[2], identifiers[0])
    }

    func testVersionedPayloadPreservesScopeAndRejectsMalformedRoutes() {
        let redBull = achievement(.collector, scope: .brand(.redBull))
        let payload = AchievementNotificationPayload(achievement: redBull)

        XCTAssertEqual(AchievementNotificationPayload(userInfo: payload.userInfo), payload)
        XCTAssertEqual(payload.routeScope, .brand(.redBull))
        XCTAssertEqual(
            payload.instanceID,
            AchievementInstanceID(achievementID: .collector, scope: .brand(.redBull))
        )
        XCTAssertEqual(
            payload.navigationRequest,
            AppNavigationRequest(
                selectedTab: .stats,
                scope: .brand(.redBull),
                path: [
                    .achievement(
                        AchievementInstanceID(
                            achievementID: .collector,
                            scope: .brand(.redBull)
                        )
                    )
                ]
            )
        )

        var malformed = payload.userInfo
        malformed["routeVersion"] = 99
        XCTAssertNil(AchievementNotificationPayload(userInfo: malformed))
        XCTAssertEqual(
            AchievementNotificationPayload.recoveryReasonForRejectedUserInfo(malformed),
            .unsupportedRouteVersion
        )
        malformed = payload.userInfo
        malformed.removeValue(forKey: "brandID")
        XCTAssertNil(AchievementNotificationPayload(userInfo: malformed))
        XCTAssertEqual(
            AchievementNotificationPayload.recoveryReasonForRejectedUserInfo(malformed),
            .malformedRoute
        )
        XCTAssertNil(
            AchievementNotificationPayload.recoveryReasonForRejectedUserInfo(["unrelated": true])
        )
    }

    func testPayloadParsingPreservesIdentityAndLeavesSemanticChecksToRouteValidator() {
        let base: [AnyHashable: Any] = [
            "routeVersion": 1,
            "destination": "achievements",
            "scope": "brand",
            "brandID": BrandID.redBull.rawValue,
            "achievementID": AchievementID.collector.rawValue,
            "isTest": false,
        ]
        XCTAssertNotNil(AchievementNotificationPayload(userInfo: base))

        var invalid = base
        invalid["achievementID"] = "future-achievement"
        XCTAssertNil(AchievementNotificationPayload(userInfo: invalid))

        var structurallyValid = base
        structurallyValid["brandID"] = "future-brand"
        let unknownBrandPayload = AchievementNotificationPayload(userInfo: structurallyValid)
        XCTAssertEqual(unknownBrandPayload?.routeScope, .brand(BrandID(rawValue: "future-brand")))

        structurallyValid = base
        structurallyValid["achievementID"] = AchievementID.firstSip.rawValue
        let impossibleScopePayload = AchievementNotificationPayload(userInfo: structurallyValid)
        XCTAssertNotNil(impossibleScopePayload)
        XCTAssertEqual(
            recoveryReason(for: impossibleScopePayload?.navigationRequest),
            .unsupportedDestination
        )

        structurallyValid = base
        structurallyValid["scope"] = "all-enabled"
        structurallyValid.removeValue(forKey: "brandID")
        let impossibleGlobalPayload = AchievementNotificationPayload(userInfo: structurallyValid)
        XCTAssertNotNil(impossibleGlobalPayload)
        XCTAssertEqual(
            recoveryReason(for: impossibleGlobalPayload?.navigationRequest),
            .unsupportedDestination
        )
    }

    func testLegacyNotificationPayloadStillOpensAllEnabledAchievements() throws {
        let payload = try XCTUnwrap(AchievementNotificationPayload(userInfo: [
            "achievementID": AchievementID.collector.rawValue
        ]))

        XCTAssertEqual(payload.routeVersion, 0)
        XCTAssertEqual(payload.routeScope, .allEnabled)
        XCTAssertNil(payload.instanceID)
        XCTAssertEqual(
            payload.navigationRequest,
            AppNavigationRequest(
                selectedTab: .stats,
                scope: .allEnabled,
                path: [.achievements(.allEnabled)]
            )
        )
    }

    private func achievement(
        _ id: AchievementID,
        scope: AchievementInstanceScope = .global
    ) -> Achievement {
        Achievement(
            id: id,
            name: "Test",
            description: "Test description",
            systemImage: "star",
            unlockedAt: .now,
            scope: scope
        )
    }

    private func recoveryReason(
        for request: AppNavigationRequest?
    ) -> AppRouteRecoveryReason? {
        guard let request else { return nil }
        var preferences = BrandPreferencesDocument.legacySeedDocument()
        preferences.setEnabled(true, for: .redBull)
        let result = AppRouteValidator.validate(
            request,
            preferences: preferences,
            inventory: AppNavigationInventory()
        )
        guard case .recovery(let recovery) = result else { return nil }
        return recovery.reason
    }

    private enum TestError: Error { case failed }
}

private extension MockAchievementNotificationCentre {
    func setSchedulingError(_ error: Error) {
        schedulingError = error
    }
}
