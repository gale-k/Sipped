import Foundation
import XCTest

final class StatsNavigationSourceTests: XCTestCase {
    func testStatsNavigationLinksPublishOnlyTypedAppRoutes() throws {
        let repositoryURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let viewsURL = repositoryURL.appendingPathComponent("Sipped/Views", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(
            at: viewsURL,
            includingPropertiesForKeys: nil
        )
        let statsSources = files.filter {
            $0.pathExtension == "swift" && $0.deletingPathExtension().lastPathComponent.hasPrefix("Stats")
        }
        let navigationLinkExpression = try NSRegularExpression(
            pattern: #"NavigationLink\s*\(\s*value:\s*([^,\)\n]+)"#
        )
        var violations: [String] = []

        for sourceURL in statsSources {
            let source = try String(contentsOf: sourceURL, encoding: .utf8)
            let sourceRange = NSRange(source.startIndex..<source.endIndex, in: source)
            for match in navigationLinkExpression.matches(in: source, range: sourceRange) {
                guard
                    let valueRange = Range(match.range(at: 1), in: source),
                    let matchRange = Range(match.range, in: source)
                else { continue }

                let value = source[valueRange].trimmingCharacters(in: .whitespacesAndNewlines)
                guard !value.hasPrefix("AppRoute.") else { continue }
                let lineNumber = source[..<matchRange.lowerBound]
                    .reduce(into: 1) { count, character in
                        if character == "\n" { count += 1 }
                    }
                // Stats owns a NavigationStack<[AppRoute]>. Publishing any other value type can
                // compile successfully but has no matching destination and fails only after a tap;
                // matching across whitespace also protects links formatted over several lines.
                violations.append("\(sourceURL.lastPathComponent):\(lineNumber): \(value)")
            }
        }

        XCTAssertTrue(
            violations.isEmpty,
            """
            Stats NavigationLink values must be explicit AppRoute cases. Child drink controls must
            call StatsView.openTrackedDrink(_:) so the exact live record is captured first.
            Violations:\n\(violations.joined(separator: "\n"))
            """
        )
    }
}
