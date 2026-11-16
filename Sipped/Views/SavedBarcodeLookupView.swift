import SwiftData
import SwiftUI

// A confirmed action is queued as values and delivered after this sheet dismisses. The Fridge
// revalidates it again before navigation or presenting the ordinary form.
struct SavedBarcodeHandoff {
  enum Action { case open, addAnother, associate, manual, collection, manageBrands, reviewedDraft }
  let action: Action
  let candidate: SavedBarcodeCandidate?
  let barcode: RetailBarcode?
  let scope: BrandScope
  let cataloguePacks: [BrandID: CataloguePack]
  var reviewedRequest: NewDrinkPresentationRequest? = nil
}

// Root retains only this transient handoff while Settings unmounts the Fridge. It is consumed on
// the next Fridge appearance and is never included in navigation restoration or persistence.
struct SavedBarcodeLookupResume {
  let barcode: RetailBarcode?
  let scope: BrandScope
}

struct SavedBarcodeLookupView: View {
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.dismiss) private var dismiss
  @Environment(\.modelContext) private var modelContext
  @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
  @EnvironmentObject private var preferencesController: BrandPreferencesController
  @Query private var cans: [Can]
  @Query private var families: [DrinkFamily]
  @Query private var variants: [PackagingVariant]
  @Query private var links: [PackagingVariantLink]
  @ObservedObject var derivedRecords: BrandCollectionDerivedRecords
  let onHandoff: (SavedBarcodeHandoff) -> Void
  let draftTarget: BarcodeDraftTarget?
  let startsWithScanner: Bool
  @State private var hasRequestedInitialScanner = false
  @State private var draftReview: BarcodeDraftProposal?
  @State private var reviewedRequest: NewDrinkPresentationRequest?
  @State private var input: String
  @State private var format: RetailBarcodeSymbology?
  @State private var barcode: RetailBarcode?
  @State private var scope: BrandScope
  @State private var candidates: [SavedBarcodeCandidate] = []
  @State private var matches: [SavedBarcodeCandidate] = []
  @State private var selectedID: BrandCollectionEntryID?
  @State private var associationSearch = ""
  @State private var associating = false
  @State private var loading = false
  @State private var hasResult = false
  @State private var errorMessage: String?
  @State private var packs: [BrandID: CataloguePack] = [:]
  @State private var catalogueWarnings: [BrandID: String] = [:]
  @State private var catalogueRetries: [BrandID] = []
  @State private var refresh = 0
  @State private var repository = SavedBarcodeLookupRepository()
  // A separate transient session owns explicit online requests; local lookup never starts one.
  @StateObject private var online = OpenFoodFactsLookupSession()
  // Camera selection is delivered after its sheet dismisses. This keeps code/symbology together
  // and prevents the input-field change handlers from resetting the submitted camera result.
  @State private var showingScanner = false
  @State private var capturedBarcode: RetailBarcode?
  @FocusState private var inputFocused: Bool

  init(derivedRecords: BrandCollectionDerivedRecords, initialBarcode: RetailBarcode? = nil,
    initialScope: BrandScope = .allEnabled, draftTarget: BarcodeDraftTarget? = nil,
    startsWithScanner: Bool = false, onHandoff: @escaping (SavedBarcodeHandoff) -> Void) {
    self.derivedRecords = derivedRecords
    self.onHandoff = onHandoff
    self.draftTarget = draftTarget
    self.startsWithScanner = startsWithScanner
    _input = State(initialValue: initialBarcode?.digits ?? "")
    _format = State(initialValue: initialBarcode?.digits.count == 8 ? initialBarcode?.symbology : nil)
    _barcode = State(initialValue: initialBarcode)
    _scope = State(initialValue: initialScope)
  }

  private var preferences: BrandPreferencesDocument { preferencesController.document }
  private var scopeName: String {
    scope.brandID.map { preferences.displayName(for: $0) } ?? "All enabled brands"
  }
  private var selected: SavedBarcodeCandidate? {
    (associating ? candidates : matches).first { $0.id == selectedID }
  }
  private var taskID: Int {
    var hash = Hasher()
    hash.combine(barcode); hash.combine(scope); hash.combine(refresh)
    for brand in preferences.orderedBrands {
      hash.combine(brand.id); hash.combine(brand.isEnabled)
    }
    hash.combine(derivedRecords.membershipRevision(cans: cans))
    hash.combine(derivedRecords.revision(for: scope, preferences: preferences))
    hash.combine(derivedRecords.packagingRevision(families: families, variants: variants, links: links))
    return hash.finalize()
  }

  var body: some View {
    NavigationStack {
      Form {
        Section("Barcode") {
          #if os(iOS) && !targetEnvironment(macCatalyst)
          Button("Scan with camera") { online.reset(); inputFocused = false; showingScanner = true }
            .foregroundStyle(SippedThemeColor.accentText)
            .accessibilityIdentifier("barcode-lookup.scan")
          #else
          if startsWithScanner {
            Text("Camera scanning is available on supported iPhone and iPad devices. Enter a barcode manually.")
              .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
          }
          #endif
          TextField("Printed barcode", text: $input,
            prompt: Text("Printed barcode").foregroundStyle(SippedThemeColor.secondaryText))
            .sippedPlainInputTraits()
            .focused($inputFocused)
            .submitLabel(.search)
            // Keep a stable spoken name when the placeholder is replaced by entered digits.
            .accessibilityLabel("Printed barcode")
            .accessibilityIdentifier("barcode-lookup.input")
            .onSubmit(submit)
          Picker("Printed format", selection: $format) {
            Text("Automatic").tag(nil as RetailBarcodeSymbology?)
            ForEach([RetailBarcodeSymbology.ean8, .upce], id: \.self) {
              Text($0.rawValue).tag(Optional($0))
            }
          }
          .pickerStyle(.menu)
          // Keep the chosen format short enough to read at accessibility sizes; the supported
          // lengths remain separate, wrapping guidance rather than a truncated menu value.
          Text("Automatic accepts 12, 13 or 14 digits. For eight digits, choose the printed EAN-8 or UPC-E format.")
            .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
          Button("Find saved drinks", action: submit)
            .foregroundStyle(SippedThemeColor.accentText)
            .accessibilityIdentifier("barcode-lookup.submit")
        }
        // Form rows paint their own opaque platform surface unless each section opts into the
        // inherited Sipped palette. Apply it to input, result and recovery sections alike.
        .listRowBackground(SippedThemeColor.elevatedCard)
        Section {
          Picker("Search scope", selection: $scope) {
            Text("All enabled brands").tag(BrandScope.allEnabled)
            ForEach(preferences.orderedBrands.filter(\.isEnabled)) { brand in
              Text(preferences.displayName(for: brand.id)).tag(BrandScope.brand(brand.id))
            }
          }
          .pickerStyle(.menu)
          .accessibilityIdentifier("barcode-lookup.scope-picker")
          Text("Searching \(scopeName). Collection filters and hidden Fridge brands do not limit this lookup.")
            .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
            .accessibilityIdentifier("barcode-lookup.scope")
        }
        .listRowBackground(SippedThemeColor.elevatedCard)
        if let errorMessage {
          Section {
            Text(errorMessage).foregroundStyle(SippedThemeColor.primaryText)
              .accessibilityIdentifier("barcode-lookup.error")
            // Invalid input has no lookup to retry; keep recovery beside the editable digits.
            if barcode != nil {
              Button("Refresh results") { refresh += 1 }
                .foregroundStyle(SippedThemeColor.accentText)
            }
          }
          .listRowBackground(SippedThemeColor.elevatedCard)
        }
        if loading {
          Section { ProgressView("Finding saved drinks…") }
            .listRowBackground(SippedThemeColor.elevatedCard)
        } else if hasResult {
          resultSections
        }
        if !catalogueWarnings.isEmpty {
          Section("Catalogue unavailable") {
            Text("Saved manual codes were checked. Some catalogue codes could not be loaded; retry before treating this as a complete lookup.")
            Button("Retry lookup") { catalogueRetries = Array(catalogueWarnings.keys); refresh += 1 }
              .foregroundStyle(SippedThemeColor.accentText)
          }
          .listRowBackground(SippedThemeColor.elevatedCard)
        }
        Section {
          Button(draftTarget == nil ? "Continue manually" : "Review barcode only") {
            if draftTarget != nil, let barcode { draftReview = BarcodeDraftProposal(barcode: barcode) }
            else if draftTarget == nil { handoff(.manual) }
          }
          .foregroundStyle(SippedThemeColor.accentText)
          .disabled(draftTarget != nil && barcode == nil)
            .accessibilityIdentifier("barcode-lookup.manual")
        }
        .listRowBackground(SippedThemeColor.elevatedCard)
        if draftTarget == nil, NewDrinkBrandPolicy.eligibleBrands(in: preferences).isEmpty {
          Section("Add a brand first") {
            Text("An enabled brand is needed to prepare a new drink.")
            Button("Manage Brands") { handoff(.manageBrands) }
              .foregroundStyle(SippedThemeColor.accentText)
          }
          .listRowBackground(SippedThemeColor.elevatedCard)
        }
      }
      // Keep content semantic while action labels explicitly retain their readable accent tint.
      .foregroundStyle(SippedThemeColor.primaryText)
      .scrollContentBackground(.hidden)
      .scrollDismissesKeyboard(.interactively)
      .sippedScreenBackground()
      .navigationTitle(associating ? "Associate barcode" : "Find by barcode")
      .sippedInlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      }
    }
    .sippedThemeTint()
    .sippedThemeResponsive()
    #if os(iOS) && !targetEnvironment(macCatalyst)
    .sheet(isPresented: $showingScanner, onDismiss: applyCameraSelection) {
      BarcodeScannerView { capturedBarcode = $0 }
    }
    #endif
    .sheet(item: $draftReview, onDismiss: completeDraftReview) { proposal in
      BarcodeDraftReviewView(proposal: proposal, target: draftTarget) { reviewedRequest = $0 }
    }
    .task(id: taskID) { await lookup() }
    .task(id: scenePhase) {
      #if os(iOS) && !targetEnvironment(macCatalyst)
      guard startsWithScanner, !hasRequestedInitialScanner, scenePhase == .active else { return }
      // The ordinary lookup mounts first; only its foreground presentation opens the scanner.
      // Returning from permission/background changes does not automatically restart the camera.
      hasRequestedInitialScanner = true
      showingScanner = true
      #endif
    }
    .onChange(of: input) { _, _ in resetInput() }
    .onChange(of: format) { _, _ in resetInput() }
    .onChange(of: scope) { _, _ in selectedID = nil }
    // Local identity/scope changes invalidate any provider result tied to the previous request.
    .onChange(of: taskID) { _, _ in online.reset() }
    .onDisappear { online.reset() }
  }

  @ViewBuilder private var resultSections: some View {
    if let barcode {
      Section {
        Text(barcode.digits).monospaced().textSelection(.enabled)
        Text("\(barcode.symbology?.rawValue ?? "") · \(scopeName)").font(.caption)
      }
      .listRowBackground(SippedThemeColor.elevatedCard)
    }
    if associating {
      Section("Choose an existing drink") {
        TextField("Search saved drinks", text: $associationSearch,
          prompt: Text("Search saved drinks").foregroundStyle(SippedThemeColor.secondaryText))
          .accessibilityIdentifier("barcode-lookup.association-search")
        ForEach(SavedBarcodeLookupPolicy.associationCandidates(candidates, query: associationSearch,
          preferences: preferences)) { candidate in
          candidateRow(candidate)
        }
        if candidates.isEmpty { Text("No saved drinks in \(scopeName).") }
        Button("Back to lookup") { associating = false; selectedID = nil }
          .foregroundStyle(SippedThemeColor.accentText)
      }
      .listRowBackground(SippedThemeColor.elevatedCard)
    } else if matches.isEmpty {
      Section("No saved match in \(scopeName)") {
        if draftTarget == nil {
          Button("Associate with an existing drink") { online.reset(); associating = true; selectedID = nil }
            .foregroundStyle(SippedThemeColor.accentText)
            .accessibilityIdentifier("barcode-lookup.associate")
        }
        if let barcode {
          Text("Online lookup sends this public barcode to Open Food Facts. Your collection, notes, photos and drinking history are not sent.")
            .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
          Button(online.phase == .idle ? "Look up online" : "Try online lookup again") { online.start(barcode) }
            .foregroundStyle(SippedThemeColor.accentText)
            .disabled(online.phase == .loading)
            .accessibilityIdentifier("barcode-online.lookup")
          if online.phase == .loading {
            ProgressView("Looking up product…").accessibilityIdentifier("barcode-online.loading")
            Button("Cancel online lookup") { online.reset() }
              .foregroundStyle(SippedThemeColor.accentText)
              .accessibilityIdentifier("barcode-online.cancel")
          } else if case .result(let result) = online.phase {
            OpenFoodFactsResultView(outcome: result)
            if case .found(let product) = result {
              Button("Review suggested drink") { draftReview = BarcodeDraftProposal(barcode: barcode, product: product) }
                .foregroundStyle(SippedThemeColor.accentText)
                .accessibilityIdentifier("barcode-online.review")
            }
          }
        }
      }
      .listRowBackground(SippedThemeColor.elevatedCard)
    } else {
      Section(matches.count == 1 ? "Saved match" : "\(matches.count) saved matches — choose a can") {
        ForEach(matches) { candidateRow($0) }
      }
      .listRowBackground(SippedThemeColor.elevatedCard)
    }
    if scope != .allEnabled {
      Section {
        Button("Search all enabled brands") { scope = .allEnabled }
          .foregroundStyle(SippedThemeColor.accentText)
      }
      .listRowBackground(SippedThemeColor.elevatedCard)
    }
    if let selected {
      Section("Selected drink") {
        candidateDetails(selected)
        if draftTarget != nil {
          Text("Only name, size and barcode are proposed. This editor keeps its own brand and personal fields.")
          Button("Review product details") {
            if let barcode { draftReview = BarcodeDraftProposal(barcode: barcode, candidate: selected) }
          }
          .foregroundStyle(SippedThemeColor.accentText)
          .accessibilityIdentifier("barcode-lookup.review-details")
        } else if !selected.canAct {
          Text(SavedBarcodeLookupError.ambiguousIdentity.localizedDescription)
          Button("Open brand collection") { handoff(.collection, candidate: selected) }
            .foregroundStyle(SippedThemeColor.accentText)
        } else if associating {
          Text("The barcode will be staged in this drink’s editor. Only Save attaches it.")
          Button("Review association") { handoff(.associate, candidate: selected) }
            .foregroundStyle(SippedThemeColor.accentText)
            .accessibilityIdentifier("barcode-lookup.review-association")
        } else {
          Button("Open saved drink") { handoff(.open, candidate: selected) }
            .foregroundStyle(SippedThemeColor.accentText)
            .accessibilityIdentifier("barcode-lookup.open")
          Button("Add another") { handoff(.addAnother, candidate: selected) }
            .foregroundStyle(SippedThemeColor.accentText)
            .accessibilityIdentifier("barcode-lookup.add-another")
        }
      }
      .listRowBackground(SippedThemeColor.elevatedCard)
    }
  }

  private func candidateRow(_ candidate: SavedBarcodeCandidate) -> some View {
    Button {
      selectedID = candidate.id
    } label: {
      HStack {
        candidateDetails(candidate)
        Spacer()
        if selectedID == candidate.id { Image(systemName: "checkmark").accessibilityLabel("Selected") }
      }
      .frame(minHeight: 44, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("barcode-lookup.record.\(candidate.entry.record?.backupID.uuidString ?? "")")
  }

  private func candidateDetails(_ candidate: SavedBarcodeCandidate) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(candidate.entry.displayName).font(.headline)
      Text(preferences.displayName(for: candidate.entry.brandID)).font(.subheadline)
      if let record = candidate.entry.record {
        if record.sizeMillilitres > 0 { Text("\(record.sizeMillilitres) ml").font(.caption) }
        if let label = record.packagingVariantLabel { Text(label).font(.caption) }
        // Preserved Wishlist records remain discoverable without exposing a disabled feature label.
        if record.status != .wishlist || wishlistFeaturesEnabled { Text(record.status.rawValue).font(.caption) }
        Text(record.dateAdded, style: .date).font(.caption)
      }
    }
    .foregroundStyle(SippedThemeColor.primaryText)
  }

  private func applyCameraSelection() {
    guard let captured = capturedBarcode else { return }
    capturedBarcode = nil
    online.reset()
    // Keep the typed field unchanged: a separate authoritative value carries the scanned format
    // into exact lookup, avoiding onChange races and eight-digit format inference.
    barcode = captured
    errorMessage = nil; selectedID = nil; associating = false; refresh += 1
  }

  private func resetInput() {
    online.reset()
    barcode = nil; hasResult = false; loading = false
    selectedID = nil; associating = false; errorMessage = nil; catalogueWarnings = [:]
  }

  private func submit() {
    // Submission reveals results or validation feedback instead of leaving them behind the keyboard.
    inputFocused = false
    online.reset()
    do {
      barcode = try SavedBarcodeLookupPolicy.barcode(input, symbology: format)
      errorMessage = nil; selectedID = nil; associating = false; refresh += 1
    } catch { errorMessage = error.localizedDescription; barcode = nil; hasResult = false }
  }

  @MainActor private func lookup() async {
    online.reset()
    guard let barcode else { return }
    loading = true; hasResult = false; selectedID = nil; errorMessage = nil
    do {
      let requestedScope = scope
      let requestedPreferences = preferences
      try SavedBarcodeLookupPolicy.validateScope(requestedScope, preferences: requestedPreferences)
      let retryBrands = catalogueRetries
      catalogueRetries = []
      for brandID in retryBrands { await CatalogueRepository.shared.invalidate(brandID) }
      let load = await CatalogueRepository.shared.load(scope: requestedScope, preferences: requestedPreferences)
      try Task.checkCancellation()
      let scoped = cans.filter { requestedScope.includes(brandID: $0.resolvedBrandID, preferences: requestedPreferences) }
      let revisions = Dictionary(scoped.map { ($0.persistentModelID, $0.revision) }, uniquingKeysWith: { first, _ in first })
      guard let capture = await derivedRecords.capture(cans: scoped,
        allRecordIDs: Set(cans.map(\.persistentModelID)), photoRecordIDs: nil) else {
        if Task.isCancelled { throw CancellationError() }
        throw SavedBarcodeLookupError.interrupted
      }
      let snapshots = BrandCollectionPackagingProjection.apply(to: capture.records,
        families: families, variants: variants, links: links)
      let records = snapshots.map { SavedBarcodeRecord(snapshot: $0,
        revision: $0.persistentModelID.flatMap { revisions[$0] } ?? 0) }
      let found = try await repository.matches(barcode: barcode, scope: requestedScope,
        preferences: requestedPreferences, records: records, cataloguePacks: load.packsByBrand)
      let choices = try SavedBarcodeLookupPolicy.candidates(scope: requestedScope, preferences: requestedPreferences,
        records: records, cataloguePacks: load.packsByBrand)
      try Task.checkCancellation()
      packs = load.packsByBrand; catalogueWarnings = load.errorsByBrand
      matches = found; candidates = choices; hasResult = true; loading = false
    } catch is CancellationError {
      // A replaced/dismissed request cannot publish an empty result or reopen a sheet.
    } catch {
      guard !Task.isCancelled else { return }
      loading = false; errorMessage = error.localizedDescription
    }
  }

  private func completeDraftReview() {
    // Deliver after the child closes, then let the parent wait for this lookup's dismissal. This
    // prevents competing sheet presentations and leaves Cancel entirely free of editor mutations.
    guard let request = reviewedRequest else { return }
    reviewedRequest = nil
    onHandoff(SavedBarcodeHandoff(action: .reviewedDraft, candidate: nil, barcode: barcode,
      scope: scope, cataloguePacks: packs, reviewedRequest: request))
    dismiss()
  }

  private func handoff(_ action: SavedBarcodeHandoff.Action, candidate: SavedBarcodeCandidate? = nil) {
    do {
      if let candidate, action != .collection {
        _ = try SavedBarcodeLiveRecords.resolve(candidate, in: modelContext, scope: scope,
          preferences: preferences, cataloguePacks: packs, barcode: associating ? nil : barcode)
      }
      if action == .manual, NewDrinkBrandPolicy.eligibleBrands(in: preferences).isEmpty {
        throw SavedBarcodeLookupError.unavailableScope
      }
      if action == .addAnother, let candidate,
        NewDrinkBrandPolicy.request(for: .brand(candidate.entry.brandID), preferences: preferences) == nil {
        throw SavedBarcodeLookupError.unavailableScope
      }
      onHandoff(SavedBarcodeHandoff(action: action, candidate: candidate, barcode: barcode,
        scope: scope, cataloguePacks: packs))
      dismiss()
    } catch { errorMessage = error.localizedDescription }
  }
}
