import XCTest

@testable import Sipped

final class SippedAppLaunchIsolationTests: XCTestCase {
    func testAppHostedSuiteUsesTheInertUnitTestRoot() {
        // This is a launch assertion, not only a pure detector test: every Sipped unit test runs
        // inside the host environment that must bypass the production migration coordinator.
        XCTAssertTrue(SippedTestHostIsolation.isActive)
    }

    func testOnlyInjectedXCTestSignalsEnableHostIsolation() {
        XCTAssertTrue(SippedTestHostIsolation.shouldUseIsolatedHost(environment: [
            "XCTestConfigurationFilePath": "/tmp/SippedTests.xctestconfiguration"
        ]))
        XCTAssertTrue(SippedTestHostIsolation.shouldUseIsolatedHost(environment: [
            "DYLD_INSERT_LIBRARIES": "/Developer/usr/lib/libXCTestBundleInject.dylib"
        ]))
        XCTAssertFalse(SippedTestHostIsolation.shouldUseIsolatedHost(environment: [
            "SIPPED_MODE": "normal"
        ]))
    }

    #if DEBUG
    func testUITestSessionIdentityIsFilesystemSafeAndBounded() {
        let unsafe = String(repeating: "folder/../", count: 20)
        let sessionID = SippedProcessDefaults.uiTestSessionID(environment: [
            "SIPPED_TEST_SESSION_ID": unsafe
        ])

        // Session IDs become both defaults-suite and temporary-directory components, so path
        // separators are replaced and the result is bounded before either store is opened.
        XCTAssertFalse(sessionID.contains("/"))
        XCTAssertLessThanOrEqual(sessionID.count, 80)
        XCTAssertEqual(
            SippedProcessDefaults.uiTestSessionID(environment: [:]),
            "default"
        )
    }
    #endif
}
