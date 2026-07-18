import SwiftUI
import SwiftData

struct RootView: View {
    let routeConsumerID: UUID
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
    @Query private var cans: [Can]
    @Query(sort: \Tag.name) private var allTags: [Tag]
    @Query private var expeditionPacks: [ExpeditionPack]
    @AppStorage(SippedAppearanceMode.storageKey) private var appearanceModeRaw: String = SippedAppearanceMode.system.rawValue
    @StateObject private var sipLogAnimator = SipLoggingAnimationCoordinator()
    @StateObject private var achievementNotificationService = AchievementNotificationService()
    @StateObject private var achievementSnapshotCache = AchievementSnapshotCache()
    @StateObject private var routeInbox = AppRouteInbox.shared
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
    @State private var routeRecovery: AppRouteRecovery?
    @State private var routeRecoveryError: String?
    @State private var opensBrandManagementAfterRouteRecovery = false
    @State private var achievementRoutePresentationID = UUID()
    @State private var lastSettingsBrandID: BrandID = .monsterEnergy
    @State private var isSettingsBrandEditorPresented = false

    private var appearanceMode: SippedAppearanceMode {
        SippedAppearanceMode(rawValue: appearanceModeRaw) ?? .system
    }

    init(routeConsumerID: UUID = UUID()) {
        self.routeConsumerID = routeConsumerID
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

        let lifecycleContent = rootContent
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
        .task {
            await restoreStartupIfNeeded()
        }
        .task(id: routeInbox.revision) {
            // This task is owned by the RootView lifetime. Revisions cancel stale awaits, whose
            // opaque claim is released before a reconstructed root can acknowledge it.
            await consumePendingInboundRoutesIfReady()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .inactive || phase == .background {
                recordNavigationSnapshot()
            }
        }
        .onChange(of: selectedTab) { _, _ in scheduleNavigationSnapshot() }
        .onChange(of: homeRouter.path) { _, _ in scheduleNavigationSnapshot() }
        .onChange(of: logRouter.path) { _, _ in scheduleNavigationSnapshot() }
        .onChange(of: randomRouter.path) { _, _ in scheduleNavigationSnapshot() }
        .onChange(of: statsRouter.path) { _, _ in scheduleNavigationSnapshot() }
        .onChange(of: settingsRouter.path) { _, _ in scheduleNavigationSnapshot() }
        .onChange(of: homeRouter.scope) { _, _ in scheduleNavigationSnapshot() }
        .onChange(of: logRouter.scope) { _, _ in scheduleNavigationSnapshot() }
        .onChange(of: randomRouter.scope) { _, _ in scheduleNavigationSnapshot() }
        .onChange(of: statsRouter.scope) { _, _ in scheduleNavigationSnapshot() }
        .onChange(of: settingsRouter.scope) { _, _ in scheduleNavigationSnapshot() }
        .onChange(of: brandPreferencesController.document) { _, preferences in
            reconcileNavigation(with: preferences)
        }

        presentingRouteRecovery(lifecycleContent)
        // Keeping the root container themed prevents the default system background from peeking through transitions.
        .sippedScreenBackground()
        .sippedThemeTint()
        .sippedThemeResponsive()
        .sippedThemeScope(.global)
        // The user-selected app appearance overrides the OS only when Light or Dark is chosen.
        .preferredColorScheme(appearanceMode.colorScheme)
    }

    private func presentingRouteRecovery<Content: View>(_ content: Content) -> some View {
        // Isolating the recovery presentation keeps RootView's already-large lifecycle modifier
        // type within the compiler's physical-device metadata limits.
        content.sheet(
            item: $routeRecovery,
            onDismiss: handleRouteRecoveryDismissal
        ) { recovery in
            routeRecoveryView(for: recovery)
        }
    }

    private func routeRecoveryView(for recovery: AppRouteRecovery) -> some View {
        AppRouteRecoveryView(
            recovery: recovery,
            errorMessage: routeRecoveryError,
            enableAndOpen: enableAction(for: recovery),
            openFallback: {
                Task { await validateAndOpenFallback(for: recovery) }
            },
            manageBrands: manageBrandsAction(for: recovery)
        )
    }

    private func enableAction(for recovery: AppRouteRecovery) -> (() -> Void)? {
        guard recovery.reason == .disabledBrand else { return nil }
        return { Task { await enableBrandAndOpen(recovery) } }
    }

    private func manageBrandsAction(for recovery: AppRouteRecovery) -> (() -> Void)? {
        guard recovery.brandID != nil else { return nil }
        return {
            // Wait for the recovery sheet's dismissal callback before presenting the staged brand
            // editor; presenting two sheets in the same transaction is unreliable on iPhone.
            opensBrandManagementAfterRouteRecovery = true
            routeRecovery = nil
        }
    }

    private func handleRouteRecoveryDismissal() {
        routeRecoveryError = nil
        if opensBrandManagementAfterRouteRecovery {
            opensBrandManagementAfterRouteRecovery = false
            openBrandManagement()
            return
        }
        routeInbox.wakeConsumer(routeConsumerID)
    }

    @MainActor
    private func validateAndOpenFallback(for recovery: AppRouteRecovery) async {
        let inventory = await navigationInventory(for: recovery.fallback)
        switch AppRouteValidator.validate(
            recovery.fallback,
            preferences: brandPreferencesController.document,
            inventory: inventory,
            sourceDescription: "route recovery fallback"
        ) {
        case .ready(let accepted):
            routeRecoveryError = nil
            routeRecovery = nil
            applyNavigationRequest(accepted)
        case .recovery(let updatedRecovery):
            // Preferences may have changed in another window while this sheet was open. Show the
            // current reason instead of bypassing validation with a stale captured fallback.
            routeRecoveryError = nil
            routeRecovery = updatedRecovery
        }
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
            .accessibilityIdentifier("sipped.main-tabs")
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
            timelineReplayID: statsTimelineReplayID,
            achievementRoutePresentationID: achievementRoutePresentationID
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
            selectedBrandID: selectedSettingsBrandID,
            selectBrand: { brandID in
                lastSettingsBrandID = brandID
                settingsRouter.scope = .brand(brandID)
                settingsRouter.reset()
            },
            brandsAndFridgePresentationChanged: { isPresented in
                isSettingsBrandEditorPresented = isPresented
                if !isPresented { routeInbox.wakeConsumer(routeConsumerID) }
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
        scheduleNavigationSnapshot()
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
        settingsRouter.apply(scope: .allEnabled, path: [.brandManagement])
    }

    private var selectedSettingsBrandID: BrandID? {
        AppNavigationPolicy.settingsBrandID(
            for: settingsRouter.scope,
            lastSelectedBrandID: lastSettingsBrandID,
            preferences: brandPreferencesController.document
        )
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
            drinks: cans.map {
                DrinkRouteIdentity(brandID: $0.resolvedBrandID, backupID: $0.backupID)
            },
            catalogueDrinks: catalogueDrinkKeys,
            expeditionPacks: expeditionPacks.compactMap { pack in
                // Compatibility-only v1 packs can lack proven brand identity. Excluding them
                // prevents startup restoration from guessing a brand from display text.
                guard let brandID = pack.resolvedBrandID else { return nil }
                return ExpeditionPackRouteIdentity(brandID: brandID, instanceID: pack.instanceID)
            }
        )
        selectedTab = resolution.selectedTab
        router(for: resolution.selectedTab).apply(
            scope: resolution.scope,
            path: resolution.path
        )
        // Mark restoration complete only after every awaited catalogue check and router mutation.
        // This prevents change handlers from overwriting the saved destination midway through I/O.
        hasRestoredStartup = true
        await consumePendingInboundRoutesIfReady()
    }

    @MainActor
    private func consumePendingInboundRoutesIfReady() async {
        guard hasRestoredStartup, routeRecovery == nil, !isSettingsBrandEditorPresented else {
            return
        }

        while routeRecovery == nil,
              let claim = routeInbox.claimNext(for: routeConsumerID) {
            let envelope = claim.envelope
            switch envelope.payload {
            case .rejectedURL(let rawURL, let error, let brandID):
                guard routeInbox.acknowledge(claim) else { return }
                routeRecoveryError = nil
                routeRecovery = AppRouteValidator.rejectedURLRecovery(
                    urlString: rawURL,
                    error: error,
                    brandID: brandID,
                    preferences: brandPreferencesController.document
                )
            case .rejectedNotification(let reason):
                guard routeInbox.acknowledge(claim) else { return }
                routeRecoveryError = nil
                routeRecovery = AppRouteValidator.rejectedNotificationRecovery(reason: reason)
            case .request(let request):
                let inventory = await navigationInventory(for: request)
                guard !Task.isCancelled else {
                    routeInbox.releaseClaim(claim)
                    return
                }
                // Never apply an item whose opaque per-scene claim became stale while catalogue
                // identity was loading or this RootView was being reconstructed.
                guard routeInbox.acknowledge(claim) else { return }
                let result = AppRouteValidator.validate(
                    request,
                    preferences: brandPreferencesController.document,
                    inventory: inventory,
                    sourceDescription: envelope.source.description
                )
                switch result {
                case .ready(let accepted):
                    applyNavigationRequest(accepted)
                case .recovery(let recovery):
                    routeRecoveryError = nil
                    routeRecovery = recovery
                }
            }
        }
    }

    @MainActor
    private func navigationInventory(for request: AppNavigationRequest) async -> AppNavigationInventory {
        var catalogueDrinkKeys: Set<DrinkKey> = []
        let needsCatalogue = request.path.contains { route in
            if case .catalogueDrink = route { return true }
            return false
        }
        if needsCatalogue {
            let preferences = brandPreferencesController.document
            let load = await CatalogueRepository.shared.load(
                scope: request.scope,
                preferences: preferences
            )
            catalogueDrinkKeys = Set(load.packsByBrand.flatMap { brandID, pack in
                pack.drinks.map {
                    DrinkKey(brandID: brandID, catalogueDrinkID: $0.id)
                }
            })
        }

        return AppNavigationInventory(
            drinks: cans.map {
                DrinkRouteIdentity(brandID: $0.resolvedBrandID, backupID: $0.backupID)
            },
            catalogueDrinks: catalogueDrinkKeys,
            expeditionPacks: expeditionPacks.compactMap { pack in
                guard let brandID = pack.resolvedBrandID else { return nil }
                return ExpeditionPackRouteIdentity(brandID: brandID, instanceID: pack.instanceID)
            }
        )
    }

    @MainActor
    private func enableBrandAndOpen(_ recovery: AppRouteRecovery) async {
        guard let brandID = recovery.brandID, let originalRequest = recovery.originalRequest else {
            return
        }
        do {
            let source = brandPreferencesController.document
            var draft = source
            draft.setEnabled(true, for: brandID)
            try brandPreferencesController.commit(draft, expectedSource: source)

            let inventory = await navigationInventory(for: originalRequest)
            switch AppRouteValidator.validate(
                originalRequest,
                preferences: brandPreferencesController.document,
                inventory: inventory,
                sourceDescription: recovery.sourceDescription
            ) {
            case .ready(let accepted):
                routeRecoveryError = nil
                routeRecovery = nil
                applyNavigationRequest(accepted)
            case .recovery(let nextRecovery):
                routeRecoveryError = nil
                routeRecovery = nextRecovery
            }
        } catch {
            // A stale or unverifiable preferences file is never overwritten merely to follow a
            // route. The recovery sheet remains open with the exact persistence error.
            routeRecoveryError = error.localizedDescription
        }
    }

    private func applyNavigationRequest(_ request: AppNavigationRequest) {
        let result = AppRouteApplicationCoordinator.apply(
            request,
            currentSelectedTab: selectedTab,
            homeRouter: homeRouter,
            logRouter: logRouter,
            randomRouter: randomRouter,
            statsRouter: statsRouter,
            settingsRouter: settingsRouter
        )
        if result.presentsExactAchievement {
            // A second tap on the same notification keeps the same stable route but still needs a
            // fresh presentation event so a previously dismissed detail sheet reopens.
            achievementRoutePresentationID = UUID()
        }
        if result.replaysStatsTimeline {
            statsTimelineReplayID = UUID()
        }
        // Direct assignment avoids treating a deep link to the current tab as a user reselect,
        // which would otherwise erase the path that was just validated.
        selectedTab = result.selectedTab
        scheduleNavigationSnapshot()
    }

    private func scheduleNavigationSnapshot() {
        // NavigationStack publishes its path during SwiftUI's update pass. Deferring the local
        // preferences write by one main-actor turn prevents that write from rebuilding the stack
        // inside the same frame. Multiple scope/path callbacks naturally collapse because every
        // task reads the final router state and the controller skips an unchanged document.
        Task { @MainActor in
            // A short asynchronous boundary is stronger than `Task.yield()`: it crosses the
            // current display update even when the main actor has no other queued work.
            try? await Task.sleep(for: .milliseconds(50))
            guard !Task.isCancelled else { return }
            recordNavigationSnapshot()
        }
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
                for: router.tab,
                preferences: preferences
            )
            guard reconciled != router.scope else { continue }
            // Disabling a live brand preserves its data but removes it from ordinary navigation.
            // A real enabled brand becomes the new context; with none enabled, roots show their
            // existing empty recovery without inventing or enabling an identity.
            router.apply(scope: reconciled, path: [])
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
