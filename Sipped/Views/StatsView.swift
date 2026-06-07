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
    @State var launchPreloadedStats = StatsPreloadCache.currentSnapshot()
    @StateObject var derivedStats = StatsDerivedResults()
    let timelineReplayID: UUID

    static let allTagSelection = "All"

    @Binding var navigationPath: [Can]
    let showsNavigationChrome: Bool
    let preloadsAllStatsCards: Bool
    let onPreloadComplete: (() -> Void)?

    init(
        navigationPath: Binding<[Can]>,
        showsNavigationChrome: Bool = true,
        preloadsAllStatsCards: Bool = false,
        onPreloadComplete: (() -> Void)? = nil,
        timelineReplayID: UUID = UUID()
    ) {
        self._navigationPath = navigationPath
        self.showsNavigationChrome = showsNavigationChrome
        self.preloadsAllStatsCards = preloadsAllStatsCards
        self.onPreloadComplete = onPreloadComplete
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
            updateDerivedStats()
        }
        .onChange(of: statsDataSignature) { _, _ in updateDerivedStats() }
        .onChange(of: selectedStatus) { _, _ in updateDerivedStats() }
        .onChange(of: selectedEditionName) { _, _ in updateDerivedStats() }
        .onChange(of: selectedSpecialName) { _, _ in updateDerivedStats() }
        .onChange(of: selectedFlavourName) { _, _ in updateDerivedStats() }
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
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink {
                        AchievementsView()
                    } label: {
                        Image(systemName: "rosette")
                    }
                }
            }
            .sippedNavBarStyle()
            .navigationDestination(for: Can.self) { can in
                CanDetailView(can: can, cans: filteredCans, allCans: cans, navigationPath: $navigationPath)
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
        if preloadsAllStatsCards {
            // Launch preloading uses a regular VStack so lower cards such as Rating Breakdown are
            // built during the loading screen instead of waiting for LazyVStack's first visible scroll.
            VStack(spacing: 18) {
                statsCardContent
            }
        } else {
            // The visible screen stays lazy so large collections do not pay for every chart at once.
            LazyVStack(spacing: 18) {
                statsCardContent
            }
        }
    }

    @ViewBuilder
    private var statsCardContent: some View {
        statsFilters
        summaryCard
        if selectedStatus == nil || selectedStatus == .drank {
            drinkingCalendarCard
        }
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
        if preloadsAllStatsCards {
            // This marker appears only after the eager launch-preload stack has been fully inserted.
            Color.clear
                .frame(height: 0)
                .accessibilityHidden(true)
                .onAppear {
                    onPreloadComplete?()
                }
        }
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
