import SwiftUI

extension SettingsView {
    // Detail pages feel like a core browsing preference, so the picker uses visual cards instead of a hidden toggle.
    var detailHeaderLayoutSettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "rectangle.3.group.bubble")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Color.monsterGreen)
                    .frame(width: 30, height: 30)
                    .background(Color.monsterGreen.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Can detail header style")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.monsterPrimaryText)
                    Text("Choose how each drink opens on its detail page.")
                        .font(.caption)
                        .foregroundStyle(Color.monsterSecondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)
            }

            VStack(spacing: 10) {
                detailHeaderLayoutCard(.fullHero)
                detailHeaderLayoutCard(.compact)
            }
        }
        .padding(12)
        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 10))
    }

    private func detailHeaderLayoutCard(_ layout: DrinkDetailHeaderLayout) -> some View {
        let isSelected = selectedDetailHeaderLayout.wrappedValue == layout

        return Button {
            SippedHaptics.selection()
            selectedDetailHeaderLayout.wrappedValue = layout
        } label: {
            HStack(alignment: .top, spacing: 12) {
                layoutPreview(layout)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(layout.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.monsterPrimaryText)
                        if isSelected {
                            Text("Selected")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color.monsterOnAccent)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.monsterGreen, in: Capsule())
                        }
                    }

                    Text(layout.subtitle)
                        .font(.caption)
                        .foregroundStyle(Color.monsterSecondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? Color.monsterGreen.opacity(0.14) : Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? Color.monsterGreen.opacity(0.82) : Color.monsterSurfaceStrokeStrong, lineWidth: isSelected ? 2 : 1)
            )
            .shadow(color: isSelected ? Color.monsterGreen.opacity(0.16) : .clear, radius: isSelected ? 10 : 0, y: isSelected ? 4 : 0)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(layout.title)
        .accessibilityHint(layout.subtitle)
    }

    @ViewBuilder
    private func layoutPreview(_ layout: DrinkDetailHeaderLayout) -> some View {
        switch layout {
        case .fullHero:
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.monsterCardElevated, Color.monsterGreen.opacity(0.18), Color.monsterCard],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                VStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.monsterOverlaySurface.opacity(0.9))
                        .frame(height: 34)
                        .overlay(
                            Image(systemName: "photo.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color.monsterSecondaryText.opacity(0.72))
                        )

                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.monsterGreen.opacity(0.82))
                            .frame(width: 22, height: 18)

                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.monsterCardElevated.opacity(0.95))
                            .frame(width: 12, height: 18)
                    }
                }
                .padding(.horizontal, 8)
            }
            .frame(width: 88, height: 70)
            .padding(3)
        case .compact:
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.monsterCard.opacity(0.96))

                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.monsterCardElevated)
                        .frame(width: 26, height: 26)
                        .overlay(
                            Image(systemName: "photo")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color.monsterGreen)
                        )

                    VStack(alignment: .leading, spacing: 4) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color.monsterPrimaryText.opacity(0.72))
                            .frame(width: 32, height: 6)
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color.monsterSecondaryText.opacity(0.34))
                            .frame(width: 46, height: 5)
                    }

                    Spacer(minLength: 0)
                }
                .padding(8)
            }
            .frame(width: 88, height: 70, alignment: .leading)
            .padding(3)
        }
    }
}
