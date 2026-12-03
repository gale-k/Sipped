import SwiftData
import SwiftUI

// Every brand enters the same collection screen. Catalogue availability changes the entries shown
// inside that screen, but never swaps the navigation, toolbar, spacing or empty-state hierarchy.
struct BrandCollectionHostView: View {
  @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
  @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
  @Query private var packagingFamilies: [DrinkFamily]
  @Query private var packagingVariants: [PackagingVariant]
  @Query private var packagingLinks: [PackagingVariantLink]
  let scope: BrandScope
  @Binding var navigationPath: [AppRoute]
  let activeScope: BrandScope
  let selectScope: (BrandScope) -> Void
  let manageBrands: () -> Void
  let openMonsterRecord: (Can) -> Void
  let reportMonsterVisibleRecordOrder: ([PersistentIdentifier]) -> Void
  let derivedRecords: BrandCollectionDerivedRecords
  let allCans: [Can]
  let expeditionPacks: [ExpeditionPack]
  let expeditionAssociations: [GlobalDrinkAssociation]
  let initialStatus: CanStatus?
  let initialShelfID: UUID?

  init(
    scope: BrandScope,
    navigationPath: Binding<[AppRoute]>,
    activeScope: BrandScope,
    selectScope: @escaping (BrandScope) -> Void,
    manageBrands: @escaping () -> Void,
    openMonsterRecord: @escaping (Can) -> Void,
    reportMonsterVisibleRecordOrder: @escaping ([PersistentIdentifier]) -> Void,
    derivedRecords: BrandCollectionDerivedRecords,
    allCans: [Can],
    expeditionPacks: [ExpeditionPack],
    expeditionAssociations: [GlobalDrinkAssociation],
    initialStatus: CanStatus? = nil,
    initialShelfID: UUID? = nil
  ) {
    self.scope = scope
    _navigationPath = navigationPath
    self.activeScope = activeScope
    self.selectScope = selectScope
    self.manageBrands = manageBrands
    self.openMonsterRecord = openMonsterRecord
    self.reportMonsterVisibleRecordOrder = reportMonsterVisibleRecordOrder
    self.derivedRecords = derivedRecords
    self.allCans = allCans
    self.expeditionPacks = expeditionPacks
    self.expeditionAssociations = expeditionAssociations
    self.initialStatus = initialStatus
    self.initialShelfID = initialShelfID
  }

  var body: some View {
    UnifiedBrandCollectionView(
      navigationPath: $navigationPath,
      scope: scope,
      activeScope: activeScope,
      selectScope: selectScope,
      manageBrands: manageBrands,
      openTrackedRecord: openMonsterRecord,
      reportVisibleRecordOrder: reportMonsterVisibleRecordOrder,
      derivedRecords: derivedRecords,
      allCans: allCans,
      expeditionPacks: expeditionPacks,
      expeditionAssociations: expeditionAssociations,
      initialStatus: initialStatus,
      initialShelfID: initialShelfID,
      packagingFamilies: packagingFamilies, packagingVariants: packagingVariants, packagingLinks: packagingLinks,
      initialPresentation: initialStatus == nil && initialShelfID == nil ? derivedRecords.initialPresentation(
        scope: scope,
        cans: allCans,
        preferences: brandPreferencesController.document,
        wishlistFeaturesEnabled: wishlistFeaturesEnabled,
        packagingFamilies: packagingFamilies, packagingVariants: packagingVariants, packagingLinks: packagingLinks
      ) : nil
    )
  }
}

private struct BrandCollectionAddRequest: Identifiable {
  let brandID: BrandID

  var id: BrandID { brandID }
}

// Confirmation owns a value-only draft; dismissing it cannot create a persisted shelf.
private struct SmartShelfSaveDraft: Identifiable {
  let id = UUID()
  let criteria: SmartShelfCriteria
}

enum BrandCollectionScrollRestoration {
  // Map normalized progress to a stable result index so lazy cards need not estimate pixel heights.
  static func targetIndex(progress: CGFloat, entryCount: Int) -> Int? {
    guard entryCount > 0 else { return nil }
    guard entryCount > 1, progress > 0 else { return 0 }
    let clampedProgress = min(max(progress, 0), 1)
    return min(Int((clampedProgress * CGFloat(entryCount - 1)).rounded()), entryCount - 1)
  }
}

private struct UnifiedBrandCollectionView: View {
  @Environment(\.modelContext) private var modelContext
  @Query private var smartShelfMutations: [SmartShelfMutation]
  @Query private var smartShelfTags: [Tag]
  @AppStorage(ContextTagCatalogueStore.storageKey) private var contextCatalogueData = Data()
  @State private var smartShelfSession = SmartShelfSession()
  @State private var showingSmartShelves = false
  @State private var smartShelfSaveDraft: SmartShelfSaveDraft?
  @State private var showingSmartShelfRepair = false
  @State private var shelfDates = SmartShelfDateContext()
  @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
  @Environment(\.dailyAppearance) private var dailyAppearance
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
  @AppStorage(CollectionShelfPreference.storageKey) private var collectionShelfViewEnabled = false
  @AppStorage(CollectionShelfFavouriteColour.storageKey)
  private var collectionShelfFavouriteColourRaw = CollectionShelfFavouriteColour.defaultValue.rawValue
  @Binding var navigationPath: [AppRoute]
  @State private var catalogueLoad = CollectionCatalogueLoad(packsByBrand: [:], statesByBrand: [:])
  @State private var isLoadingCatalogue = true
  // Each live pipeline consumes its prepared initial value once, then resumes normal invalidation.
  @State private var usesInitialCatalogue = false
  @State private var usesInitialRecords = false
  @State private var usesInitialResults = false
  @State private var searchText = ""
  @State private var debouncedSearchText = ""
  @State private var filter = BrandCollectionFilter()
  @State private var showingFilters = false
  @State private var addRequest: BrandCollectionAddRequest?
  @State private var overlay = BrandCollectionOverlay(
    entries: [],
    progress: [],
    catalogueErrorsByBrand: [:]
  )
  @State private var visibleEntries: [BrandCollectionEntry] = []
  @State private var collectionScrollPosition = ScrollPosition()
  @State private var collectionScrollProgress: CGFloat = 0
  @State private var pendingFilterScrollProgress: CGFloat?
  @State private var searchResponse = BrandSearchResponse.empty
  @State private var recordSnapshots: [BrandCollectionRecordSnapshot] = []
  @State private var liveRecordIndex = BrandCollectionLiveRecordIndex(cans: [])
  @State private var recordSnapshotRevision = 0
  @State private var isCapturingRecords = true
  @State private var hasCompletedRecordCapture = false
  @State private var hasCompletedCatalogueLoad = false
  @StateObject private var presentationReadiness = CollectionPresentationReadiness()
  @ObservedObject private var derivedRecords: BrandCollectionDerivedRecords
  @ObservedObject private var expeditionSummaries: CollectionExpeditionSummaryCache
  @State private var editingCan: Can?
  @State private var noteCan: Can?
  @State private var isSelecting = false
  @State private var selectedCanIDs: Set<PersistentIdentifier> = []
  @State private var showingMassEdit = false
  @State private var saveToast: SaveToastPayload?
  @State private var saveError: String?
  @State private var collectionLoadError: String?

  let packagingFamilies: [DrinkFamily]
  let packagingVariants: [PackagingVariant]
  let packagingLinks: [PackagingVariantLink]
  let collectionScope: BrandScope
  private var scope: BrandScope { smartShelfSession.scopeOverride ?? collectionScope }
  let activeScope: BrandScope
  let selectScope: (BrandScope) -> Void
  let manageBrands: () -> Void
  let openTrackedRecord: (Can) -> Void
  let reportVisibleRecordOrder: ([PersistentIdentifier]) -> Void
  let allCans: [Can]
  let expeditionPacks: [ExpeditionPack]
  let expeditionAssociations: [GlobalDrinkAssociation]
  let initialStatus: CanStatus?
  let initialShelfID: UUID?
  private let transitionID: UUID?

  private let registry = BrandRegistry.supported
  private let gridColumns = [GridItem(.adaptive(minimum: 150), spacing: 14)]
  private let shelfColumns = [GridItem(.adaptive(minimum: 138, maximum: 190), spacing: 12)]

  private var usesCollectionShelf: Bool {
    dailyAppearance.effectiveShelfEnabled(manual: collectionShelfViewEnabled)
  }

  private var collectionShelfFavouriteStyle: CollectionShelfFavouriteStyle {
    CollectionShelfFavouriteColour.resolve(
      dailyAppearance.effectiveFavouriteColourRaw(manual: collectionShelfFavouriteColourRaw)
    ).style(for: colorScheme)
  }

  private var usesCompactToolbar: Bool {
    BrandToolbarLayout.usesOverflowMenu(
      hasCompactHorizontalSizeClass: horizontalSizeClass == .compact,
      usesAccessibilityTextSize: dynamicTypeSize.isAccessibilitySize
    )
  }

  init(
    navigationPath: Binding<[AppRoute]>,
    scope: BrandScope,
    activeScope: BrandScope,
    selectScope: @escaping (BrandScope) -> Void,
    manageBrands: @escaping () -> Void,
    openTrackedRecord: @escaping (Can) -> Void,
    reportVisibleRecordOrder: @escaping ([PersistentIdentifier]) -> Void,
    derivedRecords: BrandCollectionDerivedRecords,
    allCans: [Can],
    expeditionPacks: [ExpeditionPack],
    expeditionAssociations: [GlobalDrinkAssociation],
    initialStatus: CanStatus? = nil,
    initialShelfID: UUID? = nil,
    packagingFamilies: [DrinkFamily],
    packagingVariants: [PackagingVariant],
    packagingLinks: [PackagingVariantLink],
    initialPresentation: BrandCollectionInitialPresentation? = nil
  ) {
    _navigationPath = navigationPath
    self.collectionScope = scope
    self.activeScope = activeScope
    self.selectScope = selectScope
    self.manageBrands = manageBrands
    self.openTrackedRecord = openTrackedRecord
    self.reportVisibleRecordOrder = reportVisibleRecordOrder
    _derivedRecords = ObservedObject(wrappedValue: derivedRecords)
    _expeditionSummaries = ObservedObject(wrappedValue: derivedRecords.expeditionSummaries)
    self.allCans = allCans
    self.expeditionPacks = expeditionPacks
    self.expeditionAssociations = expeditionAssociations
    self.initialStatus = initialStatus
    self.initialShelfID = initialShelfID
    // Block the destination before its first render; hydration must never flash a broad collection.
    let shelfSession = SmartShelfSession()
    shelfSession.requestedShelfID = initialShelfID
    _smartShelfSession = State(initialValue: shelfSession)
    self.packagingFamilies = packagingFamilies
    self.packagingVariants = packagingVariants
    self.packagingLinks = packagingLinks
    transitionID = CollectionPerformanceTrace.transitionID(for: scope)
    if let prepared = initialPresentation {
      // Seed real results synchronously. The normal tasks still refresh edits and filters, but
      // navigation no longer needs to present an empty loader before publishing its first cards.
      _usesInitialCatalogue = State(initialValue: true)
      _usesInitialRecords = State(initialValue: true)
      _usesInitialResults = State(initialValue: true)
      _catalogueLoad = State(initialValue: prepared.catalogue)
      _overlay = State(initialValue: prepared.results.overlay)
      _visibleEntries = State(initialValue: prepared.results.visibleEntries)
      _searchResponse = State(initialValue: prepared.results.searchResponse)
      _recordSnapshots = State(initialValue: prepared.records)
      _liveRecordIndex = State(initialValue: prepared.liveRecordIndex)
      _isLoadingCatalogue = State(initialValue: false)
      _isCapturingRecords = State(initialValue: false)
      _hasCompletedRecordCapture = State(initialValue: true)
      _hasCompletedCatalogueLoad = State(initialValue: true)
      _presentationReadiness = StateObject(
        wrappedValue: CollectionPresentationReadiness(hasResults: true)
      )
    }
    // URL wishlist destinations enter the ordinary collection with the same user-editable filter
    // state as a manual selection; no separate or duplicated record surface is introduced.
    _filter = State(initialValue: BrandCollectionFilter(
      statuses: initialStatus.map { [$0] } ?? []
    ))
  }

  private var preferences: BrandPreferencesDocument { brandPreferencesController.document }

  private var userManagedBrandID: BrandID? {
    guard case .brand(let brandID) = scope else { return nil }
    guard preferences.preference(for: brandID)?.hasUserManagedIdentity == true else { return nil }
    return brandID
  }

  private var loadIdentity: String {
    let scopeID: String
    switch scope {
    case .brand(let brandID): scopeID = "brand:\(brandID.rawValue)"
    case .allEnabled: scopeID = "all-enabled"
    case .allIncludingDisabled: scopeID = "include-disabled"
    }
    let enabled = preferences.orderedBrands.filter(\.isEnabled).map(\.brandIDRaw).joined(separator: "|")
    return "\(scopeID)|\(enabled)"
  }

  private var scopedCans: [Can] {
    allCans.filter { scope.includes(brandID: $0.resolvedBrandID, preferences: preferences) }
  }

  private var availableBrandIDs: Set<BrandID> { Set(overlay.progress.map(\.id)) }

  private var availableAvailabilities: Set<DrinkAvailability> {
    Set(overlay.entries.compactMap(\.availability))
  }

  private var hasCatalogueEntries: Bool { overlay.entries.contains { $0.definition != nil } }

  private var packagingVariantFilterOptions: [PackagingVariantFilterOption] {
    var labelsByID: [UUID: String] = [:]
    for record in recordSnapshots {
      guard let id = record.packagingVariantID,
            let label = record.packagingVariantLabel else { continue }
      labelsByID[id] = label
    }
    return labelsByID.map { PackagingVariantFilterOption(id: $0.key, label: $0.value) }
      .sorted {
        let order = $0.label.localizedCaseInsensitiveCompare($1.label)
        return order == .orderedSame
          ? $0.id.uuidString < $1.id.uuidString
          : order == .orderedAscending
      }
  }

  private var allowsExactPackagingVariantFilter: Bool {
    Set(recordSnapshots.compactMap {
      $0.hasPackagingVariant ? $0.packagingFamilyIDRaw : nil
    }).count == 1
  }

  private var supportsCanTextureFilter: Bool {
    // Texture is a brand-level capability, so the filter only appears when at least one brand in
    // the current collection scope has enabled it.
    availableBrandIDs.contains {
      preferences.displaySettings(for: $0).showsCanTexture
    }
  }

  private var supportsCanStoryFilter: Bool {
    // Story filtering follows the same brand-level visibility setting used by can forms and
    // details, so the choice is hidden when no brand in the current scope supports stories.
    availableBrandIDs.contains {
      preferences.displaySettings(for: $0).showsStories
    }
  }

  private var hasVisibleTrackedCans: Bool {
    // Toolbar visibility needs one valid record, not an eager lookup of the entire collection.
    visibleEntries.contains { trackedCan(for: $0) != nil }
  }

  private var hasNoEnabledBrands: Bool {
    scope == .allEnabled && !preferences.orderedBrands.contains(where: \.isEnabled)
  }

  private var recordCaptureIdentity: Int {
    // Query membership changes a retained token; record observers publish scoped field edits.
    // Unchanged renders no longer hash every Can identity or the full packaging graph.
    var hasher = Hasher()
    hasher.combine(scope)
    hasher.combine(derivedRecords.membershipRevision(cans: allCans))
    hasher.combine(filter.missingDataOnly)
    hasher.combine(derivedRecords.revision(for: scope, preferences: preferences))
    // Variant definitions and assignments are separate entities, so their mutation clocks must
    // explicitly invalidate the detached Can snapshots used by filtering and search.
    hasher.combine(derivedRecords.packagingRevision(
      families: packagingFamilies, variants: packagingVariants, links: packagingLinks
    ))
    return hasher.finalize()
  }

  private var resultsPreferencesRevision: Int {
    // Only preferences that change result membership or filter capabilities participate. Theme,
    // navigation and display-only brand metadata cannot invalidate the cached collection result.
    var hasher = Hasher()
    for brand in preferences.orderedBrands {
      hasher.combine(brand.brandIDRaw)
      hasher.combine(brand.isEnabled)
      hasher.combine(brand.logicalOrder)
      hasher.combine(brand.showsCanTexture)
      hasher.combine(brand.showsStories)
    }
    return hasher.finalize()
  }

  private var resultsIdentity: Int {
    // The signature is scope and pack-version partitioned. Reading scalar record values is much
    // cheaper than rebuilding and sorting every catalogue overlay during unrelated view updates.
    var hasher = Hasher()
    hasher.combine(loadIdentity)
    hasher.combine(filter)
    hasher.combine(filter.rollingDateRule.flatMap { shelfDates.window(for: $0) })
    if filter.dateDrankBefore != nil { hasher.combine(shelfDates.calendar) }
    hasher.combine(smartShelfSession.generation)
    hasher.combine(smartShelfReferenceRevision)
    hasher.combine(smartShelfIssues)
    hasher.combine(debouncedSearchText)
    // Active searches use saved names without making a rename rebuild the record overlay.
    if !debouncedSearchText.isEmpty {
      hasher.combine(preferences.brands.map(\.displayName))
    }
    hasher.combine(wishlistFeaturesEnabled)
    hasher.combine(recordSnapshotRevision)
    hasher.combine(resultsPreferencesRevision)
    hasher.combine(hasCompletedRecordCapture)
    hasher.combine(hasCompletedCatalogueLoad)
    for (brandID, pack) in catalogueLoad.packsByBrand.sorted(by: {
      $0.key.rawValue < $1.key.rawValue
    }) {
      hasher.combine(brandID)
      hasher.combine(pack.packID)
      hasher.combine(pack.catalogueVersion)
    }
    for (brandID, error) in catalogueLoad.errorsByBrand.sorted(by: {
      $0.key.rawValue < $1.key.rawValue
    }) {
      hasher.combine(brandID)
      hasher.combine(error)
    }
    return hasher.finalize()
  }

  private var title: String {
    switch scope {
    case .brand(let brandID):
      return "\(preferences.displayName(for: brandID, registry: registry)) collection"
    case .allEnabled:
      return "All collections"
    case .allIncludingDisabled:
      return "All collections"
    }
  }

  private var searchPrompt: String {
    switch scope {
    case .brand(let brandID):
      return "Search \(brandName(brandID)) names, notes or barcodes"
    case .allEnabled:
      return "Search all enabled brands"
    case .allIncludingDisabled:
      return "Search all preserved brands"
    }
  }

  var body: some View {
    ZStack {
      SippedThemeBackground()
      ScrollView {
        VStack(spacing: 14) {
          smartShelfBanner
          if !searchText.isEmpty, !smartShelfSession.isActive {
            // iPhone search replaces the navigation actions while focused. Keep saving a plain
            // search reachable without pressing the native Close button, which clears its query.
            Button("Save as Smart Shelf", systemImage: "plus.rectangle.on.folder", action: prepareSmartShelfSave)
              .buttonStyle(SippedCapsuleButtonStyle(kind: .secondary))
              .accessibilityIdentifier("smart-shelf.save-search")
          }
          progressSummary
          activeExpeditionSummary
          catalogueNotices
          barcodeConflictNotice

          if !smartShelfIssues.isEmpty {
            ContentUnavailableView("Smart Shelf needs review", systemImage: "exclamationmark.circle",
              description: Text(smartShelfIssues.joined(separator: "\n")))
              .accessibilityIdentifier("smart-shelf.unavailable")
          } else if (isLoadingCatalogue || isCapturingRecords) && overlay.entries.isEmpty {
            ProgressView("Loading collection…")
              .frame(maxWidth: .infinity, minHeight: 380)
          } else if visibleEntries.isEmpty {
            emptyState
          } else {
            LazyVGrid(
              columns: usesCollectionShelf ? shelfColumns : gridColumns,
              spacing: usesCollectionShelf ? 14 : 16
            ) {
              ForEach(visibleEntries) { entry in
                collectionEntryButton(for: entry)
              }
            }
            .scrollTargetLayout()
            .padding(.horizontal, SippedPrimaryContentLayout.horizontalPadding)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .animation(.easeInOut(duration: 0.2), value: usesCollectionShelf)
          }
        }
        .padding(.top, 10)
        .sippedPrimaryContentWidth()
      }
      // The custom floating tab bar overlays the scroll view on iPhone. Reserve enough space for
      // the largest empty-state action to remain visible and tappable on its initial presentation.
      .sippedScrollableBottomInset(112)
      // At accessibility sizes the action is the critical recovery control. Bottom-align only the
      // genuinely empty collection's initial offset; populated and filtered collections stay top.
      .defaultScrollAnchor(
        dynamicTypeSize.isAccessibilitySize && scopedCans.isEmpty && !hasCatalogueEntries
          ? .bottom : .top,
        for: .initialOffset
      )
      .scrollPosition($collectionScrollPosition)
      // Store normalized progress so a filter can restore the same relative point even when the
      // new result set has a different content height.
      .onScrollGeometryChange(for: CGFloat.self) { geometry in
        let scrollableHeight = max(geometry.contentSize.height - geometry.containerSize.height, 0)
        guard scrollableHeight > 0 else { return 0 }
        let offset = geometry.contentOffset.y + geometry.contentInsets.top
        return min(max(offset / scrollableHeight, 0), 1)
      } action: { _, progress in
        collectionScrollProgress = progress
      }
    }
    .navigationTitle(title)
    .sippedInlineNavigationTitle()
    .toolbar {
      ToolbarItem(placement: .principal) {
        BrandScopeSwitcher(
          scope: scope,
          includesAllEnabled: true,
          select: { selected in
            smartShelfSession.clear()
            smartShelfSession.scopeOverride = nil
            selectScope(selected)
          },
          manageBrands: manageBrands
        )
      }
      ToolbarItemGroup(placement: .primaryAction) {
        collectionToolbarActions
      }
    }
    .searchable(text: $searchText, prompt: searchPrompt)
    .task(id: searchText) {
      // Search remains responsive while rapid keystrokes cancel this structured delay before any
      // catalogue overlay/filter work begins.
      try? await Task.sleep(for: .milliseconds(220))
      guard !Task.isCancelled else { return }
      #if os(macOS)
      // Preserve the macOS empty-query rule, but pass meaningful input through unchanged so text
      // folding cannot remove barcode punctuation or convert Unicode numerals before validation.
      debouncedSearchText = MacCollectionSearchPresentation.lookupQuery(searchText)
      #else
      debouncedSearchText = searchText
      #endif
    }
    .sheet(isPresented: $showingSmartShelves) {
      SmartShelvesLibraryView(environment: smartShelfEnvironment, apply: applySmartShelf)
    }
    .smartShelfDateClock($shelfDates)
    .task(id: initialShelfID) { refreshSmartShelfReferences() }
    .sheet(item: $smartShelfSaveDraft) { draft in
      SmartShelfNameSheet(title: "Save as Smart Shelf",
        scopeName: smartShelfEnvironment.scopeName(draft.criteria.scope),
        summary: smartShelfEnvironment.summary(draft.criteria),
        save: { try saveNewSmartShelf(name: $0, criteria: draft.criteria) })
    }
    .sheet(isPresented: $showingSmartShelfRepair) {
      if let recipe = smartShelfSession.working {
        SmartShelfRepairView(recipe: recipe, environment: smartShelfEnvironment) { repaired in
          smartShelfSession.working = repaired
          smartShelfSession.captureError = nil
          smartShelfSession.scopeOverride = repaired.scope
          smartShelfSession.generation &+= 1
          filter = smartShelfEnvironment.resolve(repaired).filter
          searchText = repaired.query
          debouncedSearchText = repaired.query
        }
      }
    }
    .onChange(of: smartShelfReferenceRevision) { _, _ in
      refreshSmartShelfReferences()
    }
    .onChange(of: searchText) { _, text in
      if smartShelfSession.isActive { smartShelfSession.working?.query = text }
    }
    .sheet(isPresented: $showingFilters) {
      CompactBrandCollectionFilterSheet(
        filter: $filter,
        scope: scope,
        preferences: preferences,
        brandIDs: availableBrandIDs,
        flavourOptions: collectionTagOptions(\.flavourNames),
        editionOptions: collectionTagOptions(\.editionNames),
        specialTagOptions: collectionOptions(\.specialTagNames),
        contextTagOptions: collectionOptions(\.contextTagNames),
        availableAvailabilities: availableAvailabilities,
        supportsCanTexture: supportsCanTextureFilter,
        supportsCanStory: supportsCanStoryFilter,
        hasCatalogueEntries: hasCatalogueEntries,
        packagingVariantOptions: packagingVariantFilterOptions,
        allowsExactPackagingVariant: allowsExactPackagingVariantFilter
      )
    }
    .sheet(item: $addRequest) { request in
      // A concrete brand context is captured before presentation, so a scope switch cannot create
      // the record under a different brand while the form is open.
      CanFormView(
        trackingContext: TrackingRecordContext(brandID: request.brandID),
        onSave: { saveToast = $0 }
      )
    }
    .sheet(item: $editingCan) { can in
      CanFormView(
        can: can,
        trackingContext: TrackingRecordContext(can: can),
        onSave: { saveToast = $0 }
      )
    }
    .sheet(item: $noteCan) { can in
      QuickNoteSheet(can: can) {
        saveToast = SaveToastPayload(message: "note tucked away", systemImage: "note.text")
      }
    }
    .sheet(isPresented: $showingMassEdit, onDismiss: endSelection) {
      MassEditSheet(
        selectedCans: allCans.filter { selectedCanIDs.contains($0.persistentModelID) },
        onDelete: endSelection
      )
    }
    .task(id: loadIdentity) {
      if usesInitialCatalogue {
        usesInitialCatalogue = false
        return
      }
      hasCompletedCatalogueLoad = false
      isLoadingCatalogue = true
      await presentationReadiness.waitForMaterialFrame()
      guard !Task.isCancelled else { return }
      let trace = CollectionPerformanceTrace.beginCatalogueLoad()
      let loaded = await CatalogueRepository.shared.load(
        scope: scope,
        preferences: preferences
      )
      CollectionPerformanceTrace.endCatalogueLoad(trace)
      guard !Task.isCancelled else { return }
      catalogueLoad = loaded
      isLoadingCatalogue = false
      hasCompletedCatalogueLoad = true
    }
    .task(id: recordCaptureIdentity) {
      if usesInitialRecords {
        usesInitialRecords = false
        return
      }
      hasCompletedRecordCapture = false
      isCapturingRecords = true
      await presentationReadiness.waitForMaterialFrame()
      guard !Task.isCancelled else { return }
      let trace = CollectionPerformanceTrace.beginSnapshotConstruction()
      let requestedCans = scopedCans
      let photoRecordIDs: Set<PersistentIdentifier>?
      if filter.missingDataOnly {
        do {
          // Missing Data is the only result criterion that needs photo presence. A predicate fetch
          // after the first committed frame lets SQLite answer null membership without copying the
          // external-storage bytes into every record snapshot.
          let descriptor = FetchDescriptor<Can>(
            predicate: #Predicate<Can> { can in can.photoData != nil }
          )
          photoRecordIDs = Set(try modelContext.fetch(descriptor).map(\.persistentModelID))
        } catch {
          CollectionPerformanceTrace.endSnapshotConstruction(
            trace,
            recordCount: requestedCans.count,
            cacheHit: false
          )
          collectionLoadError = error.localizedDescription
          isCapturingRecords = false
          return
        }
      } else {
        photoRecordIDs = nil
      }
      let capture = await derivedRecords.capture(
        cans: requestedCans,
        allRecordIDs: Set(allCans.map(\.persistentModelID)),
        photoRecordIDs: photoRecordIDs
      )
      guard let capture else {
        CollectionPerformanceTrace.endSnapshotConstruction(
          trace,
          recordCount: requestedCans.count,
          cacheHit: false
        )
        return
      }
      CollectionPerformanceTrace.endSnapshotConstruction(
        trace,
        recordCount: capture.records.count,
        cacheHit: capture.wasCacheHit
      )
      guard !Task.isCancelled else { return }
      recordSnapshots = BrandCollectionPackagingProjection.apply(
        to: capture.records,
        families: packagingFamilies,
        variants: packagingVariants,
        links: packagingLinks
      )
      // The live index contains references only; expensive editable fields remain in value
      // snapshots, and visible cards resolve exact duplicate identities in O(1).
      liveRecordIndex = BrandCollectionLiveRecordIndex(cans: requestedCans)
      recordSnapshotRevision &+= 1
      isCapturingRecords = false
      hasCompletedRecordCapture = true
    }
    .task(id: resultsIdentity) {
      if usesInitialResults {
        usesInitialResults = false
        reportVisibleRecordOrder(visibleEntries.compactMap { trackedCan(for: $0)?.persistentModelID })
        return
      }
      guard hasCompletedRecordCapture, hasCompletedCatalogueLoad else { return }
      await refreshResults()
    }
    .onChange(of: wishlistFeaturesEnabled, initial: true) { _, isEnabled in
      // A deep link or already-open filter cannot retain a now-invisible wishlist criterion.
      guard !smartShelfSession.isActive else { return }
      filter.statuses = WishlistFeatureVisibility.sanitisedStatuses(
        filter.statuses,
        isEnabled: isEnabled
      )
    }
    .onChange(of: filter) { oldFilter, newFilter in
      // Only an actual filter edit carries scroll progress; search, sorting and data refreshes
      // retain their established scroll behaviour.
      if oldFilter != newFilter {
        pendingFilterScrollProgress = collectionScrollProgress
        captureSmartShelfWorkingFilter(newFilter)
      }
    }
    .onChange(of: scope) { oldScope, newScope in
      guard oldScope != newScope, !smartShelfSession.isActive else { return }
      // A brand-specific phrase should not silently constrain an unrelated brand after switching.
      // Compatible filters remain staged and the repository reconciles only unsupported values.
      searchText = ""
      debouncedSearchText = ""
      searchResponse = .empty
    }
    .saveToast($saveToast)
    .alert("Could not save changes", isPresented: Binding(
      get: { saveError != nil },
      set: { if !$0 { saveError = nil } }
    )) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(saveError ?? "Please try again.")
    }
    .alert("Could not load collection", isPresented: Binding(
      get: { collectionLoadError != nil },
      set: { if !$0 { collectionLoadError = nil } }
    )) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(collectionLoadError ?? "Please try again.")
    }
    .safeAreaInset(edge: .bottom) {
      if isSelecting, !selectedCanIDs.isEmpty {
        selectionBottomBar
      }
    }
    .sippedNavBarStyle()
    .overlay(alignment: .topLeading) {
      ZStack {
        CollectionTransitionPerformanceOverlay(
          readiness: presentationReadiness,
          transitionID: transitionID
        )
        // Collection's own overlay reports rich push readiness. The shared probes add the system
        // motion boundary for that push, material readiness when a Detail pop returns here, and a
        // source-side coordinator hook for the final pop. The root view is already mounted behind
        // Collection, so its tiny representable cannot reliably join the NavigationStack's pop
        // coordinator; the disappearing Collection controller can.
        SippedTransitionDestinationProbe(
          scenarios: [.collectionPush],
          marksFirstFrameAndInteractive: false
        )
        SippedTransitionDestinationProbe(
          scenarios: [.detailPop],
          marksFirstFrameAndInteractive: true
        )
        SippedTransitionDestinationProbe(
          scenarios: [.collectionPop],
          marksFirstFrameAndInteractive: false
        )
      }
    }
    .onDisappear {
      if let transitionID {
        CollectionPerformanceTrace.cancelTransition(transitionID)
      }
    }
  }

  private var smartShelfRows: [SmartShelfMutationValue] {
    smartShelfMutations.map(SmartShelfStore.value)
  }

  private var smartShelfEnvironment: SmartShelfReferenceEnvironment {
    let facts = catalogueLoad.packsByBrand.flatMap { brand, pack in
      pack.drinks.flatMap { drink -> [SmartShelfReference] in
        var references: [SmartShelfReference] = []
        if let name = drink.flavour { references.append(.init(kind: "catalogue-flavour", brandID: brand, name: name)) }
        if let name = drink.edition { references.append(.init(kind: "catalogue-edition", brandID: brand, name: name)) }
        return references
      }
    }
    return SmartShelfReferenceEnvironment(
      preferences: preferences,
      tags: smartShelfTags.map {
        SmartShelfReference(kind: $0.kindRaw, id: $0.syncID,
          brandID: $0.kind == .special ? nil : $0.resolvedBrandID, name: $0.name)
      },
      contexts: ContextTagCatalogueStore.document(from: contextCatalogueData).presets.map {
        SmartShelfReference(kind: $0.kind.rawValue, id: $0.id, name: $0.name)
      },
      variants: packagingVariants.filter { variant in
        !variant.isTombstoned && packagingFamilies.contains {
          !$0.isTombstoned && $0.familyIDRaw == variant.familyIDRaw && $0.brandIDRaw == variant.brandIDRaw
        }
      }.map { .init(brandID: BrandID(rawValue: $0.brandIDRaw), familyID: $0.familyIDRaw, variantID: $0.syncID) },
      catalogueFacts: Set(facts), catalogueBrandIDs: Set(catalogueLoad.packsByBrand.keys),
      wishlistEnabled: wishlistFeaturesEnabled
    )
  }

  private var smartShelfIssues: [String] {
    guard smartShelfSession.isActive else { return [] }
    return smartShelfSession.issues(environment: smartShelfEnvironment, rows: smartShelfRows)
  }

  private var smartShelfReferenceRevision: Int {
    guard smartShelfSession.isActive else { return 0 }
    // Only the active recipe is resolved. Shelf counts/results are never calculated for the library.
    var hasher = Hasher()
    let environment = smartShelfEnvironment
    hasher.combine(environment.tags)
    hasher.combine(environment.contexts)
    hasher.combine(environment.variants)
    hasher.combine(environment.catalogueFacts)
    hasher.combine(wishlistFeaturesEnabled)
    hasher.combine(resultsPreferencesRevision)
    for row in smartShelfRows { hasher.combine(row.id); hasher.combine(row.isDeleted) }
    return hasher.finalize()
  }

  @ViewBuilder
  private var smartShelfMenuActions: some View {
    Button("Smart Shelves", systemImage: "books.vertical") { showingSmartShelves = true }
      .accessibilityIdentifier("smart-shelf.library")
    Button(smartShelfSession.isActive ? "Save as New" : "Save as Smart Shelf", systemImage: "plus.rectangle.on.folder") {
      prepareSmartShelfSave()
    }
    .accessibilityIdentifier("smart-shelf.save-as")
    if smartShelfSession.isActive {
      Button("Update Shelf", systemImage: "checkmark.circle", action: updateSmartShelf)
        .accessibilityIdentifier("smart-shelf.menu-update")
        .disabled(!smartShelfSession.isModified || !smartShelfIssues.isEmpty)
      Button("Revert", systemImage: "arrow.uturn.backward", action: revertSmartShelf)
        .accessibilityIdentifier("smart-shelf.menu-revert")
    }
    Button("Clear Current View", systemImage: "xmark.circle", action: clearSmartShelfView)
      .accessibilityIdentifier("smart-shelf.clear")
  }

  @ViewBuilder
  private var smartShelfBanner: some View {
    if smartShelfSession.requestedShelfID != nil {
      Button(action: clearSmartShelfView) {
        // Unavailable shortcut destinations must keep their recovery action inside its button
        // even when accessibility text wraps onto several lines.
        Text("Clear unavailable shelf")
          .fixedSize(horizontal: false, vertical: true)
          .multilineTextAlignment(.center)
      }
      .buttonStyle(SippedCapsuleButtonStyle(kind: .secondary))
      .accessibilityIdentifier("smart-shelf.clear-unavailable")
    }
    if let source = smartShelfSession.source {
      VStack(alignment: .leading, spacing: 10) {
        Label(source.definition?.name ?? "Smart Shelf", systemImage: "books.vertical.fill")
          .font(.headline)
          .accessibilityIdentifier("smart-shelf.active-name")
        if let newest = SmartShelfMerge.winners(smartShelfRows).first(where: { $0.shelfID == source.shelfID }),
           newest.id != source.id, !newest.isDeleted {
          Text("The saved shelf changed. Revert to load its latest recipe, or Save as New to keep this view.")
            .font(.footnote)
        }
        Text(smartShelfSession.isModified ? "Unsaved variation" : "Saved Smart Shelf")
          .font(.subheadline.weight(.semibold))
          .accessibilityIdentifier("smart-shelf.state")
        if let recipe = smartShelfSession.working {
          Text(smartShelfEnvironment.scopeName(recipe.scope))
          Text(smartShelfEnvironment.summary(recipe, dates: shelfDates)).font(.caption)
        }
        if smartShelfIssues.isEmpty {
          Text(visibleEntries.isEmpty ? "No drinks match this view." : "\(visibleEntries.count) matching \(visibleEntries.count == 1 ? "drink" : "drinks")")
            .font(.caption)
        } else {
          Label("Needs review", systemImage: "exclamationmark.circle")
            .foregroundStyle(SippedThemeColor.warningText)
        }
        FlowLayout(spacing: 8, lineSpacing: 8) { smartShelfBannerActions }
          .buttonStyle(SippedCapsuleButtonStyle(kind: .secondary))
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(14)
      .sippedGlassCardStyle(cornerRadius: 18)
      // Saved-view text shares the collection palette rather than the system text colour.
      .foregroundStyle(SippedThemeColor.primaryText)
      .padding(.horizontal, SippedPrimaryContentLayout.horizontalPadding)
    }
  }

  @ViewBuilder
  private var smartShelfBannerActions: some View {
    if !smartShelfIssues.isEmpty, smartShelfSession.working != nil {
      Button("Review Shelf") { showingSmartShelfRepair = true }
    }
    if smartShelfSession.isModified {
      Button("Update Shelf", action: updateSmartShelf).disabled(!smartShelfIssues.isEmpty)
        .accessibilityIdentifier("smart-shelf.update")
      Button("Save as New", action: prepareSmartShelfSave)
        .accessibilityIdentifier("smart-shelf.save-as-active")
      Button("Revert", action: revertSmartShelf).accessibilityIdentifier("smart-shelf.revert")
    }
    Button("Smart Shelves") { showingSmartShelves = true }
      .accessibilityIdentifier("smart-shelf.active-library")
    Button("Clear", action: clearSmartShelfView).accessibilityIdentifier("smart-shelf.clear-active")
  }

  private func applySmartShelf(_ row: SmartShelfMutationValue) {
    smartShelfSession.apply(row)
    usesInitialResults = false
    visibleEntries = []
    searchResponse = .empty
    reportVisibleRecordOrder([])
    searchText = smartShelfSession.working?.query ?? ""
    debouncedSearchText = searchText
    if let recipe = smartShelfSession.working { filter = smartShelfEnvironment.resolve(recipe).filter }
    endSelection()
  }

  private func refreshSmartShelfReferences() {
    if let id = smartShelfSession.requestedShelfID,
       let current = SmartShelfMerge.winners(smartShelfRows).first(where: { $0.shelfID == id }) {
      applySmartShelf(current)
    }
    guard let recipe = smartShelfSession.working, smartShelfSession.captureError == nil else { return }
    let resolution = smartShelfEnvironment.resolve(recipe)
    // A transient hydration gap blocks results; it never replaces the saved or working recipe.
    if resolution.issues.isEmpty { filter = resolution.filter }
  }

  private func captureSmartShelfWorkingFilter(_ changed: BrandCollectionFilter) {
    guard smartShelfSession.isActive, let working = smartShelfSession.working else { return }
    // Programmatic application/rename resolution is already represented by the durable recipe.
    let resolution = smartShelfEnvironment.resolve(working)
    guard resolution.filter != changed else { return }
    guard resolution.issues.isEmpty else {
      saveError = "Review the unavailable shelf restrictions before editing this view."
      filter = resolution.filter
      return
    }
    do {
      smartShelfSession.working = try smartShelfEnvironment.capture(scope: scope, query: searchText, filter: changed)
      smartShelfSession.captureError = nil
    } catch { smartShelfSession.captureError = error.localizedDescription }
  }

  private func prepareSmartShelfSave() {
    do {
      let recipe = try smartShelfSession.isActive
        ? smartShelfSession.recipeForSaving(environment: smartShelfEnvironment, query: searchText)
        : smartShelfEnvironment.capture(scope: scope, query: searchText, filter: filter)
      smartShelfSaveDraft = SmartShelfSaveDraft(criteria: recipe)
    } catch { saveError = error.localizedDescription }
  }

  private func saveNewSmartShelf(name: String, criteria: SmartShelfCriteria) throws {
    let existing = SmartShelfMerge.shelves(try SmartShelfStore.rows(in: ModelContext(modelContext.container)))
    let definition = SmartShelfDefinition(id: UUID(), name: name,
      order: (existing.map(\.order).max() ?? -1) + 1, criteriaData: try criteria.encoded())
    try SmartShelfStore.save(definition, in: modelContext)
    if let saved = try SmartShelfStore.rows(in: ModelContext(modelContext.container)).first(where: { $0.shelfID == definition.id }) {
      applySmartShelf(saved)
    }
  }

  private func updateSmartShelf() {
    guard let source = smartShelfSession.source, var definition = source.definition,
          let recipe = smartShelfSession.working else { return }
    do {
      guard smartShelfIssues.isEmpty else { throw SmartShelfError.invalid(smartShelfIssues.joined(separator: "\n")) }
      definition.criteriaData = try recipe.encoded()
      try SmartShelfStore.save(definition, expectedEventID: source.id, in: modelContext)
      revertSmartShelf()
    } catch { saveError = error.localizedDescription }
  }

  private func revertSmartShelf() {
    guard let id = smartShelfSession.source?.shelfID else { return }
    do {
      if let current = SmartShelfMerge.winners(try SmartShelfStore.rows(in: ModelContext(modelContext.container)))
        .first(where: { $0.shelfID == id }) { applySmartShelf(current) }
    } catch { saveError = error.localizedDescription }
  }

  private func clearSmartShelfView() {
    let clearedScope = scope
    smartShelfSession.clear()
    smartShelfSession.scopeOverride = nil
    filter = BrandCollectionFilter()
    searchText = ""
    debouncedSearchText = ""
    if initialShelfID != nil {
      // Clearing an ID-routed shelf also leaves its durable route, otherwise Last Destination
      // would unexpectedly reopen that shelf after the person explicitly cleared it.
      selectScope(clearedScope)
    }
  }

  private var selectedBrandID: BrandID? {
    guard case .brand(let brandID) = scope else { return nil }
    return brandID
  }

  @ViewBuilder
  private var collectionToolbarActions: some View {
    if usesCompactToolbar {
      compactToolbarMenu
    } else {
      regularToolbarActions
    }
  }

  private var compactToolbarMenu: some View {
    Menu {
      if isSelecting {
        Button {
          showingMassEdit = true
        } label: {
          Label("Mass Edit…", systemImage: "slider.horizontal.3")
        }
        .disabled(selectedCanIDs.isEmpty)

        ForEach(WishlistFeatureVisibility.statuses(isEnabled: wishlistFeaturesEnabled)) { status in
          Button {
            bulkChangeStatus(to: status)
          } label: {
            Label("Set \(status.rawValue)", systemImage: status.systemImage)
          }
        }

        Divider()
        Button("Finish Selecting", action: endSelection)
      } else {
        if let brandID = userManagedBrandID {
          Button {
            addRequest = BrandCollectionAddRequest(brandID: brandID)
          } label: {
            Label("Add \(drinkSingular(for: brandID))", systemImage: "plus.circle.fill")
          }
        }

        // Keep everyday collection actions ahead of expedition and saved-view actions.
        Button { if smartShelfIssues.isEmpty { showingFilters = true } } label: {
          Label("Filter and Sort", systemImage: filter.isActive
            ? "line.3.horizontal.decrease.circle.fill"
            : "line.3.horizontal.decrease.circle")
        }

        if hasVisibleTrackedCans {
          Button(action: beginSelection) {
            Label("Select Drinks", systemImage: "checkmark.circle")
          }
        }

        if let brandID = selectedBrandID,
          preferences.supports(.expeditions, for: brandID)
        {
          Button {
            navigationPath.append(.expeditions(brandID))
          } label: {
            Label("Expedition Packs", systemImage: "person.text.rectangle.fill")
          }
        }

        smartShelfMenuActions
      }
    } label: {
      Label("Collection actions", systemImage: "ellipsis.circle")
        .labelStyle(.iconOnly)
        .frame(minWidth: 44, minHeight: 44)
    }
    .accessibilityLabel(isSelecting ? "Selection actions" : "Collection actions")
    .accessibilityValue(isSelecting ? "\(selectedCanIDs.count) selected" : "")
    .accessibilityIdentifier("collection-toolbar.overflow")
  }

  @ViewBuilder
  private var regularToolbarActions: some View {
    if isSelecting {
      Menu {
        Button {
          showingMassEdit = true
        } label: {
          Label("Mass Edit…", systemImage: "slider.horizontal.3")
        }
        .disabled(selectedCanIDs.isEmpty)

        Divider()
        ForEach(WishlistFeatureVisibility.statuses(isEnabled: wishlistFeaturesEnabled)) { status in
          Button {
            bulkChangeStatus(to: status)
          } label: {
            Label("Set \(status.rawValue)", systemImage: status.systemImage)
          }
        }
      } label: {
        Label("Actions", systemImage: "ellipsis.circle")
      }
      .disabled(selectedCanIDs.isEmpty)

      Button("Done", action: endSelection)
    } else {
      if let brandID = userManagedBrandID {
        Button {
          addRequest = BrandCollectionAddRequest(brandID: brandID)
        } label: {
          Label("Add \(drinkSingular(for: brandID))", systemImage: "plus.circle.fill")
        }
      }

      if let brandID = selectedBrandID,
        preferences.supports(.expeditions, for: brandID)
      {
        Button {
          navigationPath.append(.expeditions(brandID))
        } label: {
          Label("Expedition packs", systemImage: "person.text.rectangle.fill")
        }
      }

      Menu { smartShelfMenuActions } label: {
        Label("Smart Shelves", systemImage: "books.vertical")
      }
      .accessibilityIdentifier("smart-shelf.regular-menu")
      Button { if smartShelfIssues.isEmpty { showingFilters = true } } label: {
        Label("Filter and sort", systemImage: filter.isActive
          ? "line.3.horizontal.decrease.circle.fill"
          : "line.3.horizontal.decrease.circle")
      }
      .accessibilityLabel("Filter and sort")
      .accessibilityIdentifier("collection-toolbar.filter")
      .accessibilityValue("\(filter.activeFilterCount) active filters")

      if hasVisibleTrackedCans {
        Button(action: beginSelection) {
          Label("Select drinks", systemImage: "checkmark.circle")
        }
      }
    }
  }

  private func collectionEntryButton(for entry: BrandCollectionEntry) -> some View {
    let can = trackedCan(for: entry)
    return Button {
      handleCollectionEntryTap(entry, trackedCan: can)
    } label: {
      collectionCardWithSelection(for: entry, trackedCan: can)
    }
    .buttonStyle(.plain)
    .sippedPressableCard()
    // Stable backup identity lets UI automation select one physical record even when several
    // cards intentionally share the same drink and family display names.
    .accessibilityIdentifier(
      can.map { "brand-collection.record.\($0.backupID.uuidString.lowercased())" }
        ?? "brand-collection.catalogue.\(entry.id)"
    )
    // The Button is the final accessibility element on iOS, so repeat the card's meaningful
    // semantics here instead of allowing decorative rating labels to become its entire value.
    .accessibilityLabel(collectionEntryAccessibilityLabel(for: entry))
    .accessibilityValue(collectionEntryAccessibilityValue(for: entry))
    // A local tap can safely carry exact SwiftData identity even when the durable backup ID is
    // duplicated. Only a detached snapshot with no live match remains non-interactive.
    .disabled(entry.record != nil && can == nil)
    .contextMenu {
      if !isSelecting, let can {
        trackedRecordActions(for: can)
      }
    }
    .accessibilityHint(
      entry.record != nil && can == nil
        ? "This saved record cannot open until its identity is repaired."
        : isSelecting && can == nil
          ? "Catalogue-only drinks cannot be selected for personal record actions."
          : ""
    )
  }

  private func collectionEntryAccessibilityLabel(for entry: BrandCollectionEntry) -> String {
    var parts = [brandName(entry.brandID), entry.displayName]
    if let variantLabel = entry.record?.packagingVariantLabel {
      parts.append("packaging variant \(variantLabel)")
    }
    return parts.joined(separator: ", ")
  }

  private func collectionEntryAccessibilityValue(for entry: BrandCollectionEntry) -> String {
    var parts: [String] = []
    if entry.hasAmbiguousRecordIdentity {
      parts.append("Identity needs recovery")
    } else if let status = entry.status,
              WishlistFeatureVisibility.presents(
                status: status,
                isEnabled: wishlistFeaturesEnabled
              ) {
      parts.append(status.rawValue)
    } else if entry.status == nil {
      parts.append("Not tracked")
    }
    if entry.rating > 0 { parts.append("rating \(entry.rating.formatted()) out of 5") }
    if entry.isFavourite { parts.append("favourite") }
    parts.append(contentsOf: entry.editionNames + entry.flavourNames + entry.specialTagNames)
    return parts.joined(separator: ", ")
  }

  private func handleCollectionEntryTap(
    _ entry: BrandCollectionEntry,
    trackedCan: Can?
  ) {
    if isSelecting {
      if let trackedCan { toggleSelection(for: trackedCan) }
    } else {
      open(entry)
    }
  }

  private func collectionCardWithSelection(
    for entry: BrandCollectionEntry,
    trackedCan: Can?
  ) -> some View {
    let isSelected = trackedCan.map { selectedCanIDs.contains($0.persistentModelID) } ?? false
    let cornerRadius: CGFloat = usesCollectionShelf ? 8 : 16
    return collectionCard(for: entry)
      .overlay {
        if isSelecting, trackedCan != nil {
          RoundedRectangle(cornerRadius: cornerRadius)
            .fill(
              isSelected
                ? AnyShapeStyle(SippedThemeColor.success.opacity(0.12))
                : AnyShapeStyle(Color.clear)
            )
          RoundedRectangle(cornerRadius: cornerRadius)
            .stroke(
              isSelected ? SippedThemeColor.success : SippedThemeColor.surfaceStroke,
              lineWidth: isSelected ? 3 : 1
            )
        }
      }
      .overlay(alignment: .topLeading) {
        if isSelecting, trackedCan != nil {
          Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .font(.title2.weight(.bold))
            .foregroundStyle(
              isSelected ? SippedThemeColor.success : SippedThemeColor.secondaryText
            )
            .padding(8)
        }
      }
  }

  private var selectionBottomBar: some View {
    HStack(spacing: 10) {
      Button {
        showingMassEdit = true
      } label: {
        Label("Mass Edit", systemImage: "slider.horizontal.3")
          .frame(maxWidth: .infinity)
      }
      .sippedPrimaryAction()

      Menu {
        ForEach(WishlistFeatureVisibility.statuses(isEnabled: wishlistFeaturesEnabled)) { status in
          Button {
            bulkChangeStatus(to: status)
          } label: {
            Label(status.rawValue, systemImage: status.systemImage)
          }
        }
      } label: {
        Label("Status", systemImage: "tag")
          .frame(maxWidth: .infinity)
      }
      .sippedSecondaryAction()
    }
    .padding(.horizontal, 16)
    .padding(.top, 12)
    .padding(.bottom, 10)
    .background(.regularMaterial)
    .overlay(Rectangle().fill(SippedThemeColor.surfaceStroke).frame(height: 1), alignment: .top)
  }

  private func beginSelection() {
    SippedHaptics.selection()
    isSelecting = true
  }

  private func endSelection() {
    isSelecting = false
    selectedCanIDs.removeAll()
  }

  private func toggleSelection(for can: Can) {
    SippedHaptics.selection()
    if selectedCanIDs.contains(can.persistentModelID) {
      selectedCanIDs.remove(can.persistentModelID)
    } else {
      selectedCanIDs.insert(can.persistentModelID)
    }
  }

  private func bulkChangeStatus(to status: CanStatus) {
    let selected = allCans.filter { selectedCanIDs.contains($0.persistentModelID) }
    selected.forEach { $0.transition(to: status, recordsDrankNow: status == .drank) }

    do {
      try modelContext.saveWithRollback()
      for can in selected {
        let event = TrackingActivityEvent(
          brandID: can.resolvedBrandID,
          backupID: can.backupID,
          kind: .statusChanged,
          drinkNameSnapshot: can.name,
          statusRaw: can.status.rawValue
        )
        Task { try? await TrackingActivityStore.shared.record(event) }
      }
      SippedHaptics.notification(.success)
      endSelection()
    } catch {
      saveError = error.localizedDescription
    }
  }

  @ViewBuilder
  private func collectionCard(for entry: BrandCollectionEntry) -> some View {
    if let can = trackedCan(for: entry) {
      // Persisted records keep the established photo, rating, favourite and status presentation;
      // catalogue-only entries use the same grid slot with factual Sipped-owned artwork.
      if usesCollectionShelf {
        CollectionShelfCard(can: can, favouriteStyle: collectionShelfFavouriteStyle)
      } else {
        CanGridItem(can: can)
      }
    } else if usesCollectionShelf {
      BrandCollectionShelfCard(
        entry: entry,
        brandName: brandName(entry.brandID),
        alwaysShowsBrand: scope != .brand(entry.brandID)
      )
    } else {
      BrandCollectionCard(
        entry: entry,
        brandName: brandName(entry.brandID),
        alwaysShowsBrand: scope != .brand(entry.brandID)
      )
    }
  }

  @ViewBuilder
  private var activeExpeditionSummary: some View {
    if let brandID = selectedBrandID,
      let activePack = ExpeditionStore.activePack(for: brandID, among: expeditionPacks)
    {
      Button {
        navigationPath.append(
          .expeditionPack(brandID: brandID, instanceID: activePack.instanceID)
        )
      } label: {
        ActiveExpeditionCard(
          pack: activePack,
          cans: scopedCans,
          associations: expeditionAssociations,
          preparedSummary: expeditionSummaries.summary(pack: activePack, cans: scopedCans,
            associations: expeditionAssociations)
        )
      }
      .buttonStyle(.plain)
      .padding(.horizontal, SippedPrimaryContentLayout.horizontalPadding)
    }
  }

  @ViewBuilder
  private var progressSummary: some View {
    if !overlay.progress.isEmpty {
      VStack(spacing: 10) {
        ForEach(overlay.progress) { progress in
          VStack(alignment: .leading, spacing: 2) {
            Text(brandName(progress.id)).font(.subheadline.bold())
            // The collection header reports the same user-owned record totals for every brand.
            Text("\(progress.trackedCount) tracked • \(progress.drankCount) drank")
              .font(.caption)
              #if os(macOS)
              // The themed secondary colour failed the macOS contrast audit on this glass card.
              .foregroundStyle(SippedThemeColor.primaryText)
              #else
              .foregroundStyle(SippedThemeColor.secondaryText)
              #endif
            let variantCount = Set(recordSnapshots.compactMap { record in
              record.brandID == progress.id && record.hasPackagingVariant
                ? record.packagingVariantID
                : nil
            }).count
            if variantCount > 0 {
              Text("Packaging variants collected: \(variantCount)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(SippedThemeColor.secondaryText)
                .accessibilityLabel("Packaging variants collected, \(variantCount)")
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      .padding(14)
      .sippedGlassCardStyle(cornerRadius: 18)
      .padding(.horizontal, SippedPrimaryContentLayout.horizontalPadding)
    }
  }

  @ViewBuilder
  private var catalogueNotices: some View {
    ForEach(catalogueLoad.statesByBrand.keys.sorted { $0.rawValue < $1.rawValue }, id: \.self) { brandID in
      if let message = catalogueNotice(for: brandID) {
        Label(message, systemImage: "info.circle.fill")
          .font(.footnote)
          .foregroundStyle(SippedThemeColor.secondaryText)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, SippedPrimaryContentLayout.horizontalPadding)
      }
    }
  }

  @ViewBuilder
  private var barcodeConflictNotice: some View {
    if let conflict = searchResponse.barcodeConflict {
      VStack(alignment: .leading, spacing: 8) {
        Label(
          "Barcode matches \(conflict.results.count) drinks — choose one",
          systemImage: "barcode.viewfinder"
        )
        .font(.headline)
        ForEach(conflict.results) { result in
          Button {
            openSearchConflict(result)
          } label: {
            HStack {
              VStack(alignment: .leading, spacing: 2) {
                Text(result.document.canonicalName)
                  .font(.subheadline.weight(.semibold))
                Text(brandName(result.brandID))
                  .font(.caption)
                  .foregroundStyle(SippedThemeColor.secondaryText)
              }
              Spacer()
              Image(systemName: "chevron.right")
                .font(.caption.bold())
            }
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          // Ambiguous duplicate IDs remain visible for recovery, but cannot be opened safely.
          .disabled(result.route == nil)
          .accessibilityLabel(
            "Open \(result.document.canonicalName), \(brandName(result.brandID))"
          )
        }
        Text("Sipped will never guess which brand or drink this barcode belongs to.")
          .font(.caption)
          .foregroundStyle(SippedThemeColor.secondaryText)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(14)
      .sippedGlassCardStyle(cornerRadius: 18)
      .padding(.horizontal, SippedPrimaryContentLayout.horizontalPadding)
      .accessibilityElement(children: .contain)
    }
  }

  private func openSearchConflict(_ result: BrandSearchResult) {
    guard let route = result.route else { return }
    SippedHaptics.selection()
    if case .record(let brandID, let backupID) = result.id,
      let can = uniqueTrackingRecord(brandID: brandID, backupID: backupID, in: allCans)
    {
      openTrackedRecord(can)
    } else {
      navigationPath.append(route)
    }
  }

  private var emptyStateDescription: String {
    if hasNoEnabledBrands {
      return "Enable a brand from Brand & Fridge in Settings before searching all collections."
    }
    if filter.hasInvalidDateRange {
      return "The After date must be on or before the Before date. Correct the range in Filter & Sort."
    }
    if filter.isActive && !hasPresentationSearchQuery {
      return "The current filters exclude every drink. Clear them or adjust Filter & Sort."
    }
    if hasPresentationSearchQuery {
      return "Try clearing a filter or broadening the search."
    }
    if userManagedBrandID != nil {
      return "No drinks have been added to this brand yet. Add one whenever you find it."
    }
    return "This brand has no installed catalogue or tracked drinks. No placeholder records were created."
  }

  private var emptyState: some View {
    ContentUnavailableView {
      Label(
        hasNoEnabledBrands
          ? "No enabled brands"
          : (filter.isActive || hasPresentationSearchQuery ? "No matching drinks" : "No collection entries"),
        systemImage: "refrigerator"
      )
      .sippedMacCollectionReadableText()
    } description: {
      Text(emptyStateDescription)
        .sippedMacCollectionReadableText()
    } actions: {
      if filter.isActive {
        Button("Clear filters") {
          if smartShelfSession.isActive { clearSmartShelfView() }
          else { filter = BrandCollectionFilter() }
        }
          .buttonStyle(.borderedProminent)
          .accessibilityIdentifier("collection.empty.primary-action")
      } else if let brandID = userManagedBrandID, !hasPresentationSearchQuery {
        Button("Add \(drinkSingular(for: brandID))") {
          addRequest = BrandCollectionAddRequest(brandID: brandID)
        }
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier("collection.empty.primary-action")
      }
    }
    // Fixed empty-state heights push a multi-line Accessibility XXXL action underneath the tab
    // bar. Intrinsic sizing keeps the action near its explanation while preserving airy defaults.
    .frame(maxWidth: .infinity)
    .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? 24 : 80)
  }

  private var hasPresentationSearchQuery: Bool {
    #if os(macOS)
    MacCollectionSearchPresentation.isActive(searchText)
    #else
    // Preserve the existing iOS presentation contract exactly; only macOS normalises the visible
    // empty-state decision introduced by issue #127.
    !searchText.isEmpty
    #endif
  }

  private func open(_ entry: BrandCollectionEntry) {
    SippedHaptics.selection()
    switch entry.id {
    case .catalogue(let key):
      navigationPath.append(.catalogueDrink(key))
    case .record, .ambiguousRecord:
      if let can = trackedCan(for: entry) {
        // The live object supplies the existing in-session selection hint, while restoration and
        // sharing continue to fail closed for an ambiguous durable route on its own.
        openTrackedRecord(can)
      }
    }
  }

  private func trackedCan(for entry: BrandCollectionEntry) -> Can? {
    guard let can = liveRecordIndex.record(for: entry), can.modelContext != nil, !can.isDeleted else {
      return nil
    }
    return can
  }

  @ViewBuilder
  private func trackedRecordActions(for can: Can) -> some View {
    Button {
      updateStatus(.drank, for: can)
    } label: {
      Label(can.status == .drank ? "Already Drank" : "Mark Drank", systemImage: "checkmark.seal.fill")
    }
    .disabled(can.status == .drank)

    Button {
      editingCan = can
    } label: {
      Label("Edit", systemImage: "pencil")
    }

    Button {
      toggleFavourite(for: can)
    } label: {
      Label(
        can.isFavourite ? "Unfavourite" : "Favourite",
        systemImage: can.isFavourite ? "heart.slash" : "heart.fill"
      )
    }

    Button {
      noteCan = can
    } label: {
      Label(
        can.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          ? "Add Note" : "Edit Note",
        systemImage: "note.text"
      )
    }

    Button {
      openTrackedRecord(can)
    } label: {
      Label("Open Detail", systemImage: "arrow.up.forward.app")
    }
  }

  private func updateStatus(_ status: CanStatus, for can: Can) {
    can.transition(to: status, recordsDrankNow: status == .drank)
    persist(can: can, activity: .statusChanged)
  }

  private func toggleFavourite(for can: Can) {
    can.isFavourite.toggle()
    guard persist(can: can, activity: .favouriteChanged) else { return }
    // A single successful mutation produces one confirmation payload for the shared toast host.
    saveToast = .favouriteConfirmation(isFavourite: can.isFavourite)
  }

  @discardableResult
  private func persist(can: Can, activity: TrackingActivityKind) -> Bool {
    do {
      try modelContext.saveWithRollback()
      let event = TrackingActivityEvent(
        brandID: can.resolvedBrandID,
        backupID: can.backupID,
        kind: activity,
        drinkNameSnapshot: can.name,
        statusRaw: can.status.rawValue
      )
      Task { try? await TrackingActivityStore.shared.record(event) }
      SippedHaptics.notification(.success)
      return true
    } catch {
      saveError = error.localizedDescription
      return false
    }
  }

  @MainActor
  private func refreshResults() async {
    let requestedGeneration = smartShelfSession.generation
    guard smartShelfIssues.isEmpty else {
      visibleEntries = []
      searchResponse = .empty
      reportVisibleRecordOrder([])
      presentationReadiness.markResultsReady()
      return
    }
    let snapshots = recordSnapshots
    let requestedScope = scope
    let requestedPreferences = preferences
    let packs = catalogueLoad.packsByBrand
    let errors = catalogueLoad.errorsByBrand
    let requestedFilter = filter
    let requestedSearch = debouncedSearchText

    let trace = CollectionPerformanceTrace.beginResultsCalculation()
    let result = await BrandCollectionResultsRepository.shared.results(
      scope: requestedScope,
      preferences: requestedPreferences,
      records: snapshots,
      cataloguePacks: packs,
      catalogueErrorsByBrand: errors,
      filter: requestedFilter,
      searchText: requestedSearch,
      wishlistFeaturesEnabled: wishlistFeaturesEnabled,
      preferencesRevision: resultsPreferencesRevision,
      preservesCriteria: smartShelfSession.isActive,
      dates: shelfDates
    )
    CollectionPerformanceTrace.endResultsCalculation(trace, cacheHit: result.wasCacheHit)
    guard !Task.isCancelled, requestedGeneration == smartShelfSession.generation, smartShelfIssues.isEmpty else { return }
    if overlay != result.overlay { overlay = result.overlay }
    if visibleEntries != result.visibleEntries {
      visibleEntries = result.visibleEntries
    }
    if let progress = pendingFilterScrollProgress {
      pendingFilterScrollProgress = nil
      restoreFilterScroll(progress, in: result.visibleEntries)
    }
    if searchResponse != result.searchResponse { searchResponse = result.searchResponse }
    // Previous/next detail navigation follows the exact filtered and sorted order of real records;
    // untracked catalogue rows have no Can identity and are intentionally omitted.
    reportVisibleRecordOrder(
      result.visibleEntries.compactMap { trackedCan(for: $0)?.persistentModelID }
    )
    if filter != result.reconciledFilter { filter = result.reconciledFilter }
    presentationReadiness.markResultsReady()
  }

  private func restoreFilterScroll(_ progress: CGFloat, in entries: [BrandCollectionEntry]) {
    guard let index = BrandCollectionScrollRestoration.targetIndex(
      progress: progress,
      entryCount: entries.count
    ) else { return }
    // A short result has no meaningful relative scroll range, so leave it at the top. For longer
    // results, target the corresponding entry; endpoint anchors keep top and bottom exact.
    let anchor: UnitPoint = progress >= 0.98 ? .bottom : .top
    collectionScrollPosition.scrollTo(id: entries[index].id, anchor: anchor)
  }

  private func brandName(_ brandID: BrandID) -> String {
    preferences.displayName(for: brandID, registry: registry)
  }

  private func drinkSingular(for brandID: BrandID) -> String {
    registry.definition(for: brandID)?.terminology?.drinkSingular ?? "drink"
  }

  private func collectionOptions(
    _ keyPath: KeyPath<BrandCollectionEntry, [String]>
  ) -> [String] {
    BrandCollectionFilterNames.options(overlay.entries.flatMap { $0[keyPath: keyPath] })
  }

  private func collectionTagOptions(
    _ keyPath: KeyPath<BrandCollectionEntry, [String]>
  ) -> [BrandCollectionTagToken] {
    let tokens = overlay.entries.flatMap { entry in
      entry[keyPath: keyPath].map {
        BrandCollectionTagToken(brandID: entry.brandID, name: $0)
      }
    }.sorted {
      let comparison = $0.name.localizedCaseInsensitiveCompare($1.name)
      if comparison != .orderedSame { return comparison == .orderedAscending }
      if $0.name != $1.name {
        return $0.name < $1.name
      }
      return $0.brandID.rawValue < $1.brandID.rawValue
    }
    // Retain one stable spelling per brand and equivalent name.
    var seen: Set<BrandCollectionTagToken> = []
    return tokens.filter { seen.insert($0).inserted }
  }

  private func catalogueNotice(for brandID: BrandID) -> String? {
    guard let state = catalogueLoad.statesByBrand[brandID] else { return nil }
    switch state {
    case .userManaged, .unavailable:
      // Brands without an installed catalogue use their records normally and need no banner.
      return nil
    case .importedNotInstalled:
      return "The imported catalogue for \(brandName(brandID)) is not installed. Tracked records remain visible."
    case .failed(let message):
      return "\(brandName(brandID)) catalogue could not be loaded: \(message)"
    case .loaded:
      return nil
    }
  }
}

private struct BrandCollectionCard: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
  let entry: BrandCollectionEntry
  let brandName: String
  let alwaysShowsBrand: Bool

  private var accent: Color {
    Color(sippedHex: entry.definition?.visualTokens.primaryAccentHex ?? "#6B7280") ?? .gray
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      SippedThemeColor.card
        .aspectRatio(3 / 4, contentMode: .fit)
        .overlay {
          CatalogueCanSilhouette(
            accent: accent,
            secondaryAccent: Color(sippedHex: entry.definition?.visualTokens.secondaryAccentHex ?? "")
          )
          .scaleEffect(1.28)
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .topLeading) {
          if entry.isFavourite {
            Image(systemName: "heart.fill")
              .font(.caption2.bold())
              .foregroundStyle(SippedThemeColor.onAccent)
              .padding(6)
              .background(SippedThemeColor.danger, in: Circle())
              .padding(8)
          }
        }
        .overlay(alignment: .topTrailing) {
          if entry.status == nil || presentedStatus != nil {
            Image(systemName: presentedStatus?.systemImage ?? "circle.dashed")
              .font(.caption2.bold())
              .foregroundStyle(SippedThemeColor.onAccent)
              .padding(6)
              .background(
                presentedStatus.map { AnyShapeStyle($0.tint) } ?? AnyShapeStyle(accent),
                in: Circle()
              )
              .padding(8)
          }
        }
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(SippedThemeColor.surfaceStroke, lineWidth: 1))

      VStack(alignment: .leading, spacing: 4) {
        if alwaysShowsBrand {
          Text(brandName.uppercased())
            .font(.caption2.bold())
            .foregroundStyle(SippedThemeColor.accentText)
        }
        Text(entry.displayName)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(SippedThemeColor.primaryText)
          .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
        if let variantLabel = entry.record?.packagingVariantLabel {
          Label(variantLabel, systemImage: "shippingbox")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(SippedThemeColor.secondaryText)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
        }
        Text(metadata)
          .font(.caption)
          .foregroundStyle(SippedThemeColor.secondaryText)
          .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
      }
      .frame(
        minHeight: alwaysShowsBrand ? 84 : 64,
        alignment: .topLeading
      )
      .padding(.horizontal, 4)
      HStack {
        if let statusText {
          Label(statusText, systemImage: presentedStatus?.systemImage ?? "circle.dashed")
            .font(.caption.bold())
            .foregroundStyle(
              presentedStatus.map { AnyShapeStyle(SippedThemeColor.text(for: $0.tintRole)) }
                ?? AnyShapeStyle(SippedThemeColor.accentText)
            )
        }
        Spacer()
        if entry.rating > 0 {
          Label(entry.rating.formatted(.number.precision(.fractionLength(1))), systemImage: "star.fill")
            .font(.caption.bold())
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .topLeading)
    .sippedThemeResponsive()
    .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(brandName), \(entry.displayName)")
    .accessibilityValue(accessibilityValue)
    .accessibilityHint(entry.hasAmbiguousRecordIdentity
      ? "This record cannot open until its duplicate identity is repaired."
      : entry.record == nil
        ? "Opens factual catalogue details."
        : "Opens the tracked drink record.")
  }

  private var presentedStatus: CanStatus? {
    guard let status = entry.status,
      WishlistFeatureVisibility.presents(status: status, isEnabled: wishlistFeaturesEnabled)
    else { return nil }
    return status
  }

  private var statusText: String? {
    if entry.hasAmbiguousRecordIdentity { return "Identity needs recovery" }
    if entry.status == nil { return "Not tracked" }
    return presentedStatus?.rawValue
  }

  private var metadata: String {
    let parts = entry.editionNames + entry.flavourNames
    if !parts.isEmpty { return parts.joined(separator: " • ") }
    if let availability = entry.availability { return availability.collectionLabel }
    return entry.record == nil ? "Catalogue drink" : "Custom drink"
  }

  private var accessibilityValue: String {
    var parts = statusText.map { [$0] } ?? []
    if entry.rating > 0 { parts.append("rating \(entry.rating.formatted()) out of 5") }
    if entry.isFavourite { parts.append("favourite") }
    if let variantLabel = entry.record?.packagingVariantLabel {
      parts.append("packaging variant \(variantLabel)")
    }
    parts.append(contentsOf: entry.editionNames + entry.flavourNames + entry.specialTagNames)
    if entry.hasMissingUserData { parts.append("missing some personal details") }
    if entry.isAdditionalRecordForCatalogueDrink { parts.append("additional tracking record") }
    return parts.joined(separator: ", ")
  }
}

// Catalogue-backed brands honour the same global Collection/Shelf preference as Monster. The
// square artwork, compact metadata block and tried/untried treatment intentionally mirror the
// established Pokédex shelf while retaining factual catalogue identity.
private struct BrandCollectionShelfCard: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.dailyAppearance) private var dailyAppearance
  @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
  @AppStorage(CollectionShelfFavouriteColour.storageKey)
  private var favouriteColourRaw = CollectionShelfFavouriteColour.defaultValue.rawValue
  let entry: BrandCollectionEntry
  let brandName: String
  let alwaysShowsBrand: Bool

  private var accent: Color {
    Color(sippedHex: entry.definition?.visualTokens.primaryAccentHex ?? "#6B7280") ?? .gray
  }
  private var isTried: Bool { entry.status == .drank }
  private var favouriteStyle: CollectionShelfFavouriteStyle {
    CollectionShelfFavouriteColour.resolve(
      dailyAppearance.effectiveFavouriteColourRaw(manual: favouriteColourRaw)
    ).style(for: colorScheme)
  }
  private var badges: [ShelfBadge] {
    var result: [ShelfBadge] = []
    if entry.isFavourite {
      result.append(ShelfBadge(title: "Favourite", color: favouriteStyle.accent))
    }
    result.append(contentsOf: entry.specialTagNames.map {
      ShelfBadge(title: $0, semanticColor: .warning)
    })
    result.append(contentsOf: (entry.editionNames + entry.flavourNames).compactMap { name in
      let lowercased = name.localizedLowercase
      if lowercased.contains("discontinued") {
        return ShelfBadge(title: "Discontinued", semanticColor: .danger)
      } else if lowercased.contains("limited") {
        return ShelfBadge(title: "Limited", semanticColor: .warning)
      } else if lowercased.contains("import") {
        return ShelfBadge(title: "Imported", semanticColor: .editionTag)
      } else if lowercased.contains("rare") {
        return ShelfBadge(title: "Rare", semanticColor: .flavourTag)
      }
      return nil
    })
    // Catalogue and record facts may overlap; matching Monster's shelf means each badge appears
    // once in a stable order rather than duplicating equivalent metadata.
    return result.reduce(into: []) { unique, badge in
      if !unique.contains(where: { $0.title == badge.title }) { unique.append(badge) }
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      SippedThemeColor.card
        .aspectRatio(1, contentMode: .fit)
        .overlay {
          CatalogueCanSilhouette(
            accent: accent,
            secondaryAccent: Color(sippedHex: entry.definition?.visualTokens.secondaryAccentHex ?? "")
          )
          .scaleEffect(1.05)
          .saturation(isTried ? 1 : 0)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay {
          if !isTried {
            RoundedRectangle(cornerRadius: 8)
              .fill(SippedThemeColor.card.opacity(0.34))
              .overlay {
                Text(entry.record == nil ? "Untracked" : "Untried")
                  .font(.caption2.weight(.black))
                  .textCase(.uppercase)
                  .padding(.horizontal, 8)
                  .padding(.vertical, 4)
                  .background(.regularMaterial, in: Capsule())
              }
          }
        }
        .overlay(alignment: .topLeading) {
          if entry.isFavourite {
            Image(systemName: "heart.fill")
              .font(.caption2.bold())
              .foregroundStyle(favouriteStyle.foreground)
              .padding(6)
              .background(favouriteStyle.accent, in: Circle())
              .padding(7)
          }
        }
        .overlay(alignment: .topTrailing) {
          if entry.status == nil || presentedStatus != nil {
            Image(systemName: presentedStatus?.systemImage ?? "circle.dashed")
              .font(.caption2.bold())
              .foregroundStyle(SippedThemeColor.onAccent)
              .padding(6)
              .background(
                presentedStatus.map { AnyShapeStyle($0.tint) } ?? AnyShapeStyle(accent),
                in: Circle()
              )
              .padding(7)
          }
        }
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(SippedThemeColor.strongSurfaceStroke, lineWidth: 1))

      VStack(alignment: .leading, spacing: 5) {
        if alwaysShowsBrand {
          Text(brandName.uppercased())
            .font(.caption2.bold())
            .foregroundStyle(SippedThemeColor.accentText)
        }
        Text(entry.displayName)
          .font(.subheadline.weight(.bold))
          .foregroundStyle(SippedThemeColor.primaryText)
          .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
        if let variantLabel = entry.record?.packagingVariantLabel {
          Label(variantLabel, systemImage: "shippingbox")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(SippedThemeColor.secondaryText)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
        }
        if isTried, entry.rating > 0 {
          StarRatingDisplay(rating: entry.rating, size: 11, spacing: 2)
        } else {
          Text(entry.record == nil ? "Untracked" : (isTried ? "Tried" : "Untried"))
            .font(.caption.weight(.bold))
            .foregroundStyle(isTried ? SippedThemeColor.successText : SippedThemeColor.secondaryText)
        }

        if !badges.isEmpty {
          FlowLayout(spacing: 4, lineSpacing: 4) {
            ForEach(badges) { badge in
              Text(badge.title)
                .font(.caption2.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(badge.foregroundStyle)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(badge.backgroundStyle, in: Capsule())
                .overlay(Capsule().stroke(badge.strokeStyle, lineWidth: 1))
            }
          }
        } else {
          Color.clear.frame(height: 20)
        }
      }
      .frame(
        minHeight: alwaysShowsBrand ? 118 : 96,
        alignment: .topLeading
      )
    }
    .padding(10)
    .frame(maxWidth: .infinity, alignment: .topLeading)
    .background {
      RoundedRectangle(cornerRadius: 14)
        .fill(SippedThemeColor.elevatedCard)
        .overlay {
          if entry.isFavourite {
            RoundedRectangle(cornerRadius: 14).fill(favouriteStyle.accent.opacity(0.28))
          }
        }
    }
    .overlay(RoundedRectangle(cornerRadius: 14).stroke(
      entry.isFavourite
        ? AnyShapeStyle(favouriteStyle.accent.opacity(0.88))
        : AnyShapeStyle(SippedThemeColor.strongSurfaceStroke),
      lineWidth: entry.isFavourite ? 1.5 : 1
    ))
    .shadow(
      color: entry.isFavourite ? favouriteStyle.accent.opacity(0.18) : Color.clear,
      radius: 8,
      y: 4
    )
    .shadow(
      color: SippedThemeColor.shadow.opacity(entry.isFavourite ? 0 : 0.18),
      radius: 8,
      y: 4
    )
    .opacity(isTried || entry.isFavourite ? 1 : 0.78)
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(brandName), \(entry.displayName)")
    .accessibilityValue(accessibilityStatusValue)
    .accessibilityHint(entry.hasAmbiguousRecordIdentity
      ? "This record cannot open until its duplicate identity is repaired."
      : entry.record == nil
        ? "Opens factual catalogue details."
        : "Opens the tracked drink record.")
    .sippedThemeResponsive()
  }

  private var presentedStatus: CanStatus? {
    guard let status = entry.status,
      WishlistFeatureVisibility.presents(status: status, isEnabled: wishlistFeaturesEnabled)
    else { return nil }
    return status
  }

  private var accessibilityStatusValue: String {
    var parts = [presentedStatus?.rawValue ?? (entry.status == nil ? "Not tracked" : "Tracked drink")]
    if let variantLabel = entry.record?.packagingVariantLabel {
      parts.append("packaging variant \(variantLabel)")
    }
    return parts.joined(separator: ", ")
  }
}

private struct CatalogueCanSilhouette: View {
  let accent: Color
  let secondaryAccent: Color?

  var body: some View {
    ZStack {
      // This is original Sipped-owned geometry. It intentionally uses no manufacturer logo,
      // product artwork or remote image while remaining recognisable at compact card sizes.
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(LinearGradient(
          colors: [accent, secondaryAccent ?? accent.opacity(0.62)],
          startPoint: .topLeading,
          endPoint: .bottomTrailing
        ))
      Capsule().fill(.white.opacity(0.48)).frame(width: 25, height: 3).offset(y: -39)
      RoundedRectangle(cornerRadius: 3).fill(.white.opacity(0.22)).frame(width: 13, height: 45)
    }
    .frame(width: 54, height: 96)
    .shadow(color: accent.opacity(0.22), radius: 5, y: 3)
    .accessibilityHidden(true)
  }
}

struct CatalogueDrinkDetailView: View {
  @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
  @State private var showingTrackingForm = false
  let key: DrinkKey
  let definition: DrinkDefinition
  let brandName: String
  let accent: Color
  let trackedRecords: [Can]
  let predictionCandidate: RatingPredictionCandidate
  let predictionHistory: [RatingPredictionRecord]

  var body: some View {
    ZStack {
      SippedThemeBackground()
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          HStack(alignment: .top, spacing: 20) {
            CatalogueCanSilhouette(
              accent: accent,
              secondaryAccent: Color(sippedHex: definition.visualTokens.secondaryAccentHex ?? "")
            )
            .scaleEffect(1.35, anchor: .top)
            VStack(alignment: .leading, spacing: 6) {
              Text(brandName.uppercased()).font(.caption.bold()).foregroundStyle(SippedThemeColor.accentText)
              Text(definition.factualName).font(.title.bold())
              Label("Not tracked", systemImage: "circle.dashed")
                .font(.subheadline.bold())
                .foregroundStyle(SippedThemeColor.accentText)
            }
          }
          .padding(.bottom, 20)

          Button {
            showingTrackingForm = true
          } label: {
            Label(
              trackedRecords.isEmpty ? "Track this drink" : "Track another can",
              systemImage: "plus.circle.fill"
            )
              .frame(maxWidth: .infinity)
          }
          .sippedPrimaryAction()
          .accessibilityHint("Creates one personal tracking record after you review and save the form")

          if !trackedRecords.contains(where: { $0.rating > 0 }) {
            RatingPredictionView(
              candidate: predictionCandidate,
              records: predictionHistory
            )
          }

          if !trackedRecords.isEmpty {
            detailSection("Your tracking records") {
              ForEach(trackedRecords, id: \.persistentModelID) { can in
                NavigationLink(value: AppRoute.drink(
                  brandID: can.resolvedBrandID,
                  backupID: can.backupID
                )) {
                  HStack {
                    VStack(alignment: .leading, spacing: 2) {
                      Text(can.name).font(.subheadline.bold())
                      Text(can.dateDrank ?? can.displayDateBought ?? can.dateAdded, format: .dateTime.day().month().year())
                        .font(.caption)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                    }
                    Spacer()
                    if WishlistFeatureVisibility.presents(
                      status: can.status,
                      isEnabled: wishlistFeaturesEnabled
                    ) {
                      Label(can.status.rawValue, systemImage: can.status.systemImage)
                        .font(.caption.bold())
                        .foregroundStyle(can.status.tint)
                    }
                  }
                  .padding(10)
                  .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
              }
            }
          }

          detailSection("Catalogue facts") {
            factRow("Availability", definition.availability.collectionLabel)
            if let edition = definition.edition { factRow("Edition", edition) }
            if let flavour = definition.flavour { factRow("Flavour", flavour) }
            if !definition.supportedSizesMillilitres.isEmpty {
              factRow("UK sizes", definition.supportedSizesMillilitres.map { "\($0) ml" }.joined(separator: ", "))
            }
            if !definition.aliases.isEmpty { factRow("Aliases", definition.aliases.joined(separator: ", ")) }
          }

          if !definition.nutrition.isEmpty {
            detailSection("Verified nutrition") {
              ForEach(Array(definition.nutrition.enumerated()), id: \.offset) { _, nutrition in
                VStack(alignment: .leading, spacing: 4) {
                  Text("\(nutrition.sizeMillilitres) ml").font(.subheadline.bold())
                  Text(nutritionSummary(nutrition)).font(.footnote).foregroundStyle(SippedThemeColor.secondaryText)
                  if let sourceURL = nutrition.sourceURL {
                    Link("Open factual source", destination: sourceURL).font(.footnote.bold())
                  }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
              }
            }
          }

          Label(
            "This bundled definition contains factual catalogue data only. Personal status, ratings, notes and history are stored only when you create a tracking record.",
            systemImage: "info.circle.fill"
          )
          .font(.footnote)
          .foregroundStyle(SippedThemeColor.secondaryText)
        }
        .sippedPrimaryContentLayout(topPadding: 16, bottomPadding: 16)
      }
    }
    .navigationTitle(definition.factualName)
    .sippedInlineNavigationTitle()
    .sheet(isPresented: $showingTrackingForm) {
      // The catalogue remains immutable. The first persisted row is created only when Save is
      // selected inside this explicitly branded form; cancelling creates nothing.
      CanFormView(
        trackingContext: .catalogue(key: key, definition: definition)
      )
    }
    .sippedNavBarStyle()
  }

  private func detailSection<Content: View>(
    _ title: String,
    @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(title).font(.headline)
      content()
    }
    .padding(14)
    .sippedGlassCardStyle(cornerRadius: 16)
  }

  private func factRow(_ label: String, _ value: String) -> some View {
    HStack(alignment: .top) {
      Text(label).foregroundStyle(SippedThemeColor.secondaryText)
      Spacer()
      Text(value).multilineTextAlignment(.trailing)
    }
    .font(.subheadline)
  }

  private func nutritionSummary(_ nutrition: VerifiedNutrition) -> String {
    var facts: [String] = []
    if let caffeine = nutrition.caffeineMilligrams { facts.append("\(caffeine) mg caffeine") }
    if let taurine = nutrition.taurineMilligrams { facts.append("\(taurine) mg taurine") }
    if let sugar = nutrition.sugarGrams { facts.append("\(sugar.formatted()) g sugar") }
    facts.append("verified \(nutrition.verifiedOn)")
    return facts.joined(separator: " • ")
  }
}

// Home owns the single AppRoute destination registration. This loader turns one stable catalogue
// key into a detail screen without requiring the parent collection to stay alive or pre-load packs.
struct CatalogueRouteDestinationView: View {
  @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
  @Query private var cans: [Can]
  @Query private var tags: [Tag]
  @State private var load: CollectionCatalogueLoad?
  let key: DrinkKey

  var body: some View {
    Group {
      if let definition = load?.packsByBrand[key.brandID]?.drinks.first(where: {
        $0.id == key.catalogueDrinkID
      }) {
        CatalogueDrinkDetailView(
          key: key,
          definition: definition,
          brandName: brandName,
          accent: accent,
          trackedRecords: trackedRecords,
          predictionCandidate: RatingPredictionFeatures.candidate(
            key: key,
            definition: definition,
            tags: tags
          ),
          predictionHistory: cans.compactMap(RatingPredictionRecord.init(can:))
        )
      } else if let message = load?.errorsByBrand[key.brandID] {
        UnsupportedAppRouteView(
          fallbackMessage: "This catalogue could not be opened: \(message)"
        )
      } else if load != nil {
        UnsupportedAppRouteView(
          fallbackMessage: "This catalogue drink is not installed for its brand."
        )
      } else {
        ProgressView("Loading catalogue drink…")
      }
    }
    .task(id: key) {
      load = await CatalogueRepository.shared.load(
        scope: .brand(key.brandID),
        preferences: brandPreferencesController.document
      )
    }
  }

  private var brandName: String {
    brandPreferencesController.document.displayName(for: key.brandID)
  }

  private var accent: Color {
    let hex = brandPreferencesController.document.fallbackVisual(for: key.brandID).accentHex
    return Color(sippedHex: hex) ?? .gray
  }

  private var trackedRecords: [Can] {
    cans.filter {
      $0.resolvedBrandID == key.brandID && $0.catalogueDrinkIDRaw == key.catalogueDrinkID
    }.sorted {
      ($0.dateDrank ?? $0.displayDateBought ?? $0.dateAdded)
        > ($1.dateDrank ?? $1.displayDateBought ?? $1.dateAdded)
    }
  }
}

#if os(macOS)
// Keeping the macOS query rule pure makes the issue #127 empty-state regression testable without
// changing the shared search index or the existing iOS presentation contract.
nonisolated enum MacCollectionSearchPresentation {
  static func normalizedQuery(_ rawQuery: String) -> String {
    BrandSearchNormaliser.text(rawQuery)
  }

  static func lookupQuery(_ rawQuery: String) -> String {
    // Normalisation still decides presentation; identity-sensitive consumers receive original text.
    isActive(rawQuery) ? rawQuery : ""
  }

  static func isActive(_ rawQuery: String) -> Bool {
    !normalizedQuery(rawQuery).isEmpty
  }
}
#endif

private extension View {
  @ViewBuilder
  func sippedMacCollectionReadableText() -> some View {
    #if os(macOS)
    // The collection background is theme-controlled, so macOS empty states use the palette's
    // strongest text role rather than the system's lower-contrast ContentUnavailableView style.
    foregroundStyle(SippedThemeColor.primaryText)
    #else
    // This modifier is intentionally a no-op on iOS so issue #127 cannot alter phone or tablet UI.
    self
    #endif
  }
}

private struct PackagingVariantFilterOption: Identifiable {
  let id: UUID
  let label: String
}

// The unified collection keeps the full BrandCollectionFilter model, but presents it with the
// compact chip-and-card controls used by the collection before the full-width Form redesign.
private struct CompactBrandCollectionFilterSheet: View {
  @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
  @Environment(\.dismiss) private var dismiss
  @Binding var filter: BrandCollectionFilter
  @State private var dates = SmartShelfDateContext()
  let scope: BrandScope
  let preferences: BrandPreferencesDocument
  let brandIDs: Set<BrandID>
  let flavourOptions: [BrandCollectionTagToken]
  let editionOptions: [BrandCollectionTagToken]
  let specialTagOptions: [String]
  let contextTagOptions: [String]
  let availableAvailabilities: Set<DrinkAvailability>
  let supportsCanTexture: Bool
  let supportsCanStory: Bool
  let hasCatalogueEntries: Bool
  let packagingVariantOptions: [PackagingVariantFilterOption]
  let allowsExactPackagingVariant: Bool

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 10) {
          sortCard
          detailsCard
          if hasTags { tagsCard }
          datesCard
          if supportsCanTexture || supportsCanStory { canAttributesCard }
          packagingVariantsCard
          if !contextTagOptions.isEmpty { contextTagsCard }
          if scope == .allEnabled || scope == .allIncludingDisabled { brandsCard }
          if !availableAvailabilities.isEmpty { availabilityCard }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        // sipped-primary-layout-exception: compact collection filter sheet
        // This modal control surface remains deliberately narrower than full page content.
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
      }
      #if os(macOS)
      // The desktop toolbar owns the actions, so no artificial bottom reservation is needed.
      .sippedScrollableBottomInset()
      #else
      .sippedScrollableBottomInset(112)
      #endif
      .sippedScreenBackground()
      .navigationTitle("Filter & Sort")
      .smartShelfDateClock($dates)
      .sippedInlineNavigationTitle()
      #if os(macOS)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Reset") { filter = BrandCollectionFilter() }
            .disabled(!filter.isActive)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
            .disabled(filter.hasInvalidDateRange)
        }
      }
      #else
      // iPhone and iPad retain the established prominent bottom action bar.
      .safeAreaInset(edge: .bottom) { actionBar }
      #endif
    }
    .sippedThemeTint()
    .sippedThemeResponsive()
    .presentationBackground(SippedThemeColor.background.opacity(0.86))
    #if os(macOS)
    // A compressible desktop sheet stays wholly inside short parent windows while its ScrollView
    // continues to expose every filter section.
    .frame(
      minWidth: 520,
      idealWidth: 620,
      maxWidth: 720,
      minHeight: 360,
      idealHeight: 540,
      maxHeight: 700
    )
    #endif
  }

  private var hasTags: Bool {
    !flavourOptions.isEmpty || !editionOptions.isEmpty || !specialTagOptions.isEmpty
  }

  private var brandsCard: some View {
    card(title: "Brands", systemImage: "square.grid.2x2") {
      FlowLayout(spacing: 6, lineSpacing: 6) {
        ForEach(brandIDs.sorted { $0.rawValue < $1.rawValue }, id: \.self) { brandID in
          BrandCollectionFilterChip(
            // Resolve labels through the same saved names as the scope switcher.
            label: preferences.displayName(for: brandID),
            isSelected: filter.brandIDs.contains(brandID)
          ) { toggle(brandID, in: \BrandCollectionFilter.brandIDs) }
        }
      }
    }
  }

  private var detailsCard: some View {
    card(title: "Can Details", systemImage: "info.circle") {
      VStack(alignment: .leading, spacing: 10) {
        if hasCatalogueEntries {
          Toggle("Include untracked catalogue drinks", isOn: $filter.includesUntracked)
            .sippedThemeTint()
        }

        labelledSection("Status") {
          FlowLayout(spacing: 6, lineSpacing: 6) {
            BrandCollectionFilterChip(label: "Any", isSelected: filter.statuses.isEmpty) {
              filter.statuses.removeAll()
            }
            ForEach(WishlistFeatureVisibility.statuses(isEnabled: wishlistFeaturesEnabled)) { status in
              BrandCollectionFilterChip(
                label: status.rawValue,
                systemImage: status.systemImage,
                isSelected: filter.statuses.contains(status),
                accent: status.tint
              ) { toggle(status, in: \BrandCollectionFilter.statuses) }
            }
          }
        }

        Divider().opacity(0.4)
        labelledSection("Personal Data") {
          FlowLayout(spacing: 6, lineSpacing: 6) {
            BrandCollectionFilterChip(
              label: "Favourites",
              systemImage: "heart.fill",
              isSelected: filter.favouritesOnly,
              accent: .favourite
            ) { filter.favouritesOnly.toggle() }
            BrandCollectionFilterChip(
              label: "Missing data",
              systemImage: "exclamationmark.circle",
              isSelected: filter.missingDataOnly
            ) { filter.missingDataOnly.toggle() }
          }
        }

        Divider().opacity(0.4)
        labelledSection("Minimum Rating") {
          VStack(alignment: .leading, spacing: 6) {
            // Match the former collection filter's direct star entry instead of a large slider.
            StarRatingView(rating: $filter.minimumRating, size: 24, spacing: 7)
            Text(filter.minimumRating == 0
              ? "Any rating"
              : String(format: "%.1f stars & above", filter.minimumRating))
              .font(.footnote.weight(.medium))
              .foregroundStyle(SippedThemeColor.secondaryText)
          }
        }

        Divider().opacity(0.4)
        labelledSection("Buy Again") {
          FlowLayout(spacing: 6, lineSpacing: 6) {
            BrandCollectionFilterChip(label: "Any", isSelected: filter.buyAgainRaw == nil) {
              filter.buyAgainRaw = nil
            }
            ForEach(BuyAgain.allCases) { decision in
              BrandCollectionFilterChip(
                label: decision.shortLabel,
                systemImage: decision.systemImage,
                isSelected: filter.buyAgainRaw == decision.rawValue,
                accent: decision.tint
              ) {
                filter.buyAgainRaw = filter.buyAgainRaw == decision.rawValue ? nil : decision.rawValue
              }
            }
          }
        }
      }
    }
  }

  private var tagsCard: some View {
    card(title: "Tags", systemImage: "tag") {
      VStack(alignment: .leading, spacing: 8) {
        tokenDisclosure("Flavours", options: flavourOptions, keyPath: \BrandCollectionFilter.flavourTokens)
        tokenDisclosure("Editions", options: editionOptions, keyPath: \BrandCollectionFilter.editionTokens)
        stringDisclosure("Special", options: specialTagOptions, keyPath: \BrandCollectionFilter.specialTagNames)
      }
    }
  }

  private var datesCard: some View {
    card(title: "Dates", systemImage: "calendar") {
      VStack(alignment: .leading, spacing: 10) {
        // Switching modes explicitly clears the other representation; rolling rules never get
        // captured as today's absolute timestamps when a shelf is saved or repaired.
        Picker("Consumption dates", selection: dateMode) {
          Text("Any time").tag("any")
          Text("Custom dates").tag("custom")
          ForEach(SmartShelfDateRule.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
        }
        .accessibilityIdentifier("smart-shelf.date-mode")
        if let rule = filter.rollingDateRule {
          Text(dates.summary(for: rule))
            .font(.footnote).foregroundStyle(SippedThemeColor.secondaryText)
        } else if dateMode.wrappedValue == "custom" {
          dateRow(
            "Drank after",
            keyPath: \BrandCollectionFilter.dateDrankAfter,
            defaultValue: .now.addingTimeInterval(-31_536_000)
          )
          Divider().opacity(0.4)
          dateRow("Drank before", keyPath: \BrandCollectionFilter.dateDrankBefore, defaultValue: .now)
          if filter.hasInvalidDateRange {
            Label("After must be on or before Before.", systemImage: "exclamationmark.triangle.fill")
              .font(.footnote)
              .foregroundStyle(SippedThemeColor.dangerText)
          }
        }
      }
    }
  }

  private var dateMode: Binding<String> {
    Binding(get: {
      filter.rollingDateRule?.rawValue ?? (filter.dateDrankAfter != nil || filter.dateDrankBefore != nil ? "custom" : "any")
    }, set: { value in
      var updated = filter
      updated.rollingDateRule = SmartShelfDateRule(rawValue: value)
      if value == "custom" {
        if updated.dateDrankAfter == nil && updated.dateDrankBefore == nil {
          updated.dateDrankAfter = Calendar.current.startOfDay(for: .now)
        }
      } else {
        updated.dateDrankAfter = nil
        updated.dateDrankBefore = nil
      }
      filter = updated
    })
  }

  private var canAttributesCard: some View {
    card(title: "Can Texture & Story", systemImage: "circle.hexagongrid") {
      VStack(alignment: .leading, spacing: 8) {
        if supportsCanTexture {
          presenceFilterRow(
            title: "Can Texture",
            hasLabel: "Has texture",
            hasNoLabel: "Has no texture",
            selection: $filter.textureFilter
          )
        }
        if supportsCanTexture && supportsCanStory { Divider().opacity(0.4) }
        if supportsCanStory {
          presenceFilterRow(
            title: "Can Story",
            hasLabel: "Has story",
            hasNoLabel: "Has no story",
            selection: $filter.storyFilter
          )
        }
      }
    }
  }

  private var packagingVariantsCard: some View {
    card(title: "Packaging Variants", systemImage: "shippingbox") {
      VStack(alignment: .leading, spacing: 10) {
        presenceFilterRow(
          title: "Assignment",
          hasLabel: "Has packaging variant",
          hasNoLabel: "Not specified",
          selection: $filter.packagingVariantFilter
        )

        if allowsExactPackagingVariant, !packagingVariantOptions.isEmpty {
          Divider().opacity(0.4)
          labelledSection("Exact variant") {
            FlowLayout(spacing: 6, lineSpacing: 6) {
              BrandCollectionFilterChip(
                label: "Any",
                isSelected: filter.exactPackagingVariantID == nil
              ) {
                filter.exactPackagingVariantID = nil
              }
              ForEach(packagingVariantOptions) { option in
                BrandCollectionFilterChip(
                  label: option.label,
                  isSelected: filter.exactPackagingVariantID == option.id
                ) {
                  filter.exactPackagingVariantID =
                    filter.exactPackagingVariantID == option.id ? nil : option.id
                }
              }
            }
          }
        }
      }
    }
    .accessibilityIdentifier("collection-filter.packaging-variants")
  }

  private func presenceFilterRow(
    title: String,
    hasLabel: String,
    hasNoLabel: String,
    selection: Binding<BrandCollectionPresenceFilter>
  ) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
      FlowLayout(spacing: 6, lineSpacing: 6) {
        // Each chip assigns one enum case, giving both attribute rows radio-button behaviour while
        // retaining the existing compact chip styling.
        BrandCollectionFilterChip(label: "Any", isSelected: selection.wrappedValue == .any) {
          selection.wrappedValue = .any
        }
        BrandCollectionFilterChip(
          label: hasLabel,
          systemImage: "checkmark.seal",
          isSelected: selection.wrappedValue == .hasValue
        ) { selection.wrappedValue = .hasValue }
        BrandCollectionFilterChip(
          label: hasNoLabel,
          systemImage: "circle.slash",
          isSelected: selection.wrappedValue == .hasNoValue
        ) { selection.wrappedValue = .hasNoValue }
      }
    }
  }

  private var contextTagsCard: some View {
    card(title: "Context Tags", systemImage: "message.fill") {
      FlowLayout(spacing: 6, lineSpacing: 6) {
        BrandCollectionFilterChip(label: "Any", isSelected: filter.contextTagNames.isEmpty) {
          filter.contextTagNames.removeAll()
        }
        ForEach(contextTagOptions, id: \.self) { option in
          BrandCollectionFilterChip(
            label: option,
            isSelected: BrandCollectionFilterNames.contains(filter.contextTagNames, option)
          ) { toggleName(option, in: \BrandCollectionFilter.contextTagNames) }
        }
      }
    }
  }

  private var availabilityCard: some View {
    card(title: "Catalogue Availability", systemImage: "shippingbox") {
      FlowLayout(spacing: 6, lineSpacing: 6) {
        ForEach(DrinkAvailability.allCases.filter(availableAvailabilities.contains), id: \.self) { availability in
          BrandCollectionFilterChip(
            label: availability.collectionLabel,
            isSelected: filter.availabilities.contains(availability)
          ) { toggle(availability, in: \BrandCollectionFilter.availabilities) }
        }
      }
    }
  }

  private var sortCard: some View {
    card(title: "Sort", systemImage: "arrow.up.arrow.down") {
      HStack(spacing: 10) {
        Picker("Sort by", selection: $filter.sortField) {
          ForEach(CollectionSortField.allCases) { Text($0.displayName).tag($0) }
        }
        .pickerStyle(.menu)
        .frame(maxWidth: .infinity, alignment: .leading)

        Button {
          SippedHaptics.selection()
          filter.sortDirection.toggle()
        } label: {
          Group {
            if filter.sortField == .name {
              Text(filter.sortDirection == .ascending ? "A–Z" : "Z–A")
                .font(.caption.weight(.bold))
                .monospaced()
            } else {
              Image(systemName: filter.sortDirection == .ascending ? "arrow.up" : "arrow.down")
                .font(.body.weight(.bold))
            }
          }
          .frame(width: 44, height: 34)
          .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Sort direction")
      }
    }
  }

  private var actionBar: some View {
    HStack(spacing: 10) {
      Button { filter = BrandCollectionFilter() } label: {
        Label("Reset", systemImage: "arrow.counterclockwise").frame(maxWidth: .infinity)
      }
      .sippedSecondaryAction()
      .disabled(!filter.isActive)

      Button { dismiss() } label: {
        Label("Done", systemImage: "checkmark").frame(maxWidth: .infinity)
      }
      .sippedPrimaryAction()
      .disabled(filter.hasInvalidDateRange)
    }
    .padding(.horizontal, 16)
    .padding(.top, 12)
    .padding(.bottom, 10)
    .background(.regularMaterial)
  }

  private func card<Content: View>(
    title: String,
    systemImage: String,
    @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Label(title, systemImage: systemImage)
        .font(.headline)
        .foregroundStyle(SippedThemeColor.accentText)
      content()
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(12)
    .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 16))
    .overlay(RoundedRectangle(cornerRadius: 16).stroke(SippedThemeColor.primaryText.opacity(0.08)))
  }

  private func labelledSection<Content: View>(
    _ label: String,
    @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(label)
        .font(.caption.weight(.semibold))
        .foregroundStyle(SippedThemeColor.secondaryText)
        .textCase(.uppercase)
      content()
    }
  }

  private func toggle<Element: Hashable>(
    _ element: Element,
    in keyPath: WritableKeyPath<BrandCollectionFilter, Set<Element>>
  ) {
    SippedHaptics.selection()
    if filter[keyPath: keyPath].contains(element) { filter[keyPath: keyPath].remove(element) }
    else { filter[keyPath: keyPath].insert(element) }
  }

  // Remove every equivalent spelling when deselecting a restored or saved filter.
  private func toggleName(_ name: String, in keyPath: WritableKeyPath<BrandCollectionFilter, Set<String>>) {
    SippedHaptics.selection()
    if BrandCollectionFilterNames.contains(filter[keyPath: keyPath], name) {
      filter[keyPath: keyPath] = filter[keyPath: keyPath].filter {
        BrandCollectionFilterNames.key($0) != BrandCollectionFilterNames.key(name)
      }
    } else {
      filter[keyPath: keyPath].insert(name)
    }
  }

  @ViewBuilder
  private func tokenDisclosure(
    _ title: String,
    options: [BrandCollectionTagToken],
    keyPath: WritableKeyPath<BrandCollectionFilter, Set<BrandCollectionTagToken>>
  ) -> some View {
    if !options.isEmpty {
      DisclosureGroup(title) {
        FlowLayout(spacing: 6, lineSpacing: 6) {
          ForEach(options) { option in
            BrandCollectionFilterChip(
              label: tokenLabel(option),
              isSelected: filter[keyPath: keyPath].contains(option)
            ) { toggle(option, in: keyPath) }
          }
        }
        .padding(.top, 8)
      }
    }
  }

  @ViewBuilder
  private func stringDisclosure(
    _ title: String,
    options: [String],
    keyPath: WritableKeyPath<BrandCollectionFilter, Set<String>>
  ) -> some View {
    if !options.isEmpty {
      DisclosureGroup(title) {
        FlowLayout(spacing: 6, lineSpacing: 6) {
          ForEach(options, id: \.self) { option in
            BrandCollectionFilterChip(
              label: option,
              isSelected: BrandCollectionFilterNames.contains(filter[keyPath: keyPath], option)
            ) { toggleName(option, in: keyPath) }
          }
        }
        .padding(.top, 8)
      }
    }
  }

  private func tokenLabel(_ token: BrandCollectionTagToken) -> String {
    guard scope == .allEnabled || scope == .allIncludingDisabled else { return token.name }
    let brand = preferences.displayName(for: token.brandID)
    return "\(token.name) — \(brand)"
  }

  private func dateRow(
    _ title: String,
    keyPath: WritableKeyPath<BrandCollectionFilter, Date?>,
    defaultValue: Date
  ) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Toggle(title, isOn: Binding(
        get: { filter[keyPath: keyPath] != nil },
        set: { filter[keyPath: keyPath] = $0 ? defaultValue : nil }
      ))
      .sippedThemeTint()
      if filter[keyPath: keyPath] != nil {
        DatePicker(
          title,
          selection: Binding(
            get: { filter[keyPath: keyPath] ?? defaultValue },
            set: { filter[keyPath: keyPath] = $0 }
          ),
          displayedComponents: .date
        )
        .labelsHidden()
      }
    }
  }
}

private struct BrandCollectionFilterChip: View {
  let label: String
  var systemImage: String? = nil
  let isSelected: Bool
  var accent: SippedThemeColor = .accent
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 6) {
        if isSelected { Image(systemName: "checkmark.circle.fill") }
        if let systemImage { Image(systemName: systemImage) }
        Text(label).lineLimit(1)
      }
      .font(.subheadline.weight(.semibold))
      .padding(.horizontal, 12)
      .padding(.vertical, 8)
      .frame(minHeight: 38)
      .foregroundStyle(isSelected ? SippedThemeColor.onAccent : SippedThemeColor.primaryText)
      .background(isSelected ? accent : SippedThemeColor.elevatedCard, in: Capsule())
      .overlay(Capsule().stroke(isSelected ? accent.opacity(0.5) : SippedThemeColor.strongSurfaceStroke))
    }
    .buttonStyle(.plain)
    .accessibilityLabel(label)
  }
}

extension DrinkAvailability {
  var collectionLabel: String {
    switch self {
    case .current: "Current"
    case .seasonal: "Seasonal"
    case .limited: "Limited"
    case .discontinued: "Discontinued"
    }
  }
}
