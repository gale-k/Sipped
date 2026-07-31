import SwiftData
import SwiftUI

// Every editable tag type uses the same disclosure card so drink and context tags have one
// predictable interaction, while each parent continues to own its existing editor state.
private struct TagTypeDisclosureCard<Content: View>: View {
  let title: String
  let subtitle: String
  let systemImage: String
  let accessibilityIdentifier: String
  @Binding var isExpanded: Bool
  @ViewBuilder let content: () -> Content

  var body: some View {
    VStack(alignment: .leading, spacing: isExpanded ? 12 : 0) {
      Button {
        SippedHaptics.selection()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
          isExpanded.toggle()
        }
      } label: {
        HStack(alignment: .top, spacing: 10) {
          Image(systemName: systemImage)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(SippedThemeColor.accentText)
            .frame(width: 20)

          VStack(alignment: .leading, spacing: 2) {
            Text(title)
              .font(.headline)
              .foregroundStyle(SippedThemeColor.primaryText)
            Text(subtitle)
              .font(.caption)
              .foregroundStyle(SippedThemeColor.secondaryText)
          }

          Spacer(minLength: 12)

          Image(systemName: "chevron.down")
            .font(.caption.weight(.semibold))
            .foregroundStyle(SippedThemeColor.secondaryText)
            .rotationEffect(.degrees(isExpanded ? 0 : -90))
            .padding(.top, 4)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .frame(minHeight: 44)
      .accessibilityLabel(title)
      .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
      .accessibilityHint(isExpanded ? "Collapses this tag type." : "Expands this tag type.")
      .accessibilityIdentifier(accessibilityIdentifier)

      if isExpanded {
        content()
          .transition(.opacity.combined(with: .move(edge: .top)))
      }
    }
    .padding(18)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
    .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isExpanded)
  }
}

// Forms use this selection-only surface. Catalogue creation, renaming and deletion are deliberately
// absent so a logging flow cannot make a global taxonomy change by accident.
struct ContextTagSelectionView: View {
  let kind: ContextTagKind
  @Binding var selection: Set<String>

  @AppStorage(ContextTagCatalogueStore.storageKey) private var catalogueData = Data()

  private var catalogueNames: [String] {
    ContextTagCatalogueStore.document(from: catalogueData)
      .presets(for: kind)
      .map(\.name)
  }

  private var displayedNames: [String] {
    // Assigned legacy values remain removable even after their matching preset is renamed or
    // deleted. Case-insensitive coalescing prevents a duplicate chip without rewriting storage.
    var names = catalogueNames
    for historicalName in selection where !names.contains(where: {
      $0.compare(historicalName, options: .caseInsensitive) == .orderedSame
    }) {
      names.append(historicalName)
    }
    return names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(kind.pluralDisplayName)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(SippedThemeColor.secondaryText)

      if displayedNames.isEmpty {
        Text("No context tags have been created yet. Add context tags in Settings.")
          .font(.footnote)
          .foregroundStyle(SippedThemeColor.secondaryText)
          .fixedSize(horizontal: false, vertical: true)
      } else {
        FlowLayout(spacing: 8, lineSpacing: 8) {
          ForEach(displayedNames, id: \.self) { name in
            let selectedName = selection.first {
              $0.compare(name, options: .caseInsensitive) == .orderedSame
            }
            let isSelected = selectedName != nil
            Button {
              SippedHaptics.selection()
              if let selectedName { selection.remove(selectedName) }
              else { selection.insert(name) }
            } label: {
              Text(name)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .foregroundStyle(isSelected ? SippedThemeColor.onAccent : tint)
                .background(isSelected ? tint : tint.opacity(0.14), in: Capsule())
            }
            .buttonStyle(.plain)
            .frame(minHeight: 44)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityHint(isSelected ? "Removes this context from the drink." : "Adds this context to the drink.")
          }
        }
      }
    }
  }

  private var tint: SippedThemeColor {
    kind == .mood ? SippedThemeColor.accent : SippedThemeColor.warning
  }
}

struct ContextTagsSettingsView: View {
  @Query private var cans: [Can]
  @AppStorage(ContextTagCatalogueStore.storageKey) private var catalogueData = Data()

  @State private var document = ContextTagCatalogueDocument.builtIn
  @State private var newMoodName = ""
  @State private var newOccasionName = ""
  // Tag types start collapsed to keep the Tags overview compact, then expand independently for
  // the lifetime of this screen.
  @State private var moodExpanded = false
  @State private var occasionExpanded = false
  @State private var editingID: UUID?
  @State private var editingName = ""
  @State private var pendingDeletion: ContextTagPreset?
  @State private var message: String?

  // Embedded mode lets the Tags page reuse the complete management UI without adding another
  // scroll view, background, or navigation title around it.
  let isEmbedded: Bool

  init(isEmbedded: Bool = false) {
    self.isEmbedded = isEmbedded
  }

  @ViewBuilder
  var body: some View {
    if isEmbedded {
      managementContent
    } else {
      SippedSettingsPage(
        title: "Context Tags",
        accessibilityIdentifier: "settings.page.context-tags"
      ) {
        // Historical deep links use the same direct hierarchy as the combined Tags destination.
        managementContent
      }
    }
  }

  private var managementContent: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text("Manage reusable moods and occasions here. Renaming or deleting a preset never changes context already saved on a drink.")
        .font(.subheadline)
        .foregroundStyle(SippedThemeColor.secondaryText)
        .fixedSize(horizontal: false, vertical: true)

      if document.presets.isEmpty {
        Text("No context tags have been created yet. Add context tags in Settings.")
          .font(.subheadline)
          .foregroundStyle(SippedThemeColor.secondaryText)
      }

      contextSection(kind: .mood, newName: $newMoodName, isExpanded: $moodExpanded)
      contextSection(kind: .occasion, newName: $newOccasionName, isExpanded: $occasionExpanded)

      if let message {
        Label(message, systemImage: "exclamationmark.triangle.fill")
          .font(.footnote)
          .foregroundStyle(SippedThemeColor.dangerText)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .onAppear { document = ContextTagCatalogueStore.document(from: catalogueData) }
    .confirmationDialog(
      "Delete \(pendingDeletion?.name ?? "this context tag")?",
      isPresented: Binding(
        get: { pendingDeletion != nil },
        set: { if !$0 { pendingDeletion = nil } }
      ),
      titleVisibility: .visible
    ) {
      Button("Delete Preset", role: .destructive) { deletePendingPreset() }
      Button("Cancel", role: .cancel) { pendingDeletion = nil }
    } message: {
      if let pendingDeletion {
        Text("This preset is used by \(usageText(for: pendingDeletion)). Historical drinks will keep their saved value.")
      }
    }
  }

  private func contextSection(
    kind: ContextTagKind,
    newName: Binding<String>,
    isExpanded: Binding<Bool>
  ) -> some View {
    TagTypeDisclosureCard(
      title: kind.pluralDisplayName,
      subtitle: "Shared across every brand",
      systemImage: kind == .mood ? "face.smiling" : "calendar.badge.clock",
      accessibilityIdentifier: "settings.tags.\(kind.rawValue).disclosure",
      isExpanded: isExpanded
    ) {
      VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 8) {
          TextField("New \(kind.displayName.lowercased())", text: newName)
            .sippedTextFieldStyle()
            .sippedNameInputTraits()
            .onSubmit { addPreset(kind: kind, name: newName) }
          Button("Add") { addPreset(kind: kind, name: newName) }
            .sippedPrimaryAction()
            .disabled(newName.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }

        ForEach(document.presets(for: kind)) { preset in
          contextRow(preset)
        }
      }
    }
  }

  private func contextRow(_ preset: ContextTagPreset) -> some View {
    HStack(spacing: 10) {
      if editingID == preset.id {
        TextField("Context tag name", text: $editingName)
          .sippedTextFieldStyle()
          .onSubmit { rename(preset) }
        Button("Done") { rename(preset) }
          .font(.footnote.weight(.semibold))
      } else {
        VStack(alignment: .leading, spacing: 2) {
          Text(preset.name).font(.subheadline.weight(.medium))
          Text(usageText(for: preset))
            .font(.caption2.weight(.semibold))
            .foregroundStyle(SippedThemeColor.secondaryText)
        }
        Spacer()
        Button {
          editingID = preset.id
          editingName = preset.name
        } label: {
          Image(systemName: "pencil")
        }
        .accessibilityLabel("Rename \(preset.name)")
        Button(role: .destructive) { requestDeletion(preset) } label: {
          Image(systemName: "trash")
            .foregroundStyle(SippedThemeColor.dangerText)
        }
        .accessibilityLabel("Delete \(preset.name)")
      }
    }
    .frame(minHeight: 44)
    .padding(.horizontal, 10)
    .padding(.vertical, 6)
    .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 9))
  }

  private func addPreset(kind: ContextTagKind, name: Binding<String>) {
    do {
      try document.add(name: name.wrappedValue, kind: kind)
      try persist()
      name.wrappedValue = ""
    } catch {
      message = error.localizedDescription
    }
  }

  private func rename(_ preset: ContextTagPreset) {
    do {
      try document.rename(id: preset.id, to: editingName)
      try persist()
      editingID = nil
      editingName = ""
    } catch {
      message = error.localizedDescription
    }
  }

  private func requestDeletion(_ preset: ContextTagPreset) {
    if usageCount(for: preset) > 0 { pendingDeletion = preset }
    else { remove(preset) }
  }

  private func deletePendingPreset() {
    guard let pendingDeletion else { return }
    remove(pendingDeletion)
    self.pendingDeletion = nil
  }

  private func remove(_ preset: ContextTagPreset) {
    do {
      try document.remove(id: preset.id)
      try persist()
    } catch {
      message = error.localizedDescription
    }
  }

  private func persist() throws {
    catalogueData = try ContextTagCatalogueStore.encoded(document)
    message = nil
  }

  private func usageCount(for preset: ContextTagPreset) -> Int {
    cans.filter { can in
      let values = preset.kind == .mood ? can.displayMoodTags : can.displayOccasionTags
      return values.contains { $0.compare(preset.name, options: .caseInsensitive) == .orderedSame }
    }.count
  }

  private func usageText(for preset: ContextTagPreset) -> String {
    let count = usageCount(for: preset)
    return count == 1 ? "1 drink" : "\(count) drinks"
  }
}

// Drink-tag management retains SwiftData identity and explicit brand scope. Equal visible names
// can therefore exist in separate user-created brands without either tag being inferred from text.
struct DrinkTagsSettingsView: View {
  @Environment(\.modelContext) private var modelContext
  @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
  @Query private var tags: [Tag]
  @Query private var cans: [Can]

  @State private var selectedBrandID: BrandID?
  @State private var newEditionName = ""
  @State private var newFlavourName = ""
  @State private var newSpecialName = ""
  // Each drink-tag card owns a separate disclosure state so collapsing one type never hides or
  // resets the others.
  @State private var editionExpanded = false
  @State private var flavourExpanded = false
  @State private var specialExpanded = false
  @State private var editingTagID: PersistentIdentifier?
  @State private var editingName = ""
  @State private var pendingDeletion: Tag?
  @State private var message: String?

  // Embedded mode keeps one parent scroll view when tag management appears directly on Tags.
  let isEmbedded: Bool

  init(selectedBrandID: BrandID?, isEmbedded: Bool = false) {
    _selectedBrandID = State(initialValue: selectedBrandID)
    self.isEmbedded = isEmbedded
  }

  @ViewBuilder
  var body: some View {
    if isEmbedded {
      managementContent
    } else {
      SippedSettingsPage(
        title: "Drink Tags",
        accessibilityIdentifier: "settings.page.drink-tags"
      ) {
        // Historical deep links keep the same management state while adopting the shared page lane.
        managementContent
      }
    }
  }

  private var managementContent: some View {
    VStack(alignment: .leading, spacing: 18) {
      if brandOptions.isEmpty {
        ContentUnavailableView(
          "No brands yet",
          systemImage: "shippingbox",
          description: Text("Create a brand in Brand & Fridge before adding drink tags.")
        )
      } else {
        SippedSettingsControlSection(
          title: "Brand",
          subtitle: "Pick which brand owns its Edition and Flavour tags"
        ) {
          Menu {
            ForEach(brandOptions) { brandID in
              Button {
                // The menu updates the same local selection used by every existing tag editor and
                // reconciliation path, while its shared label remains multiline at large text.
                selectedBrandID = brandID
              } label: {
                if selectedBrandID == brandID {
                  Label(brandDisplayName(brandID), systemImage: "checkmark")
                } else {
                  Text(brandDisplayName(brandID))
                }
              }
            }
          } label: {
            SippedSettingsMenuValueLabel(
              value: selectedBrandID.map(brandDisplayName) ?? "Choose a brand"
            )
          }
          .accessibilityIdentifier("settings.tags.brand")
          .accessibilityLabel("Brand")
          .accessibilityValue(selectedBrandID.map(brandDisplayName) ?? "Choose a brand")
          .accessibilityHint("Selects the brand whose Edition and Flavour tags are shown.")
          .onAppear { reconcileSelectedBrand() }
          .onChange(of: brandOptions) { _, _ in reconcileSelectedBrand() }
        }

        drinkTagSection(kind: .edition, newName: $newEditionName, isExpanded: $editionExpanded)
        drinkTagSection(kind: .flavour, newName: $newFlavourName, isExpanded: $flavourExpanded)
        sharedTagsSeparator
        drinkTagSection(kind: .special, newName: $newSpecialName, isExpanded: $specialExpanded)
      }

      if let message {
        Text(message).font(.footnote).foregroundStyle(SippedThemeColor.dangerText)
      }
    }
    .confirmationDialog(
      "Delete \(pendingDeletion?.name ?? "this tag")?",
      isPresented: Binding(
        get: { pendingDeletion != nil },
        set: { if !$0 { pendingDeletion = nil } }
      ),
      titleVisibility: .visible
    ) {
      Button("Delete Tag", role: .destructive) { deletePendingTag() }
      Button("Cancel", role: .cancel) { pendingDeletion = nil }
    } message: {
      if let pendingDeletion {
        Text("This removes the tag from \(usageText(for: pendingDeletion)) using it.")
      }
    }
  }

  private var sharedTagsSeparator: some View {
    // A labelled rule marks the ownership boundary without changing the existing tag cards or
    // their data flow: Edition and Flavour stay brand-scoped above it, while Special stays global.
    VStack(alignment: .leading, spacing: 10) {
      Rectangle()
        .fill(SippedThemeColor.strongSurfaceStroke)
        .frame(height: 1)
        .accessibilityHidden(true)

      Label("Shared across all brands", systemImage: "globe")
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(SippedThemeColor.secondaryText)
    }
    .padding(.top, 2)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("settings.tags.shared-separator")
  }

  private func drinkTagSection(
    kind: TagKind,
    newName: Binding<String>,
    isExpanded: Binding<Bool>
  ) -> some View {
    let scopedTags = tagsForCurrentScope(kind: kind)
    return TagTypeDisclosureCard(
      title: kind.pluralDisplayName,
      subtitle: kind == .special ? "Shared across every brand" : brandName,
      systemImage: systemImage(for: kind),
      accessibilityIdentifier: "settings.tags.\(kind.rawValue).disclosure",
      isExpanded: isExpanded
    ) {
      VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 8) {
          TextField("New \(kind.displayName.lowercased()) tag", text: newName)
            .sippedTextFieldStyle()
            .sippedNameInputTraits()
            .onSubmit { addTag(kind: kind, name: newName) }
          Button("Add") { addTag(kind: kind, name: newName) }
            .sippedPrimaryAction()
            .disabled(newName.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }

        if scopedTags.isEmpty {
          Text("No \(kind.pluralDisplayName.lowercased()) yet.")
            .font(.footnote)
            .foregroundStyle(SippedThemeColor.secondaryText)
        } else {
          ForEach(scopedTags) { tag in drinkTagRow(tag) }
        }
      }
    }
  }

  private func systemImage(for kind: TagKind) -> String {
    switch kind {
    case .edition: "sparkles"
    case .flavour: "tag.fill"
    case .special: "seal.fill"
    }
  }

  private func drinkTagRow(_ tag: Tag) -> some View {
    HStack(spacing: 10) {
      if editingTagID == tag.persistentModelID {
        TextField("Tag name", text: $editingName)
          .sippedTextFieldStyle()
          .onSubmit { rename(tag) }
        Button("Done") { rename(tag) }.font(.footnote.weight(.semibold))
      } else {
        VStack(alignment: .leading, spacing: 2) {
          Text(tag.name).font(.subheadline.weight(.medium))
          Text(usageText(for: tag))
            .font(.caption2.weight(.semibold))
            .foregroundStyle(SippedThemeColor.secondaryText)
        }
        Spacer()
        Button {
          editingTagID = tag.persistentModelID
          editingName = tag.name
        } label: { Image(systemName: "pencil") }
          .accessibilityLabel("Rename \(tag.name)")
        Button(role: .destructive) { pendingDeletion = tag } label: {
          Image(systemName: "trash").foregroundStyle(SippedThemeColor.dangerText)
        }
        .accessibilityLabel("Delete \(tag.name)")
      }
    }
    .frame(minHeight: 44)
    .padding(.horizontal, 10)
    .padding(.vertical, 6)
    .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 9))
  }

  private var brandName: String {
    selectedBrandID.map(brandDisplayName) ?? "No brand selected"
  }

  private var brandOptions: [BrandID] {
    var ids = Set(brandPreferencesController.document.brands.map(\.id))
    ids.formUnion(tags.compactMap { tag in
      guard tag.kind != .special, let rawValue = tag.brandIDRaw else { return nil }
      return BrandID(rawValue: rawValue)
    })
    if let selectedBrandID { ids.insert(selectedBrandID) }
    let savedOrder = Dictionary(
      uniqueKeysWithValues: brandPreferencesController.document.orderedBrands.enumerated().map {
        ($0.element.id, $0.offset)
      }
    )
    return ids.sorted { lhs, rhs in
      let lhsOrder = savedOrder[lhs] ?? Int.max
      let rhsOrder = savedOrder[rhs] ?? Int.max
      if lhsOrder != rhsOrder { return lhsOrder < rhsOrder }
      return lhs.rawValue < rhs.rawValue
    }
  }

  private func brandDisplayName(_ brandID: BrandID) -> String {
    brandPreferencesController.document.displayName(for: brandID)
  }

  private func tagsForCurrentScope(kind: TagKind) -> [Tag] {
    let brandIDRaw = kind == .special ? nil : selectedBrandID?.rawValue
    return tags
      .filter { $0.kind == kind && $0.brandIDRaw == brandIDRaw }
      .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
  }

  private func addTag(kind: TagKind, name: Binding<String>) {
    let trimmed = name.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    guard !tagsForCurrentScope(kind: kind).contains(where: {
      $0.name.compare(trimmed, options: .caseInsensitive) == .orderedSame
    }) else {
      message = "A \(kind.displayName.lowercased()) tag with this name already exists in this scope."
      return
    }
    guard kind == .special || selectedBrandID != nil else { return }
    modelContext.insert(Tag(
      name: trimmed,
      kind: kind,
      brandIDRaw: kind == .special ? nil : selectedBrandID?.rawValue
    ))
    saveChanges()
    name.wrappedValue = ""
  }

  private func reconcileSelectedBrand() {
    guard !brandOptions.isEmpty else {
      selectedBrandID = nil
      return
    }
    if selectedBrandID.map({ brandOptions.contains($0) }) != true {
      selectedBrandID = brandOptions.first
    }
  }

  private func rename(_ tag: Tag) {
    let trimmed = editingName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    guard !tagsForCurrentScope(kind: tag.kind).contains(where: {
      $0.persistentModelID != tag.persistentModelID
        && $0.name.compare(trimmed, options: .caseInsensitive) == .orderedSame
    }) else {
      message = "A tag with this name already exists in this scope."
      return
    }
    tag.name = trimmed
    saveChanges()
    editingTagID = nil
    editingName = ""
  }

  private func deletePendingTag() {
    guard let pendingDeletion else { return }
    modelContext.delete(pendingDeletion)
    saveChanges()
    self.pendingDeletion = nil
  }

  private func saveChanges() {
    do {
      try modelContext.saveWithRollback()
      message = nil
    } catch {
      message = error.localizedDescription
    }
  }

  private func usageText(for tag: Tag) -> String {
    let count = cans.filter { can in
      switch tag.kind {
      case .edition: can.editionTags.contains { $0.persistentModelID == tag.persistentModelID }
      case .flavour: can.flavourTags.contains { $0.persistentModelID == tag.persistentModelID }
      case .special: can.specialTags.contains { $0.persistentModelID == tag.persistentModelID }
      }
    }.count
    return count == 1 ? "1 drink" : "\(count) drinks"
  }
}

struct TagsSettingsView: View {
  let selectedBrandID: BrandID?

  var body: some View {
    SippedSettingsPage(
      title: "Tags",
      accessibilityIdentifier: "settings.page.tags"
    ) {
      SippedSettingsSection(
        title: "Drink Tags",
        subtitle: "Edition, flavour and special tags"
      ) {
        DrinkTagsSettingsView(selectedBrandID: selectedBrandID, isEmbedded: true)
      }

      SippedSettingsSectionDivider()

      SippedSettingsSection(
        title: "Context Tags",
        subtitle: "Moods and occasions"
      ) {
        ContextTagsSettingsView(isEmbedded: true)
      }
    }
  }
}
