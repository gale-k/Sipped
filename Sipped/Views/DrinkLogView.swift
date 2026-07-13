import SwiftUI
import SwiftData

struct DrinkLogView: View {
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
    @Query private var allCans: [Can]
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
        showsNavigationChrome: Bool = true
    ) {
        self._navigationPath = navigationPath
        self.brandScope = brandScope
        self.selectScope = selectScope
        self.manageBrands = manageBrands
        self.showsNavigationChrome = showsNavigationChrome
    }

    private var cans: [Can] {
        allCans.filter {
            brandScope.includes(
                brandID: $0.resolvedBrandID,
                preferences: brandPreferencesController.document
            )
        }
    }

    private var canNavigationPath: Binding<[Can]> {
        Binding(
            get: {
                navigationPath.compactMap { route in
                    guard case .drink(let brandID, let backupID) = route else { return nil }
                    return cans.first {
                        $0.resolvedBrandID == brandID && $0.backupID == backupID
                    }
                }
            },
            set: { newPath in
                navigationPath.removeAll(where: \.isDrink)
                navigationPath.append(contentsOf: newPath.map {
                    .drink(brandID: $0.resolvedBrandID, backupID: $0.backupID)
                })
            }
        )
    }

    private var loggedDrinks: [Can] {
        cans
            .filter { $0.status == .drank && $0.dateDrank != nil }
            .sorted { ($0.dateDrank ?? .distantPast) > ($1.dateDrank ?? .distantPast) }
    }

    private var yearReviewSummary: YearReviewSummary {
        let calendar = Calendar.current
        let currentYear = calendar.component(.year, from: .now)
        let allYearDrinks = loggedDrinks
        let yearDrinks = allYearDrinks.filter {
            guard let date = $0.dateDrank else { return false }
            return calendar.component(.year, from: date) == currentYear
        }
        let topFlavour = mostCommonTagName(in: yearDrinks, keyPath: \.flavourTags)
        let topRated = yearDrinks.filter { $0.rating > 0 }.sorted(by: Can.topRatedPrecedes).first
        let streak = longestConsecutiveStreak(Array(Set(yearDrinks.compactMap(\.dateDrank).map { calendar.startOfDay(for: $0) })).sorted())
        let yearlySummaries = Dictionary(grouping: allYearDrinks) { can in
            calendar.component(.year, from: can.dateDrank ?? can.dateAdded)
        }
        let bestYearCount = yearlySummaries.values.map(\.count).max() ?? 0
        let bestYearRating = yearlySummaries.values.flatMap { $0.compactMap(\.rating).filter { $0 > 0 } }.max() ?? 0
        let bestYearStreak = yearlySummaries.values
            .map { yearCans in
                longestConsecutiveStreak(Array(Set(yearCans.compactMap(\.dateDrank).map { calendar.startOfDay(for: $0) })).sorted())
            }
            .max() ?? 0
        let bestYearSpend = yearlySummaries.values
            .map { yearCans in yearCans.reduce(0) { $0 + $1.estimatedPrice } }
            .max() ?? 0

        return YearReviewSummary(
            year: currentYear,
            totalCans: yearDrinks.count,
            topFlavour: topFlavour ?? "None",
            topRated: topRated?.name ?? "None",
            longestStreak: streak,
            estimatedSpend: yearDrinks.reduce(0) { $0 + $1.estimatedPrice },
            isRecordTotalCans: yearDrinks.count > 0 && yearDrinks.count == bestYearCount,
            isRecordTopRated: (topRated?.rating ?? 0) > 0 && (topRated?.rating ?? 0) == bestYearRating,
            isRecordLongestStreak: streak > 0 && streak == bestYearStreak,
            isRecordEstimatedSpend: yearDrinks.reduce(0) { $0 + $1.estimatedPrice } == bestYearSpend && bestYearSpend > 0
        )
    }

    var body: some View {
        Group {
            if showsNavigationChrome {
                navigableDrinkLogScreen
            } else {
                drinkLogScreenContent
            }
        }
        .tint(.monsterGreen)
        .sippedThemeResponsive()
    }

    private var navigableDrinkLogScreen: some View {
        NavigationStack(path: $navigationPath) {
            drinkLogScreenContent
                .navigationTitle("Drink Log")
                .sippedInlineNavigationTitle()
                .toolbar {
                    ToolbarItem(placement: sippedLogLeadingToolbarPlacement) {
                        NavigationLink(value: AppRoute.yearInReview(brandScope)) {
                            Label("Year in Review", systemImage: "rosette")
                        }
                    }

                    ToolbarItem(placement: sippedLogTrailingToolbarPlacement) {
                        NavigationLink(value: AppRoute.monthlyReport(brandScope)) {
                            Image(systemName: "calendar.badge.clock")
                                // Keep the top-right log shortcut within the app's themed accent colour.
                                .foregroundStyle(Color.monsterGreen)
                        }
                    }

                    ToolbarItem(placement: .principal) {
                        BrandScopeSwitcher(
                            scope: brandScope,
                            includesAllEnabled: true,
                            select: selectScope,
                            manageBrands: manageBrands
                        )
                    }
                }
                .navigationDestination(for: AppRoute.self) { route in
                    switch route {
                    case .drink(let brandID, let backupID):
                        if let can = cans.first(where: {
                            $0.resolvedBrandID == brandID && $0.backupID == backupID
                        }) {
                            CanDetailView(
                                can: can,
                                cans: loggedDrinks,
                                allCans: cans,
                                navigationPath: canNavigationPath
                            )
                        } else {
                            UnsupportedAppRouteView(fallbackMessage: "This logged drink is no longer available.")
                        }
                    case .monthlyReport:
                        MonthlyReportView(navigationPath: canNavigationPath)
                    case .yearInReview:
                        YearReviewView(
                            summary: yearReviewSummary,
                            shareImage: yearReviewImage(yearReviewSummary)
                        )
                    default:
                        UnsupportedAppRouteView(fallbackMessage: "This destination is unavailable in Log.")
                    }
                }
                .sippedNavBarStyle()
        }
    }

    private var drinkLogScreenContent: some View {
        ZStack {
            SippedThemeBackground()

            if loggedDrinks.isEmpty {
                emptyState
            } else {
                let drinks = loggedDrinks
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(drinks.enumerated()), id: \.element.persistentModelID) { index, can in
                            let entry = DrinkTimelineEntry(
                                can: can,
                                isFirst: index == drinks.startIndex,
                                isLast: index == drinks.index(before: drinks.endIndex)
                            )

                            Button {
                                navigationPath.append(
                                    .drink(brandID: can.resolvedBrandID, backupID: can.backupID)
                                )
                            } label: {
                                entry
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding()
                }
                .sippedScrollableBottomInset()
            }
        }
        .overlay(alignment: .topTrailing) {
            sipLandingTarget
                .padding(.top, 14)
                .padding(.trailing, 16)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 64))
                .foregroundStyle(Color.monsterGreen)
            Text("No drink log yet")
                .font(.title2.weight(.bold))
            Text("Mark drinks as Drank with a date to build your timeline.")
                .font(.subheadline)
                .foregroundStyle(Color.monsterSecondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
    }

    private func mostCommonTagName(in cans: [Can], keyPath: KeyPath<Can, [Tag]>) -> String? {
        let counts = cans.flatMap { $0[keyPath: keyPath].map(\.name) }.reduce(into: [String: Int]()) { counts, name in
            counts[name, default: 0] += 1
        }
        return counts.max(by: { $0.value < $1.value })?.key
    }

    private func longestConsecutiveStreak(_ dates: [Date]) -> Int {
        guard !dates.isEmpty else { return 0 }

        var longest = 1
        var current = 1
        for index in dates.indices.dropFirst() {
            let dayDelta = Calendar.current.dateComponents([.day], from: dates[index - 1], to: dates[index]).day ?? 0
            if dayDelta == 1 {
                current += 1
                longest = max(longest, current)
            } else if dayDelta > 1 {
                current = 1
            }
        }
        return longest
    }

    private var sipLandingTarget: some View {
        Image(systemName: "calendar.badge.clock")
            .font(.caption.weight(.bold))
            .foregroundStyle(Color.monsterGreen)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.monsterCardElevated.opacity(0.82), in: Capsule())
            .overlay(Capsule().stroke(Color.monsterSurfaceStrokeStrong, lineWidth: 1))
            .opacity(0.001)
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .sipLogLandingTargetFrame(proxy.frame(in: .global))
                }
            )
            .accessibilityHidden(true)
    }
}

private var sippedLogLeadingToolbarPlacement: ToolbarItemPlacement {
    #if os(iOS)
    .topBarLeading
    #else
    .navigation
    #endif
}

private var sippedLogTrailingToolbarPlacement: ToolbarItemPlacement {
    #if os(iOS)
    .topBarTrailing
    #else
    .primaryAction
    #endif
}

private struct DrinkTimelineEntry: View {
    let can: Can
    let isFirst: Bool
    let isLast: Bool
    private let verticalCardSpacing: CGFloat = 6

    private var allTags: [Tag] {
        can.editionTags + can.specialTags + can.flavourTags
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            timelineMarker
            entryCard
        }
        // The row owns its vertical padding so wrapped tags do not change the perceived gap
        // between neighboring cards while still letting each card stop at its natural height.
            .padding(.vertical, verticalCardSpacing)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var timelineMarker: some View {
        ZStack {
            VStack(spacing: 0) {
                // A soft rail keeps the timeline visible even where the active segments are short.
                Rectangle()
                    .fill(Color.monsterSurfaceStroke)
                    .frame(width: 4, height: 18)
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.monsterGreen.opacity(0.92),
                                Color.monsterGreen.opacity(0.65)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 4)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .shadow(color: Color.monsterGreen.opacity(0.35), radius: 3, y: 0)
            }
            .frame(maxHeight: .infinity)

            dateNode
        }
        .frame(width: 58)
    }

    private var dateNode: some View {
        VStack(spacing: 1) {
            if let dateDrank = can.dateDrank {
                Text(dateDrank.formatted(.dateTime.month(.abbreviated)))
                    .font(.caption2.weight(.bold))
                    .textCase(.uppercase)
                Text(dateDrank.formatted(.dateTime.day()))
                    .font(.title3.weight(.heavy))
            } else {
                Image(systemName: "calendar")
                    .font(.headline.weight(.bold))
            }
        }
        .foregroundStyle(Color.monsterOnAccent)
        .frame(width: 48, height: 48)
        .background(Color.monsterGreen, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.monsterBackground, lineWidth: 3)
        )
        .shadow(color: Color.monsterGreen.opacity(0.2), radius: 6, y: 2)
    }

    private var entryCard: some View {
        HStack(alignment: .center, spacing: 12) {
            photo

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(can.name)
                        .font(.headline)
                        .foregroundStyle(Color.monsterPrimaryText)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                }

                if can.rating > 0 {
                    StarRatingDisplay(rating: can.rating, size: 12, spacing: 2)
                }

                tagSummary
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.monsterCard, in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.monsterPrimaryText.opacity(0.08), lineWidth: 1)
        )
    }

    private var photo: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.monsterCardElevated)

            CachedDrinkThumbnail(
                photoData: can.photoData,
                cacheKey: ThumbnailCache.key(
                    for: can.persistentModelID,
                    photoRevision: can.photoRevision,
                    photoData: can.photoData,
                    variant: "drink-log"
                ),
                maxPixelSize: 180
            ) {
                AnyView(
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(Color.monsterGreen)
                )
            }
        }
        .frame(width: 76, height: 76)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.monsterSurfaceStroke, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var tagSummary: some View {
        if allTags.isEmpty {
            Text("No tags")
                .font(.caption)
                .foregroundStyle(Color.monsterSecondaryText)
        } else {
            FlowLayout(spacing: 6, lineSpacing: 6) {
                // Showing every tag keeps the card height tied directly to its real content.
                ForEach(allTags) { tag in
                    Text(tag.name)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .foregroundStyle(tag.kind.tint)
                        .background(tag.kind.tint.opacity(0.14), in: Capsule())
                        .overlay(Capsule().stroke(tag.kind.tint.opacity(0.35), lineWidth: 1))
                }
            }
        }
    }
}

#Preview {
    @Previewable @State var path: [AppRoute] = []
    DrinkLogView(navigationPath: $path)
        .modelContainer(for: [Can.self, Tag.self], inMemory: true)
        .environmentObject(SipLoggingAnimationCoordinator())
        .environmentObject(BrandPreferencesController(document: .defaultDocument()))
}
