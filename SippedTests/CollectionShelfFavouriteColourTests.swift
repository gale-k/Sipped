import XCTest
@testable import Sipped

final class CollectionShelfFavouriteColourTests: XCTestCase {
    func testStableIdentifiersRemainUniqueAndComplete() {
        // Persisted identifiers must remain unique so every saved colour can round-trip safely.
        let expectedIdentifiers = [
            "yellow", "orange", "red",
            "pink", "purple", "indigo",
            "blue", "teal", "green",
        ]
        XCTAssertEqual(CollectionShelfFavouriteColour.allCases.map(\.rawValue), expectedIdentifiers)
        XCTAssertEqual(Set(expectedIdentifiers).count, CollectionShelfFavouriteColour.allCases.count)
    }

    func testEveryIdentifierResolvesToItsSavedColour() {
        // A valid AppStorage value should always restore the same visible choice after relaunch.
        for colour in CollectionShelfFavouriteColour.allCases {
            XCTAssertEqual(CollectionShelfFavouriteColour.resolve(colour.rawValue), colour)
        }
    }

    func testMissingOrMalformedIdentifierFallsBackToYellow() {
        // Corrupt or retired preferences must not break shelf rendering or change favourite assignments.
        XCTAssertEqual(CollectionShelfFavouriteColour.resolve(nil), .yellow)
        XCTAssertEqual(CollectionShelfFavouriteColour.resolve(""), .yellow)
        XCTAssertEqual(CollectionShelfFavouriteColour.resolve("retired-colour"), .yellow)
    }
}
