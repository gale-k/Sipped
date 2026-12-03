import SwiftUI
import SwiftData

struct RootView: View {
    let routeConsumerID: UUID
    // Modal routes stay queued in RootView while the opaque launch layer is visible. A SwiftUI
    // sheet is hosted above sibling content and would otherwise escape that layer during restore.
    let isStartupCovered: Bool
    // LaunchLoadingView uses this one-shot signal to keep the themed loader covering RootView until
    // startup navigation and any queued inbound route have reached their real first destination.
    let startupDidRestore: () -> Void
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.sippedAccessibilityOverride) private var accessibilityOverride
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
    @EnvironmentObject private var fridgeLayoutController: FridgeLayoutController
    @EnvironmentObject private var dailyAppearanceController: DailyAppearanceController
    @EnvironmentObject private var cloudAdoptionController: SippedCloudAdoptionController
    @AppStorage(SippedAppearanceMode.storageKey) private var appearanceModeRaw: String = SippedAppearanceMode.system.rawValue
    // RootView subscribes once and injects the value into every tab, destination, sheet and
    // notification observer so feature visibility changes stay coherent across open windows.
    @AppStorage(WishlistFeaturePreference.storageKey) private var wishlistFeaturesEnabled =
        WishlistFeaturePreference.defaultValue
    @AppStorage(DailyAppearanceController.enabledStorageKey) private var dailyAppearanceEnabled = false
    @StateObject private var sipLogAnimator = SipLoggingAnimationCoordinator()
    @StateObject private var achievementNotificationService = AchievementNotificationService()
    @StateObject private var routeInbox = AppRouteInbox.shared
    @StateObject private var homeRouter = AppRouter(tab: .home)
    @StateObject private var logRouter = AppRouter(tab: .log)
    @StateObject private var randomRouter = AppRouter(tab: .random)
    @StateObject private var statsRouter = AppRouter(tab: .stats)
    @StateObject private var settingsRouter = AppRouter(tab: .settings)
    @StateObject private var navigationTransitionCoordinator = RootNavigationTransitionCoordinator()
    // Reuse startup snapshots across every Fridge mount in this model-container lifetime.
    @State private var collectionDerivedRecords = BrandCollectionDerivedRecords()
    // The analysis cache and its bounded field-observation chunks survive tab switches. Stats is
    // mounted lazily on its first visit and then retained, avoiding a repeated SwiftData query and
    // chart-graph rebuild while its tab remains isolated by the system TabView selection.
    @StateObject private var statsDerivedResults = StatsDerivedResults()
    @StateObject private var statsPresentationReadiness = StatsPresentationReadiness()
    // Settings is recreated when its tab is left, so Root owns the value-only taxonomy index and
    // its field observers for the complete lifetime of this model-container epoch.
    @StateObject private var settingsTaxonomyIndex = SettingsTaxonomyIndexStore()
    @State private var selectedTab: AppTab = .home
    @State private var hasMountedStats = false
    @State private var presentedFridgeFeature: FridgeFeaturePresentation?
    // Settings navigation unmounts Fridge, so its pending barcode detour belongs to the current
    // root session. It is deliberately absent from durable navigation snapshots and backups.
    @State private var pendingBarcodeManagementResume: SavedBarcodeLookupResume?
    @State private var newDrinkRequest: NewDrinkPresentationRequest?
    @State private var scanBarcodeRequestID: UUID?
    @State private var shortcutPresentationGate = SippedRoutePresentationGate()
    @State private var showingMissingNewDrinkBrandAlert = false
    @State private var newDrinkSaveToast: SaveToastPayload?
    @State private var hasRestoredStartup = false
    @State private var isRestoringStartup = false
    // Route application still rotates this presentation event for timeline deep links. Stats does
    // not consume it during ordinary tab selection, so it cannot invalidate the retained screen.
    @State private var statsTimelineReplayID = UUID()
    @State private var statsTransitionID = UUID()
    @State private var routeRecovery: AppRouteRecovery?
    @State private var routeRecoveryError: String?
    @State private var opensBrandManagementAfterRouteRecovery = false
    @State private var achievementRoutePresentationID = UUID()
    // A fresh invocation of the same shelf reloads its authoritative recipe, while ordinary
    // drink-detail returns retain the current unsaved working variation.
    @State private var smartShelfInvocationID = UUID()
    @State private var lastSettingsBrandID: BrandID?
    @State private var isSettingsBrandEditorPresented = false
    // Coalescing path and scope callbacks avoids writing the same final navigation snapshot once
    // per router change while preserving the last-destination contract.
    @State private var navigationSnapshotDebouncer = NavigationSnapshotDebouncer()

    private var appearanceMode: SippedAppearanceMode {
        SippedAppearanceMode(rawValue: appearanceModeRaw) ?? .system
    }

    init(
        routeConsumerID: UUID = UUID(),
        isStartupCovered: Bool = false,
        startupDidRestore: @escaping () -> Void = {}
    ) {
        self.routeConsumerID = routeConsumerID
        self.isStartupCovered = isStartupCovered
        self.startupDidRestore = startupDidRestore
    }

    private var selectedTabBinding: Binding<AppTab> {
        Binding(
            get: { selectedTab },
            set: handleTabSelection
        )
    }

    private var measuredHomePathBinding: Binding<[AppRoute]> {
        Binding(
            get: { homeRouter.path },
            set: { newPath in
                // NavigationStack writes a shortened path for system Back and swipe-to-go-back.
                // Start from that binding dispatch, before mutating router state, so pop samples do
                // not omit the SwiftUI update that the user's navigation action actually caused.
                beginHomePopTraceIfNeeded(from: homeRouter.path, to: newPath)
                homeRouter.path = newPath
            }
        )
    }

    var body: some View {
        let lifecycleContent = rootContent
        .onPreferenceChange(SipLogLandingTargetPreferenceKey.self) { frame in
            sipLogAnimator.updateLandingFrame(frame)
        }
        .task {
            retireUntouchedLegacyBuiltInBrandsIfNeeded()
            migrateLegacyBrandDisplaySettingsIfNeeded()
            // V8 adopts the legacy primary bytes after the lightweight schema migration. The
            // operation is idempotent and deterministic across independently upgrading devices.
            _ = try? CanPhotoGalleryStore.adoptLegacyPhotos(in: modelContext)
            await restoreStartupIfNeeded()
        }
        .task(id: isStartupCovered) {
            // This structured task is cancelled when the root/container is replaced. Background
            // warming cannot extend the opaque launch cover or outlive its owning model context.
            guard !isStartupCovered, hasRestoredStartup else { return }
            routeInbox.wakeConsumer(routeConsumerID)
            await collectionDerivedRecords.warmDeferredThumbnails()
        }
        .onChange(of: dailyAppearanceEnabled, initial: true) { _, _ in
            // Managed launch and remote imports republish enablement without calling Settings.
            dailyAppearanceController.reloadFromDefaults(profile: dailyAccessibilityProfile)
        }
        .task(id: routeInbox.revision) {
            // This task is owned by the RootView lifetime. Revisions cancel stale awaits, whose
            // opaque claim is released before a reconstructed root can acknowledge it.
            await consumePendingInboundRoutesIfReady()
        }
        .onChange(of: cloudAdoptionController.managedImportRevision) { _, _ in
            // Managed CloudKit imports are store-level events and can legitimately produce no
            // ModelContext save during reconciliation. Invalidate the Settings value index from the
            // controller's explicit completion signal so same-row edits and photo hydration appear.
            settingsTaxonomyIndex.invalidateAfterExternalStoreCommit()
            // A legacy Can may arrive from an older app after launch; seed its attachment once the
            // managed import has committed so the gallery stays complete across mixed versions.
            _ = try? CanPhotoGalleryStore.adoptLegacyPhotos(in: modelContext)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                // Foreground activation is the only lifecycle point needed for a new local day;
                // no midnight background task or per-view regeneration is required.
                dailyAppearanceController.refresh(profile: dailyAccessibilityProfile)
            } else {
                navigationSnapshotDebouncer.cancel()
                recordNavigationSnapshot()
            }
        }
        .onChange(of: colorSchemeContrast) { _, _ in
            dailyAppearanceController.refresh(profile: dailyAccessibilityProfile)
        }
        .onChange(of: accessibilityOverride) { _, _ in
            // UI-test accessibility overrides are applied before the root mounts, but observing
            // them here keeps the daily appearance profile correct in live preview sessions too.
            dailyAppearanceController.refresh(profile: dailyAccessibilityProfile)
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
        .background { SippedRoutePresentationProbe(gate: shortcutPresentationGate).frame(width: 0, height: 0) }
        // Keeping the root container themed prevents the default system background from peeking through transitions.
        .sippedScreenBackground()
        .sippedThemeTint()
        .sippedThemeResponsive()
        // The outer route-aware scope colours persistent system chrome such as the selected tab
        // item. Feature scopes below still isolate preserved tab trees, while both layers use the
        // same transition policy and therefore blend as one coherent semantic palette.
        .sippedThemeScope(activeThemeContext, transitionProbeID: "shell")
        .environment(\.wishlistFeaturesEnabled, wishlistFeaturesEnabled)
        // The user-selected app appearance overrides the OS only when Light or Dark is chosen.
        .preferredColorScheme(appearanceMode.colorScheme)
        .overlay(alignment: .topLeading) {
            uiTestQuiescenceProbe
        }
        .overlay(alignment: .topTrailing) {
            SippedTransitionPerformanceTransportOverlay()
        }
    }

    @ViewBuilder
    private var uiTestQuiescenceProbe: some View {
        #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
        if SippedUITestConfiguration.isActive,
           ProcessInfo.processInfo.environment[
               "SIPPED_TEST_BACKGROUND_QUIESCENCE_PROBE"
           ] == "1" {
            // This opt-in button performs no mutation, navigation or animation. Its transparent
            // 44-point target isolates XCTest event delivery and idle waiting from product work;
            // the verbatim label keeps that test transport out of the localisation catalogue.
            Button(action: {}) {
                Rectangle()
                    .fill(Color.black.opacity(0.02))
                    .frame(width: 44, height: 44)
                    .overlay {
                        Text(verbatim: "Automation no-op")
                            .font(.system(size: 1))
                            .opacity(0.01)
                    }
            }
            .buttonStyle(.plain)
            .padding(.top, 72)
            .padding(.leading, 8)
            .accessibilityIdentifier("sipped.background.no-op")
        }
        #endif
    }

    private var dailyAccessibilityProfile: DailyAppearanceAccessibilityProfile {
        DailyAppearanceAccessibilityProfile(
            increasedContrast: effectiveColorSchemeContrast == .increased
        )
    }

    private var effectiveColorSchemeContrast: ColorSchemeContrast {
        accessibilityOverride.increasedContrast.map { $0 ? .increased : .standard }
            ?? colorSchemeContrast
    }

    private var activeThemeContext: ThemePresentationContext {
        // A presented Timeline or Random stack is the visually active route. Letting the shell
        // follow that route keeps the covered tab and the sheet on one palette during presentation,
        // scope changes, interactive dismissal, and the final return to the global Fridge.
        if let presentedFridgeFeature {
            switch presentedFridgeFeature {
            case .log: return themeContext(for: logRouter)
            case .random: return themeContext(for: randomRouter)
            }
        }
        return themeContext(for: router(for: selectedTab))
    }

    private func migrateLegacyBrandDisplaySettingsIfNeeded() {
        guard brandPreferencesController.loadErrorMessage == nil,
              brandPreferencesController.document.needsLegacyDisplaySettingsMigration else {
            return
        }
        do {
            let records = try modelContext.fetch(FetchDescriptor<Can>()).map { can in
                // Historical per-can flags are read once and never mutated. Brand preferences
                // become authoritative after the controller's verified idempotent commit.
                LegacyBrandDisplayRecord(
                    brandID: can.resolvedBrandID,
                    hadCanTextureEnabled: can.hasTexture,
                    hadStoriesEnabled: can.hasStory
                )
            }
            brandPreferencesController.migrateLegacyDisplaySettingsIfNeeded(from: records)
        } catch {
            // A failed optional-settings scan must not turn a readable collection into a launch
            // failure. Existing nil preferences retain their documented safe display defaults.
        }
    }

    private func retireUntouchedLegacyBuiltInBrandsIfNeeded() {
        guard brandPreferencesController.loadErrorMessage == nil,
              fridgeLayoutController.loadErrorMessage == nil else { return }
        do {
            let sourcePreferences = brandPreferencesController.document
            // This cheap document-only check avoids touching every SwiftData entity after the
            // historical rows have already been removed. Rows that were intentionally preserved
            // still trigger the full evidence scan, keeping account changes and restored data safe.
            guard [BrandID.monsterEnergy, .redBull].contains(where: {
                sourcePreferences.preference(for: $0) != nil
            }) else { return }
            let cans = try modelContext.fetch(FetchDescriptor<Can>())
            let tags = try modelContext.fetch(FetchDescriptor<Tag>())
            let packs = try modelContext.fetch(FetchDescriptor<ExpeditionPack>())
            let items = try modelContext.fetch(FetchDescriptor<ExpeditionItem>())
            let associations = try modelContext.fetch(FetchDescriptor<GlobalDrinkAssociation>())
            let footprints = BrandDataFootprint.makeIndex(
                cans: cans,
                tags: tags,
                expeditionPacks: packs,
                expeditionItems: items,
                associations: associations,
                drinkFamilies: try modelContext.fetch(FetchDescriptor<DrinkFamily>()),
                packagingVariants: try modelContext.fetch(FetchDescriptor<PackagingVariant>()),
                packagingVariantLinks: try modelContext.fetch(FetchDescriptor<PackagingVariantLink>())
            )
            let notificationBrandIDs = Set(
                AchievementNotificationHistory().handledIdentities.compactMap { identity in
                    identity.brandIDRaw.map(BrandID.init(rawValue:))
                }
            )
            let sourceLayout = fridgeLayoutController.document
            let migration = LegacyBuiltInBrandRetirement.migrate(
                preferences: sourcePreferences,
                layout: sourceLayout,
                footprints: footprints,
                notificationBrandIDs: notificationBrandIDs
            )
            guard !migration.removedBrandIDs.isEmpty else {
                return
            }
            try FridgeEditingCoordinator.commit(
                preferencesDraft: migration.preferences,
                layoutDraft: migration.layout,
                expectedPreferences: sourcePreferences,
                expectedLayout: sourceLayout,
                preferencesController: brandPreferencesController,
                layoutController: fridgeLayoutController
            )
        } catch {
            // Retirement is conservative and optional. Any read or compare-and-swap failure leaves
            // the previous documents and all collection data untouched for the next launch.
        }
    }

    private func presentingRouteRecovery<Content: View>(_ content: Content) -> some View {
        // Isolating the recovery presentation keeps RootView's already-large lifecycle modifier
        // type within the compiler's physical-device metadata limits.
        content.sheet(
            item: presentedRouteRecoveryBinding,
            onDismiss: handleRouteRecoveryDismissal
        ) { recovery in
            routeRecoveryView(for: recovery)
        }
    }

    private var presentedRouteRecoveryBinding: Binding<AppRouteRecovery?> {
        Binding(
            get: { isStartupCovered ? nil : routeRecovery },
            set: { routeRecovery = $0 }
        )
    }

    private func routeRecoveryView(for recovery: AppRouteRecovery) -> some View {
        AppRouteRecoveryView(
            recovery: recovery,
            errorMessage: routeRecoveryError,
            enableAndOpen: enableAction(for: recovery),
            retryOriginal: retryAction(for: recovery),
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

    private func retryAction(for recovery: AppRouteRecovery) -> (() -> Void)? {
        guard routeRecoveryError != nil, recovery.originalRequest != nil else { return nil }
        return { Task { await retryOriginalRoute(for: recovery) } }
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
        let inventory: AppNavigationInventory
        do {
            inventory = try await navigationInventory(for: recovery.fallback)
        } catch {
            // Leave the recovery sheet and requested route intact so the user can retry without
            // Sipped converting a local store failure into a missing-destination result.
            routeRecoveryError = error.localizedDescription
            return
        }
        switch AppRouteValidator.validate(
            recovery.fallback,
            preferences: brandPreferencesController.document,
            inventory: inventory,
            sourceDescription: "route recovery fallback"
        ) {
        case .ready(let accepted):
            routeRecoveryError = nil
            routeRecovery = nil
            await applyNavigationRequest(accepted)
        case .recovery(let updatedRecovery):
            // Preferences may have changed in another window while this sheet was open. Show the
            // current reason instead of bypassing validation with a stale captured fallback.
            routeRecoveryError = nil
            routeRecovery = updatedRecovery
        }
    }

    @MainActor
    private func retryOriginalRoute(for recovery: AppRouteRecovery) async {
        guard let request = recovery.originalRequest else { return }
        do {
            let inventory = try await navigationInventory(for: request)
            switch AppRouteValidator.validate(
                request,
                preferences: brandPreferencesController.document,
                inventory: inventory,
                sourceDescription: recovery.sourceDescription
            ) {
            case .ready(let accepted):
                routeRecoveryError = nil
                routeRecovery = nil
                await applyNavigationRequest(accepted)
            case .recovery(let updatedRecovery):
                routeRecoveryError = nil
                routeRecovery = updatedRecovery
            }
        } catch {
            routeRecoveryError = error.localizedDescription
        }
    }

    private var rootContent: some View {
        // Keeping the stable tab shell in a separate expression gives the compiler a small generic
        // boundary and prevents theme-scope modifiers from making the root body prohibitively deep.
        ZStack {
            TabView(selection: selectedTabBinding) {
                homeTab
                statsTab
                settingsTab
            }
            .accessibilityIdentifier("sipped.main-tabs")
            .environmentObject(sipLogAnimator)
            .environmentObject(achievementNotificationService)

            SipLogFlightOverlay()
                .environmentObject(sipLogAnimator)
                .allowsHitTesting(false)

            themeTransitionRapidRetargetProbe

            // Achievement changes still react immediately, but their broad Can/Tag queries and
            // collection-wide revision work no longer invalidate the three-tab navigation shell.
            AchievementNotificationObserver(
                notificationService: achievementNotificationService
            )
            .equatable()

            #if os(iOS)
            // The observer writes only a versioned scalar snapshot after committed changes. It is
            // invisible and does not add another SwiftData query to the tab shell's render inputs.
            SippedWidgetSnapshotObserver()
            #endif
            SippedShortcutCatalogObserver()
        }
        .sheet(item: presentedFridgeFeatureBinding) { feature in
            fridgeFeatureSheet(feature)
                .overlay(alignment: .topLeading) {
                    ZStack {
                        SippedTransitionPerformanceTransportOverlay()
                        SippedTransitionDestinationProbe(
                            scenarios: [.timelineSheetPresent],
                            marksFirstFrameAndInteractive: true
                        )
                    }
                }
        }
        .sheet(item: presentedNewDrinkBinding) { request in
            // Route receipt opens the existing form with the validated stable brand selection. No
            // model is inserted until CanFormView's ordinary explicit Save action succeeds.
            CanFormView(
                trackingContext: TrackingRecordContext(brandID: request.brandID),
                selectableBrandIDs: request.selectableBrandIDs,
                onSave: { newDrinkSaveToast = $0 }
            )
        }
        .alert("Add a brand first", isPresented: $showingMissingNewDrinkBrandAlert) {
            Button("Manage Brands", action: openBrandManagement)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Sipped needs a brand before it can log a new can.")
        }
        .saveToast($newDrinkSaveToast)
    }

    @ViewBuilder
    private var themeTransitionRapidRetargetProbe: some View {
        #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
        if ProcessInfo.processInfo.environment["SIPPED_TEST_THEME_RAPID_RETARGET"] == "1" {
            // This opt-in control changes the real Stats scope twice before the first 450 ms blend
            // can complete. It gives UI automation a deterministic overlap without adding a timer
            // or accessibility element to production and ordinary UI-test launches.
            VStack {
                HStack {
                    Button {
                        statsRouter.scope = .brand(
                            BrandID(rawValue: "11111111-1111-4111-8111-111111111111")
                        )
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(50))
                            statsRouter.scope = .brand(
                                BrandID(rawValue: "22222222-2222-4222-8222-222222222222")
                            )
                        }
                    } label: {
                        Rectangle()
                            .fill(Color.black.opacity(0.02))
                            .frame(width: 44, height: 44)
                            .overlay {
                                // This stable automation label is transport, not user-facing copy.
                                Text(verbatim: "Rapid theme retarget")
                                    .font(.system(size: 1))
                                    .opacity(0.01)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("sipped.theme.rapid-retarget")
                    Spacer()
                }
                Spacer()
            }
            .padding(.top, 124)
            .padding(.leading, 8)
        }
        #endif
    }

    private var presentedFridgeFeatureBinding: Binding<FridgeFeaturePresentation?> {
        Binding(
            get: { isStartupCovered ? nil : presentedFridgeFeature },
            set: { nextPresentation in
                // Interactive/system dismissal reaches this binding instead of the explicit Close
                // closure. Preserve the same app-side t0 for either supported dismissal route.
                if presentedFridgeFeature == .log, nextPresentation == nil {
                    SippedTransitionPerformance.begin(.timelineSheetDismiss)
                }
                presentedFridgeFeature = nextPresentation
            }
        )
    }

    private var presentedNewDrinkBinding: Binding<NewDrinkPresentationRequest?> {
        Binding(
            // Keep modal content below the opaque startup cover just like route-recovery sheets.
            get: { isStartupCovered ? nil : newDrinkRequest },
            set: { newDrinkRequest = $0 }
        )
    }

    private func presentNewDrink(for scope: BrandScope) {
        guard let request = NewDrinkBrandPolicy.request(
            for: scope,
            preferences: brandPreferencesController.document
        ) else {
            showingMissingNewDrinkBrandAlert = true
            return
        }
        newDrinkRequest = request
    }

    private var homeTab: some View {
        Group {
            if selectedTab == .home {
                FridgeHomeView(
                    navigationPath: measuredHomePathBinding,
                    pendingBarcodeManagementResume: $pendingBarcodeManagementResume,
                    collectionDerivedRecords: collectionDerivedRecords,
                    activeScope: homeRouter.scope,
                    selectScope: { selectScope($0, in: .home) },
                    manageBrands: openBrandManagement,
                    // The durable `.log` presentation still owns the historical activity screen;
                    // the Fridge exposes it under the clearer Timeline action without rewriting
                    // restoration snapshots or external links.
                    openTimeline: { presentFridgeFeature(.log) },
                    openRandom: { presentFridgeFeature(.random) },
                    openSmartShelf: { id in
                        // Pins and inbound links use the same stable route. The destination owns
                        // recipe resolution and preserves the ordinary detail/back stack.
                        homeRouter.apply(scope: .allEnabled, path: [.smartShelf(id)])
                    },
                    smartShelfInvocationID: smartShelfInvocationID,
                    scanBarcodeRequestID: isStartupCovered ? nil : scanBarcodeRequestID,
                    scanBarcodeDidFinish: { scanBarcodeRequestID = nil }
                )
                .overlay(alignment: .topLeading) {
                    SippedTransitionDestinationProbe(
                        scenarios: [.rootToFridge, .collectionPop, .timelineSheetDismiss],
                        marksFirstFrameAndInteractive: true
                    )
                }
                .background {
                    // onAppear precedes NavigationStack's committed first frame, particularly at
                    // accessibility sizes. A cold shortcut must wait for that frame before pushing.
                    SippedRenderedFrameProbe {
                        navigationTransitionCoordinator.acknowledgeMounted(.home)
                    }
                    .frame(width: 0, height: 0).accessibilityHidden(true)
                }
            } else {
                Color.clear.accessibilityHidden(true)
            }
        }
        .sippedThemeScope(
            themeContext(for: homeRouter),
            transitionProbeID: "fridge",
            sharesPresentationPalette: true
        )
        .tabItem { Label("Fridge", systemImage: "refrigerator.fill") }
        .tag(AppTab.home)
    }

    @ViewBuilder
    private func fridgeFeatureSheet(_ feature: FridgeFeaturePresentation) -> some View {
        switch feature {
        case .log:
            DrinkLogView(
                navigationPath: $logRouter.path,
                brandScope: logRouter.scope,
                selectScope: { selectScope($0, in: .log) },
                manageBrands: openBrandManagementFromFeatureSheet,
                dismiss: dismissFridgeFeature
            )
            // Feature sheets are presented outside the TabView subtree that normally provides the
            // logging coordinator. Drink Detail reads it while building its header, so inject the
            // same shared instance here instead of crashing after a Timeline selection.
            .environmentObject(sipLogAnimator)
            .sippedThemeScope(
                themeContext(for: logRouter),
                transitionProbeID: "timeline",
                sharesPresentationPalette: true
            )
        case .random:
            RandomDrinkView(
                navigationPath: $randomRouter.path,
                brandScope: randomRouter.scope,
                selectScope: { selectScope($0, in: .random) },
                manageBrands: openBrandManagementFromFeatureSheet,
                dismiss: dismissFridgeFeature
            )
            // Random can push the same Drink Detail destination and therefore needs the identical
            // app-owned coordinator even though the sheet is not a descendant of the main tabs.
            .environmentObject(sipLogAnimator)
            .sippedThemeScope(
                themeContext(for: randomRouter),
                transitionProbeID: "random",
                sharesPresentationPalette: true
            )
        }
    }

    private func presentFridgeFeature(_ feature: FridgeFeaturePresentation) {
        if feature == .log {
            // Timeline is the representative sheet route in the permanent harness. Random keeps
            // its ordinary behaviour without opening an unconsumed timing run.
            SippedTransitionPerformance.begin(.timelineSheetPresent)
        }
        let tab: AppTab = switch feature {
        case .log: .log
        case .random: .random
        }
        let featureRouter = router(for: tab)
        let request = AppNavigationRequest(
            selectedTab: tab,
            scope: featureRouter.scope,
            path: featureRouter.path
        )
        // Feature buttons use the same serialized transition as startup, restoration and deep
        // links. The coordinator establishes Fridge first, waits for its mounted stack, then
        // publishes the feature router and sheet exactly once.
        Task { @MainActor in
            await applyNavigationRequest(request)
        }
    }

    private func dismissFridgeFeature() {
        if presentedFridgeFeature == .log {
            SippedTransitionPerformance.begin(.timelineSheetDismiss)
        }
        presentedFridgeFeature = nil
    }

    private func openBrandManagementFromFeatureSheet() {
        // Dismiss the current sheet before Settings presents its own editor request.
        presentedFridgeFeature = nil
        openBrandManagement()
    }

    private var statsTab: some View {
        Group {
            if hasMountedStats || selectedTab == .stats {
                StatsView(
                    navigationPath: $statsRouter.path,
                    derivedStats: statsDerivedResults,
                    presentationReadiness: statsPresentationReadiness,
                    brandScope: statsRouter.scope,
                    selectScope: { selectScope($0, in: .stats) },
                    manageBrands: openBrandManagement,
                    achievementRoutePresentationID: achievementRoutePresentationID
                )
                // Parent selection changes recreate RootView's value tree. EquatableView keeps the
                // retained Stats hierarchy insulated unless one of its semantic inputs changes.
                .equatable()
                .onAppear {
                    // Retain the mounted query and chart graph after the first visit. Stats owns
                    // per-transition task/marker resets, so preserving this identity cannot reuse
                    // an earlier timing sample or skip cache validation on the next selection.
                    hasMountedStats = true
                    navigationTransitionCoordinator.acknowledgeMounted(.stats)
                }
                .overlay(alignment: .topLeading) {
                    // Transition IDs and readiness publications redraw only this lightweight layer;
                    // they never become inputs to the query/chart hierarchy above.
                    StatsTransitionPerformanceOverlay(
                        readiness: statsPresentationReadiness,
                        derivedStats: statsDerivedResults,
                        transitionID: statsTransitionID,
                        isActive: selectedTab == .stats
                    )
                }
            } else {
                Color.clear.accessibilityHidden(true)
            }
        }
        .sippedThemeScope(
            themeContext(for: statsRouter),
            transitionProbeID: "stats",
            sharesPresentationPalette: true
        )
        .tabItem { Label("Stats", systemImage: "chart.bar.xaxis") }
        .tag(AppTab.stats)
    }

    private var settingsTab: some View {
        Group {
            if selectedTab == .settings {
                // Explicit ownership avoids a fragile environment lookup while SwiftUI constructs this tab.
                SettingsView(
                    notificationService: achievementNotificationService,
                    settingsTaxonomyIndex: settingsTaxonomyIndex,
                    navigationPath: $settingsRouter.path,
                    selectedBrandID: selectedSettingsBrandID,
                    selectBrand: { brandID in
                        lastSettingsBrandID = brandID
                        // Settings destinations are globally routed and carry brand identity in
                        // their child routes. Retaining the current path lets the Missing Data page
                        // update its rows in place when its local brand switcher changes.
                        settingsRouter.apply(scope: .allEnabled, path: settingsRouter.path)
                    },
                    brandsAndFridgePresentationChanged: { isPresented in
                        isSettingsBrandEditorPresented = isPresented
                        if !isPresented { routeInbox.wakeConsumer(routeConsumerID) }
                    }
                )
                .overlay(alignment: .topLeading) {
                    SippedTransitionDestinationProbe(
                        scenarios: [.rootToSettings],
                        marksFirstFrameAndInteractive: true
                    )
                }
                .onAppear { navigationTransitionCoordinator.acknowledgeMounted(.settings) }
            } else {
                // Only the selected tab owns a live NavigationStack. Keeping inactive shells inert
                // prevents three stacks from publishing initial navigation requests in one frame;
                // each router still retains its independent path while its tab is away.
                Color.clear.accessibilityHidden(true)
            }
        }
        .sippedThemeScope(
            themeContext(for: settingsRouter),
            transitionProbeID: "settings",
            sharesPresentationPalette: true
        )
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
        // TabView is built exclusively from root destinations; this also prevents a programmatic
        // binding from reviving either compatibility-only feature as a hidden tab.
        guard newTab.isRootTab else {
            if selectedTab != .home {
                prepareStatsLifecycleChange(from: selectedTab, to: .home)
                selectedTab = .home
            }
            return
        }
        // SwiftUI can write the already-selected value while TabView installs its initial
        // NavigationStack. Treating that callback as a reselect used to reset scope and path in
        // the same frame as the stack's own mount request, producing QA-016's warning.
        guard newTab != selectedTab else { return }
        switch newTab {
        case .home:
            SippedTransitionPerformance.begin(.rootToFridge)
        case .stats:
            SippedTransitionPerformance.begin(.rootToStats)
        case .settings:
            SippedTransitionPerformance.begin(.rootToSettings)
        case .log, .random:
            break
        }
        prepareStatsLifecycleChange(from: selectedTab, to: newTab)
        selectedTab = newTab
    }

    private func beginHomePopTraceIfNeeded(from oldPath: [AppRoute], to newPath: [AppRoute]) {
        guard newPath.count < oldPath.count, let removedRoute = oldPath.last else { return }
        switch removedRoute {
        case .drink:
            SippedTransitionPerformance.begin(.detailPop)
        case .brandCollection, .allEnabledCollection, .smartShelf, .wishlist:
            SippedTransitionPerformance.begin(.collectionPop)
        default:
            break
        }
    }

    private func prepareStatsLifecycleChange(from oldTab: AppTab, to newTab: AppTab) {
        if oldTab == .stats, newTab != .stats {
            // An interrupted transition still closes its signpost interval. The retained Stats
            // subtree already owns the same live query and immutable card snapshot, so clearing the
            // shared publication here would only invalidate that complete hierarchy on the outgoing
            // frame and force an equivalent cache publication on the next unchanged entry.
            StatsPerformanceTrace.cancelTransition(transitionID: statsTransitionID)
        } else if oldTab != .stats, newTab == .stats {
            statsTransitionID = UUID()
            StatsPerformanceTrace.beginTransition(transitionID: statsTransitionID)
        }
    }

    private func openBrandManagement() {
        // The same serialized path used by deep links prevents a tab change and a Settings stack
        // write from reaching NavigationStack during one rendered update.
        Task {
            await applyNavigationRequest(
                AppNavigationRequest(
                    selectedTab: .settings,
                    scope: .allEnabled,
                    path: [.brandManagement]
                )
            )
        }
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
            let savedScope = preferences.lastNavigationSnapshot?.scope ?? .allEnabled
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
        let persistedIdentities: PersistedNavigationIdentities
        if preferences.startupMode == .lastDestination {
            do {
                persistedIdentities = try persistedNavigationIdentities()
            } catch {
                // A failed fetch is a store/read problem, not proof that the saved entity vanished.
                // Open a safe fallback and explain the real error instead of saying unavailable.
                persistedIdentities = .empty
                routeRecoveryError = error.localizedDescription
                routeRecovery = navigationInventoryFailureRecovery(
                    request: preferences.lastNavigationSnapshot.map {
                        AppNavigationRequest(
                            selectedTab: $0.selectedTab,
                            scope: $0.scope,
                            path: $0.path
                        )
                    },
                    sourceDescription: "saved destination"
                )
            }
        } else {
            // Always Fridge and Last Brand never inspect an entity route, so they need no store scan.
            persistedIdentities = .empty
        }
        let resolution = AppNavigationPolicy.resolveStartup(
            preferences: preferences,
            drinks: persistedIdentities.drinks,
            catalogueDrinks: catalogueDrinkKeys,
            expeditionPacks: persistedIdentities.expeditionPacks
        )
        // Resolve navigation before choosing image work. Fridge launches prioritise its first
        // visible brand; restored collections prioritise their actual scope instead of brand order.
        let firstVisibleBrand = FridgeLayoutEditor().orderedVisibleBrandIDs(
            preferences: preferences, layout: fridgeLayoutController.document
        ).first
        let priorityScope: BrandScope = resolution.selectedTab == .home && !resolution.path.isEmpty
            ? resolution.scope : firstVisibleBrand.map { .brand($0) } ?? .allEnabled
        do {
            try await collectionDerivedRecords.prepareForLaunch(
                in: modelContext, preferences: preferences,
                wishlistFeaturesEnabled: wishlistFeaturesEnabled,
                shelfEnabled: dailyAppearanceController.environmentValue.effectiveShelfEnabled(
                    manual: SippedProcessDefaults.current.bool(forKey: CollectionShelfPreference.storageKey)
                ),
                priorityScope: priorityScope
            )
        } catch is CancellationError {
            return
        } catch {
            // Live destination loading remains the recovery path if optional preparation fails.
        }
        if preferences != brandPreferencesController.document {
            // Image awaits allow a remote preference update; resolve and prepare its new scope.
            isRestoringStartup = false
            await restoreStartupIfNeeded()
            return
        }
        await applyNavigationRequest(
            AppNavigationRequest(
                selectedTab: resolution.selectedTab,
                scope: resolution.scope,
                path: resolution.path
            )
        )
        // Mark restoration complete only after every awaited catalogue check and router mutation.
        // This prevents change handlers from overwriting the saved destination midway through I/O.
        hasRestoredStartup = true
        await consumePendingInboundRoutesIfReady()
        // The loading layer can now reveal the same route and theme the user will actually see.
        startupDidRestore()
    }

    @MainActor
    private func consumePendingInboundRoutesIfReady() async {
        guard hasRestoredStartup, routeRecovery == nil, !isSettingsBrandEditorPresented else {
            return
        }

        while routeRecovery == nil,
              let claim = routeInbox.claimNext(for: routeConsumerID) {
            let envelope = claim.envelope
            if case .appShortcut = envelope.source {
                // Wait only while an invocation is pending. Native scene-local presentation state
                // covers nested editors owned by other views; logical Root state closes the gap
                // before SwiftUI mounts a newly requested sheet. No unsaved screen is dismissed.
                do {
                    while scenePhase != .active || !shortcutPresentationGate.isReady
                        || hasPendingShortcutBlockingPresentation {
                        try await Task.sleep(for: .milliseconds(100))
                    }
                    try Task.checkCancellation()
                } catch {
                    routeInbox.releaseClaim(claim)
                    return
                }
            }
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
                let inventory: AppNavigationInventory
                do {
                    inventory = try await navigationInventory(for: request)
                } catch {
                    // The recovery object retains the exact request for an explicit retry. Consume
                    // this queue item so Close or a chosen fallback cannot immediately reopen it.
                    guard routeInbox.acknowledge(claim) else { return }
                    routeRecoveryError = error.localizedDescription
                    routeRecovery = navigationInventoryFailureRecovery(
                        request: request,
                        sourceDescription: envelope.source.description
                    )
                    return
                }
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
                    await applyNavigationRequest(accepted)
                case .recovery(let recovery):
                    routeRecoveryError = nil
                    routeRecovery = recovery
                }
            }
            if AppRouteApplicationCoordinator.shouldPauseInboundDrain(
                isStartupCovered: isStartupCovered,
                after: envelope.source,
                hasPendingPresentation: hasPendingShortcutBlockingPresentation
            ) { return }
        }
    }

    private var hasPendingShortcutBlockingPresentation: Bool {
        newDrinkRequest != nil || scanBarcodeRequestID != nil || presentedFridgeFeature != nil
            || isSettingsBrandEditorPresented || showingMissingNewDrinkBrandAlert
    }

    @MainActor
    private func navigationInventory(for request: AppNavigationRequest) async throws -> AppNavigationInventory {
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

        let needsPersistedEntities = request.path.contains { route in
            switch route {
            case .drink, .expeditionPack: true
            default: false
            }
        }
        // Home, brand collections and other grammar-only fallbacks do not need a complete store
        // scan. They remain usable even while a specific entity inventory fetch is unavailable.
        let persistedIdentities = needsPersistedEntities
            ? try persistedNavigationIdentities()
            : .empty
        return AppNavigationInventory(
            drinks: persistedIdentities.drinks,
            catalogueDrinks: catalogueDrinkKeys,
            expeditionPacks: persistedIdentities.expeditionPacks
        )
    }

    private func persistedNavigationIdentities() throws -> PersistedNavigationIdentities {
        // Root navigation needs persisted identity only during startup restoration or an inbound
        // route. Fetching on demand prevents every Can, Tag and expedition edit from rebuilding all
        // three tabs merely to keep an always-live inventory array current.
        let records = try modelContext.fetch(FetchDescriptor<Can>())
        let packs = try modelContext.fetch(FetchDescriptor<ExpeditionPack>())
        return PersistedNavigationIdentities(
            drinks: records.map {
                DrinkRouteIdentity(brandID: $0.resolvedBrandID, backupID: $0.backupID)
            },
            expeditionPacks: packs.compactMap { pack in
                // Compatibility-only v1 packs can lack proven brand identity. Excluding them
                // prevents startup restoration from guessing a brand from display text.
                guard let brandID = pack.resolvedBrandID else { return nil }
                return ExpeditionPackRouteIdentity(brandID: brandID, instanceID: pack.instanceID)
            }
        )
    }

    private func navigationInventoryFailureRecovery(
        request: AppNavigationRequest?,
        sourceDescription: String
    ) -> AppRouteRecovery {
        let brandID = request?.scope.brandID ?? request?.path.last?.brandID
        return AppRouteRecovery(
            originalRequest: request,
            sourceDescription: sourceDescription,
            reason: .malformedRoute,
            brandID: brandID,
            fallback: brandID.map(AppNavigationRequest.collection) ?? .fridge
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

            let inventory = try await navigationInventory(for: originalRequest)
            switch AppRouteValidator.validate(
                originalRequest,
                preferences: brandPreferencesController.document,
                inventory: inventory,
                sourceDescription: recovery.sourceDescription
            ) {
            case .ready(let accepted):
                routeRecoveryError = nil
                routeRecovery = nil
                await applyNavigationRequest(accepted)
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

    @MainActor
    private func applyNavigationRequest(_ request: AppNavigationRequest) async {
        // A fresh installation already displays Home with an empty all-enabled path. Rejecting that
        // identical startup request avoids entering a mount transition while SwiftUI establishes
        // its initial (and potentially accessibility-sized) NavigationStack layout.
        guard !AppRouteApplicationCoordinator.isAlreadyApplied(
            request,
            selectedTab: selectedTab,
            presentedFridgeFeature: presentedFridgeFeature,
            homeRouter: homeRouter,
            logRouter: logRouter,
            randomRouter: randomRouter,
            statsRouter: statsRouter,
            settingsRouter: settingsRouter
        ) else { return }
        await navigationTransitionCoordinator.acquireApplicationTurn()
        defer { navigationTransitionCoordinator.releaseApplicationTurn() }
        let targetRootTab: AppTab = switch request.selectedTab {
        case .log, .random: .home
        case .home, .stats, .settings: request.selectedTab
        }
        let previousTab = selectedTab
        if targetRootTab != selectedTab {
            prepareStatsLifecycleChange(from: selectedTab, to: targetRootTab)
            selectedTab = targetRootTab
            await navigationTransitionCoordinator.waitForMount(of: targetRootTab)
        } else {
            // Startup can target the already-selected Home tab before its NavigationStack has
            // mounted. Waiting for that first explicit acknowledgement prevents scope publication
            // from racing SwiftUI's own initial navigation request in the same frame.
            await navigationTransitionCoordinator.waitForInitialMount(of: targetRootTab)
        }
        let result = AppRouteApplicationCoordinator.apply(
            request,
            currentSelectedTab: previousTab,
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
        if request.path.contains(where: { if case .smartShelf = $0 { true } else { false } }) {
            smartShelfInvocationID = UUID()
        }
        if result.replaysStatsTimeline {
            statsTimelineReplayID = UUID()
        }
        presentedFridgeFeature = result.presentedFridgeFeature
        // Direct assignment avoids treating a deep link to the current tab as a user reselect,
        // which would otherwise erase the path that was just validated.
        if selectedTab != result.selectedTab {
            prepareStatsLifecycleChange(from: selectedTab, to: result.selectedTab)
            selectedTab = result.selectedTab
        }
        if result.presentation == .newDrink {
            // Resolve eligibility again at presentation time. A brand can be disabled or removed
            // after WidgetKit rendered its snapshot but before the app consumes the queued URL.
            presentNewDrink(for: request.scope)
        } else if result.presentation == .scanBarcode {
            // Fridge owns the existing barcode handoff and staged-form flow. A fresh value event
            // opens it only after this scene is foreground, and remains pending through dismissal.
            scanBarcodeRequestID = UUID()
        }
        scheduleNavigationSnapshot()
    }

    private func scheduleNavigationSnapshot() {
        // A route mutation can publish both scope and path. The debouncer cancels the earlier write
        // and reads the final state after SwiftUI's current display update has completed.
        navigationSnapshotDebouncer.schedule {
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

private struct PersistedNavigationIdentities {
    let drinks: [DrinkRouteIdentity]
    let expeditionPacks: [ExpeditionPackRouteIdentity]

    static let empty = PersistedNavigationIdentities(drinks: [], expeditionPacks: [])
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
        .environmentObject(DailyAppearanceController())
        .modelContainer(SippedStoreConfiguration.makePreviewContainer())
}
