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
}
#endif
