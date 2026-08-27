import SwiftData
import SwiftUI

// Settings presents the three visual fridge layouts and the semantic List as four alternatives.
// This UI-only option deliberately owns no storage key; it translates back to the two established
// preferences so existing style and List/Fridge values continue to round-trip unchanged.
private enum FridgeSettingsOption: String, CaseIterable, Identifiable {
  // Declaration order is the visible segmented-control order. The cases still translate to the
  // established presentation and style raw values, so reordering them changes no saved setting.
  case list
  case legacy
  case byBrand
  case allBrands

  var id: String { rawValue }

  var title: String {
    switch self {
    case .list: "List"
    case .legacy: "Legacy"
    case .byBrand: "Stylised Brands"
    case .allBrands: "Mini Fridge"
    }
  }

  var fridgeStyle: FridgeHomeStyle? {
    switch self {
    case .legacy: .legacy
    case .byBrand: .display
    case .allBrands: .allBrands
    case .list: nil
    }
  }
}

// This is the single discoverable home for brand and fridge preferences. Brand management pushes
// to its own page, while the unified picker writes the exact AppStorage keys already read by Home.
struct BrandAndFridgeSettingsView: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @AppStorage(FridgeHomeStyle.storageKey) private var fridgeHomeStyleRaw =
    FridgeHomeStyle.defaultValue.rawValue
  @AppStorage(FridgeHomePresentation.storageKey) private var fridgeHomePresentationRaw =
    FridgeHomePresentation.defaultValue.rawValue

  @ObservedObject var brandPreferencesController: BrandPreferencesController
  let brandDataFootprints: [BrandID: BrandDataFootprint]
  let brandEditorPresentationChanged: (Bool) -> Void
  let editFridge: () -> Void

  @State private var startupSaveErrorMessage: String?

  private var selectedFridgeOption: Binding<FridgeSettingsOption> {
    Binding(
      get: {
        // Accessibility text sizes continue to show Home's effective List presentation without
        // overwriting the user's saved normal-size selection.
        if dynamicTypeSize.isAccessibilitySize
          || FridgeHomePresentation.resolve(fridgeHomePresentationRaw) == .list
        {
          return .list
        }
        switch FridgeHomeStyle.resolve(fridgeHomeStyleRaw) {
        case .legacy: return .legacy
        case .display: return .byBrand
        case .allBrands: return .allBrands
        }
      },
      set: { option in
        if let style = option.fridgeStyle {
          // Choosing any visual layout exits List while preserving the established style raw value.
          fridgeHomeStyleRaw = style.rawValue
          fridgeHomePresentationRaw = FridgeHomePresentation.fridge.rawValue
        } else {
          // List is an alternative presentation; the last visual style remains saved for return.
          fridgeHomePresentationRaw = FridgeHomePresentation.list.rawValue
        }
      }
    )
  }

  private var selectedFridgeOptionExplanation: String {
    if dynamicTypeSize.isAccessibilitySize {
      return "List is used automatically at accessibility text sizes so every brand remains readable."
    }
    if let style = selectedFridgeOption.wrappedValue.fridgeStyle {
      return style.explanation
    }
    return FridgeHomePresentation.list.explanation
  }

  private var layoutEditingMode: FridgeLayoutEditingMode {
    // Resolve from the same two persisted values as Home so the customisation entry changes as
    // soon as the person chooses List, Legacy, Stylised Brands or Mini Fridge.
    FridgeLayoutEditingMode.resolve(
      presentationRaw: fridgeHomePresentationRaw,
      styleRaw: fridgeHomeStyleRaw
    )
  }

  private var startupModeBinding: Binding<AppStartupMode> {
    Binding(
      get: { brandPreferencesController.document.startupMode },
      set: { requestedMode in
        let source = brandPreferencesController.document
        guard requestedMode != source.startupMode else { return }

        var updated = source
        updated.setStartupMode(requestedMode)
        do {
          // Startup remains in the established brand-preferences document; only its Settings
          // presentation moved, so existing files and launch restoration keep the same contract.
          try brandPreferencesController.commit(updated, expectedSource: source)
          SippedHaptics.selection()
        } catch {
          startupSaveErrorMessage = error.localizedDescription
        }
      }
    )
  }

  private var startupSaveErrorBinding: Binding<Bool> {
    Binding(
      get: { startupSaveErrorMessage != nil },
      set: { if !$0 { startupSaveErrorMessage = nil } }
    )
  }

  var body: some View {
    SippedSettingsPage(
      title: "Brand & Fridge",
      accessibilityIdentifier: "settings.page.brand-fridge"
    ) {
      SippedSettingsSection(
        title: "Brands",
        subtitle: "Create, rename, enable, disable and configure brands without changing their saved identities."
      ) {
        // Keep the combined Brand & Fridge route stable while giving the staged brand editor enough
        // room on a dedicated child page. The destination receives the existing controller and
        // draft workflow, so this navigation change does not introduce a second source of truth.
        NavigationLink {
          BrandManagementView(
            controller: brandPreferencesController,
            footprints: brandDataFootprints,
            presentationChanged: brandEditorPresentationChanged
          )
        } label: {
          SettingsActionLabel(
            title: "Manage Brands",
            subtitle: "Edit brand identities, visibility and presentation.",
            systemImage: "slider.horizontal.3"
          )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("brand-fridge.manage")
      }

      SippedSettingsSectionDivider()

      SippedSettingsControlSection(
        title: "Startup",
        subtitle: "Choose where Sipped opens. This keeps using the existing launch preference."
      ) {
        VStack(alignment: .leading, spacing: 10) {
          Picker("When Sipped opens", selection: startupModeBinding) {
            ForEach(AppStartupMode.allCases) { mode in
              Text(mode.title).tag(mode)
            }
          }
          .pickerStyle(.menu)
          .disabled(brandPreferencesController.loadErrorMessage != nil)
          .accessibilityIdentifier("brand-fridge.startup.picker")

          Text(brandPreferencesController.document.startupMode.explanation)
            .font(.caption)
            .foregroundStyle(SippedThemeColor.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
        }
      }

      SippedSettingsSectionDivider()

      SippedSettingsSection(
        title: "Fridge Style",
        subtitle: "Presentation changes save immediately and update the Fridge tab through its existing preferences."
      ) {
        SippedSettingsContentCard {
          VStack(alignment: .leading, spacing: 14) {
            FridgeStyleOptionList(
              selection: selectedFridgeOption,
              isDisabled: dynamicTypeSize.isAccessibilitySize
            )

            Text(selectedFridgeOptionExplanation)
              .font(.caption)
              .foregroundStyle(SippedThemeColor.secondaryText)
              .fixedSize(horizontal: false, vertical: true)

            SippedSettingsActionButton(
              title: "Reset Fridge Style",
              systemImage: "arrow.counterclockwise",
              kind: .reset
            ) {
              // Reset keeps the established AppStorage key and intentionally leaves the separate
              // List/Fridge presentation choice untouched, matching the previous behaviour.
              fridgeHomeStyleRaw = FridgeHomeStyle.defaultValue.rawValue
              SippedHaptics.selection()
            }
            .accessibilityIdentifier("brand-fridge.style.reset")
          }
        }
      }

      SippedSettingsSectionDivider()

      SippedSettingsSection(
        title: "Fridge Organisation",
        subtitle: "\(layoutEditingMode.explanation) Hide brands or restore the default order in the staged editor."
      ) {
        Button {
          SippedHaptics.selection()
          editFridge()
        } label: {
          SettingsActionLabel(
            title: layoutEditingMode.settingsActionTitle,
            subtitle: "Edit the order and visibility for this presentation.",
            systemImage: "square.grid.2x2"
          )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("brand-fridge.organisation.edit")
      }
    }
    .alert("Couldn’t save startup preference", isPresented: startupSaveErrorBinding) {
      Button("OK", role: .cancel) { startupSaveErrorMessage = nil }
    } message: {
      Text(startupSaveErrorMessage ?? "Please try again.")
    }
  }
}

// A dedicated option list keeps all four presentation names visible and individually tappable on
// iPhone. The system inline Picker became a wheel on the current runtime, hiding the choices and
// making the accessibility-size fallback look like a broken control.
private struct FridgeStyleOptionList: View {
  @Binding var selection: FridgeSettingsOption
  let isDisabled: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      ForEach(FridgeSettingsOption.allCases) { option in
        Button {
          selection = option
          SippedHaptics.selection()
        } label: {
          HStack(spacing: 12) {
            Image(systemName: selection == option ? "checkmark.circle.fill" : "circle")
              .foregroundStyle(
                selection == option
                  ? SippedThemeColor.accentText
                  : SippedThemeColor.secondaryText
              )

            Text(option.title)
              .font(.body.weight(.semibold))
              .foregroundStyle(SippedThemeColor.primaryText)
              .multilineTextAlignment(.leading)
              .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
          }
          .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .background(
          selection == option
            ? SippedThemeColor.accent.opacity(0.14)
            : SippedThemeColor.elevatedCard.opacity(0.55),
          in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(
          RoundedRectangle(cornerRadius: 10, style: .continuous)
            .stroke(
              selection == option
                ? SippedThemeColor.accent.opacity(0.45)
                : SippedThemeColor.surfaceStroke,
              lineWidth: 1
            )
        )
        .disabled(isDisabled)
        .accessibilityLabel(option.title)
        .accessibilityValue(selection == option ? "Selected" : "")
        .accessibilityIdentifier("brand-fridge.style.picker")
      }
    }
  }
}

// Brand changes keep using one isolated draft on a dedicated Settings page. Only the focused
// Add/Edit, can-design and move-data forms remain modal above this page.
private struct BrandManagementView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @Environment(\.modelContext) private var modelContext
  @ObservedObject private var controller: BrandPreferencesController

  private let registry: BrandRegistry
  private let footprints: [BrandID: BrandDataFootprint]
  private let presentationChanged: (Bool) -> Void

  @State private var draft: BrandPreferencesDocument
  @State private var sourceDocument: BrandPreferencesDocument
  @State private var expandedBrandSettings: Set<BrandID> = []
  @State private var pendingDisableBrandID: BrandID?
  @State private var saveErrorMessage: String?
  @State private var brandEditorTarget: BrandEditorTarget?
  @State private var canDesignBrandID: BrandID?
  @State private var pendingDeleteBrandID: BrandID?
  @State private var pendingMoveBrandID: BrandID?

  init(
    controller: BrandPreferencesController,
    footprints: [BrandID: BrandDataFootprint],
    presentationChanged: @escaping (Bool) -> Void,
    registry: BrandRegistry = .supported
  ) {
    _controller = ObservedObject(wrappedValue: controller)
    self.registry = registry
    self.footprints = footprints
    self.presentationChanged = presentationChanged
    _draft = State(initialValue: controller.document)
    _sourceDocument = State(initialValue: controller.document)
  }

  var body: some View {
    List {
      Section {
        Button {
          // Add Brand opens the established focused editor. Its result joins this page's isolated
          // draft and remains staged until the person explicitly chooses Save Changes.
          brandEditorTarget = BrandEditorTarget(brandID: nil, draft: UserBrandDraft())
          SippedHaptics.selection()
        } label: {
          Label("Add Brand", systemImage: "plus.circle.fill")
        }
        .disabled(controller.loadErrorMessage != nil)
        .accessibilityIdentifier("brand-fridge.add")
        // Anchor the focused editor to the page action that launches it while keeping persistence
        // inside the manager's existing draft rather than saving from the sheet.
        .sheet(item: newBrandEditorTargetBinding) { target in
          BrandEditorView(
            title: "Add Brand",
            initialDraft: target.draft,
            onSave: { editorDraft in
              _ = try draft.addBrand(editorDraft)
            }
          )
        }
      }
      .listRowBackground(SippedThemeColor.elevatedCard)

      Section {
        if let loadErrorMessage = controller.loadErrorMessage {
          loadFailureContent(loadErrorMessage)
        } else {
          managementContentWithPresentations
        }
      }
      .listRowBackground(SippedThemeColor.elevatedCard)
    }
    .scrollContentBackground(.hidden)
    // This page remains inside the persistent Settings tab, so its staged actions must finish
    // above the floating bar rather than merely becoming reachable after an extra swipe.
    .sippedScrollableBottomInset(SippedScrollableChrome.floatingTabBarClearance)
    .sippedScreenBackground()
    .navigationTitle("Manage Brands")
    .sippedInlineNavigationTitle()
    .onAppear {
      guard draft == sourceDocument else { return }
      // A clean page can safely adopt preference changes made after SwiftUI prepared its
      // NavigationLink destination but before the person opened it.
      sourceDocument = controller.document
      draft = controller.document
    }
    .onChange(of: controller.document) { _, incomingDocument in
      guard incomingDocument != sourceDocument else { return }

      if draft == sourceDocument {
        // A clean manager adopts any preference update, including the top-level Startup picker.
        sourceDocument = incomingDocument
        draft = incomingDocument
      } else if incomingDocument.brands == sourceDocument.brands {
        // Manage Brands stages only the brands array. When Startup or navigation metadata changes
        // elsewhere, rebase that metadata without discarding the person's unsaved brand edits.
        var rebasedDraft = incomingDocument
        rebasedDraft.brands = draft.brands
        sourceDocument = incomingDocument
        draft = rebasedDraft
      }
      // A genuine external brand edit intentionally leaves the optimistic source stale so Save
      // reports the existing conflict instead of overwriting another window's brand changes.
    }
  }

  private var managementContent: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(
        "Choose which energy drink brands you track and which ones appear in your fridge. Hiding or disabling a brand will not delete its collection data."
      )
      .font(.subheadline)
      .foregroundStyle(SippedThemeColor.secondaryText)

      Text("Your brands")
        .font(.headline)
        .foregroundStyle(SippedThemeColor.primaryText)

      if draft.orderedBrands.isEmpty {
        VStack(spacing: 8) {
          Image(systemName: "shippingbox")
            .font(.title2)
            .foregroundStyle(SippedThemeColor.accentText)
          Text("No brands yet")
            .font(.headline)
          Text("Use Add Brand above to start building a fridge.")
            .font(.subheadline)
            .foregroundStyle(SippedThemeColor.secondaryText)
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("brand-settings.empty")
      } else {
        ForEach(draft.orderedBrands) { preference in
          brandRow(preference)
        }
      }

      managementActions
    }
    .foregroundStyle(SippedThemeColor.primaryText)
  }

  private var managementContentWithPresentations: some View {
    managementContent
      // The manager is one List cell whose lifetime covers every brand card. Anchoring edit,
      // warning and deletion flows here keeps them alive while the dedicated page scrolls.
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
      .alert("Couldn’t save brand settings", isPresented: saveErrorBinding) {
        Button("OK", role: .cancel) { saveErrorMessage = nil }
      } message: {
        Text(saveErrorMessage ?? "Please try again.")
      }
      .sheet(item: existingBrandEditorTargetBinding) { target in
        BrandEditorView(
          title: "Edit Brand",
          initialDraft: target.draft,
          onSave: { editorDraft in
            if let brandID = target.brandID {
              try draft.updateBrand(brandID, with: editorDraft)
            }
          }
        )
      }
      .sheet(item: $canDesignBrandID) { brandID in
        // The picker edits the manager's isolated draft. Its own live preview updates on every tap,
        // while the established Save Changes action remains the one atomic persistence boundary.
        CanDesignPickerView(
          brandName: draft.displayName(for: brandID, registry: registry),
          accent: canDesignAccent(for: brandID),
          monogram: draft.fallbackVisual(for: brandID, registry: registry).monogram,
          selectedRawID: draft.preference(for: brandID)?.selectedCanDesignRawID,
          selectedSecondaryColourRawID: draft.preference(for: brandID)?
            .selectedCanDesignSecondaryColourRawID,
          onSave: { designRawID, secondaryColourRawID in
            draft.setSelectedCanDesignRawID(designRawID, for: brandID)
            draft.setSelectedCanDesignSecondaryColourRawID(
              secondaryColourRawID,
              for: brandID
            )
          }
        )
        .sippedThemeScope(.brand(brandID))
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
      .alert(deleteDialogTitle, isPresented: deleteDialogBinding) {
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
      .onAppear {
        // Add Brand can create this cell and its sheet in one transaction, so initial appearance
        // also reports modal ownership rather than relying only on a subsequent state change.
        if isPresentingModalFlow { presentationChanged(true) }
      }
      .onChange(of: isPresentingModalFlow) { _, isPresented in
        presentationChanged(isPresented)
      }
      .onDisappear {
        if isPresentingModalFlow { presentationChanged(false) }
      }
  }

  @ViewBuilder
  private var managementActions: some View {
    if usesStackedActions {
      VStack(spacing: 10) { managementActionButtons }
    } else {
      HStack(spacing: 10) { managementActionButtons }
    }
  }

  @ViewBuilder
  private var managementActionButtons: some View {
    Button("Cancel Changes", role: .cancel) { cancelChanges() }
      .buttonStyle(.bordered)
      .frame(maxWidth: .infinity)
      .accessibilityIdentifier("brand-settings.cancel")

    Button("Save Changes") { saveChanges() }
      .buttonStyle(.borderedProminent)
      .foregroundStyle(SippedThemeColor.onAccent)
      .fontWeight(.semibold)
      .frame(maxWidth: .infinity)
      .disabled(draft == sourceDocument || controller.loadErrorMessage != nil)
      .accessibilityIdentifier("brand-settings.save")
  }

  @ViewBuilder
  private func brandRow(_ preference: BrandPreference) -> some View {
    let brandID = preference.id
    // Resolve through the draft first so locally created brands remain fully supported without a
    // matching entry in the frozen legacy registry.
    let resolution = draft.resolution(for: brandID, registry: registry)
    let definition = preference.userManagedDefinition(registry: registry)
      ?? registry.definition(for: brandID)
    let footprint = footprint(for: brandID)
    // Every persisted entry is a user-managed brand. Registry presence is legacy metadata only
    // and never gates whether a person may enable a newly created brand.
    let canChangeEnablement = true

    VStack(alignment: .leading, spacing: 12) {
      // The brand identity is now a plain header. It deliberately has no NavigationLink because
      // every brand-level setting expands in this same themed card.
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

      Toggle("Track this brand", isOn: enabledBinding(for: brandID))
        .disabled(!canChangeEnablement)
        .accessibilityIdentifier("brand-settings.track.\(brandID.rawValue)")
        .accessibilityHint(enablementHint(for: preference, definition: definition))

      Toggle("Show in fridge", isOn: visibilityBinding(for: brandID))
        .disabled(!preference.isEnabled)
        .accessibilityIdentifier("brand-settings.visible.\(brandID.rawValue)")
        .accessibilityHint("Hiding a brand from the fridge does not disable it.")

      VStack(alignment: .leading, spacing: 0) {
        Button {
          withAnimation(.easeInOut(duration: 0.2)) {
            toggleBrandSettings(for: brandID)
          }
          SippedHaptics.selection()
        } label: {
          HStack {
            Label("Brand Settings", systemImage: "paintpalette.fill")
              .font(.subheadline.weight(.semibold))
            Spacer()
            Image(systemName: "chevron.right")
              .font(.caption.weight(.semibold))
              .rotationEffect(.degrees(expandedBrandSettings.contains(brandID) ? 90 : 0))
              .foregroundStyle(SippedThemeColor.secondaryText)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("brand-settings.details.\(brandID.rawValue)")
        .accessibilityValue(expandedBrandSettings.contains(brandID) ? "Expanded" : "Collapsed")

        if expandedBrandSettings.contains(brandID) {
          VStack(alignment: .leading, spacing: 12) {
            Button {
              canDesignBrandID = brandID
              SippedHaptics.selection()
            } label: {
              HStack(spacing: 12) {
                CanDesignView(
                  preset: draft.canDesign(for: brandID),
                  accent: canDesignAccent(for: brandID),
                  monogram: draft.fallbackVisual(for: brandID, registry: registry).monogram,
                  secondaryColour: draft.canDesignSecondaryColour(for: brandID)
                )
                .frame(width: CanDesignMetrics.width(forHeight: 44), height: 44)
                .sippedThemeScope(.brand(brandID))

                VStack(alignment: .leading, spacing: 2) {
                  Text("Can Design")
                    .font(.subheadline.weight(.semibold))
                  Text(
                    "\(draft.canDesign(for: brandID).title) · \(draft.canDesignSecondaryColour(for: brandID).title)"
                  )
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                  .font(.caption.weight(.semibold))
                  .foregroundStyle(SippedThemeColor.secondaryText)
              }
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
              "Can Design, \(draft.canDesign(for: brandID).title), \(draft.canDesignSecondaryColour(for: brandID).title) second colour"
            )
            .accessibilityHint("Opens reusable can designs for this brand.")
            .accessibilityIdentifier("brand-settings.can-design.\(brandID.rawValue)")

            Divider()

            if let definition {
              Picker("Preferred theme", selection: themeBinding(for: brandID)) {
                Text("Use global app theme").tag(String?.none)
                ForEach(availableThemes(for: definition)) { theme in
                  Text(theme.title).tag(Optional(theme.rawValue))
                }
                if let selectedThemeRawID = draft.preference(for: brandID)?.selectedThemeRawID,
                  !definition.themeRecommendations.availableThemeRawIDs.contains(selectedThemeRawID)
                {
                  // Future theme identifiers remain selectable so an older build never erases them.
                  Text("Unavailable for this brand (\(selectedThemeRawID))")
                    .tag(Optional(selectedThemeRawID))
                }
              }
              .accessibilityIdentifier("brand-settings.theme.\(brandID.rawValue)")

              Text(
                "In Per Brand mode, this theme is used while browsing this brand. Global inherits the app-wide choice."
              )
              .font(.caption)
              .foregroundStyle(SippedThemeColor.secondaryText)

              Divider()

              Toggle("Show can texture", isOn: showsCanTextureBinding(for: brandID))
                .accessibilityHint("Applies the can texture treatment to every drink in this brand.")
                .accessibilityIdentifier("brand-settings.texture.\(brandID.rawValue)")
              Toggle("Show drink stories", isOn: showsStoriesBinding(for: brandID))
                .accessibilityHint("Shows or hides stories for every drink in this brand.")
                .accessibilityIdentifier("brand-settings.stories.\(brandID.rawValue)")

            } else {
              Text(
                "Sipped has preserved this legacy brand’s identity. Unsupported controls remain hidden and its associated data is untouched."
              )
              .font(.caption)
              .foregroundStyle(SippedThemeColor.secondaryText)
            }
          }
          .padding(.top, 10)
        }
      }
      .padding(12)
      .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))

      // Primitive button styles keep Edit and Delete as independent hit targets within the row.
      if usesStackedActions {
        VStack(spacing: 10) {
          brandActionButtons(for: preference)
        }
      } else {
        HStack(spacing: 12) {
          brandActionButtons(for: preference)
        }
      }
    }
    .padding(12)
    .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 12))
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("brand-settings.card.\(brandID.rawValue)")
  }

  private var usesStackedActions: Bool {
    // Full icon-and-text actions do not fit reliably side by side on compact iPhone cards. Stacking
    // them there also gives accessibility text the same predictable full-width presentation.
    horizontalSizeClass == .compact || dynamicTypeSize.isAccessibilitySize
  }

  @ViewBuilder
  private func brandActionButtons(for preference: BrandPreference) -> some View {
    let brandName = preference.resolvedDisplayName(registry: registry)

    Button {
      brandEditorTarget = BrandEditorTarget(
        brandID: preference.id,
        draft: UserBrandDraft(preference: preference, registry: registry)
      )
    } label: {
      Label("Edit Brand", systemImage: "pencil")
        .frame(maxWidth: .infinity)
    }
    .buttonStyle(.borderedProminent)
    .foregroundStyle(SippedThemeColor.onAccent)
    .accessibilityLabel("Edit \(brandName)")

    Button(role: .destructive) {
      pendingDeleteBrandID = preference.id
    } label: {
      Label("Delete Brand", systemImage: "trash")
        .frame(maxWidth: .infinity)
    }
    .buttonStyle(.bordered)
    .tint(.red)
    .accessibilityLabel("Delete \(brandName)")
  }

  private func loadFailureContent(_ message: String) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Label("Brand settings unavailable", systemImage: "exclamationmark.triangle.fill")
        .font(.headline)
      Text("\(message) The existing file has not been overwritten.")
        .font(.subheadline)
        .foregroundStyle(SippedThemeColor.secondaryText)
      Button("Try Again") {
        controller.reload()
        if controller.loadErrorMessage == nil {
          draft = controller.document
          sourceDocument = controller.document
        }
      }
    }
    .padding(12)
    .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 12))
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

  private func toggleBrandSettings(for brandID: BrandID) {
    if expandedBrandSettings.contains(brandID) {
      expandedBrandSettings.remove(brandID)
    } else {
      expandedBrandSettings.insert(brandID)
    }
  }

  private var newBrandEditorTargetBinding: Binding<BrandEditorTarget?> {
    Binding(
      get: { brandEditorTarget?.brandID == nil ? brandEditorTarget : nil },
      set: { target in
        if let target {
          brandEditorTarget = target
        } else if brandEditorTarget?.brandID == nil {
          brandEditorTarget = nil
        }
      }
    )
  }

  private var existingBrandEditorTargetBinding: Binding<BrandEditorTarget?> {
    Binding(
      get: { brandEditorTarget?.brandID != nil ? brandEditorTarget : nil },
      set: { target in
        if let target {
          brandEditorTarget = target
        } else if brandEditorTarget?.brandID != nil {
          brandEditorTarget = nil
        }
      }
    )
  }

  private func availableThemes(for definition: BrandDefinition) -> [SippedAppTheme] {
    let allowedIDs = Set(definition.themeRecommendations.availableThemeRawIDs)
    return SippedAppTheme.selectableCases.filter { allowedIDs.contains($0.rawValue) }
  }

  private func footprint(for brandID: BrandID) -> BrandDataFootprint {
    footprints[brandID] ?? BrandDataFootprint(brandID: brandID)
  }

  private func confirmPendingDisable() {
    guard let brandID = pendingDisableBrandID else { return }
    draft.setEnabled(false, for: brandID)
    pendingDisableBrandID = nil
  }

  private func saveChanges() {
    guard draft != sourceDocument else { return }
    do {
      // Commit through the established optimistic-source check before returning to Brand & Fridge,
      // so the page is never dismissed when persistence reports a conflict or write failure.
      try controller.commit(draft, expectedSource: sourceDocument)
      sourceDocument = controller.document
      draft = controller.document
      SippedHaptics.selection()
      dismiss()
    } catch {
      saveErrorMessage = error.localizedDescription
    }
  }

  private func cancelChanges() {
    // Cancel discards only the local draft. Saved brands and every persisted display preference
    // remain exactly as they were before the page was opened, then navigation returns to the
    // combined Brand & Fridge destination.
    sourceDocument = controller.document
    draft = controller.document
    expandedBrandSettings.removeAll()
    pendingDisableBrandID = nil
    pendingDeleteBrandID = nil
    pendingMoveBrandID = nil
    canDesignBrandID = nil
    saveErrorMessage = nil
    SippedHaptics.selection()
    dismiss()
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

  private var isPresentingModalFlow: Bool {
    brandEditorTarget != nil
      || canDesignBrandID != nil
      || pendingMoveBrandID != nil
      || pendingDisableBrandID != nil
      || pendingDeleteBrandID != nil
      || saveErrorMessage != nil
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
      // Full-size bytes disappear with the SwiftData row; clear every device-local thumbnail
      // variant as well so brand deletion leaves no derived image data behind.
      ThumbnailCache.invalidate(for: can.persistentModelID)
      try CanPhotoGalleryStore.removeGallery(for: can.syncID, in: modelContext)
      try CanVoiceNoteStore.removeRows(for: can.syncID, in: modelContext)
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
    // Use the authoritative save boundary so a successful brand-data deletion refreshes widgets,
    // while a failed transaction rolls back before either app UI or shared snapshot can advance.
    try modelContext.saveWithRollback()
  }

  private func moveBrandData(from sourceID: BrandID, to destinationID: BrandID) throws {
    let packs = try modelContext.fetch(FetchDescriptor<ExpeditionPack>())
    let associations = try modelContext.fetch(FetchDescriptor<GlobalDrinkAssociation>())
    // Validate the complete source/owner ledger before touching any model so a conflicting
    // Expedition assignment or link target cannot leave half of a brand move persisted.
    try ExpeditionStore.validateBrandMove(
      from: sourceID,
      to: destinationID,
      packs: packs,
      associations: associations
    )

    let mutationDate = Date.now
    for can in try modelContext.fetch(FetchDescriptor<Can>()) where can.resolvedBrandID == sourceID {
      can.brandIDRaw = destinationID.rawValue
      can.recordMutation(at: mutationDate)
    }
    for tag in try modelContext.fetch(FetchDescriptor<Tag>()) where tag.resolvedBrandID == sourceID {
      tag.brandIDRaw = destinationID.rawValue
      tag.recordMutation(at: mutationDate)
    }
    for pack in packs where pack.resolvedBrandID == sourceID {
      pack.brandIDRaw = destinationID.rawValue
      pack.recordMutation(at: mutationDate)
      for item in pack.items {
        item.brandIDRaw = destinationID.rawValue
        item.recordMutation(at: mutationDate)
      }
    }

    var retainedAssociationKeys: Set<String> = []
    for association in associations where association.resolvedBrandID == destinationID {
      // Preflight proves projected duplicates are semantically equivalent link claims. Prefer an
      // existing destination row and remove only redundant copies before moving source-owned rows.
      if !retainedAssociationKeys.insert(association.globalDrinkKey).inserted {
        modelContext.delete(association)
      }
    }
    for association in associations where association.resolvedBrandID == sourceID {
      if !retainedAssociationKeys.insert(association.globalDrinkKey).inserted {
        // Preflight proved the two rows have the same complete link state. Keep the
        // first destination-owned or moved row and delete only the redundant association.
        modelContext.delete(association)
        continue
      }
      association.brandIDRaw = destinationID.rawValue
      association.recordMutation(at: mutationDate)
    }
    try modelContext.saveWithRollback()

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
    guard resolution.isKnown else { return "Unavailable · saved identity retained" }
    if !preference.isEnabled { return "Disabled · hidden from fridge" }
    return preference.isVisibleInFridge
      ? "Enabled · visible in fridge" : "Enabled · hidden from fridge"
  }

  private func canDesignAccent(for brandID: BrandID) -> Color {
    // The draft's fallback visual already normalises valid saved hex colours and applies the same
    // neutral fallback used by Home, so Settings previews react to unsaved colour edits correctly.
    let hex = draft.fallbackVisual(for: brandID, registry: registry).accentHex
    return Color(sippedHex: hex) ?? .gray
  }

  private func enablementHint(
    for preference: BrandPreference,
    definition: BrandDefinition?
  ) -> String {
    // Only a legacy record without saved identity can be unsupported. Every brand created in the
    // editor has its own portable definition and therefore bypasses frozen-registry gates.
    if definition == nil, !preference.hasUserManagedIdentity {
      return "This legacy brand is not supported by the installed version."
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
        Section {
          TextField(
            "Brand name",
            text: $draft.name,
            prompt: Text("Brand name").foregroundStyle(SippedThemeColor.secondaryText)
          )
            .sippedNameInputTraits()
            .foregroundStyle(SippedThemeColor.primaryText)
            .accessibilityLabel("Brand name")
          TextField(
            "Emoji (optional)",
            text: optionalBinding(\.customEmoji),
            prompt: Text("Emoji (optional)").foregroundStyle(SippedThemeColor.secondaryText)
          )
            .foregroundStyle(SippedThemeColor.primaryText)
            .accessibilityLabel("Brand emoji")
          TextField(
            "SF Symbol name (optional)",
            text: optionalBinding(\.symbolName),
            prompt: Text("SF Symbol name (optional)").foregroundStyle(SippedThemeColor.secondaryText)
          )
            .sippedNumericInputTraits()
            .foregroundStyle(SippedThemeColor.primaryText)
            .accessibilityLabel("Brand symbol")
          TextField(
            "Colour hex, for example #7A5CFA",
            text: optionalBinding(\.colourHex),
            prompt: Text("Colour hex, for example #7A5CFA")
              .foregroundStyle(SippedThemeColor.secondaryText)
          )
            .sippedNumericInputTraits()
            .foregroundStyle(SippedThemeColor.primaryText)
            .accessibilityLabel("Brand display colour")
        } header: {
          // Explicit semantic colour prevents Form's stock muted header treatment becoming too
          // faint against pale custom themes.
          Text("Identity")
            .foregroundStyle(SippedThemeColor.secondaryText)
        }
        // Forms otherwise use an opaque platform material for section rows. The shared token lets
        // this focused editor follow the same active Sipped theme as its parent Settings page.
        .listRowBackground(SippedThemeColor.elevatedCard)

        Section {
          TextField(
            "Description (optional)",
            text: optionalBinding(\.brandDescription),
            prompt: Text("Description (optional)")
              .foregroundStyle(SippedThemeColor.secondaryText),
            axis: .vertical
          )
            .lineLimit(3...8)
            .foregroundStyle(SippedThemeColor.primaryText)
          // Historic shelf-style data remains in the draft for downgrade compatibility, but every
          // current design now intentionally renders at one consistent Red Bull can size.
          Toggle("Brand is enabled", isOn: $draft.isEnabled)
        } header: {
          Text("Details")
            .foregroundStyle(SippedThemeColor.secondaryText)
        }
        .listRowBackground(SippedThemeColor.elevatedCard)
      }
      .scrollContentBackground(.hidden)
      .sippedScreenBackground()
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
        .listRowBackground(SippedThemeColor.elevatedCard)
      }
      .scrollContentBackground(.hidden)
      .sippedScreenBackground()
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
