import SwiftUI

struct CanGridItem: View {
    let can: Can

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Color.monsterCard
                .aspectRatio(3/4, contentMode: .fit)
                .overlay {
                    if let data = can.photoData, let image = Image(canPhotoData: data) {
                        image
                            .resizable()
                            .scaledToFill()
                            .clipped()
                    } else {
                        placeholder
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(alignment: .topTrailing) {
                    statusBadge
                        .padding(8)
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(Color.white.opacity(0.06), lineWidth: 1)
                )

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
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(
                colors: [Color.monsterCardElevated, Color.monsterCard],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "bolt.fill")
                .font(.system(size: 44, weight: .bold))
                .foregroundStyle(Color.monsterGreen.opacity(0.85))
        }
    }

    private var statusBadge: some View {
        Image(systemName: can.status.systemImage)
            .font(.caption2.weight(.bold))
            .foregroundStyle(.black)
            .padding(6)
            .background(can.status.tint, in: Circle())
            .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
    }

    private var orderedTags: [Tag] {
        // The card keeps tags in the same priority order the user asked for.
        can.editionTags + can.specialTags + can.flavourTags
    }

    @ViewBuilder
    private var tagSummary: some View {
        Group {
            if orderedTags.isEmpty {
                Text(can.status.rawValue)
                    .font(.caption)
                    .foregroundStyle(Color.monsterSecondaryText)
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
                    .foregroundStyle(tag.kind.tint)
                    .background(tag.kind.tint.opacity(0.14), in: Capsule())
                    .overlay(Capsule().stroke(tag.kind.tint.opacity(0.35), lineWidth: 1))
            }
            
            if showOverflowBadge, hiddenCount > 0 {
                Text("+\(hiddenCount)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.monsterSecondaryText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.monsterCardElevated.opacity(0.9), in: Capsule())
                    .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1))
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .frame(height: 18, alignment: .leading)
    }

    private var singleTagFallback: some View {
        Text(orderedTags[0].name)
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(orderedTags[0].kind.tint)
            .background(orderedTags[0].kind.tint.opacity(0.14), in: Capsule())
            .overlay(Capsule().stroke(orderedTags[0].kind.tint.opacity(0.35), lineWidth: 1))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
