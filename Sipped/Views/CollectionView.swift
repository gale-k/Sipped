import SwiftUI
import SwiftData

struct CollectionView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var cans: [Can]
    @Query private var tags: [Tag]
    @Query private var expeditionPacks: [ExpeditionPack]
    @Query private var expeditionAssociations: [GlobalDrinkAssociation]
    @EnvironmentObject private var sipLogAnimator: SipLoggingAnimationCoordinator
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dailyAppearance) private var dailyAppearance
    @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
    @AppStorage(CollectionShelfPreference.storageKey) private var collectionShelfViewEnabled: Bool = false
    @AppStorage(CollectionShelfFavouriteColour.storageKey) private var collectionShelfFavouriteColourRaw: String = CollectionShelfFavouriteColour.defaultValue.rawValue

    @State private var searchText: String = ""
    @State private var debouncedSearchText: String = ""
    @State private var filter: CollectionFilter = CollectionFilter()
    @State private var showingAdd: Bool = false
    @State private var showingFilters: Bool = false
    @Binding var navigationPath: [AppRoute]
    @State private var isSelecting: Bool = false
    @State private var selectedCanIDs: Set<PersistentIdentifier> = []
    @State private var showingMassEdit: Bool = false
    @State private var saveToast: SaveToastPayload?
    @State private var saveError: String?
    @State private var selectedHeroCanID: PersistentIdentifier?
    @State private var editingCan: Can?
    @State private var noteCan: Can?
    @State private var recentlyAddedCanIDs: Set<PersistentIdentifier> = []
    @State private var recentlyAddedCanRevealTasks: [PersistentIdentifier: Task<Void, Never>] = [:]
    @State private var cardFrames: [PersistentIdentifier: CGRect] = [:]
    @State private var cardGlobalFrames: [PersistentIdentifier: CGRect] = [:]
    @State private var dragSelectedCanIDs: Set<PersistentIdentifier> = []
    @State private var searchDebounceTask: Task<Void, Never>?
    @StateObject private var derivedResults = CollectionDerivedResults()
    @State private var recordsRevision = 0
    @State private var membershipRevision = 0
    @State private var observationGeneration = UUID()
    @State private var isCollectionObservationActive = false
    @Namespace private var collectionHeroNamespace
    let brandID: BrandID
    let activeScope: BrandScope
    let selectScope: (BrandScope) -> Void
    let manageBrands: () -> Void
    let showsNavigationChrome: Bool
    let embedsNavigationStack: Bool
    let externalHeroNamespace: Namespace.ID?
    let openTrackedDrink: ((Can) -> Void)?
    let reportVisibleRecordOrder: ([PersistentIdentifier]) -> Void

    private let columns: [GridItem] = [
        GridItem(.adaptive(minimum: 150), spacing: 14)
    ]
    private let filterAnimation: Animation = .spring(response: 0.34, dampingFraction: 0.86)
    private let selectionGridCoordinateSpace = "selectionGridCoordinateSpace"

    private var selectedCount: Int {
        selectedCanIDs.count
    }

    private var collectionShelfFavouriteStyle: CollectionShelfFavouriteStyle {
        // Resolve the preference once at collection level so every visible shelf card reuses the same style.
        CollectionShelfFavouriteColour.resolve(
            dailyAppearance.effectiveFavouriteColourRaw(manual: collectionShelfFavouriteColourRaw)
        ).style(for: colorScheme)
    }

    private var usesCollectionShelf: Bool {
        dailyAppearance.effectiveShelfEnabled(manual: collectionShelfViewEnabled)
    }

    private var cardHeroNamespace: Namespace.ID? {
        // A collection that owns its NavigationStack can safely pair each card with the matching
        // detail transition. Home-embedded collections are already a pushed AppRoute, so keeping a
        // transition source there can orphan SwiftUI's zoom coordinator and crash when a can opens.
        guard embedsNavigationStack else { return nil }
        return externalHeroNamespace ?? collectionHeroNamespace
    }

    private var visibleCanIDs: [PersistentIdentifier] {
        // The ID array gives SwiftUI a stable animation value when filtering, searching, or sorting changes the grid.
        derivedResults.visibleCans.map(\.persistentModelID)
    }

    private var animatedFilterBinding: Binding<CollectionFilter> {
        Binding(
            get: { filter },
            set: { newFilter in
                // Filter sheet changes land inside an explicit animation so removed cans can shrink out
                // while the remaining cards glide into their new grid positions.
                withAnimation(filterAnimation) {
                    filter = newFilter
                }
            }
        )
    }

    init(
        navigationPath: Binding<[AppRoute]>,
        brandID: BrandID,
        activeScope: BrandScope,
        selectScope: @escaping (BrandScope) -> Void = { _ in },
        manageBrands: @escaping () -> Void = {},
        showsNavigationChrome: Bool = true,
        embedsNavigationStack: Bool = true,
        externalHeroNamespace: Namespace.ID? = nil,
        openTrackedDrink: ((Can) -> Void)? = nil,
        reportVisibleRecordOrder: @escaping ([PersistentIdentifier]) -> Void = { _ in },
        initialStatus: CanStatus? = nil
    ) {
        self._navigationPath = navigationPath
        self.brandID = brandID
        self.activeScope = activeScope
        self.selectScope = selectScope
        self.manageBrands = manageBrands
        self.showsNavigationChrome = showsNavigationChrome
        self.embedsNavigationStack = embedsNavigationStack
        self.externalHeroNamespace = externalHeroNamespace
        self.openTrackedDrink = openTrackedDrink
        self.reportVisibleRecordOrder = reportVisibleRecordOrder
        let brandIDRaw = brandID.rawValue
        // The mature Monster collection should not observe records belonging to another brand.
        // V2 migration and every creation flow persist this stable, non-optional identifier.
        _cans = Query(filter: #Predicate<Can> { can in
            can.brandIDRaw == brandIDRaw
        })
        // Wishlist routes initialise the existing filter rather than creating another collection
        // implementation, so Shelf/search/sort behaviour stays identical to normal Monster use.
        _filter = State(initialValue: CollectionFilter(
            statuses: initialStatus.map { [$0] } ?? []
        ))
    }

    var body: some View {
        Group {
            if showsNavigationChrome {
                navigableCollectionScreen
            } else {
                collectionScreenContent
            }
        }
        .sippedThemeTint()
        .sippedThemeResponsive()
        .background {
            // Query membership is watched in a stable zero-size leaf. Drag-frame and animation
            // updates in this parent no longer walk every record merely to detect insertion.
            CollectionMembershipObserver(
                brandID: brandID,
                revision: $membershipRevision
            )
            .equatable()
        }
        .onChange(of: membershipRevision) { _, _ in
            // The parent owns the current Query values. Responding here avoids retaining a stale
            // view closure inside the equatable membership leaf after SwiftUI rebuilds this view.
            guard isCollectionObservationActive else { return }
            installCollectionObservation()
        }
        .onChange(of: wishlistFeaturesEnabled, initial: true) { _, isEnabled in
            // Remove a restored/deep-linked wishlist filter before refreshing the visible grid.
            filter.statuses = WishlistFeatureVisibility.sanitisedStatuses(
                filter.statuses,
                isEnabled: isEnabled
            )
            updateDerivedResults()
        }
    }

    private var navigableCollectionScreen: some View {
        let visibleCans = derivedResults.visibleCans

        return Group {
            if embedsNavigationStack {
                NavigationStack(path: $navigationPath) {
                    collectionNavigationContent(visibleCans: visibleCans)
                }
            } else {
                // Home already owns the tab's stack. Reusing its stack preserves native back,
                // swipe and keyboard navigation while the collection keeps its own typed path.
                collectionNavigationContent(visibleCans: visibleCans)
            }
        }
        .onAppear {
            isCollectionObservationActive = true
            installCollectionObservation()
        }
        .task {
            // Let the collection UI appear first, then do the one-time default cleanup. The
            // observation installer owns the initial and subsequent derived-result refreshes.
            await Task.yield()
            normalizeDateBoughtDefaults()
        }
        .onChange(of: searchText) { _, newValue in
            searchDebounceTask?.cancel()
            searchDebounceTask = Task {
                try? await Task.sleep(for: .milliseconds(220))
                guard !Task.isCancelled, newValue == searchText else { return }
                debouncedSearchText = newValue
                updateDerivedResults()
            }
        }
        .onChange(of: filter) { _, _ in
            updateDerivedResults()
        }
        .onChange(of: visibleCanIDs, initial: true) { _, _ in
            // Home owns the only AppRoute destination resolver, so it receives the current filtered
            // order to preserve Monster's previous/next detail navigation semantics.
            reportVisibleRecordOrder(derivedResults.visibleCans.map(\.persistentModelID))
        }
        .onDisappear {
            // Invalidate the one-shot Observation callback before this screen leaves. A later model
            // mutation must not rearm an orphaned collection worker retained by an old view visit.
            isCollectionObservationActive = false
            observationGeneration = UUID()
            searchDebounceTask?.cancel()
            searchDebounceTask = nil
            recentlyAddedCanRevealTasks.values.forEach { $0.cancel() }
            recentlyAddedCanRevealTasks.removeAll()
            recentlyAddedCanIDs.removeAll()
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
        .onChange(of: navigationPath.last) { _, destination in
            if destination?.isDrink != true {
                // Embedded collections retain their brand-collection route after Back, so path
                // emptiness is not a valid detail-state signal. Clear the hero state when the
                // drink leaf disappears or the selected card remains hidden indefinitely.
                selectedHeroCanID = nil
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.84), value: selectedCount)
    }

    private func collectionNavigationContent(visibleCans: [Can]) -> some View {
        collectionScreenContent
            .navigationTitle("Sipped")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItemGroup(placement: sippedCollectionLeadingToolbarPlacement) {
                    collectionAddToolbarButton
                    expeditionToolbarButton
                }

                ToolbarItem(placement: .principal) {
                    BrandScopeSwitcher(
                        scope: activeScope,
                        includesAllEnabled: true,
                        select: selectScope,
                        manageBrands: manageBrands
                    )
                }

                ToolbarItemGroup(placement: sippedCollectionTrailingToolbarPlacement) {
                    collectionTrailingToolbarActions(visibleCans: visibleCans)
                }
            }
            .searchable(text: $searchText, prompt: "Search names, notes, tags or barcodes")
            .sheet(isPresented: $showingAdd) {
                CanFormView(trackingContext: .monsterUserManaged, onSave: { toast in
                    // The parent screen owns the toast so the confirmation remains visible after
                    // the modal sheet itself has disappeared.
                    saveToast = toast
                }, onSaveCompletion: { can in
                    markRecentlyAddedCan(can)
                })
            }
            .sheet(isPresented: $showingFilters) {
                FilterSortSheet(
                    filter: animatedFilterBinding,
                    brandScope: .brand(brandID)
                )
            }
            .sheet(isPresented: $showingMassEdit) {
                let selected = cans.filter { selectedCanIDs.contains($0.persistentModelID) }
                MassEditSheet(selectedCans: selected) {
                    endSelection()
                }
            }
            .sheet(item: $editingCan) { can in
                CanFormView(can: can, trackingContext: TrackingRecordContext(can: can), onSave: { toast in
                    // Quick actions edit from the collection, so the collection owns the confirmation toast.
                    saveToast = toast
                })
            }
            .sheet(item: $noteCan) { can in
                QuickNoteSheet(can: can) {
                    saveToast = SaveToastPayload(message: "note tucked away", systemImage: "note.text")
                }
            }
            .safeAreaInset(edge: .bottom) {
                if isSelecting && selectedCount > 0 {
                    selectionBottomBar
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .sippedNavBarStyle()
    }

    private var collectionScreenContent: some View {
        let visibleCans = derivedResults.visibleCans

        return ZStack {
            SippedThemeBackground()

            ScrollView {
                VStack(spacing: 0) {
                    // Top chrome remains visible for an active expedition even when no cans match the collection filter.
                    collectionTopChrome
                        .padding(.bottom, 6)

                    if let conflict = derivedResults.barcodeConflict {
                        monsterBarcodeConflictNotice(conflict)
                            .padding(.horizontal)
                            .padding(.bottom, 10)
                    }

                    if visibleCans.isEmpty {
                        emptyState
                            .frame(minHeight: 430)
                    } else {
                            collectionGrid(for: visibleCans)
                            // Keying the layout animation to visible IDs lets sorting/filtering animate
                            // position changes instead of redrawing the grid as a hard swap.
                            .animation(filterAnimation, value: visibleCanIDs)
                            .animation(.easeInOut(duration: 0.2), value: usesCollectionShelf)
                            .onPreferenceChange(CanCardFramePreferenceKey.self) { frames in
                                cardFrames = frames
                            }
                            .onPreferenceChange(CanCardGlobalFramePreferenceKey.self) { frames in
                                cardGlobalFrames = frames
                            }
                    }
                }
            }
            .coordinateSpace(name: selectionGridCoordinateSpace)
            .simultaneousGesture(dragSelectionGesture)
            .sippedScrollableBottomInset(
                SippedScrollableChrome.floatingTabBarClearance
                    + (isSelecting && selectedCount > 0 ? 44 : 0)
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            // NavigationStack already covers this content while detail is visible. Applying blur
            // from `path.isEmpty` broke embedded collections because their root brand route makes
            // the path permanently non-empty, leaving every card blurred before it was tapped.
        }
    }

    private func monsterBarcodeConflictNotice(_ conflict: BrandBarcodeConflict) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(
                "Barcode matches \(conflict.results.count) Monsters — choose one",
                systemImage: "barcode.viewfinder"
            )
            .font(.headline)
            ForEach(conflict.results) { result in
                Button {
                    openMonsterSearchConflict(result)
                } label: {
                    HStack {
                        Text(result.document.canonicalName)
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.bold())
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // A duplicate backup ID has no safe route. Keeping the candidate visible but
                // disabled explains the conflict without guessing which stored object to open.
                .disabled(result.route == nil)
                .accessibilityLabel("Open \(result.document.canonicalName), Monster Energy")
            }
            Text("Sipped will not choose a drink when barcode records conflict.")
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .sippedGlassCardStyle(cornerRadius: 18)
        .accessibilityElement(children: .contain)
    }

    private func openMonsterSearchConflict(_ result: BrandSearchResult) {
        guard case .record(let brandID, let backupID) = result.id else { return }
        let matchingCans = cans.filter {
            $0.resolvedBrandID == brandID && $0.backupID == backupID
        }
        // The search identity is routable only when exactly one record owns the durable ID.
        guard matchingCans.count == 1, let can = matchingCans.first else { return }
        SippedHaptics.selection()
        navigateToDetail(can)
    }

    @ViewBuilder
    private func collectionGrid(for visibleCans: [Can]) -> some View {
        if usesCollectionShelf {
            CollectionShelfView(cans: visibleCans) { can in
                canShelfButton(for: can)
                    .background {
                        if isSelecting {
                            cardFrameReporter(for: can)
                        }
                    }
                    .transition(
                        .asymmetric(
                            insertion: .scale(scale: 0.94, anchor: .center).combined(with: .opacity),
                            removal: .scale(scale: 0.76, anchor: .center).combined(with: .opacity)
                        )
                    )
            }
            .transition(.opacity.combined(with: .scale(scale: 0.98)))
        } else {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(visibleCans) { can in
                    canGridButton(for: can)
                        .background {
                            if isSelecting {
                                cardFrameReporter(for: can)
                            }
                        }
                        // Cards shrink and fade when they fall out of the filtered set,
                        // while the grid's animated layout movement carries the surviving
                        // cards into place.
                        .transition(
                            .asymmetric(
                                insertion: .scale(scale: 0.92, anchor: .center).combined(with: .opacity),
                                removal: .scale(scale: 0.72, anchor: .center).combined(with: .opacity)
                            )
                        )
                }
            }
            .padding(.horizontal)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .transition(.opacity.combined(with: .scale(scale: 0.98)))
        }
    }

    private var collectionTopChrome: some View {
        // The top chips stay in the scroll flow so they move with the grid and feel like part of the
        // same continuous surface.
        VStack(spacing: 0) {
            if let activePack = ExpeditionStore.activePack(
                for: brandID,
                among: expeditionPacks
            ) {
                Button {
                    SippedHaptics.selection()
                    navigationPath.append(
                        .expeditionPack(brandID: brandID, instanceID: activePack.instanceID)
                    )
                } label: {
                    ActiveExpeditionCard(
                        pack: activePack,
                        cans: cans,
                        associations: expeditionAssociations
                    )
                }
                .buttonStyle(.plain)
                .padding(.horizontal)
                .padding(.top, 10)
            }

            statusQuickBar

            if isSelecting {
                selectionBanner
            }

            if filter.hasAppliedCriteria {
                activeFilterBanner
                    .transition(
                        .move(edge: .top)
                            .combined(with: .opacity)
                            .combined(with: .scale(scale: 0.96, anchor: .top))
                    )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func cardFrameReporter(for can: Can) -> some View {
        GeometryReader { proxy in
            Color.clear.preference(
                key: CanCardFramePreferenceKey.self,
                value: [can.persistentModelID: proxy.frame(in: .named(selectionGridCoordinateSpace))]
            )
            Color.clear.preference(
                key: CanCardGlobalFramePreferenceKey.self,
                value: [can.persistentModelID: proxy.frame(in: .global)]
            )
        }
    }

    @ViewBuilder
    private var collectionAddToolbarButton: some View {
        if !isSelecting {
            Button {
                showingAdd = true
            } label: {
                Image(systemName: "plus.circle.fill")
                    // Match the compact visual scale of the native Filter and Select toolbar glyphs.
                    .font(.system(size: 15, weight: .semibold))
                    .labelStyle(.iconOnly)
                    .foregroundStyle(SippedThemeColor.accentText)
            }
            .accessibilityLabel("Add Can")
        }
    }

    @ViewBuilder
    private var expeditionToolbarButton: some View {
        if !isSelecting
            && brandPreferencesController.document.supports(.expeditions, for: brandID) {
            Button {
                SippedHaptics.selection()
                navigationPath.append(.expeditions(brandID))
            } label: {
                Image(systemName: "person.text.rectangle.fill")
                    // Keep both leading icons matched at the same compact toolbar scale.
                    .font(.system(size: 15, weight: .semibold))
                    .labelStyle(.iconOnly)
                    .foregroundStyle(SippedThemeColor.accentText)
            }
            .accessibilityLabel("Expedition Packs")
        }
    }

    @ViewBuilder
    private func collectionTrailingToolbarActions(visibleCans: [Can]) -> some View {
        if isSelecting {
            // Group selection actions on the trailing side so the centred title keeps its own stable space.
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
            Button {
                showingFilters = true
            } label: {
                Label("Filter & Sort", systemImage: filter.hasAppliedCriteria ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    .labelStyle(.iconOnly)
                    // Keep the toolbar icon inside the app's accent colour instead of falling back to the default black system tint.
                    .foregroundStyle(SippedThemeColor.accentText)
            }
            .accessibilityLabel("Filter and Sort")

            if !visibleCans.isEmpty {
                Button(action: beginSelection) {
                    Label("Select", systemImage: "checkmark.circle")
                        .labelStyle(.iconOnly)
                        // The selection button uses the same themed foreground so the top-right actions read as part of the app chrome.
                        .foregroundStyle(SippedThemeColor.accentText)
                }
                .accessibilityLabel("Select Cans")
            }
        }
    }

    private func canGridButton(for can: Can) -> some View {
        let isRecentlyAdded = recentlyAddedCanIDs.contains(can.persistentModelID)

        return Button {
            if isSelecting {
                toggleSelection(for: can)
            } else {
                SippedHaptics.selection()
                clearRecentlyAddedHighlight(for: can)
                selectedHeroCanID = can.persistentModelID
                navigateToDetail(can)
            }
        } label: {
            CanGridItem(
                can: can,
                heroNamespace: cardHeroNamespace,
                hidesMetadata: selectedHeroCanID == can.persistentModelID,
                isRecentlyAdded: isRecentlyAdded
            )
                .scaleEffect(sipLogAnimator.isAnimating(can.persistentModelID) ? 1.035 : 1)
                .offset(y: sipLogAnimator.isAnimating(can.persistentModelID) ? -8 : 0)
                .overlay(alignment: .topLeading) {
                    if isSelecting {
                        selectionIndicator(isSelected: selectedCanIDs.contains(can.persistentModelID))
                            .padding(8)
                    }
                }
                .overlay {
                    if isSelecting && selectedCanIDs.contains(can.persistentModelID) {
                        RoundedRectangle(cornerRadius: 16)
                            .fill(SippedThemeColor.success.opacity(0.12))
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(SippedThemeColor.success, lineWidth: 3)
                    }
                }
        }
        .sippedPressableCard()
        .contextMenu {
            canQuickActions(for: can)
        } preview: {
            CanCardPreview(can: can)
        }
    }

    private func canShelfButton(for can: Can) -> some View {
        let isRecentlyAdded = recentlyAddedCanIDs.contains(can.persistentModelID)

        return Button {
            if isSelecting {
                toggleSelection(for: can)
            } else {
                SippedHaptics.selection()
                clearRecentlyAddedHighlight(for: can)
                selectedHeroCanID = can.persistentModelID
                navigateToDetail(can)
            }
        } label: {
            CollectionShelfCard(
                can: can,
                favouriteStyle: collectionShelfFavouriteStyle,
                heroNamespace: cardHeroNamespace,
                hidesMetadata: selectedHeroCanID == can.persistentModelID,
                isRecentlyAdded: isRecentlyAdded
            )
            .scaleEffect(sipLogAnimator.isAnimating(can.persistentModelID) ? 1.035 : 1)
            .offset(y: sipLogAnimator.isAnimating(can.persistentModelID) ? -8 : 0)
            .overlay(alignment: .topLeading) {
                if isSelecting {
                    selectionIndicator(isSelected: selectedCanIDs.contains(can.persistentModelID))
                        .padding(8)
                }
            }
            .overlay {
                if isSelecting && selectedCanIDs.contains(can.persistentModelID) {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(SippedThemeColor.success.opacity(0.12))
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(SippedThemeColor.success, lineWidth: 3)
                }
            }
        }
        .sippedPressableCard()
        .contextMenu {
            canQuickActions(for: can)
        } preview: {
            CollectionShelfCard(can: can, favouriteStyle: collectionShelfFavouriteStyle)
                .frame(width: 210)
                .padding(18)
                .background(SippedThemeColor.card.opacity(0.98), in: RoundedRectangle(cornerRadius: 18))
        }
    }

    @ViewBuilder
    private func canQuickActions(for can: Can) -> some View {
        if WishlistFeatureVisibility.presents(
            status: can.status,
            isEnabled: wishlistFeaturesEnabled
        ) {
            Button {
                markDrank(can)
            } label: {
                Label(can.status == .drank ? "Already Drank" : "Mark Drank", systemImage: "checkmark.seal.fill")
            }
            .disabled(can.status == .drank)
        }

        Button {
            editingCan = can
        } label: {
            Label("Edit", systemImage: "pencil")
        }

        Button {
            toggleFavourite(can)
        } label: {
            Label(can.isFavourite ? "Unfavourite" : "Favourite", systemImage: can.isFavourite ? "heart.slash" : "heart.fill")
        }

        Button {
            noteCan = can
        } label: {
            Label(can.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Add Note" : "Edit Note", systemImage: "note.text")
        }

        Button {
            openDetail(for: can)
        } label: {
            Label("Open Detail", systemImage: "arrow.up.forward.app")
        }
    }

    private func selectionIndicator(isSelected: Bool) -> some View {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle.fill")
            .font(.title2.weight(.bold))
            .foregroundStyle(isSelected ? SippedThemeColor.onAccent : SippedThemeColor.primaryText.opacity(0.5))
            .frame(width: 34, height: 34)
            .background(isSelected ? SippedThemeColor.success : SippedThemeColor.elevatedCard.opacity(0.92), in: Circle())
            .overlay(Circle().stroke(isSelected ? SippedThemeColor.success : SippedThemeColor.strongSurfaceStroke, lineWidth: 1.5))
            .shadow(color: SippedThemeColor.shadow.opacity(0.28), radius: 5, y: 2)
    }

    private var selectionBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.headline.weight(.bold))
                .foregroundStyle(SippedThemeColor.successText)
            VStack(alignment: .leading, spacing: 2) {
                Text(selectedCount == 0 ? "Select cans to edit together" : "\(selectedCount) selected")
                    .font(.subheadline.weight(.bold))
                Text("Tap cards to build a batch, then use the action bar below.")
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
            }
            Spacer()
            Button("Clear") {
                SippedHaptics.selection()
                selectedCanIDs.removeAll()
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(SippedThemeColor.accentText)
            .disabled(selectedCanIDs.isEmpty)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(SippedThemeColor.card.opacity(0.96))
    }

    private var selectionBottomBar: some View {
        HStack(spacing: 10) {
            Button {
                SippedHaptics.selection()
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
                        Label("Set \(status.rawValue)", systemImage: status.systemImage)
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
        SippedHaptics.selection()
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

    private var dragSelectionGesture: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .named(selectionGridCoordinateSpace))
            .onChanged { value in
                guard isSelecting else { return }
                selectCan(at: value.startLocation)
                selectCan(at: value.location)
            }
            .onEnded { _ in
                dragSelectedCanIDs.removeAll()
            }
    }

    private func selectCan(at point: CGPoint) {
        guard let id = cardFrames.first(where: { _, frame in frame.insetBy(dx: -6, dy: -6).contains(point) })?.key else {
            return
        }
        guard !selectedCanIDs.contains(id), !dragSelectedCanIDs.contains(id) else {
            return
        }

        // Drag selection is additive, so sweeping over selected cards never undoes the batch by accident.
        dragSelectedCanIDs.insert(id)
        selectedCanIDs.insert(id)
        SippedHaptics.selection()
    }

    private func normalizeDateBoughtDefaults() {
        var didChange = false
        for can in cans {
            let previousDateBought = can.dateBought
            can.normalizeDateBought()
            if can.dateBought != previousDateBought {
                didChange = true
            }
        }
        if didChange {
            // Legacy date cleanup changes persisted records too, so report a failed save instead
            // of leaving the visible state and on-disk collection out of sync without explanation.
            _ = saveChanges()
        }
    }

    private func bulkChangeStatus(to status: CanStatus) {
        let selectedCans = cans.filter { selectedCanIDs.contains($0.persistentModelID) }
        SippedHaptics.notification(.success)
        for can in selectedCans {
            can.transition(to: status, recordsDrankNow: status == .drank)
        }
        guard saveChanges() else { return }
        for can in selectedCans { recordTrackingActivity(for: can, kind: .statusChanged) }
        endSelection()
    }

    private func markDrank(_ can: Can) {
        Task { await logSip(for: can) }
    }

    @MainActor
    private func logSip(for can: Can) async {
        // Duplicate actions for this record stop here after its synchronous status change. Another
        // can may still save while the shared coordinator finishes the first record's visual flight.
        guard can.status != .drank else { return }
        SippedHaptics.notification(.success)

        let snapshot = SipLoggingAnimationCoordinator.Snapshot(
            photoData: can.photoData,
            cacheKey: ThumbnailCache.key(
                for: can.persistentModelID,
                photoRevision: can.photoRevision,
                photoData: can.photoData,
                variant: "sip-flight"
            ),
            fallbackSystemImage: can.status.systemImage
        )
        can.transition(to: .drank, recordsDrankNow: true)
        guard saveChanges() else { return }
        recordTrackingActivity(for: can, kind: .statusChanged)
        saveToast = SaveToastPayload(message: "Sip logged", systemImage: "takeoutbag.and.cup.and.straw.fill")

        // Keep the animation as feedback after the durable model update so the collection remains
        // correct even if the user backgrounds the app during the flight.
        await sipLogAnimator.play(
            sourceID: can.persistentModelID,
            sourceFrame: cardGlobalFrames[can.persistentModelID],
            snapshot: snapshot
        )
    }

    private func toggleFavourite(_ can: Can) {
        SippedHaptics.selection()
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
            can.isFavourite.toggle()
        }
        guard saveChanges() else { return }
        recordTrackingActivity(for: can, kind: .favouriteChanged)
        // The shared payload guarantees the collection and detail actions show identical copy.
        saveToast = .favouriteConfirmation(isFavourite: can.isFavourite)
    }

    private func openDetail(for can: Can) {
        SippedHaptics.selection()
        selectedHeroCanID = can.persistentModelID
        navigateToDetail(can)
    }

    private func navigateToDetail(_ can: Can) {
        // Home supplies a selection-aware route for legacy duplicate IDs. Standalone previews and
        // any older host retain the durable route-only behaviour.
        if let openTrackedDrink {
            openTrackedDrink(can)
        } else {
            navigationPath.append(
                .drink(brandID: can.resolvedBrandID, backupID: can.backupID)
            )
        }
    }

    private func recordTrackingActivity(for can: Can, kind: TrackingActivityKind) {
        let event = TrackingActivityEvent(
            brandID: can.resolvedBrandID,
            backupID: can.backupID,
            kind: kind,
            drinkNameSnapshot: can.name,
            statusRaw: can.status.rawValue
        )
        Task { try? await TrackingActivityStore.shared.record(event) }
    }

    private func markRecentlyAddedCan(_ can: Can) {
        // Newly saved cans get a short-lived collection highlight so the card feels "fresh"
        // without needing a saved model flag or a permanent badge.
        let canID = can.persistentModelID
        recentlyAddedCanRevealTasks[canID]?.cancel()
        _ = withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.34, dampingFraction: 0.86)) {
            recentlyAddedCanIDs.insert(canID)
        }

        recentlyAddedCanRevealTasks[canID] = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 1100 : 1600))
            guard !Task.isCancelled else { return }
            _ = withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.32, dampingFraction: 0.84)) {
                recentlyAddedCanIDs.remove(canID)
            }
            recentlyAddedCanRevealTasks[canID] = nil
        }
    }

    private func clearRecentlyAddedHighlight(for can: Can) {
        let canID = can.persistentModelID
        guard recentlyAddedCanIDs.contains(canID) else { return }

        recentlyAddedCanRevealTasks[canID]?.cancel()
        recentlyAddedCanRevealTasks[canID] = nil
        _ = withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.28, dampingFraction: 0.86)) {
            recentlyAddedCanIDs.remove(canID)
        }
    }

    private var statusQuickBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(title: "All", systemImage: "square.grid.2x2.fill", count: derivedResults.totalCount, isSelected: filter.statuses.isEmpty) {
                    SippedHaptics.selection()
                    updateFilter { draft in
                        draft.statuses.removeAll()
                        draft.favouritesOnly = false
                    }
                }
                ForEach(WishlistFeatureVisibility.statuses(isEnabled: wishlistFeaturesEnabled)) { status in
                    FilterChip(
                        title: status.rawValue,
                        systemImage: status.systemImage,
                        count: derivedResults.statusCounts[status, default: 0],
                        isSelected: filter.statuses.contains(status),
                        semanticAccent: status.tint
                    ) {
                        SippedHaptics.selection()
                        updateFilter { draft in
                            if draft.statuses.contains(status) {
                                draft.statuses.removeAll()
                            } else {
                                draft.statuses = [status]
                            }
                        }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
        }
    }

    private var activeFilterBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "line.3.horizontal.decrease.circle.fill")
                .font(.headline.weight(.bold))
                .foregroundStyle(SippedThemeColor.accentText)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(derivedResults.visibleCans.count) match\(derivedResults.visibleCans.count == 1 ? "" : "es")")
                    .font(.subheadline.weight(.bold))
                    .contentTransition(.numericText())
                Text(filter.activeFilterCount > 0
                    ? "\(filter.activeFilterCount) active filter\(filter.activeFilterCount == 1 ? "" : "s") • \(filter.sortDescription)"
                    : "Sort: \(filter.sortDescription)")
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .contentTransition(.numericText())
            }
            Spacer()
            Button("Clear") {
                SippedHaptics.selection()
                updateFilter { $0 = CollectionFilter() }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(SippedThemeColor.accentText)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(SippedThemeColor.card.opacity(0.96))
    }

    private func updateFilter(_ changes: (inout CollectionFilter) -> Void) {
        withAnimation(filterAnimation) {
            changes(&filter)
        }
    }

    private var emptyState: some View {
        let copy = emptyStateCopy

        return VStack(spacing: 16) {
            Spacer()
            Image(systemName: filter.isActive ? "magnifyingglass" : "bolt.circle.fill")
                .font(.system(size: 72))
                .foregroundStyle(SippedThemeColor.accentText)
            Text(copy.title)
                .font(.title2.weight(.bold))
                .multilineTextAlignment(.center)
            Text(copy.subtitle)
                .font(.subheadline)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .multilineTextAlignment(.center)
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 28)
    }

    private var emptyStateCopy: (title: String, subtitle: String) {
        guard filter.isActive || !searchText.isEmpty else {
            return ("No cans yet", "Tap + to add your first Monster")
        }

        let variants: [(title: String, subtitle: String)] = [
            ("no cans match this cursed filter", "try removing a filter, bestie"),
            ("the fridge is silent", "not even a tiny suspicious fizz"),
            ("not a single suspicious cylinder", "loosen the filter spell and try again"),
            ("zero cans in the evidence locker", "the current search has no witnesses"),
            ("the shelves have gone dramatic", "maybe ask them a broader question")
        ]
        // Keep the joke stable for the same search/filter combination so the empty state feels intentional.
        let signature = "\(debouncedSearchText)|\(filter.activeFilterCount)|\(filter.sortField.rawValue)|\(filter.sortDirection.rawValue)|\(filter.statuses.map(\.rawValue).sorted().joined())|\(filter.favouritesOnly)"
        let index = Int(signature.hashValue.magnitude % UInt(variants.count))
        return variants[index]
    }

    private func updateDerivedResults(dataSignature: Int? = nil) {
        pruneDeletedTagFilters()
        derivedResults.update(
            cans: cans,
            searchText: debouncedSearchText,
            filter: filter,
            dataSignature: dataSignature ?? recordsRevision,
            brandSearchTerms: persistedBrandSearchTerms,
            wishlistFeaturesEnabled: wishlistFeaturesEnabled
        )
    }

    private var persistedBrandSearchTerms: [BrandID: [String]] {
        // Search indexes only persisted user-visible names; compatibility metadata never creates
        // a selectable brand or leaks into a fresh installation.
        Dictionary(uniqueKeysWithValues: brandPreferencesController.document.brands.map {
            ($0.id, [$0.resolvedDisplayName()])
        })
    }

    private func installCollectionObservation() {
        let generation = UUID()
        observationGeneration = generation
        recordsRevision &+= 1
        updateDerivedResults(dataSignature: recordsRevision)

        // Observation tracks exactly the values copied by CollectionSnapshot plus tag kind for
        // stale-filter pruning. Selection frames, animations and other local UI state can now
        // update without hashing notes, aliases and every relationship on each rendered frame.
        withObservationTracking {
            for can in cans {
                _ = can.backupID
                _ = can.brandIDRaw
                _ = can.name
                _ = can.aliases
                _ = can.manuallyStoredBarcodes
                _ = can.status
                _ = can.buyAgain
                _ = can.isFavourite
                _ = can.rating
                _ = can.tasteRating
                _ = can.canDesignRating
                _ = can.chaosRating
                _ = can.emotionalAttachmentRating
                _ = can.dateAdded
                _ = can.dateBought
                _ = can.dateDrank
                _ = can.notes
                _ = can.story
                _ = can.hasStory
                _ = can.contextTags
                _ = can.occasionTags
                _ = can.moodTags
                // Compatibility imports can still contain only the former single-value fields;
                // the display/search accessors deliberately fall back to them.
                _ = can.occasionTag
                _ = can.moodTag
                _ = can.customSizeMilliliters
                _ = can.size
                for tag in can.flavourTags {
                    _ = tag.persistentModelID
                    _ = tag.name
                }
                for tag in can.editionTags {
                    _ = tag.persistentModelID
                    _ = tag.name
                }
                for tag in can.specialTags {
                    _ = tag.persistentModelID
                    _ = tag.name
                }
            }
            for tag in tags {
                _ = tag.persistentModelID
                _ = tag.kind
            }
        } onChange: {
            Task { @MainActor in
                guard isCollectionObservationActive,
                      observationGeneration == generation else { return }
                installCollectionObservation()
            }
        }
    }

    private func saveChanges() -> Bool {
        do {
            try modelContext.saveWithRollback()
            return true
        } catch {
            saveError = error.localizedDescription
            return false
        }
    }

    private func pruneDeletedTagFilters() {
        let flavourIDs = Set(tags.filter { $0.kind == .flavour }.map(\.persistentModelID))
        let editionIDs = Set(tags.filter { $0.kind == .edition }.map(\.persistentModelID))
        let specialIDs = Set(tags.filter { $0.kind == .special }.map(\.persistentModelID))

        var cleaned = filter
        cleaned.flavourTagIDs.formIntersection(flavourIDs)
        cleaned.editionTagIDs.formIntersection(editionIDs)
        cleaned.specialTagIDs.formIntersection(specialIDs)
        guard cleaned != filter else { return }

        // Deleting a tag from Settings must not leave this long-lived tab filtered by an invisible ID.
        filter = cleaned
    }
}

// This leaf receives SwiftData query invalidations independently from CollectionView's frequent
// local frame changes. Its ID fold runs only when query-backed data causes this leaf to reevaluate.
private struct CollectionMembershipObserver: View, Equatable {
    let brandID: BrandID
    @Binding var revision: Int

    @Query private var cans: [Can]
    @Query private var tags: [Tag]

    init(brandID: BrandID, revision: Binding<Int>) {
        self.brandID = brandID
        _revision = revision
        let brandIDRaw = brandID.rawValue
        _cans = Query(filter: #Predicate<Can> { can in
            can.brandIDRaw == brandIDRaw
        })
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        // Query changes still invalidate DynamicProperty state. Parent redraws with the same brand
        // keep this observer stable and avoid recreating its membership calculation.
        lhs.brandID == rhs.brandID
    }

    private var membershipIdentity: Int {
        var hasher = Hasher()
        for can in cans {
            hasher.combine(can.persistentModelID)
        }
        for tag in tags {
            hasher.combine(tag.persistentModelID)
        }
        return hasher.finalize()
    }

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onChange(of: membershipIdentity) { _, _ in
                revision &+= 1
            }
    }
}

private struct CanCardFramePreferenceKey: PreferenceKey {
    static var defaultValue: [PersistentIdentifier: CGRect] = [:]

    static func reduce(value: inout [PersistentIdentifier: CGRect], nextValue: () -> [PersistentIdentifier: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

// This preference key is shared with the drag-selection overlay, so it must stay visible to the whole file.
struct CanCardGlobalFramePreferenceKey: PreferenceKey {
    static var defaultValue: [PersistentIdentifier: CGRect] = [:]

    static func reduce(value: inout [PersistentIdentifier: CGRect], nextValue: () -> [PersistentIdentifier: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

struct FilterChip: View {
    let title: String
    let systemImage: String
    let count: Int
    let isSelected: Bool
    let accent: AnyShapeStyle
    let action: () -> Void

    init(
        title: String,
        systemImage: String,
        count: Int,
        isSelected: Bool,
        accent: Color? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.count = count
        self.isSelected = isSelected
        self.accent = accent.map(AnyShapeStyle.init) ?? AnyShapeStyle(SippedThemeColor.accent)
        self.action = action
    }

    init(
        title: String,
        systemImage: String,
        count: Int,
        isSelected: Bool,
        semanticAccent: SippedThemeColor,
        action: @escaping () -> Void
    ) {
        // The status token stays unresolved until the chip is rendered inside its brand theme.
        self.title = title
        self.systemImage = systemImage
        self.count = count
        self.isSelected = isSelected
        self.accent = AnyShapeStyle(semanticAccent)
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                // The selected state is already communicated by the filled accent background, so we keep the chip icon-free.
                Image(systemName: systemImage)
                    .font(.caption.weight(.bold))
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("\(count)")
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(minWidth: 18)
                    .contentTransition(.numericText())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule().fill(isSelected ? SippedThemeColor.shadow.opacity(0.2) : SippedThemeColor.primaryText.opacity(0.1))
                    )
            }
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(isSelected ? SippedThemeColor.onAccent : SippedThemeColor.primaryText)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .background(
                Capsule().fill(
                    isSelected ? accent : AnyShapeStyle(SippedThemeColor.card.opacity(0.92))
                )
            )
            .overlay(
                Capsule().stroke(isSelected ? SippedThemeColor.onAccent.opacity(0.42) : SippedThemeColor.strongSurfaceStroke, lineWidth: isSelected ? 1.5 : 1)
            )
            .shadow(color: Color.black.opacity(isSelected ? 0.18 : 0), radius: 8, y: 2)
        }
        .buttonStyle(.plain)
    }
}

private struct CanCardPreview: View {
    let can: Can
    @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled

    var body: some View {
        VStack(spacing: 12) {
            CanGridItem(can: can)
                .frame(width: 210)
                .scaleEffect(1.03)

            VStack(spacing: 4) {
                Text(can.name)
                    .font(.headline.weight(.bold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(SippedThemeColor.primaryText)

                if WishlistFeatureVisibility.presents(
                    status: can.status,
                    isEnabled: wishlistFeaturesEnabled
                ) {
                    Text(can.status.rawValue)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }
            }
        }
        .padding(18)
        .background(SippedThemeColor.card.opacity(0.98), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(SippedThemeColor.strongSurfaceStroke, lineWidth: 1)
        )
        .shadow(color: SippedThemeColor.shadow.opacity(0.22), radius: 22, y: 10)
        .sippedThemeResponsive()
    }
}

// The unified brand collection reuses this focused editor so a tracked record offers the same
// quick-note action regardless of whether its brand has a catalogue.
struct QuickNoteSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let can: Can
    let onSave: () -> Void

    @State private var notes: String
    @State private var saveError: String?
    @FocusState private var isFocused: Bool

    init(can: Can, onSave: @escaping () -> Void) {
        self.can = can
        self.onSave = onSave
        _notes = State(initialValue: can.notes)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text(can.name)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(SippedThemeColor.primaryText)

                TextField("Add a note…", text: $notes, axis: .vertical)
                    .lineLimit(7...12)
                    .sippedTextFieldStyle()
                    .focused($isFocused)

                Spacer(minLength: 0)
            }
            .padding(18)
            .sippedScreenBackground()
            .navigationTitle("Can Note")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .foregroundStyle(SippedThemeColor.accentText)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                    }
                    .fontWeight(.bold)
                    .foregroundStyle(SippedThemeColor.accentText)
                }
            }
            .task {
                // Focusing after presentation makes the sheet feel like a purpose-built note capture flow.
                isFocused = true
            }
        }
        .frame(minWidth: 360, minHeight: 320)
        .alert("Could not save note", isPresented: Binding(
            get: { saveError != nil },
            set: { if !$0 { saveError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(saveError ?? "Please try again.")
        }
        .sippedThemeResponsive()
    }

    private func save() {
        SippedHaptics.notification(.success)
        can.notes = notes
        do {
            try modelContext.saveWithRollback()
        } catch {
            saveError = error.localizedDescription
            return
        }
        let event = TrackingActivityEvent(
            brandID: can.resolvedBrandID,
            backupID: can.backupID,
            kind: .noteChanged,
            drinkNameSnapshot: can.name,
            statusRaw: can.status.rawValue
        )
        Task { try? await TrackingActivityStore.shared.record(event) }
        dismiss()
        DispatchQueue.main.async {
            onSave()
        }
    }
}

private var sippedCollectionLeadingToolbarPlacement: ToolbarItemPlacement {
    #if os(iOS)
    .topBarLeading
    #else
    .navigation
    #endif
}

private var sippedCollectionTrailingToolbarPlacement: ToolbarItemPlacement {
    #if os(iOS)
    .topBarTrailing
    #else
    .primaryAction
    #endif
}

#Preview {
    @Previewable @State var path: [AppRoute] = []
    let previewBrandID = BrandID(rawValue: "11111111-1111-4111-8111-111111111111")
    CollectionView(
        navigationPath: $path,
        brandID: previewBrandID,
        activeScope: .brand(previewBrandID)
    )
        .modelContainer(SippedStoreConfiguration.makePreviewContainer())
        .environmentObject(SipLoggingAnimationCoordinator())
        .environmentObject(BrandPreferencesController(document: .defaultDocument()))
}
