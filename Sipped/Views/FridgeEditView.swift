import SwiftUI

struct FridgeEditView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @ObservedObject private var preferencesController: BrandPreferencesController
  @ObservedObject private var layoutController: FridgeLayoutController
  @AppStorage(FridgeHomePresentation.storageKey) private var presentationRaw =
    FridgeHomePresentation.defaultValue.rawValue
  @AppStorage(FridgeHomeStyle.storageKey) private var fridgeHomeStyleRaw =
    FridgeHomeStyle.defaultValue.rawValue

  private let registry: BrandRegistry
  private let editor = FridgeLayoutEditor()

  @State private var preferencesDraft: BrandPreferencesDocument
  @State private var preferencesSource: BrandPreferencesDocument
  @State private var layoutDraft: FridgeLayoutDocument
  @State private var layoutSource: FridgeLayoutDocument
  @State private var confirmsDefaultRestore = false
  @State private var saveErrorMessage: String?

  init(
    preferencesController: BrandPreferencesController,
    layoutController: FridgeLayoutController,
    registry: BrandRegistry = .supported
  ) {
    _preferencesController = ObservedObject(wrappedValue: preferencesController)
    _layoutController = ObservedObject(wrappedValue: layoutController)
    self.registry = registry
    let preferences = preferencesController.document
    let layout = editor.normalised(
      preferences: preferences,
      layout: layoutController.document
    )
    _preferencesDraft = State(initialValue: preferences)
    _preferencesSource = State(initialValue: preferences)
    _layoutDraft = State(initialValue: layout)
    _layoutSource = State(initialValue: layoutController.document)
  }

  private var visibleBrandIDs: [BrandID] {
    editor.orderedVisibleBrandIDs(preferences: preferencesDraft, layout: layoutDraft)
  }

  private var enabledHiddenBrands: [BrandPreference] {
    preferencesDraft.orderedBrands.filter { $0.isEnabled && !$0.isVisibleInFridge }
  }

  private var disabledSupportedBrands: [BrandPreference] {
    preferencesDraft.orderedBrands.filter {
      !$0.isEnabled && registry.definition(for: $0.id)?.readiness.isReadyForSelection == true
    }
  }

  private var editingMode: FridgeLayoutEditingMode {
    // The editor observes the established Home preferences directly, so opening it never copies or
    // invents a second style value and always matches the selection made in Brand & Fridge.
    FridgeLayoutEditingMode.resolve(
      presentationRaw: presentationRaw,
      styleRaw: fridgeHomeStyleRaw
    )
  }

  var body: some View {
    NavigationStack {
      brandOrderList
      .navigationTitle(editingMode.editorTitle)
      .sippedInlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { saveAndDismiss() }
            .fontWeight(.semibold)
            .disabled(
              preferencesController.loadErrorMessage != nil
                || layoutController.loadErrorMessage != nil
            )
        }
      }
      .sippedNavBarStyle()
    }
    .frame(minWidth: 350, idealWidth: 720, minHeight: 560, idealHeight: 780)
    .confirmationDialog(
      "Restore the default fridge layout?",
      isPresented: $confirmsDefaultRestore,
      titleVisibility: .visible
    ) {
      Button("Restore Default Layout") {
        layoutDraft = editor.restoringDefault(
          preferences: preferencesDraft,
          layout: layoutDraft
        )
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("Visible brands will return to their logical brand order. Hidden brands and saved data stay unchanged.")
    }
    .alert("Couldn’t save fridge", isPresented: saveErrorBinding) {
      Button("OK", role: .cancel) { saveErrorMessage = nil }
    } message: {
      Text(saveErrorMessage ?? "Please try again.")
    }
    .sippedScreenBackground()
    .sippedThemeTint()
  }

  private var brandOrderList: some View {
    // Let one List own both scrolling and drag placement. Explanation/add/reset rows sit outside
    // the movable Section, so a drag can reorder only currently visible brands.
    List {
      Section {
        editorExplanation
          .listRowInsets(EdgeInsets())
          .listRowBackground(Color.clear)
          .listRowSeparator(.hidden)
      }
      Section {
        if visibleBrandIDs.isEmpty {
          ContentUnavailableView(
            "No visible brands",
            systemImage: "eye.slash",
            description: Text("Add an enabled hidden brand below. Your saved collection is unchanged.")
          )
          .listRowBackground(SippedThemeColor.card)
        } else {
          ForEach(visibleBrandIDs, id: \.self) { brandID in
            editableBrandRow(brandID)
              .listRowBackground(SippedThemeColor.card)
              .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
          }
          .onMove(perform: moveBrands)
        }
      } header: {
        Text(editingMode.visibleSectionTitle)
          .font(.headline)
          .foregroundStyle(SippedThemeColor.primaryText)
          .textCase(nil)
      }
      Section {
        addBrandsSection
          .listRowInsets(EdgeInsets())
          .listRowBackground(Color.clear)
          .listRowSeparator(.hidden)
        restoreSection
          .listRowInsets(EdgeInsets())
          .listRowBackground(Color.clear)
          .listRowSeparator(.hidden)
      }
    }
    #if os(iOS) || os(visionOS)
    // Native three-line handles remain available immediately, matching the Stats layout editor.
    .listStyle(.insetGrouped)
    .environment(\.editMode, .constant(.active))
    #else
    .listStyle(.inset)
    #endif
    .contentMargins(.horizontal, SippedPrimaryContentLayout.horizontalPadding, for: .scrollContent)
    .sippedPrimaryContentWidth()
    .scrollContentBackground(.hidden)
    .accessibilityIdentifier("fridge.layout.list")
  }

  private func editableBrandRow(_ brandID: BrandID) -> some View {
    let displayName = preferencesDraft.displayName(for: brandID, registry: registry)
    let visual = preferencesDraft.fallbackVisual(for: brandID, registry: registry)
    let index = visibleBrandIDs.firstIndex(of: brandID) ?? 0
    // Legacy still reports the persisted two-bay coordinates; other styles report sequence order.
    let placement = layoutDraft.placements.first { $0.id == brandID }
    let positionText = editingMode.positionText(index: index, placement: placement)

    let label = HStack(alignment: .top, spacing: 10) {
      Text(visual.monogram)
        .font(.title2.weight(.black))
        // The decorative initial stays inside its fixed badge while brand labels keep scaling.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .foregroundStyle(.white)
        .frame(width: 40, height: 48)
        .background(
          Color(sippedHex: visual.accentHex) ?? .gray,
          in: RoundedRectangle(cornerRadius: 11)
        )
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 3) {
        Text(displayName)
          .font(.headline)
          .foregroundStyle(SippedThemeColor.primaryText)
        Text(positionText)
          .font(.caption.weight(.semibold))
          .foregroundStyle(SippedThemeColor.secondaryText)
      }
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
    }

    let hide = Button(role: .destructive) {
      let result = editor.hiding(brandID, preferences: preferencesDraft, layout: layoutDraft)
      preferencesDraft = result.preferences
      layoutDraft = result.layout
    } label: {
      Label("Hide from Fridge", systemImage: "eye.slash")
        .labelStyle(.iconOnly)
        .frame(minWidth: 44, minHeight: 44)
    }
    // Borderless buttons keep Hide independent from the row and its native drag handle.
    .buttonStyle(.borderless)
    .accessibilityIdentifier("fridge.hide.\(brandID.rawValue)")
    .accessibilityLabel("Hide from Fridge")
    .accessibilityHint("Keeps the brand enabled and preserves all saved data.")

    let row = Group {
      // Large text gets the full label width rather than competing with the Hide control.
      if dynamicTypeSize.isAccessibilitySize {
        VStack(alignment: .leading, spacing: 8) {
          label
          hide
        }
      } else {
        HStack(spacing: 8) {
          label
          hide
        }
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("fridge.brand.\(brandID.rawValue)")
    .accessibilityLabel(displayName)
    .accessibilityValue(positionText)
    return accessibleBrandCard(row, brandID: brandID)
  }

  private func moveBrands(from source: IndexSet, to destination: Int) {
    // Native offsets update only the staged layout; Done remains the sole persistence boundary.
    let updated = editor.moving(
      fromOffsets: source,
      toOffset: destination,
      preferences: preferencesDraft,
      layout: layoutDraft
    )
    guard updated != layoutDraft else { return }
    layoutDraft = updated
    SippedHaptics.selection()
  }

  private var editorExplanation: some View {
    VStack(alignment: .leading, spacing: 8) {
      Label(editingMode.settingsActionTitle, systemImage: "refrigerator.fill")
        .font(.title2.bold())
      Text(editingMode.explanation)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(SippedThemeColor.primaryText)
      Text("Drag the handles to reorder brands. Changes stay in this draft until you choose Done; Cancel leaves your saved fridge untouched.")
        .font(.subheadline)
        .foregroundStyle(SippedThemeColor.secondaryText)
      Label("Hiding a brand never disables it or deletes its drinks.", systemImage: "externaldrive.fill")
        .font(.footnote.weight(.semibold))
        .foregroundStyle(SippedThemeColor.secondaryText)
    }
    .padding(16)
    .sippedGlassCardStyle(cornerRadius: 18)
  }

  @ViewBuilder
  private func accessibleBrandCard<Content: View>(
    _ content: Content,
    brandID: BrandID
  ) -> some View {
    if editingMode == .legacy {
      content
        .accessibilityAction(named: "Move left") { move(brandID, .left) }
        .accessibilityAction(named: "Move right") { move(brandID, .right) }
        .accessibilityAction(named: "Move up") { move(brandID, .up) }
        .accessibilityAction(named: "Move down") { move(brandID, .down) }
        #if os(macOS)
          .focusable()
          .onKeyPress(.leftArrow) { move(brandID, .left); return .handled }
          .onKeyPress(.rightArrow) { move(brandID, .right); return .handled }
          .onKeyPress(.upArrow) { move(brandID, .up); return .handled }
          .onKeyPress(.downArrow) { move(brandID, .down); return .handled }
        #endif
    } else {
      content
        .accessibilityAction(named: "Move up") { move(brandID, .up) }
        .accessibilityAction(named: "Move down") { move(brandID, .down) }
        #if os(macOS)
          .focusable()
          .onKeyPress(.upArrow) { move(brandID, .up); return .handled }
          .onKeyPress(.downArrow) { move(brandID, .down); return .handled }
        #endif
    }
  }

  private var addBrandsSection: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Add a brand")
        .font(.headline)

      if enabledHiddenBrands.isEmpty {
        Text("No enabled brands are hidden. Set up more brands in Settings, then return here to place them.")
          .font(.subheadline)
          .foregroundStyle(SippedThemeColor.secondaryText)
      } else {
        ForEach(enabledHiddenBrands) { preference in
          let name = preference.resolvedDisplayName(registry: registry)
          Button {
            let result = editor.showing(
              preference.id,
              preferences: preferencesDraft,
              layout: layoutDraft
            )
            preferencesDraft = result.preferences
            layoutDraft = result.layout
          } label: {
            HStack {
              Label("Add \(name)", systemImage: "plus.circle.fill")
              Spacer()
              Text(editingMode.addBrandPlacementText)
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
            }
            .padding(12)
            // The entire card remains tappable, including the gap between its title and subtitle.
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .sippedCardStyle(cornerRadius: 14)
          .accessibilityHint("Shows the enabled brand without changing or creating collection data.")
        }
      }

      if !disabledSupportedBrands.isEmpty {
        Label("Additional supported brands can be enabled from Brand & Fridge in Settings.", systemImage: "gearshape.fill")
          .font(.footnote)
          .foregroundStyle(SippedThemeColor.secondaryText)
      }
    }
  }

  private var restoreSection: some View {
    Button {
      confirmsDefaultRestore = true
    } label: {
      Label("Restore Default Layout", systemImage: "arrow.counterclockwise")
        .frame(maxWidth: .infinity)
        .padding(.vertical, 5)
    }
    .buttonStyle(.bordered)
  }

  private func move(_ brandID: BrandID, _ direction: FridgeMoveDirection) {
    let updated = editor.moving(
      brandID,
      direction: direction,
      preferences: preferencesDraft,
      layout: layoutDraft,
      logicalColumns: editingMode.logicalMoveColumns
    )
    guard updated != layoutDraft else { return }
    layoutDraft = updated
    SippedHaptics.selection()
  }

  private func saveAndDismiss() {
    do {
      try FridgeEditingCoordinator.commit(
        preferencesDraft: preferencesDraft,
        layoutDraft: editor.normalised(preferences: preferencesDraft, layout: layoutDraft),
        expectedPreferences: preferencesSource,
        expectedLayout: layoutSource,
        preferencesController: preferencesController,
        layoutController: layoutController
      )
      dismiss()
    } catch {
      saveErrorMessage = error.localizedDescription
    }
  }

  private var saveErrorBinding: Binding<Bool> {
    Binding(
      get: { saveErrorMessage != nil },
      set: { if !$0 { saveErrorMessage = nil } }
    )
  }
}
