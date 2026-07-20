import SwiftUI

extension SettingsView {
    // Detail pages feel like a core browsing preference, so the picker uses visual cards instead of a hidden toggle.
    var detailHeaderLayoutSettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "rectangle.3.group.bubble")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(SippedThemeColor.accentText)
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
        .accessibilityIdentifier("appearance.header.\(layout.rawValue)")
    }

    @ViewBuilder
    private func layoutPreview(_ layout: DrinkDetailHeaderLayout) -> some View {
        // Both choices share one framed canvas, palette, padding, image treatment and text marks.
        // Only their internal arrangement changes, accurately communicating Hero versus Compact.
        let previewSize: CGFloat = 76

        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(
                    SippedLinearGradient(
                        colors: [
                            SippedThemeColor.card,
                            SippedThemeColor.elevatedCard,
                            SippedThemeColor.accent.opacity(0.14),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            layoutPreviewContent(layout)
                .padding(8)
        }
        .frame(width: previewSize, height: previewSize)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(SippedThemeColor.strongSurfaceStroke, lineWidth: 1)
        )
        .padding(3)
    }

    @ViewBuilder
    private func layoutPreviewContent(_ layout: DrinkDetailHeaderLayout) -> some View {
        switch layout {
        case .fullHero:
            VStack(spacing: 5) {
                previewImage(width: 52, height: 36)
                previewTextLines(primaryWidth: 42, secondaryWidth: 30)
            }
        case .compact:
            HStack(spacing: 6) {
                previewImage(width: 26, height: 36)
                previewTextLines(primaryWidth: 22, secondaryWidth: 17)
            }
        }
    }

    private func previewImage(width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(SippedThemeColor.overlaySurface.opacity(0.9))
            .frame(width: width, height: height)
            .overlay(
                Image(systemName: "photo.fill")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(SippedThemeColor.accentText)
            )
    }

    private func previewTextLines(primaryWidth: CGFloat, secondaryWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(SippedThemeColor.primaryText.opacity(0.72))
                .frame(width: primaryWidth, height: 5)
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(SippedThemeColor.secondaryText.opacity(0.36))
                .frame(width: secondaryWidth, height: 4)
        }
    }
}
