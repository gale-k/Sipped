import XCTest
@testable import Sipped

final class FavouriteConfirmationTests: XCTestCase {
    func testFavouriteConfirmationUsesApprovedCopy() {
        // Every favourite action uses this factory, so this assertion protects all supported screens.
        let payload = SaveToastPayload.favouriteConfirmation(isFavourite: true)

        XCTAssertEqual(payload.message, "Added to favourites")
        XCTAssertEqual(payload.systemImage, "heart.fill")
    }

    func testUnfavouriteConfirmationUsesApprovedCopy() {
        // The false state covers removal without introducing a second screen-specific message path.
        let payload = SaveToastPayload.favouriteConfirmation(isFavourite: false)

        XCTAssertEqual(payload.message, "Removed from favourites")
        XCTAssertEqual(payload.systemImage, "heart.slash")
    }
}
