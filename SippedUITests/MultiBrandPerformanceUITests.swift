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
        // Reusing the session across metric iterations measures the warm V2 path after the
        // intentionally one-off fixture creation and V1 safety migration have completed.
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = "performance-warm-launch"

        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 20))
        app.terminate()

        let options = XCTMeasureOptions()
        options.invocationOptions = [.manuallyStart, .manuallyStop]
        measure(metrics: [XCTClockMetric()], options: options) {
            startMeasuring()
            app.launch()
            // The clock stops only after migration verification, RootView mounting and loading
            // overlay removal. Process responsiveness alone would time only the loading screen.
            XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 20))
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

    func testPhotoHeavyCollectionTransitionTiming() throws {
        try measureCollectionTransitions(fixture: "collection-performance-photo-heavy")
    }

    func testLargeSettingsTaxonomyTransitionTiming() throws {
        let app = settingsTaxonomyPerformanceApplication()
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
            entry: missingDataEntry,
            destinationName: "missing-data",
            navigationTitle: "Missing Data",
            parentTitle: "Settings",
            pageIdentifier: "settings.page.missing-data",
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
            entry: imageEntry,
            destinationName: "missing-image",
            navigationTitle: "Image",
            parentTitle: "Missing Data",
            pageIdentifier: "settings.page.missing-data.image",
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
            entry: tagsEntry,
            destinationName: "tags",
            navigationTitle: "Tags",
            parentTitle: "Settings",
            pageIdentifier: "settings.page.tags",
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

    private func measureSettingsTaxonomyRounds(
        app: XCUIApplication,
        entry: XCUIElement,
        destinationName: String,
        navigationTitle: String,
        parentTitle: String,
        pageIdentifier: String,
        budget: SettingsTaxonomyTransitionBudget
    ) throws -> [String: String] {
        // Record the first destination construction separately, then exclude two warm-ups from the
        // same 20-sample distribution used by the earlier Stats and Collection audits.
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
        samples.reserveCapacity(20)
        for _ in 0..<20 {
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
            "fixture": "stats-performance-large",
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
        attachment.name = "settings-\(destinationName)-20-warm-round-trip-samples.json"
        attachment.lifetime = .keepAlways
        add(attachment)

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

    private func settingsTaxonomyPerformanceApplication() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        // The 1,000-record fixture supplies deterministic multi-brand relationships while the
        // unit benchmark separately covers the accepted 280-tag high-density taxonomy matrix.
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] =
            "issue-195-settings-taxonomy-\(UUID().uuidString)"
        app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "stats-performance-large"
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
