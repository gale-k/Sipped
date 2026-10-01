import SwiftUI
import SwiftData

extension SettingsView {
    // Edition nutrition editing is kept separate from import/export and tag management.
    @ViewBuilder
    var editionNutritionSettings: some View {
        if editionTags.isEmpty {
            Text("Add an Edition tag before setting custom caffeine, taurine, and sugar values.")
                .font(.subheadline)
                .foregroundStyle(SippedThemeColor.secondaryText)
        } else {
            VStack(alignment: .leading, spacing: 14) {
                Picker(
                    "Edition",
                    selection: Binding<PersistentIdentifier?>(
                        get: { selectedEditionID ?? editionTags.first?.persistentModelID },
                        set: { selectedEditionID = $0 }
                    )
                ) {
                    ForEach(editionTags) { tag in
                        Text(tag.name).tag(Optional(tag.persistentModelID))
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("settings.defaults.edition")

                if let defaultsBrandID,
                    brandPreferencesController.document.displaySettings(
                        for: defaultsBrandID
                    ).showsCanTexture
                {
                    Toggle("Can texture", isOn: editionCanTextureBinding())
                        .font(.subheadline.weight(.semibold))
                        .accessibilityHint(
                            "Sets the starting texture choice for new cans using this Edition. Individual cans can still override it."
                        )
                        .accessibilityIdentifier("settings.defaults.edition.texture")
                        .padding(14)
                        .background(
                            SippedThemeColor.elevatedCard,
                            in: RoundedRectangle(cornerRadius: 10)
                        )
                }

                // Old malformed defaults remain stored until the person corrects or resets them.
                // Show why the bounded controls cannot reproduce those original values.
                if let edition = selectedEdition,
                   !NutritionMetric.caffeine.isValid(edition.caffeineMilligrams)
                    || !NutritionMetric.taurine.isValid(edition.taurineMilligrams)
                    || !NutritionMetric.sugar.isValid(edition.sugarGrams) {
                    Text("Saved nutrition values are outside the supported range. Set new values or reset this Edition.")
                        .font(.footnote)
                        .foregroundStyle(SippedThemeColor.danger)
                }

                VStack(spacing: 14) {
                    nutritionStepper(
                        title: "Caffeine",
                        systemImage: "bolt.fill",
                        value: nutritionBinding(\.caffeineMilligrams, metric: .caffeine, defaultValue: Tag.defaultCaffeineMilligrams),
                        range: NutritionMetric.caffeine.range,
                        step: 5
                    )

                    nutritionStepper(
                        title: "Taurine",
                        systemImage: "drop.fill",
                        value: nutritionBinding(\.taurineMilligrams, metric: .taurine, defaultValue: Tag.defaultTaurineMilligrams),
                        range: NutritionMetric.taurine.range,
                        step: 50
                    )

                    nutritionStepper(
                        title: "Sugar",
                        systemImage: "cube.fill",
                        value: nutritionBinding(\.sugarGrams, metric: .sugar, defaultValue: Tag.defaultSugarGrams),
                        range: NutritionMetric.sugar.range,
                        step: 1,
                        unit: "g"
                    )
                }

                Divider()

                nutritionStepper(
                    title: "Completion Total",
                    systemImage: "list.number",
                    value: completionTotalBinding(),
                    range: 1...999,
                    step: 1,
                    unit: ""
                )

                HStack(spacing: 6) {
                    if selectedEdition?.completionTotal == nil {
                        Image(systemName: "wand.and.stars")
                            .font(.caption2)
                        Text("Auto-detected from collection (\(selectedEditionAutoTotal) can\(selectedEditionAutoTotal == 1 ? "" : "s"))")
                    } else {
                        Image(systemName: "pencil.circle")
                            .font(.caption2)
                        Text("Custom total set")
                    }
                }
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)

                SippedSettingsActionButton(
                    title: "Reset Selected Edition to Defaults",
                    systemImage: "arrow.counterclockwise",
                    kind: .reset
                ) {
                    // Clearing the optional overrides restores inherited values without deleting
                    // the Edition tag or changing its stable SwiftData identity.
                    selectedEdition?.caffeineMilligrams = nil
                    selectedEdition?.taurineMilligrams = nil
                    selectedEdition?.sugarGrams = nil
                    selectedEdition?.completionTotal = nil
                    resetEditionCanTextureDefault()
                    SippedHaptics.selection()
                }
            }
        }
    }

    func editionCanTextureBinding() -> Binding<Bool> {
        Binding(
            get: {
                guard let brandID = defaultsBrandID, let edition = selectedEdition else {
                    return false
                }
                let fallback = brandPreferencesController.document.displaySettings(
                    for: brandID
                ).defaultCanHasTexture
                return defaultValues(for: brandID).canTextureDefault(
                    forEditionSyncID: edition.syncID,
                    fallback: fallback
                )
            },
            set: { value in
                guard let brandID = defaultsBrandID, let edition = selectedEdition else { return }
                updateDefaultValues(
                    for: brandID,
                    mutation: { values, texture in
                        values.setCanTextureDefault(texture, forEditionSyncID: edition.syncID)
                    },
                    value: value
                )
            }
        )
    }

    func resetEditionCanTextureDefault() {
        guard let brandID = defaultsBrandID, let edition = selectedEdition else { return }
        updateDefaultValues(
            for: brandID,
            mutation: { values, syncID in
                values.setCanTextureDefault(nil, forEditionSyncID: syncID)
            },
            value: edition.syncID
        )
    }

    func nutritionBinding(_ keyPath: ReferenceWritableKeyPath<Tag, Int?>, metric: NutritionMetric, defaultValue: Int) -> Binding<Int> {
        Binding(
            get: {
                // Clamp the control's presentation only, preventing Stepper arithmetic on Int.max.
                // Reading Settings never rewrites existing data or changes historical totals.
                let value = selectedEdition?[keyPath: keyPath] ?? defaultValue
                return min(max(value, metric.range.lowerBound), metric.range.upperBound)
            },
            set: { value in
                guard metric.isValid(value) else { return }
                selectedEdition?[keyPath: keyPath] = value
            }
        )
    }

    func nutritionStepper(
        title: String,
        systemImage: String,
        value: Binding<Int>,
        range: ClosedRange<Int>,
        step: Int,
        unit: String = "mg"
    ) -> some View {
        Stepper(value: value, in: range, step: step) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.accentText)
                    .frame(width: 34, height: 34)
                    .background(SippedThemeColor.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                    Text("\(value.wrappedValue)\(unit)")
                        .font(.title3.weight(.bold))
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
    }
}
