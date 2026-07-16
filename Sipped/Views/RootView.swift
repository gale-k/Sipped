import SwiftUI
import SwiftData

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
    @Query private var cans: [Can]
    @Query(sort: \Tag.name) private var allTags: [Tag]
    @Query private var expeditionPacks: [ExpeditionPack]
    @AppStorage(SippedAppearanceMode.storageKey) private var appearanceModeRaw: String = SippedAppearanceMode.system.rawValue
    @StateObject private var sipLogAnimator = SipLoggingAnimationCoordinator()
    @StateObject private var achievementNotificationService = AchievementNotificationService()
    @StateObject private var achievementSnapshotCache = AchievementSnapshotCache()
    @State private var achievementUnlockTracker = AchievementUnlockTracker()
    @AppStorage(AchievementNotificationPreference.normalEnabledKey) private var normalAchievementNotificationsEnabled = false
    @AppStorage(AchievementNotificationPreference.sillyEnabledKey) private var sillyAchievementNotificationsEnabled = false
    @StateObject private var homeRouter = AppRouter(tab: .home)
    @StateObject private var logRouter = AppRouter(tab: .log)
    @StateObject private var randomRouter = AppRouter(tab: .random)
    @StateObject private var statsRouter = AppRouter(tab: .stats)
    @StateObject private var settingsRouter = AppRouter(tab: .settings)
    @State private var selectedTab: AppTab = .home
    @State private var hasRestoredStartup = false
    @State private var isRestoringStartup = false
    @State private var statsTimelineReplayID = UUID()

    private var appearanceMode: SippedAppearanceMode {
        SippedAppearanceMode(rawValue: appearanceModeRaw) ?? .system
    }

    private var selectedTabBinding: Binding<AppTab> {
        Binding(
            get: { selectedTab },
            set: handleTabSelection
        )
    }

    var body: some View {
        // Build one achievement snapshot per root update and share it with the task identifier and
        // notification work. Rebuilding it inside the task doubled every collection-wide pass.
        let achievementCalendar = Calendar.current
        let achievementRevision = AchievementSnapshotCache.revision(
            cans: cans,
            tags: allTags,
            calendar: achievementCalendar
        )
        let achievementSnapshot = achievementSnapshotCache.snapshot(revision: achievementRevision) {
            AchievementEngine.makeAllInstancesSnapshot(
                cans: cans,
                allTags: allTags,
                calendar: achievementCalendar
            )
        }
        let achievementSignature = achievementSnapshot.achievements
            .map { "\($0.id.stableRawValue):\($0.isUnlocked)" }
            .joined(separator: "|")

        rootContent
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
        .onReceive(NotificationCenter.default.publisher(for: .achievementNotificationTapped)) { notification in
            guard let payload = notification.object as? AchievementNotificationPayload else { return }
            // #49 preserves the exact scope and brand now. #51 will move this validated payload
            // into the cold-launch consume-once route queue and use `instanceID` for focus without
            // changing this contract; today's route model intentionally carries feature scope only.
            selectedTab = .stats
            statsRouter.scope = payload.routeScope
            statsRouter.path = [.achievements(payload.routeScope)]
        }
        .task {
            await restoreStartupIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .inactive || phase == .background else { return }
            recordNavigationSnapshot()
        }
        .onChange(of: selectedTab) { _, _ in recordNavigationSnapshot() }
        .onChange(of: homeRouter.path) { _, _ in recordNavigationSnapshot() }
        .onChange(of: logRouter.path) { _, _ in recordNavigationSnapshot() }
        .onChange(of: randomRouter.path) { _, _ in recordNavigationSnapshot() }
        .onChange(of: statsRouter.path) { _, _ in recordNavigationSnapshot() }
        .onChange(of: settingsRouter.path) { _, _ in recordNavigationSnapshot() }
        .onChange(of: homeRouter.scope) { _, _ in recordNavigationSnapshot() }
        .onChange(of: logRouter.scope) { _, _ in recordNavigationSnapshot() }
        .onChange(of: randomRouter.scope) { _, _ in recordNavigationSnapshot() }
        .onChange(of: statsRouter.scope) { _, _ in recordNavigationSnapshot() }
        .onChange(of: settingsRouter.scope) { _, _ in recordNavigationSnapshot() }
        .onChange(of: brandPreferencesController.document) { _, preferences in
            reconcileNavigation(with: preferences)
        }
        // Keeping the root container themed prevents the default system background from peeking through transitions.
        .sippedScreenBackground()
        .sippedThemeTint()
        .sippedThemeResponsive()
        .sippedThemeScope(.global)
        // The user-selected app appearance overrides the OS only when Light or Dark is chosen.
        .preferredColorScheme(appearanceMode.colorScheme)
    }

    private var rootContent: some View {
        // Keeping the stable tab shell in a separate expression gives the compiler a small generic
        // boundary and prevents theme-scope modifiers from making the root body prohibitively deep.
        ZStack {
            TabView(selection: selectedTabBinding) {
                homeTab
                logTab
                randomTab
                statsTab
                settingsTab
            }
            .environmentObject(sipLogAnimator)
            .environmentObject(achievementNotificationService)

            SipLogFlightOverlay()
                .environmentObject(sipLogAnimator)
                .allowsHitTesting(false)
        }
    }

    private var homeTab: some View {
        FridgeHomeView(
            navigationPath: $homeRouter.path,
            activeScope: homeRouter.scope,
            selectScope: { selectScope($0, in: .home) },
            manageBrands: openBrandManagement,
            openLog: { selectedTab = .log },
            openRandom: { selectedTab = .random }
        )
        .sippedThemeScope(themeContext(for: homeRouter))
        .tabItem { Label("Home", systemImage: "refrigerator.fill") }
        .tag(AppTab.home)
    }

    private var logTab: some View {
        DrinkLogView(
            navigationPath: $logRouter.path,
            brandScope: logRouter.scope,
            selectScope: { selectScope($0, in: .log) },
            manageBrands: openBrandManagement
        )
        .sippedThemeScope(themeContext(for: logRouter))
        .tabItem { Label("Log", systemImage: "calendar.badge.clock") }
        .tag(AppTab.log)
    }

    private var randomTab: some View {
        RandomDrinkView(
            navigationPath: $randomRouter.path,
            brandScope: randomRouter.scope,
            selectScope: { selectScope($0, in: .random) },
            manageBrands: openBrandManagement
        )
        .sippedThemeScope(themeContext(for: randomRouter))
        .tabItem { Label("Random", systemImage: "shuffle") }
        .tag(AppTab.random)
    }

    private var statsTab: some View {
        StatsView(
            navigationPath: $statsRouter.path,
            brandScope: statsRouter.scope,
            selectScope: { selectScope($0, in: .stats) },
            manageBrands: openBrandManagement,
            timelineReplayID: statsTimelineReplayID
        )
        .sippedThemeScope(themeContext(for: statsRouter))
        .tabItem { Label("Stats", systemImage: "chart.bar.xaxis") }
        .tag(AppTab.stats)
    }

    private var settingsTab: some View {
        // Explicit ownership avoids a fragile environment lookup while SwiftUI constructs this tab.
        SettingsView(
            notificationService: achievementNotificationService,
            navigationPath: $settingsRouter.path,
            selectedBrandID: settingsRouter.scope.brandID ?? .monsterEnergy,
            selectBrand: { brandID in
                settingsRouter.scope = .brand(brandID)
                settingsRouter.reset()
            }
        )
        .sippedThemeScope(themeContext(for: settingsRouter))
        .tabItem { Label("Settings", systemImage: "gearshape.fill") }
        .tag(AppTab.settings)
    }

    private func selectScope(_ scope: BrandScope, in tab: AppTab) {
        switch tab {
        case .home:
            homeRouter.openCollection(scope)
        case .log:
            logRouter.retargetCurrentFeature(to: scope)
        case .random:
            randomRouter.retargetCurrentFeature(to: scope)
        case .stats:
            statsRouter.retargetCurrentFeature(to: scope)
        case .settings:
            break
        }
        recordNavigationSnapshot()
    }

    private func themeContext(for router: AppRouter) -> ThemePresentationContext {
        // Route identity wins over the root scope so pushed drink and brand screens receive the
        // correct palette without rebuilding another tab's independent navigation stack.
        ThemePresentationContext.routeAware(
            tab: router.tab,
            scope: router.scope,
            path: router.path
        )
    }

    private func handleTabSelection(_ newTab: AppTab) {
        let isReselectingCurrentTab = newTab == selectedTab
        // Switching tabs preserves each stack. An explicit reselect is the familiar pop-to-root
        // gesture and is the only time a tab's navigation path is cleared.
        if isReselectingCurrentTab {
            switch newTab {
            case .home: homeRouter.reset()
            case .log: logRouter.reset()
            case .random: randomRouter.reset()
            case .stats: statsRouter.reset()
            case .settings: settingsRouter.reset()
            }
        }
        if newTab == .stats, !isReselectingCurrentTab {
            statsTimelineReplayID = UUID()
        }
        selectedTab = newTab
    }

    private func openBrandManagement() {
        selectedTab = .settings
        // Using the Settings router makes this action deterministic from every selector while
        // Settings itself owns the staged sheet and consumes the request exactly once.
        settingsRouter.path = [.brandManagement]
    }

    @MainActor
    private func restoreStartupIfNeeded() async {
        guard !hasRestoredStartup, !isRestoringStartup else { return }
        isRestoringStartup = true
        defer { isRestoringStartup = false }
        let preferences = brandPreferencesController.document
        var catalogueDrinkKeys: Set<DrinkKey> = []

        // Bundled data is loaded only when the saved destination actually contains a catalogue-only
        // route. Ordinary launches and record detail restoration therefore do no catalogue I/O.
        if preferences.lastNavigationSnapshot?.path.contains(where: {
            if case .catalogueDrink = $0 { return true }
            return false
        }) == true {
            let savedScope = preferences.lastNavigationSnapshot?.scope ?? .brand(.monsterEnergy)
            let catalogueLoad = await CatalogueRepository.shared.load(
                scope: savedScope,
                preferences: preferences
            )
            catalogueDrinkKeys = Set(catalogueLoad.packsByBrand.flatMap { brandID, pack in
                pack.drinks.map {
                    DrinkKey(brandID: brandID, catalogueDrinkID: $0.id)
                }
            })
        }
        if preferences != brandPreferencesController.document {
            // Brand enablement may change in another window while a catalogue key is loading.
            // Retry against the newest verified document instead of applying a stale scope.
            isRestoringStartup = false
            await restoreStartupIfNeeded()
            return
        }
        let resolution = AppNavigationPolicy.resolveStartup(
            preferences: preferences,
            drinks: Set(cans.map {
                DrinkRouteIdentity(brandID: $0.resolvedBrandID, backupID: $0.backupID)
            }),
            catalogueDrinks: catalogueDrinkKeys,
            expeditionPacks: Set(expeditionPacks.compactMap { pack in
                // Compatibility-only v1 packs can lack proven brand identity. Excluding them
                // prevents startup restoration from guessing a brand from display text.
                guard let brandID = pack.resolvedBrandID else { return nil }
                return ExpeditionPackRouteIdentity(brandID: brandID, instanceID: pack.instanceID)
            })
        )
        selectedTab = resolution.selectedTab
        router(for: resolution.selectedTab).scope = resolution.scope
        setPath(resolution.path, for: resolution.selectedTab)
        // Mark restoration complete only after every awaited catalogue check and router mutation.
        // This prevents change handlers from overwriting the saved destination midway through I/O.
        hasRestoredStartup = true
    }

    private func recordNavigationSnapshot() {
        guard hasRestoredStartup else { return }
        let snapshot = AppNavigationSnapshot(
            selectedTab: selectedTab,
            scope: router(for: selectedTab).scope,
            path: path(for: selectedTab)
        )
        // Last-opened state is convenience metadata. A concurrent explicit settings edit wins
        // through CAS, and navigation itself remains responsive if this low-priority write fails.
        try? brandPreferencesController.recordNavigationSnapshot(snapshot)
    }

    private func path(for tab: AppTab) -> [AppRoute] {
        switch tab {
        case .home: homeRouter.path
        case .log: logRouter.path
        case .random: randomRouter.path
        case .stats: statsRouter.path
        case .settings: settingsRouter.path
        }
    }

    private func setPath(_ path: [AppRoute], for tab: AppTab) {
        switch tab {
        case .home: homeRouter.path = path
        case .log: logRouter.path = path
        case .random: randomRouter.path = path
        case .stats: statsRouter.path = path
        case .settings: settingsRouter.path = path
        }
    }

    private func router(for tab: AppTab) -> AppRouter {
        switch tab {
        case .home: homeRouter
        case .log: logRouter
        case .random: randomRouter
        case .stats: statsRouter
        case .settings: settingsRouter
        }
    }

    private func reconcileNavigation(with preferences: BrandPreferencesDocument) {
        for router in [homeRouter, logRouter, randomRouter, statsRouter, settingsRouter] {
            let reconciled = AppNavigationPolicy.reconciledLiveScope(
                router.scope,
                preferences: preferences
            )
            guard reconciled != router.scope else { continue }
            // Disabling a live brand preserves its data but removes it from ordinary navigation.
            // A real enabled brand becomes the new context; with none enabled, roots show their
            // existing empty recovery without inventing or enabling an identity.
            router.scope = reconciled
            router.reset()
        }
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
        .environmentObject(AppIconSelectionController())
        .modelContainer(
            for: [Can.self, Tag.self, ExpeditionPack.self, ExpeditionItem.self, GlobalDrinkAssociation.self],
            inMemory: true
        )
}
