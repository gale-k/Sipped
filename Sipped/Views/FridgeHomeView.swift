import SwiftData
import SwiftUI

struct FridgeHomeView: View {
  @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
  @EnvironmentObject private var fridgeLayoutController: FridgeLayoutController
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.sippedAccessibilityOverride) private var accessibilityOverride
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
  @Environment(\.modelContext) private var modelContext
  @Query private var cans: [Can]
  @Query private var expeditionPacks: [ExpeditionPack]
  @Query private var expeditionAssociations: [GlobalDrinkAssociation]
  @AppStorage(FridgeHomePresentation.storageKey) private var presentationRaw =
    FridgeHomePresentation.defaultValue.rawValue
  @AppStorage(FridgeHomeStyle.storageKey) private var fridgeHomeStyleRaw =
    FridgeHomeStyle.defaultValue.rawValue
  @Binding var navigationPath: [AppRoute]
  @Binding var pendingBarcodeManagementResume: SavedBarcodeLookupResume?
  @State private var visibleRecordOrder: [PersistentIdentifier] = []
  @State private var trackingSelectionHint: TrackingRouteSelectionHint?
  @State private var canLogRequest: NewDrinkPresentationRequest?
  @State private var showingMissingLogBrandAlert = false
  @State private var saveToast: SaveToastPayload?
  @State private var showingBarcodeLookup = false
  @State private var barcodeHandoff: SavedBarcodeHandoff?
  @State private var barcodeForm: BarcodeFormPresentation?
  @State private var barcodeError: String?
  @State private var resumeBarcode: RetailBarcode?
  @State private var resumeBarcodeScope: BrandScope = .allEnabled
  // Root owns this container-scoped cache so launch can prepare it before restoring navigation.
  @ObservedObject var collectionDerivedRecords: BrandCollectionDerivedRecords

  let activeScope: BrandScope
  let selectScope: (BrandScope) -> Void
  let manageBrands: () -> Void
  let openTimeline: () -> Void
  let openRandom: () -> Void
  var openSmartShelf: (UUID) -> Void = { _ in }
  var smartShelfInvocationID: UUID? = nil
  var scanBarcodeRequestID: UUID? = nil
  var scanBarcodeDidFinish: () -> Void = {}
  @State private var handledScanBarcodeRequestID: UUID?
  @State private var startsBarcodeScanner = false

  @StateObject private var snapshotCache = FridgeHomeSnapshotCache()

  private var snapshot: FridgeHomeSnapshot {
    snapshotCache.snapshot(cans: cans, preferences: brandPreferencesController.document,
      layout: fridgeLayoutController.document)
  }

  private var usesAccessibleList: Bool {
    FridgeHomePresentation.resolve(presentationRaw) == .list || dynamicTypeSize.isAccessibilitySize
  }

  private var brandContent: AnyView {
    // The visual fridge has a deep glass/grid type while accessibility sizes use a semantic list.
    // Erasing this one interchangeable slot keeps the NavigationStack root's registered type stable
    // without hiding or prebuilding either presentation.
    if snapshot.brands.isEmpty {
      return AnyView(noVisibleBrands)
    }
    if usesAccessibleList {
      return AnyView(accessibleBrandList)
    }
    switch FridgeHomeStyle.resolve(fridgeHomeStyleRaw) {
    case .legacy: return AnyView(fridge)
    case .display: return AnyView(displayFridge)
    case .allBrands: return AnyView(allBrandsDisplayFridge)
    }
  }

  var body: some View {
    NavigationStack(path: $navigationPath) {
      ZStack {
        SippedThemeBackground()
        ScrollView {
          VStack(spacing: SippedPrimaryContentLayout.sectionSpacing) {
            homeIntroduction
            quickActions
            PinnedSmartShelvesView(open: openSmartShelf)
            brandContent
          }
          .sippedPrimaryContentLayout(topPadding: 8)
        }
      }
      .navigationTitle("Your fridge")
      .sippedInlineNavigationTitle()
      .toolbar {
        // Reuse the same explicit principal-title typography as Settings so the two root tabs
        // remain the same visible size instead of relying on platform-specific title rendering.
        ToolbarItem(placement: .principal) {
          SippedNavigationTitle(title: "Your fridge")
        }
      }
      .navigationDestination(for: AppRoute.self) { route in
        // Registration returns one concrete view type. The route switch lives inside that view and
        // is therefore evaluated only after a push, rather than while the root stack first mounts.
        FridgeRouteDestinationView(
          route: route,
          smartShelfInvocationID: smartShelfInvocationID,
          navigationPath: $navigationPath,
          activeScope: activeScope,
          selectScope: selectScope,
          manageBrands: manageBrands,
          cans: cans,
          expeditionPacks: expeditionPacks,
          expeditionAssociations: expeditionAssociations,
          trackingSelectionHint: trackingSelectionHint,
          canNavigationPath: canNavigationPath,
          routeBrandIsAvailable: routeBrandIsAvailable,
          detailCans: detailCans,
          openTrackedDrink: openTrackedDrink,
          presentEditor: presentDetailEditor,
          reportVisibleRecordOrder: { visibleRecordOrder = $0 },
          collectionDerivedRecords: collectionDerivedRecords
        )
      }
      .sippedNavBarStyle()
    }
    .sippedThemeTint()
    .sippedThemeResponsive()
    .alert("Add a brand first", isPresented: $showingMissingLogBrandAlert) {
      Button("Manage Brands", action: manageBrands)
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("Sipped needs a brand before it can log a new can.")
    }
    .sheet(item: $canLogRequest) { request in
      // The request captures the initial brand before the form opens. Only the explicit Fridge
      // picker below can change it; later navigation changes cannot move the saved record.
      CanFormView(
        trackingContext: TrackingRecordContext(brandID: request.brandID),
        selectableBrandIDs: request.selectableBrandIDs,
        initialValues: request.initialValues,
        allowsBrandCreation: true,
        onSave: { saveToast = $0 }
      )
    }
    .saveToast($saveToast)
    .sheet(isPresented: $showingBarcodeLookup, onDismiss: completeBarcodeHandoff) {
      SavedBarcodeLookupView(derivedRecords: collectionDerivedRecords, initialBarcode: resumeBarcode,
        initialScope: resumeBarcodeScope, startsWithScanner: startsBarcodeScanner) {
        barcodeHandoff = $0
      }
    }
    .sheet(item: $barcodeForm) { request in
      CanFormView(can: request.can, trackingContext: request.context,
        selectableBrandIDs: request.selectableBrandIDs, barcodeAttachment: request.barcode,
        barcodeAssociationTarget: request.target, initialValues: request.initialValues,
        allowsBrandCreation: request.allowsBrandCreation, onSave: { saveToast = $0 },
        onSaveCompletion: { _ in request.afterSave?() },
        onDelete: {
          // Preserve detail's local Delete behavior using the captured value route, never the
          // invalidated model. A remote-conflict discard does not invoke this local Delete hook.
          if let route = request.detailRoute, navigationPath.last == route {
            navigationPath.removeLast()
          }
        }, onDeletePreparation: detailDeletionPreparation(for: request))
    }
    .alert("Barcode destination changed", isPresented: Binding(
      get: { barcodeError != nil }, set: { if !$0 { barcodeError = nil } }
    )) {
      Button("Return to lookup") { showingBarcodeLookup = true }
      Button("Cancel", role: .cancel) { resumeBarcode = nil }
    } message: { Text(barcodeError ?? "Select the drink again.") }
    .onAppear {
      // Brand management is an explicit detour. Retain its code only in this live Fridge session.
      if let resume = pendingBarcodeManagementResume {
        pendingBarcodeManagementResume = nil
        resumeBarcode = resume.barcode
        resumeBarcodeScope = resume.scope
        showingBarcodeLookup = true
      }
    }
    .task(id: scanBarcodeRequestID) {
      guard let id = scanBarcodeRequestID, handledScanBarcodeRequestID != id else { return }
      handledScanBarcodeRequestID = id
      resumeBarcode = nil
      resumeBarcodeScope = .allEnabled
      barcodeHandoff = nil
      startsBarcodeScanner = true
      showingBarcodeLookup = true
    }
    // Retain the invocation across lookup dismissal until its staged handoff becomes a form or
    // recovery alert. Otherwise another queued action could claim the gap between those sheets.
    .onChange(of: showingBarcodeLookup || barcodeHandoff != nil || barcodeForm != nil
      || barcodeError != nil || canLogRequest != nil) { _, isPresented in
      if !isPresented {
        startsBarcodeScanner = false
        if scanBarcodeRequestID != nil { scanBarcodeDidFinish() }
      }
    }
  }

  private func openBrand(_ brandID: BrandID) {
    SippedHaptics.selection()
    // Begin the interval at the user action, before NavigationStack constructs the destination.
    CollectionPerformanceTrace.beginTransition(scope: .brand(brandID))
    selectScope(.brand(brandID))
  }

  private var canNavigationPath: Binding<[Can]> {
    CanNavigationPathBindingAdapter.binding(
      appRoutes: $navigationPath,
      resolveCan: { brandID, backupID in
        uniqueTrackingRecord(
          brandID: brandID,
          backupID: backupID,
          selectionHint: trackingSelectionHint,
          in: cans
        )
      },
      didSetCanPath: { newPath in
        // Duplicate-record identity remains local to the live stack while the durable route is
        // replaced atomically by the shared adapter.
        trackingSelectionHint = newPath.last.map(TrackingRouteSelectionHint.init(can:))
      }
    )
  }

  private func detailCans(for brandID: BrandID) -> [Can] {
    // Store-local ordering keeps every visible legacy duplicate individually navigable for every
    // brand without changing the durable backup IDs used by imports, expeditions and saved routes.
    return uniqueTrackingRecords(
      brandID: brandID,
      preferredPersistentIDOrder: visibleRecordOrder,
      in: cans
    )
  }

  private func openTrackedDrink(_ can: Can) {
    // The hint distinguishes duplicate legacy IDs only for this live stack. Persisted navigation
    // remains value-only and therefore continues to fail closed if identity is ambiguous.
    SippedTransitionPerformance.begin(.detailPush)
    trackingSelectionHint = TrackingRouteSelectionHint(can: can)
    navigationPath.append(
      .drink(brandID: can.resolvedBrandID, backupID: can.backupID)
    )
  }

  private func routeBrandIsAvailable(_ brandID: BrandID) -> Bool {
    activeScope.includes(
      brandID: brandID,
      preferences: brandPreferencesController.document
    )
  }

  private var homeIntroduction: some View {
    // The navigation bar owns the screen title, leaving this line to explain the fridge without
    // repeating a second large heading and consuming the first screenful.
    Text("Pick a brand to open its collection.")
      .font(.subheadline)
      .foregroundStyle(SippedThemeColor.secondaryText)
      .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var quickActions: some View {
    Group {
      if dynamicTypeSize.isAccessibilitySize {
        // Accessibility sizes reflow instead of shrinking labels, preserving the same logical order
        // and full text exposed by the ordinary horizontal magnet row.
        VStack(spacing: 6) {
          quickActionButtons
        }
      } else {
        // A fixed number of flexible columns divides the whole width equally. An adaptive grid
        // can reserve unused columns on wider screens and leave the four actions bunched together.
        let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: 6),
          count: dynamicTypeSize >= .xxLarge ? 2 : 4)
        LazyVGrid(columns: columns, spacing: 6) {
          quickActionButtons
        }
      }
    }
    .frame(maxWidth: .infinity)
    .accessibilityElement(children: .contain)
  }

  @ViewBuilder private var quickActionButtons: some View {
    FridgeQuickAction(
      title: "Log",
      systemImage: "plus.circle.fill",
      accessibilityLabel: "Log a new can",
      accessibilityHint: "Opens the new can form",
      action: beginLoggingCan
    )
    FridgeQuickAction(
      title: "Barcode",
      systemImage: "barcode",
      accessibilityLabel: "Find a saved drink by barcode",
      accessibilityHint: "Enter a printed barcode to find saved drinks offline",
      action: {
        startsBarcodeScanner = false
        resumeBarcode = nil
        resumeBarcodeScope = .allEnabled
        barcodeHandoff = nil
        showingBarcodeLookup = true
      }
    )
    FridgeQuickAction(
      title: "Timeline",
      systemImage: "calendar.badge.clock",
      accessibilityLabel: "Open timeline",
      accessibilityHint: "Shows your existing drink log timeline",
      action: openTimeline
    )
    FridgeQuickAction(
      title: "Random",
      systemImage: "shuffle",
      accessibilityLabel: "Choose a random drink",
      accessibilityHint: "Selects a drink using your random selection settings",
      action: openRandom
    )
  }

  private func beginLoggingCan() {
    guard let request = NewDrinkBrandPolicy.request(
      forFridgeScope: activeScope,
      preferences: brandPreferencesController.document
    ) else {
      showingMissingLogBrandAlert = true
      return
    }
    // The shared policy preserves the existing active-brand preference and picker order while the
    // widget route can apply the stricter configured-scope variant of the same eligibility rules.
    canLogRequest = request
  }

  private func completeBarcodeHandoff() {
    guard let handoff = barcodeHandoff else { resumeBarcode = nil; return }
    barcodeHandoff = nil
    resumeBarcode = handoff.barcode
    // Recovery retains the explicitly chosen scope instead of silently broadening a failed action.
    resumeBarcodeScope = handoff.scope
    do {
      let preferences = brandPreferencesController.document
      switch handoff.action {
      case .open, .addAnother, .associate:
        guard let candidate = handoff.candidate else { throw SavedBarcodeLookupError.changedTarget }
        let can = try SavedBarcodeLiveRecords.resolve(candidate, in: modelContext, scope: handoff.scope,
          preferences: preferences, cataloguePacks: handoff.cataloguePacks,
          barcode: handoff.action == .associate ? nil : handoff.barcode)
        if handoff.action == .open {
          selectScope(.brand(candidate.entry.brandID))
          openTrackedDrink(can)
        } else if handoff.action == .associate {
          barcodeForm = BarcodeFormPresentation(can: can, context: TrackingRecordContext(can: can),
            selectableBrandIDs: [], barcode: handoff.barcode,
            target: candidate.entry.record.map(BarcodeAssociationTarget.init(record:)))
        } else {
          guard let request = NewDrinkBrandPolicy.request(for: .brand(candidate.entry.brandID),
            preferences: preferences) else { throw SavedBarcodeLookupError.unavailableScope }
          barcodeForm = BarcodeFormPresentation(can: nil, context: BarcodeAssociationPolicy.newContext(from: candidate),
            selectableBrandIDs: request.selectableBrandIDs, barcode: handoff.barcode, target: nil)
        }
      case .reviewedDraft:
        guard let request = handoff.reviewedRequest,
          NewDrinkBrandPolicy.request(for: .brand(request.brandID), preferences: preferences) != nil
        else { throw SavedBarcodeLookupError.unavailableScope }
        barcodeForm = BarcodeFormPresentation(can: nil, context: TrackingRecordContext(brandID: request.brandID),
          selectableBrandIDs: request.selectableBrandIDs, barcode: nil, target: nil,
          initialValues: request.initialValues, allowsBrandCreation: true)
      case .manual:
        guard let request = NewDrinkBrandPolicy.request(forFridgeScope: activeScope,
          preferences: preferences) else { throw SavedBarcodeLookupError.unavailableScope }
        barcodeForm = BarcodeFormPresentation(can: nil, context: TrackingRecordContext(brandID: request.brandID),
          selectableBrandIDs: request.selectableBrandIDs, barcode: handoff.barcode, target: nil, allowsBrandCreation: true)
      case .collection:
        guard let brandID = handoff.candidate?.entry.brandID,
          preferences.preference(for: brandID)?.isEnabled == true else {
          throw SavedBarcodeLookupError.unavailableScope
        }
        selectScope(.brand(brandID))
      case .manageBrands:
        pendingBarcodeManagementResume = SavedBarcodeLookupResume(barcode: handoff.barcode, scope: handoff.scope)
        manageBrands()
      }
    } catch { barcodeError = error.localizedDescription }
  }

  private func presentDetailEditor(_ can: Can, afterSave: @escaping () -> Void,
    prepareDeletion: @escaping (@escaping PreparedCanDeletion) -> Void) {
    guard can.modelContext != nil, !can.isDeleted else { return }
    // Keep the editor on the stable Fridge owner, which already coordinates barcode forms.
    // A remote deletion can replace the detail destination without destroying its detached
    // draft or conflict sheet. This captures context before any model invalidation occurs.
    barcodeForm = BarcodeFormPresentation(can: can, context: TrackingRecordContext(can: can),
      selectableBrandIDs: [], barcode: nil, target: nil, afterSave: afterSave,
      prepareDeletion: prepareDeletion,
      detailRoute: .drink(brandID: can.resolvedBrandID, backupID: can.backupID))
  }

  private func detailDeletionPreparation(for request: BarcodeFormPresentation)
    -> ((@escaping PreparedCanDeletion) -> Void)? {
    guard let prepareDeletion = request.prepareDeletion else { return nil }
    return { deletion in
      prepareDeletion {
        let error = deletion()
        // The form has replaced itself with a model-free background. On rollback, dismiss it
        // so the surviving detail can show its established deletion-error alert and remain usable.
        if error != nil { barcodeForm = nil }
        return error
      }
    }
  }

  private var fridge: some View {
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        Circle().fill(SippedThemeColor.danger).frame(width: 9, height: 9)
        Capsule().fill(SippedThemeColor.primaryText.opacity(0.20)).frame(width: 54, height: 7)
        Spacer()
        Text("SIPPED COOLER")
          .font(.caption2.weight(.black))
          .tracking(1.2)
          .foregroundStyle(SippedThemeColor.secondaryText)
      }
      .padding(.horizontal, 18)
      .padding(.vertical, 13)

      GlassEffectContainer(spacing: 14) {
        LazyVGrid(columns: fridgeColumns, spacing: 14) {
          ForEach(snapshot.brands) { summary in
            fridgeBrandButton(summary)
          }
        }
      }
      .padding(14)
      .background {
        // A static gradient suggests chilled glass without a continuously recomputed blur or
        // reflection, keeping scroll and theme updates inexpensive.
        SippedLinearGradient(
          colors: fridgeGlassGradientColors,
          startPoint: .topLeading,
          endPoint: .bottomTrailing
        )
      }
      .overlay(alignment: .topLeading) {
        if !effectiveReduceTransparency {
          SippedLinearGradient(
            colors: [.fridgeReflection, .fridgeReflection.opacity(0)],
            startPoint: .topLeading,
            endPoint: .bottom
          )
          .frame(width: 76)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
        }
      }
    }
    .background(
      SippedThemeColor.fridgeFrame, in: RoundedRectangle(cornerRadius: 28, style: .continuous)
    )
    // The glass bay is a rectangular child of the rounded cooler. Clipping the complete stack to
    // the frame shape keeps its gradient and reflection inside the lower continuous corners.
    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 28, style: .continuous)
        .stroke(SippedThemeColor.fridgeShelf, lineWidth: 2)
    }
    .shadow(color: SippedThemeColor.shadow.opacity(0.20), radius: 16, y: 8)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Brand fridge")
    .accessibilityIdentifier("fridge.legacy")
  }

  private var fridgeGlassGradientColors: [SippedThemeColor] {
    // Keeping the conditional outside the view-builder expression avoids rebuilding a deeply
    // nested generic type when Reduce Transparency changes.
    if effectiveReduceTransparency {
      return [.fridgeInterior, .fridgeInterior]
    }
    return [.fridgeGlass, .fridgeInterior.opacity(0.88)]
  }

  private var effectiveReduceTransparency: Bool {
    accessibilityOverride.reduceTransparency ?? reduceTransparency
  }

  private func fridgeBrandButton(_ summary: FridgeBrandSummary) -> some View {
    // This small boundary keeps the fridge grid type-checkable as theme and accessibility
    // modifiers grow, while preserving the existing direct brand route.
    Button {
      openBrand(summary.id)
    } label: {
      FridgeBrandCard(summary: summary, isSingleBrand: snapshot.brands.count == 1)
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(summary.displayName)
    .accessibilityValue(
      summary.accessibilityValue(wishlistFeaturesEnabled: wishlistFeaturesEnabled)
    )
    .accessibilityHint("Opens the \(summary.displayName) collection.")
    .accessibilityIdentifier("fridge.brand.\(summary.id.rawValue)")
  }

  private var fridgeColumns: [GridItem] {
    if snapshot.brands.count == 1 {
      // A single brand receives a complete full-width bay instead of leaving an empty-looking slot.
      return [GridItem(.flexible())]
    }
    return [GridItem(.adaptive(minimum: 152, maximum: 310), spacing: 14)]
  }

  private var displayFridge: some View {
    // Each brand owns a complete compact cabinet. The adaptive minimum keeps six upright cans
    // readable on iPhone while naturally adding columns on iPad and resizable Mac windows.
    LazyVGrid(columns: displayFridgeColumns, spacing: 18) {
      ForEach(snapshot.brands) { summary in
        displayFridgeBrandButton(summary)
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Brand display fridges")
    .accessibilityIdentifier("fridge.display")
  }

  private func displayFridgeBrandButton(_ summary: FridgeBrandSummary) -> some View {
    Button {
      openBrand(summary.id)
    } label: {
      DisplayFridgeBrandCard(summary: summary, isSingleBrand: snapshot.brands.count == 1)
    }
    .buttonStyle(.plain)
    // A local scope lets a configured per-brand theme colour the cabinet in Per Brand mode. Nil,
    // unknown and disabled overrides automatically inherit the global theme through the resolver.
    .sippedThemeScope(.brand(summary.id))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(summary.displayName)
    .accessibilityValue(
      summary.accessibilityValue(wishlistFeaturesEnabled: wishlistFeaturesEnabled)
    )
    .accessibilityHint("Opens the \(summary.displayName) collection.")
    .accessibilityIdentifier("fridge.brand.\(summary.id.rawValue)")
  }

  private var displayFridgeColumns: [GridItem] {
    if snapshot.brands.count == 1 {
      return [GridItem(.flexible())]
    }
    return [GridItem(.adaptive(minimum: 228, maximum: 360), spacing: 18)]
  }

  private var allBrandsDisplayFridge: some View {
    // Unlike By Brand, this is one shared cabinet. Each row remains an independent brand action so
    // the established collection route and accessibility identifiers continue to work unchanged.
    AllBrandsDisplayFridgeCard(
      summaries: snapshot.brands,
      openBrand: openBrand
    )
    .accessibilityElement(children: .contain)
    .accessibilityLabel("All brands display fridge")
    .accessibilityIdentifier("fridge.all-brands")
  }

  private var accessibleBrandList: some View {
    LazyVStack(spacing: 10) {
      ForEach(snapshot.brands) { summary in
        Button {
          openBrand(summary.id)
        } label: {
          HStack(spacing: 14) {
            FridgeBrandMonogram(summary: summary, size: 46)
            VStack(alignment: .leading, spacing: 4) {
              Text(summary.displayName).font(.headline)
              Text(summary.accessibilityValue(
                wishlistFeaturesEnabled: wishlistFeaturesEnabled
              ))
                .font(.subheadline)
                .foregroundStyle(SippedThemeColor.secondaryText)
            }
            Spacer()
            Image(systemName: "chevron.right")
              .font(.caption.weight(.bold))
              .foregroundStyle(SippedThemeColor.secondaryText)
          }
          .padding(14)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sippedPrimaryCardStyle()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary.displayName)
        .accessibilityValue(
          summary.accessibilityValue(wishlistFeaturesEnabled: wishlistFeaturesEnabled)
        )
        .accessibilityIdentifier("fridge.brand.\(summary.id.rawValue)")
        .accessibilityHint("Opens the \(summary.displayName) collection.")
      }
    }
    .accessibilityIdentifier("fridge.list")
  }

  private var noVisibleBrands: some View {
    ContentUnavailableView {
      Label("Your fridge is empty", systemImage: "refrigerator")
    } description: {
      Text(
        brandPreferencesController.document.brands.isEmpty
          ? "Create your first brand from Brand & Fridge in Settings. Sipped does not add or suggest a real-world brand for you."
          : "No enabled brands are currently shown. Your saved drinks are still safe; change fridge visibility from Brand & Fridge in Settings."
      )
    }
    .frame(maxWidth: .infinity, minHeight: 340)
    .sippedGlassCardStyle(cornerRadius: 24)
  }
}

// Keeping edit/new presentation in one request prevents overlapping sheets. New records receive
// detached product values; an existing Can is supplied only after exact live identity validation.
private struct BarcodeFormPresentation: Identifiable {
  let id = UUID()
  let can: Can?
  let context: TrackingRecordContext
  let selectableBrandIDs: [BrandID]
  let barcode: RetailBarcode?
  let target: BarcodeAssociationTarget?
  var initialValues: DrinkDraftInitialValues? = nil
  var allowsBrandCreation = false
  var afterSave: (() -> Void)? = nil
  var prepareDeletion: ((@escaping PreparedCanDeletion) -> Void)? = nil
  var detailRoute: AppRoute? = nil
}

// Keeping the destination switch behind a single concrete View prevents NavigationStack from
// expanding every destination branch while registering the root. The closures preserve Home's
// ownership of route state and duplicate-record selection without introducing another router.
private struct FridgeRouteDestinationView: View {
  @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
  let route: AppRoute
  let smartShelfInvocationID: UUID?
  @Binding var navigationPath: [AppRoute]
  let activeScope: BrandScope
  let selectScope: (BrandScope) -> Void
  let manageBrands: () -> Void
  let cans: [Can]
  let expeditionPacks: [ExpeditionPack]
  let expeditionAssociations: [GlobalDrinkAssociation]
  let trackingSelectionHint: TrackingRouteSelectionHint?
  let canNavigationPath: Binding<[Can]>
  let routeBrandIsAvailable: (BrandID) -> Bool
  let detailCans: (BrandID) -> [Can]
  let openTrackedDrink: (Can) -> Void
  let presentEditor: CanDetailEditorPresenter
  let reportVisibleRecordOrder: ([PersistentIdentifier]) -> Void
  let collectionDerivedRecords: BrandCollectionDerivedRecords

  @ViewBuilder var body: some View {
    switch route {
    case .brandCollection(let brandID):
      collection(scope: .brand(brandID))
    case .allEnabledCollection:
      collection(scope: .allEnabled)
    case .smartShelf(let id):
      collection(scope: .allEnabled, initialShelfID: id)
        .id(smartShelfInvocationID)
    case .wishlist(let brandID) where routeBrandIsAvailable(brandID):
      // A saved/deep-linked Wishlist route remains valid, but opens the unfiltered collection when
      // the feature is hidden so the route cannot resurrect a wishlist-only presentation.
      collection(
        scope: .brand(brandID),
        initialStatus: wishlistFeaturesEnabled ? .wishlist : nil
      )
    case .drink(let brandID, let backupID) where routeBrandIsAvailable(brandID):
      if let can = uniqueTrackingRecord(
        brandID: brandID,
        backupID: backupID,
        selectionHint: trackingSelectionHint,
        in: cans
      ) {
        CanDetailView(
          can: can,
          cans: detailCans(brandID),
          allCans: cans.filter { $0.resolvedBrandID == brandID },
          navigationPath: canNavigationPath,
          // Home already owns the typed stack, so a second hero transition could orphan its source.
          heroNamespace: nil,
          presentEditor: presentEditor
        )
      } else {
        UnsupportedAppRouteView(
          fallbackMessage: "This tracked drink is unavailable in its brand."
        )
      }
    case .catalogueDrink(let key) where routeBrandIsAvailable(key.brandID):
      CatalogueRouteDestinationView(key: key)
    case .expeditions(let brandID) where routeBrandIsAvailable(brandID):
      ExpeditionPacksView(
        brandID: brandID,
        openPack: {
          navigationPath.append(.expeditionPack(brandID: brandID, instanceID: $0.instanceID))
        },
        openLinks: { navigationPath.append(.globalDrinkLinks(brandID)) }
      )
    case .expeditionPack(let brandID, let instanceID) where routeBrandIsAvailable(brandID):
      if let pack = expeditionPacks.first(where: {
        $0.instanceID == instanceID && $0.resolvedBrandID == brandID
      }) {
        ExpeditionPackDetailView(
          pack: pack,
          openCan: {
            navigationPath.append(
              .drink(brandID: $0.resolvedBrandID, backupID: $0.backupID)
            )
          },
          openLinks: { navigationPath.append(.globalDrinkLinks(brandID)) }
        )
      } else {
        UnsupportedAppRouteView(
          fallbackMessage: "This expedition pack is no longer available."
        )
      }
    case .globalDrinkLinks(let brandID) where routeBrandIsAvailable(brandID):
      GlobalDrinkLinksView(brandID: brandID)
    default:
      UnsupportedAppRouteView(fallbackMessage: "Return to the fridge and choose a brand.")
    }
  }

  private func collection(
    scope: BrandScope,
    initialStatus: CanStatus? = nil,
    initialShelfID: UUID? = nil
  ) -> some View {
    BrandCollectionHostView(
      scope: scope,
      navigationPath: $navigationPath,
      activeScope: activeScope,
      selectScope: selectScope,
      manageBrands: manageBrands,
      openMonsterRecord: openTrackedDrink,
      reportMonsterVisibleRecordOrder: reportVisibleRecordOrder,
      derivedRecords: collectionDerivedRecords,
      allCans: cans,
      expeditionPacks: expeditionPacks,
      expeditionAssociations: expeditionAssociations,
      initialStatus: initialStatus,
      initialShelfID: initialShelfID
    )
  }
}

private struct FridgeQuickAction: View {
  let title: String
  let systemImage: String
  var accessibilityLabel: String? = nil
  var accessibilityHint: String? = nil
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      // Stacking the small icon above its title keeps all four words intact in the compact row;
      // the native horizontal Label otherwise spends the available text width on its icon.
      VStack(spacing: 2) {
        Image(systemName: systemImage).imageScale(.small).accessibilityHidden(true)
        Text(title).fixedSize(horizontal: true, vertical: true)
      }
        .font(.caption.weight(.semibold))
        // Let the action grow vertically instead of reducing its text below the chosen size.
        .lineLimit(1)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        // The label itself supplies the complete tap target; avoiding extra vertical padding keeps
        // the bordered control compact while retaining Apple's 44-point accessibility minimum.
        .frame(maxWidth: .infinity, minHeight: 44)
    }
    .buttonStyle(.bordered)
    .controlSize(.small)
    .accessibilityLabel(accessibilityLabel ?? title)
    .accessibilityHint(accessibilityHint ?? "Opens \(title).")
  }
}

private struct FridgeBrandCard: View {
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.sippedAccessibilityOverride) private var accessibilityOverride
  @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
  let summary: FridgeBrandSummary
  let isSingleBrand: Bool

  private var accent: Color {
    Color(sippedHex: summary.accentHex) ?? .gray
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .top) {
        FridgeBrandMonogram(summary: summary, size: isSingleBrand ? 68 : 54)
        Spacer()
        Image(systemName: "chevron.right.circle.fill")
          .font(.title3)
          .foregroundStyle(SippedThemeColor.accentText)
      }
      VStack(alignment: .leading, spacing: 4) {
        Text(summary.displayName)
          .font(isSingleBrand ? .title2.bold() : .headline)
          .foregroundStyle(SippedThemeColor.primaryText)
          // Brand names are user data, so the card must show the complete name at every text size.
          .fixedSize(horizontal: false, vertical: true)
        Text(summary.primaryCountText)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(SippedThemeColor.accentText)
      }
      HStack(spacing: 10) {
        Label("\(summary.drankCount)", systemImage: "checkmark.seal.fill")
        if wishlistFeaturesEnabled {
          Label("\(summary.wishlistCount)", systemImage: "star.fill")
        }
        if summary.unratedCount > 0 {
          Label("\(summary.unratedCount)", systemImage: "star.slash")
        }
      }
      .font(.caption.weight(.semibold))
      .foregroundStyle(SippedThemeColor.secondaryText)
    }
    .frame(maxWidth: .infinity, minHeight: isSingleBrand ? 210 : 170, alignment: .leading)
    .padding(16)
    // Reduced Transparency receives an opaque themed card; otherwise native interactive glass
    // supplies the tactile fridge-door response on every supported platform.
    .background {
      if effectiveReduceTransparency {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
          .fill(SippedThemeColor.elevatedCard)
      }
    }
    .glassEffect(
      effectiveReduceTransparency ? .identity : .regular.tint(accent.opacity(0.12)).interactive(),
      in: .rect(cornerRadius: 20)
    )
    .overlay {
      RoundedRectangle(cornerRadius: 20, style: .continuous)
        .stroke(accent.opacity(0.34), lineWidth: 1)
    }
    .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
  }

  private var effectiveReduceTransparency: Bool {
    accessibilityOverride.reduceTransparency ?? reduceTransparency
  }
}

private struct DisplayFridgeBrandCard: View {
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.sippedAccessibilityOverride) private var accessibilityOverride
  @Environment(\.sippedThemePresentationPalette) private var presentationPalette
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled

  let summary: FridgeBrandSummary
  let isSingleBrand: Bool

  init(summary: FridgeBrandSummary, isSingleBrand: Bool) {
    self.summary = summary
    self.isSingleBrand = isSingleBrand
  }

  private var stockPlan: FridgeDisplayStockPlan {
    // Filtering the already newest-first sequence preserves its relative dates while removing
    // wishlist cans immediately when that presentation preference is disabled.
    let visibleItems = wishlistFeaturesEnabled
      ? summary.recentStockItems
      : summary.recentStockItems.filter { $0.status != .wishlist }
    return FridgeDisplayStockPlan.make(recentItems: visibleItems)
  }

  private var fridgeAccent: Color {
    if let configured = summary.configuredFridgeColourHex,
      let colour = Color(sippedHex: configured)
    {
      return colour
    }
    // A brand with no valid explicit colour follows its resolved theme. At the Home root this is
    // the global accent, while Per Brand mode can supply the brand's selected fridge theme.
    return SippedThemeColor.accent.resolvedColor(
      presentation: presentationPalette,
      scheme: colorScheme
    )
  }

  var body: some View {
    VStack(spacing: 0) {
      cabinetMarquee
      cabinetInterior
        .padding(.horizontal, 8)
        .background(SippedThemeColor.fridgeFrame)
      cabinetFooter
    }
    .frame(maxWidth: .infinity, minHeight: isSingleBrand ? 338 : 318, alignment: .top)
    .background(SippedThemeColor.fridgeFrame)
    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    .overlay {
      // The coloured outer gasket remains visible around the complete glass door while scrolling.
      RoundedRectangle(cornerRadius: 20, style: .continuous)
        .stroke(fridgeAccent.opacity(0.76), lineWidth: 2)
    }
    .shadow(color: SippedThemeColor.shadow.opacity(0.26), radius: 14, y: 8)
    .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
  }

  private var cabinetMarquee: some View {
    HStack(alignment: .center, spacing: 10) {
      Circle()
        .fill(fridgeAccent)
        .frame(width: 8, height: 8)
        .shadow(color: fridgeAccent.opacity(0.78), radius: 5)
      Text(summary.displayName)
        .font(isSingleBrand ? .title3.bold() : .headline)
        .foregroundStyle(SippedThemeColor.primaryText)
        // Brand names are user data and remain complete rather than being replaced by an ID.
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 4)
      Image(systemName: "chevron.right.circle.fill")
        .font(.title3)
        .foregroundStyle(SippedThemeColor.accentText)
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 12)
    .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
    .background(SippedThemeColor.fridgeFrame)
    .overlay(alignment: .bottom) {
      Rectangle()
        .fill(fridgeAccent.opacity(0.58))
        .frame(height: 1)
    }
  }

  private var cabinetInterior: some View {
    ZStack {
      SippedThemeColor.fridgeInterior
      fridgeAccent.opacity(effectiveReduceTransparency ? 0.05 : 0.09)

      VStack(spacing: 0) {
        ForEach(0..<FridgeDisplayStockPlan.shelfCount, id: \.self) { shelf in
          DisplayFridgeShelf(
            slots: stockPlan.shelves[shelf],
            accent: fridgeAccent,
            monogram: summary.monogram,
            design: summary.canDesign,
            secondaryColour: summary.canDesignSecondaryColour
          )
        }
      }
      .padding(.top, 7)

      if stockPlan.filledCount == 0 {
        Text("Ready to stock")
          .font(.caption2.weight(.bold))
          .foregroundStyle(SippedThemeColor.secondaryText)
          .padding(.horizontal, 9)
          .padding(.vertical, 5)
          .background(
            SippedThemeColor.fridgeFrame.opacity(0.88),
            in: Capsule()
          )
      }

      if stockPlan.overflowCount > 0 {
        Text("+\(stockPlan.overflowCount) more")
          .font(.caption2.weight(.bold))
          .foregroundStyle(SippedThemeColor.primaryText)
          .padding(.horizontal, 7)
          .padding(.vertical, 4)
          .background(SippedThemeColor.fridgeFrame.opacity(0.90), in: Capsule())
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
          .padding(8)
      }
    }
    .frame(minHeight: isSingleBrand ? 192 : 174)
    .overlay(alignment: .top) {
      // One static light strip and glow suggest an illuminated cabinet without animated effects.
      Capsule()
        .fill(Color.white.opacity(colorScheme == .dark ? 0.80 : 0.94))
        .frame(height: 4)
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .shadow(color: fridgeAccent.opacity(0.60), radius: 7, y: 3)
    }
    .overlay(alignment: .topLeading) {
      // The diagonal light ray adds depth in dark mode but is too bright over a light interior.
      if colorScheme == .dark && !effectiveReduceTransparency {
        DisplayFridgeDoorSheen(accent: fridgeAccent, height: 118)
      }
    }
    // Clip the complete glass surface before drawing its gasket so the fill and border always
    // describe the same continuous corners while the border itself stays crisp.
    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 8, style: .continuous)
        .stroke(
          effectiveReduceTransparency
            ? SippedThemeColor.fridgeShelf
            : SippedThemeColor.fridgeGlass,
          lineWidth: 2
        )
    }
    .overlay(alignment: .trailing) {
      // The persistent handle makes the glass read as a door instead of a flat background panel.
      Capsule()
        .fill(SippedThemeColor.fridgeShelf)
        .frame(width: 5, height: 54)
        .overlay(Capsule().stroke(Color.white.opacity(0.24), lineWidth: 1))
        .padding(.trailing, 5)
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  private var cabinetFooter: some View {
    VStack(alignment: .leading, spacing: 7) {
      Text(summary.primaryCountText)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(SippedThemeColor.accentText)

      HStack(spacing: 9) {
        Label("\(summary.drankCount)", systemImage: "checkmark.seal.fill")
        if wishlistFeaturesEnabled {
          Label("\(summary.wishlistCount)", systemImage: "star.fill")
        }
        if summary.unratedCount > 0 {
          Label("\(summary.unratedCount)", systemImage: "star.slash")
        }
      }
      .font(.caption2.weight(.semibold))
      .foregroundStyle(SippedThemeColor.secondaryText)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 14)
    .padding(.vertical, 11)
    .background(SippedThemeColor.fridgeFrame)
  }

  private var effectiveReduceTransparency: Bool {
    accessibilityOverride.reduceTransparency ?? reduceTransparency
  }
}

private struct AllBrandsDisplayFridgeCard: View {
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.sippedAccessibilityOverride) private var accessibilityOverride
  @Environment(\.sippedThemePresentationPalette) private var presentationPalette
  @Environment(\.colorScheme) private var colorScheme

  let summaries: [FridgeBrandSummary]
  let openBrand: (BrandID) -> Void

  private var totalDrankCount: Int {
    summaries.reduce(0) { $0 + max($1.drankCount, 0) }
  }

  private var fridgeAccent: Color {
    // The shared cabinet follows the resolved root accent; individual shelf rows continue to
    // resolve their own brand-scoped colours independently.
    SippedThemeColor.accent.resolvedColor(
      presentation: presentationPalette,
      scheme: colorScheme
    )
  }

  var body: some View {
    VStack(spacing: 0) {
      cabinetMarquee
      cabinetInterior
      cabinetFooter
    }
    .frame(maxWidth: .infinity, alignment: .top)
    .background(SippedThemeColor.fridgeFrame)
    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 24, style: .continuous)
        .stroke(SippedThemeColor.accent.opacity(0.72), lineWidth: 2)
    }
    .shadow(color: SippedThemeColor.shadow.opacity(0.26), radius: 16, y: 9)
  }

  private var cabinetMarquee: some View {
    HStack(spacing: 10) {
      Circle()
        .fill(SippedThemeColor.accent)
        .frame(width: 9, height: 9)
        .shadow(color: SippedThemeColor.accent.opacity(0.78), radius: 5)
      VStack(alignment: .leading, spacing: 2) {
        Text("SIPPED DISPLAY FRIDGE")
          .font(.caption.weight(.black))
          .tracking(1.1)
          .foregroundStyle(SippedThemeColor.primaryText)
        Text("All brands together")
          .font(.caption2.weight(.semibold))
          .foregroundStyle(SippedThemeColor.secondaryText)
      }
      Spacer(minLength: 4)
      Image(systemName: "refrigerator.fill")
        .font(.title3)
        .foregroundStyle(SippedThemeColor.accentText)
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 12)
    .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
    .background(SippedThemeColor.fridgeFrame)
    .overlay(alignment: .bottom) {
      Rectangle()
        .fill(SippedThemeColor.accent.opacity(0.52))
        .frame(height: 1)
    }
  }

  private var cabinetInterior: some View {
    ZStack {
      SippedThemeColor.fridgeInterior
      SippedThemeColor.accent.opacity(effectiveReduceTransparency ? 0.03 : 0.06)

      // One row per stable brand identity keeps every brand present even when its drank count is
      // zero. Six bounded slots make relative stock levels obvious without scaling with history.
      LazyVStack(spacing: 0) {
        ForEach(summaries) { summary in
          AllBrandsDisplayFridgeRow(summary: summary) {
            openBrand(summary.id)
          }
        }
      }
      .padding(.horizontal, 10)
      .padding(.top, 10)
      .padding(.bottom, 8)
    }
    .overlay(alignment: .top) {
      // Static lighting reads as a chilled glass cabinet without animation or image decoding.
      Capsule()
        .fill(Color.white.opacity(colorScheme == .dark ? 0.80 : 0.94))
        .frame(height: 4)
        .padding(.horizontal, 28)
        .padding(.top, 4)
        .shadow(color: SippedThemeColor.accent.opacity(0.56), radius: 7, y: 3)
        .allowsHitTesting(false)
    }
    .overlay(alignment: .topLeading) {
      // Keep the shared fridge's light ray consistent with the per-brand cabinets.
      if colorScheme == .dark && !effectiveReduceTransparency {
        DisplayFridgeDoorSheen(accent: fridgeAccent, height: 168)
      }
    }
    // The interior used to stop at a rounded outline while its rectangular fill remained visible
    // behind the corners. Clipping the composed door first binds every background layer to it.
    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .stroke(
          effectiveReduceTransparency
            ? SippedThemeColor.fridgeShelf
            : SippedThemeColor.fridgeGlass,
          lineWidth: 2
        )
        .allowsHitTesting(false)
    }
    .overlay(alignment: .trailing) {
      Capsule()
        .fill(SippedThemeColor.fridgeShelf)
        .frame(width: 6, height: 78)
        .overlay(Capsule().stroke(Color.white.opacity(0.24), lineWidth: 1))
        .padding(.trailing, 6)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    .padding(.horizontal, 9)
    .background(SippedThemeColor.fridgeFrame)
  }

  private var cabinetFooter: some View {
    HStack(spacing: 8) {
      Label("\(summaries.count) brands", systemImage: "square.grid.2x2.fill")
      Spacer(minLength: 6)
      Label("\(totalDrankCount) drank", systemImage: "checkmark.seal.fill")
    }
    .font(.caption.weight(.semibold))
    .foregroundStyle(SippedThemeColor.secondaryText)
    .padding(.horizontal, 16)
    .padding(.vertical, 12)
    .background(SippedThemeColor.fridgeFrame)
  }

  private var effectiveReduceTransparency: Bool {
    accessibilityOverride.reduceTransparency ?? reduceTransparency
  }
}

private struct DisplayFridgeDoorSheen: View {
  @Environment(\.colorScheme) private var colorScheme

  let accent: Color
  let height: CGFloat

  var body: some View {
    // A fully inset capsule fades at every edge, reading as a soft glass reflection without the
    // hard rectangular boundary that previously collided with the fridge door frame.
    Capsule()
      .fill(
        LinearGradient(
          colors: [
            Color.white.opacity(colorScheme == .dark ? 0.42 : 0.52),
            accent.opacity(colorScheme == .dark ? 0.14 : 0.11),
            Color.white.opacity(0),
          ],
          startPoint: .top,
          endPoint: .bottom
        )
      )
      // The broad face remains visibly useful on a full-height shared fridge, while its rounded
      // shape and inset keep the highlight clear of every door edge.
      .frame(width: max(44, height * 0.42), height: height)
      .rotationEffect(.degrees(-8))
      .blur(radius: 1.2)
      .shadow(color: Color.white.opacity(0.16), radius: 5)
      // Thirty points places the sole reflection exactly twelve points farther right than its
      // original eighteen-point inset, while retaining a safe gap from the rounded door edge.
      .padding(.leading, 30)
      .padding(.top, 14)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }
}

private struct AllBrandsDisplayFridgeRow: View {
  @Environment(\.sippedThemePresentationPalette) private var presentationPalette
  @Environment(\.colorScheme) private var colorScheme

  let summary: FridgeBrandSummary
  let action: () -> Void
  private let stockPlan: FridgeAllBrandsStockPlan

  init(summary: FridgeBrandSummary, action: @escaping () -> Void) {
    self.summary = summary
    self.action = action
    // The snapshot-supplied drank prefix preserves newest-first favourite badges without rescanning.
    stockPlan = FridgeAllBrandsStockPlan.make(
      recentDrankItems: summary.recentDrankItems,
      drankCount: summary.drankCount
    )
  }

  private var fridgeAccent: Color {
    if let configured = summary.configuredFridgeColourHex,
      let colour = Color(sippedHex: configured)
    {
      return colour
    }
    return SippedThemeColor.accent.resolvedColor(
      presentation: presentationPalette,
      scheme: colorScheme
    )
  }

  var body: some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 8) {
          Circle()
            .fill(fridgeAccent)
            .frame(width: 7, height: 7)
          Text(summary.displayName)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(SippedThemeColor.primaryText)
            .fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 4)
          Text(drankCountText)
            .font(.caption2.weight(.bold))
            .foregroundStyle(SippedThemeColor.secondaryText)
          Image(systemName: "chevron.right")
            .font(.caption2.weight(.black))
            .foregroundStyle(SippedThemeColor.accentText)
        }

        ZStack(alignment: .bottomTrailing) {
          DisplayFridgeShelf(
            slots: stockPlan.slots,
            accent: fridgeAccent,
            monogram: summary.monogram,
            design: summary.canDesign,
            secondaryColour: summary.canDesignSecondaryColour
          )

          if stockPlan.overflowCount > 0 {
            Text("+\(stockPlan.overflowCount)")
              // The parent button announces exact drink totals, so this compact fixed-size label
              // can stay visually subordinate without reducing accessibility information.
              .font(.system(size: 10, weight: .black, design: .rounded))
              .foregroundStyle(SippedThemeColor.primaryText)
              .padding(.horizontal, 5)
              .padding(.vertical, 2)
              .background(SippedThemeColor.fridgeFrame.opacity(0.92), in: Capsule())
              .padding(.trailing, 3)
              .padding(.bottom, 9)
          }
        }
      }
      .padding(.horizontal, 8)
      .padding(.top, 10)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    // Per Brand theme mode can colour each shelf independently inside the one shared cabinet.
    .sippedThemeScope(.brand(summary.id))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(summary.displayName)
    .accessibilityValue("\(summary.drankCount) drank, \(summary.trackedCount) tracked")
    .accessibilityHint("Opens the \(summary.displayName) collection.")
    .accessibilityIdentifier("fridge.brand.\(summary.id.rawValue)")
  }

  private var drankCountText: String {
    "\(summary.drankCount) drank"
  }
}

private struct DisplayFridgeShelf: View {
  let slots: [FridgeDisplayStockSlot]
  let accent: Color
  let monogram: String
  let design: CanDesignPreset
  let secondaryColour: CanDesignSecondaryColour

  var body: some View {
    VStack(spacing: 0) {
      HStack(alignment: .bottom, spacing: 5) {
        ForEach(slots) { slot in
          DisplayFridgeCan(
            slot: slot,
            accent: accent,
            monogram: monogram,
            design: design,
            secondaryColour: secondaryColour
          )
          .frame(maxWidth: .infinity)
        }
      }
      .frame(height: 48, alignment: .bottom)
      .padding(.horizontal, 11)

      ZStack {
        Rectangle()
          .fill(SippedThemeColor.fridgeShelf)
          .frame(height: 2)
        HStack(spacing: 7) {
          ForEach(0..<7, id: \.self) { _ in
            Capsule()
              .fill(Color.white.opacity(0.30))
              .frame(maxWidth: .infinity, maxHeight: 1)
          }
        }
        .padding(.horizontal, 7)
      }
      .frame(height: 8)
      .shadow(color: Color.black.opacity(0.18), radius: 2, y: 2)
    }
  }
}

private struct DisplayFridgeCan: View {
  let slot: FridgeDisplayStockSlot
  let accent: Color
  let monogram: String
  let design: CanDesignPreset
  let secondaryColour: CanDesignSecondaryColour

  var body: some View {
    CanDesignView(
      preset: design,
      accent: accent,
      monogram: monogram,
      secondaryColour: secondaryColour,
      badgeSystemImage: slot.badgeSystemImage,
      isPlaceholder: slot.state == .empty
    )
    // Every preset occupies the same Red Bull-sized slot, regardless of historic brand silhouette.
    .frame(width: CanDesignMetrics.width(forHeight: 46), height: 46)
    .frame(height: 46, alignment: .bottom)
    .accessibilityHidden(true)
  }
}

private struct FridgeBrandMonogram: View {
  let summary: FridgeBrandSummary
  let size: CGFloat

  private var accent: Color {
    Color(sippedHex: summary.accentHex) ?? .gray
  }

  var body: some View {
    // Legacy fridge cards and the accessibility List now use the same selected artwork as every
    // stocked shelf, so switching presentation never falls back to a generic brand can.
    CanDesignView(
      preset: summary.canDesign,
      accent: accent,
      monogram: summary.monogram,
      secondaryColour: summary.canDesignSecondaryColour
    )
    // Legacy cards and the accessibility list do not otherwise establish per-row theme scopes.
    // Scoping only the artwork makes Theme Accent honour this brand without recolouring the card.
    .sippedThemeScope(.brand(summary.id))
    .frame(width: CanDesignMetrics.width(forHeight: size), height: size)
    .shadow(color: accent.opacity(0.24), radius: 6, y: 3)
    .accessibilityHidden(true)
  }
}

#Preview("One brand") {
  @Previewable @State var navigationPath: [AppRoute] = []
  FridgeHomeView(
    navigationPath: $navigationPath,
    pendingBarcodeManagementResume: .constant(nil),
    collectionDerivedRecords: BrandCollectionDerivedRecords(),
    activeScope: .brand(.monsterEnergy),
    selectScope: { _ in },
    manageBrands: {},
    openTimeline: {},
    openRandom: {}
  )
  .environmentObject(BrandPreferencesController(document: .defaultDocument()))
  .environmentObject(
    FridgeLayoutController(document: .defaultDocument(preferences: .defaultDocument()))
  )
  .modelContainer(SippedStoreConfiguration.makePreviewContainer())
}

#Preview("Wishlist features hidden") {
  @Previewable @State var navigationPath: [AppRoute] = []
  // The disabled preview keeps production's full responsive Home hierarchy while making it easy
  // to inspect that conditional metrics collapse without reserved gaps.
  FridgeHomeView(
    navigationPath: $navigationPath,
    pendingBarcodeManagementResume: .constant(nil),
    collectionDerivedRecords: BrandCollectionDerivedRecords(),
    activeScope: .brand(.monsterEnergy),
    selectScope: { _ in },
    manageBrands: {},
    openTimeline: {},
    openRandom: {}
  )
  .environment(\.wishlistFeaturesEnabled, false)
  .environmentObject(BrandPreferencesController(document: .defaultDocument()))
  .environmentObject(
    FridgeLayoutController(document: .defaultDocument(preferences: .defaultDocument()))
  )
  .modelContainer(SippedStoreConfiguration.makePreviewContainer())
}
