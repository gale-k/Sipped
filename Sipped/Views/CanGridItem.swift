import SwiftUI
import SwiftData

struct CanGridItem: View {
    let can: Can
    var heroNamespace: Namespace.ID?
    var hidesMetadata: Bool = false
    var isRecentlyAdded: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            heroPhoto

            VStack(alignment: .leading, spacing: 4) {
                Text(can.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)

                if can.status == .drank, can.rating > 0 {
                    StarRatingDisplay(rating: can.rating, size: 11, spacing: 2)
                    tagSummary
                } else {
                    tagSummary
                }
            }
            // The fixed text area keeps every card aligned while leaving room for rated cans to show both stars and tags.
            .frame(height: 64, alignment: .topLeading)
            .padding(.horizontal, 4)
            .opacity(hidesMetadata ? 0 : 1)
            .animation(.easeOut(duration: 0.16), value: hidesMetadata)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .sippedThemeResponsive()
        .overlay {
            if isRecentlyAdded {
                // The new-can treatment stays intentionally quiet: a soft green border with a
                // tiny lift on devices that allow motion, or a static accent if motion is reduced.
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(SippedThemeColor.accent.opacity(reduceMotion ? 0.06 : 0.04))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(SippedThemeColor.accent.opacity(reduceMotion ? 0.38 : 0.26), lineWidth: reduceMotion ? 1.5 : 1)
                    )
                    .shadow(
                        color: SippedThemeColor.accent.opacity(reduceMotion ? 0 : 0.18),
                        radius: reduceMotion ? 0 : 12,
                        x: 0,
                        y: 4
                    )
                    .scaleEffect(reduceMotion ? 1 : 1.01)
                    .transition(.opacity.combined(with: .scale(scale: reduceMotion ? 1 : 0.98)))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: isRecentlyAdded)
            }
        }
    }

    @ViewBuilder
    private var heroPhoto: some View {
        let thumbnailKey = ThumbnailCache.key(
            for: can.persistentModelID,
            photoRevision: can.photoRevision,
            photoData: can.photoData,
            variant: "grid"
        )
        let photo = SippedThemeColor.card
            .aspectRatio(3/4, contentMode: .fit)
            .overlay {
                CachedDrinkThumbnail(photoData: can.photoData, cacheKey: thumbnailKey) {
                    AnyView(placeholder)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(alignment: .topTrailing) {
                if WishlistFeatureVisibility.presents(
                    status: can.status,
                    isEnabled: wishlistFeaturesEnabled
                ) {
                    statusBadge
                        .padding(8)
                }
            }
            .overlay(alignment: .topLeading) {
                if can.isFavourite {
                    favouriteBadge
                        .padding(8)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(SippedThemeColor.surfaceStroke, lineWidth: 1)
            )

        if let heroNamespace {
            photo
                // The grid image is the spatial anchor for the detail zoom and return transition.
                .matchedTransitionSource(id: can.persistentModelID, in: heroNamespace)
        } else {
            photo
        }
    }

    private var placeholder: some View {
        ZStack {
            SippedLinearGradient(
                colors: [SippedThemeColor.elevatedCard, SippedThemeColor.card],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            // Keep the no-photo bolt semantic green so missing artwork stays obvious even when image tinting is enabled.
            Image(systemName: "bolt.fill")
                .font(.system(size: 44, weight: .bold))
                .foregroundStyle(SippedThemeColor.accent.opacity(0.85))
        }
    }

    private var statusBadge: some View {
        Image(systemName: can.status.systemImage)
            .font(.caption2.weight(.bold))
            .foregroundStyle(SippedThemeColor.onAccent)
            .padding(6)
            .background(can.status.tint, in: Circle())
            .shadow(color: SippedThemeColor.shadow.opacity(0.4), radius: 3, y: 1)
    }

    private var favouriteBadge: some View {
        // Normal collection cards keep favourites red; the shelf/Pokedex card uses the separate collectible accent.
        Image(systemName: "heart.fill")
            .font(.caption2.weight(.bold))
            .foregroundStyle(SippedThemeColor.onAccent)
            .padding(6)
            .background(SippedThemeColor.danger, in: Circle())
            .shadow(color: SippedThemeColor.shadow.opacity(0.32), radius: 3, y: 1)
    }

    private var orderedTags: [Tag] {
        // The card keeps tags in the same priority order the user asked for.
        can.editionTags + can.specialTags + can.flavourTags
    }

    @ViewBuilder
    private var tagSummary: some View {
        Group {
            if orderedTags.isEmpty {
                // A hidden wishlist record keeps a useful metadata row without exposing its
                // private status or leaving a badge-sized placeholder behind.
                Text(
                    WishlistFeatureVisibility.presents(
                        status: can.status,
                        isEnabled: wishlistFeaturesEnabled
                    ) ? can.status.rawValue : "No tags"
                )
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .lineLimit(1)
            } else {
                // ViewThatFits picks the richest tag row that genuinely fits on the current device.
                ViewThatFits(in: .horizontal) {
                    tagRow(prefixCount: 5, showOverflowBadge: true)
                    tagRow(prefixCount: 5, showOverflowBadge: false)
                    tagRow(prefixCount: 4, showOverflowBadge: true)
                    tagRow(prefixCount: 4, showOverflowBadge: false)
                    tagRow(prefixCount: 3, showOverflowBadge: true)
                    tagRow(prefixCount: 3, showOverflowBadge: false)
                    tagRow(prefixCount: 2, showOverflowBadge: true)
                    tagRow(prefixCount: 2, showOverflowBadge: false)
                    tagRow(prefixCount: 1, showOverflowBadge: true)
                    singleTagFallback
                }
            }
        }
        .frame(height: 18)
    }

    private func tagRow(prefixCount: Int, showOverflowBadge: Bool) -> some View {
        let tags = Array(orderedTags.prefix(prefixCount))
        let hiddenCount = max(orderedTags.count - tags.count, 0)

        return HStack(spacing: 4) {
            ForEach(tags) { tag in
                Text(tag.name)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .foregroundStyle(SippedThemeColor(tag.kind.tint))
                    .background(SippedThemeColor(tag.kind.tint).opacity(0.14), in: Capsule())
                    .overlay(Capsule().stroke(SippedThemeColor(tag.kind.tint).opacity(0.35), lineWidth: 1))
            }
            
            if showOverflowBadge, hiddenCount > 0 {
                Text("+\(hiddenCount)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(SippedThemeColor.elevatedCard.opacity(0.9), in: Capsule())
                    .overlay(Capsule().stroke(SippedThemeColor.primaryText.opacity(0.08), lineWidth: 1))
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .frame(height: 18, alignment: .leading)
    }

    @ViewBuilder
    private var singleTagFallback: some View {
        if let tag = orderedTags.first {
            // Although the caller only renders this for non-empty arrays, optional access keeps
            // future layout changes from turning an empty tag list into an index crash.
            Text(tag.name)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .foregroundStyle(SippedThemeColor(tag.kind.tint))
                .background(SippedThemeColor(tag.kind.tint).opacity(0.14), in: Capsule())
                .overlay(Capsule().stroke(SippedThemeColor(tag.kind.tint).opacity(0.35), lineWidth: 1))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
