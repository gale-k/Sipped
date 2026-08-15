import Combine
import Foundation
import OSLog
import SwiftUI

#if canImport(UIKit)
import QuartzCore
import UIKit
#endif

// The recorder is opt-in and publishes only run boundaries, never individual frames. Production,
// normal UI tests, screenshots, and accessibility journeys therefore do not own a display link or
// invalidate a feature view while timing data is collected.
@MainActor
final class SippedTransitionPerformanceRecorder: NSObject, ObservableObject {
    static let shared = SippedTransitionPerformanceRecorder()

    @Published private(set) var activeRunID: UUID?
    @Published private(set) var activeScenario: SippedTransitionScenario?
    @Published private(set) var latestReportJSON = "pending"
    @Published private(set) var latestReportSequence = 0

    private struct ActiveRun {
        let runID: UUID
        let scenario: SippedTransitionScenario
        let startedAt: TimeInterval
        let signpostID: OSSignpostID
        let signpostState: OSSignpostIntervalState
        var phases: SippedTransitionPhaseReport
        var frames: [SippedTransitionFrameSample]
        var isMaterialMotionActive = false
        var registeredCoordinator = false
    }

    private static let logger = Logger(
        subsystem: "Kai.Sipped",
        category: "TransitionPerformance"
    )
    private static let signposter = OSSignposter(logger: logger)
    private var activeRun: ActiveRun?
    #if canImport(UIKit)
    private var displayLink: CADisplayLink?
    #endif

    var isEnabled: Bool {
        #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
        let environment = ProcessInfo.processInfo.environment
        return SippedUITestConfiguration.isActive
            && environment["SIPPED_TEST_TRANSITION_PERFORMANCE"] == "1"
        #else
        return false
        #endif
    }

    func begin(_ scenario: SippedTransitionScenario) {
        guard isEnabled else { return }
        cancelActiveRun()
        let runID = UUID()
        let signpostID = Self.signposter.makeSignpostID()
        let signpostState = Self.signposter.beginInterval(
            "Transition performance run",
            id: signpostID,
            "scenario=\(scenario.rawValue, privacy: .public) run=\(runID.uuidString, privacy: .public)"
        )
        activeRun = ActiveRun(
            runID: runID,
            scenario: scenario,
            startedAt: ProcessInfo.processInfo.systemUptime,
            signpostID: signpostID,
            signpostState: signpostState,
            phases: SippedTransitionPhaseReport(scenario: scenario),
            frames: []
        )
        activeRunID = runID
        activeScenario = scenario
        startFrameRecorder()
        Self.signposter.emitEvent("Action dispatch", id: signpostID)
    }

    func markFirstMaterialFrame(for scenario: SippedTransitionScenario) {
        guard update(scenario, onlyIfUnset: \ActiveRun.phases.firstMaterialFrame, with: {
            $0.phases.firstMaterialFrame = .measured(elapsedMilliseconds(for: $0))
            Self.signposter.emitEvent("First material frame", id: $0.signpostID)
            if scenario.motionBoundary == .firstMaterialFrame {
                $0.phases.materialMotionEnd = $0.phases.firstMaterialFrame
                Self.signposter.emitEvent("Material motion end", id: $0.signpostID)
            }
        }) else { return }
        finishIfComplete()
    }

    func markInteractiveReady(for scenario: SippedTransitionScenario) {
        guard update(scenario, onlyIfUnset: \ActiveRun.phases.interactiveReady, with: {
            $0.phases.interactiveReady = .measured(elapsedMilliseconds(for: $0))
            Self.signposter.emitEvent("Interactive ready", id: $0.signpostID)
        }) else { return }
        finishIfComplete()
    }

    func markAsyncContentComplete(for scenario: SippedTransitionScenario) {
        guard var run = activeRun,
              run.scenario == scenario,
              scenario.requiresAsyncCompletion,
              run.phases.asyncContentComplete.milliseconds?.isFinite != true else { return }
        run.phases.asyncContentComplete = .measured(elapsedMilliseconds(for: run))
        Self.signposter.emitEvent("Async content complete", id: run.signpostID)
        activeRun = run
        finishIfComplete()
    }

    func markDecorativeAnimationComplete(for scenario: SippedTransitionScenario) {
        guard var run = activeRun,
              run.scenario == scenario,
              scenario.requiresDecorativeCompletion,
              run.phases.decorativeAnimationComplete.milliseconds?.isFinite != true else { return }
        run.phases.decorativeAnimationComplete = .measured(elapsedMilliseconds(for: run))
        Self.signposter.emitEvent("Decorative animation complete", id: run.signpostID)
        activeRun = run
        finishIfComplete()
    }

    func registerSystemTransitionCoordinator(
        for scenario: SippedTransitionScenario,
        runID: UUID
    ) -> Bool {
        guard var run = activeRun,
              run.runID == runID,
              run.scenario == scenario,
              scenario.motionBoundary == .systemTransitionCoordinator,
              !run.registeredCoordinator else { return false }
        run.registeredCoordinator = true
        run.isMaterialMotionActive = true
        activeRun = run
        return true
    }

    func completeSystemTransitionCoordinator(
        for scenario: SippedTransitionScenario,
        runID: UUID,
        wasCancelled: Bool,
        completedAt: TimeInterval
    ) {
        guard var run = activeRun,
              run.runID == runID,
              run.scenario == scenario,
              run.registeredCoordinator else { return }
        run.isMaterialMotionActive = false
        // A cancelled interactive transition is not a successful presentation sample. Leaving its
        // required boundary absent makes the UI test fail closed rather than encode a false pass.
        guard !wasCancelled else {
            activeRun = run
            return
        }
        if run.phases.materialMotionEnd == nil {
            run.phases.materialMotionEnd = .measured(
                elapsedMilliseconds(for: run, at: completedAt)
            )
            Self.signposter.emitEvent("Material motion end", id: run.signpostID)
        }
        activeRun = run
        finishIfComplete()
    }

    private func update(
        _ scenario: SippedTransitionScenario,
        onlyIfUnset keyPath: KeyPath<ActiveRun, SippedTransitionPhaseMeasurement?>,
        with mutation: (inout ActiveRun) -> Void
    ) -> Bool {
        guard var run = activeRun,
              run.scenario == scenario,
              run[keyPath: keyPath] == nil else { return false }
        mutation(&run)
        activeRun = run
        return true
    }

    private func elapsedMilliseconds(for run: ActiveRun) -> Double {
        elapsedMilliseconds(for: run, at: ProcessInfo.processInfo.systemUptime)
    }

    private func elapsedMilliseconds(for run: ActiveRun, at uptime: TimeInterval) -> Double {
        max((uptime - run.startedAt) * 1_000, 0)
    }

    private func finishIfComplete() {
        guard let run = activeRun, run.phases.isComplete(for: run.scenario) else { return }
        stopFrameRecorder()
        let report = SippedTransitionPerformanceReport(
            schemaVersion: SippedTransitionPerformanceReport.currentSchemaVersion,
            runID: run.runID,
            scenario: run.scenario,
            environment: environmentReport(for: run.scenario),
            phases: run.phases,
            frames: run.frames,
            frameAnalysis: SippedTransitionFrameAnalyzer.analyse(run.frames)
        )
        Self.signposter.endInterval("Transition performance run", run.signpostState)
        activeRun = nil
        activeRunID = nil
        activeScenario = nil
        guard let data = try? JSONEncoder().encode(report),
              let json = String(data: data, encoding: .utf8) else { return }
        latestReportJSON = json
        // XCTest waits on this compact token before reading the full frame-series payload. Asking
        // Accessibility to compare two large JSON strings on every poll caused false missing-report
        // timeouts on loaded hosted simulators even though the app had completed the measurement.
        latestReportSequence += 1
        #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
        print("SIPPED_TRANSITION_REPORT \(json)")
        #endif
    }

    private func environmentReport(
        for scenario: SippedTransitionScenario
    ) -> SippedTransitionEnvironmentReport {
        let environment = ProcessInfo.processInfo.environment
        #if canImport(UIKit)
        let device = "\(UIDevice.current.name) (\(UIDevice.current.model))"
        #else
        let device = Host.current().localizedName ?? "Mac"
        #endif
        return SippedTransitionEnvironmentReport(
            fixture: environment["SIPPED_TEST_BRAND_FIXTURE"] ?? "default",
            configuration: environment["SIPPED_TRANSITION_CONFIGURATION"] ?? "Debug UI test",
            operatingSystem: ProcessInfo.processInfo.operatingSystemVersionString,
            device: device,
            gitCommit: environment["SIPPED_TRANSITION_GIT_SHA"] ?? "working-tree",
            motionBoundary: scenario.motionBoundary
        )
    }

    private func cancelActiveRun() {
        guard let run = activeRun else { return }
        stopFrameRecorder()
        Self.signposter.endInterval("Transition performance run", run.signpostState)
        activeRun = nil
        activeRunID = nil
        activeScenario = nil
    }

    private func startFrameRecorder() {
        #if canImport(UIKit)
        displayLink?.invalidate()
        let link = CADisplayLink(target: self, selector: #selector(recordFrame(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
        #endif
    }

    private func stopFrameRecorder() {
        #if canImport(UIKit)
        displayLink?.invalidate()
        displayLink = nil
        #endif
    }

    #if canImport(UIKit)
    @objc private func recordFrame(_ link: CADisplayLink) {
        guard var run = activeRun, run.frames.count < 600 else { return }
        let uptime = ProcessInfo.processInfo.systemUptime
        run.frames.append(SippedTransitionFrameSample(
            elapsedMilliseconds: max((link.timestamp - run.startedAt) * 1_000, 0),
            targetFrameDurationMilliseconds: max((link.targetTimestamp - link.timestamp) * 1_000, 0),
            callbackDelayMilliseconds: max((uptime - link.timestamp) * 1_000, 0),
            materialMotionActive: run.isMaterialMotionActive
        ))
        activeRun = run
        attachVisibleSystemTransitionCoordinatorIfNeeded()
    }

    private func attachVisibleSystemTransitionCoordinatorIfNeeded() {
        guard let run = activeRun,
              run.scenario.motionBoundary == .systemTransitionCoordinator,
              !run.registeredCoordinator,
              let coordinator = visibleSystemTransitionCoordinator() else { return }
        let scenario = run.scenario
        let runID = run.runID
        guard registerSystemTransitionCoordinator(
            for: scenario,
            runID: runID
        ) else { return }
        coordinator.animate(alongsideTransition: nil) { context in
            // The transition context is callback-scoped. Copy its scalar synchronously before
            // crossing back to the recorder's MainActor. Capturing uptime here also excludes any
            // actor-hop scheduling from the material-motion duration.
            let wasCancelled = context.isCancelled
            let completedAt = ProcessInfo.processInfo.systemUptime
            Task { @MainActor in
                self.completeSystemTransitionCoordinator(
                    for: scenario,
                    runID: runID,
                    wasCancelled: wasCancelled,
                    completedAt: completedAt
                )
            }
        }
    }

    private func visibleSystemTransitionCoordinator() -> UIViewControllerTransitionCoordinator? {
        let foregroundWindows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
            .flatMap(\.windows)
            .filter { !$0.isHidden }
        // The harness drives one foreground scene. Prefer its key window and only fall back when
        // UIKit has not assigned one yet; scanning every scene could bind to unrelated aux-window
        // animation and permanently consume this run's one coordinator registration.
        let windows = foregroundWindows.filter(\.isKeyWindow).isEmpty
            ? foregroundWindows
            : foregroundWindows.filter(\.isKeyWindow)
        var pending = windows.compactMap(\.rootViewController)
        var visited: Set<ObjectIdentifier> = []
        var nextIndex = 0
        while nextIndex < pending.count {
            let controller = pending[nextIndex]
            nextIndex += 1
            guard visited.insert(ObjectIdentifier(controller)).inserted else { continue }
            if let coordinator = controller.transitionCoordinator, coordinator.isAnimated {
                return coordinator
            }
            // SwiftUI's NavigationStack and presentation hosts are private controller trees. A
            // public child/presented traversal finds the participating controller without relying
            // on class names or changing the app's navigation implementation.
            pending.append(contentsOf: controller.children)
            if let presented = controller.presentedViewController {
                pending.append(presented)
            }
        }
        return nil
    }
    #endif
}

// Static entry points keep feature actions independent of the recorder's ObservableObject surface.
// Calls are cheap no-ops unless the dedicated harness environment is present.
@MainActor
enum SippedTransitionPerformance {
    static func begin(_ scenario: SippedTransitionScenario) {
        SippedTransitionPerformanceRecorder.shared.begin(scenario)
    }

    static func markFirstMaterialFrame(_ scenario: SippedTransitionScenario) {
        SippedTransitionPerformanceRecorder.shared.markFirstMaterialFrame(for: scenario)
    }

    static func markInteractiveReady(_ scenario: SippedTransitionScenario) {
        SippedTransitionPerformanceRecorder.shared.markInteractiveReady(for: scenario)
    }

    static func markAsyncContentComplete(_ scenario: SippedTransitionScenario) {
        SippedTransitionPerformanceRecorder.shared.markAsyncContentComplete(for: scenario)
    }

    static func markDecorativeAnimationComplete(_ scenario: SippedTransitionScenario) {
        SippedTransitionPerformanceRecorder.shared.markDecorativeAnimationComplete(for: scenario)
    }
}

// Only this one-point transport observes completed JSON. It never becomes an input to RootView,
// Stats, Collection, or Can Detail and cannot perturb the hierarchy being measured.
struct SippedTransitionPerformanceTransportOverlay: View {
    @ObservedObject private var recorder = SippedTransitionPerformanceRecorder.shared

    var body: some View {
        #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
        if recorder.isEnabled {
            // These stable accessibility transports are diagnostic values, not localised copy.
            ZStack {
                Text(verbatim: "Transition performance report")
                    .accessibilityIdentifier("sipped.transition-performance.report")
                    .accessibilityValue(recorder.latestReportJSON)

                Text(verbatim: "Transition performance report sequence")
                    .accessibilityIdentifier("sipped.transition-performance.sequence")
                    .accessibilityValue("\(recorder.latestReportSequence)")
            }
            .font(.system(size: 1))
            .frame(width: 1, height: 1)
            .opacity(0.01)
            .allowsHitTesting(false)
        }
        #endif
    }
}

// Destination probes are isolated overlays. A generic probe is used only where the destination has
// no richer semantic readiness seam; Stats, Collection, and Can Detail report their own phases.
struct SippedTransitionDestinationProbe: View {
    @ObservedObject private var recorder = SippedTransitionPerformanceRecorder.shared
    let scenarios: Set<SippedTransitionScenario>
    let marksFirstFrameAndInteractive: Bool

    var body: some View {
        if recorder.isEnabled,
           let runID = recorder.activeRunID,
           let scenario = recorder.activeScenario,
           scenarios.contains(scenario) {
            ZStack {
                if marksFirstFrameAndInteractive {
                    SippedRenderedFrameProbe {
                        recorder.markFirstMaterialFrame(for: scenario)
                        recorder.markInteractiveReady(for: scenario)
                    }
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
                }

                #if canImport(UIKit)
                if scenario.motionBoundary == .systemTransitionCoordinator {
                    SippedSystemTransitionCoordinatorProbe(
                        recorder: recorder,
                        scenario: scenario,
                        runID: runID
                    )
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
                }
                #endif
            }
            .id(runID)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
    }
}

#if canImport(UIKit)
// The view joins the destination's UIKit hierarchy, then binds to the active transition
// coordinator. Completion is the system's real end-of-motion callback; no duration is guessed.
private struct SippedSystemTransitionCoordinatorProbe: UIViewRepresentable {
    let recorder: SippedTransitionPerformanceRecorder
    let scenario: SippedTransitionScenario
    let runID: UUID

    func makeCoordinator() -> Coordinator {
        Coordinator(recorder: recorder, scenario: scenario, runID: runID)
    }

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView(frame: .zero)
        view.onAttached = context.coordinator.attach
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        context.coordinator.attach(uiView)
    }

    final class ProbeView: UIView {
        var onAttached: ((UIView) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            onAttached?(self)
        }
    }

    @MainActor
    final class Coordinator {
        let recorder: SippedTransitionPerformanceRecorder
        let scenario: SippedTransitionScenario
        let runID: UUID
        private var didAttach = false
        private var attemptsRemaining = 4

        init(
            recorder: SippedTransitionPerformanceRecorder,
            scenario: SippedTransitionScenario,
            runID: UUID
        ) {
            self.recorder = recorder
            self.scenario = scenario
            self.runID = runID
        }

        func attach(_ view: UIView) {
            guard !didAttach, attemptsRemaining > 0 else { return }
            attemptsRemaining -= 1
            guard let coordinator = view.nearestViewController?.transitionCoordinator,
                  coordinator.isAnimated else {
                // UIKit can attach the tiny representable one main turn before its parent exposes
                // the coordinator. Bounded retries preserve a fail-closed missing-motion result.
                DispatchQueue.main.async { [weak self, weak view] in
                    guard let self, let view else { return }
                    self.attach(view)
                }
                return
            }
            guard recorder.registerSystemTransitionCoordinator(
                for: scenario,
                runID: runID
            ) else { return }
            didAttach = true
            coordinator.animate(alongsideTransition: nil) { context in
                // UIKit owns the transition context only for this completion callback. Copy the
                // scalar and exact uptime before the actor hop so an expired Objective-C context
                // is never messaged and scheduling delay is not reported as visible motion.
                let wasCancelled = context.isCancelled
                let completedAt = ProcessInfo.processInfo.systemUptime
                Task { @MainActor in
                    self.recorder.completeSystemTransitionCoordinator(
                        for: self.scenario,
                        runID: self.runID,
                        wasCancelled: wasCancelled,
                        completedAt: completedAt
                    )
                }
            }
        }
    }
}

private extension UIView {
    var nearestViewController: UIViewController? {
        var responder: UIResponder? = self
        while let current = responder {
            if let controller = current as? UIViewController { return controller }
            responder = current.next
        }
        return nil
    }
}
#endif
