#if os(macOS)
import XCTest

@testable import Sipped

final class MacOSQA127Tests: XCTestCase {
  @MainActor
  func testSettingsCommandTargetsFocusedWindowAndIsAcknowledgedOnce() throws {
    let inbox = AppRouteInbox()
    let focusedWindowID = UUID()
    let backgroundWindowID = UUID()
    inbox.registerConsumer(focusedWindowID, isActive: true)
    inbox.registerConsumer(backgroundWindowID, isActive: true)
    inbox.markConsumerFocused(focusedWindowID)

    // The application command captures SwiftUI's focused scene ID at invocation time, so another
    // active window cannot race the request before its intended scene claims it.
    let settingsRequest = AppNavigationRequest(selectedTab: .settings, scope: .allEnabled)
    inbox.enqueueAppCommand(settingsRequest, targetConsumerID: focusedWindowID)

    XCTAssertNil(inbox.claimNext(for: backgroundWindowID))
    let focusedClaim = try XCTUnwrap(inbox.claimNext(for: focusedWindowID))
    XCTAssertEqual(focusedClaim.envelope.source, .appCommand)
    XCTAssertEqual(focusedClaim.envelope.targetConsumerID, focusedWindowID)
    XCTAssertEqual(focusedClaim.envelope.payload, .request(settingsRequest))
    XCTAssertTrue(inbox.acknowledge(focusedClaim))
    XCTAssertNil(inbox.claimNext(for: focusedWindowID))
    XCTAssertEqual(inbox.pendingCount, 0)
  }

  func testCollectionSearchPresentationIgnoresInputWithoutMeaningfulTerms() {
    // Spaces and punctuation normalise to no searchable tokens on macOS, so they must not replace
    // the ordinary empty collection with a misleading no-results state.
    XCTAssertFalse(MacCollectionSearchPresentation.isActive("   "))
    XCTAssertFalse(MacCollectionSearchPresentation.isActive("     "))
    XCTAssertFalse(MacCollectionSearchPresentation.isActive("!!!"))
    XCTAssertEqual(MacCollectionSearchPresentation.normalizedQuery("   "), "")
  }

  func testCollectionSearchPresentationRetainsMeaningfulPunctuationQueries() {
    // Punctuation surrounding a real name is folded by the shared search normaliser rather than
    // discarded as an empty macOS query.
    XCTAssertTrue(MacCollectionSearchPresentation.isActive("  Bad Apple!  "))
    XCTAssertEqual(
      MacCollectionSearchPresentation.normalizedQuery("  Bad Apple!  "),
      "bad apple"
    )
  }

  func testCollectionForwardsBarcodeInputWithoutRepairingPunctuationOrDigits() async {
    let source = BrandSearchDocument(
      identity: .record(brandID: .redBull, backupID: UUID()), kind: .trackedDrink,
      canonicalName: "Saved can", aliases: [], brandTerms: [], detailTerms: [], privateTerms: [],
      barcodes: ["012345678905"], isCollected: true, isFavourite: false
    )
    let repository = BrandSearchIndexRepository()
    for raw in ["0123-45678905", "０１２３４５６７８９０５", "\u{200B}012345678905"] {
      let forwarded = MacCollectionSearchPresentation.lookupQuery(raw)
      XCTAssertEqual(forwarded, raw)
      let response = await repository.search(query: forwarded, documents: [source])
      XCTAssertTrue(response.results.isEmpty, raw)
    }
    let valid = await repository.search(
      query: MacCollectionSearchPresentation.lookupQuery("0012345678905"), documents: [source])
    XCTAssertEqual(valid.results.map(\.id), [source.id])
    XCTAssertEqual(MacCollectionSearchPresentation.lookupQuery("!!!"), "")
    XCTAssertEqual(MacCollectionSearchPresentation.lookupQuery("  Bad Apple!  "), "  Bad Apple!  ")
  }
}
#endif
