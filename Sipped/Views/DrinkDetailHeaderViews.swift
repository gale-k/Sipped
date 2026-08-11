import SwiftUI
import SwiftData

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum DrinkDetailHeaderLayout: String, CaseIterable, Identifiable {
    case fullHero
    case compact

    static let storageKey = "drinkDetailHeaderLayout"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fullHero: "Full Hero"
        case .compact: "Compact"
        }
    }

    var subtitle: String {
        switch self {
        case .fullHero: "Large photo fitted cleanly to the card"
        case .compact: "Smaller image with key details"
        }
    }

    var photoCacheVariant: String {
        switch self {
        case .fullHero: "hero"
        case .compact: "compact"
        }
    }

    var photoMaxPixelSize: Double {
        switch self {
        case .fullHero: 1_440
        case .compact: 320
        }
    }

    var systemImage: String {
        switch self {
        case .fullHero: "photo.on.rectangle.angled"
        case .compact: "rectangle.on.rectangle"
        }
    }
}

extension Can {
    // The header only needs one combined tag stream, so we keep the ordering stable here.
    var detailHeaderTags: [Tag] {
        editionTags + specialTags + flavourTags
    }
}

struct FullHeroDrinkHeader: View {
    let can: Can
    let scrollProgress: CGFloat
    let onPhotoFrameChange: ((CGRect) -> Void)?
    let onPhotoTap: ((LoadedDrinkDetailPhoto) -> Void)?
    let onPhotoPhaseChange: ((DrinkDetailPhotoPhase) -> Void)?
    let photoTransitionID: String?
    let photoTransitionNamespace: Namespace.ID?

    init(
        can: Can,
        scrollProgress: CGFloat = 0,
        onPhotoFrameChange: ((CGRect) -> Void)? = nil,
        onPhotoTap: ((LoadedDrinkDetailPhoto) -> Void)? = nil,
        onPhotoPhaseChange: ((DrinkDetailPhotoPhase) -> Void)? = nil,
        photoTransitionID: String? = nil,
        photoTransitionNamespace: Namespace.ID? = nil
    ) {
        self.can = can
        self.scrollProgress = scrollProgress
        self.onPhotoFrameChange = onPhotoFrameChange
        self.onPhotoTap = onPhotoTap
        self.onPhotoPhaseChange = onPhotoPhaseChange
        self.photoTransitionID = photoTransitionID
        self.photoTransitionNamespace = photoTransitionNamespace
    }

    var body: some View {
        DrinkHeaderArtwork(
            can: can,
            style: .fullHero,
            scrollProgress: scrollProgress,
            onFrameChange: onPhotoFrameChange,
            onPhotoTap: onPhotoTap,
            onPhotoPhaseChange: onPhotoPhaseChange,
            photoTransitionID: photoTransitionID,
            photoTransitionNamespace: photoTransitionNamespace
        )
    }
}

struct CompactDrinkHeader: View {
    let can: Can
    let brandName: String
    let displaySizeDescription: String
    let estimatedPrice: Double?
    let scrollProgress: CGFloat
    let onPhotoFrameChange: ((CGRect) -> Void)?
    let onPhotoTap: ((LoadedDrinkDetailPhoto) -> Void)?
    let onPhotoPhaseChange: ((DrinkDetailPhotoPhase) -> Void)?
    let photoTransitionID: String?
    let photoTransitionNamespace: Namespace.ID?

    init(
        can: Can,
        brandName: String,
        displaySizeDescription: String,
        estimatedPrice: Double?,
        scrollProgress: CGFloat = 0,
        onPhotoFrameChange: ((CGRect) -> Void)? = nil,
        onPhotoTap: ((LoadedDrinkDetailPhoto) -> Void)? = nil,
        onPhotoPhaseChange: ((DrinkDetailPhotoPhase) -> Void)? = nil,
        photoTransitionID: String? = nil,
        photoTransitionNamespace: Namespace.ID? = nil
    ) {
        self.can = can
        self.brandName = brandName
        self.displaySizeDescription = displaySizeDescription
        self.estimatedPrice = estimatedPrice
        self.scrollProgress = scrollProgress
        self.onPhotoFrameChange = onPhotoFrameChange
        self.onPhotoTap = onPhotoTap
        self.onPhotoPhaseChange = onPhotoPhaseChange
        self.photoTransitionID = photoTransitionID
        self.photoTransitionNamespace = photoTransitionNamespace
    }

    private var headerTags: [Tag] {
        Array(can.detailHeaderTags.prefix(5))
    }

    private var hasOverflowTags: Bool {
        can.detailHeaderTags.count > headerTags.count
    }

    private var overflowCount: Int {
        max(can.detailHeaderTags.count - headerTags.count, 0)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            DrinkHeaderArtwork(
                can: can,
                style: .compactThumb,
                scrollProgress: scrollProgress,
                onFrameChange: onPhotoFrameChange,
                onPhotoTap: onPhotoTap,
                onPhotoPhaseChange: onPhotoPhaseChange,
                photoTransitionID: photoTransitionID,
                photoTransitionNamespace: photoTransitionNamespace
            )
            // Keep the compact artwork visually secondary to the can's name and status details.
            .frame(width: 88)

            VStack(alignment: .leading, spacing: 10) {
                Text(brandName.uppercased())
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(SippedThemeColor.accentText)
                    .fixedSize(horizontal: false, vertical: true)

                Text(can.name)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(SippedThemeColor.primaryText)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(alignment: .center, spacing: 8) {
                    DrinkDetailStatusBadge(status: can.status)

                    if can.status == .drank, let buyAgain = can.buyAgain {
                        DrinkDetailStateBadge(
                        text: buyAgain.displayLabel,
                            icon: buyAgain.systemImage,
                            tint: buyAgain.tint
                        )
                    }
                }

                if !headerTags.isEmpty {
                    FlowLayout(spacing: 6, lineSpacing: 6) {
                        ForEach(headerTags) { tag in
                            DrinkDetailTagChip(tag: tag)
                        }

                        if hasOverflowTags {
                            Text("+\(overflowCount)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(SippedThemeColor.secondaryText)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(SippedThemeColor.elevatedCard, in: Capsule())
                                .overlay(Capsule().stroke(SippedThemeColor.surfaceStroke, lineWidth: 1))
                        }
                    }
                }

                FlowLayout(spacing: 8, lineSpacing: 8) {
                    DrinkDetailMetadataBadge(label: "Size", value: displaySizeDescription)
                    DrinkDetailMetadataBadge(
                        label: "Price",
                        value: estimatedPrice.map { String(format: "£%.2f", $0) } ?? "Not available"
                    )
                }
            }

            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            SippedAdaptiveLinearGradient(
                stops: [
                    .semantic(SippedThemeColor.elevatedCard),
                    .semantic(SippedThemeColor.card.opacity(0.96)),
                    .semantic(can.status.tint.opacity(0.12))
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(SippedThemeColor.strongSurfaceStroke, lineWidth: 1)
        )
        .shadow(color: SippedThemeColor.shadow.opacity(0.12), radius: 14, y: 6)
    }
}

private enum DrinkHeaderArtworkStyle {
    case fullHero
    case compactThumb
}

private struct DrinkHeaderArtwork: View {
    let can: Can
    let style: DrinkHeaderArtworkStyle
    let scrollProgress: CGFloat
    let onFrameChange: ((CGRect) -> Void)?
    let onPhotoTap: ((LoadedDrinkDetailPhoto) -> Void)?
    let onPhotoPhaseChange: ((DrinkDetailPhotoPhase) -> Void)?
    let photoTransitionID: String?
    let photoTransitionNamespace: Namespace.ID?
    @StateObject private var photoLoader = DrinkDetailPhotoLoader()
    @State private var photoRetryRevision = 0

    init(
        can: Can,
        style: DrinkHeaderArtworkStyle,
        scrollProgress: CGFloat = 0,
        onFrameChange: ((CGRect) -> Void)? = nil,
        onPhotoTap: ((LoadedDrinkDetailPhoto) -> Void)? = nil,
        onPhotoPhaseChange: ((DrinkDetailPhotoPhase) -> Void)? = nil,
        photoTransitionID: String? = nil,
        photoTransitionNamespace: Namespace.ID? = nil
    ) {
        self.can = can
        self.style = style
        self.scrollProgress = scrollProgress
        self.onFrameChange = onFrameChange
        self.onPhotoTap = onPhotoTap
        self.onPhotoPhaseChange = onPhotoPhaseChange
        self.photoTransitionID = photoTransitionID
        self.photoTransitionNamespace = photoTransitionNamespace
    }

    private var hasPhoto: Bool {
        can.photoData != nil
    }

    private var accentColor: SippedThemeColor {
        can.status.tint
    }

    var body: some View {
        // The scroll response stays subtle so the hero feels polished without turning into a parallax effect.
        content
            .scaleEffect(headerDepthScale, anchor: .top)
            .opacity(headerDepthOpacity)
            .offset(y: headerDepthOffset)
            .background(frameReporter)
            .photoViewerTransitionSource(
                id: photoTransitionID,
                namespace: photoTransitionNamespace
            )
            .task(id: photoLoadTaskID) {
                // Let the owning CanDetailView establish its active route before an immediate
                // memory/no-photo result is relayed. A child callback must never initialise routes.
                await Task.yield()
                guard !Task.isCancelled else { return }
                await photoLoader.load(photoRequest)
                guard !Task.isCancelled else { return }
                // Memory and no-photo phases can be identical before and after load, so an explicit
                // terminal relay complements change observation without depending on a mutation.
                onPhotoPhaseChange?(photoLoader.resolvedPhase(for: photoRequest))
            }
            .onChange(of: photoLoader.resolvedPhase(for: photoRequest), initial: false) {
                _, newPhase in
                // Readiness receives the exact keyed phase. A route replacement can therefore
                // ignore an old loader's late progress or completion without inspecting artwork.
                onPhotoPhaseChange?(newPhase)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch style {
        case .fullHero:
            heroArtwork
        case .compactThumb:
            compactArtwork
        }
    }

    private var heroArtwork: some View {
        ZStack {
            // A semantic solid surface fills letterboxed space without duplicating or blurring the
            // photo, and automatically follows the active brand and accessibility appearance.
            SippedThemeColor.elevatedCard

            if let loadedPhoto = photoLoader.displayedPhoto(for: photoRequest) {
                loadedPhotoView(loadedPhoto)
            } else if hasPhoto {
                photoLoadingPlaceholder
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(accentColor)
                        .frame(width: 56, height: 56)
                        .background(accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    Text("No photo yet")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(SippedThemeColor.primaryText)

                    Text("Add a photo to unlock the full hero.")
                        .font(.caption)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        // A single, slightly reduced height prevents portrait and landscape images from moving the
        // navigation and detail content while keeping the artwork from dominating the page.
        .frame(height: 336)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(SippedThemeColor.strongSurfaceStroke, lineWidth: 1)
        )
        .shadow(color: SippedThemeColor.shadow.opacity(0.14), radius: 18, y: 8)
    }

    private var cacheKey: String? {
        ThumbnailCache.key(
            for: can.persistentModelID,
            photoRevision: can.photoRevision,
            photoData: can.photoData,
            variant: style == .fullHero ? "hero" : "compact"
        )
    }

    private var photoLoadTaskID: String {
        // A manual retry changes this task identity without changing the persisted photo revision.
        // SwiftUI cancels any obsolete attempt before the loader starts the new cache/decode pass.
        "\(cacheKey ?? "no-photo")|\(photoRetryRevision)"
    }

    private var maxPixelSize: CGFloat {
        switch style {
        case .fullHero:
            return 1440
        case .compactThumb:
            return 320
        }
    }

    private var photoRequest: DrinkDetailPhotoRequest? {
        guard let photoData = can.photoData, let cacheKey else { return nil }
        return DrinkDetailPhotoRequest(
            photoData: photoData,
            cacheKey: cacheKey,
            maxPixelSize: Double(maxPixelSize),
            accessibilityLabel: "Photo of \(can.name)"
        )
    }

    private var clampedScrollProgress: CGFloat {
        min(max(scrollProgress, 0), 1)
    }

    private var headerDepthScale: CGFloat {
        let intensity: CGFloat = style == .fullHero ? 0.04 : 0.025
        return 1 - (clampedScrollProgress * intensity)
    }

    private var headerDepthOpacity: CGFloat {
        let intensity: CGFloat = style == .fullHero ? 0.12 : 0.08
        return 1 - (clampedScrollProgress * intensity)
    }

    private var headerDepthOffset: CGFloat {
        let distance: CGFloat = style == .fullHero ? 8 : 5
        return -(clampedScrollProgress * distance)
    }

    @ViewBuilder
    private func platformImageView(_ image: PlatformImage) -> Image {
        #if canImport(UIKit)
        Image(uiImage: image)
        #elseif canImport(AppKit)
        Image(nsImage: image)
        #endif
    }

    @ViewBuilder
    private func loadedPhotoView(_ loadedPhoto: LoadedDrinkDetailPhoto) -> some View {
        if let onPhotoTap {
            Button {
                onPhotoTap(loadedPhoto)
            } label: {
                renderedPhoto(loadedPhoto)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(loadedPhoto.accessibilityLabel)
            .accessibilityHint("Opens the full-screen photo viewer.")
            .accessibilityIdentifier("can-photo.open-viewer")
        } else {
            renderedPhoto(loadedPhoto)
                .accessibilityLabel(loadedPhoto.accessibilityLabel)
        }
    }

    private func renderedPhoto(_ loadedPhoto: LoadedDrinkDetailPhoto) -> some View {
        platformImageView(loadedPhoto.image)
            .resizable()
            .scaledToFit()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var compactArtwork: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(SippedThemeColor.elevatedCard)

            if let loadedPhoto = photoLoader.displayedPhoto(for: photoRequest) {
                loadedPhotoView(loadedPhoto)
            } else if hasPhoto {
                photoLoadingPlaceholder
            } else {
                VStack(spacing: 7) {
                    Image(systemName: "photo")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(accentColor)
                    Text("No photo")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            LinearGradient(
                colors: [
                    Color.clear,
                    Color.black.opacity(0.16)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            // This treatment is decorative; letting it participate in hit testing would cover the
            // photo button and prevent compact headers from opening the full-screen viewer.
            .allowsHitTesting(false)
        }
        .frame(width: 88, height: 88)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: SippedThemeColor.shadow.opacity(0.08), radius: 8, y: 3)
    }

    @ViewBuilder
    private var photoLoadingPlaceholder: some View {
        if photoLoader.isUnavailable(for: photoRequest) {
            Button {
                photoRetryRevision += 1
            } label: {
                VStack(spacing: 7) {
                    Image(systemName: "arrow.clockwise.circle")
                        .font(.system(size: style == .fullHero ? 24 : 18, weight: .semibold))
                    Text("Retry Photo")
                        .font(style == .fullHero ? .caption : .caption2)
                }
                .foregroundStyle(SippedThemeColor.secondaryText)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Tries the local cache and hydrated iCloud asset again.")
        } else if photoLoader.shouldShowProgress(for: photoRequest) {
            ProgressView()
                .controlSize(style == .fullHero ? .regular : .small)
                .tint(SippedThemeColor.accentText)
                .accessibilityLabel("Loading photo")
        }
    }

    private var frameReporter: some View {
        GeometryReader { proxy in
            Color.clear
                .onAppear {
                    onFrameChange?(proxy.frame(in: .global))
                }
                .onChange(of: proxy.frame(in: .global)) { _, newFrame in
                    onFrameChange?(newFrame)
                }
        }
    }
}

private extension View {
    @ViewBuilder
    func photoViewerTransitionSource(id: String?, namespace: Namespace.ID?) -> some View {
        if let id, let namespace {
            self.matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }
}

private struct DrinkDetailStatusBadge: View {
    let status: CanStatus
    @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled

    @ViewBuilder
    var body: some View {
        if WishlistFeatureVisibility.presents(
            status: status,
            isEnabled: wishlistFeaturesEnabled
        ) {
            HStack(spacing: 6) {
                Image(systemName: status.systemImage)
                Text(status.rawValue)
            }
            .font(.subheadline.weight(.bold))
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(status.tint.opacity(0.18), in: Capsule())
            .foregroundStyle(status.tint)
            .overlay(Capsule().stroke(status.tint.opacity(0.6), lineWidth: 1))
        }
    }
}

private struct DrinkDetailStateBadge: View {
    let text: String
    let icon: String
    // The badge keeps the semantic token intact until SwiftUI resolves its local brand theme.
    let tint: SippedThemeColor

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
            Text(text)
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(tint.opacity(0.14), in: Capsule())
        .foregroundStyle(tint)
        .overlay(Capsule().stroke(tint.opacity(0.45), lineWidth: 1))
    }
}

private struct DrinkDetailTagChip: View {
    let tag: Tag

    var body: some View {
        Text(tag.name)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(SippedThemeColor(tag.kind.tint))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(SippedThemeColor(tag.kind.tint).opacity(0.16), in: Capsule())
            .overlay(Capsule().stroke(SippedThemeColor(tag.kind.tint).opacity(0.45), lineWidth: 1))
    }
}

private struct DrinkDetailMetadataBadge: View {
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(SippedThemeColor.secondaryText)
            Text(value)
                .font(.caption.weight(.bold))
                .foregroundStyle(SippedThemeColor.primaryText)
        }
        .lineLimit(1)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(SippedThemeColor.elevatedCard, in: Capsule())
        .overlay(Capsule().stroke(SippedThemeColor.surfaceStroke, lineWidth: 1))
    }
}
