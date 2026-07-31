import SwiftUI

struct AppIconSettingsView: View {
    @EnvironmentObject private var controller: AppIconSelectionController

    // Exactly three flexible columns make the nine-icon catalogue a stable 3x3 grid on every
    // iPhone width while still allowing labels to wrap at larger accessibility text sizes.
    private let columns = Array(
        repeating: GridItem(.flexible(minimum: 0), spacing: 10, alignment: .top),
        count: 3
    )

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("App Icon")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.primaryText)

                Text(platformExplanation)
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                ForEach(AppIconCatalogue.definitions) { definition in
                    iconButton(definition)
                }
            }

            if controller.isApplying {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Applying icon…")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }
                .accessibilityElement(children: .combine)
            }

            if let errorMessage = controller.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.dangerText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("app-icon-error")
            }

            if controller.selectedIconID != .defaultIcon,
               let defaultIcon = AppIconCatalogue.definition(for: .defaultIcon) {
                SippedSettingsActionButton(
                    title: "Reset App Icon",
                    systemImage: "arrow.counterclockwise",
                    kind: .reset
                ) {
                    // The app-icon controller continues to own the asynchronous system request;
                    // this component changes only the reset action's presentation hierarchy.
                    Task { await controller.select(defaultIcon) }
                }
                .disabled(controller.isApplying || !controller.supportsSelection)
            }
        }
        .padding(12)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
    }

    private var platformExplanation: String {
        switch controller.mode {
        case .systemManaged:
            "Choose the Sipped icon shown on your Home Screen. iOS confirms each change before Sipped saves it."
        case .temporaryDock:
            "Choose the Sipped image shown in the Dock while the app is running. It is restored each time Sipped launches."
        case .unavailable:
            "Alternate app icons are not available on this platform."
        }
    }

    private func iconButton(_ definition: AppIconDefinition) -> some View {
        let isSelected = controller.selectedIconID == definition.id

        return Button {
            Task {
                let previousID = controller.selectedIconID
                await controller.select(definition)
                if controller.selectedIconID != previousID {
                    SippedHaptics.notification(.success)
                }
            }
        } label: {
            // A dedicated card keeps the button's generic type shallow and protects the
            // physical-device Settings metadata fix from another oversized inline label.
            AppIconChoiceCard(definition: definition, isSelected: isSelected)
        }
        .buttonStyle(.plain)
        .disabled(controller.isApplying || !controller.supportsSelection)
        .accessibilityLabel(definition.title)
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
        .accessibilityHint(
            controller.supportsSelection
                ? "Changes the Sipped app icon on this device."
                : "App icon selection is unavailable on this platform."
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("app-icon-\(definition.id.rawValue)")
    }
}

private struct AppIconChoiceCard: View {
    let definition: AppIconDefinition
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            iconArtwork
            iconTitle
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 12))
    }

    private var iconArtwork: some View {
        Image(definition.previewAssetName)
            .resizable()
            .scaledToFit()
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(borderColour, lineWidth: isSelected ? 3 : 1)
            )
            .shadow(color: selectionShadow, radius: 10, y: 4)
    }

    private var iconTitle: some View {
        HStack(spacing: 5) {
            Text(definition.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(SippedThemeColor.primaryText)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 32, alignment: .topLeading)

            Spacer(minLength: 0)

            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(SippedThemeColor.accentText)
            }
        }
    }

    private var borderColour: SippedThemeColor {
        isSelected ? SippedThemeColor.accent : SippedThemeColor.strongSurfaceStroke
    }

    private var selectionShadow: SippedThemeColor {
        SippedThemeColor.accent.opacity(isSelected ? 0.28 : 0)
    }

    private var cardBackground: SippedThemeColor {
        isSelected ? SippedThemeColor.accent.opacity(0.12) : SippedThemeColor.card
    }
}
