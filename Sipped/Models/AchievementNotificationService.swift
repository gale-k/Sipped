import Foundation
import Combine
import UserNotifications

// This app-facing status keeps UserNotifications types out of SwiftUI and makes every system state testable.
enum AchievementNotificationAuthorisationStatus: String, Equatable, Sendable {
    case notDetermined
    case denied
    case authorised
    case provisional
    case ephemeral

    var permitsDelivery: Bool {
        switch self {
        case .authorised, .provisional, .ephemeral: true
        case .notDetermined, .denied: false
        }
    }
}

enum AchievementNotificationPreference {
    // AppStorage keys live beside the service so delivery and Settings always share one source of truth.
    static let normalEnabledKey = "achievementNotifications.normalEnabled"
    static let sillyEnabledKey = "achievementNotifications.sillyEnabled"
}

// Notification payloads are versioned independently from the achievement rules. #51 can feed the
// same validated value into the central route queue without parsing notification copy.
nonisolated struct AchievementNotificationPayload: Equatable, Sendable {
    static let currentRouteVersion = 1
    static let achievementsDestination = "achievements"

    let routeVersion: Int
    let destinationRaw: String
    let scopeRaw: String
    let brandIDRaw: String?
    let achievementIDRaw: String
    let isTest: Bool

    init(achievement: Achievement, isTest: Bool = false) {
        routeVersion = Self.currentRouteVersion
        destinationRaw = Self.achievementsDestination
        achievementIDRaw = achievement.definitionID.rawValue
        self.isTest = isTest
        switch achievement.scope {
        case .global:
            scopeRaw = "all-enabled"
            brandIDRaw = nil
        case .brand(let brandID):
            scopeRaw = "brand"
            brandIDRaw = brandID.rawValue
        }
    }

    init?(userInfo: [AnyHashable: Any]) {
        // Notifications scheduled before #49 carried only a raw achievement ID. Preserve their
        // tap behaviour with the one lossless destination available: the all-enabled overview.
        if userInfo["routeVersion"] == nil,
           userInfo["destination"] == nil,
           let legacyIDRaw = userInfo["achievementID"] as? String,
           AchievementID(rawValue: legacyIDRaw) != nil {
            routeVersion = 0
            destinationRaw = Self.achievementsDestination
            scopeRaw = "all-enabled"
            brandIDRaw = nil
            achievementIDRaw = legacyIDRaw
            isTest = false
            return
        }

        guard let routeVersion = userInfo["routeVersion"] as? Int,
              routeVersion == Self.currentRouteVersion,
              let destinationRaw = userInfo["destination"] as? String,
              destinationRaw == Self.achievementsDestination,
              let scopeRaw = userInfo["scope"] as? String,
              let achievementIDRaw = userInfo["achievementID"] as? String,
              !achievementIDRaw.isEmpty,
              AchievementID(rawValue: achievementIDRaw) != nil,
              let isTest = userInfo["isTest"] as? Bool else { return nil }

        let brandIDRaw = userInfo["brandID"] as? String
        switch scopeRaw {
        case "all-enabled":
            guard brandIDRaw == nil else { return nil }
        case "brand":
            guard let brandIDRaw, !brandIDRaw.isEmpty else { return nil }
        default:
            return nil
        }

        self.routeVersion = routeVersion
        self.destinationRaw = destinationRaw
        self.scopeRaw = scopeRaw
        self.brandIDRaw = brandIDRaw
        self.achievementIDRaw = achievementIDRaw
        self.isTest = isTest
    }

    static func recoveryReasonForRejectedUserInfo(
        _ userInfo: [AnyHashable: Any]
    ) -> AppRouteRecoveryReason? {
        // The delegate ignores unrelated notification categories. Any payload containing one of
        // Sipped's route keys is ours and receives visible recovery instead of vanishing on tap.
        let containsRouteIdentity = userInfo["achievementID"] != nil
            || userInfo["routeVersion"] != nil
            || userInfo["destination"] != nil
        guard containsRouteIdentity else { return nil }
        if let routeVersion = userInfo["routeVersion"] as? Int,
           routeVersion != currentRouteVersion {
            return .unsupportedRouteVersion
        }
        return .malformedRoute
    }

    var userInfo: [AnyHashable: Any] {
        var values: [AnyHashable: Any] = [
            "routeVersion": routeVersion,
            "destination": destinationRaw,
            "scope": scopeRaw,
            "achievementID": achievementIDRaw,
            "isTest": isTest,
        ]
        if let brandIDRaw { values["brandID"] = brandIDRaw }
        return values
    }

    var routeScope: BrandScope {
        if scopeRaw == "brand", let brandIDRaw {
            return .brand(BrandID(rawValue: brandIDRaw))
        }
        return .allEnabled
    }

    var instanceID: AchievementInstanceID? {
        // Legacy payloads are deliberately unscoped and therefore cannot identify one instance.
        guard routeVersion == Self.currentRouteVersion,
              let achievementID = AchievementID(rawValue: achievementIDRaw) else { return nil }
        if scopeRaw == "brand", let brandIDRaw {
            return AchievementInstanceID(
                achievementID: achievementID,
                scope: .brand(BrandID(rawValue: brandIDRaw))
            )
        }
        return AchievementInstanceID(achievementID: achievementID, scope: .global)
    }

    var navigationRequest: AppNavigationRequest {
        // Legacy payloads did not prove an instance scope. They retain their safe all-enabled
        // overview, while current payloads preserve the exact global or per-brand achievement.
        guard let instanceID else {
            return AppNavigationRequest(
                selectedTab: .stats,
                scope: .allEnabled,
                path: [.achievements(.allEnabled)]
            )
        }
        return AppNavigationRequest(
            selectedTab: .stats,
            scope: routeScope,
            path: [.achievement(instanceID)]
        )
    }
}

// The asynchronous Sendable boundary supports clients on their own actor instead of inheriting
// the target's MainActor default. Each conformer keeps its state on its chosen actor.
nonisolated protocol AchievementNotificationCentreClient: Sendable {
    func authorisationStatus() async -> AchievementNotificationAuthorisationStatus
    func requestAuthorisation() async throws -> Bool
    func schedule(achievement: Achievement, requestIdentifier: String?) async throws
}

extension AchievementNotificationCentreClient {
    // This convenience call shares the client's nonisolated boundary and awaits its conformer;
    // production keeps stable IDs while debug tests can supply unique request identifiers.
    nonisolated func schedule(achievement: Achievement) async throws {
        try await schedule(achievement: achievement, requestIdentifier: nil)
    }
}

// Keep production notification construction and achievement metadata access on MainActor even
// though the asynchronous client interface can also be implemented by an independent actor.
// Explicit method annotations retain that boundary when satisfying nonisolated requirements.
@MainActor
struct SystemAchievementNotificationCentreClient: AchievementNotificationCentreClient {
    @MainActor
    func authorisationStatus() async -> AchievementNotificationAuthorisationStatus {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        case .authorized: return .authorised
        case .provisional: return .provisional
        case .ephemeral: return .ephemeral
        @unknown default: return .denied
        }
    }

    @MainActor
    func requestAuthorisation() async throws -> Bool {
        // Sipped only presents readable achievement alerts, so it requests no unused capabilities.
        try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    @MainActor
    func schedule(achievement: Achievement, requestIdentifier: String?) async throws {
        let content = UNMutableNotificationContent()
        content.title = "🏆 Achievement Unlocked"
        content.subtitle = achievement.name
        content.body = achievement.description
        content.sound = .default
        let isTest = requestIdentifier?.hasPrefix("achievement.test.") == true
        content.userInfo = AchievementNotificationPayload(
            achievement: achievement,
            isTest: isTest
        ).userInfo
        content.threadIdentifier = "achievement-unlocks"
        content.categoryIdentifier = "achievement-unlock"
        content.relevanceScore = 1
        content.interruptionLevel = .active

        // A stable request ID ensures the notification centre cannot accumulate duplicate pending entries.
        let request = UNNotificationRequest(
            identifier: requestIdentifier ?? "achievement.\(achievement.id.stableRawValue)",
            content: content,
            trigger: nil
        )
        try await UNUserNotificationCenter.current().add(request)
    }
}

@MainActor
final class AchievementNotificationService: ObservableObject {
    @Published private(set) var authorisationStatus: AchievementNotificationAuthorisationStatus = .notDetermined
    @Published private(set) var permissionError: String?

    private let client: any AchievementNotificationCentreClient
    private var shouldRebaselineOnNextChange = false

    init(client: any AchievementNotificationCentreClient) {
        self.client = client
    }

    convenience init() {
        self.init(client: SystemAchievementNotificationCentreClient())
    }

    func refreshAuthorisationStatus() async {
        authorisationStatus = await client.authorisationStatus()
    }

    func requestAuthorisationIfNeeded() async {
        await refreshAuthorisationStatus()
        guard authorisationStatus == .notDetermined else { return }

        do {
            _ = try await client.requestAuthorisation()
            permissionError = nil
        } catch {
            // Permission failures are surfaced in Settings and never interrupt achievement tracking.
            permissionError = error.localizedDescription
        }
        await refreshAuthorisationStatus()
    }

    func deliver(_ achievement: Achievement, categoryEnabled: Bool) async {
        guard categoryEnabled else { return }
        await refreshAuthorisationStatus()
        guard authorisationStatus.permitsDelivery else { return }

        do {
            try await client.schedule(
                achievement: achievement,
                requestIdentifier: "achievement.\(achievement.id.stableRawValue)"
            )
        } catch {
            // Delivery is best-effort; an error must not undo or block the achievement itself.
            permissionError = error.localizedDescription
        }
    }

    func sendTestNotification(for category: AchievementNotificationCategory) async -> Bool {
        // The tester follows the real permission path, but uses synthetic content so it cannot alter achievement history.
        await requestAuthorisationIfNeeded()
        guard authorisationStatus.permitsDelivery else { return false }

        let categoryName = category == .normal ? "Normal" : "Silly"
        let testAchievement = Achievement(
            id: category == .normal ? .firstSip : .chaosResearcher,
            name: "\(categoryName) Notification Test",
            description: "This is how a \(categoryName.lowercased()) achievement will look when it unlocks.",
            systemImage: category == .normal ? "rosette" : "party.popper.fill",
            unlockedAt: .now
        )

        do {
            try await client.schedule(
                achievement: testAchievement,
                // A unique identifier prevents one debug notification from replacing a previous test in Notification Centre.
                requestIdentifier: "achievement.test.\(UUID().uuidString)"
            )
            permissionError = nil
            return true
        } catch {
            permissionError = error.localizedDescription
            return false
        }
    }

    func suppressNextTransitionForExternalDataChange() {
        // Imports/restores change achievement truth but are never notification-worthy user unlock actions.
        shouldRebaselineOnNextChange = true
    }

    func consumeExternalDataRebaselineRequest() -> Bool {
        defer { shouldRebaselineOnNextChange = false }
        return shouldRebaselineOnNextChange
    }
}
