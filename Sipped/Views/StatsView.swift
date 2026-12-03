import SwiftUI
import SwiftData
import Charts
#if canImport(AppKit)
import AppKit
#endif

struct StatsView: View, Equatable {
    // Extensions that own the value-only statistics pipeline need these shared query inputs. They
    // remain internal to the app target and are not passed further down the view hierarchy.
    @EnvironmentObject var brandPreferencesController: BrandPreferencesController
    @Environment(\.modelContext) var modelContext
    @Environment(\.dynamicTypeSize) var dynamicTypeSize
    @Environment(\.calendar) var environmentCalendar
    @Environment(\.timeZone) var environmentTimeZone
    @Environment(\.wishlistFeaturesEnabled) var wishlistFeaturesEnabled
    @Query var allCans: [Can]
    @Query(sort: \Tag.name) var allTags: [Tag]

    @State var selectedStatus: CanStatus?
    @State var selectedEditionName: String = Self.allTagSelection
    @State var selectedSpecialName: String = Self.allTagSelection
    @State var selectedFlavourName: String = Self.allTagSelection
    @State var selectedGrowthDate: Date?
    @State var selectedFlavourCategory: String?
    @State var selectedRatingFlavourCategory: String?
    @State var selectedStatusAngle: Int?
    @State var comparisonCanAID: PersistentIdentifier?
    @State var comparisonCanBID: PersistentIdentifier?
    @State var comparisonPickerSide: StatsComparisonPickerSide?
    @State var calendarSelectedDay: Date? = nil
    @State var calendarYear: Int = Calendar.current.component(.year, from: .now)
    @State var trackingSelectionHint: TrackingRouteSelectionHint?
    @State var selectedRatingValue: Double?
    @State var selectedSillyRatingLabel: String?
    @State var selectedSillyHighlightID: String?
    @State var selectedSillyHighlightCategory: SillyHighlightCategory?
    @State var selectedSillyDrinkKey: PersistentIdentifier?
    @State var selectedSillyScatterKey: PersistentIdentifier?
    @State var didAnimateSillyAwards = false
    @State var selectedFlavourTagCloudMode: FlavourTagCloudMode = .collection
    @State var selectedContextMode: ContextInsightsMode = .moods
    @State var showsAllContextRows = false
    @State var selectedContextDrinks: ContextDrinkSelection?
    @State var showingFlavourTagCloudMenu = false
    @State var flavourCloudStyleSaveError: String?
    // RootView owns this store so cached value results and the lazily mounted Stats presentation
    // both survive a tab switch without moving analytical ownership into the navigation shell.
    @ObservedObject var derivedStats: StatsDerivedResults
    // Stats writes readiness boundaries but deliberately does not observe them. Root's small
    // transition overlay is the sole subscriber, preventing telemetry from redrawing every card.
    let presentationReadiness: StatsPresentationReadiness
    @State var activeStatsRequest: StatsAnalysisRequest?
    // Keep the last complete frame owned by this mounted Stats presentation. Ordinary tab changes
    // retain the shared publication; explicit teardown or an in-place replacement can still clear
    // it, so this value prevents a valid card frame from being replaced by the cold-loading card.
    // It also keeps a background refresh from blanking cards while the next request is calculated.
    @State var presentedStatsSnapshot: StatsSnapshot?
    @State var brandStatisticsRangeMode: BrandStatisticsRangeMode = .allTime
    @State var brandStatisticsCustomStart = Calendar.current.date(byAdding: .month, value: -1, to: .now) ?? .now
    @State var brandStatisticsCustomEnd = Date.now
    @State var brandStatisticsResult: BrandStatisticsResult?
    @State var isLoadingBrandStatistics = false
    @AppStorage(FlavourTagCloudPreference.storageKey) var showFlavourTagCloud: Bool = true
    @AppStorage(FlavourTagCloudDisplayStyle.storageKey) var flavourTagCloudDisplayStyleRaw: String = FlavourTagCloudDisplayStyle.wordCloud.rawValue
    // Defaults influence spend and size-derived Brand Statistics without mutating a Can. Reading the
    // three stored values here makes those otherwise external inputs explicit cache dimensions.
    @AppStorage(BrandDefaultsStore.storageKey) var brandDefaultsData: Data = Data()
    @AppStorage(Can.defaultEstimatedPriceKey) var legacyDefaultEstimatedPrice: Double = 2
    @AppStorage(Can.defaultSizeKey) var legacyDefaultSizeRaw: String = CanSize.ml500.rawValue
    // Share-card settings are explicit request inputs, so changing theme or appearance creates a
    // new cache key instead of reusing bytes rendered with an earlier saved style.
    @AppStorage(SippedShareCardStyle.themeStorageKey) var shareCardThemeRawValue: String = ""
    @AppStorage(SippedAppTheme.storageKey) var globalThemeRawValue: String = SippedAppTheme.classic.rawValue
    @AppStorage(SippedShareCardAppearanceMode.storageKey) var shareCardAppearanceRawValue: String = SippedShareCardAppearanceMode.dark.rawValue
    @AppStorage(StatsSectionLayoutDocument.storageKey) private var statsSectionLayoutData = Data()
    let achievementRoutePresentationID: UUID

    static let allTagSelection = "All"

    @Binding var navigationPath: [AppRoute]
    let brandScope: BrandScope
    let selectScope: (BrandScope) -> Void
    let manageBrands: () -> Void
    let showsNavigationChrome: Bool

    init(
        navigationPath: Binding<[AppRoute]>,
        derivedStats: StatsDerivedResults,
        presentationReadiness: StatsPresentationReadiness,
        brandScope: BrandScope = .allEnabled,
        selectScope: @escaping (BrandScope) -> Void = { _ in },
        manageBrands: @escaping () -> Void = {},
        showsNavigationChrome: Bool = true,
        achievementRoutePresentationID: UUID = UUID()
    ) {
        self._navigationPath = navigationPath
        self.brandScope = brandScope
        self.selectScope = selectScope
        self.manageBrands = manageBrands
        self.showsNavigationChrome = showsNavigationChrome
        self.achievementRoutePresentationID = achievementRoutePresentationID
        self.derivedStats = derivedStats
        self.presentationReadiness = presentationReadiness
    }

    static func == (lhs: StatsView, rhs: StatsView) -> Bool {
        // Bindings and callbacks retain the same Root-owned identities. Comparing only semantic
        // inputs blocks tab-selection redraws while scope/focus changes still reach this subtree;
        // Query, State, Environment, Binding, and ObservedObject updates invalidate it directly.
        lhs.derivedStats === rhs.derivedStats
            && lhs.presentationReadiness === rhs.presentationReadiness
            && lhs.brandScope == rhs.brandScope
            && lhs.showsNavigationChrome == rhs.showsNavigationChrome
            && lhs.achievementRoutePresentationID == rhs.achievementRoutePresentationID
    }

    // Stats cards continue to consume one shared array, but the array is now derived from the
    // explicit navigation scope. Hidden enabled brands remain eligible for All Enabled Brands.
    var cans: [Can] {
        scopedCans(in: allCans)
    }

    private func scopedCans(in source: [Can]) -> [Can] {
        source.filter { can in
            brandScope.includes(
                brandID: can.resolvedBrandID,
                preferences: brandPreferencesController.document
            ) && WishlistFeatureVisibility.presents(
                status: can.status,
                isEnabled: wishlistFeaturesEnabled
            )
        }
    }

    var tags: [Tag] {
        scopedTags(in: allTags)
    }

    private func scopedTags(in source: [Tag]) -> [Tag] {
        source.filter { tag in
            // Special tags are deliberately global. Edition and flavour vocabularies belong to
            // their proven brand and therefore follow the active brand scope.
            if tag.kind == .special { return true }
            guard let brandID = tag.resolvedBrandID else { return false }
            return brandScope.includes(
                brandID: brandID,
                preferences: brandPreferencesController.document
            )
        }
    }

    private var canNavigationPath: Binding<[Can]> {
        CanNavigationPathBindingAdapter.binding(
            appRoutes: $navigationPath,
            resolveCan: { brandID, backupID in
                // Resolving through the complete Stats query keeps typed routes model-object free.
                uniqueTrackingRecord(
                    brandID: brandID,
                    backupID: backupID,
                    selectionHint: trackingSelectionHint,
                    in: allCans
                )
            },
            didSetCanPath: { newPath in
                // Keep store-local duplicate identity aligned when the detail arrows replace the
                // typed route; saved navigation remains brand + UUID only.
                trackingSelectionHint = newPath.last.map(TrackingRouteSelectionHint.init(can:))
            }
        )
    }

    func openTrackedDrink(_ can: Can) {
        // Stats popovers contain live SwiftData records, so capture the exact tapped row before the
        // value-only AppRoute is appended and potentially encounters a duplicate durable UUID.
        trackingSelectionHint = TrackingRouteSelectionHint(can: can)
        let route = AppRoute.drink(brandID: can.resolvedBrandID, backupID: can.backupID)
        guard calendarSelectedDay != nil else {
            navigationPath.append(route)
            return
        }

        // Dismiss the calendar popover before mutating its presenting NavigationStack. Performing
        // both presentation changes in one transaction can drop the push when the route also starts
        // a theme blend. The exact store-local hint is already retained above, and one actor turn
        // gives SwiftUI a deterministic handoff without adding a visible or timed delay.
        calendarSelectedDay = nil
        Task { @MainActor in
            await Task.yield()
            navigationPath.append(route)
        }
    }

    var body: some View {
        // Materialise each live query once, then share the scoped arrays between request creation,
        // visible-state selection and cache activation. The previous warm path filtered the same
        // 1,000 records three times during one transition despite producing one immutable request.
        let liveCans = allCans
        let liveTags = allTags
        let scopedCans = scopedCans(in: liveCans)
        let scopedTags = scopedTags(in: liveTags)
        let analysisIdentity = statsAnalysisTaskIdentity(cans: scopedCans, tags: scopedTags)
        let brandStatisticsIdentity = readyBrandStatisticsRequestIdentity
        let presentsScopedCans = !scopedCans.isEmpty
        return Group {
            if showsNavigationChrome {
                navigableStatsScreen(presentsScopedCans: presentsScopedCans)
            } else {
                statsScreenContent(presentsScopedCans: presentsScopedCans)
            }
        }
        .sippedThemeTint()
        .sippedThemeResponsive()
        .sheet(item: $comparisonPickerSide) { side in
            StatsComparisonPickerSheet(
                title: side.title,
                options: comparisonPickerOptions,
                selectedID: comparisonSelection(for: side)
            ) { selectedID in
                // The sheet returns only stable store identity. The existing comparison cards and
                // navigation path continue to resolve the live Can when the user makes a choice.
                setComparisonSelection(selectedID, for: side)
                comparisonPickerSide = nil
            }
        }
        .task(id: analysisIdentity) {
            await updateDerivedStats(
                request: analysisIdentity.request,
                scopedCans: scopedCans,
                scopedTags: scopedTags,
                allCans: liveCans,
                allTags: liveTags
            )
        }
        .onChange(of: selectedSillyHighlightCategory) { _, _ in
            // Changing the award category should never leave a hidden award selected behind.
            selectedSillyHighlightID = nil
        }
        .onChange(of: brandScope) { _, _ in
            // Scope-specific selections cannot leak into another brand's filter vocabulary.
            resetScopedSelections()
        }
        .onChange(of: wishlistFeaturesEnabled) { _, isEnabled in
            // A disabled feature cannot leave either the segmented filter or chart selection on
            // the hidden bucket; all other Stats selections remain untouched.
            selectedStatus = WishlistFeatureVisibility.sanitisedSelection(
                selectedStatus,
                isEnabled: isEnabled
            )
            selectedStatusAngle = nil
        }
        .onChange(of: brandStatisticsPreferencesRevision) { _, _ in
            // Combined filter labels contain configured brand names. Clear only those name-backed
            // selections after a create, rename, enablement, or reorder so an old label cannot hide
            // every refreshed row while status and global-special filters remain valid.
            selectedEditionName = Self.allTagSelection
            selectedFlavourName = Self.allTagSelection
        }
        .task(id: brandStatisticsIdentity) {
            // An optional nil ID still starts a SwiftUI task. Bind the operation to the captured
            // value so a cancelled nil task cannot adopt a later snapshot and duplicate the work.
            guard !Task.isCancelled,
                  let request = BrandStatisticsTaskGate.acceptedRequest(
                    captured: brandStatisticsIdentity,
                    current: readyBrandStatisticsRequestIdentity
                  ) else { return }
            await updateBrandStatistics(request: request)
        }
    }

    private func resetScopedSelections() {
        selectedStatus = nil
        selectedEditionName = Self.allTagSelection
        selectedSpecialName = Self.allTagSelection
        selectedFlavourName = Self.allTagSelection
        comparisonCanAID = nil
        comparisonCanBID = nil
        // Every Silly Stats selection is scoped to the records that produced it. Clearing them
        // prevents a same-named drink or rating bucket in another brand from inheriting stale state.
        selectedSillyRatingLabel = nil
        selectedSillyHighlightID = nil
        selectedSillyHighlightCategory = nil
        selectedSillyDrinkKey = nil
        selectedSillyScatterKey = nil
    }

    private func navigableStatsScreen(presentsScopedCans: Bool) -> some View {
        NavigationStack(path: $navigationPath) {
            statsScreenContent(presentsScopedCans: presentsScopedCans)
            .navigationTitle("Stats")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .principal) {
                    BrandScopeSwitcher(
                        scope: brandScope,
                        includesAllEnabled: true,
                        // Stats is the one ordinary surface where preserved disabled-brand
                        // history is useful. It remains opt-in and never changes brand settings.
                        includesAllIncludingDisabled: true,
                        centersAggregateScopes: true,
                        select: selectScope,
                        manageBrands: manageBrands
                    )
                }

                // Keep this shortcut on the same side for every scope, including brands that
                // expose the flavour cloud. The cloud joins Achievements on the right instead.
                ToolbarItem(placement: sippedStatsLeadingToolbarPlacement) {
                    NavigationLink(value: AppRoute.sillyStats(brandScope)) {
                        Image(systemName: "party.popper.fill")
                            // Use the shared theme accent so the stats action stays consistent with the rest of the nav chrome.
                            .foregroundStyle(SippedThemeColor.accentText)
                    }
                    .simultaneousGesture(TapGesture().onEnded {
                        // Preserve NavigationLink routing while beginning the interval before the
                        // destination hierarchy can synchronously request its share artwork.
                        ShareImagePerformanceTrace.beginDestination(.sillyStats)
                    })
                    .accessibilityLabel("Silly Stats")
                    .accessibilityHint("Opens playful ratings, awards, and comparison charts.")
                }
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink(value: AppRoute.achievements(brandScope)) {
                        Image(systemName: "rosette")
                            // This icon is a top-level action, so it should inherit the app accent rather than the default system colour.
                            .foregroundStyle(SippedThemeColor.accentText)
                    }
                    .accessibilityLabel("Achievements")
                    .accessibilityIdentifier("stats.achievements")
                }
                ToolbarItem(placement: .primaryAction) {
                    if showFlavourTagCloud, brandScope.brandID != nil {
                        // The legacy cloud groups raw tag names. Brand comparison charts use
                        // qualified labels, while the interactive cloud stays within one brand.
                        Button {
                            SippedHaptics.selection()
                            showingFlavourTagCloudMenu = true
                        } label: {
                            Image(systemName: "tag.fill")
                                // Keep the flavour cloud button within the active theme instead of the stock toolbar tint.
                                .foregroundStyle(SippedThemeColor.accentText)
                        }
                        .accessibilityLabel("Flavour tag cloud")
                    }
                }
            }
            .sippedNavBarStyle()
            #if os(iOS)
            // iPhone sheets keep system-owned rounded side edges; full-screen presentation lets
            // the flavour cloud's animated theme background reach the actual screen edges.
            .fullScreenCover(isPresented: $showingFlavourTagCloudMenu) {
                flavourTagCloudMenu.portablePreferenceSaveAlert($flavourCloudStyleSaveError)
            }
            #else
            .popover(isPresented: $showingFlavourTagCloudMenu) {
                flavourTagCloudMenu.portablePreferenceSaveAlert($flavourCloudStyleSaveError)
            }
            #endif
            .navigationDestination(for: AppRoute.self) { route in
                AnyView(Group {
                  switch route {
                case .drink(let brandID, let backupID):
                    if let can = uniqueTrackingRecord(
                        brandID: brandID,
                        backupID: backupID,
                        selectionHint: trackingSelectionHint,
                        in: allCans
                    ) {
                        CanDetailView(
                            can: can,
                            cans: filteredCans.filter { $0.resolvedBrandID == brandID },
                            allCans: allCans.filter { $0.resolvedBrandID == brandID },
                            navigationPath: canNavigationPath
                        )
                    } else {
                        UnsupportedAppRouteView(fallbackMessage: "This drink is no longer available.")
                    }
                case .sillyStats:
                    TracedShareDestination(kind: .sillyStats) {
                        sillyStatsPage
                    }
                case .achievements(let scope):
                    AchievementsView(scope: scope)
                case .achievement(let instanceID):
                    let focusedScope: BrandScope = switch instanceID.scope {
                    case .global: .allEnabled
                    case .brand(let brandID): .brand(brandID)
                    }
                    AchievementsView(
                        scope: focusedScope,
                        focusedAchievementID: instanceID,
                        focusPresentationID: achievementRoutePresentationID
                    )
                default:
                    UnsupportedAppRouteView(fallbackMessage: "This destination is unavailable in Stats.")
                  }
                })
            }
        }
    }

    private func statsScreenContent(presentsScopedCans: Bool) -> some View {
        ZStack {
            SippedThemeBackground()

            if !presentsScopedCans {
                ScrollView {
                    VStack(spacing: SippedPrimaryContentLayout.sectionSpacing) {
                        emptyState
                        if showsBrandStatisticsOverview {
                            // Combined scopes still list enabled brands with zero records so a
                            // numeric zero remains distinct from an unavailable brand.
                            brandStatisticsOverviewCard
                            brandStatisticsComparisonCard
                        }
                    }
                    .sippedPrimaryContentLayout(topPadding: 16, bottomPadding: 16)
                }
                .sippedScrollableBottomInset(SippedScrollableChrome.floatingTabBarClearance)
            } else if currentStatsSnapshot == nil {
                statsLoadingState
            } else {
                ScrollView {
                    statsCardStack
                        .sippedPrimaryContentLayout(topPadding: 16, bottomPadding: 16)
                }
                .sippedScrollableBottomInset(SippedScrollableChrome.floatingTabBarClearance)
            }
        }
    }

    private var statsLoadingState: some View {
        VStack(spacing: 14) {
            ProgressView()
                .controlSize(.large)
                .tint(SippedThemeColor.accent)
            Text("Preparing your stats…")
                .font(.headline)
                .foregroundStyle(SippedThemeColor.primaryText)
            Text("Your collection is ready; charts and insights are being calculated.")
                .font(.subheadline)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .sippedPrimaryCardStyle()
        .padding(.horizontal, SippedPrimaryContentLayout.horizontalPadding)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("stats.analytics-loading")
    }

    private var statsCardStack: some View {
        StatsStableLazyCardStack(
            sections: statsCardSections,
            card: statsCard(for:)
        )
    }

    private var statsCardSections: [StatsCardSection] {
        // Keep every card as a stable lazy row; headings group the page without eagerly mounting
        // charts in nested stacks or changing the analytical request/cache lifetime.
        // Keep the scope controls first so people can choose what every following card describes.
        var sections: [StatsCardSection] = [.filters]
        if showsLifetimeStatisticsCards { sections.append(.summary) }
        else if showsBrandStatisticsOverview { sections.append(.brandOverview) }
        if filteredCans.isEmpty && hasStatsFilters { sections.append(.filteredEmpty) }
        if showsBrandStatisticsOverview {
            if showsLifetimeStatisticsCards { sections.append(.brandOverview) }
            sections.append(.brandComparison)
        }
        if showsLifetimeStatisticsCards {
            // The saved group order controls only optional insight groups. Overview and recovery
            // controls stay fixed so every customized page remains understandable and reversible.
            for group in StatsSectionLayoutDocument.decode(statsSectionLayoutData).enabledSections {
                appendStatsSections(for: group, to: &sections)
            }
        } else if showsBrandStatisticsOverview {
            sections.append(.boundedRangeExplanation)
        }
        return sections
    }

    private func appendStatsSections(
        for group: StatsSectionGroup,
        to sections: inout [StatsCardSection]
    ) {
        switch group {
        case .taste:
            sections.append(.ratingsHeading)
            if topEditionRating != nil || topFlavourRating != nil {
                sections.append(.ratingHighlights)
            }
            sections.append(contentsOf: [.tasteDNA, .ratingCalibration, .tasteEvolution])
        case .activity:
            sections.append(.activityHeading)
            if selectedStatus == nil || selectedStatus == .drank {
                sections.append(.drinkingCalendar)
            }
            sections.append(contentsOf: [.contextInsights, .timelineChart])
        case .collection:
            sections.append(contentsOf: [.collectionHeading, .collectionBreakdown])
            if selectedStatus == nil { sections.append(.statusChart) }
            if brandScope == .brand(.monsterEnergy) { sections.append(.editionCompletion) }
            sections.append(.flavourChart)
        case .comparisons:
            guard selectedStatus == nil || selectedStatus == .drank else { return }
            sections.append(
                contentsOf: [.comparisonHeading, .flavourRatingChart, .ratingHistogram, .headToHead]
            )
        }
    }

    private func statsCard(for section: StatsCardSection) -> AnyView {
        // A dynamic list needs one stable row type. Without this boundary, the switch produces a
        // deeply nested conditional type containing every chart and calendar implementation; the
        // AttributeGraph trace showed that metadata and layout graph being revisited on each reveal.
        switch section {
        case .filters: AnyView(statsFilters)
        case .brandOverview: AnyView(brandStatisticsOverviewCard)
        case .brandComparison: AnyView(brandStatisticsComparisonCard)
        case .filteredEmpty: AnyView(filteredStatsEmptyState)
        case .ratingHighlights: AnyView(ratingHighlights)
        case .ratingsHeading: AnyView(StatsSectionHeading(title: "Your taste", subtitle: "Rating highlights and deeper insights").accessibilityIdentifier("stats.section.taste"))
        case .activityHeading: AnyView(StatsSectionHeading(title: "Activity", subtitle: "Logged dates, context and collection growth").accessibilityIdentifier("stats.section.activity"))
        case .collectionHeading: AnyView(StatsSectionHeading(title: "Collection", subtitle: "Totals, status and tags · All time").accessibilityIdentifier("stats.section.collection"))
        case .comparisonHeading: AnyView(StatsSectionHeading(title: "Ratings & comparisons", subtitle: "Explore flavours and compare drinks").accessibilityIdentifier("stats.section.comparisons"))
        case .summary: AnyView(summaryCard)
        case .tasteDNA: AnyView(tasteDNAEntryCard)
        case .ratingCalibration: AnyView(ratingCalibrationEntryCard)
        case .tasteEvolution: AnyView(tasteEvolutionEntryCard)
        case .drinkingCalendar: AnyView(drinkingCalendarCard)
        case .contextInsights: AnyView(contextInsightsCard)
        case .collectionBreakdown: AnyView(collectionBreakdownCard)
        case .statusChart: AnyView(statusChartCard)
        case .editionCompletion: AnyView(editionCompletionCard)
        case .flavourChart: AnyView(flavourChartCard)
        case .flavourRatingChart: AnyView(flavourRatingChartCard)
        case .ratingHistogram: AnyView(ratingHistogramCard)
        case .headToHead: AnyView(headToHeadCard)
        case .timelineChart: AnyView(timelineChartCard)
        case .boundedRangeExplanation: AnyView(boundedRangeExplanationCard)
        }
    }

    var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "chart.bar.xaxis")
                .font(.system(size: 64))
                .foregroundStyle(SippedThemeColor.accentText)
            Text("No stats yet")
                .font(.title2.weight(.bold))
                .foregroundStyle(SippedThemeColor.primaryText)
            Text("Add some cans to see your collection breakdown.")
                .font(.subheadline)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(SippedPrimaryContentLayout.cardPadding)
        .sippedPrimaryCardStyle()
    }

}

private enum StatsCardSection: String, Identifiable, Hashable {
    case filters, brandOverview, summary, tasteDNA, ratingCalibration, tasteEvolution, drinkingCalendar, contextInsights
    case collectionBreakdown, statusChart, editionCompletion, flavourChart
    case flavourRatingChart, ratingHistogram, headToHead, timelineChart
    case boundedRangeExplanation, brandComparison, filteredEmpty, ratingHighlights
    case ratingsHeading, activityHeading, collectionHeading, comparisonHeading

    var id: String { rawValue }
}

// Every row identity exists from the first layout pass, while LazyVStack and DeferredStatsCard keep
// the expensive row bodies lazy. This stable item set prevents scrolling from changing the stack's
// count or content height and triggering another complete AttributeGraph transaction mid-gesture.
private struct StatsStableLazyCardStack: View {
    let sections: [StatsCardSection]
    let card: (StatsCardSection) -> AnyView

    var body: some View {
        LazyVStack(spacing: SippedPrimaryContentLayout.sectionSpacing) {
            ForEach(sections) { section in
                DeferredStatsCard { card(section) }
            }
        }
    }
}

// LazyVStack can defer a child's body, but a computed card passed directly through one ViewBuilder
// is evaluated while the parent tuple is assembled. This type-erased closure stays unevaluated until
// the stack requests that specific row, keeping off-screen chart/calendar work out of the mount frame.
private struct DeferredStatsCard: View {
    private let content: () -> AnyView

    init(content: @escaping () -> AnyView) {
        self.content = content
    }

    var body: some View {
        content()
    }
}

#Preview {
    @Previewable @State var path: [AppRoute] = []
    StatsView(
        navigationPath: $path,
        derivedStats: StatsDerivedResults(),
        // Preview owns the same explicit lifetime boundary that RootView supplies in the app.
        presentationReadiness: StatsPresentationReadiness()
    )
        .modelContainer(SippedStoreConfiguration.makePreviewContainer())
        .environmentObject(BrandPreferencesController(document: .defaultDocument()))
}

private var sippedStatsLeadingToolbarPlacement: ToolbarItemPlacement {
    #if os(iOS)
    .topBarLeading
    #else
    .navigation
    #endif
}
