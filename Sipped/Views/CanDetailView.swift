import SwiftUI
import SwiftData
import CoreTransferable
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// A prepared delete returns nil after a successful save, or a displayable persistence error. The
// parent invokes it only after replacing every view that could still read the deleted model.
typealias PreparedCanDeletion = @MainActor () -> String?
// Stable owners retain the editor while detail still coordinates its model-free delete boundary.
typealias CanDetailEditorPresenter = (
    Can, @escaping () -> Void, @escaping (@escaping PreparedCanDeletion) -> Void
) -> Void

// Can Detail consumes a can-only path, while every owning screen stores durable AppRoute values.
// This shared adapter publishes the complete typed path in one write so NavigationStack never
// observes the temporary pop that previously occurred between removing and appending a drink.
@MainActor
enum CanNavigationPathBindingAdapter {
    static func binding(
        appRoutes: Binding<[AppRoute]>,
        resolveCan: @escaping (BrandID, UUID) -> Can?,
        didSetCanPath: @escaping ([Can]) -> Void = { _ in }
    ) -> Binding<[Can]> {
        Binding(
            get: {
                appRoutes.wrappedValue.compactMap { route in
                    guard case .drink(let brandID, let backupID) = route else { return nil }
                    return resolveCan(brandID, backupID)
                }
            },
            set: { newPath in
                didSetCanPath(newPath)

                // Build the replacement as a local value before assigning it. This guarantees the
                // typed owner receives one complete path instead of an ancestor-only intermediate.
                var completePath = appRoutes.wrappedValue
                completePath.removeAll(where: \.isDrink)
                completePath.append(contentsOf: newPath.map {
                    .drink(brandID: $0.resolvedBrandID, backupID: $0.backupID)
                })
                appRoutes.wrappedValue = completePath
            }
        )
    }
}

struct CanDetailView: View {
    let can: Can
    let cans: [Can]
    let allCans: [Can]
    @Binding var navigationPath: [Can]
    let heroNamespace: Namespace.ID?
    // A stable navigation owner can host the editor independently of this live-model detail.
    let presentEditor: CanDetailEditorPresenter?
    private let readinessScheduler: CanDetailReadinessScheduler

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dailyAppearance) private var dailyAppearance
    @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
    @EnvironmentObject private var sipLogAnimator: SipLoggingAnimationCoordinator
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
    @Query private var packagingFamilies: [DrinkFamily]
    @Query private var packagingVariants: [PackagingVariant]
    @Query private var packagingLinks: [PackagingVariantLink]
    @Query private var voiceNoteAttachments: [CanVoiceNoteAttachment]
    @Namespace private var photoViewerNamespace
    @StateObject private var detailCache = CanDetailCache()
    // Observation keeps phase publications scoped to the one-point timing overlay instead of
    // invalidating every section in this large detail hierarchy.
    @State private var presentationReadiness = CanDetailPresentationReadiness()
    @State private var showingEdit: Bool = false
    @State private var showingStoryEditor: Bool = false
    @State private var hasPlayedHeroEntrance: Bool = false
    @State private var saveToast: SaveToastPayload?
    @State private var saveError: String?
    @State private var heroGlobalFrame: CGRect?
    @State private var headerScrollProgress: CGFloat = 0
    @State private var catalogueState = CanDetailCatalogueState()
    @State private var renderedFrameRoute: CanDetailRouteIdentity?
    @State private var preparedRouteIdentity: CanDetailRouteIdentity?
    // A route can disappear with Fridge and later return with the same durable identity. Rotating
    // this token recreates the rendered-frame probe so restored detail content cannot reuse a
    // probe that already fired before the intervening tab switch.
    @State private var presentationID = UUID()
    @State private var localCacheInvalidationRevision = 0
    @State private var presentedPhotoViewer: CanPhotoViewerPresentation?
    @State private var photoGallery: [CanPhotoMetadata] = []
    @State private var preparedDeletion: PreparedCanDeletion?
    @State private var isPreparingDeletion = false
    @State private var ratingPredictionHistory: [RatingPredictionRecord]?
    @AppStorage(DrinkDetailHeaderLayout.storageKey) private var detailHeaderLayoutRaw: String = DrinkDetailHeaderLayout.fullHero.rawValue
    private let detailScrollCoordinateSpace = "canDetailScroll"

    init(
        can: Can,
        cans: [Can],
        allCans: [Can],
        navigationPath: Binding<[Can]>,
        heroNamespace: Namespace.ID? = nil,
        readinessScheduler: CanDetailReadinessScheduler = .live,
        presentEditor: CanDetailEditorPresenter? = nil
    ) {
        self.can = can
        self.cans = cans
        self.allCans = allCans
        self._navigationPath = navigationPath
        self.heroNamespace = heroNamespace
        self.readinessScheduler = readinessScheduler
        self.presentEditor = presentEditor
        let canSyncID = can.syncID
        _voiceNoteAttachments = Query(
            filter: #Predicate<CanVoiceNoteAttachment> { note in
                note.ownerCanSyncID == canSyncID
            }
        )
    }

    private var detailHeaderLayout: DrinkDetailHeaderLayout {
        DrinkDetailHeaderLayout(
            rawValue: dailyAppearance.effectiveDetailHeaderRaw(manual: detailHeaderLayoutRaw)
        ) ?? .fullHero
    }

    private var brandDisplaySettings: BrandDisplaySettings {
        brandPreferencesController.document.displaySettings(for: can.resolvedBrandID)
    }

    private var brandDisplayName: String {
        brandPreferencesController.document.displayName(for: can.resolvedBrandID)
    }

    private var routeIdentity: CanDetailRouteIdentity {
        can.detailRouteIdentity
    }

    private var catalogueDefinition: DrinkDefinition? {
        catalogueState.definition(
            for: routeIdentity,
            drinkKey: can.catalogueDrinkKey
        )
    }

    private var hasFinishedCatalogueLookup: Bool {
        catalogueState.hasFinished(
            for: routeIdentity,
            drinkKey: can.catalogueDrinkKey
        )
    }

    private var packagingVariantResolution: PackagingVariantResolution {
        PackagingVariantStore.resolve(
            can: can,
            families: packagingFamilies,
            variants: packagingVariants,
            links: packagingLinks
        )
    }

    private var hasPackagingVariantLink: Bool {
        // Catalogue identity alone never makes packaging visible. Detail shows this optional
        // section only after an explicit live assignment has been saved for the physical record.
        PackagingVariantStore.activeLink(for: can, links: packagingLinks) != nil
    }

    private var storySharingFamily: DrinkFamily? {
        // Only a completely resolved explicit assignment offers family sharing. A partially
        // hydrated or invalid link keeps the ordinary package-specific story editor available.
        guard case .resolved = packagingVariantResolution,
              let link = PackagingVariantStore.activeLink(for: can, links: packagingLinks),
              let family = PackagingVariantStore.canonicalFamily(
                id: link.familyID,
                families: packagingFamilies
              ),
              family.brandIDRaw == can.brandIDRaw else {
            return nil
        }
        return family
    }

    private var exactVerifiedNutrition: VerifiedNutrition? {
        let selectedSize = can.customSizeMilliliters ?? can.size?.volumeMilliliters
        guard let selectedSize else { return nil }
        return catalogueDefinition?.nutrition.first { $0.sizeMillilitres == selectedSize }
    }

    private var usesCompactHeader: Bool {
        detailHeaderLayout == .compact
    }

    private var visibleHeaderScrollProgress: CGFloat {
        reduceMotion ? 0 : headerScrollProgress
    }

    private var photoViewerCacheKey: String? {
        ThumbnailCache.key(
            for: can.persistentModelID,
            photoRevision: can.photoRevision,
            photoData: can.photoData,
            // Including the pixel ceiling in the variant prevents a future quality change from
            // silently reusing a smaller persisted viewer bitmap.
            variant: "viewer-4096"
        )
    }

    private var detailPhotoCacheKey: String? {
        ThumbnailCache.key(
            for: can.persistentModelID,
            photoRevision: can.photoRevision,
            photoData: can.photoData,
            variant: detailHeaderLayout.photoCacheVariant
        )
    }

    private var adjacentDetailPhotoCans: [Can] {
        let currentIndex = cans.firstIndex { $0.persistentModelID == can.persistentModelID }
        return DrinkDetailPhotoPrefetchPlanner
            .adjacentIndices(currentIndex: currentIndex, count: cans.count)
            .map { cans[$0] }
    }

    private var adjacentDetailPhotoRequests: [ThumbnailCache.Request] {
        adjacentDetailPhotoCans.compactMap { adjacentCan in
            guard let photoData = adjacentCan.photoData,
                  let key = ThumbnailCache.key(
                    for: adjacentCan.persistentModelID,
                    photoRevision: adjacentCan.photoRevision,
                    photoData: photoData,
                    variant: detailHeaderLayout.photoCacheVariant
                  ) else {
                return nil
            }
            return ThumbnailCache.Request(
                photoData: photoData,
                key: key,
                maxPixelSize: detailHeaderLayout.photoMaxPixelSize
            )
        }
    }

    private var isFirstFramePresented: Bool {
        renderedFrameRoute == routeIdentity
    }

    private var detailRefreshRequest: CanDetailRefreshRequest {
        CanDetailRefreshRequest(
            routeIdentity: routeIdentity,
            selectedRevision: can.revision,
            localInvalidationRevision: localCacheInvalidationRevision,
            navigationRecords: cans.map {
                .init(routeIdentity: $0.detailRouteIdentity, revision: $0.revision)
            },
            collectionRecords: allCans.map {
                .init(routeIdentity: $0.detailRouteIdentity, revision: $0.revision)
            },
            isFirstFramePresented: isFirstFramePresented
        )
    }

    private var adjacentDetailPhotoPrefetchRequest: CanDetailPrefetchRequest {
        CanDetailPrefetchRequest(
            routeIdentity: routeIdentity,
            headerLayoutRawValue: detailHeaderLayout.rawValue,
            adjacentPhotos: adjacentDetailPhotoCans.map {
                .init(routeIdentity: $0.detailRouteIdentity, revision: $0.photoRevision)
            },
            isFirstFramePresented: isFirstFramePresented
        )
    }

    private var catalogueRequest: CanDetailCatalogueRequest {
        CanDetailCatalogueRequest(
            routeIdentity: routeIdentity,
            drinkKey: can.catalogueDrinkKey,
            isFirstFramePresented: isFirstFramePresented
        )
    }

    private var decorationRequest: CanDetailDecorationRequest {
        CanDetailDecorationRequest(
            routeIdentity: routeIdentity,
            isFirstFramePresented: isFirstFramePresented,
            reducesMotion: reduceMotion
        )
    }

    private var detailCacheSnapshot: CanDetailCache.Snapshot? {
        detailCache.snapshot(for: routeIdentity)
    }

    private var navigationContext: CanDetailNavigationContext {
        let currentIndex = cans.firstIndex { $0.persistentModelID == can.persistentModelID }
        return CanDetailNavigationContext(
            currentIndex: currentIndex,
            hasContextNavigation: cans.count > 1,
            previousCan: currentIndex.flatMap { $0 > 0 ? cans[$0 - 1] : nil },
            nextCan: currentIndex.flatMap { $0 + 1 < cans.endIndex ? cans[$0 + 1] : nil }
        )
    }

    private var detail: CanDetailDisplayData {
        detailCacheSnapshot?.display ?? CanDetailDisplayData(
            name: can.name,
            status: can.status,
            buyAgain: can.buyAgain,
            rating: can.rating,
            averageCatalogueRating: can.averageCatalogueRating,
            averageSillyRating: can.averageSillyRating,
            tasteRating: can.tasteRating,
            canDesignRating: can.canDesignRating,
            chaosRating: can.chaosRating,
            emotionalAttachmentRating: can.emotionalAttachmentRating,
            editionTags: can.editionTags,
            specialTags: can.specialTags,
            flavourTags: can.flavourTags,
            occasionTags: can.displayOccasionTags,
            moodTags: can.displayMoodTags,
            dateAdded: can.dateAdded,
            dateBought: can.displayDateBought,
            dateDrank: can.dateDrank,
            temperature: can.temperature,
            displaySizeDescription: can.displaySizeDescription,
            estimatedPrice: can.estimatedPrice,
            caffeineMilligrams: can.customCaffeineMilligrams
                ?? Can.nutritionEdition(from: can.editionTags)?.caffeineMilligrams
                ?? exactVerifiedNutrition?.caffeineMilligrams
                ?? (can.resolvedBrandID == .monsterEnergy ? Tag.defaultCaffeineMilligrams : nil),
            taurineMilligrams: can.customTaurineMilligrams
                ?? Can.nutritionEdition(from: can.editionTags)?.taurineMilligrams
                ?? exactVerifiedNutrition?.taurineMilligrams
                ?? (can.resolvedBrandID == .monsterEnergy ? Tag.defaultTaurineMilligrams : nil),
            sugarGrams: can.customSugarGrams
                ?? Can.nutritionEdition(from: can.editionTags)?.sugarGrams
                ?? exactVerifiedNutrition?.sugarGrams.map { Int($0.rounded()) }
                ?? (can.resolvedBrandID == .monsterEnergy ? Tag.defaultSugarGrams : nil),
            notes: can.notes,
            story: can.story,
            hasTexture: can.hasTexture
        )
    }

    private var ratingPredictionCandidate: RatingPredictionCandidate? {
        // A saved main rating is authoritative and removes prediction prominence immediately.
        RatingPredictionFeatures.candidate(for: can)
    }

    @ViewBuilder
    var body: some View {
        if isPreparingDeletion {
            // This replacement contains no Can reads. Its appearance is the lifecycle boundary
            // proving the detail hierarchy is safe before the prepared SwiftData delete executes.
            SippedThemeBackground()
                .ignoresSafeArea()
                .accessibilityHidden(true)
                .onAppear(perform: performPreparedDeletion)
        } else {
            detailBody
        }
    }

    private var detailBody: some View {
        ScrollView {
            VStack(spacing: 20) {
                // This near-zero probe reads the scroll offset without affecting the visual layout.
                Color.clear
                    .frame(height: 1)
                    .background(scrollDepthReporter)

                // In compact mode the header card can change height from can to can, so the page controls stay pinned above it.
                if usesCompactHeader {
                    canNavigationControls
                }

                headerSection

                if !usesCompactHeader {
                    canNavigationControls
                }

                if !usesCompactHeader {
                    titleSection
                }

                ratingSection

                if let ratingPredictionCandidate, let ratingPredictionHistory {
                    RatingPredictionView(
                        candidate: ratingPredictionCandidate,
                        records: ratingPredictionHistory
                    )
                }

                stateActionSection

                if !usesCompactHeader {
                    tagsSection
                }

                contextSection

                if hasPackagingVariantLink {
                    packagingVariantSection
                }

                datesSection

                infoSection

                // A separate review owns Health writes; rendering a saved drink never exports it.
                CaffeineHealthDrinkSection(can: can, catalogueCaffeine: exactVerifiedNutrition?.caffeineMilligrams)

                catalogueFactsSection

                sillyBreakdownSection

                if brandDisplaySettings.showsStories && can.hasStory {
                    storyCard
                }

                if !detail.trimmedNotes.isEmpty {
                    notesCard
                }

                if let voiceNote, voiceNote.playableData != nil {
                    VoiceNotePlaybackCard(value: voiceNote)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .sippedCardStyle(stroke: SippedThemeColor.surfaceStroke)
                }

                similarDrinksSection

                Spacer(minLength: 44)
            }
            .sippedPrimaryContentLayout(topPadding: 16, bottomPadding: 16)
        }
        .coordinateSpace(name: detailScrollCoordinateSpace)
        // A stable route identifier lets runtime tests distinguish the selected saved record from
        // same-named Similar cards without changing how VoiceOver groups the detail contents.
        .accessibilityIdentifier(
            "drink-detail.\(can.resolvedBrandID.rawValue).\(can.backupID.uuidString)"
        )
        // Use the shared tab-bar inset so the final section can clear the floating bar without
        // leaving the old oversized gap below the last card.
        .sippedScrollableBottomInset(SippedScrollableChrome.floatingTabBarClearance)
        // The detail page needs a themed root surface so the window background does not leak through.
        .sippedScreenBackground()
        .sippedThemeResponsive()
        .sippedInlineNavigationTitle()
        .heroNavigationTransition(sourceID: can.persistentModelID, namespace: heroNamespace)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    toggleFavourite()
                } label: {
                    Label(
                        can.isFavourite ? "Remove favourite" : "Add favourite",
                        systemImage: can.isFavourite ? "heart.fill" : "heart"
                    )
                }
                .foregroundStyle(
                    can.isFavourite ? SippedThemeColor.danger : SippedThemeColor.accent
                )
            }
            ToolbarItem(placement: .primaryAction) {
                // Transferable renders the large card only after Share is tapped, keeping ordinary
                // detail navigation and scrolling free of ImageRenderer work.
                ShareLink(
                    item: CanDetailShareItem(
                        can: can,
                        wishlistFeaturesEnabled: wishlistFeaturesEnabled
                    ),
                    preview: SharePreview(can.name)
                ) {
                    Image(systemName: "square.and.arrow.up")
                        // The share action should match the theme accent used elsewhere in the app.
                        .foregroundStyle(SippedThemeColor.accentText)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") {
                    if let presentEditor {
                        presentEditor(can, {
                            // Recreation may leave the old detail route unavailable. Refresh only
                            // a surviving source, preserving gallery/cache updates on ordinary Save.
                            guard can.modelContext != nil, !can.isDeleted else { return }
                            refreshSelectedDetailDisplay()
                            loadPhotoGallery()
                        }, { deletion in
                            // A root-hosted form must preserve the same safe local Delete handoff
                            // as the detail-owned sheet before SwiftData invalidates photo faults.
                            preparedDeletion = deletion
                            isPreparingDeletion = true
                        })
                    } else {
                        showingEdit = true
                    }
                }
                .foregroundStyle(SippedThemeColor.accentText)
                .fontWeight(.semibold)
            }
        }
        .task(id: detailRefreshRequest) {
            let request = detailRefreshRequest
            guard await readinessScheduler.admit(
                .secondaryContent,
                isFirstFramePresented: request.isFirstFramePresented
            ) else { return }
            // Projection waits for the first material frame and runs once per record generation;
            // body updates then reuse immutable values instead of walking a 5,000-record store.
            ratingPredictionHistory = allCans.compactMap(RatingPredictionRecord.init(can:))
            // The exact request identity cancels analysis when the route or any observed record
            // revision changes; the cache independently checks identity again before publication.
            await refreshDetailContent(for: request)
        }
        .task(id: can.photoRevision) {
            loadPhotoGallery()
        }
        .task(id: catalogueRequest) {
            let request = catalogueRequest
            guard await readinessScheduler.admit(
                .catalogue,
                isFirstFramePresented: request.isFirstFramePresented
            ) else { return }
            await loadCatalogueDefinition(for: request)
        }
        .task(id: adjacentDetailPhotoPrefetchRequest) {
            let request = adjacentDetailPhotoPrefetchRequest
            guard await readinessScheduler.admit(
                      .adjacentPhotoPrefetch,
                      isFirstFramePresented: request.isFirstFramePresented
                  ),
                  renderedFrameRoute == request.routeIdentity,
                  !Task.isCancelled else { return }
            // External photo bytes are first read here, after a real detail frame has committed.
            // ThumbnailCache forwards route cancellation into disk/decode/write workers.
            await ThumbnailCache.prefetch(adjacentDetailPhotoRequests)
        }
        .task(id: decorationRequest) {
            await playDetailEntrance(for: decorationRequest)
        }
        .overlay(alignment: .topLeading) {
            ZStack {
                CanDetailTransitionPerformanceOverlay(
                    readiness: presentationReadiness,
                    routeIdentity: routeIdentity,
                    presentationID: presentationID,
                    onFirstFrame: { presentedRoute in
                        // The display-link callback is the single gate for cache, catalogue,
                        // prefetch, and decoration tasks. A late A callback cannot unlock B.
                        guard presentedRoute == routeIdentity else { return }
                        renderedFrameRoute = presentedRoute
                    }
                )
                // Detail's readiness object owns the semantic phases; this isolated probe adds the
                // NavigationStack motion end. A viewer dismissal needs a fresh material-frame probe
                // because the still-mounted detail route has already reported its original frame.
                SippedTransitionDestinationProbe(
                    scenarios: [.detailPush],
                    marksFirstFrameAndInteractive: false
                )
                SippedTransitionDestinationProbe(
                    scenarios: [.photoViewerDismiss],
                    marksFirstFrameAndInteractive: true
                )
            }
        }
        .onAppear {
            preparePresentation(for: routeIdentity)
        }
        .onChange(of: routeIdentity) { _, newRoute in
            ratingPredictionHistory = nil
            preparePresentation(for: newRoute)
        }
        .onChange(of: detailPhotoCacheKey) { _, newKey in
            // A photo edit changes cache identity without replacing the route. Reset only the
            // thumbnail phase while preserving already-proven core and secondary readiness.
            presentationReadiness.beginRoute(routeIdentity, expectedThumbnailKey: newKey)
        }
        .onDisappear {
            presentationReadiness.cancelRoute(routeIdentity)
            preparedRouteIdentity = nil
        }
        .sheet(isPresented: $showingEdit, onDismiss: {
            guard !isPreparingDeletion else { return }
            // Form saves advance the sync revision and schedule secondary recomputation. Refreshing
            // only this route's display prevents old core values during the sheet dismissal.
            refreshSelectedDetailDisplay()
            loadPhotoGallery()
        }) {
            CanFormView(
                can: can,
                trackingContext: TrackingRecordContext(can: can),
                onSave: { toast in
                    // The detail screen shows the toast after edit-sheet dismissal so
                    // the save confirmation feels attached to the record being viewed.
                    saveToast = toast
                },
                onDelete: {
                    dismiss()
                },
                onDeletePreparation: { deletion in
                    // Retain the value-only operation while the live detail is swapped out. The
                    // replacement's onAppear is the signal that it is safe to invalidate `can`.
                    preparedDeletion = deletion
                    isPreparingDeletion = true
                }
            )
        }
        .sheet(isPresented: $showingStoryEditor, onDismiss: {
            // Story saves intentionally do not advance the can's sync revision. Refresh only this
            // route's display payload so the edited text is immediate without rescanning records.
            refreshSelectedDetailDisplay()
        }) {
            CanStoryEditorView(
                can: can,
                family: storySharingFamily,
                packagingLinks: packagingLinks
            )
        }
        .canPhotoViewerPresentation(
            item: $presentedPhotoViewer,
            namespace: photoViewerNamespace,
            onDismissRequested: {
                SippedTransitionPerformance.begin(.photoViewerDismiss)
            },
            onDismiss: {
                presentationReadiness.cancelViewerPresentation(
                    for: routeIdentity,
                    expectedKey: photoViewerCacheKey
                )
            },
            onImagePhaseChange: { phase in
                presentationReadiness.markViewerImagePhase(phase)
            }
        )
        .saveToast($saveToast)
        .alert("Could not save changes", isPresented: Binding(
            get: { saveError != nil },
            set: { if !$0 { saveError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(saveError ?? "Please try again.")
        }
        .sippedNavBarStyle()
    }

    private func performPreparedDeletion() {
        guard let preparedDeletion else { return }
        self.preparedDeletion = nil
        if let errorMessage = preparedDeletion() {
            // A rollback leaves the model valid, so the detail can safely return and explain why
            // the requested delete did not complete.
            showingEdit = false
            isPreparingDeletion = false
            saveError = errorMessage
        }
    }

    private func playDetailEntrance(for request: CanDetailDecorationRequest) async {
        guard await readinessScheduler.admit(
                  .decoration,
                  isFirstFramePresented: request.isFirstFramePresented
              ),
              request.routeIdentity == routeIdentity,
              !Task.isCancelled else { return }

        switch CanDetailDecorationPolicy.mode(reducesMotion: request.reducesMotion) {
        case .immediate:
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                // Re-applying the model value in a disabled transaction snaps any in-flight star
                // interpolation to completion when Reduce Motion changes while detail is visible.
                hasPlayedHeroEntrance = true
            }
            presentationReadiness.markDecorativeContentComplete(for: request.routeIdentity)
            return

        case .spring:
            guard !hasPlayedHeroEntrance else { return }

            // Decoration begins only after core metadata has committed, but no fixed loading delay
            // is involved. A rated detail reports completion from the final star's real animation;
            // a detail with no visible stars has no decorative motion and completes immediately.
            hasPlayedHeroEntrance = true
            guard detail.hasVisibleRating, detail.rating > 0 else {
                presentationReadiness.markDecorativeContentComplete(for: request.routeIdentity)
                return
            }
        }
    }

    @ViewBuilder
    private var canNavigationControls: some View {
        if navigationContext.hasContextNavigation {
            HStack(spacing: 10) {
                Button {
                    navigate(to: navigationContext.previousCan)
                } label: {
                    Label("Previous", systemImage: "chevron.left")
                        .labelStyle(.iconOnly)
                        .frame(width: 18, height: 18)
                }
                .sippedSecondaryAction()
                .disabled(navigationContext.previousCan == nil)
                .opacity(navigationContext.previousCan == nil ? 0.46 : 1)
                .accessibilityLabel("Previous drink")

                if let currentIndex = navigationContext.currentIndex {
                    Text("\(currentIndex + 1) of \(cans.count)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(SippedThemeColor.elevatedCard.opacity(0.76), in: Capsule())
                        .accessibilityLabel("Drink \(currentIndex + 1) of \(cans.count)")
                }

                Button {
                    navigate(to: navigationContext.nextCan)
                } label: {
                    Label("Next", systemImage: "chevron.right")
                        .labelStyle(.iconOnly)
                        .frame(width: 18, height: 18)
                }
                .sippedSecondaryAction()
                .disabled(navigationContext.nextCan == nil)
                .opacity(navigationContext.nextCan == nil ? 0.46 : 1)
                .accessibilityLabel("Next drink")
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func navigate(to destination: Can?) {
        guard let destination else { return }

        // Replace the visible detail in one binding write. Splitting this into remove/append lets
        // an adapted AppRoute owner process the empty path and destroy this destination first.
        var completePath = navigationPath
        if completePath.isEmpty {
            completePath.append(destination)
        } else {
            completePath[completePath.index(before: completePath.endIndex)] = destination
        }
        navigationPath = completePath
    }

    private var headerSection: some View {
        Group {
            switch detailHeaderLayout {
            case .fullHero:
                FullHeroDrinkHeader(
                    can: can,
                    scrollProgress: visibleHeaderScrollProgress,
                    onPhotoFrameChange: { heroGlobalFrame = $0 },
                    onPhotoTap: presentPhotoViewer,
                    onPhotoPhaseChange: reportThumbnailPhase,
                    photoTransitionID: photoViewerCacheKey,
                    photoTransitionNamespace: photoViewerNamespace
                )
            case .compact:
                CompactDrinkHeader(
                    can: can,
                    brandName: brandDisplayName,
                    displaySizeDescription: detail.displaySizeDescription,
                    estimatedPrice: detail.estimatedPrice,
                    scrollProgress: visibleHeaderScrollProgress,
                    onPhotoFrameChange: { heroGlobalFrame = $0 },
                    onPhotoTap: presentPhotoViewer,
                    onPhotoPhaseChange: reportThumbnailPhase,
                    photoTransitionID: photoViewerCacheKey,
                    photoTransitionNamespace: photoViewerNamespace
                )
            }
        }
        .scaleEffect(sipLogAnimator.isAnimating(can.persistentModelID) ? 1.02 : 1)
        .offset(y: sipLogAnimator.isAnimating(can.persistentModelID) ? -8 : 0)
    }

    private func presentPhotoViewer(preview: LoadedDrinkDetailPhoto) {
        guard let photoData = can.photoData, let photoViewerCacheKey else { return }
        // This source action is the viewer's dispatch boundary. Its existing readiness clock still
        // measures the independent 4096-pixel request from the same tap.
        SippedTransitionPerformance.begin(.photoViewerPresent)
        presentationReadiness.beginViewerPresentation(expectedKey: photoViewerCacheKey)
        let fallback = CanPhotoMetadata(
            id: CanPhotoGalleryStore.legacyIdentity(canSyncID: can.syncID),
            revision: can.photoRevision, isPrimary: true
        )
        let gallery = photoGallery.isEmpty ? [fallback] : photoGallery
        let primaryID = gallery.first(where: \.isPrimary)?.id ?? fallback.id
        let container = modelContext.container
        let ownerID = can.syncID
        let usesLegacyFallback = photoGallery.isEmpty
        let items = gallery.enumerated().map { index, photo in
            let cacheKey = photo.id == primaryID
                ? photoViewerCacheKey
                : "viewer-4096-attachment-\(photo.id.uuidString.lowercased())-\(photo.revision.uuidString.lowercased())"
            let label = "Photo \(index + 1) of \(gallery.count) for \(can.name)"
            return CanPhotoViewerItem(
                id: photo.id, cacheKey: cacheKey, accessibilityLabel: label,
                previewImage: photo.id == primaryID ? preview.image : nil,
                loadPhotoData: {
                    if usesLegacyFallback { return photoData }
                    return try? await CanPhotoGalleryStore.photoData(for: photo, ownerID: ownerID, container: container)
                }
            )
        }
        guard items.contains(where: { $0.id == primaryID }) else { return }
        presentedPhotoViewer = CanPhotoViewerPresentation(items: items, initialID: primaryID)
    }

    private func loadPhotoGallery() {
        // Metadata remains cheap on detail entry. The viewer owns later, bounded payload requests.
        photoGallery = (try? CanPhotoGalleryStore.metadata(for: can.syncID, in: modelContext)) ?? []
    }

    private var voiceNote: CanVoiceNoteValue? {
        // Query observation publishes delayed CloudKit asset hydration without loading voice rows
        // for any other drink. Mutation metadata deterministically chooses the newest duplicate.
        voiceNoteAttachments.max { lhs, rhs in
            if lhs.mutationRevision != rhs.mutationRevision {
                return lhs.mutationRevision < rhs.mutationRevision
            }
            if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt < rhs.updatedAt }
            return lhs.revision.uuidString < rhs.revision.uuidString
        }.map {
            CanVoiceNoteValue(
                revision: $0.revision,
                mutationRevision: $0.mutationRevision,
                data: $0.audioData.map { Data($0) },
                durationMilliseconds: $0.durationMilliseconds,
                isRemoved: $0.isRemoved
            )
        }
    }

    private func reportThumbnailPhase(_ phase: DrinkDetailPhotoPhase) {
        // The header reports only after yielding to the parent's route preparation. This callback
        // stays fail-closed: a removed A header can never make A active again after B is visible.
        presentationReadiness.markThumbnailPhase(phase, for: routeIdentity)
    }

    private var titleSection: some View {
        VStack(spacing: 12) {
            Text(brandDisplayName.uppercased())
                .font(.caption.weight(.bold))
                .foregroundStyle(SippedThemeColor.accentText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Text(detail.name)
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(SippedThemeColor.primaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            FlowLayout(spacing: 8, lineSpacing: 8) {
                if WishlistFeatureVisibility.presents(
                    status: detail.status,
                    isEnabled: wishlistFeaturesEnabled
                ) {
                    statusBadge
                }
                if detail.hasBuyAgainBadge {
                    buyAgainBadge
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var ratingSection: some View {
        if detail.hasVisibleRating {
            VStack(alignment: .center, spacing: 6) {
                if detail.rating > 0 {
                    HStack(alignment: .center, spacing: 10) {
                        // Only the star glyphs animate; the number and labels stay visible immediately.
                        PoppingStarRatingDisplay(
                            rating: detail.rating,
                            isActive: reduceMotion || hasPlayedHeroEntrance,
                            size: 18,
                            spacing: 3,
                            onAnimationComplete: {
                                // A removed route can still finish its compositor tail. Identity
                                // validation keeps that callback from completing the next can.
                                guard routeIdentity == presentationReadiness.routeIdentity else {
                                    return
                                }
                                presentationReadiness.markDecorativeContentComplete(
                                    for: routeIdentity
                                )
                            }
                        )
                        RollingRecordNumber(value: detail.rating, style: .oneDecimal, isActive: detailCacheSnapshot?.highestRatedDrinkID == can.persistentModelID)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(SippedThemeColor.primaryText)
                        Text("Main")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(SippedThemeColor.primaryText)

                        sillyAverageBadge
                    }
                }

                if detailCacheSnapshot?.highestRatedDrinkID == can.persistentModelID {
                    // The centred record callout stays below the whole rating row so awards never separate the two ratings.
                    HStack(alignment: .center, spacing: 8) {
                        RecordBadgePill(text: "New record")
                        Text("Highest rated drink in the collection")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(SippedThemeColor.secondaryText)
                    }
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: true, vertical: false)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private var sillyAverageBadge: some View {
        if let average = detail.averageCatalogueRating, average > 0 {
            Text(String(format: "Avg %.1f", average))
                .font(.caption.weight(.bold))
                .foregroundStyle(SippedThemeColor.ratingText)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(SippedThemeColor.rating.opacity(0.14), in: Capsule())
        }
    }

    @ViewBuilder
    private var stateActionSection: some View {
        switch detail.status {
        case .drank:
            EmptyView()
        case .bought:
            Button {
                markDrank()
            } label: {
                Label("Mark as Drank", systemImage: CanStatus.drank.systemImage)
                    .frame(maxWidth: .infinity)
            }
            .sippedPrimaryAction()
        case .wishlist:
            if wishlistFeaturesEnabled {
                Button {
                    markBought()
                } label: {
                    Label("Mark as Bought", systemImage: CanStatus.bought.systemImage)
                        .frame(maxWidth: .infinity)
                }
                .sippedPrimaryAction()
            }
        }
    }

    private var buyAgainBadge: some View {
        let value = detail.buyAgain ?? .unsure
        return HStack(spacing: 6) {
            Image(systemName: value.systemImage)
            Text(value.rawValue)
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(value.tint.opacity(0.15), in: Capsule())
        .foregroundStyle(value.tint)
        .overlay(Capsule().stroke(value.tint.opacity(0.5), lineWidth: 1))
    }

    private var statusBadge: some View {
        HStack(spacing: 6) {
            Image(systemName: detail.status.systemImage)
            Text(detail.status.rawValue)
        }
        .font(.subheadline.weight(.bold))
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(detail.status.tint.opacity(0.18), in: Capsule())
        .foregroundStyle(detail.status.tint)
        .overlay(Capsule().stroke(detail.status.tint.opacity(0.6), lineWidth: 1))
    }

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Notes")
                .font(.headline)
                .foregroundStyle(SippedThemeColor.accentText)
            Text(detail.trimmedNotes)
                .foregroundStyle(SippedThemeColor.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .sippedCardStyle(stroke: SippedThemeColor.surfaceStroke)
    }

    private var storyCard: some View {
        Button {
            showingStoryEditor = true
        } label: {
            storyCardContent
        }
        .buttonStyle(.plain)
        .sippedPressableCard()
        .accessibilityHint(detail.trimmedStory.isEmpty ? "Opens the story editor" : "Opens this story for editing")
    }

    private var storyCardContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "book.closed.fill")
                    .font(.headline)
                Text("Can Story")
                    .font(.headline)
                Spacer()
                if detail.trimmedStory.isEmpty {
                    Image(systemName: "plus.circle.fill")
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "pencil.circle.fill")
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(SippedThemeColor.accentText)

            if detail.trimmedStory.isEmpty {
                Text("Add the story printed on the back of this can")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.secondaryText)
            } else {
                Text(detail.trimmedStory)
                    .sippedStoryTextStyle(size: 18.5)
                    .foregroundStyle(SippedThemeColor.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(
            SippedLinearGradient(
                colors: [SippedThemeColor.accent.opacity(0.12), SippedThemeColor.card.opacity(0.94)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .sippedCardStyle(stroke: SippedThemeColor.accent.opacity(0.45))
    }

    @ViewBuilder
    private var tagsSection: some View {
        let groups = tagGroups
        if !groups.isEmpty {
            compactSection(title: "Tags", systemImage: "tag.fill") {
                FlowLayout(spacing: 7, lineSpacing: 7) {
                    ForEach(groups.flatMap(\.tags)) { tag in
                        tagChip(tag)
                    }
                }
            }
        }
    }

    private var tagGroups: [(title: String, tags: [Tag])] {
        [
            ("Edition", detail.editionTags),
            ("Special", detail.specialTags),
            ("Flavour", detail.flavourTags)
        ].filter { !$0.tags.isEmpty }
    }

    @ViewBuilder
    private var contextSection: some View {
        let chips = contextChips
        if !chips.isEmpty {
            compactSection(title: "Context", systemImage: "sparkles") {
                FlowLayout(spacing: 7, lineSpacing: 7) {
                    ForEach(Array(chips.enumerated()), id: \.offset) { indexedChip in
                        let chip = indexedChip.element
                        contextChip(label: chip.label, value: chip.value, tint: chip.tint)
                    }
                }
            }
        }
    }

    private var contextChips: [(label: String, value: String, tint: AnyShapeStyle)] {
        let occasions = detail.occasionTags.map { value in
            (
                "Occasion",
                ContextInsightsBuilder.displayName(value),
                CanOccasion(rawValue: value).map { AnyShapeStyle($0.tint) }
                    ?? AnyShapeStyle(SippedThemeColor.warning)
            )
        }
        let moods = detail.moodTags.map { value in
            (
                "Mood",
                ContextInsightsBuilder.displayName(value),
                CanMood(rawValue: value).map { AnyShapeStyle($0.tint) }
                    ?? AnyShapeStyle(SippedThemeColor.editionTag)
            )
        }
        return occasions + moods
    }

    private func tagChip(_ tag: Tag) -> some View {
        Text(tag.name)
            .font(.subheadline.weight(.medium))
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(SippedThemeColor.text(for: tag.kind.tint))
            .background(SippedThemeColor(tag.kind.tint).opacity(0.16), in: Capsule())
            .overlay(Capsule().stroke(SippedThemeColor(tag.kind.tint).opacity(0.45), lineWidth: 1))
    }

    private func contextChip(label: String, value: String, tint: AnyShapeStyle) -> some View {
        // These optional chips mirror the tag style so the metadata stays readable without demanding attention.
        Text("\(label): \(value)")
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(tint)
            .background(tint.opacity(0.16), in: Capsule())
            .overlay(Capsule().stroke(tint.opacity(0.45), lineWidth: 1))
    }

    private var datesSection: some View {
        compactSection(title: "Dates", systemImage: "calendar") {
            FlowLayout(spacing: 8, lineSpacing: 8) {
                metadataChip(label: "Added", value: detail.dateAdded.formatted(date: .abbreviated, time: .omitted))
                if let dateBought = detail.dateBought {
                    metadataChip(label: "Bought", value: dateBought.formatted(date: .abbreviated, time: .omitted))
                }
                if detail.status == .drank, let dateDrank = detail.dateDrank {
                    metadataChip(label: "Drank", value: dateDrank.formatted(date: .abbreviated, time: .omitted))
                }
            }
        }
    }

    private var packagingVariantSection: some View {
        compactSection(title: "Packaging", systemImage: "shippingbox") {
            NavigationLink {
                PackagingVariantsView(
                    anchorCan: can,
                    allCans: allCans,
                    navigationPath: $navigationPath
                )
            } label: {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Packaging Variant")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(SippedThemeColor.secondaryText)
                        switch packagingVariantResolution {
                        case .unassigned:
                            Text("Not specified")
                                .font(.subheadline.bold())
                        case .resolved(let variant):
                            Text(variant.displayLabel)
                                .font(.subheadline.bold())
                            let details = [variant.periodDescription, variant.market]
                                .compactMap { $0 }
                            if !details.isEmpty {
                                Text(details.joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundStyle(SippedThemeColor.secondaryText)
                            }
                        case .downloading:
                            Text("Packaging variant is still downloading")
                                .font(.subheadline.bold())
                        case .invalidStoredLink:
                            Text("Packaging variant needs attention")
                                .font(.subheadline.bold())
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .background(
                    SippedThemeColor.elevatedCard,
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("can-detail.packaging-variants")
            .accessibilityHint("Shows every packaging variant and its exact physical records.")
        }
    }

    private var infoSection: some View {
        // Keeping the two chip flows in dedicated view types limits the generic metadata SwiftUI
        // must instantiate while NavigationStack prepares an animated Collection -> Detail push.
        CanDetailInfoSection(
            detail: detail,
            usesCompactHeader: usesCompactHeader,
            canTextureValue: brandDisplaySettings.presentedCanTextureValue(
                canHasTexture: detail.hasTexture
            ),
            canStoryValue: brandDisplaySettings.showsStories ? can.hasStory : nil,
            highestPrice: detailCacheSnapshot?.highestPrice ?? 0,
            highestCaffeine: detailCacheSnapshot?.highestCaffeine ?? 0,
            highestSugar: detailCacheSnapshot?.highestSugar ?? 0
        )
    }

    private func compactSection<Content: View>(
        title: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: systemImage)
                .font(.headline.weight(.bold))
                .foregroundStyle(SippedThemeColor.accentText)

            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .sippedCardStyle(stroke: SippedThemeColor.surfaceStroke)
    }

    @ViewBuilder
    private var catalogueFactsSection: some View {
        if let catalogueDefinition {
            compactSection(title: "Catalogue Facts", systemImage: "books.vertical.fill") {
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    metadataChip(label: "Name", value: catalogueDefinition.factualName)
                    metadataChip(
                        label: "Availability",
                        value: catalogueDefinition.availability.collectionLabel
                    )
                    if let edition = catalogueDefinition.edition {
                        metadataChip(label: "Edition", value: edition)
                    }
                    if let flavour = catalogueDefinition.flavour {
                        metadataChip(label: "Flavour", value: flavour)
                    }
                    if !catalogueDefinition.supportedSizesMillilitres.isEmpty {
                        metadataChip(
                            label: "Sizes",
                            value: catalogueDefinition.supportedSizesMillilitres
                                .map { "\($0)ml" }
                                .joined(separator: ", ")
                        )
                    }
                }
            }
        } else if hasFinishedCatalogueLookup, can.catalogueDrinkIDRaw != nil {
            Label(
                "The linked catalogue entry is unavailable. Your personal tracking data remains unchanged.",
                systemImage: "info.circle.fill"
            )
            .font(.footnote)
            .foregroundStyle(SippedThemeColor.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .sippedCardStyle(stroke: SippedThemeColor.surfaceStroke)
        }
    }

    private func metadataChip(
        label: String,
        value: String,
        numericValue: Double? = nil,
        numericStyle: RecordNumberStyle = .integer,
        unit: String? = nil,
        isRecord: Bool = false
    ) -> some View {
        CanDetailMetadataChip(
            label: label,
            value: value,
            numericValue: numericValue,
            numericStyle: numericStyle,
            unit: unit,
            isRecord: isRecord
        )
    }

    @ViewBuilder
    private var sillyBreakdownSection: some View {
        let metrics = sillyMetrics
        if !metrics.isEmpty {
            compactSection(title: "Silly Breakdown", systemImage: "sparkles") {
                FlowLayout(spacing: 7, lineSpacing: 7) {
                    ForEach(metrics) { metric in
                        sillyMetricChip(metric)
                    }
                }
            }
        }
    }

    private var sillyMetrics: [SillyMetric] {
        [
            SillyMetric(label: "Silly Avg", systemImage: "star.circle.fill", value: detail.averageSillyRating, tint: .accent),
            SillyMetric(label: "Taste", systemImage: "mouth.fill", value: detail.tasteRating, tint: .rating),
            SillyMetric(label: "Design", systemImage: "paintpalette.fill", value: detail.canDesignRating, tint: .flavourTag),
            SillyMetric(label: "Chaos", systemImage: "sparkles", value: detail.chaosRating, tint: .danger),
            SillyMetric(label: "Attachment", systemImage: "heart.fill", value: detail.emotionalAttachmentRating, tint: .warning)
        ].compactMap { metric in
            guard let value = metric.value, value > 0 else { return nil }
            return SillyMetric(label: metric.label, systemImage: metric.systemImage, value: value, tint: metric.tint)
        }
    }

    private func sillyMetricChip(_ metric: SillyMetric) -> some View {
        let semanticTint = SippedThemeColor(metric.tint)
        return HStack(spacing: 6) {
            Image(systemName: metric.systemImage)
                .font(.caption.weight(.bold))
            Text(metric.label)
                .font(.caption.weight(.semibold))
            Text(String(format: "%.1f", metric.value ?? 0))
                .font(.caption.weight(.bold))
        }
        .foregroundStyle(semanticTint)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(semanticTint.opacity(0.14), in: Capsule())
        .overlay(Capsule().stroke(semanticTint.opacity(0.4), lineWidth: 1))
    }

    @ViewBuilder
    private var similarDrinksSection: some View {
        if let similarDrinks = detailCacheSnapshot?.similarDrinks, !similarDrinks.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Similar Drinks")
                    .font(.headline)
                    .foregroundStyle(SippedThemeColor.accentText)

                ScrollView(.horizontal, showsIndicators: false) {
                    // Natural card heights prevent tag rows from being clipped, while top alignment
                    // keeps thumbnails and titles level when neighbouring cards have fewer tags.
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(similarDrinks) { similarCan in
                            Button {
                                navigationPath.append(similarCan)
                            } label: {
                                SimilarDrinkCard(can: similarCan)
                            }
                            .buttonStyle(.plain)
                            // Brand plus backup identity keeps automated navigation proof exact
                            // when separate saved records intentionally use the same drink name.
                            .accessibilityIdentifier(
                                "drink-detail.similar.\(similarCan.resolvedBrandID.rawValue).\(similarCan.backupID.uuidString)"
                            )
                        }
                    }
                    .padding(.horizontal, 1)
                    .padding(.bottom, 2)
                }
                .accessibilityIdentifier("drink-detail.similar-scroll")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .sippedCardStyle(stroke: SippedThemeColor.surfaceStroke)
        }
    }

    private func markDrank() {
        Task { await logSip() }
    }

    @MainActor
    private func logSip() async {
        // Commit only once and before the animation's suspension points. The synchronous status
        // change makes a queued second tap a no-op throughout the 620 ms visual flight.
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
        recordTrackingActivity(kind: .statusChanged)
        saveToast = SaveToastPayload(message: "Sip logged", systemImage: "takeoutbag.and.cup.and.straw.fill")
        refreshSelectedDetailDisplay()

        // Animation is deliberately last: persistence and the visible status update are not
        // delayed by the lift/flight timing or by a missing source frame.
        await sipLogAnimator.play(
            sourceID: can.persistentModelID,
            sourceFrame: heroGlobalFrame,
            snapshot: snapshot
        )
    }

    private func markBought() {
        SippedHaptics.notification(.success)
        can.transition(to: .bought)
        guard saveChanges() else { return }
        recordTrackingActivity(kind: .statusChanged)
        saveToast = SaveToastPayload(message: "Saved to the fridge", systemImage: "cart.fill")
        refreshSelectedDetailDisplay()
    }

    private func preparePresentation(for routeIdentity: CanDetailRouteIdentity) {
        guard preparedRouteIdentity != routeIdentity else { return }
        preparedRouteIdentity = routeIdentity
        // The presentation token changes independently from the route because the same open drink
        // is reconstructed when its Fridge tab returns from Stats or Settings.
        presentationID = UUID()
        renderedFrameRoute = nil
        hasPlayedHeroEntrance = false
        catalogueState.begin(
            routeIdentity: routeIdentity,
            drinkKey: can.catalogueDrinkKey
        )
        presentationReadiness.beginRoute(
            routeIdentity,
            expectedThumbnailKey: detailPhotoCacheKey
        )
    }

    @MainActor
    private func loadCatalogueDefinition(for request: CanDetailCatalogueRequest) async {
        guard request.isFirstFramePresented,
              renderedFrameRoute == request.routeIdentity,
              let key = request.drinkKey else { return }

        let load = await CatalogueRepository.shared.load(
            scope: .brand(key.brandID),
            preferences: brandPreferencesController.document
        )
        guard !Task.isCancelled,
              renderedFrameRoute == request.routeIdentity,
              routeIdentity == request.routeIdentity else { return }
        let definition = load.packsByBrand[key.brandID]?.drinks.first {
            $0.id == key.catalogueDrinkID
        }
        guard catalogueState.publish(
            definition,
            routeIdentity: request.routeIdentity,
            drinkKey: key
        ) else { return }

        // Catalogue nutrition changes only the selected can's display values. Reusing the already
        // published collection summary avoids a second collection-wide relationship scan.
        detailCache.updateDisplay(
            for: request.routeIdentity,
            can: can,
            verifiedNutrition: exactVerifiedNutrition
        )
    }

    private func toggleFavourite() {
        can.isFavourite.toggle()
        guard saveChanges() else { return }
        recordTrackingActivity(kind: .favouriteChanged)
        // The shared payload guarantees the detail and collection actions show identical copy.
        saveToast = .favouriteConfirmation(isFavourite: can.isFavourite)
        // Favourite is a tie-break input for the collection record badge but is not currently part
        // of Can.recordMutation. This local revision schedules one readiness-safe summary refresh.
        localCacheInvalidationRevision += 1
    }

    private func refreshSelectedDetailDisplay() {
        detailCache.updateDisplay(
            for: routeIdentity,
            can: can,
            verifiedNutrition: exactVerifiedNutrition
        )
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

    private func recordTrackingActivity(kind: TrackingActivityKind) {
        let event = TrackingActivityEvent(
            brandID: can.resolvedBrandID,
            backupID: can.backupID,
            kind: kind,
            drinkNameSnapshot: can.name,
            statusRaw: can.status.rawValue
        )
        Task { try? await TrackingActivityStore.shared.record(event) }
    }

    private func refreshDetailContent(for request: CanDetailRefreshRequest) async {
        guard request.isFirstFramePresented,
              renderedFrameRoute == request.routeIdentity,
              !Task.isCancelled else { return }
        let didPublish = await detailCache.refreshResponsively(
            routeIdentity: request.routeIdentity,
            can: can,
            cans: cans,
            allCans: allCans,
            verifiedNutrition: exactVerifiedNutrition
        )
        guard didPublish,
              !Task.isCancelled,
              routeIdentity == request.routeIdentity else { return }

        // Catalogue can finish while detached summary comparisons are running. Re-reading the
        // route-keyed value here guarantees the final display includes that newest verified data.
        detailCache.updateDisplay(
            for: request.routeIdentity,
            can: can,
            verifiedNutrition: exactVerifiedNutrition
        )
        presentationReadiness.markSecondaryContentReady(for: request.routeIdentity)
    }

    private var scrollDepthReporter: some View {
        GeometryReader { proxy in
            Color.clear.preference(
                key: CanDetailScrollOffsetPreferenceKey.self,
                value: proxy.frame(in: .named(detailScrollCoordinateSpace)).minY
            )
        }
        .onPreferenceChange(CanDetailScrollOffsetPreferenceKey.self) { minY in
            // We translate the scroll distance into a tiny 0...1 value so the header eases away instead of snapping.
            let rawProgress = max(0, min(-minY / 160, 1))
            // Quantising to 24 visual steps avoids rebuilding the full detail hierarchy for every
            // pixel of movement while retaining a smooth-enough compact-header transition.
            let quantisedProgress = (rawProgress * 24).rounded() / 24
            let newProgress = reduceMotion ? 0 : quantisedProgress
            if headerScrollProgress != newProgress {
                headerScrollProgress = newProgress
            }
        }
    }
}

// Previous/next controls are cheap route-local work and stay available on the first frame. The
// collection-wide record and similarity values remain isolated in the deferred keyed cache.
private struct CanDetailNavigationContext {
    let currentIndex: Int?
    let hasContextNavigation: Bool
    let previousCan: Can?
    let nextCan: Can?
}

// This section is deliberately split from CanDetailView. Its smaller concrete view type prevents
// Swift's runtime metadata decoder from exhausting the device stack during an animated push.
private struct CanDetailInfoSection: View {
    let detail: CanDetailDisplayData
    let usesCompactHeader: Bool
    let canTextureValue: Bool?
    let canStoryValue: Bool?
    let highestPrice: Double
    let highestCaffeine: Int
    let highestSugar: Int

    private var hasCompactContent: Bool {
        detail.estimatedPrice != nil
            || detail.caffeineMilligrams != nil
            || detail.taurineMilligrams != nil
            || detail.sugarGrams != nil
            || canTextureValue != nil
            || canStoryValue != nil
    }

    @ViewBuilder
    var body: some View {
        if !usesCompactHeader || hasCompactContent {
            VStack(alignment: .leading, spacing: 12) {
                Label("Info", systemImage: "info.circle.fill")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(SippedThemeColor.accentText)

                CanDetailInfoFlow(
                    detail: detail,
                    usesCompactHeader: usesCompactHeader,
                    canTextureValue: canTextureValue,
                    canStoryValue: canStoryValue,
                    highestPrice: highestPrice,
                    highestCaffeine: highestCaffeine,
                    highestSugar: highestSugar
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .sippedCardStyle(stroke: SippedThemeColor.surfaceStroke)
        }
    }
}

// One width-aware flow lets every Info chip fill the same rows, while this named child keeps the
// concrete hierarchy shallow enough for stable animated Collection-to-Detail navigation.
private struct CanDetailInfoFlow: View {
    let detail: CanDetailDisplayData
    let usesCompactHeader: Bool
    let canTextureValue: Bool?
    let canStoryValue: Bool?
    let highestPrice: Double
    let highestCaffeine: Int
    let highestSugar: Int

    var body: some View {
        FlowLayout(spacing: 8, lineSpacing: 8) {
            if !usesCompactHeader {
                CanDetailMetadataChip(label: "Size", value: detail.displaySizeDescription)
            }
            // Non-Monster records do not inherit the legacy price fallback. An absent personal
            // price remains explicit instead of silently displaying the legacy £1.69 value.
            if let estimatedPrice = detail.estimatedPrice {
                CanDetailMetadataChip(
                    label: "Price",
                    value: String(format: "£%.2f", estimatedPrice),
                    numericValue: estimatedPrice,
                    numericStyle: .currency(code: "GBP"),
                    isRecord: estimatedPrice == highestPrice && highestPrice > 0
                )
            } else {
                CanDetailMetadataChip(label: "Price", value: "Not available")
            }
            if detail.status != .wishlist, let temperature = detail.temperature {
                CanDetailMetadataChip(label: "Temp", value: temperature.rawValue)
            }
            if let canTextureValue {
                // A visible brand feature reports the saved value explicitly; No is information,
                // rather than an absent marker that could be mistaken for missing data.
                CanDetailMetadataChip(
                    label: "Can texture",
                    value: canTextureValue ? "Yes" : "No"
                )
            }
            if let canStoryValue {
                // The brand enables story support; this pill reports the individual can's choice
                // even when No deliberately hides the editor and excludes Missing Data prompts.
                CanDetailMetadataChip(
                    label: "Can story",
                    value: canStoryValue ? "Yes" : "No"
                )
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("can-detail.story-choice")
            }
            // Nutrition values are personal or exact-size verified catalogue facts. Only legacy
            // Monster records retain the historical edition/app fallback before reaching here.
            CanDetailNutritionMetadataChip(
                label: "Caffeine",
                value: detail.caffeineMilligrams,
                unit: "mg",
                highest: highestCaffeine
            )
            CanDetailNutritionMetadataChip(
                label: "Taurine",
                value: detail.taurineMilligrams,
                unit: "mg"
            )
            CanDetailNutritionMetadataChip(
                label: "Sugar",
                value: detail.sugarGrams,
                unit: "g",
                highest: highestSugar
            )
        }
    }
}

private struct CanDetailNutritionMetadataChip: View {
    let label: String
    let value: Int?
    let unit: String
    var highest = 0

    @ViewBuilder
    var body: some View {
        if let value {
            CanDetailMetadataChip(
                label: label,
                value: "\(value)\(unit)",
                numericValue: Double(value),
                numericStyle: .integer,
                unit: unit,
                isRecord: value == highest && highest > 0
            )
        } else {
            CanDetailMetadataChip(label: label, value: "Not available")
        }
    }
}

// One chip type centralises the exact visuals and accessibility contract used across Detail.
private struct CanDetailMetadataChip: View {
    let label: String
    let value: String
    var numericValue: Double?
    var numericStyle: RecordNumberStyle
    var unit: String?
    var isRecord: Bool

    init(
        label: String,
        value: String,
        numericValue: Double? = nil,
        numericStyle: RecordNumberStyle = .integer,
        unit: String? = nil,
        isRecord: Bool = false
    ) {
        self.label = label
        self.value = value
        self.numericValue = numericValue
        self.numericStyle = numericStyle
        self.unit = unit
        self.isRecord = isRecord
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(SippedThemeColor.secondaryText)
            if let numericValue {
                RollingRecordNumber(value: numericValue, style: numericStyle, isActive: isRecord)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(SippedThemeColor.primaryText)
                if let unit {
                    // The unit sits beside the animated value so the chip remains legible while
                    // the neighbouring record number rolls to its final value.
                    Text(unit)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }
            } else {
                Text(value)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(SippedThemeColor.primaryText)
            }

            if isRecord {
                // A width-only slot keeps the sparkle inline without increasing the chip's height.
                Color.clear
                    .frame(width: 24, height: 1)
                    .overlay {
                        RecordBadgePill(text: "New record", playsHaptic: false)
                            .accessibilityHidden(true)
                    }
            }
        }
        .lineLimit(2)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            SippedThemeColor.elevatedCard,
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(SippedThemeColor.surfaceStroke, lineWidth: 1)
        )
        .shadow(
            color: SippedThemeColor.accent.opacity(isRecord ? 0.16 : 0),
            radius: isRecord ? 9 : 0,
            y: 3
        )
        // VoiceOver reads the chip as one value and explains the decorative record state without
        // focusing the sparkle separately.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(isRecord ? "\(value), highest value in collection" : value))
    }
}

// The model is accessed only inside MainActor.run during export. Marking this small wrapper as
// unchecked allows Transferable's sendable export closure without moving SwiftData access off actor.
private struct CanDetailShareItem: Transferable, @unchecked Sendable {
    let can: Can
    let wishlistFeaturesEnabled: Bool

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in
            try await MainActor.run {
                let renderer = ImageRenderer(
                    content: DrinkShareCardView(
                        can: item.can,
                        style: SippedShareCardStyle.current,
                        wishlistFeaturesEnabled: item.wishlistFeaturesEnabled
                    )
                        .frame(width: 460, height: 700)
                        .background(Color.clear)
                )
                renderer.scale = 3
                renderer.isOpaque = false

                #if canImport(UIKit)
                guard let data = renderer.uiImage?.pngData() else { throw CanDetailShareError.renderFailed }
                return data
                #elseif canImport(AppKit)
                guard let image = renderer.nsImage,
                      let tiffData = image.tiffRepresentation,
                      let bitmap = NSBitmapImageRep(data: tiffData),
                      let data = bitmap.representation(using: .png, properties: [:]) else {
                    throw CanDetailShareError.renderFailed
                }
                return data
                #else
                throw CanDetailShareError.renderFailed
                #endif
            }
        }
    }
}

private enum CanDetailShareError: Error {
    case renderFailed
}

private struct SillyMetric: Identifiable {
    let label: String
    let systemImage: String
    let value: Double?
    let tint: SippedThemeColor.Role

    // Labels are unique within the fixed metric set and stay stable across body evaluations,
    // preventing SwiftUI from treating every chip as a newly inserted view on each rating update.
    var id: String { label }
}

private struct CanDetailScrollOffsetPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct PoppingStarRatingDisplay: View {
    let rating: Double
    let isActive: Bool
    var maxRating: Int = 5
    var size: CGFloat = 12
    var spacing: CGFloat = 2
    var onAnimationComplete: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(1...maxRating, id: \.self) { star in
                starImage(for: star)
                    .font(.system(size: size))
                    .foregroundStyle(rating >= Double(star) - 0.5 ? SippedThemeColor.rating : SippedThemeColor.secondaryText.opacity(0.45))
                    .scaleEffect(isActive ? 1 : 0.55)
                    .opacity(isActive ? 1 : 0)
                    .transaction(value: isActive) { transaction in
                        // The transaction owns both the star's staggered spring and its completion.
                        // `.removed` fires after the final spring tail, not at an estimated delay.
                        transaction.animation = starAnimation(for: star)
                        if isActive, star == maxRating, let onAnimationComplete {
                            transaction.addAnimationCompletion(criteria: .removed) {
                                onAnimationComplete()
                            }
                        }
                    }
            }
        }
        .sippedThemeResponsive()
        // Treat the glyph row as one semantic rating so VoiceOver does not announce five unrelated
        // SF Symbols. Hiding the zero-scale entrance state also makes visible readiness explicit.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Main Rating")
        .accessibilityValue("\(rating.formatted()) out of \(maxRating) stars")
        .accessibilityIdentifier("can-detail.main-rating")
        .accessibilityHidden(!isActive)
    }

    private func starAnimation(for star: Int) -> Animation {
        .spring(response: 0.26, dampingFraction: 0.62)
            .delay(Double(star - 1) * 0.055)
    }

    private func starImage(for star: Int) -> Image {
        if rating >= Double(star) {
            return Image(systemName: "star.fill")
        } else if rating >= Double(star) - 0.5 {
            return Image(systemName: "star.leadinghalf.filled")
        } else {
            return Image(systemName: "star")
        }
    }
}

private extension View {
    @ViewBuilder
    func canPhotoViewerPresentation(
        item: Binding<CanPhotoViewerPresentation?>,
        namespace: Namespace.ID,
        onDismissRequested: (() -> Void)? = nil,
        onDismiss: (() -> Void)? = nil,
        onImagePhaseChange: ((DrinkDetailPhotoPhase) -> Void)? = nil
    ) -> some View {
        #if os(iOS)
        // The iOS cover removes the floating tab bar and unrelated detail controls from the
        // presented hierarchy while leaving their exact navigation and scroll state mounted below.
        self.fullScreenCover(item: item, onDismiss: onDismiss) { presentation in
            CanPhotoViewer(
                presentation: presentation,
                transitionNamespace: namespace,
                onDismissRequested: onDismissRequested,
                onImagePhaseChange: onImagePhaseChange
            )
        }
        #else
        // macOS does not expose SwiftUI's fullScreenCover for this app target. A large modal keeps
        // the viewer focused and blocks the underlying detail controls until Close or Escape.
        self.sheet(item: item, onDismiss: onDismiss) { presentation in
            CanPhotoViewer(
                presentation: presentation,
                transitionNamespace: namespace,
                onDismissRequested: onDismissRequested,
                onImagePhaseChange: onImagePhaseChange
            )
            .frame(minWidth: 720, minHeight: 600)
        }
        #endif
    }

    @ViewBuilder
    func heroNavigationTransition(sourceID: PersistentIdentifier, namespace: Namespace.ID?) -> some View {
        #if os(iOS)
        if let namespace {
            self.navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        } else {
            self
        }
        #else
        self
        #endif
    }
}

private struct SimilarDrinkCard: View {
    let can: Can
    @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled

    private let cardWidth: CGFloat = 112
    private let photoSize: CGFloat = 112

    private var thumbnailKey: String? {
        ThumbnailCache.key(
            for: can.persistentModelID,
            photoRevision: can.photoRevision,
            photoData: can.photoData,
            variant: "similar"
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // The image keeps the card visually anchored while the top-right badge shows the drink state.
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(SippedThemeColor.elevatedCard)

                CachedDrinkThumbnail(photoData: can.photoData, cacheKey: thumbnailKey) {
                    AnyView(
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(SippedThemeColor.accentText)
                    )
                }
            }
            .frame(width: photoSize, height: photoSize)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(alignment: .topTrailing) {
                if WishlistFeatureVisibility.presents(
                    status: can.status,
                    isEnabled: wishlistFeaturesEnabled
                ) {
                    statusBadge
                        .padding(7)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(SippedThemeColor.surfaceStroke, lineWidth: 1)
            )

            Text(can.name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(SippedThemeColor.primaryText)
                .lineLimit(2)
                .frame(width: cardWidth, height: 34, alignment: .topLeading)

            VStack(alignment: .leading, spacing: 4) {
                tagRow(tags: can.editionTags)
                if !can.specialTags.isEmpty {
                    tagRow(tags: can.specialTags)
                }
                tagRow(tags: can.flavourTags)
            }
            .frame(width: cardWidth, alignment: .leading)
        }
        // The card reports its complete intrinsic height so the ScrollView reserves room for every
        // populated tag row instead of clipping content that extends beyond a fixed frame.
        .frame(width: cardWidth, alignment: .topLeading)
    }

    private var statusBadge: some View {
        // The badge reuses the app's status symbols so drank, bought, and wishlist cards stay consistent everywhere.
        Image(systemName: can.status.systemImage)
            .font(.caption2.weight(.bold))
            .foregroundStyle(SippedThemeColor.onAccent)
            .padding(6)
            .background(can.status.tint, in: Circle())
            .shadow(color: SippedThemeColor.shadow.opacity(0.4), radius: 3, y: 1)
    }

    @ViewBuilder
    private func tagRow(tags: [Tag]) -> some View {
        if let firstTag = tags.first {
            Group {
                if tags.count == 1 {
                    // A single long name falls back to +1 rather than compressing into a partial label.
                    ViewThatFits(in: .horizontal) {
                        tagSummary(visibleTags: [firstTag], overflowCount: 0)
                        overflowChip(count: 1, kind: firstTag.kind)
                    }
                } else {
                    // Candidates are ordered from most informative to most compact. Fixed-width
                    // pills make ViewThatFits reject a row instead of shortening a tag to "H…".
                    ViewThatFits(in: .horizontal) {
                        tagSummary(
                            visibleTags: Array(tags.prefix(2)),
                            overflowCount: max(tags.count - 2, 0)
                        )
                        tagSummary(
                            visibleTags: [firstTag],
                            overflowCount: tags.count - 1
                        )
                        overflowChip(count: tags.count, kind: firstTag.kind)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Identifying the semantic row lets UI coverage prove the bottom flavour pills stay
            // inside the horizontal viewport without changing the labels VoiceOver reads.
            .accessibilityIdentifier(
                "drink-detail.similar.\(can.backupID.uuidString).tag-row.\(tags[0].kind.rawValue)"
            )
        }
    }

    private func tagSummary(visibleTags: [Tag], overflowCount: Int) -> some View {
        HStack(spacing: 4) {
            ForEach(visibleTags) { tag in
                tagChip(tag)
            }

            if overflowCount > 0, let kind = visibleTags.first?.kind {
                overflowChip(count: overflowCount, kind: kind)
            }
        }
        // The candidate reports the sum of whole pill widths so ViewThatFits can make an exact
        // all-or-nothing choice instead of accepting a compressed tag.
        .fixedSize(horizontal: true, vertical: false)
    }

    private func overflowChip(count: Int, kind: TagKind) -> some View {
        let tint = SippedThemeColor(kind.tint)

        return Text("+\(count)")
            .font(.caption2.weight(.bold))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(tint.opacity(0.14), in: Capsule())
    }

    private func tagChip(_ tag: Tag) -> some View {
        // Each chip keeps the tag name readable while using the tag kind tint as a subtle category cue.
        Text(tag.name)
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(SippedThemeColor.text(for: tag.kind.tint))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(SippedThemeColor(tag.kind.tint).opacity(0.16), in: Capsule())
            .overlay(Capsule().stroke(SippedThemeColor(tag.kind.tint).opacity(0.45), lineWidth: 1))
    }
}

private struct DrinkShareCardView: View {
    let can: Can
    let style: SippedShareCardStyle
    let wishlistFeaturesEnabled: Bool

    private var visibleTags: [Tag] {
        Array((can.editionTags + can.specialTags + can.flavourTags).prefix(6))
    }

    private var notesSnippet: String? {
        let trimmed = can.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.count <= 120 { return trimmed }
        return String(trimmed.prefix(120)) + "..."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            photo

            VStack(alignment: .leading, spacing: 10) {
                Text(can.name)
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(style.primaryText)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)

                HStack(spacing: 8) {
                    if WishlistFeatureVisibility.presents(
                        status: can.status,
                        isEnabled: wishlistFeaturesEnabled
                    ) {
                        statusBadge
                    }
                    if can.status == .drank, can.rating > 0 {
                        StarRatingDisplay(rating: can.rating, size: 18, spacing: 3)
                    }
                }
            }

            tagSummary

            if let notesSnippet {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Notes")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(style.theme.accent)
                    Text(notesSnippet)
                        .font(.callout)
                        .foregroundStyle(style.primaryText.opacity(0.88))
                        .lineLimit(4)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(style.overlaySurface, in: RoundedRectangle(cornerRadius: 14))
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(style.surfaceStroke, lineWidth: 1)
                )
            }

            Spacer(minLength: 0)

            HStack {
                Label("Sipped", systemImage: "bolt.fill")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(style.theme.accent)
                Spacer()
                if let dateDrank = can.dateDrank {
                    Text(dateDrank.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(style.mutedText)
                }
            }
        }
        .padding(24)
        .background(SippedShareCardBackground(style: style))
    }

    private var photo: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22)
                .fill(style.overlaySurface)

            if let data = can.photoData, let image = Image(canPhotoData: data) {
                image
                    .resizable()
                    .scaledToFit()
                    .themedImageTint()
                    .padding(14)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 72, weight: .bold))
                        .foregroundStyle(style.theme.accent)
                    Text("No photo")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(style.mutedText)
                }
            }
        }
        .frame(height: 250)
        .frame(maxWidth: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: 22)
                .stroke(style.strongSurfaceStroke, lineWidth: 1)
        )
    }

    private var statusBadge: some View {
        let tint = statusTint(can.status)

        // The local tint keeps this share badge theme-aware while the explicit return satisfies opaque View inference.
        return HStack(spacing: 6) {
            Image(systemName: can.status.systemImage)
            Text(can.status.rawValue)
        }
        .font(.subheadline.weight(.bold))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(tint.opacity(0.2), in: Capsule())
        .foregroundStyle(tint)
        .overlay(Capsule().stroke(tint.opacity(0.45), lineWidth: 1))
    }

    @ViewBuilder
    private var tagSummary: some View {
        if !visibleTags.isEmpty {
            FlowLayout(spacing: 7, lineSpacing: 7) {
                ForEach(visibleTags) { tag in
                    let tint = tagTint(tag.kind)

                    Text(tag.name)
                        .font(.caption.weight(.bold))
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .foregroundStyle(tint)
                        .background(tint.opacity(0.18), in: Capsule())
                        .overlay(Capsule().stroke(tint.opacity(0.42), lineWidth: 1))
                }
            }
        }
    }

    private func statusTint(_ status: CanStatus) -> Color {
        // Status badges use the share-card palette instead of the live app palette so exported cards are self-contained.
        switch status {
        case .drank:
            return style.palette.success
        case .bought:
            return style.palette.warning
        case .wishlist:
            return style.palette.rating
        }
    }

    private func tagTint(_ kind: TagKind) -> Color {
        // Tag kind colours mirror the app's semantic mapping while resolving through the selected share-card theme.
        switch kind {
        case .flavour:
            return style.palette.flavourTag
        case .edition:
            return style.palette.editionTag
        case .special:
            return style.palette.warning
        }
    }
}
