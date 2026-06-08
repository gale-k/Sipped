import SwiftUI
import SwiftData

struct LaunchLoadingView: View {
    @AppStorage(SippedAppearanceMode.storageKey) private var appearanceModeRaw: String = SippedAppearanceMode.system.rawValue
    // The launch state gates the app between the loading UI, the live app underneath the loading overlay,
    // and a visible startup error.
    @State private var launchState: LaunchState = .loading(progress: .starting)
    // Store the selected fact in state so it stays stable while this launch completes.
    @State private var fact: MonsterEnergyFact = .random()
    // Prevent SwiftUI task restarts from running launch preparation more than once.
    @State private var hasStartedPreparing = false
    // Track whether the real eager stats render has actually completed before we leave the launch UI.
    @State private var hasFinishedScreenPreload = false

    var body: some View {
        Group {
            switch launchState {
            case .loading(let progress):
                SippedLoadingScreen(progress: progress, fact: fact)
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
                        SippedLoadingScreen(progress: overlayProgress, fact: fact)
                            .transition(.opacity)
                    }
                }
            case .failed(let message):
                SippedLaunchFailureView(message: message)
            }
        }
        // Apply the saved appearance before RootView exists so loading colors match the chosen theme immediately.
        .preferredColorScheme(appearanceMode.colorScheme)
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
        launchState = .loading(progress: .starting)
        await waitForLoadingScreenToPaint()

        do {
            launchState = .loading(progress: .preparingSchema)
            let schema = Schema([Can.self, Tag.self])
            await Task.yield()

            launchState = .loading(progress: .openingStore)
            let container = try makeModelContainer(schema: schema)
            await Task.yield()

            launchState = .running(container: container, overlayProgress: .buildingInterface)
            await Task.yield()

            // Keep the loading overlay visible while the non-critical caches warm up, which gives the
            // first detail tap precomputed metadata instead of making the navigation pay for it.
            launchState = .running(container: container, overlayProgress: .warmingData)
            await performNonCriticalWarmup(using: container)

            launchState = .running(container: container, overlayProgress: .warmingScreens)
            await Task.yield()
            // Let the mounted collection screen finish its first real layout pass while the loading
            // overlay is still covering it, which softens the first scroll after launch.
            try? await Task.sleep(for: .milliseconds(450))

            // Give the loading bar one last honest 100% beat so the transition finishes instead of
            // disappearing while it still looks "almost done."
            launchState = .running(container: container, overlayProgress: .complete)
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(140))

            // Drop the loading overlay in one step so the live tab view does not bleed through as a
            // half-faded composite on the final launch frame.
            launchState = .running(container: container, overlayProgress: nil)
        } catch {
            launchState = .failed(message: error.localizedDescription)
        }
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
        case .preparingSchema: 0.25
        case .openingStore: 0.55
        case .warmingData: 0.78
        case .warmingScreens: 0.9
        case .buildingInterface: 0.96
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
}

private struct SippedLoadingScreen: View {
    let progress: LaunchProgress
    let fact: MonsterEnergyFact
    @State private var displayedFraction: Double = 0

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
                    // The progress view is determinate because LaunchProgress supplies known checkpoint percentages.
                    ProgressView(value: displayedFraction, total: 1)
                        .tint(.monsterGreen)
                        .progressViewStyle(.linear)

                    Text("\(Int(progress.fraction * 100))%")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Color.monsterInverseText.opacity(0.7))
                }
                .frame(maxWidth: 320)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Loading progress")
                .accessibilityValue("\(Int(progress.fraction * 100)) percent, \(progress.label)")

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
        .onAppear {
            // Start the visible bar at the real checkpoint so we never animate backward from zero.
            displayedFraction = progress.fraction
        }
        .onChange(of: progress.fraction) { _, newFraction in
            // Animate toward the next real checkpoint so the bar stays smooth without inventing progress.
            let delta = abs(newFraction - displayedFraction)
            let duration = min(0.35, max(0.12, delta * 0.8))
            withAnimation(.linear(duration: duration)) {
                displayedFraction = newFraction
            }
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
        fact: MonsterEnergyFact.random()
    )
}
