import XCTest
@testable import Sipped

final class TransitionPerformanceHarnessTests: XCTestCase {
    func testLaunchClockUsesInjectedCrossProcessUptimeBoundary() {
        let elapsed = SippedLaunchPerformanceClock.elapsedMilliseconds(
            completedAt: 103.25,
            environment: [
                SippedLaunchPerformanceClock.startUptimeEnvironmentKey: "101.75"
            ]
        )

        XCTAssertEqual(elapsed, 1_500)
    }

    func testLaunchClockRejectsMissingMalformedAndFutureBoundaries() {
        XCTAssertNil(SippedLaunchPerformanceClock.elapsedMilliseconds(
            completedAt: 100,
            environment: [:]
        ))
        XCTAssertNil(SippedLaunchPerformanceClock.elapsedMilliseconds(
            completedAt: 100,
            environment: [
                SippedLaunchPerformanceClock.startUptimeEnvironmentKey: "not-a-clock"
            ]
        ))
        XCTAssertNil(SippedLaunchPerformanceClock.elapsedMilliseconds(
            completedAt: 100,
            environment: [
                SippedLaunchPerformanceClock.startUptimeEnvironmentKey: "101"
            ]
        ))
    }

    func testFrameAnalyzerDerivesCadenceAndMissedOpportunitiesFromObservedRefreshRate() {
        let samples = [0.0, 8.3, 16.7, 41.7, 50.0].enumerated().map { index, elapsed in
            SippedTransitionFrameSample(
                elapsedMilliseconds: elapsed,
                targetFrameDurationMilliseconds: 8.33,
                callbackDelayMilliseconds: index == 3 ? 4 : 1,
                materialMotionActive: index < 4
            )
        }

        let analysis = SippedTransitionFrameAnalyzer.analyse(samples)

        XCTAssertEqual(analysis.frameCount, 5)
        XCTAssertEqual(analysis.longFrameCount, 1)
        XCTAssertEqual(analysis.estimatedMissedFrameOpportunities, 2)
        XCTAssertEqual(analysis.materialMotionFrameCount, 4)
        XCTAssertGreaterThan(analysis.observedMaterialMotionMilliseconds, 30)
        XCTAssertEqual(analysis.maximumCallbackDelayMilliseconds, 4)
    }

    func testTolerantGateRetainsButDoesNotFailOneNoisyRun() {
        var reports = (0..<5).map { _ in report(readiness: 280, motionEnd: 360) }
        // The sixth sample is deliberately noisy. It remains visible in max/p95 and the raw report,
        // while the robust gate permits one minority outlier instead of enforcing a single frame.
        reports.append(report(readiness: 1_100, motionEnd: 1_050, frameGap: 180))

        XCTAssertEqual(
            SippedTransitionPerformanceGate.failures(
                reports: reports,
                scenario: .collectionPush,
                budget: budget
            ),
            []
        )
        let readiness = SippedTransitionDistribution(
            reports.compactMap { $0.phases.interactiveReady?.milliseconds }
        )
        XCTAssertEqual(readiness.sampleCount, 6)
        XCTAssertEqual(readiness.maximum, 1_100)
        XCTAssertGreaterThan(readiness.range, 800)
    }

    func testPopulationWideReadinessDelayFailsTheProductionGate() {
        let reports = (0..<6).map { _ in report(readiness: 950, motionEnd: 360) }

        let failures = SippedTransitionPerformanceGate.failures(
            reports: reports,
            scenario: .collectionPush,
            budget: budget
        )

        XCTAssertTrue(failures.contains(.interactiveReadiness))
    }

    func testModerateTailAboveMedianBudgetDoesNotOverrideHealthyMedian() {
        let reports = [280, 300, 320, 700, 720, 740].map {
            report(readiness: Double($0), motionEnd: 360)
        }

        let failures = SippedTransitionPerformanceGate.failures(
            reports: reports,
            scenario: .collectionPush,
            budget: budget
        )

        XCTAssertFalse(failures.contains(.interactiveReadiness))
    }

    func testRepeatedSevereTailStillFailsWithHealthyMedian() {
        let reports = [280, 300, 320, 340, 1_100, 1_200].map {
            report(readiness: Double($0), motionEnd: 360)
        }

        let failures = SippedTransitionPerformanceGate.failures(
            reports: reports,
            scenario: .collectionPush,
            budget: budget
        )

        XCTAssertTrue(failures.contains(.interactiveReadiness))
    }

    func testProlongedVisibleMotionFailsEvenWhenReadinessIsUnchanged() {
        let reports = (0..<6).map { _ in report(readiness: 280, motionEnd: 900) }

        let failures = SippedTransitionPerformanceGate.failures(
            reports: reports,
            scenario: .collectionPush,
            budget: budget
        )

        XCTAssertTrue(failures.contains(.materialMotion))
        XCTAssertFalse(failures.contains(.interactiveReadiness))
    }

    func testMissingRequiredMotionAndReadinessFailClosed() {
        var incomplete = report(readiness: 280, motionEnd: 360)
        incomplete = SippedTransitionPerformanceReport(
            schemaVersion: incomplete.schemaVersion,
            runID: incomplete.runID,
            scenario: incomplete.scenario,
            environment: incomplete.environment,
            phases: SippedTransitionPhaseReport(scenario: .collectionPush),
            frames: incomplete.frames.map {
                SippedTransitionFrameSample(
                    elapsedMilliseconds: $0.elapsedMilliseconds,
                    targetFrameDurationMilliseconds: $0.targetFrameDurationMilliseconds,
                    callbackDelayMilliseconds: $0.callbackDelayMilliseconds,
                    materialMotionActive: false
                )
            },
            frameAnalysis: SippedTransitionFrameAnalyzer.analyse([])
        )

        let failures = SippedTransitionPerformanceGate.failures(
            reports: Array(repeating: incomplete, count: 5),
            scenario: .collectionPush,
            budget: budget
        )

        XCTAssertTrue(failures.contains(.missingRequiredPhase))
        XCTAssertTrue(failures.contains(.missingSystemMotionFrames))
    }

    private var budget: SippedTransitionPerformanceBudget {
        SippedTransitionPerformanceBudget(
            minimumSampleCount: 5,
            maximumFirstMaterialMedianMilliseconds: 500,
            maximumMotionEndMedianMilliseconds: 650,
            maximumInteractiveMedianMilliseconds: 650,
            maximumAsyncMedianMilliseconds: 900,
            maximumDecorativeMedianMilliseconds: nil,
            maximumMedianOfRunMaximumFrameGapMilliseconds: 120,
            maximumSlowRunFraction: 0.20,
            severeTailBudgetMultiplier: 1.50
        )
    }

    private func report(
        readiness: Double,
        motionEnd: Double,
        frameGap: Double = 16.67
    ) -> SippedTransitionPerformanceReport {
        var phases = SippedTransitionPhaseReport(scenario: .collectionPush)
        phases.firstMaterialFrame = .measured(120)
        phases.materialMotionEnd = .measured(motionEnd)
        phases.interactiveReady = .measured(readiness)
        phases.asyncContentComplete = .measured(300)
        let frames = [
            SippedTransitionFrameSample(
                elapsedMilliseconds: 0,
                targetFrameDurationMilliseconds: 16.67,
                callbackDelayMilliseconds: 1,
                materialMotionActive: true
            ),
            SippedTransitionFrameSample(
                elapsedMilliseconds: frameGap,
                targetFrameDurationMilliseconds: 16.67,
                callbackDelayMilliseconds: 1,
                materialMotionActive: true
            ),
        ]
        return SippedTransitionPerformanceReport(
            schemaVersion: SippedTransitionPerformanceReport.currentSchemaVersion,
            runID: UUID(),
            scenario: .collectionPush,
            environment: SippedTransitionEnvironmentReport(
                fixture: "synthetic",
                configuration: "unit-test",
                operatingSystem: "synthetic",
                device: "synthetic",
                gitCommit: "synthetic",
                motionBoundary: .systemTransitionCoordinator
            ),
            phases: phases,
            frames: frames,
            frameAnalysis: SippedTransitionFrameAnalyzer.analyse(frames)
        )
    }
}
