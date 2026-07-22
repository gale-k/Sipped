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

  private var columns: [GridItem] {
    if dynamicTypeSize.isAccessibilitySize || editingMode != .legacy {
      return [GridItem(.flexible(), alignment: .top)]
    }
    // Two flexible columns mirror the persisted logical grid on ordinary iPhone and macOS widths.
    // Cards expand on wider windows, so arrow-key Up/Down always matches the visible row above/below.
    return [
      GridItem(.flexible(), alignment: .top),
      GridItem(.flexible(), alignment: .top),
    ]
  }

  private var moveControlColumns: [GridItem] {
    // A two-by-two control grid preserves a full 44-point tap target in ordinary two-column
    // fridge cards. Keeping all four arrows on one row forced each card beyond its grid cell.
    [
      GridItem(.flexible(), spacing: 8),
      GridItem(.flexible(), spacing: 8),
    ]
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 22) {
          editorExplanation
          visibleGrid
          addBrandsSection
          restoreSection
        }
        // sipped-primary-layout-exception: staged fridge editor workspace
        // This staged drag-and-drop grid intentionally keeps a wider editing workspace; ordinary
        // Fridge content uses SippedPrimaryContentLayout and stays aligned with Stats and Settings.
        .frame(maxWidth: 980, alignment: .leading)
        .padding()
        .frame(maxWidth: .infinity)
      }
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

  private var editorExplanation: some View {
    VStack(alignment: .leading, spacing: 8) {
      Label(editingMode.settingsActionTitle, systemImage: "refrigerator.fill")
        .font(.title2.bold())
      Text(editingMode.explanation)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(SippedThemeColor.primaryText)
      Text("Drag brands or use the move controls. Changes stay in this draft until you choose Done; Cancel leaves your saved fridge untouched.")
        .font(.subheadline)
        .foregroundStyle(SippedThemeColor.secondaryText)
      Label("Hiding a brand never disables it or deletes its drinks.", systemImage: "externaldrive.fill")
        .font(.footnote.weight(.semibold))
        .foregroundStyle(SippedThemeColor.secondaryText)
    }
    .padding(16)
    .sippedGlassCardStyle(cornerRadius: 18)
  }

  private var visibleGrid: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(editingMode.visibleSectionTitle)
        .font(.headline)

      if visibleBrandIDs.isEmpty {
        ContentUnavailableView(
          "No visible brands",
          systemImage: "eye.slash",
          description: Text("Add an enabled hidden brand below. Your saved collection is unchanged.")
        )
        .frame(maxWidth: .infinity, minHeight: 180)
        .sippedCardStyle(cornerRadius: 18)
      } else {
        LazyVGrid(columns: columns, spacing: 14) {
          ForEach(visibleBrandIDs, id: \.self) { brandID in
            editableBrandCard(brandID)
          }
        }
      }
    }
  }

  private func editableBrandCard(_ brandID: BrandID) -> some View {
    let displayName = preferencesDraft.displayName(for: brandID, registry: registry)
    let visual = preferencesDraft.fallbackVisual(for: brandID, registry: registry)
    let placement = layoutDraft.placements.first { $0.brandIDRaw == brandID.rawValue }
    let orderIndex = visibleBrandIDs.firstIndex(of: brandID) ?? 0
    let positionText = editingMode.positionText(index: orderIndex, placement: placement)

    let card = VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .top, spacing: 10) {
        Text(visual.monogram)
          .font(.title2.weight(.black))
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
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
          Text(positionText)
            .font(.caption.weight(.semibold))
            .foregroundStyle(SippedThemeColor.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Spacer(minLength: 0)
        Image(systemName: "line.3.horizontal")
          .frame(width: 20, height: 44, alignment: .top)
          .foregroundStyle(SippedThemeColor.secondaryText)
          .accessibilityHidden(true)
      }

      moveControls(for: brandID, displayName: displayName)

      Button(role: .destructive) {
        let result = editor.hiding(
          brandID,
          preferences: preferencesDraft,
          layout: layoutDraft
        )
        preferencesDraft = result.preferences
        layoutDraft = result.layout
      } label: {
        ViewThatFits(in: .horizontal) {
          Label("Hide from Fridge", systemImage: "eye.slash")
          Label("Hide", systemImage: "eye.slash")
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity)
      }
      .buttonStyle(.bordered)
      .accessibilityIdentifier("fridge.hide.\(brandID.rawValue)")
      .accessibilityHint("Keeps the brand enabled and preserves all saved data.")
    }
    .frame(maxWidth: .infinity, alignment: .topLeading)
    .padding(12)
    .sippedCardStyle(cornerRadius: 18)
    .draggable(FridgeDragItem(brandIDRaw: brandID.rawValue))
    .dropDestination(for: FridgeDragItem.self) { items, _ in
      guard let sourceRaw = items.first?.brandIDRaw else { return false }
      let updated = editor.moving(
        BrandID(rawValue: sourceRaw),
        to: brandID,
        preferences: preferencesDraft,
        layout: layoutDraft
      )
      guard updated != layoutDraft else { return false }
      layoutDraft = updated
      SippedHaptics.selection()
      return true
    } isTargeted: { _ in }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("fridge.brand.\(brandID.rawValue)")
    .accessibilityLabel(displayName)
    .accessibilityValue(positionText)

    return accessibleBrandCard(card, brandID: brandID)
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

  private func moveButton(
    _ brandID: BrandID,
    direction: FridgeMoveDirection,
    displayName: String
  ) -> some View {
    Button { move(brandID, direction) } label: {
      Label("Move \(direction.rawValue)", systemImage: direction.systemImage)
        .labelStyle(.iconOnly)
        .frame(maxWidth: .infinity)
        .frame(minHeight: 44)
    }
    .buttonStyle(.bordered)
    .accessibilityIdentifier("fridge.move.\(brandID.rawValue).\(direction.rawValue)")
    .accessibilityLabel("Move \(displayName) \(direction.rawValue)")
  }

  @ViewBuilder
  private func moveControls(for brandID: BrandID, displayName: String) -> some View {
    LazyVGrid(columns: moveControlColumns, spacing: 8) {
      if editingMode == .legacy {
        // Legacy mirrors its persisted two-bay shelf, so all four spatial moves remain available.
        moveButton(brandID, direction: .left, displayName: displayName)
        moveButton(brandID, direction: .right, displayName: displayName)
      }
      // By Brand, All Brands and List are ordered sequences; one-step Up/Down controls match their
      // rendered reading order and avoid implying shelf columns that those styles do not have.
      moveButton(brandID, direction: .up, displayName: displayName)
      moveButton(brandID, direction: .down, displayName: displayName)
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

private extension FridgeMoveDirection {
  var systemImage: String {
    switch self {
    case .left: "arrow.left"
    case .right: "arrow.right"
    case .up: "arrow.up"
    case .down: "arrow.down"
    }
  }
}
