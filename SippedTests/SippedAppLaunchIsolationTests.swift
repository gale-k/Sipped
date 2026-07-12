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
}
