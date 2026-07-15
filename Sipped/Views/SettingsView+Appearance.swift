import SwiftUI

extension SettingsView {
    // Appearance controls are isolated from the main settings body to keep the screen file light.
    var appearanceSettings: AnyView {
        AnyView(VStack(alignment: .leading, spacing: 14) {
            // Smaller opaque view boundaries prevent Swift's runtime metadata decoder from overflowing
            // its stack when the complete Settings screen is instantiated on a physical device.
            appearanceThemePickerSettings

            detailHeaderLayoutSettings

            collectionShelfSettings

            flavourTagCloudSettings

            imageTintSettings

            reduceMotionSettings
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.78), value: draftThemeRaw)
        .animation(.easeInOut(duration: 0.2), value: hasPendingThemeChange))
    }

    private var appearanceThemePickerSettings: AnyView {
        AnyView(VStack(alignment: .leading, spacing: 14) {
            Picker("Appearance", selection: selectedAppearanceMode) {
                ForEach(SippedAppearanceMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: selectedAppearanceMode.wrappedValue) {
                SippedHaptics.selection()
            }

            VStack(alignment: .leading, spacing: 6) {
                Picker("Theme behaviour", selection: selectedThemeMode) {
                    ForEach(SippedThemeMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: selectedThemeMode.wrappedValue) {
                    SippedHaptics.selection()
                }

                Text(selectedThemeMode.wrappedValue.explanation)
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            themeWardrobePreview(theme: previewTheme)
                .transaction { transaction in
                    // Palette samples should swap immediately so the picker feels live while the backdrop crossfades.
                    transaction.animation = nil
                }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 10)], spacing: 10) {
                ForEach(SippedAppTheme.allCases) { theme in
                    themeButton(theme)
                }
            }

            if hasPendingThemeChange {
                Button {
                    applyDraftTheme()
                } label: {
                    Label("Apply Theme", systemImage: "checkmark.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .sippedPrimaryAction()
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        })
    }

    private var imageTintSettings: AnyView {
        AnyView(VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: "camera.filters")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(SippedThemeColor.accent)
                    .frame(width: 30, height: 30)
                    .background(SippedThemeColor.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Tint images with theme colour")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.primaryText)
                    Text("Photos gently pick up the active theme accent without losing detail.")
                        .font(.caption)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)

                Toggle("", isOn: $imageTintEnabled)
                    .labelsHidden()
                    .sippedThemeTint()
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text("Intensity")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)

                    Spacer(minLength: 0)

                    Text(imageTintIntensity, format: .percent.precision(.fractionLength(0)))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(imageTintEnabled ? SippedThemeColor.primaryText : SippedThemeColor.secondaryText)
                }

                // The slider stays visible while disabled so users can see the available range before turning tinting on.
                Slider(
                    value: Binding(
                        get: { imageTintIntensity },
                        set: { imageTintIntensity = SippedImageTintPreference.snappedIntensity(for: $0) }
                    ),
                    in: 0...1
                )
                .sippedThemeTint()
                .disabled(!imageTintEnabled)
                .opacity(imageTintEnabled ? 1 : 0.45)
            }
        }
        .padding(12)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10)))
    }

    private var reduceMotionSettings: AnyView {
        AnyView(VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(SippedThemeColor.accent)
                    .frame(width: 30, height: 30)
                    .background(SippedThemeColor.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Reduce motion")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.primaryText)
                    Text("Keeps the background still and respects Accessibility motion features.")
                        .font(.caption)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)

                Toggle("", isOn: $reduceBackgroundMotion)
                    .labelsHidden()
                    .sippedThemeTint()
            }
        }
        .padding(12)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10)))
    }

    var flavourTagCloudSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: "tag.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(SippedThemeColor.flavourTag)
                    .frame(width: 30, height: 30)
                    .background(SippedThemeColor.flavourTag.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Show flavour tag cloud")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.primaryText)
                    Text("Adds the flavour cloud button to the stats toolbar.")
                        .font(.caption)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)

                Toggle("", isOn: $showFlavourTagCloud)
                    .labelsHidden()
                    .sippedThemeTint()
            }
        }
        .padding(12)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
    }

    var collectionShelfSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: "rectangle.grid.3x2.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(SippedThemeColor.accent)
                    .frame(width: 30, height: 30)
                    .background(SippedThemeColor.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Collection shelf view")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.primaryText)
                    Text("Show drinks as collectible shelf cards with tried/untried visual states.")
                        .font(.caption)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)

                Toggle("", isOn: $collectionShelfViewEnabled)
                    .labelsHidden()
                    .sippedThemeTint()
            }

            if collectionShelfViewEnabled {
                Divider()
                    .overlay(SippedThemeColor.strongSurfaceStroke)
                    .padding(.vertical, 2)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Favourite Colour")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.primaryText)
                    Text("Choose the colour used to highlight favourited cans in your collection.")
                        .font(.caption)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 108), spacing: 8)], spacing: 8) {
                    ForEach(CollectionShelfFavouriteColour.allCases) { colour in
                        collectionShelfFavouriteColourButton(colour)
                    }
                }
                .padding(.top, 3)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(12)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
        .animation(.easeInOut(duration: 0.2), value: collectionShelfViewEnabled)
    }

    private func collectionShelfFavouriteColourButton(_ colour: CollectionShelfFavouriteColour) -> some View {
        let isSelected = selectedCollectionShelfFavouriteColour.wrappedValue == colour
        let style = colour.style(for: previewColorScheme)

        return Button {
            SippedHaptics.selection()
            selectedCollectionShelfFavouriteColour.wrappedValue = colour
        } label: {
            HStack(spacing: 7) {
                Circle()
                    .fill(style.accent)
                    .frame(width: 17, height: 17)
                    .overlay(Circle().stroke(SippedThemeColor.primaryText.opacity(0.22), lineWidth: 1))

                Text(colour.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.primaryText)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(style.accent)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .background(style.accent.opacity(isSelected ? 0.18 : 0.06), in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(
                        isSelected
                            ? AnyShapeStyle(style.accent.opacity(0.92))
                            : AnyShapeStyle(SippedThemeColor.strongSurfaceStroke),
                        lineWidth: isSelected ? 2 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(colour.title) favourite colour")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    func themeButton(_ theme: SippedAppTheme) -> some View {
        let isSelected = draftTheme.wrappedValue == theme
        // Explicit type erasure keeps fixed preview colours composable with live semantic chrome
        // and also gives the compiler a small boundary for this intentionally rich card.
        let iconForeground = isSelected
            ? AnyShapeStyle(SippedThemeColor.onAccent)
            : AnyShapeStyle(theme.accent)
        let iconBackground = AnyShapeStyle(
            isSelected ? theme.accent : theme.accent.opacity(0.14)
        )
        let cardBackground = isSelected
            ? AnyShapeStyle(theme.accent.opacity(0.20))
            : AnyShapeStyle(SippedThemeColor.elevatedCard)
        let cardStroke = isSelected
            ? AnyShapeStyle(theme.accent.opacity(0.82))
            : AnyShapeStyle(SippedThemeColor.primaryText.opacity(0.08))

        return Button {
            SippedHaptics.selection()
            withAnimation(.spring(response: 0.34, dampingFraction: 0.74)) {
                draftTheme.wrappedValue = theme
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: theme.systemImage)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(iconForeground)
                    .frame(width: 30, height: 30)
                    .background(iconBackground, in: RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 6) {
                    Text(theme.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.primaryText)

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
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(theme.accent)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: isSelected ? 76 : 64)
            .background(cardBackground, in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(cardStroke, lineWidth: isSelected ? 2 : 1)
            )
            .shadow(color: isSelected ? theme.accent.opacity(0.34) : Color.clear, radius: isSelected ? 16 : 0, y: isSelected ? 6 : 0)
            .scaleEffect(isSelected ? 1.035 : 1)
        }
        .buttonStyle(.plain)
        .zIndex(isSelected ? 1 : 0)
    }

    func themeSwatch(_ color: Color) -> some View {
        themeSwatch(
            color,
            border: previewColorScheme == .dark ? Color.white.opacity(0.22) : Color.black.opacity(0.12)
        )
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
                (0, theme.lightPalette.background, Color.black.opacity(0.12)),
                (1, theme.darkPalette.background, Color.white.opacity(0.22))
            ]
        case .light:
            return [
                (0, theme.lightPalette.background, Color.black.opacity(0.12)),
                (1, theme.lightPalette.card, Color.black.opacity(0.12))
            ]
        case .dark:
            return [
                (0, theme.darkPalette.background, Color.white.opacity(0.22)),
                (1, theme.darkPalette.card, Color.white.opacity(0.22))
            ]
        }
    }

    func applyDraftTheme() {
        SippedHaptics.notification(.success)
        withAnimation(.easeInOut(duration: 0.28)) {
            // Committing the draft writes to AppStorage, which lets the root view rebuild the full app palette.
            selectedTheme.wrappedValue = previewTheme
        }
    }

    func themeWardrobePreview(theme: SippedAppTheme) -> some View {
        let palette = theme.palette(for: previewColorScheme)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: theme.systemImage)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(theme.accent)
                    .frame(width: 42, height: 42)
                    .background(theme.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 3) {
                    Text(theme.title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(previewPrimaryText)
                    Text(hasPendingThemeChange ? "Ready to wear" : "Wearing now")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(previewSecondaryText(for: palette))
                }

                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                previewCapsule(title: "Card", color: palette.card, textColor: previewPrimaryText)
                previewCapsule(title: "Accent", color: theme.accent, textColor: previewAccentText(theme: theme))
                previewCapsule(title: "Tag", color: palette.flavourTag.opacity(0.92), textColor: Color.white)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [
                    palette.background,
                    palette.elevatedCard,
                    theme.accent.opacity(0.30)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 12)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(theme.accent.opacity(0.45), lineWidth: 1)
        )
        .shadow(color: theme.accent.opacity(0.16), radius: 12, y: 5)
        .id(theme.rawValue)
    }

    func previewCapsule(title: String, color: Color, textColor: Color) -> some View {
        Text(title)
            .font(.caption.weight(.bold))
            .foregroundStyle(textColor)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 30)
            .background(color, in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(previewColorScheme == .dark ? 0.18 : 0.28), lineWidth: 1))
    }

    var previewColorScheme: ColorScheme {
        // System mode previews the actual environment while Light and Dark force the matching palette.
        selectedAppearanceMode.wrappedValue.colorScheme ?? colorScheme
    }

    var previewPrimaryText: Color {
        previewColorScheme == .dark ? Color(red: 0.97, green: 0.98, blue: 0.99) : Color(red: 0.09, green: 0.11, blue: 0.10)
    }

    func previewSecondaryText(for palette: SippedThemePalette) -> Color {
        palette.secondaryText
    }

    func previewAccentText(theme: SippedAppTheme) -> Color {
        switch theme {
        case .classic, .citrus, .midnight:
            return Color(red: 0.05, green: 0.07, blue: 0.08)
        case .berry, .ocean, .grape:
            return Color.white
        }
    }
}
