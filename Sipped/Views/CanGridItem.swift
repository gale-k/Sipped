import SwiftUI
import SwiftData

// Collection cards render from value snapshots because SwiftUI may retain a transition source for
// one frame after SwiftData has invalidated the deleted model. Keeping this payload detached also
// prevents ordinary card redraws from repeatedly faulting photo and relationship properties.
struct CollectionCanCardSnapshot {
    struct TagToken: Identifiable {
        let id: PersistentIdentifier
        let name: String
        let kind: TagKind
    }

    let persistentModelID: PersistentIdentifier
    let name: String
    let status: CanStatus
    let rating: Double
    let photoData: Data?
    let photoRevision: UUID
    let isFavourite: Bool
    let editionTags: [TagToken]
    let specialTags: [TagToken]
    let flavourTags: [TagToken]
    let isDeleted: Bool

    @MainActor
    init(can: Can) {
        persistentModelID = can.persistentModelID
        // Context, deletion state, and identity remain readable after invalidation. Every persisted
        // getter below must be skipped when a stale child is rebuilt during the removal transaction.
        guard can.modelContext != nil, !can.isDeleted else {
            name = ""
            status = .drank
            rating = 0
            photoData = nil
            photoRevision = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
            isFavourite = false
            editionTags = []
            specialTags = []
            flavourTags = []
            isDeleted = true
            return
        }
        name = can.name
        status = can.status
        rating = can.rating
        photoData = can.photoData
        photoRevision = can.photoRevision
        isFavourite = can.isFavourite
        editionTags = can.editionTags.map(TagToken.init)
        specialTags = can.specialTags.map(TagToken.init)
        flavourTags = can.flavourTags.map(TagToken.init)
        isDeleted = false
    }
}

private extension CollectionCanCardSnapshot.TagToken {
    init(tag: Tag) {
        id = tag.persistentModelID
        name = tag.name
        kind = tag.kind
    }
}

struct CanGridItem: View {
    private let snapshot: CollectionCanCardSnapshot
    var heroNamespace: Namespace.ID?
    var hidesMetadata: Bool = false
    var isRecentlyAdded: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled

    init(
        can: Can,
        heroNamespace: Namespace.ID? = nil,
        hidesMetadata: Bool = false,
        isRecentlyAdded: Bool = false
    ) {
        snapshot = CollectionCanCardSnapshot(can: can)
        self.heroNamespace = heroNamespace
        self.hidesMetadata = hidesMetadata
        self.isRecentlyAdded = isRecentlyAdded
    }

    var body: some View {
        Group {
            if snapshot.isDeleted {
                // A stale collection entry can survive for one reconciliation pass after delete.
                // Preserve its grid geometry without asking SwiftData for invalidated properties.
                Color.clear
                    .aspectRatio(3/4, contentMode: .fit)
                    .accessibilityHidden(true)
            } else {
                cardBody
            }
        }
    }

    private var cardBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            heroPhoto

            VStack(alignment: .leading, spacing: 4) {
                Text(snapshot.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)

                if snapshot.status == .drank, snapshot.rating > 0 {
                    StarRatingDisplay(rating: snapshot.rating, size: 11, spacing: 2)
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
            for: snapshot.persistentModelID,
            photoRevision: snapshot.photoRevision,
            photoData: snapshot.photoData,
            variant: "grid"
        )
        let photo = SippedThemeColor.card
            .aspectRatio(3/4, contentMode: .fit)
            .overlay {
                CachedDrinkThumbnail(photoData: snapshot.photoData, cacheKey: thumbnailKey) {
                    AnyView(placeholder)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(alignment: .topTrailing) {
                if WishlistFeatureVisibility.presents(
                    status: snapshot.status,
                    isEnabled: wishlistFeaturesEnabled
                ) {
                    statusBadge
                        .padding(8)
                }
            }
            .overlay(alignment: .topLeading) {
                if snapshot.isFavourite {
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
                .matchedTransitionSource(id: snapshot.persistentModelID, in: heroNamespace)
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
        Image(systemName: snapshot.status.systemImage)
            .font(.caption2.weight(.bold))
            .foregroundStyle(SippedThemeColor.onAccent)
            .padding(6)
            .background(snapshot.status.tint, in: Circle())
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

    private var orderedTags: [CollectionCanCardSnapshot.TagToken] {
        // The card keeps tags in the same priority order the user asked for.
        snapshot.editionTags + snapshot.specialTags + snapshot.flavourTags
    }

    @ViewBuilder
    private var tagSummary: some View {
        Group {
            if orderedTags.isEmpty {
                // A hidden wishlist record keeps a useful metadata row without exposing its
                // private status or leaving a badge-sized placeholder behind.
                Text(
                    WishlistFeatureVisibility.presents(
                        status: snapshot.status,
                        isEnabled: wishlistFeaturesEnabled
                    ) ? snapshot.status.rawValue : "No tags"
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
