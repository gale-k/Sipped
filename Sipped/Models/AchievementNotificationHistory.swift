import Foundation

// Persistence is versioned so future identifier migrations can be introduced without replaying old unlocks.
final class AchievementNotificationHistory {
    private static let currentVersion = 1
    private let defaults: UserDefaults
    private let versionKey: String
    private let handledKey: String

    init(defaults: UserDefaults = .standard, keyPrefix: String = "achievementNotifications.history") {
        self.defaults = defaults
        versionKey = "\(keyPrefix).version"
        handledKey = "\(keyPrefix).handledIDs"
    }

    var handledIDs: Set<AchievementID> {
        let rawValues = defaults.stringArray(forKey: handledKey) ?? []
        return Set(rawValues.compactMap(AchievementID.init(rawValue:)))
    }

    func markHandled(_ ids: Set<AchievementID>) {
        guard !ids.isEmpty else { return }
        let combined = handledIDs.union(ids).map(\.rawValue).sorted()
        defaults.set(combined, forKey: handledKey)
        defaults.set(Self.currentVersion, forKey: versionKey)
    }
}

@MainActor
final class AchievementUnlockTracker {
    private let history: AchievementNotificationHistory
    private var previousUnlockedIDs: Set<AchievementID>?

    init(history: AchievementNotificationHistory) {
        self.history = history
    }

    convenience init() {
        self.init(history: AchievementNotificationHistory())
    }

    func newlyEligibleAchievements(in snapshot: AchievementSnapshot) -> [Achievement] {
        let unlocked = snapshot.achievements.filter(\.isUnlocked)
        let unlockedIDs = Set(unlocked.map(\.id))

        guard let previousUnlockedIDs else {
            // The first snapshot is an upgrade/launch baseline and must never produce retroactive notifications.
            history.markHandled(unlockedIDs)
            self.previousUnlockedIDs = unlockedIDs
            return []
        }

        let transitionedIDs = unlockedIDs.subtracting(previousUnlockedIDs)
        self.previousUnlockedIDs = unlockedIDs
        let eligibleIDs = transitionedIDs.subtracting(history.handledIDs)

        // Mark first so scheduling errors, disabled preferences, or later relocking can never replay an unlock.
        history.markHandled(transitionedIDs)
        return unlocked.filter { eligibleIDs.contains($0.id) }
    }

    func rebaseline(_ snapshot: AchievementSnapshot) {
        // Imports and restores update achievement truth while deliberately suppressing notification events.
        let unlockedIDs = Set(snapshot.achievements.filter(\.isUnlocked).map(\.id))
        history.markHandled(unlockedIDs)
        previousUnlockedIDs = unlockedIDs
    }
}
