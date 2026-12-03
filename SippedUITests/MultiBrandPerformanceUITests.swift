#if os(iOS)
import XCTest

// These existing performance journeys remain iOS-only. The issue #127 macOS harness overrides
// the UI-test target platform without compiling simulator-specific test behaviour on the Mac.
final class MultiBrandPerformanceUITests: XCTestCase {
    private struct ShareDestinationSample: Codable {
        let tapToFirstFrameMilliseconds: Double
        let preFrameRenderCount: Double
    }

    private struct CollectionTransitionSample: Codable {
        let tapToFirstFrameMilliseconds: Double
        let tapToResultsMilliseconds: Double
        let firstFrameToInteractiveMilliseconds: Double
    }

    private struct CollectionTransitionBudget {
        let tapToFirstFrameP95Milliseconds: Double
        let tapToInteractiveP95Milliseconds: Double
        let tapToResultsP95Milliseconds: Double
    }

    private struct StatsTransitionSample: Codable {
        let tapToFirstFrameMilliseconds: Double
        let firstFrameToInteractiveMilliseconds: Double
        let tapToAnalyticsMilliseconds: Double
    }

    private struct SettingsTaxonomyTransitionSample: Codable {
        let tapToFirstFrameMilliseconds: Double
        let firstFrameToInteractiveMilliseconds: Double
        let backToParentMilliseconds: Double
    }

    private struct SettingsTaxonomyTransitionBudget {
        let tapToFirstFrameP95Milliseconds: Double
        let tapToInteractiveP95Milliseconds: Double
        let backToParentP95Milliseconds: Double
    }

    private struct RealisticDistribution: Codable {
        let sampleCount: Int
        let medianMilliseconds: Double
        let p95Milliseconds: Double
        let minimumMilliseconds: Double
        let maximumMilliseconds: Double
        let rangeMilliseconds: Double
        let medianAbsoluteDeviationMilliseconds: Double
        let coefficientOfVariation: Double

        init(_ values: [Double]) {
            let sorted = values.sorted()
            sampleCount = sorted.count
            minimumMilliseconds = sorted.first ?? 0
            maximumMilliseconds = sorted.last ?? 0
            rangeMilliseconds = max(maximumMilliseconds - minimumMilliseconds, 0)
            guard !sorted.isEmpty else {
                medianMilliseconds = 0
                p95Milliseconds = 0
                medianAbsoluteDeviationMilliseconds = 0
                coefficientOfVariation = 0
                return
            }
            let middle = sorted.count / 2
            let median = sorted.count.isMultiple(of: 2)
                ? (sorted[middle - 1] + sorted[middle]) / 2
                : sorted[middle]
            medianMilliseconds = median
            let p95Index = min(
                Int(ceil(Double(sorted.count) * 0.95)) - 1,
                sorted.count - 1
            )
            p95Milliseconds = sorted[max(p95Index, 0)]
            let deviations = sorted.map { abs($0 - median) }.sorted()
            let deviationMiddle = deviations.count / 2
            medianAbsoluteDeviationMilliseconds = deviations.count.isMultiple(of: 2)
                ? (deviations[deviationMiddle - 1] + deviations[deviationMiddle]) / 2
                : deviations[deviationMiddle]
            let mean = sorted.reduce(0, +) / Double(sorted.count)
            let variance = sorted.reduce(0) { partial, value in
                partial + pow(value - mean, 2)
            } / Double(sorted.count)
            coefficientOfVariation = mean == 0 ? 0 : sqrt(variance) / mean
        }
    }

    private struct RealisticScaleSummary: Codable {
        let schemaVersion: Int
        let seed: Int
        let fixture: String
        let canCount: Int
        let configuration: String
        let operatingSystem: String
        let device: String
        let gitCommit: String
        let fixtureSetupMilliseconds: Double
        let populatedStoreLaunchMilliseconds: Double
        let warmLaunch: RealisticDistribution
        let warmLaunchAutomationObservation: RealisticDistribution
        let statsCold: StatsTransitionSample
        let statsWarmFirstFrame: RealisticDistribution
        let statsWarmInteractive: RealisticDistribution
        let statsWarmAnalytics: RealisticDistribution
        let collectionCold: CollectionTransitionSample
        let collectionWarmFirstFrame: RealisticDistribution
        let collectionWarmInteractive: RealisticDistribution
        let collectionWarmResults: RealisticDistribution
        let budgetResults: [RealisticBudgetResult]
    }

    private struct RealisticBudgetResult: Codable {
        let metric: String
        let statistic: String
        let actualMilliseconds: Double
        let budgetMilliseconds: Double
        let passed: Bool
    }

    private struct RealisticAccessibilitySummary: Codable {
        let schemaVersion: Int
        let configuration: String
        let fixture: String
        let stats: StatsTransitionSample
        let collection: CollectionTransitionSample
        let systemReduceMotionIsActive: Bool
    }

    // Fixed per-size ceilings preserve the accepted improvement while leaving modest simulator
    // variance. The directly comparable transition is selection through interactive content.
    private struct StatsTransitionBudget {
        let tapToFirstFrameP95Milliseconds: Double
        let firstFrameToInteractiveP95Milliseconds: Double
        let tapToInteractiveP95Milliseconds: Double
        let tapToAnalyticsP95Milliseconds: Double
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testWarmLaunchToVerifiedStoreReady() {
        let app = XCUIApplication()
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        // Isolate each run from older fixture schemas while reusing its verified store for all
        // timed launches. The first, untimed launch owns one-off migration and fixture setup.
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = UUID().uuidString

        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 20), app.debugDescription)
        app.terminate()

        let options = XCTMeasureOptions()
        options.invocationOptions = [.manuallyStart, .manuallyStop]
        measure(metrics: [XCTClockMetric()], options: options) {
            startMeasuring()
            app.launch()
            // The clock stops only after migration verification, RootView mounting and loading
            // overlay removal. Process responsiveness alone would time only the loading screen.
            XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 20), app.debugDescription)
            stopMeasuring()
            // Teardown happens outside the timing window so CoreSimulator process termination
            // cannot inflate the app's launch-to-ready measurement.
            app.terminate()
        }
    }

    func testSmallStatsTransitionTiming() throws {
        try measureStatsTransitions(fixture: "stats-performance-small")
    }

    func testMediumStatsTransitionTiming() throws {
        try measureStatsTransitions(fixture: "stats-performance-medium")
    }

    func testLargeStatsTransitionTiming() throws {
        try measureStatsTransitions(fixture: "stats-performance-large")
    }

    func testSingleRecordCollectionTransitionTiming() throws {
        try measureCollectionTransitions(fixture: "collection-performance-1")
    }

    func testHundredRecordCollectionTransitionTiming() throws {
        try measureCollectionTransitions(fixture: "collection-performance-100")
    }

    func testThousandRecordCollectionTransitionTiming() throws {
        try measureCollectionTransitions(fixture: "collection-performance-1000")
    }

    func testFirstBrandVisitHasResultsBeforeItsFirstFrame() throws {
        let app = collectionPerformanceApplication(fixture: "collection-performance-photo-heavy")
        app.launchEnvironment["SIPPED_TEST_THEME_TRANSITIONS"] = "1"
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 60))
        // Exercise both a photo-heavy collection and a different, empty brand without warming
        // either destination through an earlier visit. Both must begin with their real content.
        for brandID in [
            "11111111-1111-4111-8111-111111111111",
            "22222222-2222-4222-8222-222222222222"
        ] {
            let brand = app.descendants(matching: .any)["fridge.brand.\(brandID)"]
            XCTAssertTrue(brand.waitForExistence(timeout: 10))
            let sample = measureOneCollectionTransition(app: app, brandButton: brand)
            print("SIPPED_PRELOADED_FIRST_VISIT \(brandID) \(try jsonString(sample))")
            XCTAssertLessThanOrEqual(sample.tapToResultsMilliseconds, sample.tapToFirstFrameMilliseconds)
            XCTAssertFalse(app.staticTexts["Loading collection…"].exists)
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "Prepared first visit \(brandID)"
            screenshot.lifetime = .keepAlways
            add(screenshot)
            leaveCollection(app: app, brandButton: brand)
        }
    }

    func testPhotoHeavyCollectionTransitionTiming() throws {
        try measureCollectionTransitions(fixture: "collection-performance-photo-heavy")
    }

    func testRealisticOneRecordTransitionAndLaunchBaseline() throws {
        try recordRealisticScale(canCount: 1)
    }

    func testRealisticHundredRecordTransitionAndLaunchBaseline() throws {
        try recordRealisticScale(canCount: 100)
    }

    func testRealisticThousandRecordTransitionAndLaunchBaseline() throws {
        try recordRealisticScale(canCount: 1_000)
    }

    func testRealisticUpperBoundTransitionAndLaunchBaseline() throws {
        try recordRealisticScale(canCount: 5_000)
    }

    func testRealisticThousandRecordAccessibilityXXXLTransitions() throws {
        try measureRealisticAccessibilityTransitions(
            configuration: "accessibility-xxxl",
            preferredContentSizeCategory: "UICTContentSizeCategoryAccessibilityXXXL",
            requiresSystemReduceMotion: false
        )
    }

    func testRealisticThousandRecordSystemReduceMotionTransitions() throws {
        try measureRealisticAccessibilityTransitions(
            configuration: "system-reduce-motion",
            preferredContentSizeCategory: nil,
            requiresSystemReduceMotion: true
        )
    }

    private func recordRealisticScale(canCount: Int) throws {
        let summary = try measureRealisticScale(canCount: canCount)
        // Each test emits one self-contained JSON report, so local/device runs can select a scale
        // independently while a full matrix retains the same schema for straightforward merging.
        let attachment = XCTAttachment(
            data: try JSONEncoder().encode(summary),
            uniformTypeIdentifier: "public.json"
        )
        attachment.name = "issue-198-realistic-\(canCount)-transition-baseline.json"
        attachment.lifetime = .keepAlways
        add(attachment)
        // Preserve every measured distribution even when a gate fails; the limits and failure
        // condition are unchanged, but a failed run now remains useful for diagnosis.
        XCTAssertTrue(
            summary.budgetResults.allSatisfy(\.passed),
            "Realistic performance budget failure: \(summary.budgetResults.filter { !$0.passed })"
        )
    }

    func testLargeSettingsTaxonomyTransitionTiming() throws {
        let app = settingsTaxonomyPerformanceApplication(fixture: "stats-performance-large")
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 60))
        let settingsTab = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 10))
        settingsTab.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))

        let missingDataEntry = app.buttons["settings.missing-data.open"]
        scrollToHittable(missingDataEntry, in: app)
        let missingDataResult = try measureSettingsTaxonomyRounds(
            app: app,
            fixture: "stats-performance-large",
            entry: missingDataEntry,
            destinationName: "missing-data",
            navigationTitle: "Missing Data",
            parentTitle: "Settings",
            pageIdentifier: "settings.page.missing-data",
            retainedSampleCount: 20,
            budget: SettingsTaxonomyTransitionBudget(
                tapToFirstFrameP95Milliseconds: 400,
                tapToInteractiveP95Milliseconds: 500,
                backToParentP95Milliseconds: 1_500
            )
        )

        // Re-enter once without counting the parent push so Image receives 20 equivalent samples
        // from the already-rendered Missing Data page, matching the audited route boundary.
        missingDataEntry.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["settings.page.missing-data"]
                .waitForExistence(timeout: 10)
        )
        _ = waitForPerformanceValue(
            app.descendants(matching: .any)[
                "settings.transition.missing-data.interactive-frame"
            ],
            timeout: 20
        )
        let imageEntry = app.buttons["settings.missing-data.image"]
        XCTAssertTrue(imageEntry.waitForExistence(timeout: 10))
        let imageResult = try measureSettingsTaxonomyRounds(
            app: app,
            fixture: "stats-performance-large",
            entry: imageEntry,
            destinationName: "missing-image",
            navigationTitle: "Image",
            parentTitle: "Missing Data",
            pageIdentifier: "settings.page.missing-data.image",
            retainedSampleCount: 20,
            budget: SettingsTaxonomyTransitionBudget(
                tapToFirstFrameP95Milliseconds: 350,
                tapToInteractiveP95Milliseconds: 425,
                backToParentP95Milliseconds: 1_500
            )
        )

        let settingsBack = app.navigationBars["Missing Data"].buttons["Settings"]
        XCTAssertTrue(settingsBack.waitForExistence(timeout: 5))
        settingsBack.tap()
        XCTAssertTrue(missingDataEntry.waitForExistence(timeout: 10))

        let tagsEntry = app.buttons["settings.tags.open"]
        scrollToHittable(tagsEntry, in: app)
        let tagsResult = try measureSettingsTaxonomyRounds(
            app: app,
            fixture: "stats-performance-large",
            entry: tagsEntry,
            destinationName: "tags",
            navigationTitle: "Tags",
            parentTitle: "Settings",
            pageIdentifier: "settings.page.tags",
            retainedSampleCount: 20,
            budget: SettingsTaxonomyTransitionBudget(
                tapToFirstFrameP95Milliseconds: 450,
                tapToInteractiveP95Milliseconds: 550,
                backToParentP95Milliseconds: 1_500
            )
        )

        // One aggregate attachment makes the three route reports easy to retain beside the
        // individual 20-sample JSON payloads emitted by measureSettingsTaxonomyRounds.
        let aggregate = [
            "missing_data": missingDataResult,
            "missing_image": imageResult,
            "tags": tagsResult,
        ]
        let attachment = XCTAttachment(
            data: try JSONSerialization.data(withJSONObject: aggregate, options: [.sortedKeys]),
            uniformTypeIdentifier: "public.json"
        )
        attachment.name = "settings-taxonomy-large-transition-summary.json"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testRealisticUpperBoundSettingsTaxonomyBaseline() throws {
        let app = settingsTaxonomyPerformanceApplication(
            fixture: "realistic-performance-5000"
        )
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 180))
        let settingsTab = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 10))
        settingsTab.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))

        let missingDataEntry = app.buttons["settings.missing-data.open"]
        scrollToHittable(missingDataEntry, in: app)
        let missingData = try measureSettingsTaxonomyRounds(
            app: app,
            fixture: "realistic-performance-5000",
            entry: missingDataEntry,
            destinationName: "missing-data",
            navigationTitle: "Missing Data",
            parentTitle: "Settings",
            pageIdentifier: "settings.page.missing-data",
            retainedSampleCount: 5,
            budget: SettingsTaxonomyTransitionBudget(
                tapToFirstFrameP95Milliseconds: 400,
                tapToInteractiveP95Milliseconds: 500,
                backToParentP95Milliseconds: 1_500
            )
        )

        let tagsEntry = app.buttons["settings.tags.open"]
        scrollToHittable(tagsEntry, in: app)
        let tags = try measureSettingsTaxonomyRounds(
            app: app,
            fixture: "realistic-performance-5000",
            entry: tagsEntry,
            destinationName: "tags",
            navigationTitle: "Tags",
            parentTitle: "Settings",
            pageIdentifier: "settings.page.tags",
            retainedSampleCount: 5,
            budget: SettingsTaxonomyTransitionBudget(
                tapToFirstFrameP95Milliseconds: 450,
                tapToInteractiveP95Milliseconds: 550,
                backToParentP95Milliseconds: 1_500
            )
        )

        let attachment = XCTAttachment(
            data: try JSONSerialization.data(
                withJSONObject: ["missing_data": missingData, "tags": tags],
                options: [.sortedKeys]
            ),
            uniformTypeIdentifier: "public.json"
        )
        attachment.name = "issue-198-realistic-5000-settings-taxonomy-baseline.json"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testPhotoHeavyCollectionTransitionHitches() throws {
        #if targetEnvironment(simulator)
        // Xcode 26.6 does not export XCTHitchMetric results from the iOS 26.5 Simulator, so this
        // gate is explicitly physical-device-only rather than treating an empty metric as zero.
        throw XCTSkip("Collection hitch measurement requires a connected physical iPhone.")
        #else
        guard #available(iOS 26.0, *) else {
            throw XCTSkip("XCTHitchMetric requires iOS 26 or later.")
        }
        let app = collectionPerformanceApplication(fixture: "collection-performance-photo-heavy")
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 60))
        let brandButton = app.descendants(matching: .any)[
            "fridge.brand.11111111-1111-4111-8111-111111111111"
        ]
        XCTAssertTrue(brandButton.waitForExistence(timeout: 10))

        // Prime the retained snapshots and result cache before five equivalent warm entries. The
        // measurement owns only the Collection push; returning to Fridge occurs outside its window.
        _ = measureOneCollectionTransition(app: app, brandButton: brandButton)
        leaveCollection(app: app, brandButton: brandButton)
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        options.invocationOptions = [.manuallyStart, .manuallyStop]
        measure(metrics: [XCTHitchMetric(application: app)], options: options) {
            startMeasuring()
            _ = measureOneCollectionTransition(app: app, brandButton: brandButton)
            stopMeasuring()
            leaveCollection(app: app, brandButton: brandButton)
        }
        #endif
    }

    func testYearReviewDefersShareRenderingUntilAfterFirstFrame() throws {
        try measureShareDestination(.yearReview)
    }

    func testSillyStatsDefersShareRenderingUntilAfterFirstFrame() throws {
        try measureShareDestination(.sillyStats)
    }

    func testStatsDefersDeepCardsUntilTheyApproachTheViewport() {
        let app = statsPerformanceApplication(fixture: "stats-performance-small")
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 30))
        let statsButton = app.tabBars.buttons["Stats"]
        XCTAssertTrue(statsButton.waitForExistence(timeout: 5))

        _ = measureOneStatsTransition(app: app, statsButton: statsButton)
        let deepCard = app.buttons["Cans per Flavour"]
        // Marker polling spans several rendered frames. The deep card must still be absent until
        // LazyVStack requests its deferred body near the real viewport; knowing every stable row ID
        // up front must not eagerly construct the chart while the top of Stats remains visible.
        XCTAssertFalse(deepCard.exists)
        for _ in 0..<12 where !deepCard.exists || !deepCard.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(deepCard.waitForExistence(timeout: 5))
        XCTAssertTrue(deepCard.isHittable)
    }

    func testLargeStatsTransitionHitches() throws {
        #if targetEnvironment(simulator)
        // Xcode 26.6 exports no XCTHitchMetric measurements on the iOS 26.5 Simulator,
        // and Instruments reports that Animation Hitches is unsupported there. Skipping
        // explicitly prevents an empty metric result from being mistaken for a clean trace.
        throw XCTSkip("Stats hitch measurement requires a connected physical iPhone.")
        #else
        guard #available(iOS 26.0, *) else {
            throw XCTSkip("XCTHitchMetric requires iOS 26 or later.")
        }
        let app = statsPerformanceApplication(fixture: "stats-performance-large")
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 30))
        let statsButton = app.tabBars.buttons["Stats"]
        let fridgeButton = app.tabBars.buttons["Fridge"]
        XCTAssertTrue(statsButton.waitForExistence(timeout: 5))

        // Prime the deterministic 1,000-record cache before measuring five equivalent warm
        // transitions. XCTest reports hitch count, total hitch time, and hitch time ratio.
        _ = measureOneStatsTransition(app: app, statsButton: statsButton)
        leaveStats(app: app, fridgeButton: fridgeButton)
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        options.invocationOptions = [.manuallyStart, .manuallyStop]
        measure(metrics: [XCTHitchMetric(application: app)], options: options) {
            // The issue #189 metric owns only the Fridge-to-Stats transition. A directional control
            // proved that measuring the reset conflated Stats with a separate Fridge remount cost,
            // so restore Fridge only after stopping this iteration's hardware measurement.
            startMeasuring()
            _ = measureOneStatsTransition(app: app, statsButton: statsButton)
            stopMeasuring()
            leaveStats(app: app, fridgeButton: fridgeButton)
        }
        #endif
    }

    private func measureStatsTransitions(fixture: String) throws {
        let app = statsPerformanceApplication(fixture: fixture)
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 30))

        let statsButton = app.tabBars.buttons["Stats"]
        let fridgeButton = app.tabBars.buttons["Fridge"]
        XCTAssertTrue(statsButton.waitForExistence(timeout: 5))

        // Fixture creation and the first cold calculation are recorded separately and completed
        // before the two warm-ups, so re-entry samples measure cache reuse rather than setup work.
        let cold = measureOneStatsTransition(app: app, statsButton: statsButton)
        leaveStats(app: app, fridgeButton: fridgeButton)
        for _ in 0..<2 {
            _ = measureOneStatsTransition(app: app, statsButton: statsButton)
            leaveStats(app: app, fridgeButton: fridgeButton)
        }

        var samples: [StatsTransitionSample] = []
        samples.reserveCapacity(20)
        for _ in 0..<20 {
            samples.append(measureOneStatsTransition(app: app, statsButton: statsButton))
            leaveStats(app: app, fridgeButton: fridgeButton)
        }

        let firstFrameP95 = percentile(samples.map(\.tapToFirstFrameMilliseconds), 0.95)
        let interactiveP95 = percentile(samples.map(\.firstFrameToInteractiveMilliseconds), 0.95)
        let selectionToInteractive = samples.map {
            $0.tapToFirstFrameMilliseconds + $0.firstFrameToInteractiveMilliseconds
        }
        let selectionToInteractiveP95 = percentile(selectionToInteractive, 0.95)
        let analyticsP95 = percentile(samples.map(\.tapToAnalyticsMilliseconds), 0.95)
        let summary = [
            "fixture": fixture,
            "cold": try jsonString(cold),
            "first_frame_p50_ms": formatted(percentile(samples.map(\.tapToFirstFrameMilliseconds), 0.50)),
            "first_frame_p95_ms": formatted(firstFrameP95),
            "interactive_p50_ms": formatted(percentile(samples.map(\.firstFrameToInteractiveMilliseconds), 0.50)),
            "interactive_p95_ms": formatted(interactiveP95),
            "selection_to_interactive_p50_ms": formatted(percentile(selectionToInteractive, 0.50)),
            "selection_to_interactive_p95_ms": formatted(selectionToInteractiveP95),
            "analytics_p50_ms": formatted(percentile(samples.map(\.tapToAnalyticsMilliseconds), 0.50)),
            "analytics_p95_ms": formatted(analyticsP95),
            "analytics_max_ms": formatted(samples.map(\.tapToAnalyticsMilliseconds).max() ?? 0),
        ]
        print("SIPPED_STATS_UI_TIMING \(summary)")

        let attachment = XCTAttachment(
            data: try JSONEncoder().encode(samples),
            uniformTypeIdentifier: "public.json"
        )
        attachment.name = "\(fixture)-20-warm-reentry-samples.json"
        attachment.lifetime = .keepAlways
        add(attachment)

        let budget = transitionBudget(for: fixture)
        XCTAssertLessThan(firstFrameP95, budget.tapToFirstFrameP95Milliseconds)
        XCTAssertLessThan(
            interactiveP95,
            budget.firstFrameToInteractiveP95Milliseconds
        )
        XCTAssertLessThan(selectionToInteractiveP95, budget.tapToInteractiveP95Milliseconds)
        XCTAssertLessThan(analyticsP95, budget.tapToAnalyticsP95Milliseconds)
    }

    private func measureCollectionTransitions(fixture: String) throws {
        let app = collectionPerformanceApplication(fixture: fixture)
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 60))
        let brandButton = app.descendants(matching: .any)[
            "fridge.brand.11111111-1111-4111-8111-111111111111"
        ]
        XCTAssertTrue(brandButton.waitForExistence(timeout: 10))

        // The first capture records cold snapshot construction. Two untimed warm-ups then prove
        // the Fridge-owned snapshot and actor result caches survive destination destruction.
        let cold = measureOneCollectionTransition(app: app, brandButton: brandButton)
        leaveCollection(app: app, brandButton: brandButton)
        for _ in 0..<2 {
            _ = measureOneCollectionTransition(app: app, brandButton: brandButton)
            leaveCollection(app: app, brandButton: brandButton)
        }

        var samples: [CollectionTransitionSample] = []
        samples.reserveCapacity(20)
        for _ in 0..<20 {
            samples.append(measureOneCollectionTransition(app: app, brandButton: brandButton))
            leaveCollection(app: app, brandButton: brandButton)
        }

        let firstFrameP95 = percentile(samples.map(\.tapToFirstFrameMilliseconds), 0.95)
        let tapToInteractive = samples.map {
            $0.tapToFirstFrameMilliseconds + $0.firstFrameToInteractiveMilliseconds
        }
        let tapToInteractiveP95 = percentile(tapToInteractive, 0.95)
        let resultsP95 = percentile(samples.map(\.tapToResultsMilliseconds), 0.95)
        let summary = [
            "fixture": fixture,
            "cold": try jsonString(cold),
            "first_frame_p50_ms": formatted(percentile(samples.map(\.tapToFirstFrameMilliseconds), 0.50)),
            "first_frame_p95_ms": formatted(firstFrameP95),
            "selection_to_interactive_p50_ms": formatted(percentile(tapToInteractive, 0.50)),
            "selection_to_interactive_p95_ms": formatted(tapToInteractiveP95),
            "results_p50_ms": formatted(percentile(samples.map(\.tapToResultsMilliseconds), 0.50)),
            "results_p95_ms": formatted(resultsP95),
        ]
        print("SIPPED_COLLECTION_UI_TIMING \(summary)")

        let attachment = XCTAttachment(
            data: try JSONEncoder().encode(samples),
            uniformTypeIdentifier: "public.json"
        )
        attachment.name = "\(fixture)-20-warm-reentry-samples.json"
        attachment.lifetime = .keepAlways
        add(attachment)

        let budget = collectionTransitionBudget(for: fixture)
        XCTAssertLessThan(firstFrameP95, budget.tapToFirstFrameP95Milliseconds)
        XCTAssertLessThan(tapToInteractiveP95, budget.tapToInteractiveP95Milliseconds)
        XCTAssertLessThan(resultsP95, budget.tapToResultsP95Milliseconds)
    }

    private func measureRealisticAccessibilityTransitions(
        configuration: String,
        preferredContentSizeCategory: String?,
        requiresSystemReduceMotion: Bool
    ) throws {
        let fixture = "realistic-performance-1000"
        let app = XCUIApplication()
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] =
            "issue-198-\(configuration)-\(UUID().uuidString)"
        app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = fixture
        app.launchEnvironment["SIPPED_TEST_REDUCE_BACKGROUND_MOTION"] = "1"
        if let preferredContentSizeCategory {
            // UIKit consumes this launch default before SwiftUI builds its first material frame.
            app.launchArguments += [
                "-UIPreferredContentSizeCategoryName",
                preferredContentSizeCategory,
            ]
        }
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 180))
        let reduceMotionMarker = app.staticTexts["sipped.accessibility.reduce-motion"]
        XCTAssertTrue(reduceMotionMarker.waitForExistence(timeout: 10))
        if requiresSystemReduceMotion {
            XCTAssertEqual(reduceMotionMarker.label, "Reduce Motion active")
        }

        let statsButton = app.tabBars.buttons["Stats"]
        let fridgeButton = app.tabBars.buttons["Fridge"]
        XCTAssertTrue(statsButton.waitForExistence(timeout: 10))
        // One unretained pass warms derived caches; the retained pass measures layout under the
        // selected accessibility environment without fixture generation or cold compilation work.
        _ = measureOneStatsTransition(app: app, statsButton: statsButton)
        leaveStats(app: app, fridgeButton: fridgeButton)
        let stats = measureOneStatsTransition(app: app, statsButton: statsButton)
        leaveStats(app: app, fridgeButton: fridgeButton)

        let brandButton = app.descendants(matching: .any)[
            "fridge.brand.11111111-1111-4111-8111-111111111111"
        ]
        XCTAssertTrue(brandButton.waitForExistence(timeout: 10))
        _ = measureOneCollectionTransition(app: app, brandButton: brandButton)
        leaveCollection(app: app, brandButton: brandButton)
        let collection = measureOneCollectionTransition(app: app, brandButton: brandButton)

        XCTAssertLessThanOrEqual(stats.tapToFirstFrameMilliseconds, 400)
        XCTAssertLessThanOrEqual(
            stats.tapToFirstFrameMilliseconds + stats.firstFrameToInteractiveMilliseconds,
            400
        )
        XCTAssertLessThanOrEqual(stats.tapToAnalyticsMilliseconds, 350)
        XCTAssertLessThanOrEqual(collection.tapToFirstFrameMilliseconds, 300)
        XCTAssertLessThanOrEqual(
            collection.tapToFirstFrameMilliseconds
                + collection.firstFrameToInteractiveMilliseconds,
            750
        )
        XCTAssertLessThanOrEqual(collection.tapToResultsMilliseconds, 700)

        let summary = RealisticAccessibilitySummary(
            schemaVersion: 1,
            configuration: configuration,
            fixture: fixture,
            stats: stats,
            collection: collection,
            systemReduceMotionIsActive: reduceMotionMarker.label == "Reduce Motion active"
        )
        let attachment = XCTAttachment(
            data: try JSONEncoder().encode(summary),
            uniformTypeIdentifier: "public.json"
        )
        attachment.name = "issue-198-\(configuration)-transitions.json"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func measureRealisticScale(canCount: Int) throws -> RealisticScaleSummary {
        let fixture = "realistic-performance-\(canCount)"
        let app = XCUIApplication()
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] =
            "issue-198-\(canCount)-\(UUID().uuidString)"
        app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = fixture
        app.launchEnvironment["SIPPED_TEST_REDUCE_BACKGROUND_MOTION"] = "1"

        // Fixture creation is setup evidence, never a launch regression sample. Terminating after
        // seeding also guarantees the next Stats and Collection entries start with process-cold
        // derived caches while reading the already-populated durable store.
        let setupStartedAt = ProcessInfo.processInfo.systemUptime
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 180))
        let fixtureSetupMilliseconds = (
            ProcessInfo.processInfo.systemUptime - setupStartedAt
        ) * 1_000
        app.terminate()

        let populatedLaunchStartedAt = ProcessInfo.processInfo.systemUptime
        app.launchEnvironment["SIPPED_TEST_LAUNCH_STARTED_AT"] = String(
            populatedLaunchStartedAt
        )
        app.launch()
        let readyMarker = app.otherElements["sipped.ready"]
        XCTAssertTrue(readyMarker.waitForExistence(timeout: 60))
        let populatedStoreLaunchMilliseconds = try numericValue(readyMarker)

        let statsButton = app.tabBars.buttons["Stats"]
        let fridgeButton = app.tabBars.buttons["Fridge"]
        XCTAssertTrue(statsButton.waitForExistence(timeout: 10))
        let statsCold = measureOneStatsTransition(app: app, statsButton: statsButton)
        leaveStats(app: app, fridgeButton: fridgeButton)
        _ = measureOneStatsTransition(app: app, statsButton: statsButton)
        leaveStats(app: app, fridgeButton: fridgeButton)
        var statsWarm: [StatsTransitionSample] = []
        for _ in 0..<5 {
            statsWarm.append(measureOneStatsTransition(app: app, statsButton: statsButton))
            leaveStats(app: app, fridgeButton: fridgeButton)
        }

        let brandButton = app.descendants(matching: .any)[
            "fridge.brand.11111111-1111-4111-8111-111111111111"
        ]
        XCTAssertTrue(brandButton.waitForExistence(timeout: 10))
        let collectionCold = measureOneCollectionTransition(
            app: app,
            brandButton: brandButton
        )
        leaveCollection(app: app, brandButton: brandButton)
        _ = measureOneCollectionTransition(app: app, brandButton: brandButton)
        leaveCollection(app: app, brandButton: brandButton)
        var collectionWarm: [CollectionTransitionSample] = []
        for _ in 0..<5 {
            collectionWarm.append(measureOneCollectionTransition(
                app: app,
                brandButton: brandButton
            ))
            leaveCollection(app: app, brandButton: brandButton)
        }
        app.terminate()

        // One unretained launch warms process/filesystem state after the navigation population.
        // Five subsequent app-clock samples use the exact #197 pre-launch-to-ready boundary.
        app.launchEnvironment["SIPPED_TEST_LAUNCH_STARTED_AT"] = String(
            ProcessInfo.processInfo.systemUptime
        )
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 60))
        app.terminate()
        var warmLaunch: [Double] = []
        var warmLaunchAutomation: [Double] = []
        for _ in 0..<5 {
            let startedAt = ProcessInfo.processInfo.systemUptime
            app.launchEnvironment["SIPPED_TEST_LAUNCH_STARTED_AT"] = String(startedAt)
            app.launch()
            let marker = app.otherElements["sipped.ready"]
            XCTAssertTrue(marker.waitForExistence(timeout: 60))
            warmLaunch.append(try numericValue(marker))
            warmLaunchAutomation.append(
                (ProcessInfo.processInfo.systemUptime - startedAt) * 1_000
            )
            app.terminate()
        }

        let environment = ProcessInfo.processInfo.environment
        let deviceName = environment["SIMULATOR_DEVICE_NAME"]
            ?? environment["SIPPED_VALIDATION_DEVICE"]
            ?? "Physical iPhone"
        let deviceModel = environment["SIMULATOR_MODEL_IDENTIFIER"] ?? "device"
        let warmLaunchDistribution = RealisticDistribution(warmLaunch)
        let statsWarmFirstFrame = RealisticDistribution(
            statsWarm.map(\.tapToFirstFrameMilliseconds)
        )
        let statsWarmInteractive = RealisticDistribution(statsWarm.map {
            $0.tapToFirstFrameMilliseconds + $0.firstFrameToInteractiveMilliseconds
        })
        let statsWarmAnalytics = RealisticDistribution(
            statsWarm.map(\.tapToAnalyticsMilliseconds)
        )
        let collectionWarmFirstFrame = RealisticDistribution(
            collectionWarm.map(\.tapToFirstFrameMilliseconds)
        )
        let collectionWarmInteractive = RealisticDistribution(collectionWarm.map {
            $0.tapToFirstFrameMilliseconds + $0.firstFrameToInteractiveMilliseconds
        })
        let collectionWarmResults = RealisticDistribution(
            collectionWarm.map(\.tapToResultsMilliseconds)
        )
        let budgetResults = realisticBudgetResults(
            canCount: canCount,
            warmLaunch: warmLaunchDistribution,
            statsFirstFrame: statsWarmFirstFrame,
            statsInteractive: statsWarmInteractive,
            statsAnalytics: statsWarmAnalytics,
            collectionFirstFrame: collectionWarmFirstFrame,
            collectionInteractive: collectionWarmInteractive,
            collectionResults: collectionWarmResults
        )
        return RealisticScaleSummary(
            schemaVersion: 2,
            seed: 0x0198_2026,
            fixture: fixture,
            canCount: canCount,
            configuration: environment["SIPPED_VALIDATION_CONFIGURATION"]
                ?? compiledValidationConfiguration(environment: environment),
            operatingSystem: ProcessInfo.processInfo.operatingSystemVersionString,
            device: "\(deviceName) (\(deviceModel))",
            gitCommit: environment["SIPPED_VALIDATION_GIT_SHA"] ?? "working-tree",
            fixtureSetupMilliseconds: fixtureSetupMilliseconds,
            populatedStoreLaunchMilliseconds: populatedStoreLaunchMilliseconds,
            warmLaunch: warmLaunchDistribution,
            warmLaunchAutomationObservation: RealisticDistribution(warmLaunchAutomation),
            statsCold: statsCold,
            statsWarmFirstFrame: statsWarmFirstFrame,
            statsWarmInteractive: statsWarmInteractive,
            statsWarmAnalytics: statsWarmAnalytics,
            collectionCold: collectionCold,
            collectionWarmFirstFrame: collectionWarmFirstFrame,
            collectionWarmInteractive: collectionWarmInteractive,
            collectionWarmResults: collectionWarmResults,
            budgetResults: budgetResults
        )
    }

    private func compiledValidationConfiguration(
        environment: [String: String]
    ) -> String {
        #if DEBUG
        return "Debug simulator"
        #else
        // Release UI tests compile without DEBUG. Simulator metadata remains available in the
        // test process, while a signed physical run records the distinct device configuration.
        return environment["SIMULATOR_DEVICE_NAME"] == nil
            ? "Release physical device"
            : "Release simulator"
        #endif
    }

    private func realisticBudgetResults(
        canCount: Int,
        warmLaunch: RealisticDistribution,
        statsFirstFrame: RealisticDistribution,
        statsInteractive: RealisticDistribution,
        statsAnalytics: RealisticDistribution,
        collectionFirstFrame: RealisticDistribution,
        collectionInteractive: RealisticDistribution,
        collectionResults: RealisticDistribution
    ) -> [RealisticBudgetResult] {
        let statsBudget: StatsTransitionBudget = switch canCount {
        case 1:
            transitionBudget(for: "stats-performance-small")
        case 100:
            transitionBudget(for: "stats-performance-medium")
        default:
            transitionBudget(for: "stats-performance-large")
        }
        let collectionBudget: CollectionTransitionBudget = if canCount >= 5_000 {
            // The upper bound reuses #197's accepted Collection phase ceilings because #190's
            // previous dataset matrix stopped at 1,000 records.
            CollectionTransitionBudget(
                tapToFirstFrameP95Milliseconds: 850,
                tapToInteractiveP95Milliseconds: 1_400,
                tapToResultsP95Milliseconds: 1_800
            )
        } else {
            collectionTransitionBudget(for: "collection-performance-\(canCount)")
        }

        return [
            budgetResult(
                metric: "warm_launch",
                statistic: "median",
                actual: warmLaunch.medianMilliseconds,
                budget: 5_000
            ),
            budgetResult(
                metric: "warm_launch_severe_tail",
                statistic: "maximum",
                actual: warmLaunch.maximumMilliseconds,
                budget: 7_500
            ),
            budgetResult(
                metric: "stats_first_frame",
                statistic: "p95",
                actual: statsFirstFrame.p95Milliseconds,
                budget: statsBudget.tapToFirstFrameP95Milliseconds
            ),
            budgetResult(
                metric: "stats_interactive",
                statistic: "p95",
                actual: statsInteractive.p95Milliseconds,
                budget: statsBudget.tapToInteractiveP95Milliseconds
            ),
            budgetResult(
                metric: "stats_analytics",
                statistic: "p95",
                actual: statsAnalytics.p95Milliseconds,
                budget: statsBudget.tapToAnalyticsP95Milliseconds
            ),
            budgetResult(
                metric: "collection_first_frame",
                statistic: "p95",
                actual: collectionFirstFrame.p95Milliseconds,
                budget: collectionBudget.tapToFirstFrameP95Milliseconds
            ),
            budgetResult(
                metric: "collection_interactive",
                statistic: "p95",
                actual: collectionInteractive.p95Milliseconds,
                budget: collectionBudget.tapToInteractiveP95Milliseconds
            ),
            budgetResult(
                metric: "collection_results",
                statistic: "p95",
                actual: collectionResults.p95Milliseconds,
                budget: collectionBudget.tapToResultsP95Milliseconds
            ),
        ]
    }

    private func budgetResult(
        metric: String,
        statistic: String,
        actual: Double,
        budget: Double
    ) -> RealisticBudgetResult {
        RealisticBudgetResult(
            metric: metric,
            statistic: statistic,
            actualMilliseconds: actual,
            budgetMilliseconds: budget,
            passed: actual <= budget
        )
    }

    private func numericValue(_ element: XCUIElement) throws -> Double {
        let rawValue = try XCTUnwrap(element.value as? String)
        let value = try XCTUnwrap(Double(rawValue))
        XCTAssertTrue(value.isFinite, "Invalid app-clock value: \(rawValue)")
        return value
    }

    private func measureSettingsTaxonomyRounds(
        app: XCUIApplication,
        fixture: String,
        entry: XCUIElement,
        destinationName: String,
        navigationTitle: String,
        parentTitle: String,
        pageIdentifier: String,
        retainedSampleCount: Int,
        budget: SettingsTaxonomyTransitionBudget?
    ) throws -> [String: String] {
        // Record the first destination construction separately, then exclude two warm-ups from the
        // configured retained distribution used by the earlier Stats and Collection audits.
        let cold = measureOneSettingsTaxonomyRound(
            app: app,
            entry: entry,
            destinationName: destinationName,
            navigationTitle: navigationTitle,
            parentTitle: parentTitle,
            pageIdentifier: pageIdentifier
        )
        for _ in 0..<2 {
            _ = measureOneSettingsTaxonomyRound(
                app: app,
                entry: entry,
                destinationName: destinationName,
                navigationTitle: navigationTitle,
                parentTitle: parentTitle,
                pageIdentifier: pageIdentifier
            )
        }

        var samples: [SettingsTaxonomyTransitionSample] = []
        samples.reserveCapacity(retainedSampleCount)
        for _ in 0..<retainedSampleCount {
            samples.append(measureOneSettingsTaxonomyRound(
                app: app,
                entry: entry,
                destinationName: destinationName,
                navigationTitle: navigationTitle,
                parentTitle: parentTitle,
                pageIdentifier: pageIdentifier
            ))
        }

        let firstFrameValues = samples.map(\.tapToFirstFrameMilliseconds)
        let tapToInteractiveValues = samples.map {
            $0.tapToFirstFrameMilliseconds + $0.firstFrameToInteractiveMilliseconds
        }
        let backValues = samples.map(\.backToParentMilliseconds)
        let summary = [
            "destination": destinationName,
            "fixture": fixture,
            "cold": try jsonString(cold),
            "first_frame_p50_ms": formatted(percentile(firstFrameValues, 0.50)),
            "first_frame_p95_ms": formatted(percentile(firstFrameValues, 0.95)),
            "selection_to_interactive_p50_ms": formatted(
                percentile(tapToInteractiveValues, 0.50)
            ),
            "selection_to_interactive_p95_ms": formatted(
                percentile(tapToInteractiveValues, 0.95)
            ),
            "back_to_parent_p50_ms": formatted(percentile(backValues, 0.50)),
            "back_to_parent_p95_ms": formatted(percentile(backValues, 0.95)),
        ]
        print("SIPPED_SETTINGS_TAXONOMY_UI_TIMING \(summary)")

        let attachment = XCTAttachment(
            data: try JSONEncoder().encode(samples),
            uniformTypeIdentifier: "public.json"
        )
        attachment.name =
            "settings-\(destinationName)-\(retainedSampleCount)-warm-round-trip-samples.json"
        attachment.lifetime = .keepAlways
        add(attachment)

        if let budget {
            XCTAssertLessThan(
                percentile(firstFrameValues, 0.95),
                budget.tapToFirstFrameP95Milliseconds
            )
            XCTAssertLessThan(
                percentile(tapToInteractiveValues, 0.95),
                budget.tapToInteractiveP95Milliseconds
            )
            XCTAssertLessThan(
                percentile(backValues, 0.95),
                budget.backToParentP95Milliseconds
            )
        }
        return summary
    }

    private func measureOneSettingsTaxonomyRound(
        app: XCUIApplication,
        entry: XCUIElement,
        destinationName: String,
        navigationTitle: String,
        parentTitle: String,
        pageIdentifier: String
    ) -> SettingsTaxonomyTransitionSample {
        let firstFrame = app.descendants(matching: .any)[
            "settings.transition.\(destinationName).first-material-frame"
        ]
        let interactive = app.descendants(matching: .any)[
            "settings.transition.\(destinationName).interactive-frame"
        ]
        XCTAssertTrue(entry.isHittable)
        entry.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)[pageIdentifier].waitForExistence(timeout: 10)
        )
        let firstFrameMilliseconds = waitForPerformanceValue(firstFrame, timeout: 20)
        let interactiveMilliseconds = waitForPerformanceValue(interactive, timeout: 20)

        let backButton = app.navigationBars[navigationTitle].buttons[parentTitle]
        XCTAssertTrue(backButton.waitForExistence(timeout: 5))
        let parentNavigationBar = app.navigationBars[parentTitle]
        let backStarted = CFAbsoluteTimeGetCurrent()
        backButton.tap()
        XCTAssertTrue(
            waitUntilExists(parentNavigationBar, timeout: 10),
            "Settings parent did not present after leaving \(destinationName)."
        )
        let backMilliseconds = (CFAbsoluteTimeGetCurrent() - backStarted) * 1_000
        // Restore the next sample's exact starting condition outside the measured back interval.
        XCTAssertTrue(waitUntilHittable(entry, timeout: 10))
        return SettingsTaxonomyTransitionSample(
            tapToFirstFrameMilliseconds: firstFrameMilliseconds,
            firstFrameToInteractiveMilliseconds: interactiveMilliseconds,
            backToParentMilliseconds: backMilliseconds
        )
    }

    private func waitUntilHittable(
        _ element: XCUIElement,
        timeout: TimeInterval
    ) -> Bool {
        let deadline = CFAbsoluteTimeGetCurrent() + timeout
        repeat {
            if element.exists, element.isHittable { return true }
            // XCTWaiter polls UI predicates at a coarse cadence that added more than a second to
            // every return sample. Pumping the test run loop keeps XCTest responsive while reducing
            // measurement overhead to the accessibility query itself.
            _ = RunLoop.current.run(
                mode: .default,
                before: Date().addingTimeInterval(0.01)
            )
        } while CFAbsoluteTimeGetCurrent() < deadline
        return element.exists && element.isHittable
    }

    private func waitUntilExists(
        _ element: XCUIElement,
        timeout: TimeInterval
    ) -> Bool {
        let deadline = CFAbsoluteTimeGetCurrent() + timeout
        repeat {
            if element.exists { return true }
            _ = RunLoop.current.run(
                mode: .default,
                before: Date().addingTimeInterval(0.01)
            )
        } while CFAbsoluteTimeGetCurrent() < deadline
        return element.exists
    }

    private func scrollToHittable(_ element: XCUIElement, in app: XCUIApplication) {
        // Settings preserves its ScrollView offset across pushes. A bounded search places the card
        // before timing starts, so swipes never contaminate the destination or return samples.
        for _ in 0..<12 where !element.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable)
    }

    private enum ShareDestination {
        case yearReview
        case sillyStats

        var markerName: String {
            switch self {
            case .yearReview: "year-review"
            case .sillyStats: "silly-stats"
            }
        }

        var firstFrameP95BudgetMilliseconds: Double {
            switch self {
            case .yearReview: 275
            case .sillyStats: 350
            }
        }
    }

    private func measureShareDestination(_ destination: ShareDestination) throws {
        let fixture = switch destination {
        case .yearReview: "stats-performance-large"
        case .sillyStats: "silly-stats-multi-brand"
        }
        let app = statsPerformanceApplication(fixture: fixture)
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 60))

        let entryButton: XCUIElement
        switch destination {
        case .yearReview:
            let timeline = app.buttons["Open timeline"]
            XCTAssertTrue(timeline.waitForExistence(timeout: 10))
            timeline.tap()
            XCTAssertTrue(app.navigationBars["Drink Log"].waitForExistence(timeout: 10))
            entryButton = app.buttons["Year in Review"]
        case .sillyStats:
            let statsButton = app.tabBars.buttons["Stats"]
            XCTAssertTrue(statsButton.waitForExistence(timeout: 10))
            statsButton.tap()
            // This test owns only the Stats-to-Silly-Stats push. Wait for the parent analysis to
            // settle without requiring or consuming the independently tested tab-transition data.
            XCTAssertTrue(
                app.descendants(matching: .any)["stats.analytics-ready"]
                    .waitForExistence(timeout: 30)
            )
            entryButton = app.buttons["Silly Stats"]
        }
        XCTAssertTrue(entryButton.waitForExistence(timeout: 10))

        // Record the cold destination separately, then use two warm-ups and ten equivalent warm
        // pushes. Every sample also captures whether ImageRenderer started before its first frame.
        let cold = measureOneShareDestination(
            app: app,
            entryButton: entryButton,
            destination: destination
        )
        leaveShareDestination(app: app, entryButton: entryButton)
        for _ in 0..<2 {
            _ = measureOneShareDestination(
                app: app,
                entryButton: entryButton,
                destination: destination
            )
            leaveShareDestination(app: app, entryButton: entryButton)
        }

        var samples: [ShareDestinationSample] = []
        samples.reserveCapacity(10)
        for _ in 0..<10 {
            samples.append(measureOneShareDestination(
                app: app,
                entryButton: entryButton,
                destination: destination
            ))
            leaveShareDestination(app: app, entryButton: entryButton)
        }

        let firstFrameP95 = percentile(samples.map(\.tapToFirstFrameMilliseconds), 0.95)
        let maximumPreFrameRenders = samples.map(\.preFrameRenderCount).max() ?? 0
        let summary = [
            "destination": destination.markerName,
            "cold": try jsonString(cold),
            "first_frame_p50_ms": formatted(
                percentile(samples.map(\.tapToFirstFrameMilliseconds), 0.50)
            ),
            "first_frame_p95_ms": formatted(firstFrameP95),
            "maximum_pre_frame_renders": formatted(maximumPreFrameRenders),
        ]
        print("SIPPED_SHARE_DESTINATION_TIMING \(summary)")

        let attachment = XCTAttachment(
            data: try JSONEncoder().encode(samples),
            uniformTypeIdentifier: "public.json"
        )
        attachment.name = "\(destination.markerName)-10-warm-entry-samples.json"
        attachment.lifetime = .keepAlways
        add(attachment)

        XCTAssertEqual(
            maximumPreFrameRenders,
            0,
            "High-resolution share rendering began before the first material frame."
        )
        XCTAssertLessThan(
            firstFrameP95,
            destination.firstFrameP95BudgetMilliseconds
        )
    }

    private func measureOneShareDestination(
        app: XCUIApplication,
        entryButton: XCUIElement,
        destination: ShareDestination
    ) -> ShareDestinationSample {
        let firstFrame = app.descendants(matching: .any)[
            "share-destination.\(destination.markerName).first-frame"
        ]
        let preFrameRenders = app.descendants(matching: .any)[
            "share-destination.\(destination.markerName).pre-frame-renders"
        ]
        entryButton.tap()
        return ShareDestinationSample(
            tapToFirstFrameMilliseconds: waitForPerformanceValue(firstFrame, timeout: 20),
            preFrameRenderCount: waitForPerformanceValue(preFrameRenders, timeout: 20)
        )
    }

    private func leaveShareDestination(app: XCUIApplication, entryButton: XCUIElement) {
        let backButton = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(backButton.waitForExistence(timeout: 5))
        backButton.tap()
        XCTAssertTrue(entryButton.waitForExistence(timeout: 10))
    }

    private func collectionPerformanceApplication(fixture: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] =
            "issue-190-\(fixture)-\(UUID().uuidString)"
        app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = fixture
        app.launchEnvironment["SIPPED_TEST_REDUCE_BACKGROUND_MOTION"] = "1"
        return app
    }

    private func settingsTaxonomyPerformanceApplication(fixture: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        // The 1,000-record fixture supplies deterministic multi-brand relationships while the
        // unit benchmark separately covers the accepted 280-tag high-density taxonomy matrix.
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] =
            "issue-195-settings-taxonomy-\(UUID().uuidString)"
        app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = fixture
        app.launchEnvironment["SIPPED_TEST_REDUCE_BACKGROUND_MOTION"] = "1"
        return app
    }

    private func collectionTransitionBudget(
        for fixture: String
    ) -> CollectionTransitionBudget {
        switch fixture {
        case "collection-performance-1":
            return CollectionTransitionBudget(
                tapToFirstFrameP95Milliseconds: 225,
                tapToInteractiveP95Milliseconds: 325,
                tapToResultsP95Milliseconds: 300
            )
        case "collection-performance-100":
            return CollectionTransitionBudget(
                tapToFirstFrameP95Milliseconds: 250,
                tapToInteractiveP95Milliseconds: 425,
                tapToResultsP95Milliseconds: 400
            )
        case "collection-performance-1000", "collection-performance-photo-heavy":
            return CollectionTransitionBudget(
                tapToFirstFrameP95Milliseconds: 300,
                tapToInteractiveP95Milliseconds: 750,
                tapToResultsP95Milliseconds: 700
            )
        default:
            XCTFail("Missing Collection transition budget for \(fixture).")
            return CollectionTransitionBudget(
                tapToFirstFrameP95Milliseconds: 0,
                tapToInteractiveP95Milliseconds: 0,
                tapToResultsP95Milliseconds: 0
            )
        }
    }

    private func measureOneCollectionTransition(
        app: XCUIApplication,
        brandButton: XCUIElement
    ) -> CollectionTransitionSample {
        let firstFrame = app.descendants(matching: .any)["collection.first-material-frame"]
        let results = app.descendants(matching: .any)["collection.results-ready"]
        let interactive = app.descendants(matching: .any)["collection.interactive-frame"]
        brandButton.tap()
        return CollectionTransitionSample(
            tapToFirstFrameMilliseconds: waitForPerformanceValue(firstFrame, timeout: 20),
            tapToResultsMilliseconds: waitForPerformanceValue(results, timeout: 20),
            firstFrameToInteractiveMilliseconds: waitForPerformanceValue(interactive, timeout: 20)
        )
    }

    private func leaveCollection(app: XCUIApplication, brandButton: XCUIElement) {
        let backButton = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(backButton.waitForExistence(timeout: 5))
        backButton.tap()
        XCTAssertTrue(brandButton.waitForExistence(timeout: 10))
    }

    private func statsPerformanceApplication(fixture: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        // A fresh directory prevents a prior simulator app container's absolute adoption-ledger
        // paths from contaminating a later invocation. Fixture contents remain deterministic.
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] =
            "issue-189-\(fixture)-\(UUID().uuidString)"
        app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = fixture
        app.launchEnvironment["SIPPED_TEST_REDUCE_BACKGROUND_MOTION"] = "1"
        return app
    }

    private func transitionBudget(for fixture: String) -> StatsTransitionBudget {
        switch fixture {
        case "stats-performance-small":
            return StatsTransitionBudget(
                tapToFirstFrameP95Milliseconds: 240,
                firstFrameToInteractiveP95Milliseconds: 5,
                tapToInteractiveP95Milliseconds: 240,
                tapToAnalyticsP95Milliseconds: 225
            )
        case "stats-performance-medium":
            return StatsTransitionBudget(
                tapToFirstFrameP95Milliseconds: 300,
                firstFrameToInteractiveP95Milliseconds: 5,
                tapToInteractiveP95Milliseconds: 300,
                tapToAnalyticsP95Milliseconds: 275
            )
        case "stats-performance-large":
            return StatsTransitionBudget(
                tapToFirstFrameP95Milliseconds: 400,
                firstFrameToInteractiveP95Milliseconds: 5,
                tapToInteractiveP95Milliseconds: 400,
                tapToAnalyticsP95Milliseconds: 350
            )
        default:
            XCTFail("Missing Stats transition budget for \(fixture).")
            return StatsTransitionBudget(
                tapToFirstFrameP95Milliseconds: 0,
                firstFrameToInteractiveP95Milliseconds: 0,
                tapToInteractiveP95Milliseconds: 0,
                tapToAnalyticsP95Milliseconds: 0
            )
        }
    }

    private func measureOneStatsTransition(
        app: XCUIApplication,
        statsButton: XCUIElement
    ) -> StatsTransitionSample {
        let firstFrame = app.descendants(matching: .any)["stats.first-material-frame"]
        let interactive = app.descendants(matching: .any)["stats.interactive-frame"]
        let analytics = app.descendants(matching: .any)["stats.analytics-ready"]
        statsButton.tap()
        let tapToFirstFrame = waitForPerformanceValue(firstFrame)
        let firstFrameToInteractive = waitForPerformanceValue(interactive)
        let tapToAnalytics = waitForPerformanceValue(analytics)
        return StatsTransitionSample(
            tapToFirstFrameMilliseconds: tapToFirstFrame,
            firstFrameToInteractiveMilliseconds: firstFrameToInteractive,
            tapToAnalyticsMilliseconds: tapToAnalytics
        )
    }

    private func performanceValue(_ element: XCUIElement) -> Double {
        let rawValue = element.value as? String ?? ""
        let milliseconds = Double(rawValue) ?? .infinity
        XCTAssertTrue(milliseconds.isFinite, "Invalid in-app Stats duration: \(rawValue)")
        return milliseconds
    }

    private func waitForPerformanceValue(
        _ element: XCUIElement,
        timeout: TimeInterval = 10
    ) -> Double {
        // Existence and value propagation are separate accessibility updates. Waiting for the
        // numeric value makes the sample boundary deterministic without adding time to the app's
        // own display-link duration, which was captured before XCUI began polling this marker.
        let predicate = NSPredicate(
            format: "exists == true AND value != %@ AND value != nil",
            "pending"
        )
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        XCTAssertEqual(
            XCTWaiter.wait(for: [expectation], timeout: timeout),
            .completed,
            "Stats performance marker did not publish a numeric duration."
        )
        return performanceValue(element)
    }

    private func leaveStats(app: XCUIApplication, fridgeButton: XCUIElement) {
        fridgeButton.tap()
        let statsMarker = app.descendants(matching: .any)["stats.first-material-frame"]
        let predicate = NSPredicate(format: "exists == false")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: statsMarker)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed)
    }

    private func percentile(_ values: [Double], _ percentile: Double) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        let index = min(max(Int(ceil(Double(sorted.count) * percentile)) - 1, 0), sorted.count - 1)
        return sorted[index]
    }

    private func formatted(_ value: Double) -> String {
        String(format: "%.3f", value)
    }

    private func jsonString(_ sample: StatsTransitionSample) throws -> String {
        String(data: try JSONEncoder().encode(sample), encoding: .utf8) ?? "{}"
    }

    private func jsonString(_ sample: CollectionTransitionSample) throws -> String {
        String(data: try JSONEncoder().encode(sample), encoding: .utf8) ?? "{}"
    }

    private func jsonString(_ sample: ShareDestinationSample) throws -> String {
        String(data: try JSONEncoder().encode(sample), encoding: .utf8) ?? "{}"
    }

    private func jsonString(_ sample: SettingsTaxonomyTransitionSample) throws -> String {
        String(data: try JSONEncoder().encode(sample), encoding: .utf8) ?? "{}"
    }
}
#endif
