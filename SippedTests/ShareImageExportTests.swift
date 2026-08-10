import XCTest
@testable import Sipped

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

@MainActor
final class ShareImageExportTests: XCTestCase {
    func testRequestIdentityIncludesScopeContentCategoryStyleDynamicTypeAndScale() {
        let base = configuration()
        let summary = yearSummary(year: 2026)
        let year = request(scope: .allEnabled, payload: .yearReview(summary), configuration: base)

        XCTAssertNotEqual(
            year,
            request(scope: .brand(.monsterEnergy), payload: .yearReview(summary), configuration: base)
        )
        XCTAssertNotEqual(
            year,
            request(scope: .allEnabled, payload: .yearReview(yearSummary(year: 2025)), configuration: base)
        )
        XCTAssertNotEqual(
            request(scope: .allEnabled, payload: .sillyAwards([], nil), configuration: base),
            request(scope: .allEnabled, payload: .sillyAwards([], .chaos), configuration: base)
        )
        XCTAssertNotEqual(
            year,
            request(
                scope: .allEnabled,
                payload: .yearReview(summary),
                configuration: configuration(theme: .berry)
            )
        )
        XCTAssertNotEqual(
            year,
            request(
                scope: .allEnabled,
                payload: .yearReview(summary),
                configuration: configuration(appearance: .light)
            )
        )
        XCTAssertNotEqual(
            year,
            request(
                scope: .allEnabled,
                payload: .yearReview(summary),
                configuration: configuration(dynamicType: .accessibility3)
            )
        )
        XCTAssertNotEqual(
            year,
            request(
                scope: .allEnabled,
                payload: .yearReview(summary),
                configuration: configuration(localeIdentifier: "fr_FR")
            )
        )
        XCTAssertNotEqual(
            year,
            request(
                scope: .allEnabled,
                payload: .yearReview(summary),
                configuration: configuration(scale: 2)
            )
        )
    }

    func testRepeatedRequestUsesCachedDataWithoutRenderingAgain() async throws {
        let repository = ShareImageExportRepository()
        let probe = RenderProbe()
        let expected = Data([0x53, 0x49, 0x50])
        let exportRequest = request(
            scope: .allEnabled,
            payload: .yearReview(yearSummary(year: 2026))
        )

        let first = try await repository.data(for: exportRequest) { _ in
            probe.count += 1
            return expected
        }
        let second = try await repository.data(for: exportRequest) { _ in
            probe.count += 1
            return Data([0x00])
        }

        XCTAssertEqual(first, expected)
        XCTAssertEqual(second, expected)
        XCTAssertEqual(probe.count, 1)
        XCTAssertEqual(repository.snapshot().entryCount, 1)
    }

    func testIdenticalInFlightRequestsCoalesce() async throws {
        let repository = ShareImageExportRepository()
        let probe = RenderProbe()
        let exportRequest = request(
            scope: .allEnabled,
            payload: .yearReview(yearSummary(year: 2026))
        )

        let first = Task {
            try await repository.data(for: exportRequest) { _ in
                probe.count += 1
                try await Task.sleep(for: .milliseconds(50))
                return Data([0x01])
            }
        }
        await Task.yield()
        let second = Task {
            try await repository.data(for: exportRequest) { _ in
                probe.count += 1
                return Data([0x02])
            }
        }

        let firstData = try await first.value
        let secondData = try await second.value
        XCTAssertEqual(firstData, Data([0x01]))
        XCTAssertEqual(secondData, Data([0x01]))
        XCTAssertEqual(probe.count, 1)
    }

    func testChangedRequestCancelsStaleRenderAndDoesNotCacheItsResult() async throws {
        let repository = ShareImageExportRepository()
        let stale = request(
            scope: .allEnabled,
            payload: .yearReview(yearSummary(year: 2025))
        )
        let current = request(
            scope: .allEnabled,
            payload: .yearReview(yearSummary(year: 2026))
        )

        let staleTask = Task {
            try await repository.data(for: stale) { _ in
                try await Task.sleep(for: .seconds(1))
                return Data([0x01])
            }
        }
        try await Task.sleep(for: .milliseconds(20))
        let currentData = try await repository.data(for: current) { _ in Data([0x02]) }

        do {
            _ = try await staleTask.value
            XCTFail("The superseded render unexpectedly completed.")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(currentData, Data([0x02]))
        XCTAssertEqual(repository.snapshot().entryCount, 1)
        XCTAssertEqual(repository.snapshot().inFlightCount, 0)
    }

    func testCacheEvictsLeastRecentlyUsedEntryWithinCountAndByteBounds() async throws {
        let repository = ShareImageExportRepository(maximumEntryCount: 2, maximumByteCount: 8)
        let probe = RenderProbe()
        let first = request(scope: .allEnabled, payload: .yearReview(yearSummary(year: 2024)))
        let second = request(scope: .allEnabled, payload: .yearReview(yearSummary(year: 2025)))
        let third = request(scope: .allEnabled, payload: .yearReview(yearSummary(year: 2026)))

        for exportRequest in [first, second, third] {
            _ = try await repository.data(for: exportRequest) { _ in
                probe.count += 1
                return Data(repeating: UInt8(probe.count), count: 4)
            }
        }
        _ = try await repository.data(for: first) { _ in
            probe.count += 1
            return Data(repeating: 0x04, count: 4)
        }

        XCTAssertEqual(probe.count, 4)
        XCTAssertEqual(repository.snapshot().entryCount, 2)
        XCTAssertEqual(repository.snapshot().totalByteCount, 8)
    }

    func testYearReviewPNGUsesConfiguredThreeTimesPixelDimensions() async throws {
        let repository = ShareImageExportRepository()
        let exportRequest = request(
            scope: .allEnabled,
            payload: .yearReview(yearSummary(year: 2026)),
            configuration: configuration(scale: 3)
        )

        let data = try await repository.data(for: exportRequest)
        let dimensions = try pngPixelDimensions(data)

        XCTAssertEqual(dimensions.width, 1_380)
        XCTAssertEqual(dimensions.height, 1_860)
    }

    func testEverySillyStatsPayloadProducesItsConfiguredPNGGeometry() async throws {
        let repository = ShareImageExportRepository()
        let highlights = (1...3).map { index in
            SillyHighlightShareSnapshot(
                title: "Award \(index)",
                systemImage: "sparkles",
                displayText: "Drink \(index)",
                criteria: "Criteria \(index)",
                color: .danger
            )
        }
        let comparisons = [
            DrinkRatingComparisonShareSnapshot(
                drinkID: "one",
                series: "Rating",
                score: 4.5,
                displayName: "Drink One"
            ),
            DrinkRatingComparisonShareSnapshot(
                drinkID: "one",
                series: "Silly Avg",
                score: 4,
                displayName: "Drink One"
            ),
            DrinkRatingComparisonShareSnapshot(
                drinkID: "two",
                series: "Rating",
                score: 3.5,
                displayName: "Drink Two"
            ),
            DrinkRatingComparisonShareSnapshot(
                drinkID: "two",
                series: "Silly Avg",
                score: 3,
                displayName: "Drink Two"
            ),
        ]
        let score = SillyScoreShareSnapshot(
            displayName: "Drink One",
            tasteRating: 4.5,
            canDesignRating: 4,
            chaosRating: 3.5,
            emotionalAttachmentRating: 3,
            average: 3.75
        )
        let cases: [(ShareImagePayload, width: Int, height: Int)] = [
            (.sillyAwards(highlights, .chaos), 1_680, 1_560),
            (.ratingVsSillyAverage(comparisons), 1_680, 1_380),
            (.sillyScorecard(score), 1_380, 1_860),
        ]

        for (payload, expectedWidth, expectedHeight) in cases {
            let data = try await repository.data(
                for: request(scope: .allEnabled, payload: payload)
            )
            let dimensions = try pngPixelDimensions(data)
            XCTAssertEqual(dimensions.width, expectedWidth)
            XCTAssertEqual(dimensions.height, expectedHeight)
            XCTAssertGreaterThan(data.count, 1_024)
        }
    }

    private func request(
        scope: BrandScope,
        payload: ShareImagePayload,
        configuration: ShareImageRenderConfiguration? = nil
    ) -> ShareImageRequest {
        ShareImageRequest(
            scope: scope,
            payload: payload,
            configuration: configuration ?? self.configuration()
        )
    }

    private func configuration(
        theme: SippedAppTheme = .classic,
        appearance: SippedShareCardAppearanceMode = .dark,
        dynamicType: ShareImageDynamicType = .large,
        localeIdentifier: String = "en_GB",
        scale: Int = 3
    ) -> ShareImageRenderConfiguration {
        ShareImageRenderConfiguration(
            themeRawValue: theme.rawValue,
            appearanceRawValue: appearance.rawValue,
            dynamicType: dynamicType,
            localeIdentifier: localeIdentifier,
            scale: scale
        )
    }

    private func yearSummary(year: Int) -> YearReviewSummary {
        YearReviewSummary(
            year: year,
            totalCans: 42,
            topFlavour: "Mango",
            topRated: "Pipeline Punch",
            longestStreak: 7,
            estimatedSpend: 84,
            isRecordTotalCans: false,
            isRecordTopRated: false,
            isRecordLongestStreak: false,
            isRecordEstimatedSpend: false
        )
    }

    private func pngPixelDimensions(_ data: Data) throws -> (width: Int, height: Int) {
        #if canImport(UIKit)
        let image = try XCTUnwrap(UIImage(data: data)?.cgImage)
        return (image.width, image.height)
        #elseif canImport(AppKit)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: data))
        return (bitmap.pixelsWide, bitmap.pixelsHigh)
        #endif
    }
}

@MainActor
private final class RenderProbe {
    // A reference counter lets @Sendable test renderers record coalescing without unsafe mutable
    // value captures.
    var count = 0
}
