import SwiftUI
import SwiftData
import Observation
import Combine
#if canImport(UIKit)
import UIKit
#endif

struct LaunchLoadingView: View {
    // The app shell resolves this before the first SwiftUI frame so loading never begins with a
    // temporary Classic palette before switching to the saved constant or brand theme.
    let initialThemeResolution: ThemeResolution
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
    @EnvironmentObject private var fridgeLayoutController: FridgeLayoutController
    @EnvironmentObject private var dailyAppearanceController: DailyAppearanceController
    @EnvironmentObject private var cloudAdoptionController: SippedCloudAdoptionController
    @AppStorage(SippedAppearanceMode.storageKey) private var appearanceModeRaw: String = SippedAppearanceMode.system.rawValue
    // Reuse an exponentially smoothed real launch duration so future launches have an evidence-based prediction.
    @AppStorage("launchLoading.estimatedDuration") private var estimatedLaunchDuration: Double = 2.5
    // The launch state gates the app between the loading UI, the live app underneath the loading overlay,
    // and a visible startup error.
    @State private var launchState: LaunchState = .loading(progress: .starting)
    // Store the selected fact in state so it stays stable while this launch completes.
    @State private var fact: MonsterEnergyFact = .random()
    // Prevent SwiftUI task restarts from running launch preparation more than once.
    @State private var hasStartedPreparing = false
    // Observation scopes the 30 fps fraction to the loading leaf. Root preparation and the mounted
    // app tree are no longer rebuilt for each cosmetic progress tick.
    @State private var progressDisplay = LaunchProgressDisplay()
    // Overlay phase is reference-owned so post-mount progress changes invalidate only the loading
    // leaf, never RootView's already-live NavigationStack hierarchy.
    @State private var launchOverlayState = LaunchOverlayState()
    // The final checkpoint waits for RootView to apply its restored startup route, not merely mount.
    @State private var interfaceDidRestoreStartup = false
    // These values own the prediction loop for exactly one launch and are cancelled once loading finishes.
    @State private var loadingStartedAt = Date()
    @State private var predictionPhaseStartedAt = Date()
    @State private var predictionPhaseStartFraction: Double = 0
    @State private var progressPredictionTask: Task<Void, Never>?
    // Each WindowGroup scene owns a stable consumer ID. URLs are targeted to the scene that
    // received them, while process notifications select the most recently active consumer.
    @State private var routeConsumerID = UUID()

    init(initialThemeResolution: ThemeResolution = .classicGlobal) {
        self.initialThemeResolution = initialThemeResolution
    }

    var body: some View {
        Group {
            switch launchState {
            case .loading(let progress):
                LaunchProgressScreen(
                    progress: progress,
                    display: progressDisplay,
                    fact: fact,
                    themeResolution: initialThemeResolution
                )
            case .running(let container, let overlayProgress):
                ZStack {
                    // Keep one RootView alive while startup restoration happens behind the opaque
                    // loading screen. Hiding it from input and accessibility prevents the overlap
                    // that originally caused the covered-root architecture to be removed.
                    LaunchMountedRootView(
                        container: container,
                        routeConsumerID: routeConsumerID,
                        isStartupCovered: overlayProgress != nil,
                        startupDidRestore: {
                            interfaceDidRestoreStartup = true
                        }
                    )
                    .equatable()
                    .allowsHitTesting(overlayProgress == nil)
                    .accessibilityHidden(overlayProgress != nil)

                    if let overlayProgress {
                        LaunchProgressScreen(
                            progress: overlayProgress,
                            display: progressDisplay,
                            fact: fact,
                            themeResolution: initialThemeResolution
                        )
                        .zIndex(1)
                    }
                }
            case .failed(let message, let safetyBackupURL):
                SippedLaunchFailureView(
                    message: message,
                    safetyBackupURL: safetyBackupURL,
                    themeResolution: initialThemeResolution
                ) {
                    // A transient disk or protection error should not permanently lock this app
                    // process. Resetting the guard starts the complete verified launch path again.
                    hasStartedPreparing = false
                    Task { await prepareApp() }
                }
            }
        }
        .overlay {
            // UI automation observes readiness without forcing the launch host to read the overlay
            // state and consequently rebuild the mounted navigation hierarchy.
            LaunchReadinessMarker(state: launchOverlayState)
        }
        // Apply the saved appearance before RootView exists so loading colours match the chosen theme immediately.
        .preferredColorScheme(appearanceMode.colorScheme)
        // Install the resolved palette directly at the launch boundary. This prevents the loading
        // tree from observing the shared Classic fallback while a nested theme scope is created.
        .environment(\.sippedThemeResolution, initialThemeResolution)
        .background {
            SippedSceneFocusReporter {
                AppRouteInbox.shared.markConsumerFocused(routeConsumerID)
            }
            .frame(width: 0, height: 0)
        }
        #if os(macOS)
        // Focused scene values make application-menu commands deterministic with several windows.
        .focusedSceneValue(\.sippedRouteConsumerID, routeConsumerID)
        #endif
        .task {
            AppRouteInbox.shared.registerConsumer(
                routeConsumerID,
                isActive: scenePhase == .active
            )
            await prepareApp()
        }
        .onOpenURL { url in
            #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
            if SippedShortcutUITestTransport.receive(url) { return }
            #endif
            // This handler remains mounted during loading and normal app use. Targeting the scene
            // prevents a background iPad/macOS window from stealing an active window's URL.
            AppRouteInbox.shared.receive(url, targetConsumerID: routeConsumerID)
        }
        .onDisappear {
            // Do not leave a progress updater alive if SwiftUI removes the launch host unexpectedly.
            progressPredictionTask?.cancel()
            // This also retargets a URL received during migration if its window closes before
            // RootView exists, preventing a nonexistent scene ID blocking later routes.
            AppRouteInbox.shared.unregisterConsumer(routeConsumerID)
        }
        .onChange(of: scenePhase) { _, phase in
            AppRouteInbox.shared.setConsumer(routeConsumerID, isActive: phase == .active)
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: .sippedCloudAdoptionRequestsStoreReload
            )
        ) { _ in
            // Drop the mounted hierarchy before reopening the newly selected store. No V3 and V4
            // containers are live under RootView at the same time.
            launchState = .loading(progress: .preparingSippedData)
            launchOverlayState.progress = .preparingSippedData
            launchOverlayState.isReady = false
            hasStartedPreparing = false
            Task { await prepareApp() }
        }
        .onReceive(cloudAdoptionController.$ledger.compactMap { $0?.state }) { state in
            // Adoption publishes only durable ledger checkpoints. Mirroring them into the launch
            // label never invents progress ahead of a completed write or verification.
            guard launchOverlayState.progress != nil, hasStartedPreparing,
                  let progress = LaunchProgress(adoptionState: state) else { return }
            showLoading(progress: progress)
        }
    }

    private var appearanceMode: SippedAppearanceMode {
        SippedAppearanceMode(rawValue: appearanceModeRaw) ?? .system
    }

    private func prepareApp() async {
        guard !hasStartedPreparing else { return }
        hasStartedPreparing = true

        // Pick a new fact for every app launch before any heavier startup work begins.
        fact = .random()
        resetDisplayedProgress()
        showLoading(progress: .starting)
        startProgressPrediction()
        await waitForLoadingScreenToPaint()

        do {
            showLoading(progress: .preparingSchema)
            await waitForLoadingScreenToPaint()

            // Materialise the current explicit schema before migration. The coordinator alone is allowed
            // to open V1 first, force-refresh its safety archive and release that source container.
            _ = SippedStoreConfiguration.currentSchema
            try Task.checkCancellation()

            showLoading(progress: .protectingCollection)
            await waitForLoadingScreenToPaint()

            // The adoption controller returns only an explicitly local V4 store or a private-cloud
            // V4 store selected by a durable, account-checked ledger.
            #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
            let adoptionConfiguration = SippedUITestConfiguration.isActive
                ? try SippedUITestConfiguration.cloudAdoptionConfiguration()
                : try SippedCloudAdoptionConfiguration.production()
            #else
            let adoptionConfiguration = try SippedCloudAdoptionConfiguration.production()
            #endif
            let adoption = try await cloudAdoptionController.prepareForLaunch(
                configuration: adoptionConfiguration,
                brandPreferencesController: brandPreferencesController,
                fridgeLayoutController: fridgeLayoutController,
                defaults: SippedProcessDefaults.current
            )
            let container = adoption.container
            dailyAppearanceController.reloadFromDefaults()
            #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
            try SippedUITestConfiguration.installPopulatedFixtureIfRequested(in: container)
            #endif
            // V7 seeds families created by earlier packaging builds and repairs delayed shared
            // profile/story projections before collection or detail views can observe divergence.
            try PackagingVariantStore.reconcile(in: container.mainContext)
            try Task.checkCancellation()

            interfaceDidRestoreStartup = false
            showRunning(container: container, overlayProgress: .buildingInterface)

            // RootView may first construct its global Home state before applying Last Brand or
            // Last Destination. Keep that intermediate palette completely covered until the
            // validated startup request and any queued inbound route have both been applied.
            try await waitForInterfaceToBecomeReady()
            try Task.checkCancellation()

            // Let the visible value catch up through the final preparation phase instead of jumping
            // from the store checkpoint straight to completion.
            await waitForDisplayedProgress(toReach: 0.97, maximumFrames: 24)

            showRunning(container: container, overlayProgress: .complete)
            await waitForDisplayedProgress(toReach: 0.995, maximumFrames: 8)
            progressDisplay.fraction = 1
            // Let the final 120 ms layer interpolation finish before removing its cover. The
            // semantic predictor may reach 100% before a delayed layout has finished animating.
            try await Task.sleep(for: .milliseconds(120))

            // Remove the opaque layer without rebuilding RootView only after its destination is
            // ready, so the first uncovered frame already carries the final resolved theme.
            launchOverlayState.progress = nil
            launchState = .running(container: container, overlayProgress: nil)
            #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
            // Capture readiness inside the app process before XCTest observes the accessibility
            // marker. The opt-in validation symbol keeps the same clock available to an optimised
            // Release harness while ordinary App Store Release binaries omit the test transport.
            launchOverlayState.readyElapsedMilliseconds =
                SippedLaunchPerformanceClock.elapsedMilliseconds(
                    completedAt: ProcessInfo.processInfo.systemUptime,
                    environment: ProcessInfo.processInfo.environment
                )
            #endif
            launchOverlayState.isReady = true
            finishProgressPrediction()
        } catch is CancellationError {
            // A cancelled SwiftUI task should stop quietly rather than replacing a disappearing view with an error.
            progressPredictionTask?.cancel()
            return
        } catch let migrationError as SippedMigrationLaunchError {
            progressPredictionTask?.cancel()
            launchOverlayState.progress = nil
            launchState = .failed(
                message: migrationError.localizedDescription,
                safetyBackupURL: migrationError.safetyBackupURL
            )
        } catch let adoptionError as SippedCloudAdoptionLaunchError {
            progressPredictionTask?.cancel()
            launchOverlayState.progress = nil
            launchState = .failed(
                message: adoptionError.localizedDescription,
                safetyBackupURL: adoptionError.safetyBackupURL
            )
        } catch {
            progressPredictionTask?.cancel()
            launchOverlayState.progress = nil
            launchState = .failed(message: error.localizedDescription, safetyBackupURL: nil)
        }
    }

    private func resetDisplayedProgress() {
        // Reset the loading bar so the first visible frame always starts from the true beginning.
        progressPredictionTask?.cancel()
        progressDisplay.fraction = 0
        progressDisplay.estimatedDuration = estimatedLaunchDuration
        interfaceDidRestoreStartup = false
        loadingStartedAt = Date()
        predictionPhaseStartedAt = loadingStartedAt
        predictionPhaseStartFraction = 0
    }

    private func showLoading(progress: LaunchProgress) {
        // Several durable adoption states share one visible phase. Repeating that phase must not
        // restart its prediction clock and make the percentage lag behind the animated bar.
        if case .loading(let current) = launchState, current == progress { return }
        updatePredictedProgress()
        launchOverlayState.progress = progress
        launchOverlayState.isReady = false
        launchOverlayState.readyElapsedMilliseconds = nil
        launchState = .loading(progress: progress)
        beginPredictionPhase()
    }

    private func showRunning(container: ModelContainer, overlayProgress: LaunchProgress?) {
        updatePredictedProgress()
        launchOverlayState.progress = overlayProgress
        launchOverlayState.isReady = false
        launchState = .running(container: container, overlayProgress: overlayProgress)
        if overlayProgress != nil {
            beginPredictionPhase()
        }
    }

    private func beginPredictionPhase() {
        // Every phase starts from the exact number already on screen, preventing checkpoint transitions from jumping.
        predictionPhaseStartFraction = progressDisplay.fraction
        predictionPhaseStartedAt = Date()
    }

    private func waitForLoadingScreenToPaint() async {
        // One scheduling turn plus a display interval is sufficient for SwiftUI to commit the
        // checkpoint. The former fixed 120 ms pause delayed every launch regardless of real work.
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(16))
    }

    private func startProgressPrediction() {
        // Update the semantic percentage when MainActor is available. On iOS the bar's layer
        // independently interpolates through the same phase while store work occupies this actor.
        progressPredictionTask = Task { @MainActor in
            while !Task.isCancelled {
                updatePredictedProgress()
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
    }

    private func updatePredictedProgress() {
        guard let progress = launchOverlayState.progress else { return }

        let phaseElapsed = Date().timeIntervalSince(predictionPhaseStartedAt)
        let safeEstimate = min(max(estimatedLaunchDuration, 0.5), 12)
        let phaseDuration = progress.predictedDuration(totalLaunchEstimate: safeEstimate)
        let phaseCompletion = min(max(phaseElapsed / phaseDuration, 0), 1)
        let predictedFraction = predictionPhaseStartFraction
            + ((progress.predictionCeiling - predictionPhaseStartFraction) * phaseCompletion)

        // Phase-local interpolation starts moving immediately while its ceiling still prevents unverified progress.
        progressDisplay.fraction = max(
            progressDisplay.fraction,
            min(predictedFraction, progress.predictionCeiling)
        )
    }

    private func finishProgressPrediction() {
        progressPredictionTask?.cancel()

        let measuredDuration = Date().timeIntervalSince(loadingStartedAt)
        let clampedDuration = min(max(measuredDuration, 0.5), 12)
        // Weight the latest real launch strongly enough to adapt while avoiding a single outlier rewriting the estimate.
        estimatedLaunchDuration = (estimatedLaunchDuration * 0.65) + (clampedDuration * 0.35)
    }

    private func waitForInterfaceToBecomeReady() async throws {
        // A bounded wait prevents a missed restoration callback from turning into an infinite loading screen.
        // Twelve seconds matches the app's maximum measured-launch budget and leaves catalogue
        // validation and larger local stores enough time to finish on slower supported devices.
        for _ in 0..<750 {
            try Task.checkCancellation()
            if interfaceDidRestoreStartup { return }
            try await Task.sleep(for: .milliseconds(16))
        }

        throw LaunchPreparationError.interfaceReadinessTimedOut
    }

    private func waitForDisplayedProgress(toReach target: Double, maximumFrames: Int) async {
        // Keep the overlay present while the 30 fps predictor visibly crosses the requested threshold.
        for _ in 0..<maximumFrames {
            if Task.isCancelled || progressDisplay.fraction >= target { return }
            try? await Task.sleep(for: .milliseconds(16))
        }
    }
}

// Loading progress changes several times after the real interface mounts. This equatable boundary
// prevents those parent-only overlay updates from rebuilding RootView's NavigationStack graph while
// still allowing every state, query and environment change owned inside RootView to update normally.
private struct LaunchMountedRootView: View, Equatable {
    let container: ModelContainer
    let routeConsumerID: UUID
    let isStartupCovered: Bool
    let startupDidRestore: () -> Void
    private let containerIdentity: ObjectIdentifier

    init(
        container: ModelContainer,
        routeConsumerID: UUID,
        isStartupCovered: Bool,
        startupDidRestore: @escaping () -> Void
    ) {
        self.container = container
        self.routeConsumerID = routeConsumerID
        self.isStartupCovered = isStartupCovered
        self.startupDidRestore = startupDidRestore
        containerIdentity = ObjectIdentifier(container)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.containerIdentity == rhs.containerIdentity
            && lhs.routeConsumerID == rhs.routeConsumerID
            && lhs.isStartupCovered == rhs.isStartupCovered
    }

    var body: some View {
        RootView(
            routeConsumerID: routeConsumerID,
            isStartupCovered: isStartupCovered,
            startupDidRestore: startupDidRestore
        )
            .modelContainer(container)
            // A store reload must discard observers and prepared rows belonging to the old store.
            .id(ObjectIdentifier(container))
    }
}

// The loading host mutates this reference from its preparation methods, while Observation records
// fraction reads only in LaunchProgressScreen. This keeps cosmetic timer updates out of the host.
@Observable
private final class LaunchProgressDisplay {
    var fraction: Double = 0
    var estimatedDuration: Double = 2.5
}

@Observable
private final class LaunchOverlayState {
    var progress: LaunchProgress? = .starting
    var isReady = false
    // This DEBUG-only test payload stays nil in production launches because no dispatch timestamp
    // is injected. Keeping it on the leaf state avoids rebuilding the mounted RootView.
    var readyElapsedMilliseconds: Double?
}

private struct LaunchReadinessMarker: View {
    let state: LaunchOverlayState

    private var elapsedValue: String {
        guard let milliseconds = state.readyElapsedMilliseconds else { return "unavailable" }
        return String(milliseconds)
    }

    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .accessibilityElement()
            .accessibilityIdentifier(state.isReady ? "sipped.ready" : "sipped.loading")
            .accessibilityValue(elapsedValue)
    }
}

private struct LaunchProgressScreen: View {
    let progress: LaunchProgress
    let display: LaunchProgressDisplay
    let fact: MonsterEnergyFact
    let themeResolution: ThemeResolution

    var body: some View {
        SippedLoadingScreen(
            progress: progress,
            displayedFraction: display.fraction,
            fact: fact,
            themeResolution: themeResolution,
            estimatedDuration: display.estimatedDuration
        )
    }
}

private enum LaunchState {
    case loading(progress: LaunchProgress)
    // The optional overlay lets one RootView retain its navigation state while restoration finishes.
    case running(container: ModelContainer, overlayProgress: LaunchProgress?)
    case failed(message: String, safetyBackupURL: URL?)
}

private enum LaunchPreparationError: LocalizedError {
    case interfaceReadinessTimedOut

    var errorDescription: String? {
        switch self {
        case .interfaceReadinessTimedOut:
            "The app interface took too long to become ready. Please try opening Sipped again."
        }
    }
}

private enum LaunchProgress: Equatable {
    // Each phase is a real startup checkpoint rather than a timer pretending to know more than it does.
    case starting
    case preparingSchema
    case openingStore
    case protectingCollection
    case preparingSippedData
    case creatingSafetyBackup
    case addingToCloud
    case verifyingCloudCopy
    case restoringFromCloud
    case restoringPreviousLocal
    case buildingInterface
    case complete

    var label: String {
        switch self {
        case .starting: "Starting up"
        case .preparingSchema: "Preparing collection"
        case .openingStore: "Opening local store"
        case .protectingCollection: "Protecting collection"
        case .preparingSippedData: "Preparing your Sipped data"
        case .creatingSafetyBackup: "Creating safety backup"
        case .addingToCloud: "Adding your Sipped data to iCloud"
        case .verifyingCloudCopy: "Verifying the cloud copy"
        case .restoringFromCloud: "Restoring from iCloud"
        case .restoringPreviousLocal: "Restoring previous local copy"
        case .buildingInterface: "Building interface"
        case .complete: "Ready"
        }
    }

    var predictionCeiling: Double {
        // Each ceiling is the next real checkpoint, so predicted time can smooth a phase without skipping it.
        switch self {
        case .starting: 0.08
        case .preparingSchema: 0.18
        case .openingStore: 0.68
        case .protectingCollection: 0.88
        case .preparingSippedData: 0.34
        case .creatingSafetyBackup: 0.48
        case .addingToCloud: 0.72
        case .verifyingCloudCopy: 0.86
        case .restoringFromCloud: 0.82
        case .restoringPreviousLocal: 0.78
        case .buildingInterface: 0.99
        case .complete: 1.0
        }
    }

    func predictedDuration(totalLaunchEstimate: Double) -> Double {
        // Short UI phases use stable visual timings; the store phase adapts to measured launch history.
        switch self {
        case .starting: 0.18
        case .preparingSchema: 0.24
        case .openingStore: min(max(totalLaunchEstimate * 0.48, 0.4), 1.6)
        case .protectingCollection: min(max(totalLaunchEstimate * 0.22, 0.2), 1.2)
        case .preparingSippedData: min(max(totalLaunchEstimate * 0.24, 0.3), 1.4)
        case .creatingSafetyBackup: min(max(totalLaunchEstimate * 0.28, 0.4), 2.0)
        case .addingToCloud: min(max(totalLaunchEstimate * 0.42, 0.8), 4.0)
        case .verifyingCloudCopy: min(max(totalLaunchEstimate * 0.24, 0.4), 2.0)
        case .restoringFromCloud: min(max(totalLaunchEstimate * 0.42, 0.8), 4.0)
        case .restoringPreviousLocal: min(max(totalLaunchEstimate * 0.24, 0.4), 2.0)
        case .buildingInterface: 0.45
        case .complete: 0.12
        }
    }

    var isComplete: Bool {
        // Keep completion checks centralized so the loading view does not depend on enum comparison details.
        if case .complete = self { return true }
        return false
    }

    init?(adoptionState: SippedCloudAdoptionState) {
        switch adoptionState {
        case .preparingLocal, .buildingLocalV4, .localOnly, .awaitingAuthority:
            self = .preparingSippedData
        case .creatingSafetyBackup:
            self = .creatingSafetyBackup
        case .checkingAccount, .claimingInitialSeed, .seeding, .waitingForCloudExport:
            self = .addingToCloud
        case .verifyingLocalV4, .verifyingCloudCopy:
            self = .verifyingCloudCopy
        case .waitingForInitialHydration:
            self = .restoringFromCloud
        case .restoringPreviousLocal:
            self = .restoringPreviousLocal
        case .additionalLocalData, .available, .paused:
            return nil
        }
    }
}

private struct SippedLoadingScreen: View {
    let progress: LaunchProgress
    let displayedFraction: Double
    let fact: MonsterEnergyFact
    let themeResolution: ThemeResolution
    var estimatedDuration: Double = 2.5

    var body: some View {
        ZStack {
            SippedLaunchBackground(theme: themeResolution.theme)

            VStack(spacing: 28) {
                VStack(spacing: 10) {
                    Text("loading")
                        .font(.system(size: 44, weight: .black, design: .rounded))
                        .foregroundStyle(SippedThemeColor.inverseText)
                        .accessibilityAddTraits(.isHeader)

                    Text(progress.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.inverseText.opacity(0.68))
                }

                VStack(spacing: 12) {
                    // The percentage and bar share the same phase prediction; the iOS layer keeps
                    // interpolating between these semantic updates without rebuilding the app.
                    #if canImport(UIKit)
                    // Core Animation runs this interpolation in the render server even while a
                    // synchronous SwiftData checkpoint briefly occupies the application's thread.
                    LaunchProgressTrack(
                        fraction: displayedFraction,
                        target: progress.predictionCeiling,
                        duration: progress.predictedDuration(totalLaunchEstimate: estimatedDuration),
                        phase: progress.label,
                        tint: UIColor(themeResolution.theme.accent)
                    )
                    .frame(height: 4)
                    .accessibilityHidden(true)
                    #else
                    ProgressView(value: displayedFraction, total: 1)
                        .sippedThemeTint()
                        .progressViewStyle(.linear)
                    #endif

                    Text("\(Int(displayedFraction * 100))%")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(SippedThemeColor.inverseText.opacity(0.7))
                        .contentTransition(.numericText(value: displayedFraction))
                }
                .frame(maxWidth: 320)
                // Animate only between verified checkpoints; no timer invents progress the app has not reached.
                // Keep interpolation shorter than the final paint allowance so 100% is visible before dismissal.
                .animation(.linear(duration: 0.1), value: displayedFraction)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Loading progress")
                .accessibilityValue("\(Int(displayedFraction * 100)) percent, \(progress.label)")

                VStack(spacing: 8) {
                    Text("Monster fact")
                        .font(.caption.weight(.bold))
                        .textCase(.uppercase)
                        .foregroundStyle(SippedThemeColor.accentText)

                    Text(fact.text)
                        .font(.callout)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(SippedThemeColor.inverseText.opacity(0.84))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: 420)
            }
            .padding(32)
        }
    }
}

#if canImport(UIKit)
// A dedicated layer avoids restarting a SwiftUI width animation on every 30 Hz percentage tick.
// Each actual checkpoint retargets from the currently visible width and never moves backwards.
private struct LaunchProgressTrack: UIViewRepresentable {
    let fraction: Double
    let target: Double
    let duration: Double
    let phase: String
    let tint: UIColor

    func makeUIView(context: Context) -> TrackView {
        let view = TrackView()
        view.startFraction = fraction
        return view
    }

    func updateUIView(_ view: TrackView, context: Context) {
        view.fill.backgroundColor = tint.cgColor
        view.backgroundColor = tint.withAlphaComponent(0.18)
        view.setProgress(target: target, duration: duration, phase: phase)
    }

    final class TrackView: UIView {
        let fill = CALayer()
        var startFraction = 0.0
        private var phase: String?
        private var target = 0.0
        private var duration = 0.0
        private var needsAnimation = false

        override init(frame: CGRect) {
            super.init(frame: frame)
            layer.addSublayer(fill)
            fill.anchorPoint = CGPoint(x: 0, y: 0.5)
            clipsToBounds = true
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        func setProgress(target: Double, duration: Double, phase: String) {
            guard self.phase != phase else { return }
            self.phase = phase
            self.target = target
            self.duration = duration
            needsAnimation = true
            setNeedsLayout()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.width > 0 else { return }
            layer.cornerRadius = bounds.height / 2
            fill.cornerRadius = bounds.height / 2
            guard needsAnimation else { return }
            needsAnimation = false
            let currentWidth = fill.presentation()?.bounds.width ?? bounds.width * startFraction
            let finalWidth = max(currentWidth, bounds.width * target)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            fill.position = CGPoint(x: 0, y: bounds.midY)
            fill.bounds = CGRect(x: 0, y: 0, width: finalWidth, height: bounds.height)
            CATransaction.commit()
            let animation = CABasicAnimation(keyPath: "bounds.size.width")
            animation.fromValue = currentWidth
            animation.toValue = finalWidth
            animation.duration = duration
            animation.timingFunction = CAMediaTimingFunction(name: .linear)
            fill.add(animation, forKey: "launch-progress")
            startFraction = finalWidth / bounds.width
        }
    }
}
#endif

private struct SippedLaunchFailureView: View {
    let message: String
    let safetyBackupURL: URL?
    let themeResolution: ThemeResolution
    let retry: () -> Void

    var body: some View {
        ZStack {
            SippedLaunchBackground(theme: themeResolution.theme)

            VStack(spacing: 12) {
                Text("Could not load Sipped")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(SippedThemeColor.inverseText)

                Text(message)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(SippedThemeColor.inverseText.opacity(0.72))

                Text("Your collection has not been opened in a partially migrated state.")
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(SippedThemeColor.inverseText.opacity(0.64))

                if let safetyBackupURL {
                    // ShareLink exports the already verified frozen v12 ZIP; recovery never runs
                    // a normalised import or replaces the store automatically.
                    ShareLink(item: safetyBackupURL) {
                        Label("Save Safety Backup", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.bordered)
                    .sippedThemeTint()
                    .accessibilityHint("Shares the verified backup created before migration")

                    Text(safetyBackupDetails(for: safetyBackupURL))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(SippedThemeColor.inverseText.opacity(0.56))
                }

                Button("Try Again", action: retry)
                    .buttonStyle(.borderedProminent)
                    .sippedThemeTint()
                    .accessibilityHint("Retries opening the local store and verifying its safety backup")
            }
            .padding(32)
        }
    }

    private func safetyBackupDetails(for url: URL) -> String {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let size = values?.fileSize.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) }
            ?? "size unavailable"
        let date = values?.contentModificationDate?.formatted(
            date: .abbreviated,
            time: .shortened
        ) ?? "date unavailable"
        return "Verified backup: \(date) · \(size)"
    }
}

private struct SippedLaunchBackground: View {
    let theme: SippedAppTheme

    var body: some View {
        ZStack {
            // The shared theme background includes translucent accent layers, so this solid base keeps
            // the warming app tree from showing through the loading screen.
            SippedThemeColor.background
                .ignoresSafeArea()

            // The launch background is already resolved before it appears, so a theme transition
            // animation here would only make any late environment update look like a colour flash.
            SippedThemeBackground(theme: theme, animatesThemeChanges: false)
        }
    }
}

private struct MonsterEnergyFact {
    let text: String

    static func random() -> MonsterEnergyFact {
        // A literal fallback keeps launch safe even if the curated list is accidentally emptied.
        facts.randomElement() ?? MonsterEnergyFact(text: "Track the drinks you discover, buy, and enjoy.")
    }

    private static let facts: [MonsterEnergyFact] = [
        MonsterEnergyFact(text: "Monster Energy launched in 2002 under Hansen Natural Corporation."),
        MonsterEnergyFact(text: "Hansen Natural Corporation changed its name to Monster Beverage Corporation in 2012."),
        MonsterEnergyFact(text: "The original Monster Energy can is known for its black background and bright green claw-mark M."),
        MonsterEnergyFact(text: "Monster's Java line blends coffee-style drinks with the brand's energy-drink format."),
        MonsterEnergyFact(text: "Monster Rehab drinks are non-carbonated tea-and-energy-drink blends."),
        MonsterEnergyFact(text: "Monster Energy's Ultra line is known for zero-sugar flavors such as Zero Ultra."),
        MonsterEnergyFact(text: "A 16 fl oz US can of original Monster Energy lists 160 mg of caffeine."),
        MonsterEnergyFact(text: "Monster has long promoted the brand through motorsports, action sports, music, and gaming.")
    ]
}

#Preview {
    SippedLoadingScreen(
        progress: .openingStore,
        displayedFraction: 0.45,
        fact: MonsterEnergyFact.random(),
        themeResolution: .classicGlobal
    )
}
