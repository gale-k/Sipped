#if os(iOS)
import XCTest

final class TransitionPerformanceHarnessUITests: XCTestCase {
    private let fixtureBrandID = "11111111-1111-4111-8111-111111111111"

    private struct PhaseMeasurement: Codable {
        let status: String
        let milliseconds: Double?
    }

    private struct PhaseReport: Codable {
        let actionDispatch: PhaseMeasurement
        let firstMaterialFrame: PhaseMeasurement?
        let materialMotionEnd: PhaseMeasurement?
        let interactiveReady: PhaseMeasurement?
        let asyncContentComplete: PhaseMeasurement
        let decorativeAnimationComplete: PhaseMeasurement
    }

    private struct FrameSample: Codable {
        let elapsedMilliseconds: Double
        let targetFrameDurationMilliseconds: Double
        let callbackDelayMilliseconds: Double
        let materialMotionActive: Bool
    }

    private struct FrameAnalysis: Codable {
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

    private struct EnvironmentReport: Codable {
        let fixture: String
        let configuration: String
        let operatingSystem: String
        let device: String
        let gitCommit: String
        let motionBoundary: String
    }

    private struct RunReport: Codable {
        let schemaVersion: Int
        let runID: UUID
        let scenario: String
        let environment: EnvironmentReport
        let phases: PhaseReport
        let frames: [FrameSample]
        let frameAnalysis: FrameAnalysis
    }

    private struct Distribution: Codable {
        let sampleCount: Int
        let minimum: Double
        let median: Double
        let p95: Double
        let maximum: Double
        let range: Double
        let medianAbsoluteDeviation: Double
        let coefficientOfVariation: Double

        init(_ values: [Double]) {
            let sorted = values.filter(\.isFinite).sorted()
            let medianValue = Self.percentile(sorted, 0.50)
            sampleCount = sorted.count
            minimum = sorted.first ?? 0
            median = medianValue
            p95 = Self.percentile(sorted, 0.95)
            maximum = sorted.last ?? 0
            range = max(maximum - minimum, 0)
            medianAbsoluteDeviation = Self.percentile(
                sorted.map { abs($0 - medianValue) }.sorted(),
                0.50
            )
            let mean = sorted.isEmpty ? 0 : sorted.reduce(0, +) / Double(sorted.count)
            let variance = sorted.isEmpty
                ? 0
                : sorted.reduce(0) { $0 + pow($1 - mean, 2) } / Double(sorted.count)
            coefficientOfVariation = mean > 0 ? sqrt(variance) / mean : 0
        }

        private static func percentile(_ values: [Double], _ percentile: Double) -> Double {
            guard !values.isEmpty else { return 0 }
            let rank = Int(ceil(min(max(percentile, 0), 1) * Double(values.count))) - 1
            return values[min(max(rank, 0), values.count - 1)]
        }
    }

    private struct ScenarioBudget: Codable {
        let firstMaterialMilliseconds: Double
        let motionEndMilliseconds: Double
        let interactiveMilliseconds: Double
        let asyncMilliseconds: Double?
        let decorativeMilliseconds: Double?
        let maximumFrameGapMilliseconds: Double
    }

    private struct ScenarioSummary: Codable {
        let scenario: String
        let sampleCount: Int
        let warmUpCount: Int
        let environment: EnvironmentReport
        let budget: ScenarioBudget
        let firstMaterial: Distribution
        let materialMotionEnd: Distribution
        let interactiveReady: Distribution
        let asyncContentComplete: Distribution?
        let decorativeAnimationComplete: Distribution?
        let maximumFrameGap: Distribution
        let maximumCallbackDelay: Distribution
        let estimatedMissedFrameOpportunities: Distribution
        let gateFailures: [String]
    }

    private struct SuiteSummary: Codable {
        let schemaVersion: Int
        let retainedSamplesPerScenario: Int
        let discardedWarmUpsPerScenario: Int
        let scenarios: [ScenarioSummary]
    }

    private struct WarmLaunchEnvironment: Codable {
        let fixture: String
        let configuration: String
        let operatingSystem: String
        let device: String
        let gitCommit: String
        let boundary: String
    }

    private struct WarmLaunchRun: Codable {
        let sample: Int
        let milliseconds: Double
        let environment: WarmLaunchEnvironment
    }

    private struct WarmLaunchSummary: Codable {
        let schemaVersion: Int
        let retainedSampleCount: Int
        let primingLaunchCount: Int
        let discardedXCTestInvocations: Int
        let environment: WarmLaunchEnvironment
        let budgetMilliseconds: Double
        let maximumSlowRunFraction: Double
        let distribution: Distribution
        let gateFailures: [String]
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private var usesHostedCIBudgets: Bool {
        ProcessInfo.processInfo.environment["SIPPED_TRANSITION_HOSTED_CI"] == "1"
    }

    private var configuredBuildDescription: String {
        if usesHostedCIBudgets {
            return "GitHub macos-26 Debug isolated UI fixture"
        }
        return ProcessInfo.processInfo.environment["SIPPED_TRANSITION_CONFIGURATION"]
            ?? "Debug isolated UI fixture"
    }

    private var configuredGitCommit: String {
        // CI inserts this into the generated .xctestrun environment before test-without-building.
        // Reading that explicit XCTest value avoids depending on xcodebuild's stripped shell env.
        return ProcessInfo.processInfo.environment["SIPPED_TRANSITION_GIT_SHA"]
            ?? "working-tree"
    }

    func testRepresentativeFrameBasedTransitions() throws {
        let app = performanceApplication()
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 30))
        let reportMarker = app.staticTexts["sipped.transition-performance.report"].firstMatch
        XCTAssertTrue(reportMarker.waitForExistence(timeout: 5))

        let retainedCount = retainedSampleCount
        let warmUpCount = 2
        var retained: [String: [RunReport]] = [:]
        for round in 0..<(warmUpCount + retainedCount) {
            let reports = try performRepresentativeRound(app: app, reportMarker: reportMarker)
            if round >= warmUpCount {
                for report in reports {
                    retained[report.scenario, default: []].append(report)
                }
            }
        }

        var summaries: [ScenarioSummary] = []
        for scenario in expectedScenarios {
            let reports = try XCTUnwrap(retained[scenario])
            XCTAssertEqual(reports.count, retainedCount)
            let summary = makeSummary(
                scenario: scenario,
                reports: reports,
                warmUpCount: warmUpCount
            )
            summaries.append(summary)
            XCTAssertTrue(
                summary.gateFailures.isEmpty,
                "\(scenario) failed robust transition gates: \(summary.gateFailures)"
            )
            keepJSONAttachment(reports, named: "transition-\(scenario)-raw-samples.json")
        }

        let suite = SuiteSummary(
            schemaVersion: 1,
            retainedSamplesPerScenario: retainedCount,
            discardedWarmUpsPerScenario: warmUpCount,
            scenarios: summaries.sorted { $0.scenario < $1.scenario }
        )
        keepJSONAttachment(suite, named: "transition-performance-summary.json")
    }

    func testWarmLaunchMetricsUseFiveExplicitIterations() {
        let fixture = "photo-navigation"
        let app = XCUIApplication()
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        // One unique directory per test run prevents an older fixture contract from contaminating
        // the priming launch, while this app instance reuses that same store for every relaunch.
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] =
            "transition-warm-launch-\(UUID().uuidString)"
        app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = fixture
        app.launchEnvironment["SIPPED_TEST_REDUCE_BACKGROUND_MOTION"] = "1"

        // Fixture creation and migration are deliberately outside the metric. Every retained
        // iteration measures the same warm store through removal of the blocking launch overlay.
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 30))
        app.terminate()

        let options = XCTMeasureOptions()
        options.iterationCount = 5
        options.invocationOptions = [.manuallyStart, .manuallyStop]
        var observedMilliseconds: [Double] = []
        measure(metrics: [XCTClockMetric()], options: options) {
            startMeasuring()
            let startedAt = ProcessInfo.processInfo.systemUptime
            app.launch()
            XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 30))
            let elapsed = (ProcessInfo.processInfo.systemUptime - startedAt) * 1_000
            stopMeasuring()
            observedMilliseconds.append(elapsed)
            app.terminate()
        }

        // XCTest performs one untimed calibration invocation before the five configured Clock
        // samples on current Xcode versions. Keeping the last five makes the JSON describe the
        // same retained population while still reporting any discarded invocation explicitly.
        let retainedMilliseconds = Array(observedMilliseconds.suffix(5))
        XCTAssertEqual(retainedMilliseconds.count, 5)
        let processEnvironment = ProcessInfo.processInfo.environment
        let deviceName = processEnvironment["SIMULATOR_DEVICE_NAME"] ?? "iOS Simulator"
        let deviceModel = processEnvironment["SIMULATOR_MODEL_IDENTIFIER"] ?? "unknown model"
        let environment = WarmLaunchEnvironment(
            fixture: fixture,
            configuration: configuredBuildDescription,
            operatingSystem: ProcessInfo.processInfo.operatingSystemVersionString,
            device: "\(deviceName) (\(deviceModel))",
            gitCommit: configuredGitCommit,
            boundary: "XCUIApplication.launch to sipped.ready"
        )
        let runs = retainedMilliseconds.enumerated().map { index, milliseconds in
            WarmLaunchRun(
                sample: index + 1,
                milliseconds: milliseconds,
                environment: environment
            )
        }
        let distribution = Distribution(retainedMilliseconds)
        // The shared hosted runner is intentionally looser than the local simulator baseline. Its
        // first clean execution measured a stable 5.32-second population, while local warm launch
        // remains protected by the original five-second ceiling.
        let budgetMilliseconds = usesHostedCIBudgets ? 6_500.0 : 5_000.0
        let maximumSlowRunFraction = 0.20
        let permittedSlowRuns = max(
            Int(floor(Double(retainedMilliseconds.count) * maximumSlowRunFraction)),
            1
        )
        let slowRunCount = retainedMilliseconds.filter { $0 > budgetMilliseconds }.count
        // Warm launch uses the same tolerant population rule as transition phases: one outlier is
        // retained in p95/max evidence, while a slow median or a larger slow population fails CI.
        let gateFailures = distribution.median > budgetMilliseconds
            || slowRunCount > permittedSlowRuns
            ? ["warm_launch"] : []
        let summary = WarmLaunchSummary(
            schemaVersion: 1,
            retainedSampleCount: retainedMilliseconds.count,
            primingLaunchCount: 1,
            discardedXCTestInvocations: max(observedMilliseconds.count - retainedMilliseconds.count, 0),
            environment: environment,
            budgetMilliseconds: budgetMilliseconds,
            maximumSlowRunFraction: maximumSlowRunFraction,
            distribution: distribution,
            gateFailures: gateFailures
        )
        keepJSONAttachment(runs, named: "transition-warm-launch-raw-samples.json")
        keepJSONAttachment(summary, named: "transition-warm-launch-summary.json")
        XCTAssertTrue(gateFailures.isEmpty, "Warm launch failed robust gate: \(gateFailures)")
    }

    private var retainedSampleCount: Int {
        let raw = ProcessInfo.processInfo.environment["SIPPED_TRANSITION_SAMPLE_COUNT"]
        // CI inserts 20 into the generated .xctestrun; local focused runs default to five.
        return min(max(Int(raw ?? "") ?? 5, 5), 20)
    }

    private var expectedScenarios: [String] {
        [
            "root_to_stats",
            "root_to_settings",
            "root_to_fridge",
            "collection_push",
            "detail_push",
            "photo_viewer_present",
            "photo_viewer_dismiss",
            "detail_pop",
            "collection_pop",
            "timeline_sheet_present",
            "timeline_sheet_dismiss",
        ]
    }

    private func performanceApplication() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] =
            "transition-harness-\(UUID().uuidString)"
        app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "photo-navigation"
        app.launchEnvironment["SIPPED_TEST_REDUCE_BACKGROUND_MOTION"] = "1"
        app.launchEnvironment["SIPPED_TEST_TRANSITION_PERFORMANCE"] = "1"
        app.launchEnvironment["SIPPED_TRANSITION_CONFIGURATION"] = configuredBuildDescription
        app.launchEnvironment["SIPPED_TRANSITION_GIT_SHA"] = configuredGitCommit
        return app
    }

    private func performRepresentativeRound(
        app: XCUIApplication,
        reportMarker: XCUIElement
    ) throws -> [RunReport] {
        var reports: [RunReport] = []

        reports.append(try perform(
            "root_to_stats",
            marker: reportMarker,
            action: { app.tabBars.buttons["Stats"].tap() }
        ))
        reports.append(try perform(
            "root_to_settings",
            marker: reportMarker,
            action: { app.tabBars.buttons["Settings"].tap() }
        ))
        reports.append(try perform(
            "root_to_fridge",
            marker: reportMarker,
            action: { app.tabBars.buttons["Fridge"].tap() }
        ))

        let brand = app.descendants(matching: .any)["fridge.brand.\(fixtureBrandID)"]
        XCTAssertTrue(brand.waitForExistence(timeout: 5))
        reports.append(try perform(
            "collection_push",
            marker: reportMarker,
            action: { brand.tap() }
        ))

        // The fixture title is unique and is the established production card action exercised by
        // CanDetailPhotoNavigationUITests. Tapping it avoids adding benchmark-only accessibility
        // structure to the Collection hierarchy whose frame cadence is being measured.
        let entry = app.staticTexts["Alpha Portrait"]
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        reports.append(try perform(
            "detail_push",
            marker: reportMarker,
            action: { entry.tap() }
        ))

        let photo = app.buttons["can-photo.open-viewer"]
        XCTAssertTrue(photo.waitForExistence(timeout: 8))
        reports.append(try perform(
            "photo_viewer_present",
            marker: reportMarker,
            action: { photo.tap() }
        ))

        let closeViewer = app.buttons["can-photo-viewer.close"]
        XCTAssertTrue(closeViewer.waitForExistence(timeout: 5))
        reports.append(try perform(
            "photo_viewer_dismiss",
            marker: reportMarker,
            action: { closeViewer.tap() }
        ))

        let detailBack = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(detailBack.waitForExistence(timeout: 5))
        reports.append(try perform(
            "detail_pop",
            marker: reportMarker,
            action: { detailBack.tap() }
        ))

        let collectionBack = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(collectionBack.waitForExistence(timeout: 5))
        reports.append(try perform(
            "collection_pop",
            marker: reportMarker,
            action: { collectionBack.tap() }
        ))

        let timeline = app.buttons["Open timeline"]
        XCTAssertTrue(timeline.waitForExistence(timeout: 8))
        reports.append(try perform(
            "timeline_sheet_present",
            marker: reportMarker,
            action: { timeline.tap() }
        ))

        let closeTimeline = app.buttons["Close"]
        XCTAssertTrue(closeTimeline.waitForExistence(timeout: 5))
        reports.append(try perform(
            "timeline_sheet_dismiss",
            marker: reportMarker,
            action: { closeTimeline.tap() }
        ))
        return reports
    }

    private func perform(
        _ expectedScenario: String,
        marker: XCUIElement,
        action: () -> Void
    ) throws -> RunReport {
        let previousValue = marker.value as? String ?? "pending"
        action()
        let changed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value != %@", previousValue),
            object: marker
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [changed], timeout: 12),
            .completed,
            "No completed app-clock report appeared for \(expectedScenario)."
        )
        let value = try XCTUnwrap(marker.value as? String)
        let report = try JSONDecoder().decode(RunReport.self, from: Data(value.utf8))
        XCTAssertEqual(report.schemaVersion, 1)
        XCTAssertEqual(report.scenario, expectedScenario)
        XCTAssertEqual(report.phases.actionDispatch.milliseconds, 0)
        XCTAssertGreaterThanOrEqual(report.frameAnalysis.frameCount, 2)
        return report
    }

    private func makeSummary(
        scenario: String,
        reports: [RunReport],
        warmUpCount: Int
    ) -> ScenarioSummary {
        let budget = budget(for: scenario)
        let first = reports.compactMap { $0.phases.firstMaterialFrame?.milliseconds }
        let motion = reports.compactMap { $0.phases.materialMotionEnd?.milliseconds }
        let interactive = reports.compactMap { $0.phases.interactiveReady?.milliseconds }
        let async = reports.compactMap { report -> Double? in
            guard report.phases.asyncContentComplete.status == "measured" else { return nil }
            return report.phases.asyncContentComplete.milliseconds
        }
        let decorative = reports.compactMap { report -> Double? in
            guard report.phases.decorativeAnimationComplete.status == "measured" else { return nil }
            return report.phases.decorativeAnimationComplete.milliseconds
        }
        var failures: [String] = []
        appendGateFailure(
            values: first,
            limit: budget.firstMaterialMilliseconds,
            name: "first_material_frame",
            to: &failures
        )
        appendGateFailure(
            values: motion,
            limit: budget.motionEndMilliseconds,
            name: "material_motion_end",
            to: &failures
        )
        appendGateFailure(
            values: interactive,
            limit: budget.interactiveMilliseconds,
            name: "interactive_ready",
            to: &failures
        )
        if let limit = budget.asyncMilliseconds {
            appendGateFailure(values: async, limit: limit, name: "async_content", to: &failures)
        }
        if let limit = budget.decorativeMilliseconds {
            appendGateFailure(
                values: decorative,
                limit: limit,
                name: "decorative_animation",
                to: &failures
            )
        }
        appendGateFailure(
            values: reports.map(\.frameAnalysis.maximumFrameIntervalMilliseconds),
            limit: budget.maximumFrameGapMilliseconds,
            name: "frame_cadence",
            to: &failures
        )
        if reports.first?.environment.motionBoundary == "system_transition_coordinator",
           reports.contains(where: { $0.frameAnalysis.materialMotionFrameCount == 0 }) {
            failures.append("missing_system_motion_frames")
        }

        return ScenarioSummary(
            scenario: scenario,
            sampleCount: reports.count,
            warmUpCount: warmUpCount,
            environment: reports[0].environment,
            budget: budget,
            firstMaterial: Distribution(first),
            materialMotionEnd: Distribution(motion),
            interactiveReady: Distribution(interactive),
            asyncContentComplete: async.isEmpty ? nil : Distribution(async),
            decorativeAnimationComplete: decorative.isEmpty ? nil : Distribution(decorative),
            maximumFrameGap: Distribution(
                reports.map(\.frameAnalysis.maximumFrameIntervalMilliseconds)
            ),
            maximumCallbackDelay: Distribution(
                reports.map(\.frameAnalysis.maximumCallbackDelayMilliseconds)
            ),
            estimatedMissedFrameOpportunities: Distribution(
                reports.map { Double($0.frameAnalysis.estimatedMissedFrameOpportunities) }
            ),
            gateFailures: failures
        )
    }

    private func appendGateFailure(
        values: [Double],
        limit: Double,
        name: String,
        to failures: inout [String]
    ) {
        guard values.count >= retainedSampleCount else {
            failures.append("missing_\(name)")
            return
        }
        let distribution = Distribution(values)
        let slowCount = values.filter { $0 > limit }.count
        let permittedSlowCount = max(Int(floor(Double(values.count) * 0.20)), 1)
        // Median plus a 20% slow-run allowance catches population regressions while retaining one
        // noisy result in p95/max evidence instead of turning one simulator frame into a failure.
        if distribution.median > limit || slowCount > permittedSlowCount {
            failures.append(name)
        }
    }

    private func budget(for scenario: String) -> ScenarioBudget {
        // Shared GitHub hosts have scheduler gaps that do not reproduce on the isolated local
        // simulator. Keep local cadence strict while still catching a hosted population above the
        // first clean runner's 331-435 ms band; one 4.2-second outlier remains tolerated.
        let maximumFrameGapMilliseconds = usesHostedCIBudgets ? 500.0 : 180.0
        return switch scenario {
        case "root_to_stats":
            ScenarioBudget(
                firstMaterialMilliseconds: 750,
                motionEndMilliseconds: 750,
                interactiveMilliseconds: 900,
                asyncMilliseconds: 1_500,
                decorativeMilliseconds: nil,
                maximumFrameGapMilliseconds: maximumFrameGapMilliseconds
            )
        case "collection_push":
            ScenarioBudget(
                firstMaterialMilliseconds: 850,
                motionEndMilliseconds: 1_100,
                interactiveMilliseconds: 1_400,
                asyncMilliseconds: 1_800,
                decorativeMilliseconds: nil,
                maximumFrameGapMilliseconds: maximumFrameGapMilliseconds
            )
        case "detail_push":
            ScenarioBudget(
                firstMaterialMilliseconds: 900,
                motionEndMilliseconds: 1_200,
                interactiveMilliseconds: 1_000,
                asyncMilliseconds: 2_000,
                decorativeMilliseconds: 1_800,
                maximumFrameGapMilliseconds: maximumFrameGapMilliseconds
            )
        case "timeline_sheet_present":
            ScenarioBudget(
                firstMaterialMilliseconds: 1_100,
                motionEndMilliseconds: 1_400,
                interactiveMilliseconds: 1_250,
                asyncMilliseconds: nil,
                decorativeMilliseconds: nil,
                maximumFrameGapMilliseconds: maximumFrameGapMilliseconds
            )
        case "photo_viewer_present":
            ScenarioBudget(
                firstMaterialMilliseconds: 650,
                motionEndMilliseconds: 1_000,
                interactiveMilliseconds: 750,
                asyncMilliseconds: 1_500,
                decorativeMilliseconds: nil,
                maximumFrameGapMilliseconds: maximumFrameGapMilliseconds
            )
        default:
            ScenarioBudget(
                firstMaterialMilliseconds: 750,
                motionEndMilliseconds: 1_100,
                interactiveMilliseconds: 900,
                asyncMilliseconds: nil,
                decorativeMilliseconds: nil,
                maximumFrameGapMilliseconds: maximumFrameGapMilliseconds
            )
        }
    }

    private func keepJSONAttachment<T: Encodable>(_ value: T, named name: String) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let attachment = XCTAttachment(
            data: try! encoder.encode(value),
            uniformTypeIdentifier: "public.json"
        )
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif
