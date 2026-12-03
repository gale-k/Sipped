import SwiftUI
import SwiftData

struct HomeBaseSettingsView: View {
    let packs: [ExpeditionPack]
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.modelContext) private var modelContext
    @AppStorage(ExpeditionHomeBasePreference.storageKey) private var homeBaseIdentifier = ""
    @State private var saveError: String?

    private var choices: [ExpeditionLocation] {
        ExpeditionLocationCatalogue.selectableLocations(
            from: packs.filter { $0.packType.requiresGeography }.map(\.countryOrRegion),
            retaining: homeBaseIdentifier
        )
    }

    private var countries: [ExpeditionLocation] { choices.filter { $0.kind == .country } }
    private var regions: [ExpeditionLocation] { choices.filter { $0.kind == .region } }
    private var selectedName: String {
        ExpeditionHomeBasePreference.resolvedLocation(rawIdentifier: homeBaseIdentifier)?.displayName ?? "Not Set"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Choose the country or region you consider home. Sipped uses this only to tailor expedition wording and does not access your location.")
                .font(.subheadline)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            Menu {
                Button("Not Set") { select("") }
                if !countries.isEmpty {
                    Section("Countries") {
                        ForEach(countries) { location in
                            Button(location.displayName) { select(location.id) }
                        }
                    }
                }
                if !regions.isEmpty {
                    Section("Regions") {
                        ForEach(regions) { location in
                            Button(location.displayName) { select(location.id) }
                        }
                    }
                }
            } label: {
                homeBasePickerLabel
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Home Base")
            .accessibilityValue(selectedName)
            .accessibilityHint("Choose or clear the country or region you consider home.")

            if choices.isEmpty {
                Label("Import a recognised country or region expedition pack to add Home Base choices.", systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !homeBaseIdentifier.isEmpty {
                SippedSettingsActionButton(
                    title: "Clear Home Base",
                    systemImage: "xmark.circle",
                    kind: .reset
                ) {
                    // Clearing the presentation preference is immediately reversible, so it uses
                    // the shared neutral reset treatment rather than destructive red.
                    select("")
                }
                .accessibilityHint("Returns expedition wording to its neutral state.")
            }
        }
        .portablePreferenceSaveAlert($saveError)
    }

    @ViewBuilder
    private var homeBasePickerLabel: some View {
        if dynamicTypeSize.isAccessibilitySize {
            // Accessibility text receives the full row width beneath the fixed picker chrome.
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    homeBaseIcon
                    Spacer(minLength: 0)
                    homeBaseChevron
                }
                homeBaseCopy
            }
        } else {
            HStack(spacing: 12) {
                homeBaseIcon
                homeBaseCopy
                Spacer(minLength: 0)
                homeBaseChevron
            }
        }
    }

    private var homeBaseIcon: some View {
        Image(systemName: "house.and.flag.fill")
            .foregroundStyle(SippedThemeColor.accentText)
    }

    private var homeBaseCopy: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Home Base")
                .font(.caption.weight(.semibold))
                .foregroundStyle(SippedThemeColor.secondaryText)
            Text(selectedName)
                .font(.headline)
                .foregroundStyle(SippedThemeColor.primaryText)
                .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var homeBaseChevron: some View {
        Image(systemName: "chevron.up.chevron.down")
            .font(.caption.weight(.bold))
            .foregroundStyle(SippedThemeColor.secondaryText)
    }

    private func select(_ identifier: String) {
        // An empty identifier is an explicit portable choice, so clearing it survives hydration.
        do {
            try PortableAppPreferenceStore.save(
                [ExpeditionHomeBasePreference.storageKey: .text(identifier)], in: modelContext.container
            )
            SippedHaptics.selection()
        } catch { saveError = error.localizedDescription }
    }
}
