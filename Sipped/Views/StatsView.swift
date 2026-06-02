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
    @State var selectedSillyDrinkKey: String?
    @State var selectedSillyScatterKey: String?

    static let allTagSelection = "All"

    @Binding var navigationPath: [Can]

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ZStack {
                Color.monsterBackground.ignoresSafeArea()

                if cans.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        LazyVStack(spacing: 18) {
                            statsFilters
                            summaryCard
                            ratingHighlightsCard
                            if selectedStatus == nil || selectedStatus == .drank {
                                yearReviewCard
                            }
                            if selectedStatus == nil {
                                statusChartCard
                            }
                            if selectedStatus == nil || selectedStatus == .drank {
                                drinkingCalendarCard
                            }
                            editionCompletionCard
                            flavourChartCard
                            if selectedStatus == nil || selectedStatus == .drank {
                                flavourRatingChartCard
                                ratingHistogramCard
                                headToHeadCard
                                monthlyReportCard
                            }
                            timelineChartCard
                        }
                        .padding()
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle("Stats")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .principal) {
                    SippedNavigationTitle(title: "Stats")
                }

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
                CanDetailView(can: can, cans: filteredCans, navigationPath: $navigationPath)
            }
        }
        .tint(.monsterGreen)
    }

    var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "chart.bar.xaxis")
                .font(.system(size: 64))
                .foregroundStyle(Color.monsterGreen)
            Text("No stats yet")
                .font(.title2.weight(.bold))
                .foregroundStyle(.primary)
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
