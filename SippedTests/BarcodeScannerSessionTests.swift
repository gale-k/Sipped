#if os(iOS) && !targetEnvironment(macCatalyst)
import Darwin
import XCTest
@testable import Sipped

// These checks exercise the production session's resource boundary. A stop closure stands in for
// the native controller; injected recognition avoids requesting camera permission in Simulator.
@MainActor final class BarcodeScannerSessionTests: XCTestCase {
  func testValidReadStopsCameraOnceWhileInvalidAndDuplicateReadsCannotSelect() async throws {
    try await withScannerFixture {
      let session = BarcodeScannerSession()
      defer { session.close() }
      let token = try await start(session)
      var stops = 0
      session.attachCamera(token: token) { stops += 1 }
      XCTAssertFalse(session.receive(payload: "0012345678904", format: "EAN13", token: token))
      XCTAssertNotNil(session.validationMessage)
      XCTAssertEqual(stops, 0)
      XCTAssertTrue(session.receive(payload: "0012345678905", format: "EAN13", token: token))
      XCTAssertEqual(stops, 1)
      XCTAssertNil(session.validationMessage)
      XCTAssertFalse(session.receive(payload: "5901234123457", format: "EAN13", token: token))
      // Backgrounding preserves the detached selection, but it must not stop an already released
      // camera again or permit another callback to replace the reviewed digits.
      session.pause()
      XCTAssertEqual(session.phase, .captured(try RetailBarcode.parse("0012345678905")))
      session.close()
      session.close()
      XCTAssertEqual(stops, 1)
    }
  }

  func testPauseRestartAndStaleControllerTeardownOnlyStopTheirOwnCamera() async throws {
    try await withScannerFixture {
      let session = BarcodeScannerSession()
      defer { session.close() }
      let old = try await start(session)
      var oldStops = 0
      session.attachCamera(token: old) { oldStops += 1 }
      session.pause()
      XCTAssertEqual(session.phase, .paused)
      XCTAssertEqual(oldStops, 1)
      XCTAssertFalse(session.receive(payload: "0012345678905", format: "EAN13", token: old))

      let current = try await start(session)
      XCTAssertNotEqual(current, old)
      var currentStops = 0
      session.attachCamera(token: current) { currentStops += 1 }
      session.detachCamera(token: old)
      XCTAssertEqual(currentStops, 0)
      var lateStops = 0
      session.attachCamera(token: old) { lateStops += 1 }
      XCTAssertEqual(lateStops, 1)
      XCTAssertEqual(currentStops, 0)
      session.detachCamera(token: current)
      XCTAssertEqual(currentStops, 1)
      session.close()
      session.start()
      await drainTasks()
      XCTAssertEqual(session.phase, .closed)
      XCTAssertEqual(currentStops, 1)
    }
  }

  func testUnavailableReleasesCameraAndRetryRejectsOldCallbacks() async throws {
    try await withScannerFixture {
      let session = BarcodeScannerSession()
      defer { session.close() }
      let old = try await start(session)
      var stops = 0
      session.attachCamera(token: old) { stops += 1 }
      session.finishUnavailable("Interrupted", token: old)
      XCTAssertEqual(session.phase, .unavailable("Interrupted", false))
      XCTAssertEqual(stops, 1)
      XCTAssertFalse(session.receive(payload: "0012345678905", format: "EAN13", token: old))
      let current = try await start(session)
      session.finishUnavailable("Late failure", token: old)
      XCTAssertEqual(session.phase, .scanning(current))
      XCTAssertTrue(session.receive(payload: "01234565", format: "UPCE", token: current))
      XCTAssertEqual(session.phase, .captured(try RetailBarcode.parse("01234565", symbology: .upce)))
    }
  }

  func testCancellationWhileCheckingCannotReviveSessionOrAttachLateCamera() async throws {
    try await withScannerFixture {
      let paused = BarcodeScannerSession()
      paused.start()
      paused.pause()
      await drainTasks()
      XCTAssertEqual(paused.phase, .paused)
      paused.close()

      let closed = BarcodeScannerSession()
      closed.start()
      closed.close()
      await drainTasks()
      XCTAssertEqual(closed.phase, .closed)
      var lateStops = 0
      closed.attachCamera(token: UUID()) { lateStops += 1 }
      closed.start()
      await drainTasks()
      XCTAssertEqual(lateStops, 1)
      XCTAssertEqual(closed.phase, .closed)
    }
  }

  private func start(_ session: BarcodeScannerSession) async throws -> UUID {
    session.start()
    for _ in 0..<50 {
      if case .scanning(let token) = session.phase { return token }
      await Task.yield()
    }
    XCTFail("The injected camera session did not become ready: \(session.phase)")
    throw NSError(domain: "BarcodeScannerSessionTests", code: 1)
  }

  private func drainTasks() async {
    for _ in 0..<20 { await Task.yield() }
  }

  private func withScannerFixture(_ body: () async throws -> Void) async rethrows {
    // Restore the process environment even after a failed assertion/throw. The hosted unit-test
    // root remains inert, and only this session reads the existing isolated scanner fixture hook.
    let values = ["SIPPED_UI_TESTING": "1", "SIPPED_TEST_SESSION_ID": "issue-303-" + UUID().uuidString,
      "SIPPED_TEST_SCANNER": "events"]
    let previous = ProcessInfo.processInfo.environment
    for (key, value) in values { setenv(key, value, 1) }
    defer {
      for key in values.keys {
        if let value = previous[key] { setenv(key, value, 1) } else { unsetenv(key) }
      }
    }
    try await body()
  }
}
#endif
