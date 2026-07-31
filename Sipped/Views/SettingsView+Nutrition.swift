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

                VStack(spacing: 14) {
                    nutritionStepper(
                        title: "Caffeine",
                        systemImage: "bolt.fill",
                        value: nutritionBinding(\.caffeineMilligrams, defaultValue: Tag.defaultCaffeineMilligrams),
                        range: 0...500,
                        step: 5
                    )

                    nutritionStepper(
                        title: "Taurine",
                        systemImage: "drop.fill",
                        value: nutritionBinding(\.taurineMilligrams, defaultValue: Tag.defaultTaurineMilligrams),
                        range: 0...3000,
                        step: 50
                    )

                    nutritionStepper(
                        title: "Sugar",
                        systemImage: "cube.fill",
                        value: nutritionBinding(\.sugarGrams, defaultValue: Tag.defaultSugarGrams),
                        range: 0...100,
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
                    SippedHaptics.selection()
                }
            }
        }
    }

    func nutritionBinding(_ keyPath: ReferenceWritableKeyPath<Tag, Int?>, defaultValue: Int) -> Binding<Int> {
        Binding(
            get: { selectedEdition?[keyPath: keyPath] ?? defaultValue },
            set: { selectedEdition?[keyPath: keyPath] = $0 }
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
