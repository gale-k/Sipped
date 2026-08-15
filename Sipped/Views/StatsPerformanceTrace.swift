import Combine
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
struct SippedRenderedFrameProbe: View {
    let onFrame: @MainActor @Sendable () -> Void

    var body: some View {
        // Forward through an explicitly sendable closure so Swift preserves the callback's
        // main-actor contract when crossing the platform-representable boundary.
        StatsPlatformFrameProbe { @MainActor @Sendable in
            onFrame()
        }
    }
}

// Stats analysis and transition telemetry have deliberately separate observation boundaries. The
// large Stats hierarchy writes readiness through this reference without observing its publications;
// only the tiny transition overlay below redraws when a boundary changes.
@MainActor
final class StatsPresentationReadiness: ObservableObject {
    @Published private(set) var hasInteractiveContent = false
    @Published private(set) var isCoreAnalyticsReady = false
    @Published private(set) var isBrandAnalyticsReady = false

    private var hasPresentedMaterialFrame = false
    private var materialFrameContinuations: [CheckedContinuation<Void, Never>] = []

    func markMaterialFramePresented() {
        guard !hasPresentedMaterialFrame else { return }
        hasPresentedMaterialFrame = true
        let continuations = materialFrameContinuations
        materialFrameContinuations.removeAll(keepingCapacity: false)
        // Resume every cold request that was deliberately held behind the first committed frame.
        continuations.forEach { $0.resume() }
    }

    func waitForMaterialFrame() async {
        guard !hasPresentedMaterialFrame else { return }
        await withCheckedContinuation { continuation in
            materialFrameContinuations.append(continuation)
        }
    }

    func markInteractiveContentReady() {
        // The retained hierarchy remains interactive while a replacement request calculates, so
        // this boundary is monotonic for the lifetime of the lazily mounted Stats presentation.
        guard !hasInteractiveContent else { return }
        hasInteractiveContent = true
    }

    func markAnalyticsPending() {
        // A real analytical request invalidates both outputs. Unchanged tab re-entry never calls
        // this method and therefore reports the already-validated warm result without republishing.
        if isCoreAnalyticsReady { isCoreAnalyticsReady = false }
        if isBrandAnalyticsReady { isBrandAnalyticsReady = false }
    }

    func markCoreAnalyticsReady() {
        guard !isCoreAnalyticsReady else { return }
        isCoreAnalyticsReady = true
    }

    func markBrandAnalyticsPending() {
        guard isBrandAnalyticsReady else { return }
        isBrandAnalyticsReady = false
    }

    func markBrandAnalyticsReady() {
        guard !isBrandAnalyticsReady else { return }
        isBrandAnalyticsReady = true
    }
}

// This overlay is the only view that observes selection-owned performance state. Keeping frame
// probes and test markers outside StatsView prevents their UUID/millisecond writes from invalidating
// the retained SwiftData query, NavigationStack, LazyVStack, and chart graph.
struct StatsTransitionPerformanceOverlay: View {
    @ObservedObject var readiness: StatsPresentationReadiness
    // The overlay reads the shared snapshot only when readiness changes. It intentionally does not
    // observe the analytics store, keeping this small telemetry layer out of calculation updates.
    let derivedStats: StatsDerivedResults
    let transitionID: UUID
    let isActive: Bool

    @State private var firstFrameTransitionID: UUID?
    @State private var interactiveFrameTransitionID: UUID?
    @State private var reportedCoreTransitionID: UUID?
    @State private var reportedBrandTransitionID: UUID?
    @State private var analyticsTransitionID: UUID?
    @State private var firstFrameMilliseconds: Double?
    @State private var interactiveFrameMilliseconds: Double?
    @State private var analyticsMilliseconds: Double?

    var body: some View {
        Group {
            if isActive {
                ZStack {
                    firstMaterialFrameProbe
                    interactiveFrameProbe
                    firstMaterialMarker
                    interactiveMarker
                    analyticsMarker
                }
                // A full-screen transparent accessibility element made underlying chart buttons
                // appear non-hittable to XCUI. One test-only point transports every marker without
                // participating in the Stats layout or occluding real controls.
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
            }
        }
        .task(id: transitionTaskIdentity) {
            guard isActive else { return }
            // An already-warm result must be attributed to this selection's trace interval. These
            // calls update only this overlay because StatsView does not observe readiness.
            reportCoreReadinessIfNeeded()
            reportBrandReadinessIfNeeded()
        }
        .onChange(of: readiness.isCoreAnalyticsReady) { _, _ in
            reportCoreReadinessIfNeeded()
        }
        .onChange(of: readiness.isBrandAnalyticsReady) { _, _ in
            reportBrandReadinessIfNeeded()
        }
    }

    private var firstMaterialFrameProbe: some View {
        SippedRenderedFrameProbe {
            guard firstFrameTransitionID != transitionID else { return }
            // Store the duration before exposing the marker so XCUI cannot observe a committed
            // frame with a stale or pending value between two state publications.
            firstFrameMilliseconds = StatsPerformanceTrace.firstMaterialFrame(
                transitionID: transitionID
            )
            firstFrameTransitionID = transitionID
            if readiness.hasInteractiveContent {
                // Retained filters were already interactive before this tab selection. Recording
                // both boundaries on the same committed frame avoids inventing another two-frame
                // probe delay that belongs to telemetry rather than the product transition.
                recordInteractiveFrameIfNeeded()
            }
            readiness.markMaterialFramePresented()
        }
        // A retained overlay occupies the same structural position on every entry. Explicit
        // identity creates a fresh one-shot display-link coordinator for each transition.
        .id("stats-first-\(transitionID.uuidString)")
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var interactiveFrameProbe: some View {
        if readiness.hasInteractiveContent {
            SippedRenderedFrameProbe {
                recordInteractiveFrameIfNeeded()
            }
            .id("stats-interactive-\(transitionID.uuidString)")
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var firstMaterialMarker: some View {
        #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
        if exposesPerformanceMarkers {
            // Verbatim text preserves stable test transport without creating localisation keys.
            Text(verbatim: firstFrameTransitionID == transitionID ? "Stats frame" : "Stats mounting")
                .font(.system(size: 1))
                .frame(width: 1, height: 1)
                .opacity(0.01)
                .accessibilityIdentifier(firstMaterialAccessibilityIdentifier)
                .accessibilityValue(firstMaterialAccessibilityValue)
        }
        #endif
    }

    @ViewBuilder
    private var interactiveMarker: some View {
        #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
        if exposesPerformanceMarkers,
           interactiveFrameTransitionID == transitionID,
           interactiveFrameMilliseconds != nil {
            Text(verbatim: "Stats interactive")
                .font(.system(size: 1))
                .frame(width: 1, height: 1)
                .opacity(0.01)
                .accessibilityIdentifier("stats.interactive-frame")
                .accessibilityValue(performanceAccessibilityValue(interactiveFrameMilliseconds))
        }
        #endif
    }

    @ViewBuilder
    private var analyticsMarker: some View {
        #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
        if exposesPerformanceMarkers,
           analyticsTransitionID == transitionID,
           analyticsMilliseconds != nil {
            // The one-pixel marker is test transport only and never changes product layout.
            Text(verbatim: "Stats analytics ready")
                .font(.system(size: 1))
                .frame(width: 1, height: 1)
                .opacity(0.01)
                .accessibilityIdentifier("stats.analytics-ready")
                .accessibilityValue(performanceAccessibilityValue(analyticsMilliseconds))
        }
        #endif
    }

    private var transitionTaskIdentity: String {
        "\(transitionID.uuidString)-\(isActive)"
    }

    private var firstMaterialAccessibilityIdentifier: String {
        guard exposesPerformanceMarkers else { return "" }
        return firstFrameTransitionID == transitionID
            ? "stats.first-material-frame"
            : "stats.mounting"
    }

    private var firstMaterialAccessibilityValue: String {
        guard exposesPerformanceMarkers, firstFrameTransitionID == transitionID else { return "" }
        return performanceAccessibilityValue(firstFrameMilliseconds)
    }

    private var exposesPerformanceMarkers: Bool {
        // Raw timings belong only to an explicit validation build, never normal VoiceOver users.
        #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
        return SippedUITestConfiguration.isActive
        #else
        return false
        #endif
    }

    private func performanceAccessibilityValue(_ milliseconds: Double?) -> String {
        milliseconds.map { String(format: "%.3f", $0) } ?? "pending"
    }

    private func recordInteractiveFrameIfNeeded() {
        guard interactiveFrameTransitionID != transitionID else { return }
        interactiveFrameMilliseconds = StatsPerformanceTrace.interactiveFrame(
            transitionID: transitionID
        )
        interactiveFrameTransitionID = transitionID
    }

    private func reportCoreReadinessIfNeeded() {
        guard isActive,
              readiness.isCoreAnalyticsReady,
              reportedCoreTransitionID != transitionID else { return }
        reportedCoreTransitionID = transitionID
        recordAnalyticsCompletion(StatsPerformanceTrace.coreAnalyticsPublished(
            transitionID: transitionID,
            snapshot: derivedStats.snapshot
        ))
    }

    private func reportBrandReadinessIfNeeded() {
        guard isActive,
              readiness.isBrandAnalyticsReady,
              reportedBrandTransitionID != transitionID else { return }
        reportedBrandTransitionID = transitionID
        recordAnalyticsCompletion(StatsPerformanceTrace.brandAnalyticsPublished(
            transitionID: transitionID
        ))
    }

    private func recordAnalyticsCompletion(_ milliseconds: Double?) {
        guard let milliseconds else { return }
        analyticsMilliseconds = milliseconds
        analyticsTransitionID = transitionID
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
        // The permanent harness shares this exact two-display-link boundary rather than adding a
        // second Stats-specific approximation or exposing XCTest polling latency as app time.
        SippedTransitionPerformance.markFirstMaterialFrame(.rootToStats)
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
        SippedTransitionPerformance.markInteractiveReady(.rootToStats)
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
        // Core and scoped analytics are the semantic async completion for this tab. They may
        // legitimately publish before its first material frame and remain independently timed.
        SippedTransitionPerformance.markAsyncContentComplete(.rootToStats)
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
