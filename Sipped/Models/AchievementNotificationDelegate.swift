import Foundation
import UserNotifications

extension Notification.Name {
    static let achievementNotificationTapped = Notification.Name("achievementNotificationTapped")
}

// The delegate is retained for the process lifetime because UNUserNotificationCenter holds it weakly.
final class AchievementNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = AchievementNotificationDelegate()

    static func install() {
        UNUserNotificationCenter.current().delegate = shared
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        // Foreground unlocks remain visible as an extension of Sipped's existing in-app celebration.
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard let payload = AchievementNotificationPayload(
            userInfo: response.notification.request.content.userInfo
        ) else { return }
        await MainActor.run {
            NotificationCenter.default.post(
                name: .achievementNotificationTapped,
                object: payload
            )
        }
    }
}
