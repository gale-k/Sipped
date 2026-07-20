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
        case .fullHero: "Large photo with blurred background"
        case .compact: "Smaller image with key details"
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

    init(can: Can, scrollProgress: CGFloat = 0, onPhotoFrameChange: ((CGRect) -> Void)? = nil) {
        self.can = can
        self.scrollProgress = scrollProgress
        self.onPhotoFrameChange = onPhotoFrameChange
    }

    var body: some View {
        DrinkHeaderArtwork(
            can: can,
            style: .fullHero,
            scrollProgress: scrollProgress,
            onFrameChange: onPhotoFrameChange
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

    init(
        can: Can,
        brandName: String,
        displaySizeDescription: String,
        estimatedPrice: Double?,
        scrollProgress: CGFloat = 0,
        onPhotoFrameChange: ((CGRect) -> Void)? = nil
    ) {
        self.can = can
        self.brandName = brandName
        self.displaySizeDescription = displaySizeDescription
        self.estimatedPrice = estimatedPrice
        self.scrollProgress = scrollProgress
        self.onPhotoFrameChange = onPhotoFrameChange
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
                onFrameChange: onPhotoFrameChange
            )
            .frame(width: 96)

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
    @State private var platformImage: PlatformImage?
    @State private var photoAspectRatio: CGFloat?

    init(can: Can, style: DrinkHeaderArtworkStyle, scrollProgress: CGFloat = 0, onFrameChange: ((CGRect) -> Void)? = nil) {
        self.can = can
        self.style = style
        self.scrollProgress = scrollProgress
        self.onFrameChange = onFrameChange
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
            .task(id: cacheKey) {
                await loadPhoto()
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
            if let platformImage {
                platformImageView(platformImage)
                    // The blurred copy stretches across the whole card so the empty side space still reads as the same photo.
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 34)
                    .saturation(1.12)
                    .scaleEffect(1.08)
                    .opacity(0.48)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            } else {
                SippedAdaptiveLinearGradient(
                    stops: [
                        .semantic(SippedThemeColor.elevatedCard),
                        .semantic(accentColor.opacity(0.22)),
                        .semantic(SippedThemeColor.card)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }

            SippedLinearGradient(
                colors: [
                    SippedThemeColor.overlaySurface.opacity(0.36),
                    SippedThemeColor.overlaySurface.opacity(0.18)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            if let platformImage {
                fittedHeroPhoto(platformImageView(platformImage), aspectRatio: photoAspectRatio ?? 1)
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
        // A minimum preserves the hero composition while allowing accessibility text to expand
        // the no-photo explanation instead of being clipped by a fixed-height container.
        .frame(minHeight: hasPhoto ? 286 : 164)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(SippedThemeColor.strongSurfaceStroke, lineWidth: 1)
        )
        .shadow(color: SippedThemeColor.shadow.opacity(0.14), radius: 18, y: 8)
    }

    private func fittedHeroPhoto(_ photoImage: Image, aspectRatio: CGFloat) -> some View {
        GeometryReader { proxy in
            let inset: CGFloat = 82
            let availableWidth = max(proxy.size.width - inset * 2, 1)
            let availableHeight = max(proxy.size.height - inset * 2, 1)
            let fittedWidth = min(availableWidth, availableHeight * aspectRatio)
            let fittedHeight = fittedWidth / max(aspectRatio, 0.001)

            // This deliberately leaves a generous blurred border while the full foreground photo stays uncropped.
            photoImage
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: fittedWidth, height: fittedHeight)
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
    }

    private var cacheKey: String? {
        ThumbnailCache.key(
            for: can.persistentModelID,
            photoRevision: can.photoRevision,
            photoData: can.photoData,
            variant: style == .fullHero ? "hero" : "compact"
        )
    }

    private var maxPixelSize: CGFloat {
        switch style {
        case .fullHero:
            return 1440
        case .compactThumb:
            return 320
        }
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

    private func loadPhoto() async {
        guard let photoData = can.photoData, let cacheKey else {
            await MainActor.run {
                platformImage = nil
                photoAspectRatio = nil
            }
            return
        }

        // Cache reads, misses, decoding, and persistence all run through the nonisolated pipeline.
        if let image = await ThumbnailCache.image(for: photoData, key: cacheKey, maxPixelSize: maxPixelSize) {
            await MainActor.run {
                platformImage = image
                photoAspectRatio = image.size.height > 0 ? image.size.width / image.size.height : nil
            }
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

    private var compactArtwork: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(SippedThemeColor.elevatedCard)

            if let platformImage {
                platformImageView(platformImage)
                    .resizable()
                    .scaledToFill()
                    .clipped()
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
        }
        .frame(width: 96, height: 96)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: SippedThemeColor.shadow.opacity(0.08), radius: 8, y: 3)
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

private struct DrinkDetailStatusBadge: View {
    let status: CanStatus

    var body: some View {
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
