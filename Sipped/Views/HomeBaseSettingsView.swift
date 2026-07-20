import SwiftUI

struct HomeBaseSettingsView: View {
    let packs: [ExpeditionPack]
    @AppStorage(ExpeditionHomeBasePreference.storageKey) private var homeBaseIdentifier = ""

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
                HStack(spacing: 12) {
                    Image(systemName: "house.and.flag.fill")
                        .foregroundStyle(SippedThemeColor.accentText)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Home Base")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(SippedThemeColor.secondaryText)
                        Text(selectedName)
                            .font(.headline)
                            .foregroundStyle(SippedThemeColor.primaryText)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }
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
                Button("Clear Home Base", role: .destructive) { select("") }
                    .font(.subheadline.weight(.semibold))
                    .accessibilityHint("Returns expedition wording to its neutral state.")
            }
        }
    }

    private func select(_ identifier: String) {
        // Preference changes intentionally update presentation only; no model context is involved.
        SippedHaptics.selection()
        homeBaseIdentifier = identifier
    }
}
