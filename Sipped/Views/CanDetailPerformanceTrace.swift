import Foundation
import Observation
import OSLog
import SwiftData
import SwiftUI

// A value-only route key lets asynchronous detail work prove that its result still belongs to the
// visible SwiftData record without sending a model object across an executor boundary.
nonisolated struct CanDetailRouteIdentity: Hashable, Sendable {
    let rawValue: String
}

extension Can {
    // Persistent identity distinguishes duplicate backup IDs and duplicate sync IDs, both of which
    // are legal recovery states elsewhere in the app's import contracts.
    var detailRouteIdentity: CanDetailRouteIdentity {
        CanDetailRouteIdentity(rawValue: String(describing: persistentModelID))
    }
}

// The cache request contains only cheap revision metadata. SwiftUI can therefore cancel obsolete
// work without hashing names, prices, or every tag relationship while it builds the first frame.
nonisolated struct CanDetailRefreshRequest: Hashable, Sendable {
    struct RecordRevision: Hashable, Sendable {
        let routeIdentity: CanDetailRouteIdentity
        let revision: Int64
    }

    let routeIdentity: CanDetailRouteIdentity
    let selectedRevision: Int64
    let localInvalidationRevision: Int
    let navigationRecords: [RecordRevision]
    let collectionRecords: [RecordRevision]
    let isFirstFramePresented: Bool
}

// Decorative state is tied to the route and committed-frame gate. Changing Reduce Motion creates
// a new task identity, which cancels any obsolete animated path before it can affect another can.
nonisolated struct CanDetailDecorationRequest: Hashable, Sendable {
    let routeIdentity: CanDetailRouteIdentity
    let isFirstFramePresented: Bool
    let reducesMotion: Bool
}

// The view switches on this value directly, making the accessibility contract testable without
// depending on wall-clock animation completion in XCTest or reintroducing a scheduling delay.
nonisolated enum CanDetailDecorationPolicy {
    enum Mode: Equatable, Sendable {
        case immediate
        case spring
    }

    static func mode(reducesMotion: Bool) -> Mode {
        reducesMotion ? .immediate : .spring
    }
}

// Deferred work has one scheduling gate: a material frame for the current route. The injected
// scheduler makes every admission deterministic in tests while the live scheduler performs no
// sleep, deadline, or fallback wait after that frame has been observed.
nonisolated struct CanDetailReadinessScheduler: Sendable {
    enum Work: Hashable, Sendable {
        case secondaryContent
        case catalogue
        case adjacentPhotoPrefetch
        case decoration
    }

    typealias Sleeper = @Sendable (Duration) async throws -> Void

    private let fixedDelay: Duration?
    private let sleeper: Sleeper
    private let schedule: @Sendable (Work) async -> Void

    init(
        fixedDelay: Duration? = nil,
        sleeper: @escaping Sleeper = { try await Task.sleep(for: $0) },
        schedule: @escaping @Sendable (Work) async -> Void
    ) {
        self.fixedDelay = fixedDelay
        self.sleeper = sleeper
        self.schedule = schedule
    }

    static let live = makeLive()

    // Tests substitute the sleeper at this production factory. If a fixed fallback is configured,
    // the fake records it deterministically instead of making XCTest depend on wall-clock limits.
    static func makeLive(
        sleeper: @escaping Sleeper = { try await Task.sleep(for: $0) },
        schedule: @escaping @Sendable (Work) async -> Void = { _ in }
    ) -> CanDetailReadinessScheduler {
        CanDetailReadinessScheduler(
            fixedDelay: nil,
            sleeper: sleeper,
            schedule: schedule
        )
    }

    func admit(_ work: Work, isFirstFramePresented: Bool) async -> Bool {
        guard isFirstFramePresented, !Task.isCancelled else { return false }
        if let fixedDelay {
            do {
                try await sleeper(fixedDelay)
            } catch {
                return false
            }
        }
        await schedule(work)
        return !Task.isCancelled
    }
}

// Prefetch identity deliberately excludes external photo bytes. Those bytes are read only after a
// material detail frame has committed and the exact route is still active.
nonisolated struct CanDetailPrefetchRequest: Hashable, Sendable {
    struct PhotoRevision: Hashable, Sendable {
        let routeIdentity: CanDetailRouteIdentity
        let revision: UUID
    }

    let routeIdentity: CanDetailRouteIdentity
    let headerLayoutRawValue: String
    let adjacentPhotos: [PhotoRevision]
    let isFirstFramePresented: Bool
}

// Catalogue work has its own typed identity because two saved cans can legitimately point at the
// same catalogue entry while still being separate navigation routes.
nonisolated struct CanDetailCatalogueRequest: Hashable, Sendable {
    let routeIdentity: CanDetailRouteIdentity
    let drinkKey: DrinkKey?
    let isFirstFramePresented: Bool
}

// The catalogue payload is retained only with the route and key that requested it. Computed reads
// fail closed on either mismatch, preventing a previous can's facts from appearing for one frame.
struct CanDetailCatalogueState {
    private(set) var routeIdentity: CanDetailRouteIdentity?
    private(set) var drinkKey: DrinkKey?
    private(set) var definition: DrinkDefinition?
    private(set) var hasFinished = false

    mutating func begin(routeIdentity: CanDetailRouteIdentity, drinkKey: DrinkKey?) {
        self.routeIdentity = routeIdentity
        self.drinkKey = drinkKey
        definition = nil
        hasFinished = drinkKey == nil
    }

    @discardableResult
    mutating func publish(
        _ definition: DrinkDefinition?,
        routeIdentity: CanDetailRouteIdentity,
        drinkKey: DrinkKey
    ) -> Bool {
        // A cancelled repository request may still return a value. Exact identity is the final
        // publication guard even when the underlying loader cannot stop immediately.
        guard self.routeIdentity == routeIdentity, self.drinkKey == drinkKey else { return false }
        self.definition = definition
        hasFinished = true
        return true
    }

    func definition(
        for routeIdentity: CanDetailRouteIdentity,
        drinkKey: DrinkKey?
    ) -> DrinkDefinition? {
        guard self.routeIdentity == routeIdentity, self.drinkKey == drinkKey else { return nil }
        return definition
    }

    func hasFinished(
        for routeIdentity: CanDetailRouteIdentity,
        drinkKey: DrinkKey?
    ) -> Bool {
        self.routeIdentity == routeIdentity && self.drinkKey == drinkKey && hasFinished
    }
}

// Observation limits readiness invalidations to the one-point overlay that reads these values.
// CanDetailView writes the phases without making its full scroll hierarchy a telemetry subscriber.
@MainActor
@Observable
final class CanDetailPresentationReadiness {
    private(set) var routeIdentity: CanDetailRouteIdentity?
    private(set) var firstFrameMilliseconds: Double?
    private(set) var secondaryContentMilliseconds: Double?
    private(set) var thumbnailMilliseconds: Double?
    private(set) var decorativeMilliseconds: Double?
    private(set) var viewerImageMilliseconds: Double?
    private(set) var thumbnailPhase: DrinkDetailPhotoPhase = .idle

    private let now: () -> TimeInterval
    private let recordsPerformanceTrace: Bool
    private var routeStartedAt: TimeInterval?
    private var expectedThumbnailKey: String?
    private var viewerStartedAt: TimeInterval?
    private var expectedViewerKey: String?
    private var viewerTrace: CanDetailPerformanceInterval?
    private var traceID: UUID?
    private var hasFinishedTrace = false

    init(
        now: @escaping () -> TimeInterval = { CFAbsoluteTimeGetCurrent() },
        recordsPerformanceTrace: Bool = true
    ) {
        self.now = now
        self.recordsPerformanceTrace = recordsPerformanceTrace
    }

    func beginRoute(
        _ routeIdentity: CanDetailRouteIdentity,
        expectedThumbnailKey: String?
    ) {
        guard self.routeIdentity != routeIdentity else {
            // A photo edit can change the expected key without creating a new navigation route.
            // Reset only artwork readiness; core, summary, and decoration remain valid.
            if self.expectedThumbnailKey != expectedThumbnailKey {
                thumbnailMilliseconds = expectedThumbnailKey == nil ? elapsedMilliseconds() : nil
                thumbnailPhase = expectedThumbnailKey == nil ? .noPhoto : .idle
                if expectedThumbnailKey == nil {
                    recordPhase(.thumbnailNoPhoto, milliseconds: thumbnailMilliseconds)
                }
            }
            self.expectedThumbnailKey = expectedThumbnailKey
            return
        }

        cancelCurrentRoute()
        self.routeIdentity = routeIdentity
        self.expectedThumbnailKey = expectedThumbnailKey
        routeStartedAt = now()
        firstFrameMilliseconds = nil
        secondaryContentMilliseconds = nil
        thumbnailMilliseconds = nil
        decorativeMilliseconds = nil
        viewerImageMilliseconds = nil
        viewerStartedAt = nil
        expectedViewerKey = nil
        thumbnailPhase = expectedThumbnailKey == nil ? .noPhoto : .idle
        hasFinishedTrace = false
        traceID = recordsPerformanceTrace
            ? CanDetailPerformanceTrace.beginTransition(routeIdentity: routeIdentity)
            : nil

        // A no-photo route has a complete artwork decision synchronously; no loader task needs to
        // invent a loading interval before reporting this terminal state.
        if expectedThumbnailKey == nil {
            thumbnailMilliseconds = elapsedMilliseconds()
            recordPhase(.thumbnailNoPhoto, milliseconds: thumbnailMilliseconds)
        }
    }

    func markCoreMetadataVisible(for routeIdentity: CanDetailRouteIdentity) {
        guard self.routeIdentity == routeIdentity, firstFrameMilliseconds == nil else { return }
        firstFrameMilliseconds = elapsedMilliseconds()
        recordPhase(.coreMetadataVisible, milliseconds: firstFrameMilliseconds)
        // Unlike the legacy route-local clock, the shared run started at the source card action.
        // Core metadata is both the first committed material frame and first interactive content.
        SippedTransitionPerformance.markFirstMaterialFrame(.detailPush)
        SippedTransitionPerformance.markInteractiveReady(.detailPush)
        finishTraceIfReady()
    }

    func markSecondaryContentReady(for routeIdentity: CanDetailRouteIdentity) {
        guard self.routeIdentity == routeIdentity, secondaryContentMilliseconds == nil else { return }
        secondaryContentMilliseconds = elapsedMilliseconds()
        recordPhase(.secondaryContentReady, milliseconds: secondaryContentMilliseconds)
        reportSharedDetailAsyncCompletionIfReady()
        finishTraceIfReady()
    }

    func markThumbnailPhase(
        _ phase: DrinkDetailPhotoPhase,
        for routeIdentity: CanDetailRouteIdentity
    ) {
        guard self.routeIdentity == routeIdentity, phase.belongs(to: expectedThumbnailKey) else { return }
        thumbnailPhase = phase

        guard phase.isTerminal, thumbnailMilliseconds == nil else { return }
        thumbnailMilliseconds = elapsedMilliseconds()
        recordPhase(phase.performancePhase, milliseconds: thumbnailMilliseconds)
        reportSharedDetailAsyncCompletionIfReady()
        finishTraceIfReady()
    }

    func markDecorativeContentComplete(for routeIdentity: CanDetailRouteIdentity) {
        guard self.routeIdentity == routeIdentity, decorativeMilliseconds == nil else { return }
        decorativeMilliseconds = elapsedMilliseconds()
        recordPhase(.decorativeComplete, milliseconds: decorativeMilliseconds)
        SippedTransitionPerformance.markDecorativeAnimationComplete(.detailPush)
        finishTraceIfReady()
    }

    func beginViewerPresentation(expectedKey: String) {
        if let viewerTrace {
            CanDetailPerformanceTrace.cancelViewerImageLoad(viewerTrace)
        }
        viewerStartedAt = now()
        expectedViewerKey = expectedKey
        viewerImageMilliseconds = nil
        if recordsPerformanceTrace, let routeIdentity {
            viewerTrace = CanDetailPerformanceTrace.beginViewerImageLoad(
                routeIdentity: routeIdentity
            )
        } else {
            viewerTrace = nil
        }
    }

    func markViewerImagePhase(_ phase: DrinkDetailPhotoPhase) {
        guard phase.belongs(to: expectedViewerKey), phase.isTerminal else { return }
        let milliseconds = viewerStartedAt.map { max((now() - $0) * 1_000, 0) }
        if phase.isReady, viewerImageMilliseconds == nil {
            viewerImageMilliseconds = milliseconds
            recordPhase(.viewerImageReady, milliseconds: milliseconds)
        }
        if let viewerTrace {
            CanDetailPerformanceTrace.endViewerImageLoad(
                viewerTrace,
                outcome: phase.accessibilityLabel
            )
            self.viewerTrace = nil
        }
        // Ready and unavailable are both terminal async outcomes. The fitted preview remains
        // interactive independently, so this phase never becomes the viewer's first-frame gate.
        SippedTransitionPerformance.markAsyncContentComplete(.photoViewerPresent)
    }

    func cancelViewerPresentation(
        for routeIdentity: CanDetailRouteIdentity,
        expectedKey: String?
    ) {
        guard self.routeIdentity == routeIdentity,
              expectedViewerKey == expectedKey else { return }
        if let viewerTrace {
            CanDetailPerformanceTrace.cancelViewerImageLoad(viewerTrace)
            self.viewerTrace = nil
        }
        // Clearing identity as well as timing makes any decode completion delivered after dismissal
        // fail closed instead of turning a cancelled viewer into a successful measurement.
        viewerStartedAt = nil
        expectedViewerKey = nil
    }

    func cancelRoute(_ routeIdentity: CanDetailRouteIdentity) {
        guard self.routeIdentity == routeIdentity else { return }
        cancelCurrentRoute()
        self.routeIdentity = nil
    }

    private func elapsedMilliseconds() -> Double? {
        routeStartedAt.map { max((now() - $0) * 1_000, 0) }
    }

    private func recordPhase(_ phase: CanDetailPerformanceTrace.Phase, milliseconds: Double?) {
        guard let traceID, let milliseconds else { return }
        CanDetailPerformanceTrace.record(phase, transitionID: traceID, milliseconds: milliseconds)
    }

    private func reportSharedDetailAsyncCompletionIfReady() {
        guard secondaryContentMilliseconds != nil, thumbnailMilliseconds != nil else { return }
        SippedTransitionPerformance.markAsyncContentComplete(.detailPush)
    }

    private func finishTraceIfReady() {
        guard !hasFinishedTrace,
              firstFrameMilliseconds != nil,
              secondaryContentMilliseconds != nil,
              thumbnailMilliseconds != nil,
              decorativeMilliseconds != nil else { return }
        hasFinishedTrace = true
        if let traceID {
            CanDetailPerformanceTrace.finish(transitionID: traceID)
        }
    }

    private func cancelCurrentRoute() {
        if let viewerTrace {
            CanDetailPerformanceTrace.cancelViewerImageLoad(viewerTrace)
            self.viewerTrace = nil
        }
        // Route cancellation invalidates the viewer request even when its interval had already
        // ended. A same-key decode callback delivered afterwards must not mutate this route.
        viewerStartedAt = nil
        expectedViewerKey = nil
        guard let traceID else { return }
        CanDetailPerformanceTrace.cancel(transitionID: traceID)
        self.traceID = nil
    }
}

struct CanDetailPerformanceInterval {
    let state: OSSignpostIntervalState
    let startedAt: CFAbsoluteTime
    let routeIdentity: CanDetailRouteIdentity
}

// Every readiness boundary is independently signposted and mirrored to a DEBUG line, allowing an
// Instruments capture and XCUI assertion to describe what became ready at an exact millisecond.
@MainActor
enum CanDetailPerformanceTrace {
    enum Phase: String {
        case coreMetadataVisible = "core_metadata_visible"
        case secondaryContentReady = "secondary_content_ready"
        case thumbnailMemoryReady = "thumbnail_memory_ready"
        case thumbnailDiskReady = "thumbnail_disk_ready"
        case thumbnailGenerated = "thumbnail_generated"
        case thumbnailProvided = "thumbnail_provided"
        case thumbnailUnavailable = "thumbnail_unavailable"
        case thumbnailNoPhoto = "thumbnail_no_photo"
        case decorativeComplete = "decorative_complete"
        case viewerImageReady = "viewer_image_ready"
    }

    private struct ActiveTransition {
        let routeIdentity: CanDetailRouteIdentity
        let signpostID: OSSignpostID
        let state: OSSignpostIntervalState
        let startedAt: CFAbsoluteTime
    }

    private static let logger = Logger(subsystem: "Kai.Sipped", category: "CanDetailPerformance")
    private static let signposter = OSSignposter(logger: logger)
    private static var transitions: [UUID: ActiveTransition] = [:]

    static func beginTransition(routeIdentity: CanDetailRouteIdentity) -> UUID {
        let transitionID = UUID()
        let signpostID = signposter.makeSignpostID()
        let state = signposter.beginInterval(
            "Can Detail route",
            id: signpostID,
            "route=\(routeIdentity.rawValue, privacy: .public)"
        )
        transitions[transitionID] = ActiveTransition(
            routeIdentity: routeIdentity,
            signpostID: signpostID,
            state: state,
            startedAt: CFAbsoluteTimeGetCurrent()
        )
        debugLog(
            transitionID: transitionID,
            routeIdentity: routeIdentity,
            phase: "route_presented",
            milliseconds: 0
        )
        return transitionID
    }

    static func record(_ phase: Phase, transitionID: UUID, milliseconds: Double) {
        guard let transition = transitions[transitionID] else { return }
        emitSignpost(for: phase, id: transition.signpostID)
        debugLog(
            transitionID: transitionID,
            routeIdentity: transition.routeIdentity,
            phase: phase.rawValue,
            milliseconds: milliseconds
        )
    }

    static func finish(transitionID: UUID) {
        guard let transition = transitions.removeValue(forKey: transitionID) else { return }
        signposter.endInterval("Can Detail route", transition.state)
        debugLog(
            transitionID: transitionID,
            routeIdentity: transition.routeIdentity,
            phase: "complete",
            milliseconds: (CFAbsoluteTimeGetCurrent() - transition.startedAt) * 1_000
        )
    }

    static func cancel(transitionID: UUID) {
        guard let transition = transitions.removeValue(forKey: transitionID) else { return }
        signposter.endInterval("Can Detail route", transition.state)
        debugLog(
            transitionID: transitionID,
            routeIdentity: transition.routeIdentity,
            phase: "cancelled",
            milliseconds: (CFAbsoluteTimeGetCurrent() - transition.startedAt) * 1_000
        )
    }

    static func beginSecondaryAnalysis(
        routeIdentity: CanDetailRouteIdentity
    ) -> CanDetailPerformanceInterval {
        CanDetailPerformanceInterval(
            state: signposter.beginInterval(
                "Can Detail secondary analysis",
                "route=\(routeIdentity.rawValue, privacy: .public)"
            ),
            startedAt: CFAbsoluteTimeGetCurrent(),
            routeIdentity: routeIdentity
        )
    }

    static func endSecondaryAnalysis(_ interval: CanDetailPerformanceInterval, recordCount: Int) {
        signposter.endInterval("Can Detail secondary analysis", interval.state)
        #if DEBUG
        let milliseconds = (CFAbsoluteTimeGetCurrent() - interval.startedAt) * 1_000
        print(
            "SIPPED_CAN_DETAIL_WORK phase=secondary_analysis "
                + "route=\(interval.routeIdentity.rawValue) "
                + "duration_ms=\(String(format: "%.3f", milliseconds)) records=\(recordCount)"
        )
        #endif
    }

    static func beginViewerImageLoad(
        routeIdentity: CanDetailRouteIdentity
    ) -> CanDetailPerformanceInterval {
        CanDetailPerformanceInterval(
            state: signposter.beginInterval(
                "Can Detail viewer image",
                "route=\(routeIdentity.rawValue, privacy: .public)"
            ),
            startedAt: CFAbsoluteTimeGetCurrent(),
            routeIdentity: routeIdentity
        )
    }

    static func endViewerImageLoad(
        _ interval: CanDetailPerformanceInterval,
        outcome: String
    ) {
        signposter.endInterval("Can Detail viewer image", interval.state)
        #if DEBUG
        let milliseconds = (CFAbsoluteTimeGetCurrent() - interval.startedAt) * 1_000
        print(
            "SIPPED_CAN_DETAIL_WORK phase=viewer_image "
                + "route=\(interval.routeIdentity.rawValue) "
                + "duration_ms=\(String(format: "%.3f", milliseconds)) outcome=\(outcome)"
        )
        #endif
    }

    static func cancelViewerImageLoad(_ interval: CanDetailPerformanceInterval) {
        signposter.endInterval("Can Detail viewer image", interval.state)
        #if DEBUG
        let milliseconds = (CFAbsoluteTimeGetCurrent() - interval.startedAt) * 1_000
        print(
            "SIPPED_CAN_DETAIL_WORK phase=viewer_image_cancelled "
                + "route=\(interval.routeIdentity.rawValue) "
                + "duration_ms=\(String(format: "%.3f", milliseconds))"
        )
        #endif
    }

    private static func emitSignpost(for phase: Phase, id: OSSignpostID) {
        // Static event names make every boundary independently selectable in Instruments. The
        // enclosing interval's public route payload and shared ID attribute the event to one can.
        switch phase {
        case .coreMetadataVisible:
            signposter.emitEvent("Can Detail core metadata visible", id: id)
        case .secondaryContentReady:
            signposter.emitEvent("Can Detail secondary content ready", id: id)
        case .thumbnailMemoryReady:
            signposter.emitEvent("Can Detail thumbnail memory ready", id: id)
        case .thumbnailDiskReady:
            signposter.emitEvent("Can Detail thumbnail disk ready", id: id)
        case .thumbnailGenerated:
            signposter.emitEvent("Can Detail thumbnail generated", id: id)
        case .thumbnailProvided:
            signposter.emitEvent("Can Detail thumbnail provided", id: id)
        case .thumbnailUnavailable:
            signposter.emitEvent("Can Detail thumbnail unavailable", id: id)
        case .thumbnailNoPhoto:
            signposter.emitEvent("Can Detail thumbnail no photo", id: id)
        case .decorativeComplete:
            signposter.emitEvent("Can Detail decoration complete", id: id)
        case .viewerImageReady:
            signposter.emitEvent("Can Detail viewer image ready", id: id)
        }
    }

    private static func debugLog(
        transitionID: UUID,
        routeIdentity: CanDetailRouteIdentity,
        phase: String,
        milliseconds: Double
    ) {
        #if DEBUG
        print(
            "SIPPED_CAN_DETAIL_TIMING transition=\(transitionID.uuidString) "
                + "route=\(routeIdentity.rawValue) phase=\(phase) "
                + "duration_ms=\(String(format: "%.3f", milliseconds))"
        )
        #endif
    }
}

// Only this one-point overlay observes readiness values. Its display-link probe supplies the actual
// committed-frame boundary used to start deferred cache, catalogue, and prefetch work.
struct CanDetailTransitionPerformanceOverlay: View {
    let readiness: CanDetailPresentationReadiness
    let routeIdentity: CanDetailRouteIdentity
    let presentationID: UUID
    let onFirstFrame: @MainActor @Sendable (CanDetailRouteIdentity) -> Void

    var body: some View {
        ZStack {
            SippedRenderedFrameProbe {
                readiness.markCoreMetadataVisible(for: routeIdentity)
                onFirstFrame(routeIdentity)
            }
            // The route may be unchanged after a tab round trip, while this presentation token is
            // guaranteed to rotate. SwiftUI therefore installs a new one-shot frame observer.
            .id("can-detail-frame-\(routeIdentity.rawValue)-\(presentationID.uuidString)")
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)

            #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
            if SippedUITestConfiguration.isActive, readiness.routeIdentity == routeIdentity {
                if let milliseconds = readiness.firstFrameMilliseconds {
                    marker(
                        title: "Can Detail core",
                        identifier: "can-detail.core-metadata-visible",
                        milliseconds: milliseconds
                    )
                }
                if let milliseconds = readiness.secondaryContentMilliseconds {
                    marker(
                        title: "Can Detail secondary",
                        identifier: "can-detail.secondary-content-ready",
                        milliseconds: milliseconds
                    )
                }
                if let milliseconds = readiness.thumbnailMilliseconds {
                    marker(
                        title: readiness.thumbnailPhase.accessibilityLabel,
                        identifier: "can-detail.thumbnail-ready",
                        milliseconds: milliseconds
                    )
                }
                if let milliseconds = readiness.decorativeMilliseconds {
                    marker(
                        title: "Can Detail decoration",
                        identifier: "can-detail.decorative-complete",
                        milliseconds: milliseconds
                    )
                }
            }
            #endif
        }
        .frame(width: 1, height: 1)
        .allowsHitTesting(false)
    }

    private func marker(title: String, identifier: String, milliseconds: Double?) -> some View {
        Text(title)
            .font(.system(size: 1))
            .frame(width: 1, height: 1)
            .opacity(0.01)
            .accessibilityIdentifier(identifier)
            .accessibilityValue(milliseconds.map { String(format: "%.3f", $0) } ?? "pending")
    }
}

private extension DrinkDetailPhotoPhase {
    var performancePhase: CanDetailPerformanceTrace.Phase {
        switch self {
        case .ready(_, .memory): .thumbnailMemoryReady
        case .ready(_, .disk): .thumbnailDiskReady
        case .ready(_, .generated): .thumbnailGenerated
        case .ready(_, .provided): .thumbnailProvided
        case .unavailable: .thumbnailUnavailable
        case .noPhoto: .thumbnailNoPhoto
        case .idle, .loading, .progress: .thumbnailUnavailable
        }
    }
}
