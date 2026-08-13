import Foundation
import OSLog
import SwiftUI

// These stable route names are shared by signposts and the DEBUG accessibility transport used by
// the reproducible issue #195 UI benchmark.
nonisolated enum SettingsTaxonomyPerformanceDestination: String, Hashable, Sendable {
    case tags = "tags"
    case missingData = "missing-data"
    case missingImage = "missing-image"
}

// SettingsView retains only this value token while navigation owns the destination hierarchy. No
// SwiftData model enters the trace or outlives the active Settings presentation.
nonisolated struct SettingsTaxonomyPerformanceTransition: Hashable, Sendable {
    let id: UUID
    let destination: SettingsTaxonomyPerformanceDestination
}

// Production signposts expose the tap, first committed frame and interactive indexed frame to
// Instruments. Exact DEBUG values are also carried through one-point accessibility markers so UI
// automation can calculate p50/p95 without including its own polling latency.
@MainActor
enum SettingsTaxonomyPerformanceTrace {
    private struct ActiveTransition {
        let destination: SettingsTaxonomyPerformanceDestination
        let signpostID: OSSignpostID
        let state: OSSignpostIntervalState
        let startedAt: CFAbsoluteTime
        var firstFrameAt: CFAbsoluteTime?
    }

    private static let logger = Logger(
        subsystem: "Kai.Sipped",
        category: "SettingsTaxonomyPerformance"
    )
    private static let signposter = OSSignposter(logger: logger)
    private static var transitions: [UUID: ActiveTransition] = [:]

    static func beginTransition(
        to destination: SettingsTaxonomyPerformanceDestination
    ) -> SettingsTaxonomyPerformanceTransition {
        let transition = SettingsTaxonomyPerformanceTransition(
            id: UUID(),
            destination: destination
        )
        let signpostID = signposter.makeSignpostID()
        let state = signposter.beginInterval(
            "Settings taxonomy transition",
            id: signpostID,
            "destination=\(destination.rawValue, privacy: .public)"
        )
        transitions[transition.id] = ActiveTransition(
            destination: destination,
            signpostID: signpostID,
            state: state,
            startedAt: CFAbsoluteTimeGetCurrent()
        )
        debugLog(transition, phase: "selection", milliseconds: 0)
        return transition
    }

    static func firstMaterialFrame(
        for transition: SettingsTaxonomyPerformanceTransition
    ) -> Double? {
        guard var active = transitions[transition.id], active.firstFrameAt == nil else {
            return nil
        }
        let now = CFAbsoluteTimeGetCurrent()
        let milliseconds = (now - active.startedAt) * 1_000
        active.firstFrameAt = now
        transitions[transition.id] = active
        signposter.emitEvent("Settings destination first material frame", id: active.signpostID)
        debugLog(
            transition,
            phase: "tap_to_first_material_frame",
            milliseconds: milliseconds
        )
        return milliseconds
    }

    static func interactiveFrame(
        for transition: SettingsTaxonomyPerformanceTransition
    ) -> Double? {
        guard let active = transitions.removeValue(forKey: transition.id) else { return nil }
        let milliseconds = (
            CFAbsoluteTimeGetCurrent() - (active.firstFrameAt ?? active.startedAt)
        ) * 1_000
        signposter.emitEvent("Settings destination indexed frame", id: active.signpostID)
        signposter.endInterval("Settings taxonomy transition", active.state)
        debugLog(
            transition,
            phase: "first_frame_to_indexed_interactive",
            milliseconds: milliseconds
        )
        return milliseconds
    }

    static func cancelTransition(_ transition: SettingsTaxonomyPerformanceTransition) {
        guard let active = transitions.removeValue(forKey: transition.id) else { return }
        signposter.endInterval("Settings taxonomy transition", active.state)
        debugLog(
            transition,
            phase: "cancelled",
            milliseconds: (CFAbsoluteTimeGetCurrent() - active.startedAt) * 1_000
        )
    }

    private static func debugLog(
        _ transition: SettingsTaxonomyPerformanceTransition,
        phase: String,
        milliseconds: Double
    ) {
        #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
        logger.debug(
            "SettingsTaxonomyTransition id=\(transition.id.uuidString, privacy: .public) destination=\(transition.destination.rawValue, privacy: .public) phase=\(phase, privacy: .public) ms=\(milliseconds, format: .fixed(precision: 3), privacy: .public)"
        )
        #endif
    }
}

// Only this one-point overlay observes transition progress. The destination's real content does
// not depend on millisecond state, keeping telemetry redraws outside Tags and Missing Data rows.
struct SettingsTaxonomyTransitionPerformanceOverlay: View {
    let transition: SettingsTaxonomyPerformanceTransition?
    let destination: SettingsTaxonomyPerformanceDestination
    let isIndexReady: Bool

    @State private var firstFrameTransitionID: UUID?
    @State private var interactiveFrameTransitionID: UUID?
    @State private var firstFrameMilliseconds: Double?
    @State private var interactiveFrameMilliseconds: Double?

    var body: some View {
        Group {
            if let transition, transition.destination == destination {
                ZStack {
                    firstMaterialFrameProbe(transition)
                    indexedInteractiveFrameProbe(transition)
                    performanceMarkers(transition)
                }
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
                .onDisappear {
                    SettingsTaxonomyPerformanceTrace.cancelTransition(transition)
                }
            }
        }
    }

    private func firstMaterialFrameProbe(
        _ transition: SettingsTaxonomyPerformanceTransition
    ) -> some View {
        SippedRenderedFrameProbe {
            guard firstFrameTransitionID != transition.id else { return }
            firstFrameMilliseconds = SettingsTaxonomyPerformanceTrace.firstMaterialFrame(
                for: transition
            )
            firstFrameTransitionID = transition.id
            if isIndexReady {
                // A warm index is already actionable on the first destination frame, so reporting
                // another artificial display-link turn would measure telemetry rather than UI work.
                recordInteractiveFrameIfNeeded(transition)
            }
        }
        .id("settings-taxonomy-first-\(transition.id.uuidString)")
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func indexedInteractiveFrameProbe(
        _ transition: SettingsTaxonomyPerformanceTransition
    ) -> some View {
        if isIndexReady,
           firstFrameTransitionID == transition.id,
           interactiveFrameTransitionID != transition.id {
            SippedRenderedFrameProbe {
                recordInteractiveFrameIfNeeded(transition)
            }
            .id("settings-taxonomy-interactive-\(transition.id.uuidString)")
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func performanceMarkers(
        _ transition: SettingsTaxonomyPerformanceTransition
    ) -> some View {
        #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
        if exposesPerformanceMarkers,
           firstFrameTransitionID == transition.id,
           firstFrameMilliseconds != nil {
            performanceMarker(
                label: "Settings first frame",
                identifier: "settings.transition.\(destination.rawValue).first-material-frame",
                milliseconds: firstFrameMilliseconds
            )
        }
        if exposesPerformanceMarkers,
           interactiveFrameTransitionID == transition.id,
           interactiveFrameMilliseconds != nil {
            performanceMarker(
                label: "Settings indexed frame",
                identifier: "settings.transition.\(destination.rawValue).interactive-frame",
                milliseconds: interactiveFrameMilliseconds
            )
        }
        #endif
    }

    private func performanceMarker(
        label: String,
        identifier: String,
        milliseconds: Double?
    ) -> some View {
        Text(label)
            .font(.system(size: 1))
            .frame(width: 1, height: 1)
            .opacity(0.01)
            .accessibilityIdentifier(identifier)
            .accessibilityValue(milliseconds.map { String(format: "%.3f", $0) } ?? "pending")
    }

    private var exposesPerformanceMarkers: Bool {
        #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
        return SippedUITestConfiguration.isActive
        #else
        return false
        #endif
    }

    private func recordInteractiveFrameIfNeeded(
        _ transition: SettingsTaxonomyPerformanceTransition
    ) {
        guard interactiveFrameTransitionID != transition.id else { return }
        interactiveFrameMilliseconds = SettingsTaxonomyPerformanceTrace.interactiveFrame(
            for: transition
        )
        interactiveFrameTransitionID = transition.id
    }
}
