import Foundation
import Combine
import SwiftUI

nonisolated struct DrinkDetailPhotoRequest: Sendable {
    let photoData: Data
    let cacheKey: String
    let maxPixelSize: Double
    let accessibilityLabel: String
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
}

@MainActor
final class DrinkDetailPhotoLoader: ObservableObject {
    typealias ImageProvider = (DrinkDetailPhotoRequest) async -> PlatformImage?

    @Published private(set) var activeKey: String?
    @Published private(set) var loadedPhoto: LoadedDrinkDetailPhoto?
    @Published private(set) var progressKey: String?
    @Published private(set) var unavailableKey: String?

    private var progressTask: Task<Void, Never>?

    func displayedPhoto(for request: DrinkDetailPhotoRequest?) -> LoadedDrinkDetailPhoto? {
        guard let request else { return nil }
        if let loadedPhoto, loadedPhoto.cacheKey == request.cacheKey {
            return LoadedDrinkDetailPhoto(
                cacheKey: request.cacheKey,
                accessibilityLabel: request.accessibilityLabel,
                image: loadedPhoto.image
            )
        }

        // Prefetched and previously displayed images can be used during the same render pass. This
        // avoids a placeholder frame while SwiftUI schedules the request's `.task(id:)` work.
        guard let image = ThumbnailCache.memoryImage(forKey: request.cacheKey) else { return nil }
        return LoadedDrinkDetailPhoto(
            cacheKey: request.cacheKey,
            accessibilityLabel: request.accessibilityLabel,
            image: image
        )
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
        progressTask?.cancel()
        progressTask = nil
        progressKey = nil
        unavailableKey = nil
        activeKey = request?.cacheKey

        guard let request else {
            loadedPhoto = nil
            return
        }

        if let memoryImage = ThumbnailCache.memoryImage(forKey: request.cacheKey) {
            loadedPhoto = LoadedDrinkDetailPhoto(
                cacheKey: request.cacheKey,
                accessibilityLabel: request.accessibilityLabel,
                image: memoryImage
            )
            return
        }

        // Clearing the old decoded reference immediately guarantees that a new can can never draw
        // the previous can's photo while its own disk lookup or downsample is still running.
        loadedPhoto = nil
        let requestedKey = request.cacheKey
        progressTask = Task { [weak self] in
            // Fast memory and disk hits should not flash a spinner. Only work that remains pending
            // beyond a short perceptual threshold publishes the lightweight progress state.
            try? await Task.sleep(for: .milliseconds(140))
            guard !Task.isCancelled, let self, self.activeKey == requestedKey else { return }
            self.progressKey = requestedKey
        }

        let image: PlatformImage?
        if let imageProvider {
            image = await imageProvider(request)
        } else {
            image = await ThumbnailCache.image(
                for: request.photoData,
                key: request.cacheKey,
                maxPixelSize: CGFloat(request.maxPixelSize)
            )
        }

        // A superseded task may complete after cancellation if its platform decode was already in
        // progress. Both cancellation and key identity must agree before publishing the result.
        guard !Task.isCancelled, activeKey == requestedKey else { return }
        progressTask?.cancel()
        progressTask = nil
        progressKey = nil

        guard let image else {
            unavailableKey = requestedKey
            return
        }

        loadedPhoto = LoadedDrinkDetailPhoto(
            cacheKey: requestedKey,
            accessibilityLabel: request.accessibilityLabel,
            image: image
        )
    }
}
