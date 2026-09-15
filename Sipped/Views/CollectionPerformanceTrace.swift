import Combine
import Foundation
import OSLog
import SwiftUI

// The collection view waits on this reference before faulting record relationships or loading its
// catalogue. The one-shot continuation guarantees that a material loading frame can commit first.
@MainActor
final class CollectionPresentationReadiness: ObservableObject {
  @Published private(set) var hasResults = false

  // A launch-prepared destination has real results before its first rendered frame.
  init(hasResults: Bool = false) {
    self.hasResults = hasResults
  }

  private var hasPresentedMaterialFrame = false
  private var materialFrameContinuations: [CheckedContinuation<Void, Never>] = []

  func markMaterialFramePresented() {
    guard !hasPresentedMaterialFrame else { return }
    hasPresentedMaterialFrame = true
    let continuations = materialFrameContinuations
    materialFrameContinuations.removeAll(keepingCapacity: false)
    continuations.forEach { $0.resume() }
  }

  func waitForMaterialFrame() async {
    guard !hasPresentedMaterialFrame else { return }
    await withCheckedContinuation { continuation in
      materialFrameContinuations.append(continuation)
    }
  }

  func markResultsReady() {
    guard !hasResults else { return }
    hasResults = true
  }
}

struct CollectionPerformanceInterval {
  let state: OSSignpostIntervalState
  let startedAt: CFAbsoluteTime
}

// Signposts make snapshot, catalogue and results work independently visible in Instruments. DEBUG
// lines and one-point accessibility markers preserve exact values for deterministic UI tests.
@MainActor
enum CollectionPerformanceTrace {
  private struct ActiveTransition {
    let scope: BrandScope
    let signpostID: OSSignpostID
    let state: OSSignpostIntervalState
    let startedAt: CFAbsoluteTime
    var firstFrameAt: CFAbsoluteTime?
    var resultsMilliseconds: Double?
    var didFinish = false
  }

  private static let logger = Logger(
    subsystem: "Kai.Sipped",
    category: "CollectionPerformance"
  )
  private static let signposter = OSSignposter(logger: logger)
  private static var transitions: [UUID: ActiveTransition] = [:]
  private static var pendingTransitionByScope: [BrandScope: UUID] = [:]

  @discardableResult
  static func beginTransition(scope: BrandScope) -> UUID {
    // Fridge calls this at the source action before NavigationStack constructs the Collection.
    // Starting the shared frame trace here preserves the same app-side dispatch boundary.
    SippedTransitionPerformance.begin(.collectionPush)
    if let previousID = pendingTransitionByScope[scope] {
      cancelTransition(previousID)
    }
    let transitionID = UUID()
    let signpostID = signposter.makeSignpostID()
    let state = signposter.beginInterval("Collection transition", id: signpostID)
    transitions[transitionID] = ActiveTransition(
      scope: scope,
      signpostID: signpostID,
      state: state,
      startedAt: CFAbsoluteTimeGetCurrent()
    )
    pendingTransitionByScope[scope] = transitionID
    debugTransitionLog(transitionID, phase: "selection", milliseconds: 0)
    return transitionID
  }

  static func transitionID(for scope: BrandScope) -> UUID? {
    pendingTransitionByScope[scope]
  }

  static func cancelTransition(_ transitionID: UUID) {
    guard let transition = transitions.removeValue(forKey: transitionID) else { return }
    if !transition.didFinish {
      signposter.endInterval("Collection transition", transition.state)
      debugTransitionLog(
        transitionID,
        phase: "cancelled",
        milliseconds: (CFAbsoluteTimeGetCurrent() - transition.startedAt) * 1_000
      )
    }
    if pendingTransitionByScope[transition.scope] == transitionID {
      pendingTransitionByScope[transition.scope] = nil
    }
  }

  static func firstMaterialFrame(_ transitionID: UUID) -> Double? {
    guard var transition = transitions[transitionID], transition.firstFrameAt == nil else {
      return nil
    }
    let now = CFAbsoluteTimeGetCurrent()
    let milliseconds = (now - transition.startedAt) * 1_000
    transition.firstFrameAt = now
    transitions[transitionID] = transition
    signposter.emitEvent("Collection first material frame", id: transition.signpostID)
    debugTransitionLog(
      transitionID,
      phase: "tap_to_first_material_frame",
      milliseconds: milliseconds
    )
    SippedTransitionPerformance.markFirstMaterialFrame(.collectionPush)
    return milliseconds
  }

  static func resultsPublished(_ transitionID: UUID) -> Double? {
    guard var transition = transitions[transitionID] else { return nil }
    if let milliseconds = transition.resultsMilliseconds { return milliseconds }
    let milliseconds = (CFAbsoluteTimeGetCurrent() - transition.startedAt) * 1_000
    transition.resultsMilliseconds = milliseconds
    transitions[transitionID] = transition
    signposter.emitEvent("Collection results published", id: transition.signpostID)
    debugTransitionLog(
      transitionID,
      phase: "tap_to_results",
      milliseconds: milliseconds
    )
    SippedTransitionPerformance.markAsyncContentComplete(.collectionPush)
    return milliseconds
  }

  static func interactiveFrame(_ transitionID: UUID) -> Double? {
    guard var transition = transitions[transitionID], !transition.didFinish else { return nil }
    let now = CFAbsoluteTimeGetCurrent()
    let milliseconds = (now - (transition.firstFrameAt ?? transition.startedAt)) * 1_000
    transition.didFinish = true
    transitions[transitionID] = transition
    signposter.emitEvent("Collection interactive frame", id: transition.signpostID)
    signposter.endInterval("Collection transition", transition.state)
    debugTransitionLog(
      transitionID,
      phase: "first_frame_to_interactive",
      milliseconds: milliseconds
    )
    SippedTransitionPerformance.markInteractiveReady(.collectionPush)
    return milliseconds
  }

  static func beginSnapshotConstruction() -> CollectionPerformanceInterval {
    CollectionPerformanceInterval(
      state: signposter.beginInterval("Collection snapshot construction"),
      startedAt: CFAbsoluteTimeGetCurrent()
    )
  }

  static func endSnapshotConstruction(
    _ interval: CollectionPerformanceInterval,
    recordCount: Int,
    cacheHit: Bool
  ) {
    signposter.endInterval("Collection snapshot construction", interval.state)
    debugWorkLog(
      phase: "snapshot_construction",
      interval: interval,
      details: "records=\(recordCount) cache_hit=\(cacheHit)"
    )
  }

  static func beginCatalogueLoad() -> CollectionPerformanceInterval {
    CollectionPerformanceInterval(
      state: signposter.beginInterval("Collection catalogue load"),
      startedAt: CFAbsoluteTimeGetCurrent()
    )
  }

  static func endCatalogueLoad(_ interval: CollectionPerformanceInterval) {
    signposter.endInterval("Collection catalogue load", interval.state)
    debugWorkLog(phase: "catalogue_load", interval: interval)
  }

  static func beginResultsCalculation() -> CollectionPerformanceInterval {
    CollectionPerformanceInterval(
      state: signposter.beginInterval("Collection results calculation"),
      startedAt: CFAbsoluteTimeGetCurrent()
    )
  }

  static func endResultsCalculation(
    _ interval: CollectionPerformanceInterval,
    cacheHit: Bool
  ) {
    signposter.endInterval("Collection results calculation", interval.state)
    debugWorkLog(
      phase: "results_calculation",
      interval: interval,
      details: "cache_hit=\(cacheHit)"
    )
  }

  private static func debugTransitionLog(
    _ transitionID: UUID,
    phase: String,
    milliseconds: Double
  ) {
    #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
    print(
      "SIPPED_COLLECTION_TIMING transition=\(transitionID.uuidString) phase=\(phase) "
        + "duration_ms=\(String(format: "%.3f", milliseconds))"
    )
    #endif
  }

  private static func debugWorkLog(
    phase: String,
    interval: CollectionPerformanceInterval,
    details: String = ""
  ) {
    #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
    let milliseconds = (CFAbsoluteTimeGetCurrent() - interval.startedAt) * 1_000
    print(
      "SIPPED_COLLECTION_WORK phase=\(phase) "
        + "duration_ms=\(String(format: "%.3f", milliseconds)) \(details)"
    )
    #endif
  }
}

// Only this one-point overlay observes timing readiness. Its publications cannot invalidate the
// collection query, navigation stack, lazy grid or result pipeline, and it never intercepts taps.
struct CollectionTransitionPerformanceOverlay: View {
  @ObservedObject var readiness: CollectionPresentationReadiness
  let transitionID: UUID?

  @State private var firstFrameMilliseconds: Double?
  @State private var resultsMilliseconds: Double?
  @State private var interactiveMilliseconds: Double?
  @State private var didReportFirstFrame = false
  @State private var didReportResults = false
  @State private var didReportInteractiveFrame = false

  var body: some View {
    ZStack {
      firstFrameProbe
      interactiveFrameProbe
      firstFrameMarker
      resultsMarker
      interactiveMarker
    }
    .frame(width: 1, height: 1)
    .allowsHitTesting(false)
    .onChange(of: readiness.hasResults, initial: true) { _, _ in
      reportResultsIfNeeded()
    }
  }

  private var firstFrameProbe: some View {
    SippedRenderedFrameProbe {
      guard !didReportFirstFrame else { return }
      if let transitionID {
        firstFrameMilliseconds = CollectionPerformanceTrace.firstMaterialFrame(transitionID)
      }
      didReportFirstFrame = true
      readiness.markMaterialFramePresented()
    }
    .id("collection-first-\(transitionID?.uuidString ?? "unmeasured")")
    .frame(width: 0, height: 0)
    .accessibilityHidden(true)
  }

  @ViewBuilder
  private var interactiveFrameProbe: some View {
    if readiness.hasResults {
      SippedRenderedFrameProbe {
        guard !didReportInteractiveFrame else { return }
        if let transitionID {
          interactiveMilliseconds = CollectionPerformanceTrace.interactiveFrame(transitionID)
        }
        didReportInteractiveFrame = true
      }
      .id("collection-interactive-\(transitionID?.uuidString ?? "unmeasured")")
      .frame(width: 0, height: 0)
      .accessibilityHidden(true)
    }
  }

  @ViewBuilder
  private var firstFrameMarker: some View {
    #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
    if exposesPerformanceMarkers, didReportFirstFrame {
      marker(
        title: "Collection frame",
        identifier: "collection.first-material-frame",
        milliseconds: firstFrameMilliseconds
      )
    }
    #endif
  }

  @ViewBuilder
  private var resultsMarker: some View {
    #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
    if exposesPerformanceMarkers, didReportResults {
      marker(
        title: "Collection results",
        identifier: "collection.results-ready",
        milliseconds: resultsMilliseconds
      )
    }
    #endif
  }

  @ViewBuilder
  private var interactiveMarker: some View {
    #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
    if exposesPerformanceMarkers, didReportInteractiveFrame {
      marker(
        title: "Collection interactive",
        identifier: "collection.interactive-frame",
        milliseconds: interactiveMilliseconds
      )
    }
    #endif
  }

  private func marker(title: String, identifier: String, milliseconds: Double?) -> some View {
    Text(title)
      .font(.system(size: 1))
      .frame(width: 1, height: 1)
      .opacity(0.01)
      .accessibilityIdentifier(identifier)
      .accessibilityValue(milliseconds.map { String(format: "%.3f", $0) } ?? "pending")
  }

  private var exposesPerformanceMarkers: Bool {
    #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
    return transitionID != nil && SippedUITestConfiguration.isActive
    #else
    return false
    #endif
  }

  private func reportResultsIfNeeded() {
    guard readiness.hasResults, !didReportResults else { return }
    if let transitionID {
      resultsMilliseconds = CollectionPerformanceTrace.resultsPublished(transitionID)
    }
    didReportResults = true
  }
}
