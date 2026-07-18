import SwiftUI

extension SettingsView {
    // Detail pages feel like a core browsing preference, so the picker uses visual cards instead of a hidden toggle.
    var detailHeaderLayoutSettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "rectangle.3.group.bubble")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(SippedThemeColor.accent)
                    .frame(width: 30, height: 30)
                    .background(SippedThemeColor.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Can detail header style")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.primaryText)
                    Text("Choose how each drink opens on its detail page.")
                        .font(.caption)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)
            }

            VStack(spacing: 10) {
                ForEach(DrinkDetailHeaderLayout.allCases) { layout in
                    detailHeaderLayoutCard(layout)
                }
            }

            appearanceResetButton("Reset Drink Header") {
                detailHeaderLayoutRaw = DrinkDetailHeaderLayout.fullHero.rawValue
            }
        }
        .padding(12)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
    }

    private func detailHeaderLayoutCard(_ layout: DrinkDetailHeaderLayout) -> some View {
        let isSelected = selectedDetailHeaderLayout.wrappedValue == layout
        // These erased styles keep the selected and unselected branches environment-driven while
        // preventing this nested settings card from exceeding Swift's type-checking budget.
        let cardBackground = isSelected
            ? AnyShapeStyle(SippedThemeColor.accent.opacity(0.14))
            : AnyShapeStyle(SippedThemeColor.elevatedCard)
        let cardStroke = isSelected
            ? AnyShapeStyle(SippedThemeColor.accent.opacity(0.82))
            : AnyShapeStyle(SippedThemeColor.strongSurfaceStroke)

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
                            .foregroundStyle(SippedThemeColor.primaryText)
                        if isSelected {
                            Text("Selected")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(SippedThemeColor.onAccent)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(SippedThemeColor.accent, in: Capsule())
                        }
                    }

                    Text(layout.subtitle)
                        .font(.caption)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground, in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(cardStroke, lineWidth: isSelected ? 2 : 1)
            )
            .shadow(
                color: SippedThemeColor.accent.opacity(isSelected ? 0.16 : 0),
                radius: isSelected ? 10 : 0,
                y: isSelected ? 4 : 0
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(layout.title)
        .accessibilityHint(layout.subtitle)
    }

    @ViewBuilder
    private func layoutPreview(_ layout: DrinkDetailHeaderLayout) -> some View {
        // Keep both preview thumbnails the same footprint so the two layouts are compared side by side
        // without one card feeling larger just because it uses a different composition.
        let previewSize: CGFloat = 76

        switch layout {
        case .fullHero:
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        SippedLinearGradient(
                            colors: [SippedThemeColor.elevatedCard, SippedThemeColor.accent.opacity(0.18), SippedThemeColor.card],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                // The preview art sits in the middle of the sample card so both styles share the same
                // visual anchor inside the fixed-size thumbnail.
                VStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(SippedThemeColor.overlaySurface.opacity(0.9))
                        .frame(height: 34)
                        .overlay(
                            Image(systemName: "photo.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(SippedThemeColor.secondaryText.opacity(0.72))
                        )

                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(SippedThemeColor.accent.opacity(0.82))
                            .frame(width: 22, height: 18)

                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(SippedThemeColor.elevatedCard.opacity(0.95))
                            .frame(width: 12, height: 18)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .padding(.horizontal, 8)
            }
            .frame(width: previewSize, height: previewSize)
            .padding(3)
        case .compact:
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(SippedThemeColor.card.opacity(0.96))

                // The compact version now uses the same square footprint as the hero sample, but
                // with a denser internal layout so it still reads as the smaller-header option.
                VStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(SippedThemeColor.elevatedCard)
                        .frame(width: 28, height: 28)
                        .overlay(
                            Image(systemName: "photo")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(SippedThemeColor.accent)
                        )

                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(SippedThemeColor.primaryText.opacity(0.72))
                            .frame(width: 44, height: 6)
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(SippedThemeColor.secondaryText.opacity(0.34))
                            .frame(width: 34, height: 5)
                    }
                }
                // Centering the compact glyph stack keeps the square thumbnail balanced now that it no
                // longer borrows the wide-card composition from the real compact header.
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .padding(8)
            }
            .frame(width: previewSize, height: previewSize)
            .padding(3)
        }
    }
}
