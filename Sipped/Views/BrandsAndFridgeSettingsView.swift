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
          resolution: registry.resolve(brandID),
          footprint: footprint(for: brandID),
          selectedThemeRawID: themeBinding(for: brandID)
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
      Button("Disable Brand") { confirmPendingDisable() }
      Button("Keep Enabled", role: .cancel) { pendingDisableBrandID = nil }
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
        "Monster Energy will be enabled and visible. Other supported brands will be disabled and hidden. Saved drink and expedition data will not be changed."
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

      Section("Supported brands") {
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
    let resolution = registry.resolve(brandID)
    let definition = registry.definition(for: brandID)
    let footprint = footprint(for: brandID)
    let canChangeEnablement =
      definition.map {
        $0.readiness.isReadyForSelection || preference.isEnabled
      } ?? false

    VStack(alignment: .leading, spacing: 12) {
      NavigationLink(value: brandID) {
        HStack(spacing: 12) {
          BrandMonogramView(resolution: resolution)
          VStack(alignment: .leading, spacing: 3) {
            Text(resolution.settingsDisplayName)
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
              .foregroundStyle(SippedThemeColor.accent)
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
        .disabled(!preference.isEnabled || definition == nil)
        .accessibilityIdentifier("brand-settings.visible.\(brandID.rawValue)")
        .accessibilityHint("Hiding a brand from the fridge does not disable it.")

      if let definition, !definition.readiness.isReadyForSelection, !preference.isEnabled {
        Label("Available after catalogue setup", systemImage: "shippingbox")
          .font(.footnote)
          .foregroundStyle(SippedThemeColor.secondaryText)
      } else if definition == nil {
        Label("Unavailable in this version of Sipped", systemImage: "questionmark.circle")
          .font(.footnote)
          .foregroundStyle(SippedThemeColor.secondaryText)
      }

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
          if brandID == .redBull,
            draft.preference(for: brandID)?.isEnabled != true,
            registry.definition(for: brandID)?.readiness == .onboardingAvailable
          {
            // Red Bull publishes only through the validated staged flow; the toggle itself never
            // creates a partially enabled preference or catalogue placeholder.
            showingRedBullOnboarding = true
            return
          }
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

  private var disableDialogTitle: String {
    guard let brandID = pendingDisableBrandID else { return "Disable brand?" }
    return "Disable \(registry.resolve(brandID).settingsDisplayName)?"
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
    if definition == nil { return "This brand is not supported by the installed version." }
    if definition?.readiness.isReadyForSelection == false, !preference.isEnabled {
      return "Complete catalogue setup before enabling this brand."
    }
    if definition?.readiness == .onboardingAvailable, !preference.isEnabled {
      return "Opens a guided setup before enabling this brand."
    }
    return "Disabling preserves all saved collection and expedition data."
  }
}

private struct BrandSettingsDetailView: View {
  let preference: BrandPreference?
  let resolution: BrandResolution
  let footprint: BrandDataFootprint
  @Binding var selectedThemeRawID: String?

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
            "Sipped has preserved the stable identifier ‘\(resolution.id.rawValue)’ and its saved position. Unsupported controls are hidden, and associated data remains untouched."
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
    case .unknown(let unknown): "\(unknown.displayName) (\(unknown.id.rawValue))"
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
