import XCTest
@testable import Sipped

final class BackgroundMotionPolicyTests: XCTestCase {
    func testExecutionContextDefaultsUITestsToFrozenAndRequiresExactOptIn() {
        XCTAssertEqual(
            SippedBackgroundMotionExecutionContext.resolve(environment: [:]),
            .production
        )
        XCTAssertEqual(
            SippedBackgroundMotionExecutionContext.resolve(environment: [
                "SIPPED_UI_TESTING": "1"
            ]),
            .isolatedUITestFrozen
        )
        XCTAssertEqual(
            SippedBackgroundMotionExecutionContext.resolve(environment: [
                "SIPPED_UI_TESTING": "1",
                "SIPPED_TEST_ANIMATED_BACKGROUND": "1",
            ]),
            .isolatedUITestAnimated
        )
        XCTAssertEqual(
            SippedBackgroundMotionExecutionContext.resolve(environment: [
                "SIPPED_UI_TESTING": "1",
                "SIPPED_TEST_ANIMATED_BACKGROUND": "true",
            ]),
            .isolatedUITestFrozen
        )
    }

    func testProductionAndExplicitAnimatedUITestPreserveAmbientMotion() {
        for context in [
            SippedBackgroundMotionExecutionContext.production,
            .isolatedUITestAnimated,
        ] {
            XCTAssertTrue(
                SippedBackgroundMotionPolicy.shouldAnimate(
                    reduceBackgroundMotion: false,
                    accessibilityReduceMotion: false,
                    reduceTransparency: false,
                    executionContext: context
                )
            )
        }
    }

    func testDefaultUITestUserPreferenceAndAccessibilityReduceMotionStayFrozen() {
        XCTAssertFalse(
            SippedBackgroundMotionPolicy.shouldAnimate(
                reduceBackgroundMotion: false,
                accessibilityReduceMotion: false,
                reduceTransparency: false,
                executionContext: .isolatedUITestFrozen
            )
        )

        for context in [
            SippedBackgroundMotionExecutionContext.production,
            .isolatedUITestFrozen,
            .isolatedUITestAnimated,
        ] {
            XCTAssertFalse(
                SippedBackgroundMotionPolicy.shouldAnimate(
                    reduceBackgroundMotion: true,
                    accessibilityReduceMotion: false,
                    reduceTransparency: false,
                    executionContext: context
                )
            )
            XCTAssertFalse(
                SippedBackgroundMotionPolicy.shouldAnimate(
                    reduceBackgroundMotion: false,
                    accessibilityReduceMotion: true,
                    reduceTransparency: false,
                    executionContext: context
                )
            )
            XCTAssertFalse(
                SippedBackgroundMotionPolicy.shouldAnimate(
                    reduceBackgroundMotion: false,
                    accessibilityReduceMotion: false,
                    reduceTransparency: true,
                    executionContext: context
                )
            )
        }
    }
}
