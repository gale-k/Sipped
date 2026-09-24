import SwiftUI

struct StatsLayoutSettingsView: View {
  @AppStorage(StatsSectionLayoutDocument.storageKey) private var storedLayout = Data()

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

      Button {
        SippedHaptics.selection()
        storedLayout = StatsSectionLayoutDocument.defaultDocument.encoded()
      } label: {
        Label("Reset Stats Layout", systemImage: "arrow.counterclockwise")
          .font(.headline)
          .frame(maxWidth: .infinity)
          .frame(minHeight: SippedPrimaryContentLayout.settingsActionMinimumHeight)
      }
      .buttonStyle(.bordered)
      .accessibilityIdentifier("settings.stats-layout.reset")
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
        .frame(width: 44, height: 44)
    }
    .buttonStyle(.bordered)
    .accessibilityLabel("\(label) \(section.title)")
    .accessibilityIdentifier(
      "settings.stats-layout.\(direction < 0 ? "up" : "down").\(section.rawValue)"
    )
  }
}
