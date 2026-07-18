import SwiftData
import SwiftUI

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
  @State private var editingID: UUID?
  @State private var editingName = ""
  @State private var pendingDeletion: ContextTagPreset?
  @State private var message: String?

  var body: some View {
    ScrollView {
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

        contextSection(kind: .mood, newName: $newMoodName)
        contextSection(kind: .occasion, newName: $newOccasionName)

        if let message {
          Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.footnote)
            .foregroundStyle(SippedThemeColor.danger)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .padding(24)
      .frame(maxWidth: 680)
      .frame(maxWidth: .infinity)
    }
    .sippedScrollableBottomInset()
    .sippedScreenBackground()
    .navigationTitle("Context Tags")
    .sippedInlineNavigationTitle()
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

  private func contextSection(kind: ContextTagKind, newName: Binding<String>) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Label(kind.pluralDisplayName, systemImage: kind == .mood ? "face.smiling" : "calendar.badge.clock")
        .font(.headline)
        .foregroundStyle(SippedThemeColor.accent)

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
    .padding(18)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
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
            .foregroundStyle(SippedThemeColor.danger)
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

// Drink-tag management retains SwiftData identity and explicit brand scope. The same visible name
// can therefore exist for Monster and Red Bull without either tag being inferred from text alone.
struct DrinkTagsSettingsView: View {
  @Environment(\.modelContext) private var modelContext
  @Query private var tags: [Tag]
  @Query private var cans: [Can]

  @State private var selectedBrandID: BrandID
  @State private var newEditionName = ""
  @State private var newFlavourName = ""
  @State private var newSpecialName = ""
  @State private var editingTagID: PersistentIdentifier?
  @State private var editingName = ""
  @State private var pendingDeletion: Tag?
  @State private var message: String?

  init(selectedBrandID: BrandID?) {
    _selectedBrandID = State(initialValue: selectedBrandID ?? .monsterEnergy)
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        Picker("Brand", selection: $selectedBrandID) {
          ForEach(brandOptions) { brandID in
            Text(brandDisplayName(brandID)).tag(brandID)
          }
        }
        .pickerStyle(.menu)

        drinkTagSection(kind: .edition, newName: $newEditionName)
        drinkTagSection(kind: .flavour, newName: $newFlavourName)
        drinkTagSection(kind: .special, newName: $newSpecialName)

        if let message {
          Text(message).font(.footnote).foregroundStyle(SippedThemeColor.danger)
        }
      }
      .padding(24)
      .frame(maxWidth: 680)
      .frame(maxWidth: .infinity)
    }
    .sippedScrollableBottomInset()
    .sippedScreenBackground()
    .navigationTitle("Drink Tags")
    .sippedInlineNavigationTitle()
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

  private func drinkTagSection(kind: TagKind, newName: Binding<String>) -> some View {
    let scopedTags = tagsForCurrentScope(kind: kind)
    return VStack(alignment: .leading, spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(kind.pluralDisplayName).font(.headline)
        Text(kind == .special ? "Shared across every brand" : brandName)
          .font(.caption)
          .foregroundStyle(SippedThemeColor.secondaryText)
      }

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
    .padding(18)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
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
          Image(systemName: "trash").foregroundStyle(SippedThemeColor.danger)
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
    brandDisplayName(selectedBrandID)
  }

  private var brandOptions: [BrandID] {
    var ids = Set(BrandRegistry.supported.selectableBrands.map(\.id))
    ids.formUnion(tags.compactMap { tag in
      guard tag.kind != .special, let rawValue = tag.brandIDRaw else { return nil }
      return BrandID(rawValue: rawValue)
    })
    ids.insert(selectedBrandID)
    return ids.sorted { lhs, rhs in
      let lhsOrder = BrandRegistry.supported.definition(for: lhs)?.defaultOrder ?? Int.max
      let rhsOrder = BrandRegistry.supported.definition(for: rhs)?.defaultOrder ?? Int.max
      if lhsOrder != rhsOrder { return lhsOrder < rhsOrder }
      return lhs.rawValue < rhs.rawValue
    }
  }

  private func brandDisplayName(_ brandID: BrandID) -> String {
    BrandRegistry.supported.definition(for: brandID)?.displayName ?? brandID.rawValue
  }

  private func tagsForCurrentScope(kind: TagKind) -> [Tag] {
    let brandIDRaw = kind == .special ? nil : selectedBrandID.rawValue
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
    modelContext.insert(Tag(
      name: trimmed,
      kind: kind,
      brandIDRaw: kind == .special ? nil : selectedBrandID.rawValue
    ))
    saveChanges()
    name.wrappedValue = ""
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
  let openDrinkTags: () -> Void
  let openContextTags: () -> Void

  var body: some View {
    ScrollView {
      VStack(spacing: 14) {
        destinationButton(
          title: "Drink Tags",
          subtitle: "Edition, flavour and special tags",
          systemImage: "tag.fill",
          action: openDrinkTags
        )
        destinationButton(
          title: "Context Tags",
          subtitle: "Moods and occasions",
          systemImage: "face.smiling",
          action: openContextTags
        )
      }
      .padding(24)
      .frame(maxWidth: 680)
      .frame(maxWidth: .infinity)
    }
    .sippedScreenBackground()
    .navigationTitle("Tags")
    .sippedInlineNavigationTitle()
  }

  private func destinationButton(
    title: String,
    subtitle: String,
    systemImage: String,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 14) {
        Image(systemName: systemImage)
          .font(.title3.weight(.bold))
          .foregroundStyle(SippedThemeColor.accent)
          .frame(width: 42, height: 42)
          .background(SippedThemeColor.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
        VStack(alignment: .leading, spacing: 3) {
          Text(title).font(.headline).foregroundStyle(SippedThemeColor.primaryText)
          Text(subtitle).font(.subheadline).foregroundStyle(SippedThemeColor.secondaryText)
        }
        Spacer()
        Image(systemName: "chevron.right").foregroundStyle(SippedThemeColor.secondaryText)
      }
      .padding(16)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
    }
    .buttonStyle(.plain)
  }
}

// Defaults are grouped by scope while the controls themselves remain owned by SettingsView. This
// preserves the existing AppStorage and SwiftData bindings instead of introducing a second source
// of truth during the navigation reorganisation.
struct DefaultsSettingsView: View {
  let openOverallDefaults: () -> Void
  let openEditionDefaults: () -> Void

  var body: some View {
    ScrollView {
      VStack(spacing: 14) {
        defaultsButton(
          title: "Overall Defaults",
          subtitle: "Starter price and can size",
          systemImage: "slider.horizontal.3",
          action: openOverallDefaults
        )
        defaultsButton(
          title: "Edition Defaults",
          subtitle: "Nutrition and completion totals",
          systemImage: "bolt.fill",
          action: openEditionDefaults
        )
      }
      .padding(24)
      .frame(maxWidth: 680)
      .frame(maxWidth: .infinity)
    }
    .sippedScreenBackground()
    .navigationTitle("Defaults")
    .sippedInlineNavigationTitle()
  }

  private func defaultsButton(
    title: String,
    subtitle: String,
    systemImage: String,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 14) {
        Image(systemName: systemImage)
          .font(.title3.weight(.bold))
          .foregroundStyle(SippedThemeColor.accent)
          .frame(width: 42, height: 42)
          .background(SippedThemeColor.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
        VStack(alignment: .leading, spacing: 3) {
          Text(title).font(.headline).foregroundStyle(SippedThemeColor.primaryText)
          Text(subtitle).font(.subheadline).foregroundStyle(SippedThemeColor.secondaryText)
        }
        Spacer()
        Image(systemName: "chevron.right").foregroundStyle(SippedThemeColor.secondaryText)
      }
      .padding(16)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
    }
    .buttonStyle(.plain)
  }
}
