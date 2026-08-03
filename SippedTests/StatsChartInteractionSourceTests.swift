import Foundation
import XCTest

final class StatsChartInteractionSourceTests: XCTestCase {
    func testEverySelectableStatsChartAlsoSupportsPhoneTaps() throws {
        let repositoryURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let viewsURL = repositoryURL.appendingPathComponent("Sipped/Views", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(
            at: viewsURL,
            includingPropertiesForKeys: nil
        )
        let statsSources = files.filter {
            $0.pathExtension == "swift"
                && $0.deletingPathExtension().lastPathComponent.hasPrefix("Stats")
        }
        let source = try statsSources
            .map { try String(contentsOf: $0, encoding: .utf8) }
            .joined(separator: "\n")

        // Every native selection dimension has one matching ordinary-tap adapter. Equal counts
        // ensure a newly selectable Stats chart cannot silently return to hold-only interaction.
        XCTAssertEqual(
            source.occurrences(of: ".chartXSelection("),
            source.occurrences(of: ".sippedPhoneChartTapSelection(.x)")
        )
        XCTAssertEqual(
            source.occurrences(of: ".chartYSelection("),
            source.occurrences(of: ".sippedPhoneChartTapSelection(.y)")
        )
        XCTAssertEqual(
            source.occurrences(of: ".chartAngleSelection("),
            source.occurrences(of: ".sippedPhoneChartTapSelection(.angle)")
        )
    }
}

private extension String {
    func occurrences(of value: String) -> Int {
        components(separatedBy: value).count - 1
    }
}
