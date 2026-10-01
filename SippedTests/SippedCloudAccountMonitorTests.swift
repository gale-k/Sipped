import CloudKit
import Combine
import XCTest
@testable import Sipped

@MainActor
final class SippedCloudAccountMonitorTests: XCTestCase {
  func testNewerNotificationSignOutSurvivesOlderAvailableCompletion() async throws {
    try await verifyNotificationOverlap(olderCompletesFirst: false)
  }

  func testOlderCompletionCannotPublishWhileNotificationIsPending() async throws {
    try await verifyNotificationOverlap(olderCompletesFirst: true)
  }

  private func verifyNotificationOverlap(olderCompletesFirst: Bool) async throws {
    let provider = ControlledCloudAccountProvider()
    let center = NotificationCenter()
    let monitor = SippedCloudAccountMonitor(provider: provider, notificationCenter: center)
    var publications: [SippedCloudAccountSnapshot] = []
    let subscription = monitor.$snapshot.dropFirst().sink { publications.append($0) }
    defer { subscription.cancel() }

    let older = Task { await monitor.refresh() }
    try await provider.waitForRequest(1)
    center.post(name: .CKAccountChanged, object: nil)
    try await provider.waitForRequest(2)
    if olderCompletesFirst {
      try await provider.complete(1, with: .available(fingerprint: "old-account"))
      let completed = await older.value
      let result = try XCTUnwrap(completed)
      XCTAssertFalse(monitor.isCurrent(result))
      XCTAssertEqual(monitor.snapshot, .couldNotDetermine)
      XCTAssertEqual(publications, [])
    }

    try await provider.complete(2, with: .noAccount)
    try await waitUntil { monitor.snapshot == .noAccount }
    if !olderCompletesFirst {
      try await provider.complete(1, with: .available(fingerprint: "old-account"))
    }
    let completed = await older.value
    let result = try XCTUnwrap(completed)
    // The older request still reports truthful history, while its identity denies live authority.
    XCTAssertEqual(result.check.snapshot, .available(fingerprint: "old-account"))
    XCTAssertFalse(monitor.isCurrent(result))
    XCTAssertEqual(monitor.snapshot, .noAccount)
    XCTAssertEqual(publications, [.noAccount])
  }

  func testNewestFingerprintWinsInBothCompletionOrders() async throws {
    for olderCompletesFirst in [true, false] {
      let provider = ControlledCloudAccountProvider()
      let monitor = SippedCloudAccountMonitor(provider: provider, observesAccountChanges: false)
      let older = Task { await monitor.refresh() }
      try await provider.waitForRequest(1)
      let newer = Task { await monitor.refresh() }
      try await provider.waitForRequest(2)
      if olderCompletesFirst {
        try await provider.complete(1, with: .available(fingerprint: "account-a"))
        _ = await older.value
        XCTAssertEqual(monitor.snapshot, .couldNotDetermine)
      }
      try await provider.complete(2, with: .available(fingerprint: "account-b"))
      let completed = await newer.value
      let current = try XCTUnwrap(completed)
      if !olderCompletesFirst {
        try await provider.complete(1, with: .available(fingerprint: "account-a"))
      }
      _ = await older.value
      XCTAssertTrue(monitor.isCurrent(current))
      XCTAssertEqual(monitor.snapshot, .available(fingerprint: "account-b"))
    }
  }

  func testStoreCheckWaitsForPendingNotificationAuthority() async throws {
    let provider = ControlledCloudAccountProvider()
    let center = NotificationCenter()
    let monitor = SippedCloudAccountMonitor(provider: provider, notificationCenter: center)
    var storeCheckFinished = false
    let storeCheck = Task {
      let snapshot = try await monitor.refreshCurrentSnapshot()
      storeCheckFinished = true
      return snapshot
    }
    try await provider.waitForRequest(1)
    center.post(name: .CKAccountChanged, object: nil)
    try await provider.waitForRequest(2)
    try await provider.complete(1, with: .available(fingerprint: "obsolete"))
    // Yielding permits the old response to settle but cannot complete the pending latest request.
    for _ in 0..<20 { await Task.yield() }
    XCTAssertFalse(storeCheckFinished)
    XCTAssertEqual(monitor.snapshot, .couldNotDetermine)
    try await provider.complete(2, with: .noAccount)
    let snapshot = try await storeCheck.value
    XCTAssertEqual(snapshot, .noAccount)
    XCTAssertEqual(monitor.snapshot, .noAccount)
    let calls = await provider.callCount
    XCTAssertEqual(calls, 2, "Following a notification must reuse its account query.")
  }

  func testCancelledNewestRequestDoesNotPublishOrReviveOlderReply() async throws {
    let provider = ControlledCloudAccountProvider()
    let monitor = SippedCloudAccountMonitor(provider: provider, observesAccountChanges: false)
    let older = Task { await monitor.refresh() }
    try await provider.waitForRequest(1)
    let newer = Task { await monitor.refresh() }
    try await provider.waitForRequest(2)
    newer.cancel()
    try await provider.complete(2, with: .noAccount)
    let cancelled = await newer.value
    XCTAssertNil(cancelled)
    try await provider.complete(1, with: .available(fingerprint: "obsolete"))
    let completed = await older.value
    let result = try XCTUnwrap(completed)
    XCTAssertFalse(monitor.isCurrent(result))
    XCTAssertEqual(monitor.snapshot, .couldNotDetermine)
  }

  func testCancelledOlderRequestCannotCancelNewerNotification() async throws {
    let provider = ControlledCloudAccountProvider()
    let center = NotificationCenter()
    let monitor = SippedCloudAccountMonitor(provider: provider, notificationCenter: center)
    let older = Task { await monitor.refresh() }
    try await provider.waitForRequest(1)
    center.post(name: .CKAccountChanged, object: nil)
    try await provider.waitForRequest(2)
    older.cancel()
    try await provider.complete(1, with: .available(fingerprint: "obsolete"))
    let cancelled = await older.value
    XCTAssertNil(cancelled)
    try await provider.complete(2, with: .noAccount)
    try await waitUntil { monitor.snapshot == .noAccount }
  }

  func testCancelledStoreCheckDoesNotAcceptProviderResponse() async throws {
    let provider = ControlledCloudAccountProvider()
    let monitor = SippedCloudAccountMonitor(provider: provider, observesAccountChanges: false)
    let check = Task { try await monitor.refreshCurrentSnapshot() }
    try await provider.waitForRequest(1)
    check.cancel()
    try await provider.complete(1, with: .available(fingerprint: "obsolete"))
    do {
      _ = try await check.value
      XCTFail("A cancelled store check must stop before using its account result.")
    } catch is CancellationError {
      XCTAssertEqual(monitor.snapshot, .couldNotDetermine)
    }
  }

  func testStoreCheckObtainsFreshEvidenceWhenNewestOwnerCancels() async throws {
    let provider = ControlledCloudAccountProvider()
    let monitor = SippedCloudAccountMonitor(provider: provider, observesAccountChanges: false)
    let storeCheck = Task { try await monitor.refreshCurrentSnapshot() }
    try await provider.waitForRequest(1)
    let newer = Task { await monitor.refresh() }
    try await provider.waitForRequest(2)
    try await provider.complete(1, with: .available(fingerprint: "obsolete"))
    newer.cancel()
    try await provider.complete(2, with: .noAccount)
    _ = await newer.value
    try await provider.waitForRequest(3)
    XCTAssertEqual(monitor.snapshot, .couldNotDetermine)
    try await provider.complete(3, with: .available(fingerprint: "fresh"))
    let snapshot = try await storeCheck.value
    XCTAssertEqual(snapshot, .available(fingerprint: "fresh"))
    XCTAssertEqual(monitor.snapshot, snapshot)
  }

  func testCancelledStoreWaiterLeavesNotificationRequestRunning() async throws {
    let provider = ControlledCloudAccountProvider()
    let center = NotificationCenter()
    let monitor = SippedCloudAccountMonitor(provider: provider, notificationCenter: center)
    let storeCheck = Task { try await monitor.refreshCurrentSnapshot() }
    try await provider.waitForRequest(1)
    center.post(name: .CKAccountChanged, object: nil)
    try await provider.waitForRequest(2)
    try await provider.complete(1, with: .available(fingerprint: "obsolete"))
    for _ in 0..<20 { await Task.yield() }
    storeCheck.cancel()
    try await provider.complete(2, with: .noAccount)
    do {
      _ = try await storeCheck.value
      XCTFail("Cancelling a waiter must stop its store decision.")
    } catch is CancellationError {
      // The waiter owns request 1 only; request 2 still publishes for the notification owner.
      try await waitUntil { monitor.snapshot == .noAccount }
    }
  }

  func testStoreCheckFollowsAnotherNotificationWhileAwaitingNewestResult() async throws {
    let provider = ControlledCloudAccountProvider()
    let center = NotificationCenter()
    let monitor = SippedCloudAccountMonitor(provider: provider, notificationCenter: center)
    let storeCheck = Task { try await monitor.refreshCurrentSnapshot() }
    try await provider.waitForRequest(1)
    center.post(name: .CKAccountChanged, object: nil)
    try await provider.waitForRequest(2)
    try await provider.complete(1, with: .available(fingerprint: "obsolete"))
    center.post(name: .CKAccountChanged, object: nil)
    try await provider.waitForRequest(3)
    try await provider.complete(2, with: .noAccount)
    try await provider.complete(3, with: .available(fingerprint: "newest"))
    let snapshot = try await storeCheck.value
    XCTAssertEqual(snapshot, .available(fingerprint: "newest"))
    XCTAssertEqual(monitor.snapshot, snapshot)
  }

  func testCancelledSupersededOwnerDoesNotStartAnotherQuery() async throws {
    let provider = ControlledCloudAccountProvider()
    let center = NotificationCenter()
    let monitor = SippedCloudAccountMonitor(provider: provider, notificationCenter: center)
    let storeCheck = Task { try await monitor.refreshCurrentSnapshot() }
    try await provider.waitForRequest(1)
    let second = Task { await monitor.refresh() }
    try await provider.waitForRequest(2)
    try await provider.complete(1, with: .available(fingerprint: "obsolete"))
    center.post(name: .CKAccountChanged, object: nil)
    try await provider.waitForRequest(3)
    second.cancel()
    try await provider.complete(2, with: .noAccount)
    _ = await second.value
    try await provider.complete(3, with: .available(fingerprint: "newest"))
    let snapshot = try await storeCheck.value
    XCTAssertEqual(snapshot, .available(fingerprint: "newest"))
    let calls = await provider.callCount
    XCTAssertEqual(calls, 3, "A cancelled obsolete request must follow the existing newer query.")
  }

  private func waitUntil(_ predicate: @MainActor () -> Bool) async throws {
    let deadline = Date.now.addingTimeInterval(5)
    while !predicate() {
      guard Date.now < deadline else { throw MonitorTestError.timedOut }
      try await Task.sleep(for: .milliseconds(5))
    }
  }

  private enum MonitorTestError: Error { case timedOut }
}
