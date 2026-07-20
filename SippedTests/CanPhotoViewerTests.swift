import XCTest
@testable import Sipped

final class CanPhotoViewerTests: XCTestCase {
    func testAspectFitPreservesPortraitAndLandscapeDimensions() {
        let viewport = CGSize(width: 600, height: 400)

        let portrait = CanPhotoViewerGeometry.fittedSize(
            imageSize: CGSize(width: 300, height: 600),
            viewportSize: viewport
        )
        XCTAssertEqual(portrait.width, 200, accuracy: 0.001)
        XCTAssertEqual(portrait.height, 400, accuracy: 0.001)

        let landscape = CanPhotoViewerGeometry.fittedSize(
            imageSize: CGSize(width: 800, height: 400),
            viewportSize: viewport
        )
        XCTAssertEqual(landscape.width, 600, accuracy: 0.001)
        XCTAssertEqual(landscape.height, 300, accuracy: 0.001)
    }

    func testScaleIsBoundedToViewerLimits() {
        XCTAssertEqual(CanPhotoViewerGeometry.clampedScale(0.2), 1)
        XCTAssertEqual(CanPhotoViewerGeometry.clampedScale(2.5), 2.5)
        XCTAssertEqual(CanPhotoViewerGeometry.clampedScale(8), 4)
        XCTAssertEqual(CanPhotoViewerGeometry.doubleTapScale, 2.5)
    }

    func testMinimumScaleAlwaysRecentresPhoto() {
        let result = CanPhotoViewerGeometry.clampedOffset(
            CGSize(width: 90, height: -120),
            imageSize: CGSize(width: 400, height: 800),
            viewportSize: CGSize(width: 400, height: 400),
            scale: 1
        )

        XCTAssertEqual(result, .zero)
    }

    func testPanIsLimitedToZoomedImageOverflow() {
        let result = CanPhotoViewerGeometry.clampedOffset(
            CGSize(width: 150, height: -900),
            imageSize: CGSize(width: 400, height: 800),
            viewportSize: CGSize(width: 400, height: 400),
            scale: 2
        )

        // The portrait image fits to 200x400 before zooming. At 2x it has no horizontal overflow
        // and 200 points of vertical range in each direction.
        XCTAssertEqual(result.width, 0, accuracy: 0.001)
        XCTAssertEqual(result.height, -200, accuracy: 0.001)
    }

    func testViewportChangeReclampsExistingPan() {
        let result = CanPhotoViewerGeometry.clampedOffset(
            CGSize(width: 900, height: 300),
            imageSize: CGSize(width: 800, height: 400),
            viewportSize: CGSize(width: 700, height: 500),
            scale: 2
        )

        // The resized viewport establishes fresh horizontal and vertical overflow limits, so a
        // previously valid large translation is pulled back inside the newly visible edges.
        XCTAssertEqual(result.width, 350, accuracy: 0.001)
        XCTAssertEqual(result.height, 100, accuracy: 0.001)
    }
}
