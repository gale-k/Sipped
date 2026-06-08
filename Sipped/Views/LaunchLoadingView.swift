import SwiftUI
import SwiftData
import Combine

struct LaunchLoadingView: View {
    @AppStorage(SippedAppearanceMode.storageKey) private var appearanceModeRaw: String = SippedAppearanceMode.system.rawValue
    // Keep one ticker alive for the whole launch so progress smoothing survives loading-screen remounts.
    private let progressTicker = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()
    // Stop the optimistic fill just shy of done so only the real completion step can hit 100%.
    private let preCompletionCeiling = 0.97
    // This curve keeps long launches moving without racing to the end too early.
    private let optimisticTimeConstant = 2.4
    // The launch state gates the app between the loading UI, the live app underneath the loading overlay,
    // and a visible startup error.
    @State private var launchState: LaunchState = .loading(progress: .starting)
    // Store the selected fact in state so it stays stable while this launch completes.
    @State private var fact: MonsterEnergyFact = .random()
    // Prevent SwiftUI task restarts from running launch preparation more than once.
    @State private var hasStartedPreparing = false
    // Track whether the real eager stats render has actually completed before we leave the launch UI.
    @State private var hasFinishedScreenPreload = false
    // Store the visible loading value outside the loading view so it never snaps back during state swaps.
    @State private var displayedFraction: Double = 0
    // Track the highest real checkpoint we have honestly reached during this launch.
    @State private var checkpointFraction: Double = 0
    // Remember when the current launch began so optimistic smoothing stays continuous across phases.
    @State private var loadingStartedAt = Date()

    var body: some View {
        Group {
            switch launchState {
            case .loading(let progress):
                SippedLoadingScreen(progress: progress, displayedFraction: displayedFraction, fact: fact)
            case .running(let container, let overlayProgress):
                ZStack {
                    // Keep one real app tree alive from the preload phase onward. This lets the Stats tab
                    // appear as soon as the persistent store is ready.
                    RootView(
                        initialSelectedTab: 0,
                        preloadsStatsDuringLaunch: false,
                        launchReturnTab: nil,
                        onStatsPreloadComplete: nil
                    )
                        .modelContainer(container)

                    if let overlayProgress {
                        SippedLoadingScreen(progress: overlayProgress, displayedFraction: displayedFraction, fact: fact)
                            .transition(.opacity)
                    }
                }
            case .failed(let message):
                SippedLaunchFailureView(message: message)
            }
        }
        // Apply the saved appearance before RootView exists so loading colors match the chosen theme immediately.
        .preferredColorScheme(appearanceMode.colorScheme)
        .onReceive(progressTicker) { tickDate in
            updateDisplayedProgress(at: tickDate)
        }
        .task {
            await prepareApp()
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
        await waitForLoadingScreenToPaint()

        do {
            showLoading(progress: .preparingSchema)
            let schema = Schema([Can.self, Tag.self])
            await Task.yield()

            showLoading(progress: .openingStore)
            let container = try makeModelContainer(schema: schema)
            await Task.yield()

            showRunning(container: container, overlayProgress: .buildingInterface)
            await Task.yield()

            // Keep the loading overlay visible while the non-critical caches warm up, which gives the
            // first detail tap precomputed metadata instead of making the navigation pay for it.
            showRunning(container: container, overlayProgress: .warmingData)
            await performNonCriticalWarmup(using: container)

            showRunning(container: container, overlayProgress: .warmingScreens)
            await Task.yield()
            // Let the mounted collection screen finish its first real layout pass while the loading
            // overlay is still covering it, which softens the first scroll after launch.
            try? await Task.sleep(for: .milliseconds(450))

            // Give the smoothed loading bar enough time to glide into its final 100% state before
            // the overlay disappears, avoiding a last-frame jump or an "almost done" cutoff.
            showRunning(container: container, overlayProgress: .complete)
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(320))

            // Drop the loading overlay in one step so the live tab view does not bleed through as a
            // half-faded composite on the final launch frame.
            launchState = .running(container: container, overlayProgress: nil)
        } catch {
            launchState = .failed(message: error.localizedDescription)
        }
    }

    private func resetDisplayedProgress() {
        // Reset the smoothing model once per launch so the first visible frame is always a clean 0%.
        displayedFraction = 0
        checkpointFraction = 0
        loadingStartedAt = Date()
    }

    private func showLoading(progress: LaunchProgress) {
        // Record the latest checkpoint before the loading screen renders it.
        checkpointFraction = max(checkpointFraction, progress.fraction)
        launchState = .loading(progress: progress)
    }

    private func showRunning(container: ModelContainer, overlayProgress: LaunchProgress?) {
        // Keep the visible fill in sync with whichever overlay phase is currently on screen.
        if let overlayProgress {
            checkpointFraction = max(checkpointFraction, overlayProgress.fraction)
        }
        launchState = .running(container: container, overlayProgress: overlayProgress)
    }

    private func updateDisplayedProgress(at tickDate: Date) {
        guard case .failed = launchState else {
            let elapsed = max(0, tickDate.timeIntervalSince(loadingStartedAt))
            let optimisticFraction = preCompletionCeiling * (1 - exp(-elapsed / optimisticTimeConstant))
            let cappedCheckpointFraction = min(checkpointFraction, preCompletionCeiling)
            let targetFraction = checkpointFraction >= 1
                ? 1
                : max(optimisticFraction, cappedCheckpointFraction)

            // Advance toward the current target without ever stepping backward between launch phases.
            let delta = targetFraction - displayedFraction
            guard abs(delta) > 0.0005 else {
                displayedFraction = targetFraction
                return
            }

            let maxStep = checkpointFraction >= 1
                ? 0.06
                : max(0.0015, min(0.012, abs(delta) * 0.12))
            displayedFraction += delta > 0 ? min(delta, maxStep) : -min(-delta, maxStep)
            return
        }

        displayedFraction = 0
    }

    private func waitForLoadingScreenToPaint() async {
        // A tiny sleep gives SwiftUI a run-loop turn to commit the loading screen before heavier startup work.
        try? await Task.sleep(for: .milliseconds(120))
    }

    private func waitForScreensToPreload() async {
        // Wait for the real Stats tab inside RootView to confirm it finished building, with a timeout so
        // launch cannot hang forever if SwiftUI drops the preload callback for any reason.
        let deadline = ContinuousClock.now + .seconds(12)
        while !hasFinishedScreenPreload && ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }

        if hasFinishedScreenPreload {
            // Give SwiftUI/Charts one more short render window while the launch overlay is still up so
            // the calendar cells and rating bars do their first layout before the user can open Stats.
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    private func performNonCriticalWarmup(using container: ModelContainer) async {
        #if DEBUG
        let startedAt = CFAbsoluteTimeGetCurrent()
        #endif
        try? LaunchWarmup.run(using: container)
        #if DEBUG
        let duration = (CFAbsoluteTimeGetCurrent() - startedAt) * 1000
        print("LaunchWarmup gated work finished in \(String(format: "%.1f", duration))ms")
        #endif
    }

    private func makeModelContainer(schema: Schema) throws -> ModelContainer {
        // Keep persistence local-only so the app always opens a single on-device store.
        let localConfig = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        return try ModelContainer(for: schema, configurations: [localConfig])
    }
}

private enum LaunchState {
    case loading(progress: LaunchProgress)
    // The optional overlay progress lets the same RootView remain mounted while the loading screen fades away.
    case running(container: ModelContainer, overlayProgress: LaunchProgress?)
    case failed(message: String)
}

private enum LaunchProgress {
    // Each phase is a real startup checkpoint rather than a timer pretending to know more than it does.
    case starting
    case preparingSchema
    case openingStore
    case warmingData
    case warmingScreens
    case buildingInterface
    case complete

    var fraction: Double {
        // These checkpoints map to startup work the app can measure honestly.
        switch self {
        case .starting: 0.05
        case .preparingSchema: 0.2
        case .openingStore: 0.45
        case .buildingInterface: 0.65
        case .warmingData: 0.8
        case .warmingScreens: 0.92
        case .complete: 1.0
        }
    }

    var label: String {
        switch self {
        case .starting: "Starting up"
        case .preparingSchema: "Preparing collection"
        case .openingStore: "Opening local store"
        case .warmingData: "Warming up stats"
        case .warmingScreens: "Priming screens"
        case .buildingInterface: "Building interface"
        case .complete: "Ready"
        }
    }

    var isComplete: Bool {
        // Keep completion checks centralized so the loading view does not depend on enum comparison details.
        if case .complete = self { return true }
        return false
    }
}

private struct SippedLoadingScreen: View {
    let progress: LaunchProgress
    let displayedFraction: Double
    let fact: MonsterEnergyFact

    var body: some View {
        ZStack {
            SippedLaunchBackground()

            VStack(spacing: 28) {
                VStack(spacing: 10) {
                    Text("loading")
                        .font(.system(size: 44, weight: .black, design: .rounded))
                        .foregroundStyle(Color.monsterInverseText)
                        .accessibilityAddTraits(.isHeader)

                    Text(progress.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.monsterInverseText.opacity(0.68))
                }

                VStack(spacing: 12) {
                    // The progress view and percentage read from the same smoothed value so they never disagree.
                    ProgressView(value: displayedFraction, total: 1)
                        .tint(.monsterGreen)
                        .progressViewStyle(.linear)

                    Text("\(Int(displayedFraction * 100))%")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Color.monsterInverseText.opacity(0.7))
                }
                .frame(maxWidth: 320)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Loading progress")
                .accessibilityValue("\(Int(displayedFraction * 100)) percent, \(progress.label)")

                VStack(spacing: 8) {
                    Text("Monster fact")
                        .font(.caption.weight(.bold))
                        .textCase(.uppercase)
                        .foregroundStyle(Color.monsterGreen)

                    Text(fact.text)
                        .font(.callout)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Color.monsterInverseText.opacity(0.84))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: 420)
            }
            .padding(32)
        }
    }
}

private struct SippedLaunchFailureView: View {
    let message: String

    var body: some View {
        ZStack {
            SippedLaunchBackground()

            VStack(spacing: 12) {
                Text("Could not load Sipped")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Color.monsterInverseText)

                Text(message)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.monsterInverseText.opacity(0.72))
            }
            .padding(32)
        }
    }
}

private struct SippedLaunchBackground: View {
    var body: some View {
        ZStack {
            // The shared theme background includes translucent accent layers, so this solid base keeps
            // the warming app tree from showing through the loading screen.
            Color.monsterBackground
                .ignoresSafeArea()

            // Reusing the shared background keeps launch visuals in sync with the rest of the themed app.
            SippedThemeBackground()
        }
    }
}

private struct MonsterEnergyFact {
    let text: String

    static func random() -> MonsterEnergyFact {
        // Falling back to the first fact keeps previews and launches safe even if the list changes later.
        facts.randomElement() ?? facts[0]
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
        fact: MonsterEnergyFact.random()
    )
}
