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
        .padding(.bottom, 24)
    }
}

struct CollectionShelfCard: View {
    let can: Can
    var heroNamespace: Namespace.ID?
    var hidesMetadata: Bool = false
    var isRecentlyAdded: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered: Bool = false

    private var isTried: Bool {
        can.status == .drank
    }

    private var loggedCount: Int {
        // The current data model stores a single drink entry, so logged count maps to the tried state.
        isTried ? 1 : 0
    }

    private var brandText: String {
        // Sipped is a Monster collection app and does not yet store a separate brand field per drink.
        "Monster Energy"
    }

    private var rareBadges: [ShelfBadge] {
        let tags = can.editionTags + can.specialTags + can.flavourTags
        let badges = tags.compactMap { tag -> ShelfBadge? in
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
        }

        // Preserve the first appearance of each collectible badge so repeated tags do not crowd the card.
        return badges.reduce(into: []) { uniqueBadges, badge in
            if !uniqueBadges.contains(where: { $0.title == badge.title }) {
                uniqueBadges.append(badge)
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

                Text(brandText)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.monsterSecondaryText)
                    .lineLimit(1)

                ratingOrStateRow
                badgeRow
                loggedRow
            }
            .frame(height: 102, alignment: .topLeading)
            .opacity(hidesMetadata ? 0 : 1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 8))
        .overlay(cardStroke)
        .shadow(color: cardShadow, radius: isHovered ? 16 : 8, y: isHovered ? 8 : 4)
        .scaleEffect(isHovered && !reduceMotion ? 1.025 : 1)
        .opacity(isTried ? 1 : 0.78)
        .animation(.easeOut(duration: 0.16), value: hidesMetadata)
        .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.76), value: isHovered)
        .shelfHoverEffect(isHovered: $isHovered)
        .overlay(recentlyAddedOverlay)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(can.name), \(brandText), \(isTried ? "tried" : "untried"), \(loggedCount) logged")
        .sippedThemeResponsive()
    }

    @ViewBuilder
    private var artwork: some View {
        let thumbnailKey = ThumbnailCache.key(for: can.persistentModelID, photoData: can.photoData, variant: "collection-shelf")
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
                    iconBadge(systemImage: "heart.fill", color: .statRed)
                        .padding(7)
                }
            }
            .overlay(alignment: .topTrailing) {
                iconBadge(systemImage: can.status.systemImage, color: can.status.tint)
                    .padding(7)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.monsterSurfaceStrokeStrong, lineWidth: can.isFavourite ? 1.5 : 1)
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
        let badges = rareBadges

        if !badges.isEmpty || can.isFavourite {
            ViewThatFits(in: .horizontal) {
                shelfBadges(Array(([can.isFavourite ? ShelfBadge(title: "Favourite", color: .statRed) : nil].compactMap { $0 } + badges).prefix(3)))
                shelfBadges(Array(([can.isFavourite ? ShelfBadge(title: "Fav", color: .statRed) : nil].compactMap { $0 } + badges).prefix(2)))
            }
            .frame(height: 20, alignment: .leading)
        } else {
            Color.clear.frame(height: 20)
        }
    }

    private func shelfBadges(_ badges: [ShelfBadge]) -> some View {
        HStack(spacing: 4) {
            ForEach(badges) { badge in
                Text(badge.title)
                    .font(.caption2.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                    .foregroundStyle(badge.color)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(badge.color.opacity(0.13), in: Capsule())
                    .overlay(Capsule().stroke(badge.color.opacity(0.34), lineWidth: 1))
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var loggedRow: some View {
        HStack(spacing: 5) {
            Image(systemName: "checklist")
                .font(.caption2.weight(.bold))
            Text("\(loggedCount) logged")
                .font(.caption.weight(.semibold))
                .contentTransition(.numericText())
            Spacer(minLength: 0)
            Image(systemName: isTried ? "checkmark.seal.fill" : "circle.dashed")
                .font(.caption2.weight(.bold))
                .foregroundStyle(isTried ? Color.successGreen : Color.monsterSecondaryText)
        }
        .foregroundStyle(Color.monsterSecondaryText)
    }

    private func iconBadge(systemImage: String, color: Color) -> some View {
        Image(systemName: systemImage)
            .font(.caption2.weight(.bold))
            .foregroundStyle(Color.monsterOnAccent)
            .padding(6)
            .background(color, in: Circle())
            .shadow(color: Color.monsterShadow.opacity(0.26), radius: 3, y: 1)
    }

    private var cardBackground: Color {
        if can.isFavourite {
            return Color.statRed.opacity(isTried ? 0.13 : 0.08)
        }
        return isTried ? Color.monsterCardElevated : Color.monsterCard.opacity(0.86)
    }

    private var cardStroke: some View {
        RoundedRectangle(cornerRadius: 8)
            .stroke(can.isFavourite ? Color.statRed.opacity(0.42) : Color.monsterSurfaceStrokeStrong, lineWidth: can.isFavourite ? 1.5 : 1)
    }

    private var cardShadow: Color {
        isTried ? Color.monsterShadow.opacity(0.14) : Color.clear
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

private struct ShelfBadge: Identifiable {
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
