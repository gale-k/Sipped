import XCTest
@testable import Sipped

@MainActor
final class NavigationSnapshotDebouncerTests: XCTestCase {
    func testRapidSchedulesKeepOnlyTheLatestAction() async throws {
        let debouncer = NavigationSnapshotDebouncer()
        var values: [Int] = []
        let latestAction = expectation(description: "Latest scheduled action completed")

        debouncer.schedule(delay: .milliseconds(20)) { values.append(1) }
        debouncer.schedule(delay: .milliseconds(20)) { values.append(2) }
        debouncer.schedule(delay: .milliseconds(20)) {
            values.append(3)
            latestAction.fulfill()
        }
        // Wait for observable completion instead of assuming the main actor runs within 80 ms.
        await fulfillment(of: [latestAction], timeout: 2)

        XCTAssertEqual(values, [3])
    }

    func testCancelPreventsThePendingAction() async throws {
        let debouncer = NavigationSnapshotDebouncer()
        let cancelledAction = expectation(description: "Cancelled action must not run")
        cancelledAction.isInverted = true

        debouncer.schedule(delay: .milliseconds(20)) { cancelledAction.fulfill() }
        debouncer.cancel()
        await fulfillment(of: [cancelledAction], timeout: 0.15)
    }

    func testActionSchedulingReplacementKeepsReplacementCancellable() async throws {
        let debouncer = NavigationSnapshotDebouncer()
        var values: [Int] = []
        let initialAction = expectation(description: "Initial action scheduled its replacement")
        let replacementAction = expectation(description: "Cancelled replacement must not run")
        replacementAction.isInverted = true

        debouncer.schedule(delay: .milliseconds(10)) {
            values.append(1)
            // This mirrors synchronous SwiftUI state propagation scheduling another persistence
            // write while the first action is still finishing.
            debouncer.schedule(delay: .milliseconds(60)) {
                values.append(2)
                replacementAction.fulfill()
            }
            initialAction.fulfill()
        }
        await fulfillment(of: [initialAction], timeout: 2)
        debouncer.cancel()
        await fulfillment(of: [replacementAction], timeout: 0.15)

        XCTAssertEqual(values, [1])
    }
}
