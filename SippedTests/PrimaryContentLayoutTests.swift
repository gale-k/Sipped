import Foundation
import XCTest

@testable import Sipped

final class PrimaryContentLayoutTests: XCTestCase {
  func testCompactWidthKeepsSettingsReferenceInsets() {
    // A typical compact iPhone stays fluid: the lane uses the full screen and subtracts the same
    // inset from both sides instead of applying a fixed content width.
    let availableWidth: CGFloat = 390

    XCTAssertEqual(SippedPrimaryContentLayout.outerWidth(availableWidth: availableWidth), 390)
    XCTAssertEqual(SippedPrimaryContentLayout.contentWidth(availableWidth: availableWidth), 334)
    XCTAssertEqual(SippedPrimaryContentLayout.horizontalMargin(availableWidth: availableWidth), 28)
  }

  func testWideWindowCentersTheCappedSettingsReferenceLane() {
    // iPad and macOS windows stop growing the card lane after the Settings reference cap, then
    // distribute the remaining space evenly so every tab retains matching left and right edges.
    let availableWidth: CGFloat = 1_024

    XCTAssertEqual(SippedPrimaryContentLayout.outerWidth(availableWidth: availableWidth), 680)
    XCTAssertEqual(SippedPrimaryContentLayout.contentWidth(availableWidth: availableWidth), 624)
    XCTAssertEqual(SippedPrimaryContentLayout.horizontalMargin(availableWidth: availableWidth), 200)
  }

  func testVeryNarrowWindowNeverProducesNegativeContentGeometry() {
    // Resizable desktop windows and split-view transitions can briefly report less than both
    // insets combined, so the pure geometry contract must clamp rather than invert the content.
    XCTAssertEqual(SippedPrimaryContentLayout.contentWidth(availableWidth: 40), 0)
    XCTAssertEqual(SippedPrimaryContentLayout.horizontalMargin(availableWidth: 40), 20)
    XCTAssertEqual(SippedPrimaryContentLayout.outerWidth(availableWidth: -1), 0)
  }

  func testPrimaryCardContractMatchesTheSettingsReference() {
    // The shared style intentionally codifies Settings' existing section treatment so Fridge and
    // Stats consume it without drifting to independent radii, padding, or border thicknesses.
    XCTAssertEqual(SippedPrimaryContentLayout.cardPadding, 18)
    XCTAssertEqual(SippedPrimaryContentLayout.cardCornerRadius, 14)
    XCTAssertEqual(SippedPrimaryContentLayout.cardBorderWidth, 1)
    XCTAssertEqual(SippedPrimaryContentLayout.cardBorderOpacity, 0.08)
  }

  func testSettingsPresentationContractUsesOnePageAndControlRhythm() {
    // These tokens back every audited Settings destination. Pinning them together prevents a new
    // page or labelled picker from quietly returning to an unrelated local spacing scheme.
    XCTAssertEqual(SippedPrimaryContentLayout.settingsPagePadding, 24)
    XCTAssertEqual(SippedPrimaryContentLayout.settingsSectionSpacing, 24)
    XCTAssertEqual(SippedPrimaryContentLayout.settingsHeaderSpacing, 3)
    XCTAssertEqual(SippedPrimaryContentLayout.settingsContentSpacing, 14)
    XCTAssertEqual(SippedPrimaryContentLayout.settingsControlPadding, 14)
    XCTAssertEqual(SippedPrimaryContentLayout.settingsControlCornerRadius, 10)
    XCTAssertEqual(SippedPrimaryContentLayout.settingsActionMinimumHeight, 44)
  }
}

final class PrimaryContentLayoutSourceAuditTests: XCTestCase {
  func testPageWidthCapsUseTheSharedLayoutOrDeclareAnException() throws {
    let repositoryURL = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
    let viewsURL = repositoryURL.appendingPathComponent("Sipped/Views", isDirectory: true)
    let expression = try NSRegularExpression(
      pattern: #"\.frame\s*\(\s*maxWidth:\s*([0-9]+(?:\.[0-9]+)?)"#
    )
    var violations: [String] = []

    for sourceURL in try swiftSourceURLs(in: viewsURL) {
      let lines = try String(contentsOf: sourceURL, encoding: .utf8)
        .components(separatedBy: .newlines)

      for (lineIndex, line) in lines.enumerated() {
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        for match in expression.matches(in: line, range: range) {
          guard
            let widthRange = Range(match.range(at: 1), in: line),
            let width = Double(line[widthRange]),
            width >= 600
          else { continue }

          // Numeric caps at 600 points or above represent page-sized lanes in this codebase. A
          // nearby marker makes rare editor or modal exceptions explicit during code review.
          let auditStart = max(0, lineIndex - 3)
          let auditWindow = lines[auditStart...lineIndex].joined(separator: "\n")
          guard auditWindow.contains("sipped-primary-layout-exception:") else {
            let relativePath = sourceURL.path.replacingOccurrences(
              of: repositoryURL.path + "/",
              with: ""
            )
            violations.append("\(relativePath):\(lineIndex + 1) uses maxWidth \(width)")
            continue
          }
        }
      }
    }

    XCTAssertTrue(
      violations.isEmpty,
      """
      Page-sized views must use .sippedPrimaryContentLayout() so the 680-point lane stays constant.
      If a dense editor or modal truly needs another width, document it with the audited
      sipped-primary-layout-exception marker. Violations:\n\(violations.joined(separator: "\n"))
      """
    )
  }

  private func swiftSourceURLs(in directoryURL: URL) throws -> [URL] {
    // Enumerating the checked-in Views directory makes this test automatically cover new feature
    // files without maintaining a fragile list of screens by hand.
    guard let enumerator = FileManager.default.enumerator(
      at: directoryURL,
      includingPropertiesForKeys: nil
    ) else {
      throw CocoaError(.fileReadUnknown)
    }

    return enumerator.compactMap { item in
      guard let url = item as? URL, url.pathExtension == "swift" else { return nil }
      return url
    }
  }
}
