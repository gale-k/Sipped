import Foundation
import Combine
import SwiftUI

nonisolated struct DrinkDetailPhotoRequest: Sendable {
    let photoData: Data
    let cacheKey: String
    let maxPixelSize: Double
    let accessibilityLabel: String
}

// Cache provenance is carried into the visible phase so timings explain whether the route loaded
// anything or simply reused an already-decoded image.
nonisolated enum DrinkDetailPhotoSource: String, Equatable, Sendable {
    case memory
    case disk
    case generated
    case provided
}

// Every state is keyed to the exact photo request. Consumers can therefore reject a late spinner,
// unavailable result, or bitmap just as strictly as they reject stale artwork.
nonisolated enum DrinkDetailPhotoPhase: Equatable, Sendable {
    case idle
    case noPhoto
    case loading(key: String)
    case progress(key: String)
    case ready(key: String, source: DrinkDetailPhotoSource)
    case unavailable(key: String)

    var isTerminal: Bool {
        switch self {
        case .noPhoto, .ready, .unavailable: true
        case .idle, .loading, .progress: false
        }
    }

    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    func belongs(to expectedKey: String?) -> Bool {
        switch self {
        case .noPhoto:
            return expectedKey == nil
        case .loading(let key), .progress(let key), .ready(let key, _), .unavailable(let key):
            return key == expectedKey
        case .idle:
            return true
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .idle: "Can Detail thumbnail pending"
        case .noPhoto: "Can Detail has no photo"
        case .loading: "Can Detail thumbnail loading"
        case .progress: "Can Detail thumbnail showing progress"
        case .ready(_, let source): "Can Detail thumbnail ready from \(source.rawValue)"
        case .unavailable: "Can Detail thumbnail unavailable"
        }
    }
}

nonisolated enum DrinkDetailPhotoPrefetchPlanner {
    static func adjacentIndices(currentIndex: Int?, count: Int) -> [Int] {
        guard let currentIndex, count > 1, (0..<count).contains(currentIndex) else { return [] }

        // Returning only direct neighbours places a hard, testable bound on speculative decoding.
        var indices: [Int] = []
        if currentIndex > 0 { indices.append(currentIndex - 1) }
        if currentIndex + 1 < count { indices.append(currentIndex + 1) }
        return indices
    }
}

struct LoadedDrinkDetailPhoto {
    let cacheKey: String
    let accessibilityLabel: String
    let image: PlatformImage
    let source: DrinkDetailPhotoSource
}

@MainActor
final class DrinkDetailPhotoLoader: ObservableObject {
    typealias ImageProvider = (DrinkDetailPhotoRequest) async -> PlatformImage?
    typealias ProgressWaiter = @Sendable () async -> Bool

    @Published private(set) var activeKey: String?
    @Published private(set) var loadedPhoto: LoadedDrinkDetailPhoto?
    @Published private(set) var progressKey: String?
    @Published private(set) var unavailableKey: String?
    @Published private(set) var phase: DrinkDetailPhotoPhase = .idle

    private var progressTask: Task<Void, Never>?
    private var activeLoadID: UUID?
    private let waitBeforeShowingProgress: ProgressWaiter

    init(
        waitBeforeShowingProgress: @escaping ProgressWaiter = {
            do {
                // This is an anti-flicker threshold, not a fallback loading delay. A cache result
                // can publish at any point before it without waiting for the threshold to expire.
                try await Task.sleep(for: .milliseconds(140))
                return true
            } catch {
                return false
            }
        }
    ) {
        self.waitBeforeShowingProgress = waitBeforeShowingProgress
    }

    func displayedPhoto(for request: DrinkDetailPhotoRequest?) -> LoadedDrinkDetailPhoto? {
        guard let request else { return nil }
        if let loadedPhoto, loadedPhoto.cacheKey == request.cacheKey {
            return LoadedDrinkDetailPhoto(
                cacheKey: request.cacheKey,
                accessibilityLabel: request.accessibilityLabel,
                image: loadedPhoto.image,
                source: loadedPhoto.source
            )
        }

        // Prefetched and previously displayed images can be used during the same render pass. This
        // avoids a placeholder frame while SwiftUI schedules the request's `.task(id:)` work.
        guard let image = ThumbnailCache.memoryImage(forKey: request.cacheKey) else { return nil }
        return LoadedDrinkDetailPhoto(
            cacheKey: request.cacheKey,
            accessibilityLabel: request.accessibilityLabel,
            image: image,
            source: .memory
        )
    }

    func resolvedPhase(for request: DrinkDetailPhotoRequest?) -> DrinkDetailPhotoPhase {
        guard let request else { return .noPhoto }
        if let loadedPhoto, loadedPhoto.cacheKey == request.cacheKey {
            return .ready(key: request.cacheKey, source: loadedPhoto.source)
        }
        if ThumbnailCache.memoryImage(forKey: request.cacheKey) != nil {
            return .ready(key: request.cacheKey, source: .memory)
        }
        guard phase.belongs(to: request.cacheKey) else {
            return .loading(key: request.cacheKey)
        }
        return phase == .idle ? .loading(key: request.cacheKey) : phase
    }

    func shouldShowProgress(for request: DrinkDetailPhotoRequest?) -> Bool {
        guard let request else { return false }
        return progressKey == request.cacheKey
    }

    func isUnavailable(for request: DrinkDetailPhotoRequest?) -> Bool {
        guard let request else { return false }
        return unavailableKey == request.cacheKey
    }

    func load(
        _ request: DrinkDetailPhotoRequest?,
        imageProvider: ImageProvider? = nil
    ) async {
        cancelProgressTask()
        progressKey = nil
        unavailableKey = nil
        activeKey = request?.cacheKey

        guard let request else {
            activeLoadID = nil
            loadedPhoto = nil
            phase = .noPhoto
            return
        }
        let loadID = UUID()
        activeLoadID = loadID

        if let memoryImage = ThumbnailCache.memoryImage(forKey: request.cacheKey) {
            loadedPhoto = LoadedDrinkDetailPhoto(
                cacheKey: request.cacheKey,
                accessibilityLabel: request.accessibilityLabel,
                image: memoryImage,
                source: .memory
            )
            phase = .ready(key: request.cacheKey, source: .memory)
            return
        }

        // Clearing the old decoded reference immediately guarantees that a new can can never draw
        // the previous can's photo while its own disk lookup or downsample is still running.
        loadedPhoto = nil
        let requestedKey = request.cacheKey
        phase = .loading(key: requestedKey)
        progressTask = Task { [weak self] in
            // Fast memory and disk hits should not flash a spinner. Only work that remains pending
            // beyond a short perceptual threshold publishes the lightweight progress state.
            guard let self, await self.waitBeforeShowingProgress(), !Task.isCancelled,
                  self.activeKey == requestedKey else { return }
            self.progressKey = requestedKey
            self.phase = .progress(key: requestedKey)
        }

        let result: ResolvedImage? = await withTaskCancellationHandler {
            if let imageProvider {
                return await imageProvider(request).map {
                    ResolvedImage(image: $0, source: .provided)
                }
            }
            return await ThumbnailCache.imageResult(
                for: request.photoData,
                key: request.cacheKey,
                maxPixelSize: CGFloat(request.maxPixelSize)
            ).map {
                ResolvedImage(image: $0.image, source: DrinkDetailPhotoSource($0.source))
            }
        } onCancel: { [self] in
            // Cancellation handlers are not MainActor-isolated. Hop back explicitly and clear only
            // the matching generation so a same-key retry cannot be cancelled by its predecessor.
            Task { @MainActor [self] in
                cancelPendingState(for: requestedKey, loadID: loadID)
            }
        }

        // A superseded task may complete after cancellation if its platform decode was already in
        // progress. Both cancellation and key identity must agree before publishing the result.
        guard !Task.isCancelled,
              activeKey == requestedKey,
              activeLoadID == loadID else {
            cancelPendingState(for: requestedKey, loadID: loadID)
            return
        }
        cancelProgressTask()
        progressKey = nil

        guard let result else {
            unavailableKey = requestedKey
            phase = .unavailable(key: requestedKey)
            return
        }

        loadedPhoto = LoadedDrinkDetailPhoto(
            cacheKey: requestedKey,
            accessibilityLabel: request.accessibilityLabel,
            image: result.image,
            source: result.source
        )
        phase = .ready(key: requestedKey, source: result.source)
    }

    private func cancelProgressTask() {
        progressTask?.cancel()
        progressTask = nil
    }

    private func cancelPendingState(for requestedKey: String, loadID: UUID) {
        guard activeKey == requestedKey, activeLoadID == loadID else { return }
        cancelProgressTask()
        progressKey = nil
        unavailableKey = nil
        phase = .idle
        activeKey = nil
        activeLoadID = nil
    }

    // This local wrapper documents the actor hand-off for platform image references returned by a
    // test provider or ThumbnailCache's completed utility worker.
    private struct ResolvedImage: @unchecked Sendable {
        let image: PlatformImage
        let source: DrinkDetailPhotoSource
    }
}

private extension DrinkDetailPhotoSource {
    init(_ source: ThumbnailCache.LoadSource) {
        switch source {
        case .memory: self = .memory
        case .disk: self = .disk
        case .generated: self = .generated
        }
    }
}
