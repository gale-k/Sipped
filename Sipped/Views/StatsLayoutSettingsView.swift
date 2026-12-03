import SwiftUI
import SwiftData

struct StatsLayoutSettingsView: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.modelContext) private var modelContext
  @AppStorage(StatsSectionLayoutDocument.storageKey) private var storedLayout = Data()
  // Reuse the existing preference key so moving the control preserves saved and synced choices.
  @AppStorage(FlavourTagCloudPreference.storageKey) private var showFlavourTagCloud = true
  @State private var saveError: String?

  private var layout: StatsSectionLayoutDocument {
    StatsSectionLayoutDocument.decode(storedLayout)
  }

  var body: some View {
    // The List owns scrolling and reordering together, so dragging never competes with a nested
    // ScrollView. Stable section identities keep each visibility toggle attached to its group.
    List {
      Section {
        ForEach(layout.orderedSections) { section in
          sectionRow(section)
            .listRowBackground(SippedThemeColor.card)
            .listRowInsets(EdgeInsets(
              top: 6,
              leading: SippedPrimaryContentLayout.cardPadding,
              bottom: 6,
              trailing: SippedPrimaryContentLayout.cardPadding
            ))
        }
        .onMove(perform: moveSections)
      } header: {
        SippedSettingsSectionHeader(
          title: "Sections",
          subtitle: "Choose which groups appear after the Stats overview and arrange their order."
        )
        .textCase(nil)
      }

      // Keep non-reorderable actions outside the movable Section, using the shared card controls.
      Section {
        VStack(spacing: SippedPrimaryContentLayout.settingsSectionSpacing) {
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
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
      }
    }
    #if os(iOS) || os(visionOS)
    // Always-active edit mode exposes Apple's three-line handles without an extra Edit button.
    .listStyle(.insetGrouped)
    .environment(\.editMode, .constant(.active))
    .listSectionSpacing(SippedPrimaryContentLayout.settingsSectionSpacing)
    #else
    .listStyle(.inset)
    #endif
    .scrollContentBackground(.hidden)
    // Let the native list supply grouping while matching the other Settings pages' content edges.
    .contentMargins(.horizontal, SippedPrimaryContentLayout.horizontalPadding, for: .scrollContent)
    .sippedPrimaryContentWidth()
    .sippedScrollableBottomInset(SippedScrollableChrome.floatingTabBarClearance)
    .sippedScreenBackground()
    .sippedThemeTint()
    .navigationTitle("Stats Layout")
    .sippedInlineNavigationTitle()
    .accessibilityIdentifier("settings.page.stats-layout")
    .portablePreferenceSaveAlert($saveError)
  }

  private var flavourTagCloudSettings: some View {
    SippedSettingsContentCard {
      VStack(alignment: .leading, spacing: 8) {
        // A labelled toggle keeps the title available to VoiceOver and lets large text wrap.
        Toggle(isOn: Binding(get: { showFlavourTagCloud }, set: saveFlavourCloudVisibility)) {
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
          saveFlavourCloudVisibility(true)
        }
        .accessibilityIdentifier("settings.stats-layout.flavour-cloud.reset")
      }
    }
  }

  private func saveFlavourCloudVisibility(_ isVisible: Bool) {
    // Toolbar visibility is portable, while this page's section order lives in device defaults.
    do {
      try PortableAppPreferenceStore.save(
        [FlavourTagCloudPreference.storageKey: .boolean(isVisible)], in: modelContext.container
      )
      SippedHaptics.selection()
    } catch { saveError = error.localizedDescription }
  }

  @ViewBuilder
  private func sectionRow(_ section: StatsSectionGroup) -> some View {
    // Accessibility sizes place the switch below the full-width label. This keeps the native
    // handle while preventing the switch from squeezing large words into narrow fragments.
    if dynamicTypeSize.isAccessibilitySize {
      VStack(alignment: .leading, spacing: 12) {
        sectionLabel(section)
        sectionToggle(section).labelsHidden()
      }
    } else {
      sectionToggle(section)
    }
  }

  private func sectionLabel(_ section: StatsSectionGroup) -> some View {
    HStack(alignment: .top, spacing: 10) {
      Image(systemName: section.systemImage)
        .foregroundStyle(SippedThemeColor.accentText)
      VStack(alignment: .leading, spacing: 3) {
        Text(section.title)
          .font(.headline)
          .foregroundStyle(SippedThemeColor.primaryText)
        Text(section.subtitle)
          .font(.caption)
          .foregroundStyle(SippedThemeColor.secondaryText)
      }
      .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func sectionToggle(_ section: StatsSectionGroup) -> some View {
    // Both presentations use the same saved binding and accessible label/actions.
    Toggle(isOn: enabledBinding(for: section)) {
      sectionLabel(section)
    }
    .accessibilityIdentifier("settings.stats-layout.enabled.\(section.rawValue)")
    // Retain explicit VoiceOver actions alongside the system's drag interaction.
    .accessibilityAction(named: "Move up") { moveSection(section, by: -1) }
    .accessibilityAction(named: "Move down") { moveSection(section, by: 1) }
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

  private func moveSections(from source: IndexSet, to destination: Int) {
    // Save the complete records so dragging a hidden group also preserves its visibility flag.
    var updated = layout
    updated.move(fromOffsets: source, toOffset: destination)
    storedLayout = updated.encoded()
    SippedHaptics.selection()
  }

  private func moveSection(_ section: StatsSectionGroup, by offset: Int) {
    var updated = layout
    updated.move(section, by: offset)
    storedLayout = updated.encoded()
    SippedHaptics.selection()
  }
}
