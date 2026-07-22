import Foundation
import SwiftUI

// One durable key is the source of truth for every wishlist presentation decision. The stored
// drink status remains independent, so hiding the feature can never mutate collection data.
nonisolated enum WishlistFeaturePreference {
  static let storageKey = "showWishlistFeatures"
  static let defaultValue = true

  static func isEnabled(in defaults: UserDefaults = SippedProcessDefaults.current) -> Bool {
    // UserDefaults.bool returns false for an absent key, so inspect the object first to preserve
    // the issue's default-on compatibility contract for existing and newly installed users.
    defaults.object(forKey: storageKey) as? Bool ?? defaultValue
  }
}

// Shared policy keeps feature-aware screens from inventing independent visibility rules. It only
// changes presentation; model, migration, backup and synchronisation code continues to see all
// three stored statuses.
nonisolated enum WishlistFeatureVisibility {
  static func statuses(isEnabled: Bool) -> [CanStatus] {
    CanStatus.allCases.filter { presents(status: $0, isEnabled: isEnabled) }
  }

  static func presents(status: CanStatus, isEnabled: Bool) -> Bool {
    isEnabled || status != .wishlist
  }

  static func presents(statusRawValue: String?, isEnabled: Bool) -> Bool {
    guard let statusRawValue,
      let status = CanStatus(rawValue: statusRawValue)
    else { return true }
    return presents(status: status, isEnabled: isEnabled)
  }

  static func sanitisedStatuses(_ statuses: Set<CanStatus>, isEnabled: Bool) -> Set<CanStatus> {
    Set(statuses.filter { presents(status: $0, isEnabled: isEnabled) })
  }

  static func sanitisedSelection(_ status: CanStatus?, isEnabled: Bool) -> CanStatus? {
    guard let status, presents(status: status, isEnabled: isEnabled) else { return nil }
    return status
  }

  static func presents(achievementID: AchievementID, isEnabled: Bool) -> Bool {
    // "One of Each" depends on the hidden third status even though its copy does not name it.
    isEnabled || ![.wishfulThinking, .windowShopper, .oneOfEach].contains(achievementID)
  }

  static func achievementSnapshot(
    _ snapshot: AchievementSnapshot,
    isEnabled: Bool
  ) -> AchievementSnapshot {
    AchievementSnapshot(
      achievements: snapshot.achievements.filter {
        presents(achievementID: $0.definitionID, isEnabled: isEnabled)
      }
    )
  }

  static func expeditionState(
    _ state: ExpeditionItemState,
    isEnabled: Bool
  ) -> ExpeditionItemState {
    // A hidden wishlisted match is presented as missing without changing the underlying match or
    // association. Re-enabling the feature therefore restores the exact prior expedition state.
    !isEnabled && state == .wishlisted ? .missing : state
  }

  static func expeditionMissingCount(
    missing: Int,
    wishlisted: Int,
    isEnabled: Bool
  ) -> Int {
    isEnabled ? missing : missing + wishlisted
  }

  static func expeditionWishlistedCount(_ count: Int, isEnabled: Bool) -> Int {
    isEnabled ? count : 0
  }
}

private struct WishlistFeaturesEnabledEnvironmentKey: EnvironmentKey {
  // Previews and isolated leaf hosts retain production's default-on behaviour unless a test or
  // parent explicitly injects the disabled state.
  static let defaultValue = WishlistFeaturePreference.defaultValue
}

extension EnvironmentValues {
  var wishlistFeaturesEnabled: Bool {
    get { self[WishlistFeaturesEnabledEnvironmentKey.self] }
    set { self[WishlistFeaturesEnabledEnvironmentKey.self] = newValue }
  }
}
