import SwiftUI
import SwiftData
import Charts

extension StatsView {
    // Main stats cards live here so the primary view file only describes screen flow.
    var statsFilters: some View {
        StatsCard(title: "Filters") {
            VStack(spacing: 12) {
                Picker("Status", selection: $selectedStatus) {
                    Label("All", systemImage: "square.grid.2x2.fill").tag(CanStatus?.none)
                    ForEach(WishlistFeatureVisibility.statuses(isEnabled: wishlistFeaturesEnabled)) { status in
                        Label(status.rawValue, systemImage: status.systemImage).tag(CanStatus?.some(status))
                    }
                }
                .pickerStyle(.segmented)

                // Normal text sizes deliberately share one flexible row. Accessibility sizes still
                // reflow vertically so the three complete menu labels remain readable and tappable.
                statsTagFilterLayout {
                    statsTagFilterControls
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stats.filters")
        .overlay(alignment: .topLeading) {
            // The display-link callback marks the first frame whose real filter controls are in the
            // committed hierarchy, which is the audit's interactive boundary.
            StatsRenderedFrameProbe {
                guard !hasPresentedInteractiveFrame else { return }
                // Store the duration before exposing the accessibility marker so an XCUI read
                // cannot observe the marker in the narrow gap between two state publications.
                interactiveFrameMilliseconds = StatsPerformanceTrace.interactiveFrame(
                    transitionID: transitionID
                )
                hasPresentedInteractiveFrame = true
            }
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
        .overlay(alignment: .bottomTrailing) {
            #if DEBUG
            if exposesStatsPerformanceMarkers,
               interactiveFrameMilliseconds != nil {
                Text("Stats interactive")
                    .font(.system(size: 1))
                    .frame(width: 1, height: 1)
                    .opacity(0.01)
                    .accessibilityIdentifier("stats.interactive-frame")
                    .accessibilityValue(performanceAccessibilityValue(
                        interactiveFrameMilliseconds
                    ))
            }
            #endif
        }
    }

    private var statsTagFilterLayout: AnyLayout {
        if dynamicTypeSize.isAccessibilitySize {
            return AnyLayout(VStackLayout(alignment: .center, spacing: 10))
        }
        return AnyLayout(HStackLayout(alignment: .center, spacing: 2))
    }

    private func statsTagFilterMenu(
        title: String,
        systemImage: String,
        options: [String],
        selection: Binding<String>,
        accessibilityIdentifier: String
    ) -> some View {
        Menu {
            Button {
                selection.wrappedValue = Self.allTagSelection
                SippedHaptics.selection()
            } label: {
                statsTagFilterOptionLabel(
                    title,
                    isSelected: selection.wrappedValue == Self.allTagSelection
                )
            }

            ForEach(options, id: \.self) { option in
                Button {
                    selection.wrappedValue = option
                    SippedHaptics.selection()
                } label: {
                    statsTagFilterOptionLabel(
                        option,
                        isSelected: selection.wrappedValue == option
                    )
                }
            }
        } label: {
            // Equal-width centred labels keep the taxonomy row visually balanced. Retaining the
            // compact caption size leaves each complete icon-and-word label room on one line.
            HStack(spacing: 2) {
                Image(systemName: systemImage)
                    .frame(width: 14)
                    .accessibilityHidden(true)
                Text(
                    selection.wrappedValue == Self.allTagSelection
                        ? title
                        : selection.wrappedValue
                )
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .allowsTightening(true)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .font(.caption)
            .frame(maxWidth: .infinity, alignment: .center)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("\(title) filter")
        .accessibilityValue(selection.wrappedValue)
        .accessibilityIdentifier(accessibilityIdentifier)
    }

    @ViewBuilder
    private func statsTagFilterOptionLabel(_ title: String, isSelected: Bool) -> some View {
        if isSelected {
            Label(title, systemImage: "checkmark")
        } else {
            Text(title)
        }
    }

    @ViewBuilder
    private var statsTagFilterControls: some View {
        if !editionNames.isEmpty {
            statsTagFilterMenu(
                title: "Editions",
                systemImage: "sparkles",
                options: editionNames,
                selection: $selectedEditionName,
                accessibilityIdentifier: "stats.filter.edition"
            )
        }

        if !specialNames.isEmpty {
            statsTagFilterMenu(
                title: "Special",
                systemImage: "seal.fill",
                options: specialNames,
                selection: $selectedSpecialName,
                accessibilityIdentifier: "stats.filter.special"
            )
        }

        if !flavourNames.isEmpty {
            statsTagFilterMenu(
                title: "Flavours",
                systemImage: "tag",
                options: flavourNames,
                selection: $selectedFlavourName,
                accessibilityIdentifier: "stats.filter.flavour"
            )
        }
    }

    var summaryCard: some View {
        let total = filteredCans.count
        let knownTotal = drankCount + boughtCount + (wishlistFeaturesEnabled ? wishlistCount : 0)
        // The scope caption follows the same saved identity as the selector and comparison rows.
        let scopeName = BrandScopePresentation.displayName(
            for: brandScope,
            preferences: brandPreferencesController.document
        )

        return VStack(spacing: 14) {
            Text(scopeName)
                .font(.caption.weight(.bold))
                .foregroundStyle(SippedThemeColor.secondaryText)
                .accessibilityLabel("Statistics scope: \(scopeName)")

            Text("Total cans")
                .font(.caption.weight(.bold))
                .textCase(.uppercase)
                .foregroundStyle(SippedThemeColor.secondaryText)

            Text("\(total)")
                .font(.largeTitle.weight(.heavy).monospacedDigit())
                .foregroundStyle(SippedThemeColor.accentText)

            // This headline stays record-based so it remains meaningful for every brand scope.
            if isShowingAllStats && knownTotal > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill")
                    Text("\(drankCount) drank of \(knownTotal) tracked")
                }
                .font(.callout.weight(.bold))
                .foregroundStyle(.black)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Capsule().fill(SippedThemeColor.accent))
            }

            if selectedStatus == nil {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { collectionSummaryItems }
                    VStack(spacing: 10) { collectionSummaryItems }
                }
                .padding(.top, 4)
            }

            // Keep the strongest rating takeaways inside the collection summary so they read as part of the headline stats.
            if topEditionRating != nil || topFlavourRating != nil {
                // Like the filters, regular text keeps both highlights in one flexible row while
                // accessibility text receives full-width cards in reading order.
                topRatingLayout {
                    topRatingItems
                }
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(SippedThemeColor.card)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay(
            RoundedRectangle(cornerRadius: 22)
                .stroke(SippedThemeColor.surfaceStroke, lineWidth: 1)
        )
    }

    private var topRatingLayout: AnyLayout {
        if dynamicTypeSize.isAccessibilitySize {
            return AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
        }
        return AnyLayout(HStackLayout(alignment: .top, spacing: 8))
    }

    @ViewBuilder
    private var collectionSummaryItems: some View {
        SummaryStat(label: "Drank", systemImage: CanStatus.drank.systemImage, count: drankCount, color: .success)
        SummaryStat(label: "Bought", systemImage: CanStatus.bought.systemImage, count: boughtCount, color: .warning)
        if wishlistFeaturesEnabled {
            SummaryStat(label: "Wishlist", systemImage: CanStatus.wishlist.systemImage, count: wishlistCount, color: .rating)
        }
    }

    @ViewBuilder
    private var topRatingItems: some View {
        if let topEditionRating {
            TopRatingCard(title: "Top Edition", bucket: topEditionRating, isRecord: true)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("stats.top-rating.edition")
        }
        if let topFlavourRating {
            TopRatingCard(title: "Top Flavour", bucket: topFlavourRating, isRecord: true)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("stats.top-rating.flavour")
        }
    }

    var collectionBreakdownCard: some View {
        StatsCard(title: "Collection Breakdown", initiallyCollapsed: true) {
            VStack(spacing: 14) {
                MeasurementStatGrid(items: nutritionAndSpendStats)
                // Tag counts stay grouped with the other collection totals so the section reads as one breakdown.
                HStack(spacing: 10) {
                    SummaryStat(label: "Edition Tags", systemImage: "sparkles", count: editionTagCount, color: .editionTag)
                    SummaryStat(label: "Special Tags", systemImage: "seal.fill", count: specialTagCount, color: .warning)
                    SummaryStat(label: "Flavour Tags", systemImage: "tag", count: flavourTagCount, color: .success)
                }
            }
        }
    }

    var flavourTagCloudMenu: some View {
        #if os(iOS)
        ZStack {
            SippedThemeBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    flavourTagCloudHeader
                    flavourTagCloudControls
                    flavourTagCloudMatchesSection
                }
                .padding()
            }
            .sippedScrollableBottomInset()
        }
        .sippedThemeTint()
        .sippedThemeResponsive()
        #else
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    flavourTagCloudControls
                    flavourTagCloudMatchesSection
                }
                .padding()
            }
            .frame(minWidth: 320, idealWidth: 390, maxWidth: 430)
            .sippedScrollableBottomInset()
            .sippedScreenBackground()
            .navigationTitle("Flavour Cloud")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        showingFlavourTagCloudMenu = false
                    }
                    .foregroundStyle(SippedThemeColor.accentText)
                }
            }
        }
        .sippedThemeTint()
        .sippedThemeResponsive()
        #endif
    }

    private var flavourTagCloudHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("Flavour Cloud")
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(SippedThemeColor.primaryText)

            Spacer(minLength: 12)

            Button("Done") {
                showingFlavourTagCloudMenu = false
            }
            .font(.headline.weight(.bold))
            .foregroundStyle(SippedThemeColor.accentText)
            .padding(.horizontal, 22)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(
                Capsule()
                    .stroke(SippedThemeColor.onAccent.opacity(0.24), lineWidth: 1)
            )
        }
        .padding(.top, 8)
    }

    private var flavourTagCloudControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Flavour tag source", selection: $selectedFlavourTagCloudMode) {
                ForEach(FlavourTagCloudMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Picker("Cloud style", selection: selectedFlavourTagCloudDisplayStyle) {
                ForEach(FlavourTagCloudDisplayStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
            .pickerStyle(.segmented)

            FlavourTagCloudView(
                items: flavourTagCloudItems,
                emptyMessage: selectedFlavourTagCloudMode.emptyMessage,
                selectedTagName: selectedFlavourName == Self.allTagSelection ? nil : selectedFlavourName,
                displayStyle: selectedFlavourTagCloudDisplayStyle.wrappedValue,
                maxItems: selectedFlavourTagCloudDisplayStyle.wrappedValue == .wordCloud ? 36 : 28,
                onSelect: selectFlavourFromCloud
            )
            .padding(14)
            .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 14))
        }
    }

    @ViewBuilder
    private var flavourTagCloudMatchesSection: some View {
        if selectedFlavourName != Self.allTagSelection {
            let matches = selectedFlavourTagCloudMatches

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text(selectedFlavourName)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(SippedThemeColor.primaryText)

                    Text("\(matches.count)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(SippedThemeColor.onAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(SippedThemeColor.accent, in: Capsule())

                    Spacer(minLength: 0)
                }

                if matches.isEmpty {
                    Text("No drinks match this flavour in the current source mode.")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                } else {
                    FlavourMatchingCanList(cans: matches)
                }
            }
        } else {
            Text("Tap a flavour to see the matching drinks.")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(SippedThemeColor.secondaryText)
        }
    }

    var selectedStatusBucket: StatusBucket? {
        guard let selectedStatusAngle else { return nil }
        var cumulative = 0
        for bucket in statusBreakdown {
            cumulative += bucket.count
            if selectedStatusAngle <= cumulative { return bucket }
        }
        return nil
    }

    var drinkingCalendarCard: some View {
        let calendar = Calendar.current
        let currentYear = calendar.component(.year, from: .now)
        let today = calendar.startOfDay(for: .now)

        let yearStart = calendar.date(from: DateComponents(year: calendarYear, month: 1, day: 1)) ?? today
        let yearEnd = calendarYear >= currentYear
            ? today
            : (calendar.date(from: DateComponents(year: calendarYear, month: 12, day: 31)) ?? today)

        // Snap back to Monday so every column is Mon→Sun
        let weekday = calendar.component(.weekday, from: yearStart)
        let offsetToMonday = -((weekday - 2 + 7) % 7)
        let start = calendar.date(byAdding: .day, value: offsetToMonday, to: yearStart) ?? yearStart
        let totalDays = max((calendar.dateComponents([.day], from: start, to: yearEnd).day ?? 364) + 1, 1)
        let days = (0..<totalDays).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        let weeks = stride(from: 0, to: days.count, by: 7).map { startIndex in
            Array(days[startIndex..<min(startIndex + 7, days.count)])
        }
        // We treat the final week as the "latest month" anchor because the strip is ordered
        // chronologically, so scrolling to the trailing edge reveals the newest data first.
        let latestWeekID = weeks.last?.first
        let calendarCellSize: CGFloat = 12
        let calendarRowSpacing: CGFloat = 4
        let calendarMonthHeaderHeight: CGFloat = 14
        let calendarGridHeight = (calendarCellSize * 7) + (calendarRowSpacing * 6)
        let calendarContentHeight = calendarMonthHeaderHeight
            + calendarRowSpacing
            + calendarGridHeight

        let liveCansByDate = drankCansForStats.reduce(into: [Date: [Can]]()) { dict, can in
            guard let date = can.dateDrank else { return }
            dict[calendar.startOfDay(for: date), default: []].append(can)
        }
        let counts = liveCansByDate.mapValues { cans in
            Set(cans.map(\.persistentModelID)).count
        }

        let earliestYear = drankCansForStats.compactMap(\.dateDrank)
            .map { calendar.component(.year, from: $0) }
            .min()
            ?? currentYear

        return StatsCard(title: "Sip Happens Calendar") {
            ScrollViewReader { proxy in
                StatsRevealProgress(duration: 0.8) { revealProgress in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Button {
                                calendarSelectedDay = nil
                                calendarYear -= 1
                            } label: {
                                Image(systemName: "chevron.left")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(calendarYear > earliestYear ? SippedThemeColor.accent : SippedThemeColor.secondaryText)
                            }
                            .disabled(calendarYear <= earliestYear)
                            .buttonStyle(.plain)

                            Spacer()

                            Text(verbatim: String(calendarYear))
                                .font(.subheadline.weight(.bold))

                            Spacer()

                            Button {
                                calendarSelectedDay = nil
                                calendarYear += 1
                            } label: {
                                Image(systemName: "chevron.right")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(calendarYear < currentYear ? SippedThemeColor.accent : SippedThemeColor.secondaryText)
                            }
                            .disabled(calendarYear >= currentYear)
                            .buttonStyle(.plain)
                        }

                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .trailing, spacing: calendarRowSpacing) {
                                Text("")
                                    .font(.caption2)
                                    .frame(
                                        width: calendarCellSize,
                                        height: calendarMonthHeaderHeight
                                    )
                                let weekdayLabels = ["M", "T", "W", "T", "F", "S", "S"]
                                ForEach(weekdayLabels.indices, id: \.self) { index in
                                    Text(weekdayLabels[index])
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(SippedThemeColor.secondaryText)
                                        .frame(width: calendarCellSize, height: calendarCellSize)
                                }
                            }

                            ScrollView(.horizontal, showsIndicators: false) {
                                VStack(alignment: .leading, spacing: calendarRowSpacing) {
                                    // Horizontal lazy stacks construct only the visible weeks. The
                                    // previous eager HStacks built roughly 53 columns and 371 day
                                    // buttons during the Stats transition even when they were offscreen.
                                    LazyHStack(spacing: calendarRowSpacing) {
                                        ForEach(weeks.indices, id: \.self) { index in
                                            let week = weeks[index]
                                            Text(monthAxisLabel(for: week.first, previous: index > 0 ? weeks[index - 1].first : nil))
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(SippedThemeColor.secondaryText)
                                                .frame(
                                                    width: calendarCellSize,
                                                    height: calendarMonthHeaderHeight,
                                                    alignment: .leading
                                                )
                                        }
                                    }
                                    // A lazy stack accepts the horizontal ScrollView's flexible
                                    // cross-axis proposal unless constrained. Giving the month row
                                    // its real height prevents it from pushing the day grid down by
                                    // three weekday rows on iPhone.
                                    .frame(height: calendarMonthHeaderHeight, alignment: .top)

                                    LazyHStack(alignment: .top, spacing: calendarRowSpacing) {
                                        ForEach(weeks.indices, id: \.self) { index in
                                            VStack(spacing: calendarRowSpacing) {
                                                ForEach(Array(weeks[index].enumerated()), id: \.element) { dayIndex, day in
                                                    let dayStart = calendar.startOfDay(for: day)
                                                    let count = counts[dayStart, default: 0]
                                                    let isOutOfRange = dayStart < yearStart || dayStart > today
                                                    let cellOpacity = heatmapCellOpacity(
                                                        weekIndex: index,
                                                        dayIndex: dayIndex,
                                                        totalCells: days.count,
                                                        progress: revealProgress
                                                    )
                                                    let drinkCountLabel = count == 1 ? "drink" : "drinks"
                                                    let accessibilityLabel = "\(day.formatted(date: .abbreviated, time: .omitted)): \(count) unique \(drinkCountLabel)"
                                                    Button {
                                                        if count > 0 {
                                                            SippedHaptics.selection()
                                                            calendarSelectedDay = calendarSelectedDay == dayStart ? nil : dayStart
                                                        }
                                                    } label: {
                                                        RoundedRectangle(cornerRadius: 3)
                                                            .fill(
                                                                heatmapColor(for: count)
                                                                    .opacity(isOutOfRange ? 0 : 1)
                                                            )
                                                            .overlay(
                                                                RoundedRectangle(cornerRadius: 3)
                                                                    // A faint stroke keeps the day cells readable when the fill sits close to the background hue.
                                                                    .stroke(
                                                                        SippedThemeColor.primaryText.opacity(isOutOfRange ? 0 : 0.16),
                                                                        lineWidth: 0.7
                                                                    )
                                                            )
                                                            .opacity(isOutOfRange ? 1.0 : cellOpacity)
                                                            .frame(
                                                                width: calendarCellSize,
                                                                height: calendarCellSize
                                                            )
                                                    }
                                                        .buttonStyle(.plain)
                                                        .disabled(isOutOfRange || count == 0)
                                                        .accessibilityHidden(isOutOfRange || count == 0)
                                                        .accessibilityLabel(accessibilityLabel)
                                                        .accessibilityHint("Opens the drinks logged on this date.")
                                                        .popover(isPresented: Binding(
                                                            get: { calendarSelectedDay == dayStart },
                                                            set: { if !$0 { calendarSelectedDay = nil } }
                                                        )) {
                                                            CalendarDayPopover(
                                                                date: dayStart,
                                                                cans: liveCansByDate[dayStart] ?? [],
                                                                onSelectCan: { can in
                                                                    calendarSelectedDay = nil
                                                                    openTrackedDrink(can)
                                                                }
                                                            )
                                                        }
                                                }
                                            }
                                            .id(weeks[index].first)
                                        }
                                    }
                                    .frame(height: calendarGridHeight, alignment: .top)
                                }
                            }
                            // The weekday key and scrollable calendar now share exactly the same
                            // 14 + 4 + 108 point geometry, keeping all seven rows aligned and visible.
                            .frame(height: calendarContentHeight, alignment: .top)
                        }
                    }
                    .onAppear {
                        scrollToLatestCalendarWeek(proxy, latestWeekID: latestWeekID)
                    }
                    .onChange(of: latestWeekID) { _, _ in
                        scrollToLatestCalendarWeek(proxy, latestWeekID: latestWeekID)
                    }
                }
            }
        }
    }

    var editionCompletionCard: some View {
        StatsCard(title: "Edition Completion") {
            VStack(spacing: 10) {
                ForEach(editionCompletionRows) { row in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(row.name)
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("\(row.tried) / \(row.total)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(SippedThemeColor.secondaryText)
                        }
                        ProgressView(value: Double(row.tried), total: Double(max(row.total, 1)))
                            // Edition completion uses the edition tag accent so progress bars match the active theme.
                            .sippedThemeTint(.editionTag)
                    }
                }
            }
        }
    }

    var ratingHistogramCard: some View {
        let maxHistogramCount = Double(max(ratingHistogram.map(\.count).max() ?? 1, 1))

        return StatsCard(title: "Rating Breakdown") {
            StatsRevealProgress { revealProgress in
            Chart(ratingHistogram) { bucket in
                BarMark(
                    x: .value("Rating", bucket.rating),
                    y: .value("Count", animatedChartValue(bucket.count == 0 ? 0.2 : Double(bucket.count), progress: revealProgress)),
                    width: .fixed(22)
                )
                .foregroundStyle(SippedThemeColor.rating.gradient)
                .cornerRadius(4)
                .opacity(snappedRatingSelection == nil || snappedRatingSelection == bucket.rating ? 1.0 : 0.35)
                .annotation(position: .top, alignment: .center) {
                    if bucket.count > 0 {
                        Text("\(bucket.count)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(SippedThemeColor.primaryText)
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: [1.0, 2.0, 3.0, 4.0, 5.0]) { value in
                    AxisGridLine().foregroundStyle(SippedThemeColor.primaryText.opacity(0.08))
                    AxisTick().foregroundStyle(SippedThemeColor.primaryText.opacity(0.35))
                    AxisValueLabel {
                        if let v = value.as(Double.self) {
                            Text("\(Int(v))★")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(SippedThemeColor.primaryText.opacity(0.86))
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine().foregroundStyle(SippedThemeColor.primaryText.opacity(0.08))
                    AxisTick().foregroundStyle(SippedThemeColor.primaryText.opacity(0.35))
                    AxisValueLabel()
                        .foregroundStyle(SippedThemeColor.primaryText.opacity(0.86))
                        .font(.caption.weight(.semibold))
                }
            }
            .chartXScale(domain: 0.0...5.5)
            .chartYScale(domain: 0.0...maxHistogramCount)
            .chartXSelection(value: $selectedRatingValue)
            .sippedPhoneChartTapSelection(.x)
            .accessibilityIdentifier("stats.rating-histogram-chart")
            .frame(height: 160)
            }

            if ratingHistogram.allSatisfy({ $0.count == 0 }) {
                Text("No rated drinks in current filter.")
                    .font(.subheadline)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            } else if let snapped = snappedRatingSelection {
                CategoryDrinksPopover(
                    title: String(format: "%.1f★", snapped),
                    cans: cans(ratedAt: snapped),
                    openDrink: openTrackedDrink
                )
            }
        }
    }

    private func scrollToLatestCalendarWeek(_ proxy: ScrollViewProxy, latestWeekID: Date?) {
        guard let latestWeekID else { return }
        // Jump after layout has a chance to settle so the rightmost week is actually visible.
        DispatchQueue.main.async {
            proxy.scrollTo(latestWeekID, anchor: .trailing)
        }
    }
}
