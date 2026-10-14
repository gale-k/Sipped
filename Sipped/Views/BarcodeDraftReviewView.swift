import SwiftUI

// The review returns accepted scalars, never a placeholder Can. An existing form locks its
// stable brand and asks explicitly before replacing a nonempty name or an existing size.
struct BarcodeDraftReviewView: View {
  @Environment(\.dismiss) private var dismiss
  @EnvironmentObject private var preferences: BrandPreferencesController
  let proposal: BarcodeDraftProposal
  let target: BarcodeDraftTarget?
  let onAccept: (NewDrinkPresentationRequest) -> Void
  @State private var name: String
  @State private var sizeText: String
  @State private var useName: Bool
  @State private var useSize: Bool
  @State private var useBarcode = true
  @State private var brandID: BrandID?
  @State private var addingBrand = false
  @State private var nutritionSource: Int?
  @State private var nutritionChoices: Set<NutritionMetric> = []
  @FocusState private var focusedField: Field?
  private enum Field: Hashable { case name, size }

  init(proposal: BarcodeDraftProposal, target: BarcodeDraftTarget? = nil,
    onAccept: @escaping (NewDrinkPresentationRequest) -> Void) {
    self.proposal = proposal; self.target = target; self.onAccept = onAccept
    _name = State(initialValue: proposal.name ?? "")
    _sizeText = State(initialValue: proposal.sizeMillilitres.map(String.init) ?? "")
    _useName = State(initialValue: BarcodeDrinkDraftPolicy.defaultsToSuggestedName(
      proposal.name, current: target?.name))
    _useSize = State(initialValue: proposal.sizeMillilitres != nil && target == nil)
    _brandID = State(initialValue: target?.brandID)
  }

  private var eligible: [BrandPreference] {
    NewDrinkBrandPolicy.eligibleBrands(in: preferences.document)
  }
  private var invalidSize: Bool {
    useSize && BarcodeDrinkDraftPolicy.confirmedSize(sizeText) == nil
  }
  private var canAccept: Bool {
    guard let brandID else { return false }
    let brandAllowed = target != nil || eligible.contains { $0.id == brandID }
    let hasAcceptedName = useName && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    return brandAllowed && !invalidSize && acceptedNutrition.count == nutritionChoices.count
      && (useBarcode || useSize || hasAcceptedName)
  }

  private var confirmedNutritionSize: Int? {
    useSize ? BarcodeDrinkDraftPolicy.confirmedSize(sizeText) : nil
  }
  private var acceptedNutrition: [BarcodeNutritionSuggestion] {
    NutritionMetric.allCases.filter { nutritionChoices.contains($0) }.compactMap {
      BarcodeNutritionMapper.preview(sets: proposal.nutrition, selectedSet: nutritionSource,
        confirmedSize: confirmedNutritionSize, metric: $0).suggestion
    }
  }

  var body: some View {
    NavigationStack {
      Form {
        Section("Source") {
          BarcodeDraftSourceView(source: proposal.source)
          Text("Check the label, market and package. Suggestions may be incomplete. No drink is saved until you choose Save in the drink editor.")
            .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
        }
        .listRowBackground(SippedThemeColor.elevatedCard)
        Section("Brand") {
          if let target {
            Text(preferences.document.displayName(for: target.brandID))
            Text("Keeps this editor’s brand. Change it in the drink editor if that entry point permits it.")
              .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
          } else {
            Picker("Choose brand", selection: $brandID) {
              Text("Choose a brand").tag(nil as BrandID?)
              ForEach(eligible) { brand in
                Text(preferences.document.displayName(for: brand.id)).tag(Optional(brand.id))
              }
            }
            .accessibilityIdentifier("barcode-draft.brand")
            Text("The brand printed on a product record is a suggestion. Select your saved brand explicitly.")
              .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
            Button("Add Brand") {
              // End the suspended field's input session before presenting the brand editor;
              // returning must not jump back to a focused size field or reopen its keyboard.
              focusedField = nil
              addingBrand = true
            }
              .disabled(preferences.loadErrorMessage != nil)
              .accessibilityIdentifier("barcode-draft.add-brand")
            Text("Saving a new brand keeps it in Settings, even if you later cancel this drink.")
              .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
          }
        }
        .listRowBackground(SippedThemeColor.elevatedCard)
        Section("Name") {
          if let target { Text("Current name: \(target.name.isEmpty ? "Not entered" : target.name)") }
          TextField("Suggested drink name", text: $name)
            .sippedNameInputTraits().accessibilityIdentifier("barcode-draft.name")
            .focused($focusedField, equals: .name)
          if proposal.name == nil { Text("No name supplied. Enter one here or in the drink editor.").font(.caption) }
          Toggle("Use this name", isOn: $useName).accessibilityIdentifier("barcode-draft.use-name")
        }
        .listRowBackground(SippedThemeColor.elevatedCard)
        Section("Single can size") {
          if let current = target?.sizeMillilitres { Text("Current size: \(current) ml") }
          TextField("Confirmed can size in ml", text: $sizeText)
            .sippedNumericInputTraits()
            #if os(iOS)
            .keyboardType(.numberPad)
            #endif
            .accessibilityIdentifier("barcode-draft.size")
            .focused($focusedField, equals: .size)
          Toggle("Use this size", isOn: $useSize).accessibilityIdentifier("barcode-draft.use-size")
          Text("Enter one can’s size from its label, not the total for a multipack. Leaving this off keeps the editor’s current size or ordinary default; check it before saving.")
            .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
          if invalidSize { Text("Enter a whole number greater than zero.").foregroundStyle(SippedThemeColor.danger) }
        }
        .listRowBackground(SippedThemeColor.elevatedCard)
        if proposal.source.url != nil {
          BarcodeNutritionReviewSection(sets: proposal.nutrition, confirmedSize: confirmedNutritionSize,
            target: target, selectedSet: $nutritionSource, selectedMetrics: $nutritionChoices)
        }
        Section("Barcode") {
          Text(proposal.barcode.digits).monospaced()
          if let format = proposal.barcode.symbology { Text(format.rawValue).font(.caption) }
          Toggle("Add this barcode", isOn: $useBarcode).accessibilityIdentifier("barcode-draft.use-barcode")
          Text("Existing manual barcodes are kept. You can remove codes explicitly in Advanced Metadata.")
            .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
        }
        .listRowBackground(SippedThemeColor.elevatedCard)
        Section {
          Text("Ratings, notes, photos, favourites and drinking history are never copied. Choose Edition, flavour and packaging explicitly in the drink editor. Only nutrition values you explicitly select are applied.")
            .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
        }
        .listRowBackground(SippedThemeColor.elevatedCard)
      }
      .foregroundStyle(SippedThemeColor.primaryText)
      .scrollContentBackground(.hidden).scrollDismissesKeyboard(.interactively)
      .sippedScreenBackground()
      // The review remains a detached draft; a compact title fits beside both native actions.
      .navigationTitle("Review drink").sippedInlineNavigationTitle()
      .sippedNavBarStyle()
      // Recalculation never inherits a previous checkbox approval for a different total.
      .onChange(of: sizeText) { nutritionChoices.removeAll() }
      .onChange(of: useSize) { nutritionChoices.removeAll() }
      .onChange(of: nutritionSource) { nutritionChoices.removeAll() }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          // Compact visible actions leave room for the review title at accessibility sizes;
          // VoiceOver retains the full distinction between preparing a draft and applying choices.
          Button(target == nil ? "Prepare" : "Apply", action: accept)
            .accessibilityLabel(target == nil ? "Prepare draft" : "Apply choices")
            .disabled(!canAccept).accessibilityIdentifier("barcode-draft.accept")
        }
      }
      .sheet(isPresented: $addingBrand) {
        BrandEditorView(title: "Add Brand", initialDraft: UserBrandDraft()) { draft in
          // Persist only the independently confirmed brand through the normal verified controller
          // transaction. The suspended review's edited name, size and barcode never leave State.
          let source = preferences.document
          var updated = source
          let createdID = try updated.addBrand(draft)
          try preferences.commit(updated, expectedSource: source)
          brandID = draft.isEnabled ? createdID : nil
        }
      }
    }
    .sippedThemeTint().sippedThemeResponsive()
  }

  private func accept() {
    guard canAccept, let brandID else { return }
    focusedField = nil
    let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
    let values = DrinkDraftInitialValues(name: useName && !trimmedName.isEmpty ? trimmedName : nil,
      sizeMillilitres: useSize ? BarcodeDrinkDraftPolicy.confirmedSize(sizeText) : nil,
      barcode: useBarcode ? proposal.barcode : nil, source: proposal.source, nutrition: acceptedNutrition)
    onAccept(NewDrinkPresentationRequest(brandID: brandID,
      selectableBrandIDs: target == nil ? eligible.map(\.id) : [brandID], initialValues: values))
    dismiss()
  }
}

// Attribution stays visible in the normal editor after the transient provider result is gone.
struct BarcodeDraftSourceView: View {
  let source: BarcodeDraftSource
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Suggestions from \(source.title)").font(.subheadline.weight(.semibold))
        .accessibilityIdentifier("can-form.barcode-source")
      if let brand = source.brandText { Text("Brand on record: \(brand)") }
      else if source.url != nil { Text("Brand on record unavailable").font(.caption) }
      if let package = source.packageText { Text("Package: \(package)") }
      else if source.url != nil { Text("Package quantity unavailable").font(.caption) }
      if let url = source.url {
        Link("Open product page", destination: url)
        Link("Data from Open Food Facts · ODbL", destination: URL(string: "https://world.openfoodfacts.org/data")!)
      }
    }
    .foregroundStyle(SippedThemeColor.primaryText)
  }
}
