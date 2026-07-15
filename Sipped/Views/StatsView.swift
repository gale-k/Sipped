import SwiftUI
import SwiftData
import Charts
#if canImport(AppKit)
import AppKit
#endif

struct StatsView: View {
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
    @Query private var allCans: [Can]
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
    @State var selectedRatingValue: Double?
    @State var selectedSillyRatingLabel: String?
    @State var selectedSillyHighlightID: String?
    @State var selectedSillyHighlightCategory: SillyHighlightCategory?
    @State var selectedSillyDrinkKey: String?
    @State var selectedSillyScatterKey: String?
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
    @AppStorage(FlavourTagCloudPreference.storageKey) var showFlavourTagCloud: Bool = true
    @AppStorage(FlavourTagCloudDisplayStyle.storageKey) var flavourTagCloudDisplayStyleRaw: String = FlavourTagCloudDisplayStyle.wordCloud.rawValue
    let timelineReplayID: UUID

    static let allTagSelection = "All"

    @Binding var navigationPath: [AppRoute]
    let brandScope: BrandScope
    let selectScope: (BrandScope) -> Void
    let manageBrands: () -> Void
    let showsNavigationChrome: Bool

    init(
        navigationPath: Binding<[AppRoute]>,
        brandScope: BrandScope = .brand(.monsterEnergy),
        selectScope: @escaping (BrandScope) -> Void = { _ in },
        manageBrands: @escaping () -> Void = {},
        showsNavigationChrome: Bool = true,
        timelineReplayID: UUID = UUID()
    ) {
        self._navigationPath = navigationPath
        self.brandScope = brandScope
        self.selectScope = selectScope
        self.manageBrands = manageBrands
        self.showsNavigationChrome = showsNavigationChrome
        self.timelineReplayID = timelineReplayID
    }

    // Stats cards continue to consume one shared array, but the array is now derived from the
    // explicit navigation scope. Hidden enabled brands remain eligible for All Enabled Brands.
    var cans: [Can] {
        allCans.filter {
            brandScope.includes(
                brandID: $0.resolvedBrandID,
                preferences: brandPreferencesController.document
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
        Binding(
            get: {
                navigationPath.compactMap { route in
                    guard case .drink(let brandID, let backupID) = route else { return nil }
                    return uniqueTrackingRecord(brandID: brandID, backupID: backupID, in: allCans)
                }
            },
            set: { newPath in
                // Preserve a scoped Stats feature ancestor and replace only drink-detail routes.
                navigationPath.removeAll(where: \.isDrink)
                navigationPath.append(contentsOf: newPath.map {
                    .drink(brandID: $0.resolvedBrandID, backupID: $0.backupID)
                })
            }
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
    }

    private func resetScopedSelections() {
        selectedStatus = nil
        selectedEditionName = Self.allTagSelection
        selectedSpecialName = Self.allTagSelection
        selectedFlavourName = Self.allTagSelection
        comparisonCanAID = nil
        comparisonCanBID = nil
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
                        select: selectScope,
                        manageBrands: manageBrands
                    )
                }

                ToolbarItem(placement: .primaryAction) {
                    NavigationLink(value: AppRoute.sillyStats(brandScope)) {
                        Image(systemName: "party.popper.fill")
                            // Use the shared theme accent so the stats action stays consistent with the rest of the nav chrome.
                            .foregroundStyle(SippedThemeColor.accent)
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink(value: AppRoute.achievements(brandScope)) {
                        Image(systemName: "rosette")
                            // This icon is a top-level action, so it should inherit the app accent rather than the default system colour.
                            .foregroundStyle(SippedThemeColor.accent)
                    }
                }
                ToolbarItem(placement: sippedStatsLeadingToolbarPlacement) {
                    if showFlavourTagCloud {
                        Button {
                            SippedHaptics.selection()
                            showingFlavourTagCloudMenu = true
                        } label: {
                            Image(systemName: "tag.fill")
                                // Keep the flavour cloud button within the active theme instead of the stock toolbar tint.
                                .foregroundStyle(SippedThemeColor.accent)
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
                switch route {
                case .drink(let brandID, let backupID):
                    if let can = uniqueTrackingRecord(
                        brandID: brandID,
                        backupID: backupID,
                        in: allCans
                    ) {
                        if brandID == .monsterEnergy {
                            CanDetailView(
                                can: can,
                                cans: filteredCans.filter { $0.resolvedBrandID == brandID },
                                allCans: allCans.filter { $0.resolvedBrandID == brandID },
                                navigationPath: canNavigationPath
                            )
                        } else {
                            TrackedBrandDrinkDetailView(can: can)
                        }
                    } else {
                        UnsupportedAppRouteView(fallbackMessage: "This drink is no longer available.")
                    }
                case .sillyStats:
                    sillyStatsPage
                case .achievements:
                    AchievementsView()
                default:
                    UnsupportedAppRouteView(fallbackMessage: "This destination is unavailable in Stats.")
                }
            }
        }
    }

    private var statsScreenContent: some View {
        ZStack {
            SippedThemeBackground()

            if cans.isEmpty {
                emptyState
            } else {
                ScrollView {
                    statsCardStack
                    .padding()
                    .frame(maxWidth: .infinity)
                }
                .sippedScrollableBottomInset()
            }
        }
    }

    @ViewBuilder
    private var statsCardStack: some View {
        // Keep the visible screen lazy so a large collection does not build every chart at once.
        LazyVStack(spacing: 18) {
            statsCardContent
        }
    }

    @ViewBuilder
    private var statsCardContent: some View {
        statsFilters
        summaryCard
        if selectedStatus == nil || selectedStatus == .drank {
            drinkingCalendarCard
        }
        contextInsightsCard
        collectionBreakdownCard
        if selectedStatus == nil {
            statusChartCard
        }
        editionCompletionCard
        flavourChartCard
        if selectedStatus == nil || selectedStatus == .drank {
            flavourRatingChartCard
            ratingHistogramCard
            headToHeadCard
        }
        timelineChartCard
    }

    var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "chart.bar.xaxis")
                .font(.system(size: 64))
                .foregroundStyle(SippedThemeColor.accent)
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
        .modelContainer(for: Can.self, inMemory: true)
        .environmentObject(BrandPreferencesController(document: .defaultDocument()))
}

private var sippedStatsLeadingToolbarPlacement: ToolbarItemPlacement {
    #if os(iOS)
    .topBarLeading
    #else
    .navigation
    #endif
}
