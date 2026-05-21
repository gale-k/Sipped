import SwiftUI

struct CanGridItem: View {
    let can: Can

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.monsterCard)

                if let data = can.photoData, let image = Image(canPhotoData: data) {
                    image
                        .resizable()
                        .scaledToFill()
                } else {
                    placeholder
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(alignment: .topTrailing) {
                statusBadge
                    .padding(8)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.white.opacity(0.06), lineWidth: 1)
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(can.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)

                if can.rating > 0 {
                    StarRatingDisplay(rating: can.rating, size: 11, spacing: 2)
                } else if let firstFlavour = can.flavourTags.first {
                    Text(firstFlavour.name)
                        .font(.caption)
                        .foregroundStyle(Color.monsterSecondaryText)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 4)
        }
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
}
