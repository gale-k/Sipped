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
}

@MainActor
final class AchievementNotificationService: ObservableObject {
    @Published private(set) var authorisationStatus: AchievementNotificationAuthorisationStatus = .notDetermined
    @Published private(set) var permissionError: String?

    private let client: any AchievementNotificationCentreClient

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
}
