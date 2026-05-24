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
                } else if let firstTag = visibleTags.first {
                    Text(firstTag.name)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .foregroundStyle(firstTag.kind.tint)
                        .background(firstTag.kind.tint.opacity(0.14), in: Capsule())
                        .overlay(Capsule().stroke(firstTag.kind.tint.opacity(0.35), lineWidth: 1))
                } else {
                    Text(can.status.rawValue)
                        .font(.caption)
                        .foregroundStyle(Color.monsterSecondaryText)
                        .lineLimit(1)
                }

                tagSummary
            }
            .frame(height: 58, alignment: .topLeading)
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

    private var visibleTags: [Tag] {
        Array((can.editionTags + can.specialTags + can.flavourTags).prefix(2))
    }

    private var firstTagShownAsSubtitle: Bool {
        !(can.status == .drank && can.rating > 0) && !visibleTags.isEmpty
    }

    @ViewBuilder
    private var tagSummary: some View {
        let summaryTags = firstTagShownAsSubtitle ? Array(visibleTags.dropFirst()) : visibleTags
        let extraCount = can.flavourTags.count + can.editionTags.count + can.specialTags.count - visibleTags.count
        HStack(spacing: 4) {
            ForEach(summaryTags) { tag in
                Text(tag.name)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .foregroundStyle(tag.kind.tint)
                    .background(tag.kind.tint.opacity(0.14), in: Capsule())
                    .overlay(Capsule().stroke(tag.kind.tint.opacity(0.35), lineWidth: 1))
            }

            if extraCount > 0 {
                Text("+\(extraCount)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.monsterSecondaryText)
            }
        }
        .frame(height: 18, alignment: .leading)
    }
}
