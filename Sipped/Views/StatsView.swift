import SwiftUI
import SwiftData
import Charts
#if canImport(AppKit)
import AppKit
#endif

struct StatsView: View {
    // Extensions that own the value-only statistics pipeline need these shared query inputs. They
    // remain internal to the app target and are not passed further down the view hierarchy.
    @EnvironmentObject var brandPreferencesController: BrandPreferencesController
    @Environment(\.dynamicTypeSize) var dynamicTypeSize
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
    // The expensive source signature is retained so card getters compare one integer instead of
    // walking every can and tag again whenever a lazy card enters the viewport.
    @State var activeStatsSignature: Int?
    @StateObject var derivedStats = StatsDerivedResults()
    @State var brandStatisticsRangeMode: BrandStatisticsRangeMode = .allTime
    @State var brandStatisticsCustomStart = Calendar.current.date(byAdding: .month, value: -1, to: .now) ?? .now
    @State var brandStatisticsCustomEnd = Date.now
    @State var brandStatisticsResult: BrandStatisticsResult?
    @State var isLoadingBrandStatistics = false
    @AppStorage(FlavourTagCloudPreference.storageKey) var showFlavourTagCloud: Bool = true
    @AppStorage(FlavourTagCloudDisplayStyle.storageKey) var flavourTagCloudDisplayStyleRaw: String = FlavourTagCloudDisplayStyle.wordCloud.rawValue
    let timelineReplayID: UUID
    let achievementRoutePresentationID: UUID

    static let allTagSelection = "All"

    @Binding var navigationPath: [AppRoute]
    let brandScope: BrandScope
    let selectScope: (BrandScope) -> Void
    let manageBrands: () -> Void
    let showsNavigationChrome: Bool

    init(
        navigationPath: Binding<[AppRoute]>,
        brandScope: BrandScope = .allEnabled,
        selectScope: @escaping (BrandScope) -> Void = { _ in },
        manageBrands: @escaping () -> Void = {},
        showsNavigationChrome: Bool = true,
        timelineReplayID: UUID = UUID(),
        achievementRoutePresentationID: UUID = UUID()
    ) {
        self._navigationPath = navigationPath
        self.brandScope = brandScope
        self.selectScope = selectScope
        self.manageBrands = manageBrands
        self.showsNavigationChrome = showsNavigationChrome
        self.timelineReplayID = timelineReplayID
        self.achievementRoutePresentationID = achievementRoutePresentationID
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        if environment["SIPPED_UI_TESTING"] == "1",
           environment["SIPPED_TEST_STATS_STATUS_SELECTION"] == "drank" {
            // Chart gestures are owned by Swift Charts and are not reliably synthesised by
            // XCTest. This isolated debug fixture exposes the real Drank popover so navigation
            // coverage can exercise its button without changing any production launch state.
            self._selectedStatusAngle = State(initialValue: 1)
        }
        #endif
    }

    // Stats cards continue to consume one shared array, but the array is now derived from the
    // explicit navigation scope. Hidden enabled brands remain eligible for All Enabled Brands.
    var cans: [Can] {
        allCans.filter { can in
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
        allTags.filter { tag in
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
        navigationPath.append(
            .drink(brandID: can.resolvedBrandID, backupID: can.backupID)
        )
    }

    var body: some View {
        Group {
            if showsNavigationChrome {
                navigableStatsScreen
            } else {
                statsScreenContent
            }
        }
        .sippedThemeTint()
        .sippedThemeResponsive()
        .task {
            updateDerivedStats(signature: statsDataSignature)
        }
        .onChange(of: statsDataSignature) { _, signature in
            updateDerivedStats(signature: signature)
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
        .task(id: brandStatisticsRequestIdentity) {
            await updateBrandStatistics()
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

    private var navigableStatsScreen: some View {
        NavigationStack(path: $navigationPath) {
            statsScreenContent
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
                        select: selectScope,
                        manageBrands: manageBrands
                    )
                }

                ToolbarItem(placement: .primaryAction) {
                    NavigationLink(value: AppRoute.sillyStats(brandScope)) {
                        Image(systemName: "party.popper.fill")
                            // Use the shared theme accent so the stats action stays consistent with the rest of the nav chrome.
                            .foregroundStyle(SippedThemeColor.accentText)
                    }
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
                ToolbarItem(placement: sippedStatsLeadingToolbarPlacement) {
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
                flavourTagCloudMenu
            }
            #else
            .popover(isPresented: $showingFlavourTagCloudMenu) {
                flavourTagCloudMenu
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
                    sillyStatsPage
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

    private var statsScreenContent: some View {
        ZStack {
            SippedThemeBackground()

            if cans.isEmpty {
                ScrollView {
                    VStack(spacing: SippedPrimaryContentLayout.sectionSpacing) {
                        emptyState
                        if showsBrandStatisticsOverview {
                            // Combined scopes still list enabled brands with zero records so a
                            // numeric zero remains distinct from an unavailable brand.
                            brandStatisticsOverviewCard
                        }
                    }
                    .sippedPrimaryContentLayout(topPadding: 16, bottomPadding: 16)
                }
                .sippedScrollableBottomInset(SippedScrollableChrome.floatingTabBarClearance)
            } else {
                ScrollView {
                    statsCardStack
                        .sippedPrimaryContentLayout(topPadding: 16, bottomPadding: 16)
                }
                .sippedScrollableBottomInset(SippedScrollableChrome.floatingTabBarClearance)
            }
        }
    }

    @ViewBuilder
    private var statsCardStack: some View {
        // Keep the visible screen lazy so a large collection does not build every chart at once.
        LazyVStack(spacing: SippedPrimaryContentLayout.sectionSpacing) {
            statsCardContent
        }
    }

    @ViewBuilder
    private var statsCardContent: some View {
        statsFilters
        if showsBrandStatisticsOverview {
            // Range controls and cross-brand totals belong only to combined-brand statistics.
            brandStatisticsOverviewCard
        }
        if showsLifetimeStatisticsCards {
            // Existing deep-dive cards describe lifetime collection state. Hiding them for a
            // combined bounded range prevents contradictory all-time totals on the same screen.
            summaryCard
            if selectedStatus == nil || selectedStatus == .drank {
                drinkingCalendarCard
            }
            contextInsightsCard
            collectionBreakdownCard
            if selectedStatus == nil {
                statusChartCard
            }
            if brandScope == .brand(.monsterEnergy) {
                // This legacy card stays Monster-scoped because its saved edition taxonomy is
                // brand-specific and does not describe the combined collection.
                editionCompletionCard
            }
            flavourChartCard
            if selectedStatus == nil || selectedStatus == .drank {
                flavourRatingChartCard
                ratingHistogramCard
                headToHeadCard
            }
            timelineChartCard
        } else if showsBrandStatisticsOverview {
            boundedRangeExplanationCard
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
                .padding(.horizontal, 40)
        }
    }

}

#Preview {
    @Previewable @State var path: [AppRoute] = []
    StatsView(navigationPath: $path)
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
