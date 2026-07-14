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
    let can: Can
    let favouriteStyle: CollectionShelfFavouriteStyle
    var heroNamespace: Namespace.ID?
    var hidesMetadata: Bool = false
    var isRecentlyAdded: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @State private var isHovered: Bool = false

    private var isTried: Bool {
        can.status == .drank
    }

    private var badgeItems: [ShelfBadge] {
        var items: [ShelfBadge] = []

        if can.isFavourite {
            // The favourite pill shares the same translucent fill, outline, and accent text as special tags.
            items.append(ShelfBadge(title: "Favourite", color: favouriteStyle.accent))
        }

        // Special tags are shown in full so the Pokédex card never hides assigned information.
        items.append(contentsOf: can.specialTags.map { tag in
            ShelfBadge(title: tag.name, color: tag.kind.tint)
        })

        // Keep the broader collectible context too, but still show every item rather than capping the row.
        items.append(contentsOf: (can.editionTags + can.flavourTags).compactMap { tag -> ShelfBadge? in
            let lowercasedName = tag.name.localizedLowercase
            if lowercasedName.contains("discontinued") {
                return ShelfBadge(title: "Discontinued", color: .statRed)
            } else if lowercasedName.contains("limited") {
                return ShelfBadge(title: "Limited", color: .statOrange)
            } else if lowercasedName.contains("import") {
                return ShelfBadge(title: "Imported", color: .editionTag)
            } else if lowercasedName.contains("rare") {
                return ShelfBadge(title: "Rare", color: .flavourTag)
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
        VStack(alignment: .leading, spacing: 9) {
            artwork

            VStack(alignment: .leading, spacing: 6) {
                Text(can.name)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Color.monsterPrimaryText)
                    .lineLimit(2)
                    .minimumScaleFactor(0.82)

                ratingOrStateRow
                badgeRow
            }
            .frame(height: 78, alignment: .topLeading)
            .opacity(hidesMetadata ? 0 : 1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(cardBackground)
        .overlay(cardStroke)
        .shadow(color: cardShadow, radius: isHovered ? 16 : 8, y: isHovered ? 8 : 4)
        .scaleEffect(isHovered && !reduceMotion ? 1.025 : 1)
        .opacity(isTried || can.isFavourite ? 1 : 0.78)
        .animation(.easeOut(duration: 0.16), value: hidesMetadata)
        .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.76), value: isHovered)
        .shelfHoverEffect(isHovered: $isHovered)
        .overlay(recentlyAddedOverlay)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(can.name), \(isTried ? "tried" : "untried")")
        .accessibilityValue(can.isFavourite ? "Favourite" : "Not favourite")
        .sippedThemeResponsive()
    }

    @ViewBuilder
    private var artwork: some View {
        let thumbnailKey = ThumbnailCache.key(
            for: can.persistentModelID,
            photoRevision: can.photoRevision,
            photoData: can.photoData,
            variant: "collection-shelf"
        )
        let image = Color.monsterCard
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                CachedDrinkThumbnail(photoData: can.photoData, cacheKey: thumbnailKey) {
                    AnyView(placeholder)
                }
            }
            .saturation(isTried ? 1 : 0)
            .brightness(isTried ? 0 : -0.04)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(untriedOverlay)
            .overlay(alignment: .topLeading) {
                if can.isFavourite {
                    iconBadge(systemImage: "heart.fill", color: favouriteStyle.accent, foregroundColor: favouriteStyle.foreground)
                        .padding(7)
                }
            }
            .overlay(alignment: .topTrailing) {
                iconBadge(systemImage: can.status.systemImage, color: can.status.tint)
                    .padding(7)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(
                        can.isFavourite ? favouriteStyle.accent.opacity(usesStrongerContrast ? 1 : 0.76) : Color.monsterSurfaceStrokeStrong,
                        // Keep the artwork outline lighter than the card edge so it does not compete with the can image.
                        lineWidth: can.isFavourite ? (usesStrongerContrast ? 1.75 : 1.25) : 1
                    )
            )

        if let heroNamespace {
            image
                // The shelf artwork acts as the zoom anchor when opening a drink detail.
                .matchedTransitionSource(id: can.persistentModelID, in: heroNamespace)
        } else {
            image
        }
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(
                colors: [Color.monsterCardElevated, Color.monsterCard],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: isTried ? "bolt.fill" : "questionmark")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(isTried ? Color.monsterGreen.opacity(0.86) : Color.monsterSecondaryText.opacity(0.72))
        }
    }

    @ViewBuilder
    private var untriedOverlay: some View {
        if !isTried {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.monsterCard.opacity(0.34))
                .overlay {
                    Text("Untried")
                        .font(.caption2.weight(.black))
                        .textCase(.uppercase)
                        .foregroundStyle(Color.monsterPrimaryText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.regularMaterial, in: Capsule())
                }
        }
    }

    @ViewBuilder
    private var ratingOrStateRow: some View {
        if isTried, can.rating > 0 {
            StarRatingDisplay(rating: can.rating, size: 11, spacing: 2)
        } else {
            Text(isTried ? "Tried" : "Untried")
                .font(.caption.weight(.bold))
                .foregroundStyle(isTried ? Color.successGreen : Color.monsterSecondaryText)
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
                    .foregroundStyle(badge.color)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(badge.color.opacity(0.13), in: Capsule())
                    .overlay(Capsule().stroke(badge.color.opacity(0.34), lineWidth: 1))
            }
        }
    }

    private func iconBadge(systemImage: String, color: Color, foregroundColor: Color = .monsterOnAccent) -> some View {
        Image(systemName: systemImage)
            .font(.caption2.weight(.bold))
            .foregroundStyle(foregroundColor)
            .padding(6)
            .background(color, in: Circle())
            .shadow(color: Color.monsterShadow.opacity(0.26), radius: 3, y: 1)
    }

    @ViewBuilder
    private var cardBackground: some View {
        if can.isFavourite {
            // An opaque theme surface prevents shelf content from bleeding through. The recognisable user-selected
            // wash strengthens under accessibility contrast settings without obscuring the can artwork.
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.monsterCardElevated)
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(favouriteStyle.accent.opacity(favouriteBackgroundOpacity))
                }
        } else {
            RoundedRectangle(cornerRadius: 8)
                .fill(isTried ? Color.monsterCardElevated : Color.monsterCard.opacity(0.86))
        }
    }

    private var cardStroke: some View {
        RoundedRectangle(cornerRadius: 8)
            .stroke(
                can.isFavourite ? favouriteStyle.accent.opacity(usesStrongerContrast ? 1 : 0.88) : Color.monsterSurfaceStrokeStrong,
                // The favourite colour remains distinct without giving the shelf card a heavy frame.
                lineWidth: can.isFavourite ? (usesStrongerContrast ? 2 : 1.5) : 1
            )
    }

    private var cardShadow: Color {
        if can.isFavourite {
            // Recolouring the existing shadow adds separation without introducing another blur pass while scrolling.
            return favouriteStyle.accent.opacity(usesStrongerContrast ? 0.25 : 0.18)
        }
        return isTried ? Color.monsterShadow.opacity(0.14) : Color.clear
    }

    private var usesStrongerContrast: Bool {
        reduceTransparency || differentiateWithoutColor || colorSchemeContrast == .increased
    }

    private var favouriteBackgroundOpacity: Double {
        if usesStrongerContrast {
            return isTried ? 0.38 : 0.32
        }
        return isTried ? 0.30 : 0.24
    }

    @ViewBuilder
    private var recentlyAddedOverlay: some View {
        if isRecentlyAdded {
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.monsterGreen.opacity(reduceMotion ? 0.46 : 0.34), lineWidth: reduceMotion ? 2 : 1.5)
                .background(Color.monsterGreen.opacity(reduceMotion ? 0.05 : 0.03), in: RoundedRectangle(cornerRadius: 8))
                .transition(.opacity.combined(with: .scale(scale: reduceMotion ? 1 : 0.98)))
        }
    }
}

// Catalogue-backed brand shelves reuse this neutral badge token so their favourite and factual
// state treatment stays visually aligned with Monster's established Pokédex shelf.
struct ShelfBadge: Identifiable {
    let title: String
    let color: Color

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
