import Foundation
import OSLog
import SwiftUI

// Destination identity stays separate from individual export kinds: every Silly Stats export is
// attributed to the same pushed page, while Year Review has its own navigation interval.
nonisolated enum ShareDestinationKind: String, Hashable, Sendable {
    case yearReview = "year-review"
    case sillyStats = "silly-stats"
}

// The render kind is also the cache slot used later by deferred exports. Keeping explicit cases
// prevents a scorecard render from cancelling or overwriting a valid awards image.
nonisolated enum ShareImageRenderKind: String, Hashable, Sendable {
    case yearReview = "year-review"
    case sillyAwards = "silly-awards"
    case ratingVsSillyAverage = "rating-vs-silly-average"
    case sillyScorecard = "silly-scorecard"

    var destination: ShareDestinationKind {
        switch self {
        case .yearReview: .yearReview
        case .sillyAwards, .ratingVsSillyAverage, .sillyScorecard: .sillyStats
        }
    }
}

struct ShareImageRenderPerformanceInterval {
    let state: OSSignpostIntervalState
    let startedAt: CFAbsoluteTime
    let kind: ShareImageRenderKind
}

struct ShareImageRasterPerformanceInterval {
    let state: OSSignpostIntervalState
    let startedAt: CFAbsoluteTime
    let kind: ShareImageRenderKind
}

struct ShareDestinationFirstFrameSample {
    let milliseconds: Double
    let preFrameRenderCount: Int
}

// One isolated trace store measures destination presentation and share rendering without making
// the page hierarchy observe telemetry. Accessibility markers are exposed only to debug UI tests.
@MainActor
enum ShareImagePerformanceTrace {
    private struct ActiveDestination {
        let kind: ShareDestinationKind
        let state: OSSignpostIntervalState
        let startedAt: CFAbsoluteTime
        var preFrameRenderCount = 0
        var didEnd = false
    }

    private static let logger = Logger(
        subsystem: "Kai.Sipped",
        category: "ShareImagePerformance"
    )
    private static let signposter = OSSignposter(logger: logger)
    private static var destinations: [UUID: ActiveDestination] = [:]
    private static var pendingDestinationIDs: [ShareDestinationKind: UUID] = [:]

    @discardableResult
    static func beginDestination(_ kind: ShareDestinationKind) -> UUID {
        if let previousID = pendingDestinationIDs[kind] {
            cancelDestination(previousID)
        }
        let id = UUID()
        let state = signposter.beginInterval("Share destination transition")
        destinations[id] = ActiveDestination(
            kind: kind,
            state: state,
            startedAt: CFAbsoluteTimeGetCurrent()
        )
        pendingDestinationIDs[kind] = id
        debugLog("destination_start", details: "destination=\(kind.rawValue)")
        return id
    }

    static func destinationID(for kind: ShareDestinationKind) -> UUID? {
        pendingDestinationIDs[kind]
    }

    static func firstMaterialFrame(_ id: UUID) -> ShareDestinationFirstFrameSample? {
        guard var destination = destinations[id], !destination.didEnd else { return nil }
        destination.didEnd = true
        destinations[id] = destination
        signposter.emitEvent("Share destination first material frame")
        signposter.endInterval("Share destination transition", destination.state)
        let milliseconds = (CFAbsoluteTimeGetCurrent() - destination.startedAt) * 1_000
        debugLog(
            "first_material_frame",
            details: "destination=\(destination.kind.rawValue) duration_ms=\(formatted(milliseconds)) "
                + "pre_frame_renders=\(destination.preFrameRenderCount)"
        )
        return ShareDestinationFirstFrameSample(
            milliseconds: milliseconds,
            preFrameRenderCount: destination.preFrameRenderCount
        )
    }

    static func beginRender(
        _ kind: ShareImageRenderKind,
        cacheHit: Bool
    ) -> ShareImageRenderPerformanceInterval {
        if !cacheHit,
           let destinationID = pendingDestinationIDs[kind.destination],
           var destination = destinations[destinationID],
           !destination.didEnd {
            // A non-zero value is the exact regression signal for issue #191: high-resolution
            // artwork began before the pushed page committed its first material frame.
            destination.preFrameRenderCount += 1
            destinations[destinationID] = destination
        }
        let interval = ShareImageRenderPerformanceInterval(
            state: signposter.beginInterval("Share image render"),
            startedAt: CFAbsoluteTimeGetCurrent(),
            kind: kind
        )
        debugLog(
            "render_start",
            details: "kind=\(kind.rawValue) cache_hit=\(cacheHit)"
        )
        return interval
    }

    static func beginRaster(
        _ kind: ShareImageRenderKind
    ) -> ShareImageRasterPerformanceInterval {
        ShareImageRasterPerformanceInterval(
            state: signposter.beginInterval("Share image rasterisation"),
            startedAt: CFAbsoluteTimeGetCurrent(),
            kind: kind
        )
    }

    static func endRaster(
        _ interval: ShareImageRasterPerformanceInterval,
        succeeded: Bool
    ) {
        signposter.endInterval("Share image rasterisation", interval.state)
        let milliseconds = (CFAbsoluteTimeGetCurrent() - interval.startedAt) * 1_000
        debugLog(
            "raster_end",
            details: "kind=\(interval.kind.rawValue) duration_ms=\(formatted(milliseconds)) "
                + "succeeded=\(succeeded)"
        )
    }

    static func endRender(
        _ interval: ShareImageRenderPerformanceInterval,
        cacheHit: Bool,
        byteCount: Int?
    ) {
        signposter.endInterval("Share image render", interval.state)
        let milliseconds = (CFAbsoluteTimeGetCurrent() - interval.startedAt) * 1_000
        debugLog(
            "render_end",
            details: "kind=\(interval.kind.rawValue) cache_hit=\(cacheHit) "
                + "duration_ms=\(formatted(milliseconds)) bytes=\(byteCount ?? 0)"
        )
    }

    static func cancelRender(_ kind: ShareImageRenderKind, reason: String) {
        signposter.emitEvent("Share image render cancelled")
        debugLog(
            "render_cancelled",
            details: "kind=\(kind.rawValue) reason=\(reason)"
        )
    }

    static func cancelDestination(_ id: UUID) {
        guard let destination = destinations.removeValue(forKey: id) else { return }
        if !destination.didEnd {
            signposter.endInterval("Share destination transition", destination.state)
        }
        if pendingDestinationIDs[destination.kind] == id {
            pendingDestinationIDs[destination.kind] = nil
        }
    }

    private static func debugLog(_ phase: String, details: String) {
        #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
        print("SIPPED_SHARE_PERFORMANCE phase=\(phase) \(details)")
        #endif
    }

    private static func formatted(_ milliseconds: Double) -> String {
        String(format: "%.3f", milliseconds)
    }
}

// A display-link-backed probe distinguishes a committed frame from SwiftUI's earlier onAppear.
// Its one-point markers never participate in layout or accept input.
struct ShareDestinationPerformanceOverlay: View {
    let kind: ShareDestinationKind
    let transitionID: UUID?

    @State private var sample: ShareDestinationFirstFrameSample?
    @State private var didReportFrame = false

    var body: some View {
        ZStack {
            SippedRenderedFrameProbe {
                guard !didReportFrame else { return }
                if let transitionID {
                    sample = ShareImagePerformanceTrace.firstMaterialFrame(transitionID)
                }
                didReportFrame = true
            }
            .id("share-destination-\(kind.rawValue)-\(transitionID?.uuidString ?? "unmeasured")")
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)

            #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
            if exposesPerformanceMarkers, didReportFrame {
                marker(
                    title: "Share destination frame",
                    identifier: "share-destination.\(kind.rawValue).first-frame",
                    value: sample.map { String(format: "%.3f", $0.milliseconds) } ?? "pending"
                )
                marker(
                    title: "Pre-frame share renders",
                    identifier: "share-destination.\(kind.rawValue).pre-frame-renders",
                    value: sample.map { String($0.preFrameRenderCount) } ?? "pending"
                )
            }
            #endif
        }
        .frame(width: 1, height: 1)
        .allowsHitTesting(false)
        .onDisappear {
            if let transitionID {
                ShareImagePerformanceTrace.cancelDestination(transitionID)
            }
        }
    }

    private func marker(title: String, identifier: String, value: String) -> some View {
        Text(title)
            .font(.system(size: 1))
            .frame(width: 1, height: 1)
            .opacity(0.01)
            .accessibilityIdentifier(identifier)
            .accessibilityValue(value)
    }

    private var exposesPerformanceMarkers: Bool {
        #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
        transitionID != nil && SippedUITestConfiguration.isActive
        #else
        false
        #endif
    }
}

// The wrapper starts a fresh interval before evaluating its destination closure. It reuses the
// tap-started interval when the navigation control delivered its gesture, while the fallback keeps
// programmatic navigation and repeated UI-test pushes measurable without changing route semantics.
struct TracedShareDestination<Content: View>: View {
    let kind: ShareDestinationKind
    private let content: () -> Content

    @State private var transitionID: UUID

    init(
        kind: ShareDestinationKind,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.kind = kind
        self.content = content
        let transitionID = ShareImagePerformanceTrace.destinationID(for: kind)
            ?? ShareImagePerformanceTrace.beginDestination(kind)
        _transitionID = State(initialValue: transitionID)
    }

    var body: some View {
        content()
            .overlay(alignment: .topLeading) {
                ShareDestinationPerformanceOverlay(
                    kind: kind,
                    transitionID: transitionID
                )
            }
    }
}
