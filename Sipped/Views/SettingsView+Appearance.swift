import SwiftUI
import SwiftData

enum AppearanceSettingsSymbols {
    // Keeping the audited symbol in one testable location prevents an unsupported variant from
    // silently returning to Settings during later visual polish.
    static let dailyRandom = "calendar.badge.clock"
}

private enum AppearanceSettingsSection: Int, CaseIterable, Identifiable {
    case daily
    case theme
    case appIcon
    case detailHeader
    case collectionShelf
    case wishlistFeatures
    case imageTint
    case motion

    var id: Int { rawValue }
}

extension SettingsView {
    // Appearance controls are isolated from the main settings body to keep the screen file light.
    var appearanceSettings: AnyView {
        // A data-driven ForEach keeps the getter's concrete type shallow. Each sizeable section is
        // constructed through a separate type-erased call only when SwiftUI requests that row,
        // preventing the physical-device generic metadata decoder from recursing through all six
        // section types at once.
        AnyView(
            VStack(alignment: .leading, spacing: 14) {
                ForEach(AppearanceSettingsSection.allCases) { section in
                    appearanceSection(section)
                }

                SippedSettingsActionButton(
                    title: "Reset All Appearance Settings",
                    systemImage: "arrow.counterclockwise",
                    kind: .reset
                ) {
                    // Resetting visual preferences keeps every collection record and can be changed
                    // again immediately, so it uses the shared neutral reset hierarchy.
                    showingAppearanceResetConfirmation = true
                }
                .accessibilityHint("Restores visual defaults without changing your collection or logs.")
            }
            .animation(.spring(response: 0.34, dampingFraction: 0.78), value: draftThemeRaw)
            .animation(.easeInOut(duration: 0.2), value: hasPendingThemeChange))
    }

    private func appearanceSection(_ section: AppearanceSettingsSection) -> AnyView {
        // Returning AnyView from the switch prevents the caller from inheriting each section's
        // nested generic type while keeping the existing bindings and behaviour intact.
        switch section {
        case .daily: dailyAppearanceSettings
        case .theme:
            AnyView(
                appearanceThemePickerSettings
                    .disabled(dailyAppearanceController.isEnabled)
                    .opacity(dailyAppearanceController.isEnabled ? 0.52 : 1)
            )
        case .appIcon: AnyView(AppIconSettingsView())
        case .detailHeader:
            AnyView(
                detailHeaderLayoutSettings
                    .disabled(dailyAppearanceController.isEnabled)
                    .opacity(dailyAppearanceController.isEnabled ? 0.52 : 1)
            )
        case .collectionShelf:
            AnyView(
                collectionShelfSettings
                    .disabled(dailyAppearanceController.isEnabled)
                    .opacity(dailyAppearanceController.isEnabled ? 0.52 : 1)
            )
        case .wishlistFeatures: AnyView(wishlistFeatureSettings)
        case .imageTint: imageTintSettings
        case .motion: reduceMotionSettings
        }
    }

    private var dailyAppearanceSettings: AnyView {
        AnyView(
            VStack(alignment: .leading, spacing: 12) {
                dailyAppearanceHeader

                if dailyAppearanceController.isEnabled,
                   let bundle = dailyAppearanceController.currentBundle {
                    Divider()
                        .overlay(SippedThemeColor.strongSurfaceStroke)

                    VStack(alignment: .leading, spacing: 5) {
                        Text("Today")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(SippedThemeColor.secondaryText)
                        Text(bundle.summary)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(SippedThemeColor.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("appearance.daily.summary")
                        Text("Daily mode is controlling Theme, Can Detail Header and Collection Appearance. Your manual choices remain saved underneath.")
                            .font(.caption)
                            .foregroundStyle(SippedThemeColor.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button {
                        dailyAppearanceController.shuffleToday(profile: dailyAccessibilityProfile)
                        SippedHaptics.notification(.success)
                    } label: {
                        Label("Shuffle Today’s Appearance", systemImage: "shuffle")
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("appearance.daily.shuffle")
                }
            }
            .padding(12)
            .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
            .animation(.easeInOut(duration: 0.2), value: dailyAppearanceController.isEnabled)
        )
    }

    @ViewBuilder
    private var dailyAppearanceHeader: some View {
        if dynamicTypeSize.isAccessibilitySize {
            // Accessibility sizes separate the fixed-size chrome from the copy so neither the
            // icon nor toggle can collide with the enlarged title and explanation.
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    dailyAppearanceIcon
                    Spacer(minLength: 0)
                    dailyAppearanceToggle
                }
                dailyAppearanceCopy
            }
        } else {
            HStack(alignment: .top, spacing: 12) {
                dailyAppearanceIcon
                dailyAppearanceCopy
                Spacer(minLength: 0)
                dailyAppearanceToggle
            }
        }
    }

    private var dailyAppearanceIcon: some View {
        // This symbol is available on every supported iOS runtime; the former sparkles variant
        // rendered as an empty square and emitted a console fault.
        Image(systemName: AppearanceSettingsSymbols.dailyRandom)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(SippedThemeColor.accentText)
            .frame(width: 30, height: 30)
            .background(
                SippedThemeColor.accent.opacity(0.14),
                in: RoundedRectangle(cornerRadius: 8)
            )
    }

    private var dailyAppearanceCopy: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Random Appearance Each Day")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SippedThemeColor.primaryText)
            Text("Give Sipped a different theme, can header and collection shelf style each day.")
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var dailyAppearanceToggle: some View {
        // The native title stays available to VoiceOver when the separate visual heading reflows.
        Toggle("Random Appearance Each Day", isOn: Binding(
            get: { dailyAppearanceController.isEnabled },
            set: { enabled in
                guard saveAppearancePreferences([DailyAppearanceController.enabledStorageKey: .boolean(enabled)]) else { return }
                dailyAppearanceController.reloadFromDefaults(profile: dailyAccessibilityProfile)
                SippedHaptics.selection()
            }
        ))
        .labelsHidden()
        .sippedThemeTint()
        .accessibilityIdentifier("appearance.daily.toggle")
    }

    private var dailyAccessibilityProfile: DailyAppearanceAccessibilityProfile {
        DailyAppearanceAccessibilityProfile(
            increasedContrast: effectiveColorSchemeContrast == .increased
        )
    }

    private var appearanceThemePickerSettings: AnyView {
        AnyView(
            VStack(alignment: .leading, spacing: 14) {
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

                SippedThemePreview(
                    theme: previewTheme,
                    colorScheme: previewColorScheme,
                    statusText: hasPendingThemeChange ? "Ready to wear" : "Wearing now"
                )
                .accessibilityIdentifier("appearance.theme.preview")
                .transaction { transaction in
                    // Palette samples should swap immediately so the picker feels live while the backdrop crossfades.
                    transaction.animation = nil
                }

                LazyVGrid(
                    columns: [
                        GridItem(
                            .adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 220 : 132),
                            spacing: 10
                        )
                    ],
                    spacing: 10
                ) {
                    ForEach(SippedAppTheme.selectableCases) { theme in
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
                    .accessibilityIdentifier("theme.apply")
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                appearanceResetButton("Reset Theme") {
                    guard saveAppearancePreferences(themeDefaults) else { return }
                    appearanceModeRaw = SippedAppearanceMode.system.rawValue
                    draftThemeRaw = SippedAppTheme.classic.rawValue
                }
            })
    }

    private var imageTintSettings: AnyView {
        AnyView(
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Image(systemName: "camera.filters")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(SippedThemeColor.accentText)
                        .frame(width: 30, height: 30)
                        .background(
                            SippedThemeColor.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))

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

                    Toggle("Tint images with theme colour", isOn: portableAppearanceToggle(imageTintEnabled, key: SippedImageTintPreference.enabledStorageKey))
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
                            .foregroundStyle(
                                imageTintEnabled ? SippedThemeColor.primaryText : SippedThemeColor.secondaryText)
                    }

                    // The slider stays visible while disabled so users can see the available range before turning tinting on.
                    Slider(
                        value: Binding(
                            get: { imageTintIntensity },
                            set: { rawValue in
                                let intensity = SippedImageTintPreference.snappedIntensity(for: rawValue)
                                guard intensity != imageTintIntensity else { return }
                                _ = saveAppearancePreferences([SippedImageTintPreference.intensityStorageKey: .decimal(intensity)])
                            }
                        ),
                        in: 0...1
                    ) {
                        Text("Intensity")
                    }
                    .labelsHidden()
                    .accessibilityValue(Text(imageTintIntensity, format: .percent.precision(.fractionLength(0))))
                    .sippedThemeTint()
                    .disabled(!imageTintEnabled)
                    .opacity(imageTintEnabled ? 1 : 0.45)
                }

                appearanceResetButton("Reset Image Tint") {
                    _ = saveAppearancePreferences(imageTintDefaults)
                }
            }
            .padding(12)
            .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10)))
    }

    private var reduceMotionSettings: AnyView {
        AnyView(
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(SippedThemeColor.accentText)
                        .frame(width: 30, height: 30)
                        .background(
                            SippedThemeColor.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))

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

                    Toggle("Reduce motion", isOn: $reduceBackgroundMotion)
                        .labelsHidden()
                        .sippedThemeTint()
                }

                appearanceResetButton("Reset Motion") {
                    reduceBackgroundMotion = false
                }
            }
            .padding(12)
            .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10)))
    }

    var wishlistFeatureSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: "bookmark.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(SippedThemeColor.rating)
                    .frame(width: 30, height: 30)
                    .background(
                        SippedThemeColor.rating.opacity(0.14),
                        in: RoundedRectangle(cornerRadius: 8)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text("Show Wishlist Features")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.primaryText)
                    Text("Show wishlist controls, filters, and collection information throughout the app.")
                        .font(.caption)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)

                Toggle("Show Wishlist Features", isOn: portableAppearanceToggle(wishlistFeaturesEnabled, key: WishlistFeaturePreference.storageKey))
                    .labelsHidden()
                    .sippedThemeTint()
                    .accessibilityIdentifier("appearance.wishlist-features.toggle")
            }

            appearanceResetButton("Reset Wishlist Features") {
                // Reset restores the compatibility default without touching any stored statuses.
                _ = saveAppearancePreferences([WishlistFeaturePreference.storageKey: .boolean(WishlistFeaturePreference.defaultValue)])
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
                    .foregroundStyle(SippedThemeColor.accentText)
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

                Toggle("Collection shelf view", isOn: portableAppearanceToggle(collectionShelfViewEnabled, key: CollectionShelfPreference.storageKey))
                    .labelsHidden()
                    .sippedThemeTint()
                    .accessibilityIdentifier("appearance.collection-shelf.toggle")
            }

            if collectionShelfViewEnabled {
                Divider()
                    .overlay(SippedThemeColor.strongSurfaceStroke)
                    .padding(.vertical, 2)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Favourite Colour")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.primaryText)
                    // Describe the resulting state without retaining the outdated confirmation wording.
                    Text("Choose the colour used to highlight favourite cans in your collection.")
                        .font(.caption)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // Nine colours use an intentional 3x3 matrix. Flexible columns preserve the
                // layout on narrow iPhones, while each row grows for wrapped accessibility text.
                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.flexible(minimum: 0), spacing: 8),
                        count: 3
                    ),
                    spacing: 8
                ) {
                    ForEach(CollectionShelfFavouriteColour.allCases) { colour in
                        collectionShelfFavouriteColourButton(colour)
                    }
                }
                .padding(.top, 3)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            appearanceResetButton("Reset Collection Appearance") {
                _ = saveAppearancePreferences(collectionDefaults)
            }
        }
        .padding(12)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
        .animation(.easeInOut(duration: 0.2), value: collectionShelfViewEnabled)
    }

    private func collectionShelfFavouriteColourButton(_ colour: CollectionShelfFavouriteColour)
        -> some View
    {
        let isSelected = selectedCollectionShelfFavouriteColour.wrappedValue == colour
        let style = colour.style(for: previewColorScheme)

        return Button {
            SippedHaptics.selection()
            selectedCollectionShelfFavouriteColour.wrappedValue = colour
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(style.accent)
                    .frame(width: 16, height: 16)
                    .overlay(Circle().stroke(SippedThemeColor.primaryText.opacity(0.22), lineWidth: 1))

                Text(colour.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.primaryText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(
                style.accent.opacity(isSelected ? 0.18 : 0.06), in: RoundedRectangle(cornerRadius: 8)
            )
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(style.accent)
                        .padding(4)
                }
            }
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
        .accessibilityIdentifier("appearance.favourite-colour.\(colour.rawValue)")
    }

    func themeButton(_ theme: SippedAppTheme) -> some View {
        let isSelected = draftTheme.wrappedValue == theme
        // Explicit type erasure keeps fixed preview colours composable with live semantic chrome
        // and also gives the compiler a small boundary for this intentionally rich card.
        let iconForeground =
            isSelected
            ? AnyShapeStyle(SippedThemeColor.onAccent)
            : AnyShapeStyle(theme.accent)
        let iconBackground = AnyShapeStyle(
            isSelected ? theme.accent : theme.accent.opacity(0.14)
        )
        let cardBackground =
            isSelected
            ? AnyShapeStyle(theme.accent.opacity(0.20))
            : AnyShapeStyle(SippedThemeColor.elevatedCard)
        let cardStroke =
            isSelected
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
                        .fixedSize(horizontal: false, vertical: true)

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
            .shadow(
                color: isSelected ? theme.accent.opacity(0.34) : Color.clear, radius: isSelected ? 16 : 0,
                y: isSelected ? 6 : 0
            )
            .scaleEffect(isSelected ? 1.035 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("theme.\(theme.rawValue)")
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
        .zIndex(isSelected ? 1 : 0)
    }

    func themeSwatch(_ color: Color) -> some View {
        themeSwatch(
            color,
            border: previewColorScheme == .dark ? Color.white.opacity(0.22) : Color.black.opacity(0.12)
        )
    }

    func themeSwatch(_ color: Color, border: Color) -> some View {
        // Rounded surface tiles read as a theme palette rather than a fixed favourite-colour dot.
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(color)
            .frame(width: 18, height: 10)
            .overlay(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .stroke(border, lineWidth: 1)
            )
    }

    func themePreviewColors(for theme: SippedAppTheme) -> [(index: Int, color: Color, border: Color)] {
        // System mode can resolve to either appearance, so it keeps one light and one dark preview visible.
        switch appearanceMode {
        case .system:
            return [
                (0, theme.lightPalette.background, Color.black.opacity(0.12)),
                (1, theme.darkPalette.background, Color.white.opacity(0.22)),
            ]
        case .light:
            return [
                (0, theme.lightPalette.background, Color.black.opacity(0.12)),
                (1, theme.lightPalette.card, Color.black.opacity(0.12)),
            ]
        case .dark:
            return [
                (0, theme.darkPalette.background, Color.white.opacity(0.22)),
                (1, theme.darkPalette.card, Color.white.opacity(0.22)),
            ]
        }
    }

    func applyDraftTheme() {
        let saved = withAnimation(.easeInOut(duration: 0.28)) {
            saveAppearancePreferences([SippedAppTheme.storageKey: .text(previewTheme.rawValue)])
        }
        if saved { SippedHaptics.notification(.success) }
    }

    // Commit the managed source before publishing AppStorage, so a failed save leaves the last
    // selection visible and a later hydration cannot undo a successful one.
    func saveAppearancePreferences(_ values: [String: PortablePreferenceValueDocument]) -> Bool {
        do {
            try PortableAppPreferenceStore.save(values, in: modelContext.container)
            appearanceErrorMessage = nil
            return true
        } catch {
            appearanceErrorMessage = error.localizedDescription
            return false
        }
    }

    private func portableAppearanceToggle(_ current: Bool, key: String) -> Binding<Bool> {
        Binding(get: { current }, set: { _ = saveAppearancePreferences([key: .boolean($0)]) })
    }

    private var themeDefaults: [String: PortablePreferenceValueDocument] {
        [SippedAppTheme.storageKey: .text(SippedAppTheme.classic.rawValue),
         SippedThemeMode.storageKey: .text(SippedThemeMode.constant.rawValue)]
    }

    private var collectionDefaults: [String: PortablePreferenceValueDocument] {
        [CollectionShelfPreference.storageKey: .boolean(false),
         CollectionShelfFavouriteColour.storageKey: .text(CollectionShelfFavouriteColour.defaultValue.rawValue)]
    }

    private var imageTintDefaults: [String: PortablePreferenceValueDocument] {
        [SippedImageTintPreference.enabledStorageKey: .boolean(false),
         SippedImageTintPreference.intensityStorageKey: .decimal(0.25)]
    }

    func resetAllAppearanceSettings() {
        var portableDefaults = themeDefaults
        portableDefaults.merge(collectionDefaults) { _, reset in reset }
        portableDefaults.merge(imageTintDefaults) { _, reset in reset }
        portableDefaults[DailyAppearanceController.enabledStorageKey] = .boolean(false)
        portableDefaults[WishlistFeaturePreference.storageKey] = .boolean(WishlistFeaturePreference.defaultValue)
        guard saveAppearancePreferences(portableDefaults) else { return }
        // Local appearance controls and the generated bundle reset only after the grouped
        // portable write succeeds, without adding their keys to iCloud.
        dailyAppearanceController.resetGeneratedState()
        appearanceModeRaw = SippedAppearanceMode.system.rawValue
        draftThemeRaw = SippedAppTheme.classic.rawValue
        detailHeaderLayoutRaw = DrinkDetailHeaderLayout.fullHero.rawValue
        reduceBackgroundMotion = false

        if let defaultIcon = AppIconCatalogue.definition(for: .defaultIcon) {
            Task { await appIconController.select(defaultIcon) }
        }
        SippedHaptics.notification(.success)
    }

    @ViewBuilder
    func appearanceResetButton(_ title: String, action: @escaping () -> Void) -> some View {
        SippedSettingsActionButton(
            title: title,
            systemImage: "arrow.counterclockwise",
            kind: .reset
        ) {
            // Every per-section appearance reset uses the same neutral treatment and preserves the
            // original storage mutation supplied by its caller.
            action()
            SippedHaptics.selection()
        }
    }

    var previewColorScheme: ColorScheme {
        // System mode previews the actual environment while Light and Dark force the matching palette.
        selectedAppearanceMode.wrappedValue.colorScheme ?? colorScheme
    }

}
