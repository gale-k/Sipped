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
    @State private var homeBrandID: BrandID?
    @State private var homeCollectionPath: [CollectionDestination] = []
    @State private var logPath: [Can] = []
    @State private var randomPath: [Can] = []
    @State private var statsPath: [Can] = []
    @State private var statsTimelineReplayID = UUID()
    @State private var showsAchievements = false

    private var appearanceMode: SippedAppearanceMode {
        SippedAppearanceMode(rawValue: appearanceModeRaw) ?? .system
    }

    private var themeRefreshID: String {
        // Changing this identity forces every tab child to rebuild from the newly selected theme palette.
        "\(appThemeRaw)-\(appearanceModeRaw)"
    }

    var body: some View {
        // Build one achievement snapshot per root update and share it with the task identifier and
        // notification work. Rebuilding it inside the task doubled every collection-wide pass.
        let achievementSnapshot = AchievementEngine.makeSnapshot(cans: cans, allTags: allTags)
        let achievementSignature = achievementSnapshot.achievements
            .map { "\($0.id.rawValue):\($0.isUnlocked)" }
            .joined(separator: "|")

        ZStack {
            TabView(selection: Binding(
                get: { selectedTab },
                set: { newTab in
                    let isReselectingCurrentTab = newTab == selectedTab
                    // Switching tabs preserves each stack. An explicit reselect is the familiar
                    // pop-to-root gesture and is the only time a tab's navigation path is cleared.
                    if isReselectingCurrentTab {
                        switch newTab {
                        case 0:
                            // Home has one native stack: clear both its selected brand destination
                            // and any deeper collection route on an explicit tab reselect.
                            homeBrandID = nil
                            homeCollectionPath = []
                        case 1: logPath = []
                        case 2: randomPath = []
                        case 3: statsPath = []
                        default: break
                        }
                    }
                    if newTab == 3, !isReselectingCurrentTab {
                        statsTimelineReplayID = UUID()
                    }
                    selectedTab = newTab
                }
            )) {
                FridgeHomeView(
                    selectedBrandID: $homeBrandID,
                    collectionPath: $homeCollectionPath,
                    openLog: { selectedTab = 1 },
                    openRandom: { selectedTab = 2 }
                )
                    // Home replaces Collection as the multi-brand landing surface. Brand sections
                    // preserve stable identity before opening their scoped collection.
                    // Rebuild each tab's root screen when the palette changes without kicking the user
                    // back to the first tab or clearing every navigation state at once.
                    .id("\(themeRefreshID)-home")
                    .tabItem { Label("Home", systemImage: "refrigerator.fill") }
                    .tag(0)

                DrinkLogView(navigationPath: $logPath)
                    .id("\(themeRefreshID)-log")
                    .tabItem { Label("Log", systemImage: "calendar.badge.clock") }
                    .tag(1)

                RandomDrinkView(navigationPath: $randomPath)
                    .id("\(themeRefreshID)-random")
                    .tabItem { Label("Random", systemImage: "shuffle") }
                    .tag(2)

                StatsView(
                    navigationPath: $statsPath,
                    showsAchievements: $showsAchievements,
                    timelineReplayID: statsTimelineReplayID
                )
                    .id("\(themeRefreshID)-stats")
                    .tabItem { Label("Stats", systemImage: "chart.bar.xaxis") }
                    .tag(3)

                // Explicit ownership avoids a fragile environment lookup while SwiftUI constructs this tab.
                SettingsView(notificationService: achievementNotificationService)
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
            if achievementNotificationService.consumeExternalDataRebaselineRequest() {
                achievementUnlockTracker.rebaseline(achievementSnapshot)
                return
            }
            for achievement in achievementUnlockTracker.newlyEligibleAchievements(in: achievementSnapshot) {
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
}

#Preview {
    RootView()
        .environmentObject(BrandPreferencesController(
            document: .defaultDocument(legacyThemeRawID: SippedAppTheme.classic.rawValue)
        ))
        .environmentObject(FridgeLayoutController(
            document: .defaultDocument(preferences: .defaultDocument())
        ))
        .modelContainer(
            for: [Can.self, Tag.self, ExpeditionPack.self, ExpeditionItem.self, GlobalDrinkAssociation.self],
            inMemory: true
        )
}
