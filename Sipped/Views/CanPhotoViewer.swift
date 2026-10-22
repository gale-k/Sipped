import SwiftUI

struct CanPhotoViewerItem: Identifiable {
    let id: UUID
    let cacheKey: String
    let accessibilityLabel: String
    let previewImage: PlatformImage?
    let loadPhotoData: () async -> Data?
}

struct CanPhotoViewerPresentation: Identifiable {
    let items: [CanPhotoViewerItem]
    let initialID: UUID

    // The primary request key matches the detail header's transition source identity.
    var id: String {
        items.first(where: { $0.id == initialID })?.cacheKey ?? "empty"
    }
}

nonisolated enum CanPhotoViewerGeometry {
    static let minimumScale: CGFloat = 1
    static let maximumScale: CGFloat = 4
    static let doubleTapScale: CGFloat = 2.5

    static func clampedScale(_ scale: CGFloat) -> CGFloat {
        min(max(scale, minimumScale), maximumScale)
    }

    static func fittedSize(imageSize: CGSize, viewportSize: CGSize) -> CGSize {
        guard imageSize.width > 0,
              imageSize.height > 0,
              viewportSize.width > 0,
              viewportSize.height > 0 else {
            return .zero
        }

        let fitScale = min(
            viewportSize.width / imageSize.width,
            viewportSize.height / imageSize.height
        )
        return CGSize(
            width: imageSize.width * fitScale,
            height: imageSize.height * fitScale
        )
    }

    static func clampedOffset(
        _ offset: CGSize,
        imageSize: CGSize,
        viewportSize: CGSize,
        scale: CGFloat
    ) -> CGSize {
        let resolvedScale = clampedScale(scale)
        guard resolvedScale > minimumScale else { return .zero }

        // Aspect-fit dimensions establish how much scaled content extends beyond each viewport
        // edge. Limiting translation to half that overflow prevents blank space from being dragged
        // into view while still allowing every zoomed image edge to be inspected.
        let fitted = fittedSize(imageSize: imageSize, viewportSize: viewportSize)
        let horizontalLimit = max((fitted.width * resolvedScale - viewportSize.width) / 2, 0)
        let verticalLimit = max((fitted.height * resolvedScale - viewportSize.height) / 2, 0)
        return CGSize(
            width: min(max(offset.width, -horizontalLimit), horizontalLimit),
            height: min(max(offset.height, -verticalLimit), verticalLimit)
        )
    }
}

// The gallery deliberately decodes at most the selected page plus one neighbour on either side.
// Keeping this calculation pure makes the memory bound directly regression-testable.
nonisolated enum CanPhotoViewerGalleryPlanner {
    static func adjacentIndices(selectedIndex: Int, count: Int) -> [Int] {
        guard count > 0 else { return [] }
        let selected = min(max(selectedIndex, 0), count - 1)
        return Array(max(0, selected - 1)...min(count - 1, selected + 1))
    }
}

struct CanPhotoViewer: View {
    let presentation: CanPhotoViewerPresentation
    let transitionNamespace: Namespace.ID
    let onDismissRequested: (() -> Void)?
    let onImagePhaseChange: ((DrinkDetailPhotoPhase) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var photoLoader = DrinkDetailPhotoLoader()
    @State private var settledScale: CGFloat = CanPhotoViewerGeometry.minimumScale
    @State private var settledOffset: CGSize = .zero
    @State private var selectedID: UUID
    @State private var nearbyPreviews: [UUID: PlatformImage] = [:]
    @State private var unavailableKeys: Set<String> = []
    @GestureState private var gestureScale: CGFloat = 1
    @GestureState private var gestureTranslation: CGSize = .zero

    init(
        presentation: CanPhotoViewerPresentation,
        transitionNamespace: Namespace.ID,
        onDismissRequested: (() -> Void)? = nil,
        onImagePhaseChange: ((DrinkDetailPhotoPhase) -> Void)? = nil
    ) {
        self.presentation = presentation
        self.transitionNamespace = transitionNamespace
        self.onDismissRequested = onDismissRequested
        self.onImagePhaseChange = onImagePhaseChange
        _selectedID = State(initialValue: presentation.initialID)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                TabView(selection: $selectedID) {
                    ForEach(presentation.items) { item in
                        // Keep one viewport-sized page through loading, preview, full-image and
                        // unavailable states. A placeholder's intrinsic size must never change the
                        // pager's layout while it is settling onto a newly selected photo.
                        ZStack {
                            photoPage(item, viewportSize: proxy.size)
                        }
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .tag(item.id)
                    }
                }
                #if os(iOS)
                .tabViewStyle(.page(indexDisplayMode: .never))
                #endif
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
            .clipped()
            .overlay(alignment: .topTrailing) {
                closeButton
                    .padding(16)
            }
            .overlay(alignment: .top) {
                if presentation.items.count > 1 {
                    Text(positionDescription)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(.black.opacity(0.7), in: Capsule())
                        .padding(16)
                        .accessibilityIdentifier("can-photo-viewer.position")
                }
            }
        }
        .photoViewerBackdrop()
        // Pinching inward belongs exclusively to the photo zoom interaction. Disabling the
        // presentation's interactive dismissal prevents that gesture from closing the viewer;
        // Close and Escape remain the deliberate dismissal controls.
        .interactiveDismissDisabled()
        .task(id: selectedID) {
            let selected = selectedItem
            unavailableKeys.remove(selected.cacheKey)
            // Keep an already-visible small preview during the selected page's original read.
            let retainedIDs = Set(adjacentItems.map(\.id))
            nearbyPreviews = nearbyPreviews.filter { retainedIDs.contains($0.key) }
            // Publish the selected full image before speculative neighbour work. The loader retains
            // it independently of NSCache so neighbours cannot evict the visible page's pixels.
            if let cached = ThumbnailCache.memoryImage(forKey: selected.cacheKey) {
                await photoLoader.load(
                    DrinkDetailPhotoRequest(photoData: Data(), cacheKey: selected.cacheKey, maxPixelSize: 4096,
                                            accessibilityLabel: selected.accessibilityLabel),
                    imageProvider: { _ in cached }
                )
            } else if let data = await selected.loadPhotoData(), !Task.isCancelled {
                await photoLoader.load(DrinkDetailPhotoRequest(
                    photoData: data, cacheKey: selected.cacheKey, maxPixelSize: 4096,
                    accessibilityLabel: selected.accessibilityLabel
                ))
            } else if !Task.isCancelled {
                unavailableKeys.insert(selected.cacheKey)
            }
            for item in adjacentItems where item.id != selected.id {
                guard !Task.isCancelled else { return }
                let previewKey = item.cacheKey + "-preview-720"
                let image: PlatformImage?
                if let cached = ThumbnailCache.memoryImage(forKey: previewKey) {
                    image = cached
                } else if let data = await item.loadPhotoData(), !Task.isCancelled {
                    image = await ThumbnailCache.image(for: data, key: previewKey, maxPixelSize: 720)
                } else { image = nil }
                guard !Task.isCancelled else { return }
                nearbyPreviews[item.id] = image
            }
        }
        .onChange(of: selectedPhase, initial: true) {
            _, newPhase in
            // The fitted preview remains immediately visible; this callback measures only when the
            // separate 4096-pixel viewer request has actually become ready or unavailable.
            onImagePhaseChange?(newPhase)
        }
        .onChange(of: selectedID) { _, _ in
            settledScale = CanPhotoViewerGeometry.minimumScale
            settledOffset = .zero
        }
        .overlay(alignment: .topLeading) {
            // The fitted preview is immediately useful; the separate image callback above records
            // completion of the full-resolution async upgrade without blocking interactivity.
            ZStack {
                SippedTransitionPerformanceTransportOverlay()
                SippedTransitionDestinationProbe(
                    scenarios: [.photoViewerPresent],
                    marksFirstFrameAndInteractive: true
                )
            }
        }
        .photoViewerExitCommand(perform: dismissViewer)
        .photoViewerNavigationTransition(
            sourceID: presentation.id,
            namespace: transitionNamespace
        )
    }

    private var selectedItem: CanPhotoViewerItem {
        presentation.items.first(where: { $0.id == selectedID }) ?? presentation.items[0]
    }

    private var selectedPhase: DrinkDetailPhotoPhase {
        let key = selectedItem.cacheKey
        if let photo = photoLoader.loadedPhoto, photo.cacheKey == key {
            return .ready(key: key, source: photo.source)
        }
        if ThumbnailCache.memoryImage(forKey: key) != nil { return .ready(key: key, source: .memory) }
        if unavailableKeys.contains(key) { return .unavailable(key: key) }
        return photoLoader.phase.belongs(to: key) && photoLoader.phase != .idle
            ? photoLoader.phase : .loading(key: key)
    }

    private var selectedIndex: Int {
        presentation.items.firstIndex(where: { $0.id == selectedID }) ?? 0
    }

    private var positionDescription: String {
        "Photo \(selectedIndex + 1) of \(presentation.items.count)"
    }

    private var adjacentItems: [CanPhotoViewerItem] {
        CanPhotoViewerGalleryPlanner.adjacentIndices(
            selectedIndex: selectedIndex,
            count: presentation.items.count
        ).map { presentation.items[$0] }
    }

    @ViewBuilder
    private func photoPage(_ item: CanPhotoViewerItem, viewportSize: CGSize) -> some View {
        // Only the selected page may retain a full viewer bitmap. Off-screen page views use small
        // previews, so TabView cannot defeat NSCache eviction by retaining every visited original.
        let loaded = item.id == selectedID ? photoLoader.loadedPhoto.flatMap {
            $0.cacheKey == item.cacheKey ? $0.image : nil
        } ?? ThumbnailCache.memoryImage(forKey: item.cacheKey) : nil
        if let image = loaded
            ?? nearbyPreviews[item.id] ?? ThumbnailCache.memoryImage(forKey: item.cacheKey + "-preview-720") ?? item.previewImage {
            imagePage(image, item: item, viewportSize: viewportSize)
        } else if unavailableKeys.contains(item.cacheKey) || photoLoader.unavailableKey == item.cacheKey {
            Label("Photo unavailable", systemImage: "photo.badge.exclamationmark")
                .foregroundStyle(.white)
                .accessibilityIdentifier("can-photo-viewer.unavailable")
        } else {
            ProgressView().tint(.white).accessibilityLabel("Loading photo")
        }
    }

    private func imagePage(_ image: PlatformImage, item: CanPhotoViewerItem, viewportSize: CGSize) -> some View {
        let effectiveScale = CanPhotoViewerGeometry.clampedScale(settledScale * gestureScale)
        let proposedOffset = CGSize(
            width: settledOffset.width + (effectiveScale > 1 ? gestureTranslation.width : 0),
            height: settledOffset.height + (effectiveScale > 1 ? gestureTranslation.height : 0)
        )
        let effectiveOffset = CanPhotoViewerGeometry.clampedOffset(
            proposedOffset,
            imageSize: image.size,
            viewportSize: viewportSize,
            scale: effectiveScale
        )

        return platformImageView(image)
            .resizable()
            .scaledToFit()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .scaleEffect(effectiveScale)
            .offset(effectiveOffset)
            .contentShape(Rectangle())
            .simultaneousGesture(magnifyGesture(imageSize: image.size, viewportSize: viewportSize))
            // At the fitted scale the pager owns horizontal drags. Enabling image panning only
            // after zoom prevents its drag recogniser from swallowing the gallery swipe gesture.
            .simultaneousGesture(
                dragGesture(imageSize: image.size, viewportSize: viewportSize),
                isEnabled: settledScale > CanPhotoViewerGeometry.minimumScale
            )
            .onTapGesture(count: 2) {
                toggleDoubleTapZoom(imageSize: image.size, viewportSize: viewportSize)
            }
            .accessibilityLabel(item.accessibilityLabel)
            .accessibilityHint("Swipe left or right for photos. Pinch or double-tap to zoom.")
            .accessibilityValue("\(positionDescription), zoom \(Int((effectiveScale * 100).rounded())) percent")
            .accessibilityIdentifier("can-photo-viewer.image")
            .accessibilityZoomAction { action in
                adjustAccessibleZoom(
                    direction: action.direction,
                    imageSize: image.size,
                    viewportSize: viewportSize
                )
            }
    }

    private var closeButton: some View {
        Button {
            dismissViewer()
        } label: {
            Image(systemName: "xmark")
                .font(.headline.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(.black.opacity(0.7), in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.32), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
        .accessibilityLabel("Close photo viewer")
        .accessibilityHint("Returns to the can details.")
        .accessibilityIdentifier("can-photo-viewer.close")
    }

    private func dismissViewer() {
        // Start the dismissal trace before changing presentation state. Can Detail's still-mounted
        // destination probe will report the returning frame and UIKit coordinator completion.
        onDismissRequested?()
        dismiss()
    }

    private func magnifyGesture(imageSize: CGSize, viewportSize: CGSize) -> some Gesture {
        MagnifyGesture()
            .updating($gestureScale) { value, state, _ in
                state = value.magnification
            }
            .onEnded { value in
                let newScale = CanPhotoViewerGeometry.clampedScale(
                    settledScale * value.magnification
                )
                commitGestureScale(newScale, imageSize: imageSize, viewportSize: viewportSize)
            }
    }

    private func dragGesture(imageSize: CGSize, viewportSize: CGSize) -> some Gesture {
        DragGesture()
            .updating($gestureTranslation) { value, state, _ in
                // A fitted image is already fully visible at 1x, so drag input intentionally has no
                // effect until magnification creates content outside the viewport.
                if CanPhotoViewerGeometry.clampedScale(settledScale * gestureScale) > 1 {
                    state = value.translation
                }
            }
            .onEnded { value in
                guard settledScale > 1 else {
                    settledOffset = .zero
                    return
                }
                settledOffset = CanPhotoViewerGeometry.clampedOffset(
                    CGSize(
                        width: settledOffset.width + value.translation.width,
                        height: settledOffset.height + value.translation.height
                    ),
                    imageSize: imageSize,
                    viewportSize: viewportSize,
                    scale: settledScale
                )
            }
    }

    private func toggleDoubleTapZoom(imageSize: CGSize, viewportSize: CGSize) {
        let target = settledScale > 1
            ? CanPhotoViewerGeometry.minimumScale
            : CanPhotoViewerGeometry.doubleTapScale
        applyScale(target, imageSize: imageSize, viewportSize: viewportSize)
    }

    private func adjustAccessibleZoom(
        direction: AccessibilityZoomGestureAction.Direction,
        imageSize: CGSize,
        viewportSize: CGSize
    ) {
        let step: CGFloat = direction == .zoomIn ? 0.5 : -0.5
        applyScale(settledScale + step, imageSize: imageSize, viewportSize: viewportSize)
    }

    private func applyScale(_ scale: CGFloat, imageSize: CGSize, viewportSize: CGSize) {
        let clamped = CanPhotoViewerGeometry.clampedScale(scale)
        let updates = {
            settledScale = clamped
            settledOffset = CanPhotoViewerGeometry.clampedOffset(
                settledOffset,
                imageSize: imageSize,
                viewportSize: viewportSize,
                scale: clamped
            )
        }
        if reduceMotion {
            updates()
        } else {
            // Programmatic zooms use a non-overshooting curve so both enlargement and return to
            // the fitted size move at a steady visual pace without a spring bounce at either end.
            withAnimation(.smooth(duration: 0.26), updates)
        }
    }

    private func commitGestureScale(
        _ scale: CGFloat,
        imageSize: CGSize,
        viewportSize: CGSize
    ) {
        let clamped = CanPhotoViewerGeometry.clampedScale(scale)
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            // During a pinch the displayed scale is settledScale multiplied by gestureScale. The
            // gesture state resets to 1 when the fingers lift, so committing the equivalent scale
            // in the same non-animated transaction preserves the exact last rendered frame and
            // prevents a jump back to the pre-gesture zoom level.
            settledScale = clamped
            settledOffset = CanPhotoViewerGeometry.clampedOffset(
                settledOffset,
                imageSize: imageSize,
                viewportSize: viewportSize,
                scale: clamped
            )
        }
    }

    @ViewBuilder
    private func platformImageView(_ image: PlatformImage) -> Image {
        #if canImport(UIKit)
        Image(uiImage: image)
        #elseif canImport(AppKit)
        Image(nsImage: image)
        #endif
    }
}

private extension View {
    func photoViewerBackdrop() -> some View {
        // Keeping the semantic theme outside the clipped photo viewport lets it fill the status
        // and home-indicator areas while the aspect-fit image remains bounded to the screen.
        self.background {
            SippedThemeBackground()
                .ignoresSafeArea()
        }
    }

    @ViewBuilder
    func photoViewerExitCommand(perform action: @escaping () -> Void) -> some View {
        #if os(macOS)
        self.onExitCommand(perform: action)
        #else
        // The close button's cancelAction keyboard shortcut handles Escape from iPad hardware
        // keyboards; onExitCommand itself is unavailable in this iOS target.
        self
        #endif
    }

    @ViewBuilder
    func photoViewerNavigationTransition(
        sourceID: String,
        namespace: Namespace.ID
    ) -> some View {
        #if os(iOS)
        self.navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        #else
        self
        #endif
    }
}
