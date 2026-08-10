import SwiftUI
import SwiftData

struct DrinkLogView: View {
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
    @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
    @Query private var allCans: [Can]
    @State private var trackingCategory: TrackingLogCategory = .history
    @State private var recentActivity: [TrackingActivityEvent] = []
    @State private var trackingSelectionHint: TrackingRouteSelectionHint?
    @Binding var navigationPath: [AppRoute]
    let brandScope: BrandScope
    let selectScope: (BrandScope) -> Void
    let manageBrands: () -> Void
    let showsNavigationChrome: Bool
    let dismiss: (() -> Void)?

    init(
        navigationPath: Binding<[AppRoute]>,
        brandScope: BrandScope = .allEnabled,
        selectScope: @escaping (BrandScope) -> Void = { _ in },
        manageBrands: @escaping () -> Void = {},
        showsNavigationChrome: Bool = true,
        dismiss: (() -> Void)? = nil
    ) {
        self._navigationPath = navigationPath
        self.brandScope = brandScope
        self.selectScope = selectScope
        self.manageBrands = manageBrands
        self.showsNavigationChrome = showsNavigationChrome
        self.dismiss = dismiss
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
        CanNavigationPathBindingAdapter.binding(
            appRoutes: $navigationPath,
            resolveCan: { brandID, backupID in
                // Drink Log projects only records in its active brand scope into Can Detail.
                uniqueTrackingRecord(
                    brandID: brandID,
                    backupID: backupID,
                    selectionHint: trackingSelectionHint,
                    in: cans
                )
            },
            didSetCanPath: { newPath in
                // Arrow navigation supplies an exact live object, so carry its store identity into
                // the next durable route without changing the persisted brand + UUID contract.
                trackingSelectionHint = newPath.last.map(TrackingRouteSelectionHint.init(can:))
            }
        )
    }

    private func openTrackedDrink(_ can: Can) {
        // Timeline rows can include legitimate migrated duplicates. Capture the tapped row before
        // publishing its value-only route so the destination never selects an arbitrary sibling.
        trackingSelectionHint = TrackingRouteSelectionHint(can: can)
        navigationPath.append(
            .drink(brandID: can.resolvedBrandID, backupID: can.backupID)
        )
    }

    private var loggedDrinks: [Can] {
        cans
            .filter { $0.status == .drank && $0.dateDrank != nil }
            .sorted { ($0.dateDrank ?? .distantPast) > ($1.dateDrank ?? .distantPast) }
    }

    private var displayedDrinks: [Can] {
        let values: [Can]
        switch trackingCategory {
        case .history:
            values = loggedDrinks
        case .ratings:
            values = cans.filter { $0.rating > 0 }
        case .wishlist:
            values = cans.filter { $0.status == .wishlist }
        case .bought:
            values = cans.filter { $0.status == .bought }
        case .favourites:
            values = cans.filter(\.isFavourite)
        case .recent:
            values = []
        }
        return values.sorted { trackingDate(for: $0) > trackingDate(for: $1) }
    }

    private var showsBrandLabels: Bool {
        brandScope == .allEnabled || brandScope == .allIncludingDisabled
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
        .sippedThemeTint()
        .sippedThemeResponsive()
    }

    private var navigableDrinkLogScreen: some View {
        NavigationStack(path: $navigationPath) {
            drinkLogScreenContent
                .navigationTitle("Drink Log")
                .sippedInlineNavigationTitle()
                .toolbar {
                    if let dismiss {
                        // The reusable Log destination supplies its own close control only when it
                        // is presented from Fridge; embedded previews and other hosts stay unchanged.
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close", action: dismiss)
                        }
                    }

                    ToolbarItemGroup(placement: sippedLogTrailingToolbarPlacement) {
                        // Keep both report destinations together in Timeline's top-right action
                        // group while preserving their existing AppRoute navigation state.
                        NavigationLink(value: AppRoute.yearInReview(brandScope)) {
                            #if os(macOS)
                            Label("Year in Review", systemImage: "rosette")
                                .labelStyle(.iconOnly)
                                .accessibilityLabel("Year in Review")
                                .foregroundStyle(SippedThemeColor.onAccent)
                            #else
                            Image(systemName: "rosette")
                                .foregroundStyle(SippedThemeColor.accentText)
                                .accessibilityLabel("Year in Review")
                            #endif
                        }
                        .simultaneousGesture(TapGesture().onEnded {
                            // Keep NavigationLink's established route semantics while starting the
                            // interval at the same user action, before destination evaluation.
                            ShareImagePerformanceTrace.beginDestination(.yearReview)
                        })

                        NavigationLink(value: AppRoute.monthlyReport(brandScope)) {
                            #if os(macOS)
                            // calendar.badge.clock renders without artwork in the macOS toolbar,
                            // so use the supported calendar glyph and supply the visible action name.
                            Label("Monthly report", systemImage: "calendar")
                                .labelStyle(.iconOnly)
                                .accessibilityLabel("Monthly report")
                                // The toolbar applies the accent as its button fill, so the
                                // macOS glyph uses the matching high-contrast on-accent role.
                                .foregroundStyle(SippedThemeColor.onAccent)
                            #else
                            Image(systemName: "calendar.badge.clock")
                                // Keep the top-right log shortcut within the app's themed accent colour.
                                .foregroundStyle(SippedThemeColor.accentText)
                                .accessibilityLabel("Monthly report")
                            #endif
                        }
                    }

                    ToolbarItem(placement: .principal) {
                        BrandScopeSwitcher(
                            scope: brandScope,
                            includesAllEnabled: true,
                            includesAllIncludingDisabled: true,
                            select: selectScope,
                            manageBrands: manageBrands
                        )
                    }
                }
                .navigationDestination(for: AppRoute.self) { route in
                    AnyView(Group {
                      switch route {
                    case .drink(let brandID, let backupID):
                        if let can = uniqueTrackingRecord(
                            brandID: brandID,
                            backupID: backupID,
                            selectionHint: trackingSelectionHint,
                            in: cans
                        ) {
                            CanDetailView(
                                can: can,
                                cans: loggedDrinks.filter { $0.resolvedBrandID == brandID },
                                allCans: cans.filter { $0.resolvedBrandID == brandID },
                                navigationPath: canNavigationPath
                            )
                        } else {
                            UnsupportedAppRouteView(fallbackMessage: "This logged drink is no longer available.")
                        }
                    case .monthlyReport:
                        MonthlyReportView(cans: loggedDrinks, navigationPath: canNavigationPath)
                    case .yearInReview:
                        TracedShareDestination(kind: .yearReview) {
                            YearReviewView(
                                summary: yearReviewSummary,
                                scope: brandScope
                            )
                        }
                    default:
                        UnsupportedAppRouteView(fallbackMessage: "This destination is unavailable in Log.")
                      }
                    })
                }
                .sippedNavBarStyle()
        }
    }

    private var drinkLogScreenContent: some View {
        ZStack {
            SippedThemeBackground()
            VStack(spacing: 0) {
                trackingCategoryPicker
                    .padding(.horizontal)
                    .padding(.top, 12)
                    .padding(.bottom, 6)

                if trackingCategory == .recent {
                    recentActivityList
                } else if displayedDrinks.isEmpty {
                    emptyState
                } else {
                    let drinks = displayedDrinks
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(drinks.enumerated()), id: \.element.persistentModelID) { index, can in
                                let entry = DrinkTimelineEntry(
                                    can: can,
                                    displayDate: trackingDate(for: can),
                                    showsBrand: showsBrandLabels,
                                    isFirst: index == drinks.startIndex,
                                    isLast: index == drinks.index(before: drinks.endIndex)
                                )

                                Button {
                                    openTrackedDrink(can)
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
        }
        .overlay(alignment: .topTrailing) {
            sipLandingTarget
                .padding(.top, 14)
                .padding(.trailing, 16)
        }
        .task(id: brandScope) { await refreshRecentActivity() }
        .onReceive(NotificationCenter.default.publisher(for: .sippedTrackingActivityDidChange)) { _ in
            Task { await refreshRecentActivity() }
        }
        .onChange(of: brandPreferencesController.document) { _, _ in
            // Enablement can change while the Log router remains on All Enabled Brands. Refilter
            // activity immediately instead of waiting for a new event or a scope switch.
            Task { await refreshRecentActivity() }
        }
        .onChange(of: wishlistFeaturesEnabled, initial: true) { _, isEnabled in
            // A category selected before the preference changed cannot leave a hidden menu value
            // active, so return to the ordinary history timeline without altering any records.
            if !isEnabled, trackingCategory == .wishlist {
                trackingCategory = .history
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 64))
                .foregroundStyle(SippedThemeColor.accentText)
            Text("No drink log yet")
                .font(.title2.weight(.bold))
            Text(emptyStateDescription)
                .font(.subheadline)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
    }

    private var trackingCategoryPicker: some View {
        Picker("Tracking view", selection: $trackingCategory) {
            ForEach(visibleTrackingCategories) { category in
                Label(category.rawValue, systemImage: category.systemImage).tag(category)
            }
        }
        .pickerStyle(.menu)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityHint("Filters the current brand scope without changing stored records")
    }

    private var visibleTrackingCategories: [TrackingLogCategory] {
        wishlistFeaturesEnabled
            ? TrackingLogCategory.allCases
            : TrackingLogCategory.allCases.filter { $0 != .wishlist }
    }

    private var emptyStateDescription: String {
        switch trackingCategory {
        case .history: "Mark drinks as Drank with a date to build your timeline."
        case .ratings: "Rated drinks in this brand scope will appear here."
        case .wishlist: "Wishlist drinks in this brand scope will appear here."
        case .bought: "Bought drinks in this brand scope will appear here."
        case .favourites: "Favourite drinks in this brand scope will appear here."
        case .recent: "Successful tracking changes in this brand scope will appear here."
        }
    }

    private func trackingDate(for can: Can) -> Date {
        switch trackingCategory {
        case .history: can.dateDrank ?? can.dateAdded
        case .ratings, .favourites: can.dateDrank ?? can.displayDateBought ?? can.dateAdded
        case .wishlist: can.dateAdded
        case .bought: can.displayDateBought ?? can.dateAdded
        case .recent: can.dateAdded
        }
    }

    @ViewBuilder
    private var recentActivityList: some View {
        if recentActivity.isEmpty {
            emptyState
        } else {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(recentActivity) { event in
                        Button {
                            guard let can = activityCan(for: event) else { return }
                            openTrackedDrink(can)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: event.kind.systemImage)
                                    .foregroundStyle(SippedThemeColor.accentText)
                                    .frame(width: 28)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(event.drinkNameSnapshot)
                                        .font(.headline)
                                        .foregroundStyle(SippedThemeColor.primaryText)
                                    Text(activitySubtitle(event))
                                        .font(.caption)
                                        .foregroundStyle(SippedThemeColor.secondaryText)
                                }
                                Spacer()
                                Text(event.timestamp, format: .relative(presentation: .named))
                                    .font(.caption2)
                                    .foregroundStyle(SippedThemeColor.secondaryText)
                            }
                            .padding(12)
                            .sippedGlassCardStyle(cornerRadius: 14)
                        }
                        .buttonStyle(.plain)
                        .disabled(activityCan(for: event) == nil)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding()
            }
            .sippedScrollableBottomInset()
        }
    }

    @MainActor
    private func refreshRecentActivity() async {
        recentActivity = await TrackingActivityStore.shared.events(
            scope: brandScope,
            preferences: brandPreferencesController.document
        )
    }

    private func activitySubtitle(_ event: TrackingActivityEvent) -> String {
        let brand = brandPreferencesController.document.preference(for: event.brandID)?
            .resolvedDisplayName() ?? "Unknown brand"
        let status = event.statusRaw.flatMap { rawValue in
            WishlistFeatureVisibility.presents(
                statusRawValue: rawValue,
                isEnabled: wishlistFeaturesEnabled
            ) ? " • \(rawValue)" : nil
        } ?? ""
        return "\(event.kind.displayName) • \(brand)\(status)"
    }

    private func activityCan(for event: TrackingActivityEvent) -> Can? {
        guard event.kind != .deleted else { return nil }
        // Activity history has no PersistentIdentifier, so ambiguous legacy routes continue to
        // fail closed while ordinary unique records open through the same identity-aware helper.
        return uniqueTrackingRecord(
            brandID: event.brandID,
            backupID: event.backupID,
            in: cans
        )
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
            .foregroundStyle(SippedThemeColor.accentText)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(SippedThemeColor.elevatedCard.opacity(0.82), in: Capsule())
            .overlay(Capsule().stroke(SippedThemeColor.strongSurfaceStroke, lineWidth: 1))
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

private var sippedLogTrailingToolbarPlacement: ToolbarItemPlacement {
    #if os(iOS)
    .topBarTrailing
    #else
    .primaryAction
    #endif
}

private struct DrinkTimelineEntry: View {
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let can: Can
    let displayDate: Date
    let showsBrand: Bool
    let isFirst: Bool
    let isLast: Bool
    private let verticalCardSpacing: CGFloat = 6

    private var allTags: [Tag] {
        can.editionTags + can.specialTags + can.flavourTags
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                accessibleEntry
            } else {
                HStack(alignment: .center, spacing: 10) {
                    timelineMarker
                    entryCard
                }
            }
        }
        // The row owns its vertical padding so wrapped tags do not change the perceived gap
        // between neighboring cards while still letting each card stop at its natural height.
            .padding(.vertical, verticalCardSpacing)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var accessibleEntry: some View {
        VStack(alignment: .leading, spacing: 8) {
            // The normal timeline reserves a fixed-width date rail and image. At accessibility
            // sizes those fixed columns leave too little room for the drink name and tags, so the
            // same date is promoted to a full-width textual header above the card.
            Label(
                displayDate.formatted(.dateTime.day().month(.wide).year()),
                systemImage: "calendar"
            )
            .font(.headline)
            .foregroundStyle(SippedThemeColor.accentText)

            entryCard
        }
        .accessibilityElement(children: .contain)
    }

    private var timelineMarker: some View {
        ZStack {
            VStack(spacing: 0) {
                // A soft rail keeps the timeline visible even where the active segments are short.
                Rectangle()
                    .fill(SippedThemeColor.surfaceStroke)
                    .frame(width: 4, height: 18)
                Rectangle()
                    .fill(
                        SippedLinearGradient(
                            colors: [
                                SippedThemeColor.accent.opacity(0.92),
                                SippedThemeColor.accent.opacity(0.65)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 4)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .shadow(color: SippedThemeColor.accent.opacity(0.35), radius: 3, y: 0)
            }
            .frame(maxHeight: .infinity)

            dateNode
        }
        .frame(width: 58)
    }

    private var dateNode: some View {
        VStack(spacing: 1) {
            Text(displayDate.formatted(.dateTime.month(.abbreviated)))
                    .font(.caption2.weight(.bold))
                    .textCase(.uppercase)
            Text(displayDate.formatted(.dateTime.day()))
                    .font(.title3.weight(.heavy))
        }
        .foregroundStyle(SippedThemeColor.onAccent)
        .frame(width: 48, height: 48)
        .background(SippedThemeColor.accent, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(SippedThemeColor.background, lineWidth: 3)
        )
        .shadow(color: SippedThemeColor.accent.opacity(0.2), radius: 6, y: 2)
    }

    private var entryCard: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) {
                    photo
                    entryDetails
                }
            } else {
                HStack(alignment: .center, spacing: 12) {
                    photo
                    entryDetails
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(SippedThemeColor.primaryText.opacity(0.08), lineWidth: 1)
        )
    }

    private var entryDetails: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(can.name)
                    .font(.headline)
                    .foregroundStyle(SippedThemeColor.primaryText)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                Spacer(minLength: 8)
            }

            if showsBrand {
                Text(brandDisplayName)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .accessibilityLabel("Brand, \(brandDisplayName)")
            }

            if can.rating > 0 {
                StarRatingDisplay(rating: can.rating, size: 12, spacing: 2)
            }

            tagSummary
        }
    }

    private var photo: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(SippedThemeColor.elevatedCard)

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
                        .foregroundStyle(SippedThemeColor.accentText)
                )
            }
        }
        .frame(width: 76, height: 76)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(SippedThemeColor.surfaceStroke, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var tagSummary: some View {
        if allTags.isEmpty {
            Text("No tags")
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
        } else {
            FlowLayout(spacing: 6, lineSpacing: 6) {
                // Showing every tag keeps the card height tied directly to its real content.
                ForEach(allTags) { tag in
                    Text(tag.name)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .foregroundStyle(SippedThemeColor(tag.kind.tint))
                        .background(SippedThemeColor(tag.kind.tint).opacity(0.14), in: Capsule())
                        .overlay(Capsule().stroke(SippedThemeColor(tag.kind.tint).opacity(0.35), lineWidth: 1))
                }
            }
        }
    }

    private var brandDisplayName: String {
        brandPreferencesController.document.preference(for: can.resolvedBrandID)?
            .resolvedDisplayName() ?? "Unknown brand"
    }
}

private enum TrackingLogCategory: String, CaseIterable, Identifiable {
    case history = "History"
    case ratings = "Ratings"
    case wishlist = "Wishlist"
    case bought = "Bought"
    case favourites = "Favourites"
    case recent = "Recent"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .history: "calendar.badge.clock"
        case .ratings: "star.fill"
        case .wishlist: "bookmark.fill"
        case .bought: "cart.fill"
        case .favourites: "heart.fill"
        case .recent: "clock.arrow.circlepath"
        }
    }
}

private extension TrackingActivityKind {
    var systemImage: String {
        switch self {
        case .created: "plus.circle.fill"
        case .edited: "pencil.circle.fill"
        case .deleted: "trash.circle.fill"
        case .statusChanged: "arrow.triangle.2.circlepath.circle.fill"
        case .ratingChanged: "star.circle.fill"
        case .favouriteChanged: "heart.circle.fill"
        case .noteChanged: "note.text"
        }
    }
}

#Preview {
    @Previewable @State var path: [AppRoute] = []
    DrinkLogView(navigationPath: $path)
        .modelContainer(SippedStoreConfiguration.makePreviewContainer())
        .environmentObject(SipLoggingAnimationCoordinator())
        .environmentObject(BrandPreferencesController(document: .defaultDocument()))
}
