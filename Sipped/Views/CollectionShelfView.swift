import SwiftUI
import SwiftData

struct CollectionShelfView<Card: View>: View {
    let cans: [Can]
    @ViewBuilder let card: (Can) -> Card

    private let columns: [GridItem] = [
        GridItem(.adaptive(minimum: 138, maximum: 190), spacing: 12)
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 14) {
            ForEach(cans) { can in
                card(can)
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 16)
    }
}

struct CollectionShelfCard: View {
    private let snapshot: CollectionCanCardSnapshot
    let favouriteStyle: CollectionShelfFavouriteStyle
    var heroNamespace: Namespace.ID?
    var hidesMetadata: Bool = false
    var isRecentlyAdded: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.sippedAccessibilityOverride) private var accessibilityOverride
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
    @State private var isHovered: Bool = false

    init(
        can: Can,
        favouriteStyle: CollectionShelfFavouriteStyle,
        heroNamespace: Namespace.ID? = nil,
        hidesMetadata: Bool = false,
        isRecentlyAdded: Bool = false
    ) {
        snapshot = CollectionCanCardSnapshot(can: can)
        self.favouriteStyle = favouriteStyle
        self.heroNamespace = heroNamespace
        self.hidesMetadata = hidesMetadata
        self.isRecentlyAdded = isRecentlyAdded
    }

    private var isTried: Bool {
        snapshot.status == .drank
    }

    private var badgeItems: [ShelfBadge] {
        var items: [ShelfBadge] = []

        if snapshot.isFavourite {
            // The favourite pill shares the same translucent fill, outline, and accent text as special tags.
            items.append(ShelfBadge(title: "Favourite", color: favouriteStyle.accent))
        }

        // Special tags are shown in full so the Pokédex card never hides assigned information.
        items.append(contentsOf: snapshot.specialTags.map { tag in
            ShelfBadge(title: tag.name, semanticColor: semanticBadgeColor(for: tag.kind))
        })

        // Keep the broader collectible context too, but still show every item rather than capping the row.
        items.append(contentsOf: (snapshot.editionTags + snapshot.flavourTags).compactMap { tag -> ShelfBadge? in
            let lowercasedName = tag.name.localizedLowercase
            if lowercasedName.contains("discontinued") {
                return ShelfBadge(title: "Discontinued", semanticColor: .danger)
            } else if lowercasedName.contains("limited") {
                return ShelfBadge(title: "Limited", semanticColor: .warning)
            } else if lowercasedName.contains("import") {
                return ShelfBadge(title: "Imported", semanticColor: .editionTag)
            } else if lowercasedName.contains("rare") {
                return ShelfBadge(title: "Rare", semanticColor: .flavourTag)
            }
            return nil
        })

        // Remove duplicates by title while keeping the first occurrence so badge order stays stable.
        return items.reduce(into: []) { uniqueItems, badge in
            if !uniqueItems.contains(where: { $0.title == badge.title }) {
                uniqueItems.append(badge)
            }
        }
    }

    var body: some View {
        Group {
            if snapshot.isDeleted {
                // Keep the adaptive grid stable while its stale entry is reconciled, but never
                // evaluate persisted fields after SwiftData has invalidated the record.
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .accessibilityHidden(true)
            } else {
                cardBody
            }
        }
    }

    private var cardBody: some View {
        VStack(alignment: .leading, spacing: 9) {
            artwork

            VStack(alignment: .leading, spacing: 6) {
                Text(snapshot.name)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(SippedThemeColor.primaryText)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)

                ratingOrStateRow
                badgeRow
            }
            .frame(minHeight: 78, alignment: .topLeading)
            .opacity(hidesMetadata ? 0 : 1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(cardBackground)
        .overlay(cardStroke)
        .shadow(color: cardShadow, radius: isHovered ? 16 : 8, y: isHovered ? 8 : 4)
        .scaleEffect(isHovered && !reduceMotion ? 1.025 : 1)
        .opacity(isTried || snapshot.isFavourite ? 1 : 0.78)
        .animation(.easeOut(duration: 0.16), value: hidesMetadata)
        .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.76), value: isHovered)
        .shelfHoverEffect(isHovered: $isHovered)
        .overlay(recentlyAddedOverlay)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(snapshot.name), \(isTried ? "tried" : "untried")")
        .accessibilityValue(snapshot.isFavourite ? "Favourite" : "Not favourite")
        .sippedThemeResponsive()
    }

    @ViewBuilder
    private var artwork: some View {
        let thumbnailKey = ThumbnailCache.key(
            for: snapshot.persistentModelID,
            photoRevision: snapshot.photoRevision,
            photoData: snapshot.photoData,
            variant: "collection-shelf"
        )
        let image = SippedThemeColor.card
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                CachedDrinkThumbnail(photoData: snapshot.photoData, cacheKey: thumbnailKey) {
                    AnyView(placeholder)
                }
            }
            .saturation(isTried ? 1 : 0)
            .brightness(isTried ? 0 : -0.04)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(untriedOverlay)
            .overlay(alignment: .topLeading) {
                if snapshot.isFavourite {
                    iconBadge(systemImage: "heart.fill", color: favouriteStyle.accent, foregroundColor: favouriteStyle.foreground)
                        .padding(7)
                }
            }
            .overlay(alignment: .topTrailing) {
                if WishlistFeatureVisibility.presents(
                    status: snapshot.status,
                    isEnabled: wishlistFeaturesEnabled
                ) {
                    semanticIconBadge(systemImage: snapshot.status.systemImage, color: snapshot.status.tint)
                        .padding(7)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(
                        snapshot.isFavourite
                            ? AnyShapeStyle(favouriteStyle.accent.opacity(usesStrongerContrast ? 1 : 0.76))
                            : AnyShapeStyle(SippedThemeColor.strongSurfaceStroke),
                        // Keep the artwork outline lighter than the card edge so it does not compete with the can image.
                        lineWidth: snapshot.isFavourite ? (usesStrongerContrast ? 1.75 : 1.25) : 1
                    )
            )

        if let heroNamespace {
            image
                // The shelf artwork acts as the zoom anchor when opening a drink detail.
                .matchedTransitionSource(id: snapshot.persistentModelID, in: heroNamespace)
        } else {
            image
        }
    }

    private var placeholder: some View {
        ZStack {
            SippedLinearGradient(
                colors: [SippedThemeColor.elevatedCard, SippedThemeColor.card],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: isTried ? "bolt.fill" : "questionmark")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(isTried ? SippedThemeColor.accent.opacity(0.86) : SippedThemeColor.secondaryText.opacity(0.72))
        }
    }

    @ViewBuilder
    private var untriedOverlay: some View {
        if !isTried {
            RoundedRectangle(cornerRadius: 8)
                .fill(SippedThemeColor.card.opacity(0.34))
                .overlay {
                    Text("Untried")
                        .font(.caption2.weight(.black))
                        .textCase(.uppercase)
                        .foregroundStyle(SippedThemeColor.primaryText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.regularMaterial, in: Capsule())
                }
        }
    }

    @ViewBuilder
    private var ratingOrStateRow: some View {
        if isTried, snapshot.rating > 0 {
            StarRatingDisplay(rating: snapshot.rating, size: 11, spacing: 2)
        } else {
            Text(isTried ? "Tried" : "Untried")
                .font(.caption.weight(.bold))
                .foregroundStyle(isTried ? SippedThemeColor.success : SippedThemeColor.secondaryText)
        }
    }

    @ViewBuilder
    private var badgeRow: some View {
        let badges = badgeItems

        if !badges.isEmpty {
            shelfBadges(badges)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Color.clear.frame(height: 20)
        }
    }

    private func shelfBadges(_ badges: [ShelfBadge]) -> some View {
        FlowLayout(spacing: 4, lineSpacing: 4) {
            ForEach(badges) { badge in
                Text(badge.title)
                    .font(.caption2.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(badge.foregroundStyle)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(badge.backgroundStyle, in: Capsule())
                    .overlay(Capsule().stroke(badge.strokeStyle, lineWidth: 1))
            }
        }
    }

    private func iconBadge(systemImage: String, color: Color, foregroundColor: Color? = nil) -> some View {
        Image(systemName: systemImage)
            .font(.caption2.weight(.bold))
            // Status badges use theme-aware on-accent contrast by default; a user-selected
            // favourite palette can still provide its deliberately paired fixed foreground.
            .foregroundStyle(
                foregroundColor.map(AnyShapeStyle.init) ?? AnyShapeStyle(SippedThemeColor.onAccent)
            )
            .padding(6)
            .background(color, in: Circle())
            .shadow(color: SippedThemeColor.shadow.opacity(0.26), radius: 3, y: 1)
    }

    private func semanticIconBadge(systemImage: String, color: SippedThemeColor) -> some View {
        // Status colours remain environment-resolvable; the fixed-colour overload above is retained
        // for the user's independently selected favourite colour.
        Image(systemName: systemImage)
            .font(.caption2.weight(.bold))
            .foregroundStyle(SippedThemeColor.onAccent)
            .padding(6)
            .background(color, in: Circle())
            .shadow(color: SippedThemeColor.shadow.opacity(0.26), radius: 3, y: 1)
    }

    @ViewBuilder
    private var cardBackground: some View {
        if snapshot.isFavourite {
            // An opaque theme surface prevents shelf content from bleeding through. The recognisable user-selected
            // wash strengthens under accessibility contrast settings without obscuring the can artwork.
            RoundedRectangle(cornerRadius: 8)
                .fill(SippedThemeColor.elevatedCard)
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(favouriteStyle.accent.opacity(favouriteBackgroundOpacity))
                }
        } else {
            RoundedRectangle(cornerRadius: 8)
                .fill(isTried ? SippedThemeColor.elevatedCard : SippedThemeColor.card.opacity(0.86))
        }
    }

    private var cardStroke: some View {
        RoundedRectangle(cornerRadius: 8)
            .stroke(
                snapshot.isFavourite
                    ? AnyShapeStyle(favouriteStyle.accent.opacity(usesStrongerContrast ? 1 : 0.88))
                    : AnyShapeStyle(SippedThemeColor.strongSurfaceStroke),
                // The favourite colour remains distinct without giving the shelf card a heavy frame.
                lineWidth: snapshot.isFavourite ? (usesStrongerContrast ? 2 : 1.5) : 1
            )
    }

    private var cardShadow: Color {
        if snapshot.isFavourite {
            // Recolouring the existing shadow adds separation without introducing another blur pass while scrolling.
            return favouriteStyle.accent.opacity(usesStrongerContrast ? 0.25 : 0.18)
        }
        return isTried ? Color.black.opacity(0.14) : Color.clear
    }

    private var usesStrongerContrast: Bool {
        effectiveReduceTransparency
            || differentiateWithoutColor
            || effectiveColorSchemeContrast == .increased
    }

    private var effectiveColorSchemeContrast: ColorSchemeContrast {
        accessibilityOverride.increasedContrast.map { $0 ? .increased : .standard }
            ?? colorSchemeContrast
    }

    private var effectiveReduceTransparency: Bool {
        accessibilityOverride.reduceTransparency ?? reduceTransparency
    }

    private var favouriteBackgroundOpacity: Double {
        if usesStrongerContrast {
            return isTried ? 0.38 : 0.32
        }
        return isTried ? 0.30 : 0.24
    }

    private func semanticBadgeColor(for kind: TagKind) -> SippedThemeColor.Role {
        // The persisted tag kind selects a semantic role instead of a process-global colour, so
        // badges follow the current brand theme without altering their stored identity.
        switch kind {
        case .flavour: .flavourTag
        case .edition: .editionTag
        case .special: .warning
        }
    }

    @ViewBuilder
    private var recentlyAddedOverlay: some View {
        if isRecentlyAdded {
            RoundedRectangle(cornerRadius: 8)
                .stroke(SippedThemeColor.accent.opacity(reduceMotion ? 0.46 : 0.34), lineWidth: reduceMotion ? 2 : 1.5)
                .background(SippedThemeColor.accent.opacity(reduceMotion ? 0.05 : 0.03), in: RoundedRectangle(cornerRadius: 8))
                .transition(.opacity.combined(with: .scale(scale: reduceMotion ? 1 : 0.98)))
        }
    }
}

// Catalogue-backed brand shelves reuse this neutral badge token so their favourite and factual
// state treatment stays visually aligned with Monster's established Pokédex shelf.
struct ShelfBadge: Identifiable {
    let title: String
    let foregroundStyle: AnyShapeStyle
    let backgroundStyle: AnyShapeStyle
    let strokeStyle: AnyShapeStyle

    init(title: String, color: Color) {
        // Fixed colours are reserved for explicit user choices such as the favourite badge.
        self.title = title
        foregroundStyle = AnyShapeStyle(color)
        backgroundStyle = AnyShapeStyle(color.opacity(0.13))
        strokeStyle = AnyShapeStyle(color.opacity(0.34))
    }

    init(title: String, semanticColor: SippedThemeColor.Role) {
        // Wrapping both semantic styles preserves their environment lookup until SwiftUI renders
        // them, while the label uses the readable counterpart to the decorative fill and stroke.
        self.title = title
        foregroundStyle = AnyShapeStyle(SippedThemeColor.text(for: semanticColor))
        backgroundStyle = AnyShapeStyle(SippedThemeColor(semanticColor).opacity(0.13))
        strokeStyle = AnyShapeStyle(SippedThemeColor(semanticColor).opacity(0.34))
    }

    var id: String { title }
}

private extension View {
    @ViewBuilder
    func shelfHoverEffect(isHovered: Binding<Bool>) -> some View {
        #if os(macOS)
        self.onHover { hovering in
            isHovered.wrappedValue = hovering
        }
        #else
        self
        #endif
    }
}
