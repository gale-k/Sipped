import Foundation
import UserNotifications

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
        let userInfo = response.notification.request.content.userInfo
        guard let payload = AchievementNotificationPayload(userInfo: userInfo) else {
            guard let reason = AchievementNotificationPayload
                .recoveryReasonForRejectedUserInfo(userInfo) else { return }
            await MainActor.run {
                // Malformed and future-version payloads enter the same visible recovery seam as
                // invalid URLs instead of being silently discarded by the delegate.
                AppRouteInbox.shared.enqueueRejectedNotification(reason: reason)
            }
            return
        }
        await MainActor.run {
            // The process inbox exists before RootView, so cold-launch responses cannot disappear
            // between the notification delegate callback and persistence/startup restoration.
            AppRouteInbox.shared.enqueueNotification(payload.navigationRequest)
        }
    }
}
