import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

nonisolated private enum ShareCardExportLayout {
    // Share images deliberately keep the established 3x export geometry. The point dimensions
    // are part of each request key, so later layout changes cannot reuse stale cached PNG data.
    static let compactWidth: CGFloat = 460
    static let chartWidth: CGFloat = 560
    static let yearHeight: CGFloat = 620
    static let compactHeight: CGFloat = 620
}

// SwiftUI's DynamicTypeSize is converted to a stable value so cache identity is explicit and the
// exact environment can be restored when Transferable asks for data after the view was dismissed.
nonisolated enum ShareImageDynamicType: String, Hashable, Sendable {
    case xSmall
    case small
    case medium
    case large
    case xLarge
    case xxLarge
    case xxxLarge
    case accessibility1
    case accessibility2
    case accessibility3
    case accessibility4
    case accessibility5

    @MainActor
    init(_ size: DynamicTypeSize) {
        self = switch size {
        case .xSmall: .xSmall
        case .small: .small
        case .medium: .medium
        case .large: .large
        case .xLarge: .xLarge
        case .xxLarge: .xxLarge
        case .xxxLarge: .xxxLarge
        case .accessibility1: .accessibility1
        case .accessibility2: .accessibility2
        case .accessibility3: .accessibility3
        case .accessibility4: .accessibility4
        case .accessibility5: .accessibility5
        default: .large
        }
    }

    @MainActor
    var swiftUIValue: DynamicTypeSize {
        switch self {
        case .xSmall: .xSmall
        case .small: .small
        case .medium: .medium
        case .large: .large
        case .xLarge: .xLarge
        case .xxLarge: .xxLarge
        case .xxxLarge: .xxxLarge
        case .accessibility1: .accessibility1
        case .accessibility2: .accessibility2
        case .accessibility3: .accessibility3
        case .accessibility4: .accessibility4
        case .accessibility5: .accessibility5
        }
    }
}

nonisolated struct ShareImageRenderConfiguration: Hashable, Sendable {
    let themeRawValue: String
    let appearanceRawValue: String
    let dynamicType: ShareImageDynamicType
    let localeIdentifier: String
    let scale: Int

    @MainActor
    static func current(dynamicType: DynamicTypeSize, scale: Int = 3) -> Self {
        let style = SippedShareCardStyle.current
        return Self(
            themeRawValue: style.theme.rawValue,
            appearanceRawValue: style.appearance.rawValue,
            dynamicType: ShareImageDynamicType(dynamicType),
            localeIdentifier: Locale.current.identifier,
            scale: scale
        )
    }

    @MainActor
    static func observed(
        shareThemeRawValue: String,
        globalThemeRawValue: String,
        appearanceRawValue: String,
        dynamicType: DynamicTypeSize,
        scale: Int = 3
    ) -> Self {
        // An unset share theme follows the global app theme, matching SippedShareCardStyle.current.
        let theme = SippedAppTheme(rawValue: shareThemeRawValue)
            ?? SippedAppTheme(rawValue: globalThemeRawValue)
            ?? .classic
        let appearance = SippedShareCardAppearanceMode(rawValue: appearanceRawValue) ?? .dark
        return Self(
            themeRawValue: theme.rawValue,
            appearanceRawValue: appearance.rawValue,
            dynamicType: ShareImageDynamicType(dynamicType),
            localeIdentifier: Locale.current.identifier,
            scale: scale
        )
    }

    @MainActor
    var style: SippedShareCardStyle {
        SippedShareCardStyle(
            theme: SippedAppTheme(rawValue: themeRawValue) ?? .classic,
            appearance: SippedShareCardAppearanceMode(rawValue: appearanceRawValue) ?? .dark
        )
    }
}

nonisolated enum ShareImagePayload: Hashable, Sendable {
    case yearReview(YearReviewSummary)
    case sillyAwards([SillyHighlightShareSnapshot], SillyHighlightCategory?)
    case ratingVsSillyAverage([DrinkRatingComparisonShareSnapshot])
    case sillyScorecard(SillyScoreShareSnapshot)

    var kind: ShareImageRenderKind {
        switch self {
        case .yearReview: .yearReview
        case .sillyAwards: .sillyAwards
        case .ratingVsSillyAverage: .ratingVsSillyAverage
        case .sillyScorecard: .sillyScorecard
        }
    }

    var pointWidth: CGFloat {
        switch self {
        case .yearReview, .sillyScorecard: ShareCardExportLayout.compactWidth
        case .sillyAwards, .ratingVsSillyAverage: ShareCardExportLayout.chartWidth
        }
    }

    var pointHeight: CGFloat {
        switch self {
        case .yearReview:
            return ShareCardExportLayout.yearHeight
        case .sillyScorecard:
            return ShareCardExportLayout.compactHeight
        case .sillyAwards(let highlights, _):
            let rows = max(1, Int(ceil(Double(max(highlights.count, 1)) / 2.0)))
            return max(520, CGFloat(rows) * 120 + 220)
        case .ratingVsSillyAverage(let rows):
            let drinkCount = Set(rows.map(\.drinkID)).count
            return max(460, CGFloat(drinkCount) * 36 + 180)
        }
    }
}

nonisolated struct ShareImageRequest: Hashable, Sendable {
    let scope: BrandScope
    let payload: ShareImagePayload
    let configuration: ShareImageRenderConfiguration

    var kind: ShareImageRenderKind { payload.kind }
}

// ShareLink receives a lightweight request. Its DataRepresentation closure is the first place that
// asks for PNG bytes, so destination construction and scrolling never instantiate ImageRenderer.
nonisolated struct ShareImageExport: Transferable, Hashable, Sendable {
    let request: ShareImageRequest

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { export in
            try await ShareImageExportRepository.shared.data(for: export.request)
        }
    }

    @MainActor
    static func yearReview(
        _ summary: YearReviewSummary,
        scope: BrandScope,
        configuration: ShareImageRenderConfiguration
    ) -> Self {
        Self(request: ShareImageRequest(
            scope: scope,
            payload: .yearReview(summary),
            configuration: configuration
        ))
    }

    @MainActor
    static func sillyAwards(
        _ highlights: [SillyHighlightShareSnapshot],
        category: SillyHighlightCategory?,
        scope: BrandScope,
        configuration: ShareImageRenderConfiguration
    ) -> Self {
        Self(request: ShareImageRequest(
            scope: scope,
            payload: .sillyAwards(highlights, category),
            configuration: configuration
        ))
    }

    @MainActor
    static func ratingVsSillyAverage(
        _ rows: [DrinkRatingComparisonShareSnapshot],
        scope: BrandScope,
        configuration: ShareImageRenderConfiguration
    ) -> Self {
        Self(request: ShareImageRequest(
            scope: scope,
            payload: .ratingVsSillyAverage(rows),
            configuration: configuration
        ))
    }

    @MainActor
    static func sillyScorecard(
        _ snapshot: SillyScoreShareSnapshot,
        scope: BrandScope,
        configuration: ShareImageRenderConfiguration
    ) -> Self {
        Self(request: ShareImageRequest(
            scope: scope,
            payload: .sillyScorecard(snapshot),
            configuration: configuration
        ))
    }
}

struct ShareImageExportCacheSnapshot: Equatable, Sendable {
    let entryCount: Int
    let totalByteCount: Int
    let inFlightCount: Int
}

// A small memory-bounded LRU avoids recompressing repeated shares. One in-flight render per export
// kind is retained: identical requests coalesce, while a changed scope/category/style cancels the
// stale request and is the only result eligible to enter the cache.
@MainActor
final class ShareImageExportRepository {
    typealias Renderer = @MainActor @Sendable (ShareImageRequest) async throws -> Data

    static let shared = ShareImageExportRepository()

    private struct CacheEntry {
        let data: Data
        var lastAccess: UInt64
    }

    private struct InFlightRender {
        let id: UUID
        let request: ShareImageRequest
        let task: Task<Data, Error>
    }

    private let maximumEntryCount: Int
    private let maximumByteCount: Int
    private var cache: [ShareImageRequest: CacheEntry] = [:]
    private var inFlight: [ShareImageRenderKind: InFlightRender] = [:]
    private var accessCounter: UInt64 = 0
    private var totalByteCount = 0

    init(maximumEntryCount: Int = 6, maximumByteCount: Int = 64 * 1_024 * 1_024) {
        self.maximumEntryCount = maximumEntryCount
        self.maximumByteCount = maximumByteCount
    }

    func data(for request: ShareImageRequest) async throws -> Data {
        try await data(for: request) { request in
            try await request.renderPNG()
        }
    }

    func data(
        for request: ShareImageRequest,
        renderer: @escaping Renderer
    ) async throws -> Data {
        if var cached = cache[request] {
            accessCounter &+= 1
            cached.lastAccess = accessCounter
            cache[request] = cached
            let trace = ShareImagePerformanceTrace.beginRender(request.kind, cacheHit: true)
            ShareImagePerformanceTrace.endRender(
                trace,
                cacheHit: true,
                byteCount: cached.data.count
            )
            return cached.data
        }

        if let active = inFlight[request.kind], active.request == request {
            return try await awaitValue(of: active, kind: request.kind)
        }

        if let stale = inFlight[request.kind] {
            stale.task.cancel()
            ShareImagePerformanceTrace.cancelRender(request.kind, reason: "superseded")
        }

        let renderID = UUID()
        let task = Task { @MainActor in
            try Task.checkCancellation()
            // Yield once so the share sheet can begin presenting before expensive rasterisation.
            await Task.yield()
            try Task.checkCancellation()
            let trace = ShareImagePerformanceTrace.beginRender(request.kind, cacheHit: false)
            do {
                let data = try await renderer(request)
                try Task.checkCancellation()
                ShareImagePerformanceTrace.endRender(
                    trace,
                    cacheHit: false,
                    byteCount: data.count
                )
                return data
            } catch {
                ShareImagePerformanceTrace.endRender(
                    trace,
                    cacheHit: false,
                    byteCount: nil
                )
                throw error
            }
        }
        let active = InFlightRender(id: renderID, request: request, task: task)
        inFlight[request.kind] = active

        do {
            let data = try await awaitValue(of: active, kind: request.kind)
            guard inFlight[request.kind]?.id == renderID else {
                throw CancellationError()
            }
            inFlight[request.kind] = nil
            insert(data, for: request)
            return data
        } catch {
            if inFlight[request.kind]?.id == renderID {
                inFlight[request.kind] = nil
            }
            if error is CancellationError {
                ShareImagePerformanceTrace.cancelRender(request.kind, reason: "cancelled")
            }
            throw error
        }
    }

    func snapshot() -> ShareImageExportCacheSnapshot {
        ShareImageExportCacheSnapshot(
            entryCount: cache.count,
            totalByteCount: totalByteCount,
            inFlightCount: inFlight.count
        )
    }

    func removeAll() {
        inFlight.values.forEach { $0.task.cancel() }
        inFlight.removeAll()
        cache.removeAll()
        totalByteCount = 0
        accessCounter = 0
    }

    private func awaitValue(
        of active: InFlightRender,
        kind: ShareImageRenderKind
    ) async throws -> Data {
        try await withTaskCancellationHandler {
            try await active.task.value
        } onCancel: {
            active.task.cancel()
            Task { @MainActor in
                ShareImagePerformanceTrace.cancelRender(kind, reason: "consumer-cancelled")
            }
        }
    }

    private func insert(_ data: Data, for request: ShareImageRequest) {
        // An individual oversized image remains shareable but is not cached, keeping memory bounded.
        guard data.count <= maximumByteCount else { return }
        accessCounter &+= 1
        if let replaced = cache.updateValue(
            CacheEntry(data: data, lastAccess: accessCounter),
            forKey: request
        ) {
            totalByteCount -= replaced.data.count
        }
        totalByteCount += data.count

        while cache.count > maximumEntryCount || totalByteCount > maximumByteCount {
            guard let oldest = cache.min(by: { $0.value.lastAccess < $1.value.lastAccess }) else {
                break
            }
            totalByteCount -= oldest.value.data.count
            cache[oldest.key] = nil
        }
    }
}

private struct ShareImageCard: View {
    let request: ShareImageRequest

    @ViewBuilder
    var body: some View {
        let style = request.configuration.style
        switch request.payload {
        case .yearReview(let summary):
            YearReviewShareCard(summary: summary, style: style)
        case .sillyAwards(let highlights, let category):
            SillyAwardsShareCard(
                highlights: highlights,
                selectedCategory: category,
                style: style
            )
        case .ratingVsSillyAverage(let rows):
            RatingVsSillyAverageShareCard(rows: rows, style: style)
        case .sillyScorecard(let snapshot):
            SillyScoreShareCard(snapshot: snapshot, style: style)
        }
    }
}

private extension ShareImageRequest {
    @MainActor
    func renderPNG() async throws -> Data {
        let rasterTrace = ShareImagePerformanceTrace.beginRaster(kind)
        let content = ShareImageCard(request: self)
            .frame(width: payload.pointWidth, height: payload.pointHeight)
            .background(Color.clear)
            .environment(\.dynamicTypeSize, configuration.dynamicType.swiftUIValue)
            .environment(\.locale, Locale(identifier: configuration.localeIdentifier))
            .environment(\.colorScheme, configuration.style.appearance.colorScheme)
        let renderer = ImageRenderer(content: content)
        renderer.scale = CGFloat(configuration.scale)
        renderer.isOpaque = false
        guard let image = renderer.cgImage else {
            ShareImagePerformanceTrace.endRaster(rasterTrace, succeeded: false)
            throw ShareImageExportError.rasterisationFailed
        }
        ShareImagePerformanceTrace.endRaster(rasterTrace, succeeded: true)
        try Task.checkCancellation()

        // PNG compression is Core Graphics work and does not need SwiftUI's main-actor renderer.
        // Moving it to a detached task keeps navigation and scrolling responsive while the share
        // sheet waits for the final bytes, especially for the chart-heavy comparison export.
        let encodingTask = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            return try ShareImagePNGEncoder.encode(image)
        }
        return try await withTaskCancellationHandler {
            let data = try await encodingTask.value
            try Task.checkCancellation()
            return data
        } onCancel: {
            // Propagate a dismissed or superseded share request to compression. ImageIO cannot
            // interrupt a compression call already inside the system framework, but a queued
            // encoder exits before it starts and no cancelled result can reach the cache.
            encodingTask.cancel()
        }
    }
}

nonisolated private enum ShareImagePNGEncoder {
    static func encode(_ image: CGImage) throws -> Data {
        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            mutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw ShareImageExportError.encodingFailed
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw ShareImageExportError.encodingFailed
        }
        return mutableData as Data
    }
}

nonisolated enum ShareImageExportError: Error {
    case rasterisationFailed
    case encodingFailed
}
