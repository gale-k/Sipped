import Foundation

// XCTest and the app run as separate simulator processes but share the same monotonic system
// uptime. Passing the dispatch timestamp into the app lets readiness capture the true launch
// boundary before Accessibility/XCTest scheduling delay can inflate the observed duration.
nonisolated enum SippedLaunchPerformanceClock {
    static let startUptimeEnvironmentKey = "SIPPED_TEST_LAUNCH_STARTED_AT"

    static func elapsedMilliseconds(
        completedAt: TimeInterval,
        environment: [String: String]
    ) -> Double? {
        guard let rawStart = environment[startUptimeEnvironmentKey],
              let startedAt = TimeInterval(rawStart),
              startedAt.isFinite,
              startedAt > 0,
              completedAt >= startedAt else { return nil }
        return (completedAt - startedAt) * 1_000
    }
}

// These identifiers are stable report keys, not display copy. Keeping them in the app target lets
// UI traces, unit tests, CI artefacts, and Instruments refer to the same transition without guessing
// from a navigation title that may be localised.
nonisolated enum SippedTransitionScenario: String, Codable, CaseIterable, Sendable {
    case rootToStats = "root_to_stats"
    case rootToSettings = "root_to_settings"
    case rootToFridge = "root_to_fridge"
    case collectionPush = "collection_push"
    case collectionPop = "collection_pop"
    case detailPush = "detail_push"
    case detailPop = "detail_pop"
    case timelineSheetPresent = "timeline_sheet_present"
    case timelineSheetDismiss = "timeline_sheet_dismiss"
    case photoViewerPresent = "photo_viewer_present"
    case photoViewerDismiss = "photo_viewer_dismiss"

    // Root-tab selection does not own a UIKit presentation coordinator. Every other scenario in
    // this harness is a NavigationStack, sheet, or full-screen-cover transition and must report the
    // coordinator's real completion instead of substituting a fixed delay.
    var motionBoundary: SippedTransitionMotionBoundary {
        switch self {
        case .rootToStats, .rootToSettings, .rootToFridge:
            .firstMaterialFrame
        case .collectionPush, .collectionPop, .detailPush, .detailPop,
             .timelineSheetPresent, .timelineSheetDismiss,
             .photoViewerPresent, .photoViewerDismiss:
            .systemTransitionCoordinator
        }
    }

    var requiresAsyncCompletion: Bool {
        switch self {
        case .rootToStats, .collectionPush, .detailPush, .photoViewerPresent:
            true
        case .rootToSettings, .rootToFridge, .collectionPop, .detailPop,
             .timelineSheetPresent, .timelineSheetDismiss, .photoViewerDismiss:
            false
        }
    }

    var requiresDecorativeCompletion: Bool { self == .detailPush }
}

nonisolated enum SippedTransitionMotionBoundary: String, Codable, Sendable {
    case firstMaterialFrame = "first_material_frame"
    case systemTransitionCoordinator = "system_transition_coordinator"
}

// A phase that does not exist for a scenario is explicitly not applicable. This prevents JSON
// consumers from treating a fabricated zero as an exceptionally fast async load or decoration.
nonisolated enum SippedTransitionPhaseStatus: String, Codable, Sendable {
    case measured
    case notApplicable = "not_applicable"
}

nonisolated struct SippedTransitionPhaseMeasurement: Codable, Equatable, Sendable {
    let status: SippedTransitionPhaseStatus
    let milliseconds: Double?

    static func measured(_ milliseconds: Double) -> Self {
        Self(status: .measured, milliseconds: milliseconds)
    }

    static let notApplicable = Self(status: .notApplicable, milliseconds: nil)
}

nonisolated struct SippedTransitionPhaseReport: Codable, Equatable, Sendable {
    var actionDispatch: SippedTransitionPhaseMeasurement
    var firstMaterialFrame: SippedTransitionPhaseMeasurement?
    var materialMotionEnd: SippedTransitionPhaseMeasurement?
    var interactiveReady: SippedTransitionPhaseMeasurement?
    var asyncContentComplete: SippedTransitionPhaseMeasurement
    var decorativeAnimationComplete: SippedTransitionPhaseMeasurement

    init(scenario: SippedTransitionScenario) {
        actionDispatch = .measured(0)
        firstMaterialFrame = nil
        materialMotionEnd = nil
        interactiveReady = nil
        asyncContentComplete = scenario.requiresAsyncCompletion ? .measured(.nan) : .notApplicable
        decorativeAnimationComplete = scenario.requiresDecorativeCompletion
            ? .measured(.nan) : .notApplicable
    }

    // Pending required values use NaN only inside the active in-memory trace. A report is never
    // encoded until every required value is finite, so machine-readable output contains no NaN.
    func isComplete(for scenario: SippedTransitionScenario) -> Bool {
        guard firstMaterialFrame?.milliseconds?.isFinite == true,
              materialMotionEnd?.milliseconds?.isFinite == true,
              interactiveReady?.milliseconds?.isFinite == true else { return false }
        if scenario.requiresAsyncCompletion,
           asyncContentComplete.milliseconds?.isFinite != true { return false }
        if scenario.requiresDecorativeCompletion,
           decorativeAnimationComplete.milliseconds?.isFinite != true { return false }
        return true
    }
}

// One callback is one opportunity for the app's main run loop to submit a frame. The target
// duration comes from CADisplayLink so 60 Hz, ProMotion, and variable-refresh devices are analysed
// from their observed cadence rather than against a hard-coded 16.67 ms assumption.
nonisolated struct SippedTransitionFrameSample: Codable, Equatable, Sendable {
    let elapsedMilliseconds: Double
    let targetFrameDurationMilliseconds: Double
    let callbackDelayMilliseconds: Double
    let materialMotionActive: Bool
}

nonisolated struct SippedTransitionFrameAnalysis: Codable, Equatable, Sendable {
    let frameCount: Int
    let medianFrameIntervalMilliseconds: Double
    let p95FrameIntervalMilliseconds: Double
    let maximumFrameIntervalMilliseconds: Double
    let maximumCallbackDelayMilliseconds: Double
    let longFrameCount: Int
    let estimatedMissedFrameOpportunities: Int
    let materialMotionFrameCount: Int
    let observedMaterialMotionMilliseconds: Double
}

nonisolated enum SippedTransitionFrameAnalyzer {
    static func analyse(_ samples: [SippedTransitionFrameSample]) -> SippedTransitionFrameAnalysis {
        let sortedExpected = samples
            .map(\.targetFrameDurationMilliseconds)
            .filter { $0.isFinite && $0 > 0 }
            .sorted()
        let expected = percentile(sortedExpected, 0.50)
        let intervals = zip(samples, samples.dropFirst()).compactMap { previous, current -> Double? in
            let interval = current.elapsedMilliseconds - previous.elapsedMilliseconds
            return interval.isFinite && interval >= 0 ? interval : nil
        }
        let sortedIntervals = intervals.sorted()
        let longFrameThreshold = expected > 0 ? expected * 1.5 : .infinity
        let longFrameCount = intervals.filter { $0 > longFrameThreshold }.count
        let missedFrames = intervals.reduce(into: 0) { total, interval in
            guard expected > 0 else { return }
            // Rounding to the nearest cadence opportunity avoids labelling ordinary sub-frame
            // callback jitter as a dropped frame while still counting multi-vsync gaps.
            total += max(Int((interval / expected).rounded()) - 1, 0)
        }
        let motionSamples = samples.filter(\.materialMotionActive)
        let observedMotion: Double
        if let first = motionSamples.first, let last = motionSamples.last {
            observedMotion = max(last.elapsedMilliseconds - first.elapsedMilliseconds + expected, 0)
        } else {
            observedMotion = 0
        }

        return SippedTransitionFrameAnalysis(
            frameCount: samples.count,
            medianFrameIntervalMilliseconds: percentile(sortedIntervals, 0.50),
            p95FrameIntervalMilliseconds: percentile(sortedIntervals, 0.95),
            maximumFrameIntervalMilliseconds: sortedIntervals.last ?? 0,
            maximumCallbackDelayMilliseconds: samples.map(\.callbackDelayMilliseconds).max() ?? 0,
            longFrameCount: longFrameCount,
            estimatedMissedFrameOpportunities: missedFrames,
            materialMotionFrameCount: motionSamples.count,
            observedMaterialMotionMilliseconds: observedMotion
        )
    }

    static func percentile(_ sortedValues: [Double], _ percentile: Double) -> Double {
        guard !sortedValues.isEmpty else { return 0 }
        let bounded = min(max(percentile, 0), 1)
        let rank = Int(ceil(bounded * Double(sortedValues.count))) - 1
        return sortedValues[min(max(rank, 0), sortedValues.count - 1)]
    }
}

nonisolated struct SippedTransitionEnvironmentReport: Codable, Equatable, Sendable {
    let fixture: String
    let configuration: String
    let operatingSystem: String
    let device: String
    let gitCommit: String
    let motionBoundary: SippedTransitionMotionBoundary
}

nonisolated struct SippedTransitionPerformanceReport: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    let runID: UUID
    let scenario: SippedTransitionScenario
    let environment: SippedTransitionEnvironmentReport
    let phases: SippedTransitionPhaseReport
    let frames: [SippedTransitionFrameSample]
    let frameAnalysis: SippedTransitionFrameAnalysis
}

// CI reports every descriptive statistic even though gates use robust medians and a permitted
// minority of severe tail runs. The tail threshold is deliberately higher than the median budget:
// using the same ceiling for both made ordinary hosted-runner jitter override a healthy median.
nonisolated struct SippedTransitionDistribution: Codable, Equatable, Sendable {
    let sampleCount: Int
    let minimum: Double
    let median: Double
    let p95: Double
    let maximum: Double
    let range: Double
    let medianAbsoluteDeviation: Double
    let coefficientOfVariation: Double

    init(_ values: [Double]) {
        let finite = values.filter(\.isFinite).sorted()
        let medianValue = SippedTransitionFrameAnalyzer.percentile(finite, 0.50)
        sampleCount = finite.count
        minimum = finite.first ?? 0
        median = medianValue
        p95 = SippedTransitionFrameAnalyzer.percentile(finite, 0.95)
        maximum = finite.last ?? 0
        range = max(maximum - minimum, 0)
        let deviations = finite.map { abs($0 - medianValue) }.sorted()
        medianAbsoluteDeviation = SippedTransitionFrameAnalyzer.percentile(deviations, 0.50)
        let mean = finite.isEmpty ? 0 : finite.reduce(0, +) / Double(finite.count)
        let variance = finite.isEmpty
            ? 0
            : finite.reduce(0) { $0 + pow($1 - mean, 2) } / Double(finite.count)
        coefficientOfVariation = mean > 0 ? sqrt(variance) / mean : 0
    }
}

nonisolated struct SippedTransitionPerformanceBudget: Equatable, Sendable {
    let minimumSampleCount: Int
    let maximumFirstMaterialMedianMilliseconds: Double
    let maximumMotionEndMedianMilliseconds: Double
    let maximumInteractiveMedianMilliseconds: Double
    let maximumAsyncMedianMilliseconds: Double?
    let maximumDecorativeMedianMilliseconds: Double?
    let maximumMedianOfRunMaximumFrameGapMilliseconds: Double
    let maximumSlowRunFraction: Double
    let severeTailBudgetMultiplier: Double
}

nonisolated enum SippedTransitionGateFailure: String, Codable, Equatable, Hashable, Sendable {
    case insufficientSamples = "insufficient_samples"
    case scenarioMismatch = "scenario_mismatch"
    case missingRequiredPhase = "missing_required_phase"
    case missingSystemMotionFrames = "missing_system_motion_frames"
    case firstMaterialFrame = "first_material_frame"
    case materialMotion = "material_motion"
    case interactiveReadiness = "interactive_readiness"
    case asyncContent = "async_content"
    case decorativeAnimation = "decorative_animation"
    case frameCadence = "frame_cadence"
}

nonisolated enum SippedTransitionPerformanceGate {
    static func failures(
        reports: [SippedTransitionPerformanceReport],
        scenario: SippedTransitionScenario,
        budget: SippedTransitionPerformanceBudget
    ) -> [SippedTransitionGateFailure] {
        guard reports.count >= budget.minimumSampleCount else { return [.insufficientSamples] }
        var failures: [SippedTransitionGateFailure] = []
        if reports.contains(where: { $0.scenario != scenario }) {
            failures.append(.scenarioMismatch)
        }
        if reports.contains(where: { !$0.phases.isComplete(for: scenario) }) {
            failures.append(.missingRequiredPhase)
        }
        if scenario.motionBoundary == .systemTransitionCoordinator,
           reports.contains(where: { $0.frameAnalysis.materialMotionFrameCount == 0 }) {
            failures.append(.missingSystemMotionFrames)
        }

        appendFailureIfSlow(
            values: reports.compactMap { $0.phases.firstMaterialFrame?.milliseconds },
            limit: budget.maximumFirstMaterialMedianMilliseconds,
            allowedSlowFraction: budget.maximumSlowRunFraction,
            severeTailBudgetMultiplier: budget.severeTailBudgetMultiplier,
            failure: .firstMaterialFrame,
            to: &failures
        )
        appendFailureIfSlow(
            values: reports.compactMap { $0.phases.materialMotionEnd?.milliseconds },
            limit: budget.maximumMotionEndMedianMilliseconds,
            allowedSlowFraction: budget.maximumSlowRunFraction,
            severeTailBudgetMultiplier: budget.severeTailBudgetMultiplier,
            failure: .materialMotion,
            to: &failures
        )
        appendFailureIfSlow(
            values: reports.compactMap { $0.phases.interactiveReady?.milliseconds },
            limit: budget.maximumInteractiveMedianMilliseconds,
            allowedSlowFraction: budget.maximumSlowRunFraction,
            severeTailBudgetMultiplier: budget.severeTailBudgetMultiplier,
            failure: .interactiveReadiness,
            to: &failures
        )
        if let limit = budget.maximumAsyncMedianMilliseconds {
            appendFailureIfSlow(
                values: reports.compactMap { $0.phases.asyncContentComplete.milliseconds },
                limit: limit,
                allowedSlowFraction: budget.maximumSlowRunFraction,
                severeTailBudgetMultiplier: budget.severeTailBudgetMultiplier,
                failure: .asyncContent,
                to: &failures
            )
        }
        if let limit = budget.maximumDecorativeMedianMilliseconds {
            appendFailureIfSlow(
                values: reports.compactMap { $0.phases.decorativeAnimationComplete.milliseconds },
                limit: limit,
                allowedSlowFraction: budget.maximumSlowRunFraction,
                severeTailBudgetMultiplier: budget.severeTailBudgetMultiplier,
                failure: .decorativeAnimation,
                to: &failures
            )
        }
        appendFailureIfSlow(
            values: reports.map { $0.frameAnalysis.maximumFrameIntervalMilliseconds },
            limit: budget.maximumMedianOfRunMaximumFrameGapMilliseconds,
            allowedSlowFraction: budget.maximumSlowRunFraction,
            severeTailBudgetMultiplier: budget.severeTailBudgetMultiplier,
            failure: .frameCadence,
            to: &failures
        )
        return Array(Set(failures))
    }

    private static func appendFailureIfSlow(
        values: [Double],
        limit: Double,
        allowedSlowFraction: Double,
        severeTailBudgetMultiplier: Double,
        failure: SippedTransitionGateFailure,
        to failures: inout [SippedTransitionGateFailure]
    ) {
        guard !values.isEmpty else {
            failures.append(.missingRequiredPhase)
            return
        }
        let distribution = SippedTransitionDistribution(values)
        let severeTailLimit = limit * max(severeTailBudgetMultiplier, 1)
        let severeTailCount = values.filter { $0 > severeTailLimit }.count
        let permittedSlowCount = max(Int(floor(Double(values.count) * allowedSlowFraction)), 1)
        // The median remains the product budget. A separate severe-tail ceiling catches repeated
        // stalls without treating a moderate shared-runner tail as a population-wide regression.
        if distribution.median > limit || severeTailCount > permittedSlowCount {
            failures.append(failure)
        }
    }
}
