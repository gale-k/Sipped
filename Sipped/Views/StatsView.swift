import SwiftUI
import SwiftData
import Charts
#if canImport(AppKit)
import AppKit
#endif

struct StatsView: View {
    @Query var cans: [Can]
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

    @Binding var navigationPath: [Can]
    @Binding var showsAchievements: Bool
    let showsNavigationChrome: Bool

    init(
        navigationPath: Binding<[Can]>,
        showsAchievements: Binding<Bool> = .constant(false),
        showsNavigationChrome: Bool = true,
        timelineReplayID: UUID = UUID()
    ) {
        self._navigationPath = navigationPath
        self._showsAchievements = showsAchievements
        self.showsNavigationChrome = showsNavigationChrome
        self.timelineReplayID = timelineReplayID
    }

    var body: some View {
        Group {
            if showsNavigationChrome {
                navigableStatsScreen
            } else {
                statsScreenContent
            }
        }
        .tint(.monsterGreen)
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
    }

    private var navigableStatsScreen: some View {
        NavigationStack(path: $navigationPath) {
            statsScreenContent
            .navigationTitle("Stats")
            .sippedInlineNavigationTitle()
            .toolbar {
                #if os(macOS)
                // Keep the custom principal title on macOS, where toolbar titles do not inherit
                // the same inline navigation styling as iOS.
                ToolbarItem(placement: .principal) {
                    SippedNavigationTitle(title: "Stats")
                }
                #endif

                ToolbarItem(placement: .primaryAction) {
                    NavigationLink {
                        sillyStatsPage
                    } label: {
                        Image(systemName: "party.popper.fill")
                            // Use the shared theme accent so the stats action stays consistent with the rest of the nav chrome.
                            .foregroundStyle(Color.monsterGreen)
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink {
                        AchievementsView()
                    } label: {
                        Image(systemName: "rosette")
                            // This icon is a top-level action, so it should inherit the app accent rather than the default system colour.
                            .foregroundStyle(Color.monsterGreen)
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
                                .foregroundStyle(Color.monsterGreen)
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
            .navigationDestination(for: Can.self) { can in
                CanDetailView(can: can, cans: filteredCans, allCans: cans, navigationPath: $navigationPath)
            }
            .navigationDestination(isPresented: $showsAchievements) {
                AchievementsView()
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
                .foregroundStyle(Color.monsterGreen)
            Text("No stats yet")
                .font(.title2.weight(.bold))
                .foregroundStyle(Color.monsterPrimaryText)
            Text("Add some cans to see your collection breakdown.")
                .font(.subheadline)
                .foregroundStyle(Color.monsterSecondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
    }

}

#Preview {
    @Previewable @State var path: [Can] = []
    StatsView(navigationPath: $path)
        .modelContainer(for: Can.self, inMemory: true)
}

private var sippedStatsLeadingToolbarPlacement: ToolbarItemPlacement {
    #if os(iOS)
    .topBarLeading
    #else
    .navigation
    #endif
}
