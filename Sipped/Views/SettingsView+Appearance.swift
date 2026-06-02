import SwiftUI

extension SettingsView {
    // Appearance controls are isolated from the main settings body to keep the screen file light.
    var appearanceSettings: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Appearance", selection: selectedAppearanceMode) {
                ForEach(SippedAppearanceMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 10)], spacing: 10) {
                ForEach(SippedAppTheme.allCases) { theme in
                    themeButton(theme)
                }
            }
        }
    }

    func themeButton(_ theme: SippedAppTheme) -> some View {
        let isSelected = selectedTheme.wrappedValue == theme

        return Button {
            selectedTheme.wrappedValue = theme
        } label: {
            HStack(spacing: 10) {
                Image(systemName: theme.systemImage)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(theme.accent)
                    .frame(width: 30, height: 30)
                    .background(theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 6) {
                    Text(theme.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)

                    HStack(spacing: 4) {
                        ForEach(themePreviewColors(for: theme), id: \.index) { swatch in
                            themeSwatch(swatch.color, border: swatch.border)
                        }
                        themeSwatch(theme.accent)
                    }
                }

                Spacer(minLength: 0)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.monsterGreen)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isSelected ? Color.monsterGreen.opacity(0.55) : Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    func themeSwatch(_ color: Color) -> some View {
        themeSwatch(color, border: Color.primary.opacity(0.12))
    }

    func themeSwatch(_ color: Color, border: Color) -> some View {
        // Small swatches preview only the palette that matches the selected appearance mode.
        Circle()
            .fill(color)
            .frame(width: 12, height: 12)
            .overlay(Circle().stroke(border, lineWidth: 1))
    }

    func themePreviewColors(for theme: SippedAppTheme) -> [(index: Int, color: Color, border: Color)] {
        // System mode can resolve to either appearance, so it keeps one light and one dark preview visible.
        switch appearanceMode {
        case .system:
            return [
                (0, theme.lightPalette.background, Color.primary.opacity(0.12)),
                (1, theme.darkPalette.background, Color.white.opacity(0.22))
            ]
        case .light:
            return [
                (0, theme.lightPalette.background, Color.primary.opacity(0.12)),
                (1, theme.lightPalette.card, Color.primary.opacity(0.12))
            ]
        case .dark:
            return [
                (0, theme.darkPalette.background, Color.white.opacity(0.22)),
                (1, theme.darkPalette.card, Color.white.opacity(0.22))
            ]
        }
    }
}
