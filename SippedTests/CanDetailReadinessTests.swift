import SwiftData
import XCTest
@testable import Sipped

@MainActor
final class CanDetailReadinessTests: XCTestCase {
    func testCacheSnapshotFailsClosedForEveryDifferentRoute() throws {
        let container = try SippedStoreConfiguration.makeV4TestContainer()
        let first = Can(
            name: "First route",
            brandIDRaw: BrandID.monsterEnergy.rawValue,
            hasTexture: true,
            rating: 4.5
        )
        let second = Can(
            name: "Second route",
            brandIDRaw: BrandID.monsterEnergy.rawValue,
            rating: 3
        )
        container.mainContext.insert(first)
        container.mainContext.insert(second)
        try container.mainContext.save()

        let cache = CanDetailCache()
        cache.refresh(can: first, cans: [first, second], allCans: [first, second])

        let firstSnapshot = try XCTUnwrap(cache.snapshot(for: first.detailRouteIdentity))
        XCTAssertEqual(firstSnapshot.display.name, "First route")
        XCTAssertTrue(firstSnapshot.display.hasTexture)
        XCTAssertEqual(firstSnapshot.nextCan?.persistentModelID, second.persistentModelID)

        // A route mismatch hides the complete snapshot, including navigation, record metrics and
        // similar records; the new route must never consume a partially keyed subset of A.
        XCTAssertNil(cache.snapshot(for: second.detailRouteIdentity))
    }

    func testCatalogueRejectsLateResultEvenWhenRoutesShareTheSameDrinkKey() {
        let firstRoute = CanDetailRouteIdentity(rawValue: "route-a")
        let secondRoute = CanDetailRouteIdentity(rawValue: "route-b")
        let sharedKey = DrinkKey(brandID: .redBull, catalogueDrinkID: "shared")
        let firstDefinition = definition(id: "shared", name: "First result")
        let secondDefinition = definition(id: "shared", name: "Second result")
        var state = CanDetailCatalogueState()

        state.begin(routeIdentity: firstRoute, drinkKey: sharedKey)
        state.begin(routeIdentity: secondRoute, drinkKey: sharedKey)

        XCTAssertFalse(
            state.publish(
                firstDefinition,
                routeIdentity: firstRoute,
                drinkKey: sharedKey
            )
        )
        XCTAssertNil(state.definition(for: secondRoute, drinkKey: sharedKey))
        XCTAssertFalse(state.hasFinished(for: secondRoute, drinkKey: sharedKey))

        XCTAssertTrue(
            state.publish(
                secondDefinition,
                routeIdentity: secondRoute,
                drinkKey: sharedKey
            )
        )
        XCTAssertEqual(
            state.definition(for: secondRoute, drinkKey: sharedKey)?.factualName,
            "Second result"
        )
    }

    func testReadinessRecordsExactPhasesAndRejectsPreviousRouteEvents() {
        var clock: TimeInterval = 10
        let readiness = CanDetailPresentationReadiness(
            now: { clock },
            recordsPerformanceTrace: false
        )
        let firstRoute = CanDetailRouteIdentity(rawValue: "route-a")
        let secondRoute = CanDetailRouteIdentity(rawValue: "route-b")

        readiness.beginRoute(firstRoute, expectedThumbnailKey: "photo-a")
        clock += 0.010
        readiness.markCoreMetadataVisible(for: firstRoute)
        clock += 0.010
        readiness.markThumbnailPhase(.progress(key: "photo-a"), for: firstRoute)
        XCTAssertNil(readiness.thumbnailMilliseconds)
        clock += 0.005
        readiness.markThumbnailPhase(
            .ready(key: "photo-a", source: .memory),
            for: firstRoute
        )
        clock += 0.015
        readiness.markSecondaryContentReady(for: firstRoute)
        clock += 0.010
        readiness.markDecorativeContentComplete(for: firstRoute)

        XCTAssertEqual(readiness.firstFrameMilliseconds ?? -1, 10, accuracy: 0.001)
        XCTAssertEqual(readiness.thumbnailMilliseconds ?? -1, 25, accuracy: 0.001)
        XCTAssertEqual(readiness.secondaryContentMilliseconds ?? -1, 40, accuracy: 0.001)
        XCTAssertEqual(readiness.decorativeMilliseconds ?? -1, 50, accuracy: 0.001)

        clock += 0.010
        readiness.beginRoute(secondRoute, expectedThumbnailKey: nil)
        XCTAssertEqual(readiness.thumbnailPhase, .noPhoto)
        XCTAssertEqual(readiness.thumbnailMilliseconds ?? -1, 0, accuracy: 0.001)

        // Completion from A arrives after B became active and must not alter any B-facing phase.
        readiness.markSecondaryContentReady(for: firstRoute)
        readiness.markThumbnailPhase(
            .ready(key: "photo-a", source: .generated),
            for: firstRoute
        )
        XCTAssertNil(readiness.secondaryContentMilliseconds)
        XCTAssertEqual(readiness.thumbnailPhase, .noPhoto)
    }

    func testViewerTimingStartsAtPresentationRatherThanDetailRoute() {
        var clock: TimeInterval = 20
        let readiness = CanDetailPresentationReadiness(
            now: { clock },
            recordsPerformanceTrace: false
        )
        let route = CanDetailRouteIdentity(rawValue: "viewer-route")
        readiness.beginRoute(route, expectedThumbnailKey: "hero")

        clock += 2
        readiness.beginViewerPresentation(expectedKey: "viewer")
        clock += 0.032
        readiness.markViewerImagePhase(.ready(key: "viewer", source: .disk))

        XCTAssertEqual(readiness.viewerImageMilliseconds ?? -1, 32, accuracy: 0.001)
    }

    func testViewerDismissalCancelsItsExactRequestAndRejectsLateCompletion() {
        var clock: TimeInterval = 30
        let readiness = CanDetailPresentationReadiness(
            now: { clock },
            recordsPerformanceTrace: false
        )
        let route = CanDetailRouteIdentity(rawValue: "viewer-cancel-route")
        readiness.beginRoute(route, expectedThumbnailKey: "hero")
        readiness.beginViewerPresentation(expectedKey: "viewer")

        // Neither another route nor another key may cancel the live viewer interval.
        readiness.cancelViewerPresentation(
            for: CanDetailRouteIdentity(rawValue: "different-route"),
            expectedKey: "viewer"
        )
        readiness.cancelViewerPresentation(for: route, expectedKey: "different-key")
        clock += 0.010
        readiness.markViewerImagePhase(.ready(key: "viewer", source: .memory))
        XCTAssertEqual(readiness.viewerImageMilliseconds ?? -1, 10, accuracy: 0.001)

        readiness.beginViewerPresentation(expectedKey: "viewer")
        readiness.cancelViewerPresentation(for: route, expectedKey: "viewer")
        clock += 0.025
        readiness.markViewerImagePhase(.ready(key: "viewer", source: .disk))
        XCTAssertNil(readiness.viewerImageMilliseconds)

        // Leaving the route is also a viewer cancellation boundary. A decode may still complete
        // after SwiftUI tears down the cover, but it must not publish into a cancelled route.
        readiness.beginViewerPresentation(expectedKey: "viewer")
        readiness.cancelRoute(route)
        clock += 0.025
        readiness.markViewerImagePhase(.ready(key: "viewer", source: .generated))
        XCTAssertNil(readiness.viewerImageMilliseconds)
    }

    func testReduceMotionSelectsImmediateDecorationWithoutSchedulingAWait() {
        XCTAssertEqual(
            CanDetailDecorationPolicy.mode(reducesMotion: true),
            .immediate
        )
        XCTAssertEqual(
            CanDetailDecorationPolicy.mode(reducesMotion: false),
            .spring
        )

        var clock: TimeInterval = 50
        let readiness = CanDetailPresentationReadiness(
            now: { clock },
            recordsPerformanceTrace: false
        )
        let route = CanDetailRouteIdentity(rawValue: "reduced-motion-route")
        readiness.beginRoute(route, expectedThumbnailKey: nil)
        clock += 0.012
        readiness.markCoreMetadataVisible(for: route)

        // The immediate policy reports completion in the same scheduling instant as the committed
        // frame; it has no fallback timer whose duration could later regress.
        readiness.markDecorativeContentComplete(for: route)
        XCTAssertEqual(readiness.decorativeMilliseconds ?? -1, 12, accuracy: 0.001)
    }

    func testDetailReadinessSchedulerAdmitsEveryWorkTypeImmediatelyAfterRenderedFrame() async {
        actor Recorder {
            private var work: [CanDetailReadinessScheduler.Work] = []
            private var requestedSleeps: [Duration] = []

            func record(_ value: CanDetailReadinessScheduler.Work) {
                work.append(value)
            }

            func recordSleep(_ duration: Duration) {
                requestedSleeps.append(duration)
            }

            func snapshot() -> ([CanDetailReadinessScheduler.Work], [Duration]) {
                (work, requestedSleeps)
            }
        }

        let recorder = Recorder()
        let scheduler = CanDetailReadinessScheduler.makeLive(
            sleeper: { duration in await recorder.recordSleep(duration) },
            schedule: { work in await recorder.record(work) }
        )

        // Work before the rendered-frame boundary is rejected and never enters the scheduler.
        let admittedBeforeFrame = await scheduler.admit(
            .secondaryContent,
            isFirstFramePresented: false
        )
        XCTAssertFalse(admittedBeforeFrame)

        let expectedWork: [CanDetailReadinessScheduler.Work] = [
            .secondaryContent,
            .catalogue,
            .adjacentPhotoPrefetch,
            .decoration
        ]
        for work in expectedWork {
            let admitted = await scheduler.admit(work, isFirstFramePresented: true)
            XCTAssertTrue(admitted)
        }

        // The fake sleeper exercises the same factory used by the view. Recording all four calls
        // and zero sleep requests deterministically rejects an 80 ms/220 ms fallback configuration.
        let (recordedWork, requestedSleeps) = await recorder.snapshot()
        XCTAssertEqual(recordedWork, expectedWork)
        XCTAssertTrue(requestedSleeps.isEmpty)
    }

    private func definition(id: String, name: String) -> DrinkDefinition {
        DrinkDefinition(
            id: id,
            factualName: name,
            availability: .current,
            visualTokens: DrinkVisualTokens(
                silhouette: "slim",
                primaryAccentHex: "#112233"
            )
        )
    }
}
