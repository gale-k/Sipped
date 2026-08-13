import SwiftData
import SwiftUI

nonisolated enum AchievementNotificationAnalysisPolicy {
    static func shouldAnalyse(normalEnabled: Bool, sillyEnabled: Bool) -> Bool {
        // With neither delivery category enabled there is no notification work to perform. The
        // observer rebaselines before resuming, so unlocks earned while dormant cannot replay.
        normalEnabled || sillyEnabled
    }
}

// This zero-size leaf owns the broad collection observation needed for achievement notifications.
// Keeping it outside RootView means a tag or drink mutation updates this worker rather than
// invalidating the complete three-tab navigation tree.
struct AchievementNotificationObserver: View, Equatable {
    let notificationService: AchievementNotificationService

    @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
    @Query private var cans: [Can]
    @Query(sort: \Tag.name) private var allTags: [Tag]
    @AppStorage(AchievementNotificationPreference.normalEnabledKey)
    private var normalNotificationsEnabled = false
    @AppStorage(AchievementNotificationPreference.sillyEnabledKey)
    private var sillyNotificationsEnabled = false
    @StateObject private var snapshotCache = AchievementSnapshotCache()
    @State private var unlockTracker = AchievementUnlockTracker()
    @State private var requiresRebaselineAfterDormancy = false

    static func == (
        lhs: AchievementNotificationObserver,
        rhs: AchievementNotificationObserver
    ) -> Bool {
        // The process-wide service has stable reference identity. Query and AppStorage changes
        // still invalidate this leaf through their own DynamicProperty subscriptions.
        lhs.notificationService === rhs.notificationService
    }

    var body: some View {
        Group {
            if shouldAnalyseAchievements {
                activeObservation
            } else {
                Color.clear
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
        }
        .onChange(of: shouldAnalyseAchievements) { wasActive, isActive in
            if wasActive && !isActive {
                // Preserve the existing no-replay contract across a period in which collection
                // mutations are deliberately not scanned because every delivery category is off.
                requiresRebaselineAfterDormancy = true
            }
        }
    }

    private var shouldAnalyseAchievements: Bool {
        AchievementNotificationAnalysisPolicy.shouldAnalyse(
            normalEnabled: normalNotificationsEnabled,
            sillyEnabled: sillyNotificationsEnabled
        )
    }

    private var activeObservation: some View {
        // Build one snapshot per observed data revision and share it with the task identifier and
        // delivery pass. The cache prevents notification-service updates from repeating the engine.
        let calendar = Calendar.current
        let revision = AchievementSnapshotCache.revision(
            cans: cans,
            tags: allTags,
            calendar: calendar
        )
        let snapshot = snapshotCache.snapshot(revision: revision) {
            AchievementEngine.makeAllInstancesSnapshot(
                cans: cans,
                allTags: allTags,
                calendar: calendar
            )
        }
        let unlockSignature = snapshot.achievements
            .map { "\($0.id.stableRawValue):\($0.isUnlocked)" }
            .joined(separator: "|")
        // The data revision is part of the task identity even when unlock truth is unchanged. An
        // import rebaseline request is therefore consumed immediately instead of suppressing a
        // later, unrelated achievement notification.
        let deliverySignature = "\(revision)|\(unlockSignature)"

        return Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .task(id: deliverySignature) {
                await deliverNewlyEligibleAchievements(from: snapshot)
            }
    }

    private func deliverNewlyEligibleAchievements(
        from snapshot: AchievementSnapshot
    ) async {
        if requiresRebaselineAfterDormancy {
            // Mark every unlock accumulated while delivery was disabled before considering a new
            // notification. This matches the previous always-observing behaviour without its O(n)
            // launch and mutation cost while both categories are disabled.
            requiresRebaselineAfterDormancy = false
            unlockTracker.rebaseline(snapshot)
            return
        }
        if notificationService.consumeExternalDataRebaselineRequest() {
            unlockTracker.rebaseline(snapshot)
            return
        }

        for achievement in unlockTracker.newlyEligibleAchievements(in: snapshot) {
            // The tracker still consumes hidden unlocks so re-enabling the UI cannot deliver a
            // delayed wishlist notification for work completed while the feature was hidden.
            guard WishlistFeatureVisibility.presents(
                achievementID: achievement.definitionID,
                isEnabled: wishlistFeaturesEnabled
            ) else { continue }
            let isEnabled = achievement.notificationCategory == .normal
                ? normalNotificationsEnabled
                : sillyNotificationsEnabled
            await notificationService.deliver(
                achievement,
                categoryEnabled: isEnabled
            )
        }
    }
}
