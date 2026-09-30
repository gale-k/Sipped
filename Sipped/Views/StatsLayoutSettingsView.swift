import SwiftUI

struct StatsLayoutSettingsView: View {
  @AppStorage(StatsSectionLayoutDocument.storageKey) private var storedLayout = Data()
  // Reuse the existing preference key so moving the control preserves saved and synced choices.
  @AppStorage(FlavourTagCloudPreference.storageKey) private var showFlavourTagCloud = true

  private var layout: StatsSectionLayoutDocument {
    StatsSectionLayoutDocument.decode(storedLayout)
  }

  var body: some View {
    SippedSettingsPage(
      title: "Stats Layout",
      accessibilityIdentifier: "settings.page.stats-layout"
    ) {
      SippedSettingsSection(
        title: "Sections",
        subtitle: "Choose which groups appear after the Stats overview and arrange their order."
      ) {
        SippedSettingsContentCard {
          VStack(spacing: 0) {
            ForEach(Array(layout.orderedSections.enumerated()), id: \.element) { index, section in
              if index > 0 {
                Divider()
                  .overlay(SippedThemeColor.strongSurfaceStroke)
                  .accessibilityHidden(true)
              }
              sectionRow(section, index: index)
            }
          }
        }
      }

      // Use the shared Settings action so the finished button owns its minimum touch height.
      SippedSettingsActionButton(
        title: "Reset Stats Layout",
        systemImage: "arrow.counterclockwise",
        kind: .reset
      ) {
        SippedHaptics.selection()
        storedLayout = StatsSectionLayoutDocument.defaultDocument.encoded()
      }
      .accessibilityIdentifier("settings.stats-layout.reset")

      flavourTagCloudSettings
    }
  }

  private var flavourTagCloudSettings: some View {
    SippedSettingsContentCard {
      VStack(alignment: .leading, spacing: 8) {
        // A labelled toggle keeps the title available to VoiceOver and lets large text wrap.
        Toggle(isOn: $showFlavourTagCloud) {
          Label {
            VStack(alignment: .leading, spacing: 2) {
              Text("Show flavour tag cloud")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SippedThemeColor.primaryText)
              Text("Adds the flavour cloud button to the stats toolbar.")
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            }
          } icon: {
            Image(systemName: "tag.fill")
              .foregroundStyle(SippedThemeColor.flavourTag)
          }
        }
        .sippedThemeTint()
        .accessibilityIdentifier("settings.stats-layout.flavour-cloud.toggle")

        SippedSettingsActionButton(
          title: "Reset Flavour Cloud",
          systemImage: "arrow.counterclockwise",
          kind: .reset
        ) {
          // Reset only toolbar visibility; the independent section order and visibility stay saved.
          showFlavourTagCloud = true
          SippedHaptics.selection()
        }
        .accessibilityIdentifier("settings.stats-layout.flavour-cloud.reset")
      }
    }
  }

  private func sectionRow(_ section: StatsSectionGroup, index: Int) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Toggle(isOn: enabledBinding(for: section)) {
        Label {
          VStack(alignment: .leading, spacing: 3) {
            Text(section.title)
              .font(.headline)
            Text(section.subtitle)
              .font(.caption)
              .foregroundStyle(SippedThemeColor.secondaryText)
          }
        } icon: {
          Image(systemName: section.systemImage)
            .foregroundStyle(SippedThemeColor.accentText)
        }
      }
      .accessibilityIdentifier("settings.stats-layout.enabled.\(section.rawValue)")

      HStack(spacing: 10) {
        Spacer(minLength: 0)
        moveButton(section, direction: -1, label: "Move up", systemImage: "arrow.up")
          .disabled(index == 0)
        moveButton(
          section,
          direction: 1,
          label: "Move down",
          systemImage: "arrow.down"
        )
        .disabled(index == layout.orderedSections.count - 1)
      }
    }
    .padding(.vertical, 12)
  }

  private func enabledBinding(for section: StatsSectionGroup) -> Binding<Bool> {
    Binding(
      get: { layout.isEnabled(section) },
      set: { isEnabled in
        var updated = layout
        updated.setEnabled(isEnabled, for: section)
        storedLayout = updated.encoded()
      }
    )
  }

  private func moveButton(
    _ section: StatsSectionGroup,
    direction: Int,
    label: String,
    systemImage: String
  ) -> some View {
    Button {
      SippedHaptics.selection()
      var updated = layout
      updated.move(section, by: direction)
      storedLayout = updated.encoded()
    } label: {
      Label(label, systemImage: systemImage)
        .labelStyle(.iconOnly)
        // Twelve points plus the style's horizontal padding gives a 44-point-wide target.
        // The style supplies the height once, rather than padding an already 44-point label.
        .frame(width: 12)
    }
    .sippedSecondaryAction()
    .accessibilityLabel("\(label) \(section.title)")
    .accessibilityIdentifier(
      "settings.stats-layout.\(direction < 0 ? "up" : "down").\(section.rawValue)"
    )
  }
}
