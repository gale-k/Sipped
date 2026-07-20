import SwiftData
import SwiftUI

struct BrandsAndFridgeSettingsView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.modelContext) private var modelContext
  @EnvironmentObject private var fridgeLayoutController: FridgeLayoutController
  @ObservedObject private var controller: BrandPreferencesController

  private let registry: BrandRegistry
  private let footprints: [BrandID: BrandDataFootprint]
  private let legacyThemeRawID: String?

  @State private var draft: BrandPreferencesDocument
  @State private var sourceDocument: BrandPreferencesDocument
  @State private var navigationPath: [BrandID] = []
  @State private var pendingDisableBrandID: BrandID?
  @State private var showsRestoreDefaultsConfirmation = false
  @State private var saveErrorMessage: String?
  @State private var showingRedBullOnboarding: Bool
  @State private var brandEditorTarget: BrandEditorTarget?
  @State private var pendingDeleteBrandID: BrandID?
  @State private var pendingMoveBrandID: BrandID?

  init(
    controller: BrandPreferencesController,
    footprints: [BrandID: BrandDataFootprint],
    registry: BrandRegistry = .supported,
    initiallyShowsRedBullOnboarding: Bool = false,
    legacyThemeRawID: String? = SippedProcessDefaults.current.string(
      forKey: SippedAppTheme.storageKey
    )
  ) {
    _controller = ObservedObject(wrappedValue: controller)
    self.registry = registry
    self.footprints = footprints
    self.legacyThemeRawID = legacyThemeRawID
    _draft = State(initialValue: controller.document)
    _sourceDocument = State(initialValue: controller.document)
    _showingRedBullOnboarding = State(initialValue: initiallyShowsRedBullOnboarding)
  }

  var body: some View {
    NavigationStack(path: $navigationPath) {
      Group {
        if let loadErrorMessage = controller.loadErrorMessage {
          loadFailureContent(loadErrorMessage)
        } else {
          settingsList
        }
      }
      .navigationTitle("Brands & Fridge")
      .sippedInlineNavigationTitle()
      .navigationDestination(for: BrandID.self) { brandID in
        BrandSettingsDetailView(
          preference: draft.preference(for: brandID),
          resolution: draft.resolution(for: brandID, registry: registry),
          footprint: footprint(for: brandID),
          selectedThemeRawID: themeBinding(for: brandID),
          showsCanTexture: showsCanTextureBinding(for: brandID),
          showsStories: showsStoriesBinding(for: brandID)
        )
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        #if os(iOS)
          ToolbarItem(placement: .secondaryAction) {
            EditButton()
          }
        #endif
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { saveAndDismiss() }
            .fontWeight(.semibold)
            .disabled(controller.loadErrorMessage != nil)
        }
      }
    }
    .frame(minWidth: 340, idealWidth: 560, minHeight: 520, idealHeight: 720)
    // Pulling the sheet down is equivalent to Cancel because the draft has never touched disk.
    .confirmationDialog(
      disableDialogTitle,
      isPresented: disableDialogBinding,
      titleVisibility: .visible
    ) {
      Button("Disable Brand", role: .destructive) { confirmPendingDisable() }
      Button("Cancel", role: .cancel) { pendingDisableBrandID = nil }
    } message: {
      Text(disableDialogMessage)
    }
    .confirmationDialog(
      "Restore brand defaults?",
      isPresented: $showsRestoreDefaultsConfirmation,
      titleVisibility: .visible
    ) {
      Button("Restore Defaults") {
        draft = draft.restoringKnownBrandDefaults(
          registry: registry,
          legacyThemeRawID: legacyThemeRawID
        )
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text(
        "Your saved brands will return to their original order and enabled state. Saved drink and expedition data will not be changed."
      )
    }
    .alert("Couldn’t save brand settings", isPresented: saveErrorBinding) {
      Button("OK", role: .cancel) { saveErrorMessage = nil }
    } message: {
      Text(saveErrorMessage ?? "Please try again.")
    }
    .sheet(isPresented: $showingRedBullOnboarding) {
      RedBullOnboardingView(
        preference: draft.preference(for: .redBull),
        layout: fridgeLayoutController.document,
        onComplete: completeRedBullOnboarding
      )
    }
    .sheet(item: $brandEditorTarget) { target in
      BrandEditorView(
        title: target.brandID == nil ? "Add Brand" : "Edit Brand",
        initialDraft: target.draft,
        onSave: { editorDraft in
          if let brandID = target.brandID {
            try draft.updateBrand(brandID, with: editorDraft)
          } else {
            _ = try draft.addBrand(editorDraft)
          }
        }
      )
    }
    .sheet(isPresented: moveBrandSheetBinding) {
      if let sourceBrandID = pendingMoveBrandID {
        BrandMoveDestinationView(
          sourceName: draft.displayName(for: sourceBrandID, registry: registry),
          destinations: draft.orderedBrands.filter { $0.id != sourceBrandID },
          displayName: { draft.displayName(for: $0, registry: registry) },
          onMove: { destinationID in
            try moveBrandData(from: sourceBrandID, to: destinationID)
          }
        )
      }
    }
    // The iOS 26 confirmation popover can suppress its cancel-role action. A destructive alert
    // keeps Cancel visible while retaining the separate move-data path for non-empty brands.
    .alert(
      deleteDialogTitle,
      isPresented: deleteDialogBinding
    ) {
      if let brandID = pendingDeleteBrandID {
        if footprint(for: brandID).hasPreservedData,
          draft.orderedBrands.contains(where: { $0.id != brandID })
        {
          Button("Move Data to Another Brand") {
            pendingMoveBrandID = brandID
            pendingDeleteBrandID = nil
          }
        }
        Button(
          footprint(for: brandID).hasPreservedData
            ? "Delete Brand and Associated Data" : "Delete Brand",
          role: .destructive
        ) {
          deleteBrand(brandID, deletesAssociatedData: footprint(for: brandID).hasPreservedData)
        }
      }
      Button("Cancel", role: .cancel) { pendingDeleteBrandID = nil }
    } message: {
      Text(deleteDialogMessage)
    }
  }

  private var settingsList: some View {
    List {
      Section {
        Text(
          "Choose which energy drink brands you track and which ones appear in your fridge. Hiding or disabling a brand will not delete its collection data."
        )
        .font(.subheadline)
        .foregroundStyle(SippedThemeColor.secondaryText)
      }

      Section {
        Button {
          brandEditorTarget = BrandEditorTarget(brandID: nil, draft: UserBrandDraft())
        } label: {
          Label("Add Brand", systemImage: "plus.circle.fill")
        }
        .accessibilityLabel("Add Brand")
      } footer: {
        Text("Create as many local brands as you need. Only the name is required.")
      }

      Section("Your brands") {
        if draft.orderedBrands.isEmpty {
          ContentUnavailableView(
            "No brands yet",
            systemImage: "shippingbox",
            description: Text("Create your first brand to start building a fridge.")
          )
        }
        ForEach(draft.orderedBrands) { preference in
          brandRow(preference)
        }
        .onMove(perform: moveBrands)
      }

      Section {
        Picker("When Sipped opens", selection: startupModeBinding) {
          ForEach(AppStartupMode.allCases) { mode in
            Text(mode.title).tag(mode)
          }
        }
      } header: {
        Text("Startup")
      } footer: {
        Text(draft.startupMode.explanation)
      }

      Section {
        Button {
          draft = draft.restoringDefaultOrder(registry: registry)
        } label: {
          Label("Restore Default Order", systemImage: "arrow.up.arrow.down")
        }

        Button {
          showsRestoreDefaultsConfirmation = true
        } label: {
          Label("Restore All Brand Defaults", systemImage: "arrow.counterclockwise")
        }
      } header: {
        Text("Order & defaults")
      } footer: {
        Text(
          "Order is saved independently from visibility, so hiding a brand does not lose its position. Fridge shelf placement is customised separately."
        )
      }
    }
    .scrollContentBackground(.hidden)
    .sippedScreenBackground()
  }

  @ViewBuilder
  private func brandRow(_ preference: BrandPreference) -> some View {
    let brandID = preference.id
    // Resolve through the draft first so locally created brands are presented as supported even
    // though they intentionally have no entry in the legacy compiled catalogue registry.
    let resolution = draft.resolution(for: brandID, registry: registry)
    let definition = preference.userManagedDefinition(registry: registry)
      ?? registry.definition(for: brandID)
    let footprint = footprint(for: brandID)
    // Every persisted entry is a user-managed brand. Registry presence is legacy metadata only
    // and never gates whether a person may enable a newly created brand.
    let canChangeEnablement = true

    VStack(alignment: .leading, spacing: 12) {
      NavigationLink(value: brandID) {
        HStack(spacing: 12) {
          BrandPreferenceMonogramView(preference: preference, registry: registry)
          VStack(alignment: .leading, spacing: 3) {
            Text(preference.resolvedDisplayName(registry: registry))
              .font(.headline)
              .foregroundStyle(SippedThemeColor.primaryText)
            Text(brandStatusText(preference: preference, resolution: resolution))
              .font(.caption)
              .foregroundStyle(SippedThemeColor.secondaryText)
          }
          Spacer()
          if footprint.hasPreservedData {
            Label("Saved data", systemImage: "externaldrive.fill")
              .labelStyle(.iconOnly)
              .foregroundStyle(SippedThemeColor.accentText)
              .accessibilityLabel("Saved user data exists")
          }
        }
      }
      .buttonStyle(.plain)

      Toggle("Track this brand", isOn: enabledBinding(for: brandID))
        .disabled(!canChangeEnablement)
        .accessibilityIdentifier("brand-settings.track.\(brandID.rawValue)")
        .accessibilityHint(enablementHint(for: preference, definition: definition))

      Toggle("Show in fridge", isOn: visibilityBinding(for: brandID))
        .disabled(!preference.isEnabled)
        .accessibilityIdentifier("brand-settings.visible.\(brandID.rawValue)")
        .accessibilityHint("Hiding a brand from the fridge does not disable it.")

      HStack(spacing: 10) {
        Text("Position \(preference.logicalOrder + 1)")
          .font(.caption.weight(.semibold))
          .foregroundStyle(SippedThemeColor.secondaryText)
        Spacer()
        Button {
          draft.move(brandID, by: -1)
        } label: {
          Label("Move up", systemImage: "arrow.up")
            .labelStyle(.iconOnly)
        }
        .disabled(preference.logicalOrder == 0)
        .accessibilityLabel("Move \(resolution.settingsDisplayName) up")

        Button {
          draft.move(brandID, by: 1)
        } label: {
          Label("Move down", systemImage: "arrow.down")
            .labelStyle(.iconOnly)
        }
        .disabled(preference.logicalOrder == draft.orderedBrands.count - 1)
        .accessibilityLabel("Move \(resolution.settingsDisplayName) down")
      }

      // Explicit bordered styles give each control its own hit-testing boundary inside a List row.
      // Without a primitive button style, SwiftUI can treat sibling automatic buttons as one row
      // action on iPhone and invoke Delete when Edit was the intended target.
      HStack(spacing: 12) {
        Button {
          brandEditorTarget = BrandEditorTarget(
            brandID: brandID,
            draft: UserBrandDraft(preference: preference, registry: registry)
          )
        } label: {
          Label("Edit Brand", systemImage: "pencil")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .accessibilityLabel("Edit \(preference.resolvedDisplayName(registry: registry))")

        Button(role: .destructive) {
          pendingDeleteBrandID = brandID
        } label: {
          Label("Delete Brand", systemImage: "trash")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(.red)
        .accessibilityLabel("Delete \(preference.resolvedDisplayName(registry: registry))")
      }
    }
    .padding(.vertical, 6)
    .accessibilityElement(children: .contain)
    .accessibilityAction(named: "Move up") { draft.move(brandID, by: -1) }
    .accessibilityAction(named: "Move down") { draft.move(brandID, by: 1) }
  }

  private func loadFailureContent(_ message: String) -> some View {
    ContentUnavailableView {
      Label("Brand settings unavailable", systemImage: "exclamationmark.triangle.fill")
    } description: {
      Text("\(message) The existing file has not been overwritten.")
    } actions: {
      Button("Try Again") {
        controller.reload()
        if controller.loadErrorMessage == nil {
          draft = controller.document
          sourceDocument = controller.document
        }
      }
    }
    .sippedScreenBackground()
  }

  private func enabledBinding(for brandID: BrandID) -> Binding<Bool> {
    Binding(
      get: { draft.preference(for: brandID)?.isEnabled ?? false },
      set: { requested in
        guard requested == false else {
          draft.setEnabled(true, for: brandID)
          return
        }
        if footprint(for: brandID).hasPreservedData {
          // Do not flip the draft before confirmation; cancelling must leave the row unchanged.
          pendingDisableBrandID = brandID
        } else {
          draft.setEnabled(false, for: brandID)
        }
      }
    )
  }

  private func visibilityBinding(for brandID: BrandID) -> Binding<Bool> {
    Binding(
      get: { draft.preference(for: brandID)?.isVisibleInFridge ?? false },
      set: { draft.setVisibleInFridge($0, for: brandID) }
    )
  }

  private func themeBinding(for brandID: BrandID) -> Binding<String?> {
    Binding(
      get: { draft.preference(for: brandID)?.selectedThemeRawID },
      set: { draft.setSelectedThemeRawID($0, for: brandID) }
    )
  }

  private func showsCanTextureBinding(for brandID: BrandID) -> Binding<Bool> {
    Binding(
      get: { draft.displaySettings(for: brandID).showsCanTexture },
      set: { draft.setShowsCanTexture($0, for: brandID) }
    )
  }

  private func showsStoriesBinding(for brandID: BrandID) -> Binding<Bool> {
    Binding(
      get: { draft.displaySettings(for: brandID).showsStories },
      set: { draft.setShowsStories($0, for: brandID) }
    )
  }

  private var startupModeBinding: Binding<AppStartupMode> {
    Binding(
      get: { draft.startupMode },
      set: { draft.setStartupMode($0) }
    )
  }

  private func moveBrands(from source: IndexSet, to destination: Int) {
    var orderedIDs = draft.orderedBrands.map(\.id)
    orderedIDs.move(fromOffsets: source, toOffset: destination)
    draft.setLogicalOrder(orderedIDs)
  }

  private func footprint(for brandID: BrandID) -> BrandDataFootprint {
    footprints[brandID] ?? BrandDataFootprint(brandID: brandID)
  }

  private func confirmPendingDisable() {
    guard let brandID = pendingDisableBrandID else { return }
    draft.setEnabled(false, for: brandID)
    pendingDisableBrandID = nil
  }

  private func saveAndDismiss() {
    do {
      try controller.commit(draft, expectedSource: sourceDocument)
      dismiss()
    } catch {
      saveErrorMessage = error.localizedDescription
    }
  }

  private func completeRedBullOnboarding(
    onboardingDraft: RedBullOnboardingDraft,
    selectedThemeRawID: String?,
    expeditionAnalysis: ExpeditionImportAnalysis?
  ) throws -> RedBullOnboardingCompletion {
    let result = try RedBullOnboardingCoordinator.complete(
      draft: onboardingDraft,
      selectedThemeRawID: selectedThemeRawID,
      expeditionAnalysis: expeditionAnalysis,
      basePreferences: draft,
      expectedPreferences: sourceDocument,
      preferencesController: controller,
      layoutController: fridgeLayoutController,
      modelContext: modelContext,
      registry: registry
    )
    // Onboarding Done is a complete save boundary. Refresh both parent snapshots so a later Done
    // cannot issue a stale write and Cancel cannot accidentally reapply its pre-onboarding copy.
    sourceDocument = controller.document
    draft = controller.document
    return result
  }

  private var disableDialogBinding: Binding<Bool> {
    Binding(
      get: { pendingDisableBrandID != nil },
      set: { if !$0 { pendingDisableBrandID = nil } }
    )
  }

  private var saveErrorBinding: Binding<Bool> {
    Binding(
      get: { saveErrorMessage != nil },
      set: { if !$0 { saveErrorMessage = nil } }
    )
  }

  private var deleteDialogBinding: Binding<Bool> {
    Binding(
      get: { pendingDeleteBrandID != nil },
      set: { if !$0 { pendingDeleteBrandID = nil } }
    )
  }

  private var moveBrandSheetBinding: Binding<Bool> {
    Binding(
      get: { pendingMoveBrandID != nil },
      set: { if !$0 { pendingMoveBrandID = nil } }
    )
  }

  private var deleteDialogTitle: String {
    guard let brandID = pendingDeleteBrandID else { return "Delete brand?" }
    return "Delete \(draft.displayName(for: brandID, registry: registry))?"
  }

  private var deleteDialogMessage: String {
    guard let brandID = pendingDeleteBrandID else { return "This cannot be undone." }
    let footprint = footprint(for: brandID)
    if footprint.hasPreservedData {
      return "This brand contains \(footprint.retainedDataDescription). Move everything to another brand, delete the brand and its associated data, or cancel."
    }
    return "This brand has no associated drink data. Deleting it cannot be undone."
  }

  private func deleteBrand(_ brandID: BrandID, deletesAssociatedData: Bool) {
    do {
      if deletesAssociatedData { try deleteAssociatedData(for: brandID) }
      var updated = draft
      updated.removeBrand(brandID)
      try controller.commit(updated, expectedSource: sourceDocument)
      sourceDocument = controller.document
      draft = controller.document
      pendingDeleteBrandID = nil
    } catch {
      saveErrorMessage = error.localizedDescription
    }
  }

  private func deleteAssociatedData(for brandID: BrandID) throws {
    for can in try modelContext.fetch(FetchDescriptor<Can>()) where can.resolvedBrandID == brandID {
      modelContext.delete(can)
    }
    for tag in try modelContext.fetch(FetchDescriptor<Tag>()) where tag.resolvedBrandID == brandID {
      modelContext.delete(tag)
    }
    for pack in try modelContext.fetch(FetchDescriptor<ExpeditionPack>())
      where pack.resolvedBrandID == brandID
    {
      modelContext.delete(pack)
    }
    for association in try modelContext.fetch(FetchDescriptor<GlobalDrinkAssociation>())
      where association.resolvedBrandID == brandID
    {
      modelContext.delete(association)
    }
    try modelContext.save()
  }

  private func moveBrandData(from sourceID: BrandID, to destinationID: BrandID) throws {
    for can in try modelContext.fetch(FetchDescriptor<Can>()) where can.resolvedBrandID == sourceID {
      can.brandIDRaw = destinationID.rawValue
    }
    for tag in try modelContext.fetch(FetchDescriptor<Tag>()) where tag.resolvedBrandID == sourceID {
      tag.brandIDRaw = destinationID.rawValue
    }
    for pack in try modelContext.fetch(FetchDescriptor<ExpeditionPack>())
      where pack.resolvedBrandID == sourceID
    {
      pack.brandIDRaw = destinationID.rawValue
      for item in pack.items { item.brandIDRaw = destinationID.rawValue }
    }
    for association in try modelContext.fetch(FetchDescriptor<GlobalDrinkAssociation>())
      where association.resolvedBrandID == sourceID
    {
      association.brandIDRaw = destinationID.rawValue
    }
    try modelContext.save()

    var updated = draft
    updated.removeBrand(sourceID)
    try controller.commit(updated, expectedSource: sourceDocument)
    sourceDocument = controller.document
    draft = controller.document
    pendingMoveBrandID = nil
  }

  private var disableDialogTitle: String {
    guard let brandID = pendingDisableBrandID else { return "Disable brand?" }
    return "Disable \(draft.displayName(for: brandID, registry: registry))?"
  }

  private var disableDialogMessage: String {
    guard let brandID = pendingDisableBrandID else { return "Nothing will be deleted." }
    return
      "Nothing will be deleted. \(footprint(for: brandID).retainedDataDescription) will remain on this device and will be available if you enable the brand again."
  }

  private func brandStatusText(
    preference: BrandPreference,
    resolution: BrandResolution
  ) -> String {
    guard resolution.isKnown else { return "Unavailable · saved position retained" }
    if !preference.isEnabled { return "Disabled · hidden from fridge" }
    return preference.isVisibleInFridge
      ? "Enabled · visible in fridge" : "Enabled · hidden from fridge"
  }

  private func enablementHint(
    for preference: BrandPreference,
    definition: BrandDefinition?
  ) -> String {
    // Only a legacy record without saved identity can be unsupported. Every brand created in the
    // editor has its own portable definition and therefore bypasses catalogue-readiness gates.
    if definition == nil, !preference.hasUserManagedIdentity {
      return "This legacy brand is not supported by the installed version."
    }
    if definition?.readiness.isReadyForSelection == false, !preference.isEnabled {
      return "Complete catalogue setup before enabling this brand."
    }
    if definition?.readiness == .onboardingAvailable, !preference.isEnabled {
      return "Opens a guided setup before enabling this brand."
    }
    return "Disabling preserves all saved collection and expedition data."
  }
}

private struct BrandEditorTarget: Identifiable {
  let brandID: BrandID?
  let draft: UserBrandDraft

  var id: String { brandID?.rawValue ?? "new-brand" }
}

private struct BrandEditorView: View {
  @Environment(\.dismiss) private var dismiss
  let title: String
  let onSave: (UserBrandDraft) throws -> Void

  @State private var draft: UserBrandDraft
  @State private var errorMessage: String?

  init(
    title: String,
    initialDraft: UserBrandDraft,
    onSave: @escaping (UserBrandDraft) throws -> Void
  ) {
    self.title = title
    self.onSave = onSave
    _draft = State(initialValue: initialDraft)
  }

  var body: some View {
    NavigationStack {
      Form {
        Section("Identity") {
          TextField("Brand name", text: $draft.name)
            .sippedNameInputTraits()
            .accessibilityLabel("Brand name")
          TextField("Emoji (optional)", text: optionalBinding(\.customEmoji))
            .accessibilityLabel("Brand emoji")
          TextField("SF Symbol name (optional)", text: optionalBinding(\.symbolName))
            .sippedNumericInputTraits()
            .accessibilityLabel("Brand symbol")
          TextField("Colour hex, for example #7A5CFA", text: optionalBinding(\.colourHex))
            .sippedNumericInputTraits()
            .accessibilityLabel("Brand display colour")
        }

        Section("Details") {
          TextField("Description (optional)", text: optionalBinding(\.brandDescription), axis: .vertical)
            .lineLimit(3...8)
          Picker("Default fridge appearance", selection: optionalBinding(\.defaultShelfStyleRaw)) {
            Text("Automatic").tag("")
            Text("Standard can").tag("standard-can")
            Text("Slim can").tag("slim-can")
          }
          Toggle("Brand is enabled", isOn: $draft.isEnabled)
        }
      }
      .navigationTitle(title)
      .sippedInlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") { save() }
            .fontWeight(.semibold)
        }
      }
      .alert("Couldn’t Save Brand", isPresented: errorBinding) {
        Button("OK", role: .cancel) { errorMessage = nil }
      } message: {
        Text(errorMessage ?? "Please check the brand details.")
      }
      .sippedNavBarStyle()
    }
    .frame(minWidth: 340, idealWidth: 480, minHeight: 480, idealHeight: 620)
    .sippedScreenBackground()
    .sippedThemeTint()
  }

  private func optionalBinding(_ keyPath: WritableKeyPath<UserBrandDraft, String?>) -> Binding<String> {
    Binding(
      get: { draft[keyPath: keyPath] ?? "" },
      set: { draft[keyPath: keyPath] = $0.isEmpty ? nil : $0 }
    )
  }

  private var errorBinding: Binding<Bool> {
    Binding(
      get: { errorMessage != nil },
      set: { if !$0 { errorMessage = nil } }
    )
  }

  private func save() {
    do {
      try onSave(draft)
      dismiss()
    } catch {
      errorMessage = error.localizedDescription
    }
  }
}

private struct BrandMoveDestinationView: View {
  @Environment(\.dismiss) private var dismiss
  let sourceName: String
  let destinations: [BrandPreference]
  let displayName: (BrandID) -> String
  let onMove: (BrandID) throws -> Void

  @State private var errorMessage: String?

  var body: some View {
    NavigationStack {
      List(destinations) { destination in
        Button {
          do {
            try onMove(destination.id)
            dismiss()
          } catch {
            errorMessage = error.localizedDescription
          }
        } label: {
          Label(displayName(destination.id), systemImage: "arrow.right.circle.fill")
            .frame(minHeight: 44)
        }
      }
      .navigationTitle("Move \(sourceName)")
      .sippedInlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
      }
      .alert("Couldn’t Move Brand Data", isPresented: errorBinding) {
        Button("OK", role: .cancel) { errorMessage = nil }
      } message: {
        Text(errorMessage ?? "Please try again.")
      }
      .sippedNavBarStyle()
    }
    .frame(minWidth: 340, idealWidth: 460, minHeight: 400, idealHeight: 560)
    .sippedScreenBackground()
    .sippedThemeTint()
  }

  private var errorBinding: Binding<Bool> {
    Binding(
      get: { errorMessage != nil },
      set: { if !$0 { errorMessage = nil } }
    )
  }
}

private struct BrandPreferenceMonogramView: View {
  let preference: BrandPreference
  let registry: BrandRegistry
  var size: CGFloat = 42

  var body: some View {
    let visual = preference.resolvedFallbackVisual(registry: registry)
    Group {
      if let symbol = preference.symbolName, !symbol.isEmpty {
        Image(systemName: symbol)
      } else {
        Text(visual.monogram)
      }
    }
    .font(.system(size: size * 0.42, weight: .black, design: .rounded))
    .foregroundStyle(.white)
    .frame(width: size, height: size)
    .background(
      Color(sippedHex: visual.accentHex) ?? Color.gray,
      in: RoundedRectangle(cornerRadius: size * 0.28)
    )
    .accessibilityHidden(true)
  }
}

private extension UserBrandDraft {
  init(preference: BrandPreference, registry: BrandRegistry) {
    self.init(
      name: preference.resolvedDisplayName(registry: registry),
      colourHex: preference.colourHex,
      symbolName: preference.symbolName,
      customEmoji: preference.customEmoji,
      brandDescription: preference.brandDescription,
      isEnabled: preference.isEnabled,
      defaultShelfStyleRaw: preference.defaultShelfStyleRaw
    )
  }
}

private struct BrandSettingsDetailView: View {
  let preference: BrandPreference?
  let resolution: BrandResolution
  let footprint: BrandDataFootprint
  @Binding var selectedThemeRawID: String?
  @Binding var showsCanTexture: Bool
  @Binding var showsStories: Bool

  var body: some View {
    List {
      Section {
        HStack(spacing: 14) {
          BrandMonogramView(resolution: resolution, size: 52)
          VStack(alignment: .leading, spacing: 4) {
            Text(resolution.settingsDisplayName)
              .font(.title2.weight(.bold))
            Text(footprint.retainedDataDescription)
              .font(.subheadline)
              .foregroundStyle(SippedThemeColor.secondaryText)
          }
        }
      }

      if case .known(let definition) = resolution {
        Section("Current settings") {
          LabeledContent("Tracking", value: preference?.isEnabled == true ? "Enabled" : "Disabled")
          LabeledContent(
            "Fridge",
            value: preference?.isVisibleInFridge == true ? "Visible" : "Hidden"
          )
          Picker("Preferred theme", selection: $selectedThemeRawID) {
            Text("Use global app theme").tag(String?.none)
            ForEach(availableThemes(for: definition)) { theme in
              Text(theme.title).tag(Optional(theme.rawValue))
            }
            if let selectedThemeRawID,
              !definition.themeRecommendations.availableThemeRawIDs.contains(selectedThemeRawID)
            {
              // A future theme stays selectable so merely opening this older screen cannot erase it.
              Text("Unavailable for this brand (\(selectedThemeRawID))")
                .tag(Optional(selectedThemeRawID))
            }
          }
          Text(
            "In Per Brand mode, this theme is applied while browsing this brand. Use global app theme inherits the global choice."
          )
          .font(.footnote)
          .foregroundStyle(SippedThemeColor.secondaryText)
        }

        Section("Drink display") {
          Toggle("Show can texture", isOn: $showsCanTexture)
            .accessibilityHint("Applies the can texture treatment to every drink in this brand.")
          Toggle("Show drink stories", isOn: $showsStories)
            .accessibilityHint("Shows or hides stories for every drink in this brand.")
          Text("These choices apply to the whole brand and can be different for each brand.")
            .font(.footnote)
            .foregroundStyle(SippedThemeColor.secondaryText)
        }

        Section("Catalogue") {
          LabeledContent("Status", value: definition.catalogueAvailability.settingsTitle)
          if definition.catalogueAvailability == .userManaged {
            Text(
              "This brand uses your own collection records; it does not require a separate catalogue pack."
            )
          } else if definition.catalogueAvailability == .unavailable {
            Text(
              "Catalogue setup is not available in this build yet. Your saved preference and position are already preserved."
            )
          }
        }

        Section("Available features") {
          ForEach(
            definition.capabilities.sorted(by: { $0.settingsTitle < $1.settingsTitle }), id: \.self
          ) { capability in
            Label(capability.settingsTitle, systemImage: capability.settingsSystemImage)
          }
        }
      } else {
        Section("Unavailable brand") {
          Text(
            "Sipped has preserved this brand's internal identity and saved position. Unsupported controls are hidden, and associated data remains untouched."
          )
        }
      }
    }
    .navigationTitle(resolution.settingsDisplayName)
    .sippedInlineNavigationTitle()
    .scrollContentBackground(.hidden)
    .sippedScreenBackground()
  }

  private func availableThemes(for definition: BrandDefinition) -> [SippedAppTheme] {
    let allowedIDs = Set(definition.themeRecommendations.availableThemeRawIDs)
    return SippedAppTheme.selectableCases.filter { allowedIDs.contains($0.rawValue) }
  }

}

private struct BrandMonogramView: View {
  let resolution: BrandResolution
  var size: CGFloat = 42

  var body: some View {
    Text(resolution.settingsFallbackVisual.monogram)
      .font(.system(size: size * 0.42, weight: .black, design: .rounded))
      .foregroundStyle(.white)
      .frame(width: size, height: size)
      .background(resolution.settingsAccent, in: RoundedRectangle(cornerRadius: size * 0.28))
      .accessibilityHidden(true)
  }
}

extension BrandResolution {
  fileprivate var settingsDisplayName: String {
    switch self {
    case .known(let definition): definition.displayName
    case .unknown(let unknown): unknown.displayName
    }
  }

  fileprivate var settingsFallbackVisual: BrandFallbackVisual {
    switch self {
    case .known(let definition): definition.fallbackVisual
    case .unknown(let unknown): unknown.fallbackVisual
    }
  }

  fileprivate var settingsAccent: Color {
    Color(sippedHex: settingsFallbackVisual.accentHex) ?? Color.gray
  }
}

extension BrandCatalogueAvailability {
  fileprivate var settingsTitle: String {
    switch self {
    case .userManaged: "User managed"
    case .bundled: "Bundled"
    case .importable: "Importable"
    case .unavailable: "Not available yet"
    }
  }
}

extension BrandCapability {
  fileprivate var settingsTitle: String {
    switch self {
    case .bundledCatalogue: "Bundled catalogue"
    case .importedCatalogue: "Imported catalogues"
    case .expeditions: "Expeditions"
    case .regionalAvailability: "Regional availability"
    case .stories: "Drink stories"
    case .achievements: "Achievements"
    case .barcodeLookup: "Barcode lookup"
    case .missingDataTools: "Missing-data tools"
    case .brandSpecificThemes: "Brand themes"
    case .officialArtwork: "Official artwork"
    case .customDrinks: "Custom drinks"
    }
  }

  fileprivate var settingsSystemImage: String {
    switch self {
    case .bundledCatalogue, .importedCatalogue: "books.vertical.fill"
    case .expeditions, .regionalAvailability: "map.fill"
    case .stories: "text.book.closed.fill"
    case .achievements: "trophy.fill"
    case .barcodeLookup: "barcode.viewfinder"
    case .missingDataTools: "checklist"
    case .brandSpecificThemes: "paintpalette.fill"
    case .officialArtwork: "photo.fill"
    case .customDrinks: "plus.circle.fill"
    }
  }
}

extension Color {
  // Registry accents are validated six-digit RGB strings. Sharing this small parser keeps every
  // brand surface visually consistent without duplicating colour conversion rules.
  init?(sippedHex: String) {
    let value = sippedHex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
    guard value.count == 6, let number = Int(value, radix: 16) else { return nil }
    self.init(
      red: Double((number >> 16) & 0xFF) / 255,
      green: Double((number >> 8) & 0xFF) / 255,
      blue: Double(number & 0xFF) / 255
    )
  }
}
