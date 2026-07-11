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

// A narrow client protocol lets tests model permission decisions without displaying a system prompt.
protocol AchievementNotificationCentreClient: Sendable {
    func authorisationStatus() async -> AchievementNotificationAuthorisationStatus
    func requestAuthorisation() async throws -> Bool
    func schedule(achievement: Achievement, requestIdentifier: String?) async throws
}

extension AchievementNotificationCentreClient {
    // Production deliveries keep the stable achievement identifier; debug tests can override it so repeated taps remain visible.
    func schedule(achievement: Achievement) async throws {
        try await schedule(achievement: achievement, requestIdentifier: nil)
    }
}

struct SystemAchievementNotificationCentreClient: AchievementNotificationCentreClient {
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

    func requestAuthorisation() async throws -> Bool {
        // Sipped only presents readable achievement alerts, so it requests no unused capabilities.
        try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    func schedule(achievement: Achievement, requestIdentifier: String?) async throws {
        let content = UNMutableNotificationContent()
        content.title = "🏆 Achievement Unlocked"
        content.subtitle = achievement.name
        content.body = achievement.description
        content.sound = .default
        content.userInfo = ["achievementID": achievement.id.rawValue]
        content.threadIdentifier = "achievement-unlocks"
        content.categoryIdentifier = "achievement-unlock"
        content.relevanceScore = 1
        content.interruptionLevel = .active

        // A stable request ID ensures the notification centre cannot accumulate duplicate pending entries.
        let request = UNNotificationRequest(
            identifier: requestIdentifier ?? "achievement.\(achievement.id.rawValue)",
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
            try await client.schedule(achievement: achievement)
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
