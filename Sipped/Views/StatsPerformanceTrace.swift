import Foundation
import OSLog
import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// A one-shot display-link probe reports the first frame after this representable enters a window.
// SwiftUI's onAppear fires during tree construction and is therefore too early to claim a committed
// material frame in the issue #189 transition measurements.
struct StatsRenderedFrameProbe: View {
    let onFrame: @MainActor @Sendable () -> Void

    var body: some View {
        // Forward through an explicitly sendable closure so Swift preserves the callback's
        // main-actor contract when crossing the platform-representable boundary.
        StatsPlatformFrameProbe { @MainActor @Sendable in
            onFrame()
        }
    }
}

#if canImport(UIKit)
private struct StatsPlatformFrameProbe: UIViewRepresentable {
    let onFrame: @MainActor @Sendable () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator { @MainActor @Sendable in
            onFrame()
        }
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        DispatchQueue.main.async { context.coordinator.schedule() }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.schedule()
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        // A display link retains its target while scheduled. Explicit teardown prevents a removed
        // SwiftUI probe from surviving until a later run-loop callback breaks that relationship.
        coordinator.cancel()
    }

    @MainActor
    final class Coordinator: NSObject {
        let onFrame: @MainActor @Sendable () -> Void
        private var displayLink: CADisplayLink?
        private var didReport = false
        // The first callback precedes Core Animation's pending commit. Reporting on the following
        // callback ensures one complete submission opportunity occurred while the probe was live.
        private var remainingDisplayLinks = 2

        init(onFrame: @escaping @MainActor @Sendable () -> Void) {
            self.onFrame = onFrame
        }

        func schedule() {
            guard !didReport, displayLink == nil else { return }
            let displayLink = CADisplayLink(target: self, selector: #selector(displayLinkFired))
            self.displayLink = displayLink
            displayLink.add(to: .main, forMode: .common)
        }

        @objc private func displayLinkFired() {
            remainingDisplayLinks -= 1
            guard remainingDisplayLinks == 0 else { return }
            displayLink?.invalidate()
            displayLink = nil
            guard !didReport else { return }
            didReport = true
            onFrame()
        }

        func cancel() {
            didReport = true
            displayLink?.invalidate()
            displayLink = nil
        }

        deinit {
            displayLink?.invalidate()
        }
    }
}
#elseif canImport(AppKit)
private struct StatsPlatformFrameProbe: NSViewRepresentable {
    let onFrame: @MainActor @Sendable () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator { @MainActor @Sendable in
            onFrame()
        }
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async { context.coordinator.reportOnce() }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { context.coordinator.reportOnce() }
    }

    @MainActor
    final class Coordinator {
        let onFrame: @MainActor @Sendable () -> Void
        private var didReport = false

        init(onFrame: @escaping @MainActor @Sendable () -> Void) {
            self.onFrame = onFrame
        }

        func reportOnce() {
            guard !didReport else { return }
            didReport = true
            onFrame()
        }
    }
}
#else
private struct StatsPlatformFrameProbe: View {
    let onFrame: @MainActor @Sendable () -> Void

    var body: some View {
        Color.clear.task { onFrame() }
    }
}
#endif

struct StatsPerformanceInterval {
    let state: OSSignpostIntervalState
    let startedAt: CFAbsoluteTime
}

// Signposts expose each boundary to Instruments/ETTrace, while DEBUG log lines retain exact raw
// milliseconds for the reproducible small/medium/large fixture report.
@MainActor
enum StatsPerformanceTrace {
    private struct ActiveTransition {
        let signpostID: OSSignpostID
        let state: OSSignpostIntervalState
        let startedAt: CFAbsoluteTime
        var firstFrameAt: CFAbsoluteTime?
        var coreReady = false
        var brandReady = false
        // Analytics may finish before a display-link probe fires. Retaining the completed value
        // until the tab is left keeps those later frame boundaries measurable and makes duplicate
        // cache/publication callbacks return one stable completion duration.
        var analyticsCompletionMilliseconds: Double?
    }

    private static let logger = Logger(subsystem: "Kai.Sipped", category: "StatsPerformance")
    private static let signposter = OSSignposter(logger: logger)
    private static var transitions: [UUID: ActiveTransition] = [:]

    static func beginTransition(transitionID: UUID) {
        let signpostID = signposter.makeSignpostID()
        let state = signposter.beginInterval("Stats transition", id: signpostID)
        transitions[transitionID] = ActiveTransition(
            signpostID: signpostID,
            state: state,
            startedAt: CFAbsoluteTimeGetCurrent()
        )
        debugLog(transitionID: transitionID, phase: "selection", milliseconds: 0)
    }

    static func cancelTransition(transitionID: UUID) {
        guard let transition = transitions.removeValue(forKey: transitionID) else { return }
        // A completed interval was already ended when analytics became ready. Leaving Stats only
        // retires its retained boundary data; an interrupted interval still needs a matching end.
        if transition.analyticsCompletionMilliseconds == nil {
            signposter.endInterval("Stats transition", transition.state)
            debugLog(
                transitionID: transitionID,
                phase: "cancelled",
                milliseconds: (CFAbsoluteTimeGetCurrent() - transition.startedAt) * 1_000
            )
        }
    }

    static func firstMaterialFrame(transitionID: UUID) -> Double? {
        guard var transition = transitions[transitionID], transition.firstFrameAt == nil else {
            return nil
        }
        let now = CFAbsoluteTimeGetCurrent()
        let duration = (now - transition.startedAt) * 1_000
        transition.firstFrameAt = now
        transitions[transitionID] = transition
        signposter.emitEvent("Stats first material frame", id: transition.signpostID)
        debugLog(
            transitionID: transitionID,
            phase: "tap_to_first_material_frame",
            milliseconds: duration
        )
        return duration
    }

    static func interactiveFrame(transitionID: UUID) -> Double? {
        guard let transition = transitions[transitionID] else { return nil }
        let now = CFAbsoluteTimeGetCurrent()
        let duration = (now - (transition.firstFrameAt ?? transition.startedAt)) * 1_000
        signposter.emitEvent("Stats interactive frame", id: transition.signpostID)
        debugLog(
            transitionID: transitionID,
            phase: "first_frame_to_interactive",
            milliseconds: duration
        )
        return duration
    }

    static func coreAnalyticsPublished(
        transitionID: UUID,
        snapshot: StatsSnapshot?
    ) -> Double? {
        guard var transition = transitions[transitionID] else { return nil }
        transition.coreReady = true
        transitions[transitionID] = transition
        signposter.emitEvent("Stats core analytics published", id: transition.signpostID)
        if let snapshot {
            debugLog(
                transitionID: transitionID,
                phase: snapshot.wasCacheHit ? "core_cache_hit" : "core_calculated",
                milliseconds: snapshot.sourceCaptureMilliseconds + snapshot.analysisMilliseconds
            )
        }
        return finishIfReady(transitionID: transitionID)
    }

    static func brandAnalyticsPublished(transitionID: UUID) -> Double? {
        guard var transition = transitions[transitionID] else { return nil }
        transition.brandReady = true
        transitions[transitionID] = transition
        signposter.emitEvent("Stats scoped analytics published", id: transition.signpostID)
        return finishIfReady(transitionID: transitionID)
    }

    static func beginSourceCapture() -> StatsPerformanceInterval {
        StatsPerformanceInterval(
            state: signposter.beginInterval("Stats source capture"),
            startedAt: CFAbsoluteTimeGetCurrent()
        )
    }

    static func endSourceCapture(_ interval: StatsPerformanceInterval) {
        signposter.endInterval("Stats source capture", interval.state)
        debugWorkLog(phase: "source_capture", interval: interval)
    }

    static func beginObservationInstallation() -> StatsPerformanceInterval {
        StatsPerformanceInterval(
            state: signposter.beginInterval("Stats observer installation"),
            startedAt: CFAbsoluteTimeGetCurrent()
        )
    }

    static func endObservationInstallation(_ interval: StatsPerformanceInterval) {
        signposter.endInterval("Stats observer installation", interval.state)
        debugWorkLog(phase: "observer_installation", interval: interval)
    }

    static func beginAnalysis() -> StatsPerformanceInterval {
        StatsPerformanceInterval(
            state: signposter.beginInterval("Stats pure analysis"),
            startedAt: CFAbsoluteTimeGetCurrent()
        )
    }

    static func endAnalysis(_ interval: StatsPerformanceInterval) {
        signposter.endInterval("Stats pure analysis", interval.state)
        debugWorkLog(phase: "pure_analysis", interval: interval)
    }

    static func beginBrandStatistics() -> StatsPerformanceInterval {
        StatsPerformanceInterval(
            state: signposter.beginInterval("Stats scoped overview"),
            startedAt: CFAbsoluteTimeGetCurrent()
        )
    }

    static func endBrandStatistics(_ interval: StatsPerformanceInterval) {
        signposter.endInterval("Stats scoped overview", interval.state)
        debugWorkLog(phase: "scoped_overview", interval: interval)
    }

    private static func finishIfReady(transitionID: UUID) -> Double? {
        guard var transition = transitions[transitionID] else { return nil }
        if let completed = transition.analyticsCompletionMilliseconds {
            return completed
        }
        guard
              transition.coreReady,
              transition.brandReady else { return nil }
        let duration = (CFAbsoluteTimeGetCurrent() - transition.startedAt) * 1_000
        signposter.endInterval("Stats transition", transition.state)
        debugLog(
            transitionID: transitionID,
            phase: "analytics_completion",
            milliseconds: duration
        )
        // Keep the finished transition until RootView reports that Stats was left. Display-link
        // callbacks can arrive after analytics on a fast cache hit and still need the start time.
        transition.analyticsCompletionMilliseconds = duration
        transitions[transitionID] = transition
        return duration
    }

    private static func debugLog(
        transitionID: UUID,
        phase: String,
        milliseconds: Double
    ) {
        #if DEBUG
        print(
            "SIPPED_STATS_TIMING transition=\(transitionID.uuidString) phase=\(phase) "
                + "duration_ms=\(String(format: "%.3f", milliseconds))"
        )
        #endif
    }

    private static func debugWorkLog(
        phase: String,
        interval: StatsPerformanceInterval
    ) {
        #if DEBUG
        let milliseconds = (CFAbsoluteTimeGetCurrent() - interval.startedAt) * 1_000
        print(
            "SIPPED_STATS_WORK phase=\(phase) "
                + "duration_ms=\(String(format: "%.3f", milliseconds))"
        )
        #endif
    }
}
