import XCTest
@testable import Sipped

@MainActor
final class NavigationSnapshotDebouncerTests: XCTestCase {
    func testRapidSchedulesKeepOnlyTheLatestAction() async throws {
        let debouncer = NavigationSnapshotDebouncer()
        var values: [Int] = []

        debouncer.schedule(delay: .milliseconds(20)) { values.append(1) }
        debouncer.schedule(delay: .milliseconds(20)) { values.append(2) }
        debouncer.schedule(delay: .milliseconds(20)) { values.append(3) }
        try await Task.sleep(for: .milliseconds(80))

        XCTAssertEqual(values, [3])
    }

    func testCancelPreventsThePendingAction() async throws {
        let debouncer = NavigationSnapshotDebouncer()
        var didRun = false

        debouncer.schedule(delay: .milliseconds(20)) { didRun = true }
        debouncer.cancel()
        try await Task.sleep(for: .milliseconds(60))

        XCTAssertFalse(didRun)
    }

    func testActionSchedulingReplacementKeepsReplacementCancellable() async throws {
        let debouncer = NavigationSnapshotDebouncer()
        var values: [Int] = []

        debouncer.schedule(delay: .milliseconds(10)) {
            values.append(1)
            // This mirrors synchronous SwiftUI state propagation scheduling another persistence
            // write while the first action is still finishing.
            debouncer.schedule(delay: .milliseconds(60)) { values.append(2) }
        }
        try await Task.sleep(for: .milliseconds(30))
        debouncer.cancel()
        try await Task.sleep(for: .milliseconds(80))

        XCTAssertEqual(values, [1])
    }
}
