import SwiftUI
import SwiftData

struct RootView: View {
    @Query private var cans: [Can]
    @Query(sort: \Tag.name) private var allTags: [Tag]
    @AppStorage(SippedAppearanceMode.storageKey) private var appearanceModeRaw: String = SippedAppearanceMode.system.rawValue
    // Listen to the app theme here so the entire tab hierarchy redraws immediately when the palette changes.
    @AppStorage(SippedAppTheme.storageKey) private var appThemeRaw: String = SippedAppTheme.classic.rawValue
    @StateObject private var sipLogAnimator = SipLoggingAnimationCoordinator()
    @StateObject private var achievementNotificationService = AchievementNotificationService()
    @State private var achievementUnlockTracker = AchievementUnlockTracker()
    @AppStorage(AchievementNotificationPreference.normalEnabledKey) private var normalAchievementNotificationsEnabled = false
    @AppStorage(AchievementNotificationPreference.sillyEnabledKey) private var sillyAchievementNotificationsEnabled = false
    @State private var selectedTab: Int = 0
    @State private var collectionPath: [CollectionDestination] = []
    @State private var logPath: [Can] = []
    @State private var randomPath: [Can] = []
    @State private var statsPath: [Can] = []
    @State private var statsTimelineReplayID = UUID()
    @State private var showsAchievements = false

    private var achievementSignature: String {
        let snapshot = AchievementEngine.makeSnapshot(cans: cans, allTags: allTags)
        return snapshot.achievements.map { "\($0.id.rawValue):\($0.isUnlocked)" }.joined(separator: "|")
    }

    private var appearanceMode: SippedAppearanceMode {
        SippedAppearanceMode(rawValue: appearanceModeRaw) ?? .system
    }

    private var themeRefreshID: String {
        // Changing this identity forces every tab child to rebuild from the newly selected theme palette.
        "\(appThemeRaw)-\(appearanceModeRaw)"
    }

    var body: some View {
        ZStack {
            TabView(selection: Binding(
                get: { selectedTab },
                set: { newTab in
                    // Refresh the stats timeline token whenever the user returns to the Stats tab so
                    // the growth line replays from the start instead of staying visually "done".
                    if newTab == 3 {
                        statsTimelineReplayID = UUID()
                    }
                    switch newTab {
                    case 0: collectionPath = []
                    case 1: logPath = []
                    case 2: randomPath = []
                    case 3: statsPath = []
                    default: break
                    }
                    selectedTab = newTab
                }
            )) {
                CollectionView(navigationPath: $collectionPath)
                    // TabView owns selected-tab visibility. Fading this always-mounted Collection
                    // child to zero during departure briefly exposed UIKit's white tab surface
                    // before the newly selected Stats hierarchy had rendered.
                    // Rebuild each tab's root screen when the palette changes without kicking the user
                    // back to the first tab or clearing every navigation state at once.
                    .id("\(themeRefreshID)-collection")
                    .tabItem { Label("Collection", systemImage: "square.grid.2x2.fill") }
                    .tag(0)

                tabContent(isSelected: selectedTab == 1) {
                    DrinkLogView(navigationPath: $logPath)
                }
                    .id("\(themeRefreshID)-log")
                    .tabItem { Label("Log", systemImage: "calendar.badge.clock") }
                    .tag(1)

                tabContent(isSelected: selectedTab == 2) {
                    RandomDrinkView(navigationPath: $randomPath)
                }
                    .id("\(themeRefreshID)-random")
                    .tabItem { Label("Random", systemImage: "shuffle") }
                    .tag(2)

                tabContent(isSelected: selectedTab == 3) {
                    StatsView(
                        navigationPath: $statsPath,
                        showsAchievements: $showsAchievements,
                        timelineReplayID: statsTimelineReplayID
                    )
                }
                    .id("\(themeRefreshID)-stats")
                    .tabItem { Label("Stats", systemImage: "chart.bar.xaxis") }
                    .tag(3)

                tabContent(isSelected: selectedTab == 4) {
                    // Explicit ownership avoids a fragile environment lookup while SwiftUI lazily constructs this tab.
                    SettingsView(notificationService: achievementNotificationService)
                }
                    .id("\(themeRefreshID)-settings")
                    .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                    .tag(4)
            }
            .environmentObject(sipLogAnimator)
            .environmentObject(achievementNotificationService)

            SipLogFlightOverlay()
                .environmentObject(sipLogAnimator)
                .allowsHitTesting(false)
        }
        .onPreferenceChange(SipLogLandingTargetPreferenceKey.self) { frame in
            sipLogAnimator.updateLandingFrame(frame)
        }
        .task(id: achievementSignature) {
            let snapshot = AchievementEngine.makeSnapshot(cans: cans, allTags: allTags)
            if achievementNotificationService.consumeExternalDataRebaselineRequest() {
                achievementUnlockTracker.rebaseline(snapshot)
                return
            }
            for achievement in achievementUnlockTracker.newlyEligibleAchievements(in: snapshot) {
                let enabled = achievement.notificationCategory == .normal
                    ? normalAchievementNotificationsEnabled
                    : sillyAchievementNotificationsEnabled
                await achievementNotificationService.deliver(achievement, categoryEnabled: enabled)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .achievementNotificationTapped)) { _ in
            // Notification taps use the root navigation owner so every platform follows one route.
            selectedTab = 3
            statsPath = []
            showsAchievements = true
        }
        // Keeping the root container themed prevents the default system background from peeking through transitions.
        .sippedScreenBackground()
        .tint(.monsterGreen)
        .sippedThemeResponsive()
        // The user-selected app appearance overrides the OS only when Light or Dark is chosen.
        .preferredColorScheme(appearanceMode.colorScheme)
    }

    @ViewBuilder
    private func tabContent<Content: View>(isSelected: Bool, @ViewBuilder content: () -> Content) -> some View {
        if isSelected {
            content()
        } else {
            // Hidden tabs keep their tab bar item without building expensive or crash-prone screen bodies at launch.
            Color.clear
        }
    }
}

#Preview {
    RootView()
        .modelContainer(
            for: [Can.self, Tag.self, ExpeditionPack.self, ExpeditionItem.self, GlobalDrinkAssociation.self],
            inMemory: true
        )
}
