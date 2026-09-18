import SwiftUI
import SwiftData
import Charts

extension StatsView {
    // Filters stay visible below the overview. The active selection is also repeated beside the
    // headline total so returning from a detail view never makes a filtered number look global.
    var statsFilterDescription: String {
        ([selectedStatus?.rawValue ?? "All statuses"] + [
            selectedEditionName == Self.allTagSelection ? nil : "Edition: \(selectedEditionName)",
            selectedSpecialName == Self.allTagSelection ? nil : "Special: \(selectedSpecialName)",
            selectedFlavourName == Self.allTagSelection ? nil : "Flavour: \(selectedFlavourName)"
        ].compactMap { $0 }).joined(separator: " · ")
    }

    var hasStatsFilters: Bool {
        selectedStatus != nil || selectedEditionName != Self.allTagSelection
            || selectedSpecialName != Self.allTagSelection || selectedFlavourName != Self.allTagSelection
    }

    var statsFilters: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Filters")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.secondaryText)
                Spacer()
                if hasStatsFilters {
                    Button("Reset", action: resetStatsFilters)
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("stats.filters.reset")
                }
            }
            if dynamicTypeSize.isAccessibilitySize {
                // A menu preserves complete status names when a segmented control cannot fit them.
                statsStatusPicker.pickerStyle(.menu)
            } else {
                statsStatusPicker.pickerStyle(.segmented)
            }
            statsTagFilterLayout { statsTagFilterControls }
        }
        .padding(SippedPrimaryContentLayout.cardPadding)
        .sippedPrimaryCardStyle()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stats.filters")
    }

    private var statsStatusPicker: some View {
        Picker("Status", selection: $selectedStatus) {
            Label("All", systemImage: "square.grid.2x2.fill").tag(CanStatus?.none)
            ForEach(WishlistFeatureVisibility.statuses(isEnabled: wishlistFeaturesEnabled)) { status in
                Label(status.rawValue, systemImage: status.systemImage).tag(CanStatus?.some(status))
            }
        }
        .accessibilityIdentifier("stats.filter.status")
    }

    private func resetStatsFilters() {
        // Reset only membership filters; preserve range, scope and independent chart selections.
        selectedStatus = nil
        selectedEditionName = Self.allTagSelection
        selectedSpecialName = Self.allTagSelection
        selectedFlavourName = Self.allTagSelection
    }

    private var statsTagFilterLayout: AnyLayout {
        // Selected taxonomy values can contain a long brand-qualified name. Give them full-width
        // wrapping rows instead of shrinking the distinguishing part into an equal-width third.
        if dynamicTypeSize.isAccessibilitySize || selectedEditionName != Self.allTagSelection
            || selectedSpecialName != Self.allTagSelection || selectedFlavourName != Self.allTagSelection {
            return AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
        }
        return AnyLayout(HStackLayout(alignment: .center, spacing: 6))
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
            // Unselected menus share a compact row; selected values wrap in the full-width layout.
            HStack(spacing: 6) {
                // Let the symbol take its scaled intrinsic width; a fixed 14-point frame makes
                // accessibility-sized symbols draw across the adjacent taxonomy label.
                Image(systemName: systemImage)
                    .accessibilityHidden(true)
                Text(
                    selection.wrappedValue == Self.allTagSelection
                        ? title
                        : "\(title): \(selection.wrappedValue)"
                )
                .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .font(.caption)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .center)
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
        let scopeName = BrandScopePresentation.displayName(
            for: brandScope, preferences: brandPreferencesController.document
        )
        return VStack(alignment: .leading, spacing: 12) {
            Text(scopeName)
                .font(.headline)
                .foregroundStyle(SippedThemeColor.primaryText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("Statistics scope: \(scopeName)")
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(total)")
                    .font(.largeTitle.weight(.bold).monospacedDigit())
                    .foregroundStyle(SippedThemeColor.accentText)
                Text("Total cans")
                    .font(.subheadline)
                    .foregroundStyle(SippedThemeColor.secondaryText)
            }
            Text("All time · \(statsFilterDescription)")
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            if selectedStatus == nil {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { collectionSummaryItems }
                    VStack(spacing: 10) { collectionSummaryItems }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(SippedPrimaryContentLayout.cardPadding)
        .sippedPrimaryCardStyle()
        .accessibilityIdentifier("stats.summary")
    }

    var ratingHighlights: some View {
        // Highlights remain independent lazy content instead of making the initial overview tall.
        topRatingLayout { topRatingItems }
    }

    var filteredStatsEmptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("No matching cans")
                .font(.headline)
                .foregroundStyle(SippedThemeColor.primaryText)
            Text("Try a different status or tag, or reset your filters to see the whole collection.")
                .font(.subheadline)
                .foregroundStyle(SippedThemeColor.secondaryText)
            Button("Reset filters", action: resetStatsFilters)
                .frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(SippedPrimaryContentLayout.cardPadding)
        .sippedPrimaryCardStyle()
        .accessibilityIdentifier("stats.filtered-empty")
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
        let projections = currentStatsSnapshot?.calendarProjections ?? [:]
        let availableYears = projections.keys.sorted()
        let currentYear = availableYears.last ?? calendarYear
        // A filter can remove the only record from the selected historical year. Fall back to the
        // newest valid projection without mutating state during view construction.
        let projection = projections[calendarYear] ?? projections[currentYear]
        let displayedYear = projection?.year ?? currentYear
        let displayedYearIndex = availableYears.firstIndex(of: displayedYear)
        let calendarCellSize: CGFloat = 12
        let calendarRowSpacing: CGFloat = 4
        let calendarMonthHeaderHeight: CGFloat = 14
        let calendarGridHeight = (calendarCellSize * 7) + (calendarRowSpacing * 6)
        let calendarContentHeight = calendarMonthHeaderHeight
            + calendarRowSpacing
            + calendarGridHeight
        let liveCansByID = Dictionary(
            uniqueKeysWithValues: drankCansForStats.map { ($0.persistentModelID, $0) }
        )
        let selectedCalendarDay: StatsCalendarDay? = {
            guard let selectedDate = calendarSelectedDay, let projection else { return nil }
            return projection.weeks.lazy
                .flatMap(\.days)
                .first { $0.date == selectedDate }
        }()

        return StatsCard(title: "Sip Happens Calendar") {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Button {
                        calendarSelectedDay = nil
                        if let displayedYearIndex, displayedYearIndex > availableYears.startIndex {
                            calendarYear = availableYears[displayedYearIndex - 1]
                        }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(
                                displayedYearIndex.map { $0 > availableYears.startIndex } == true
                                    ? SippedThemeColor.accent
                                    : SippedThemeColor.secondaryText
                            )
                    }
                    .disabled(displayedYearIndex.map { $0 == availableYears.startIndex } ?? true)
                    .buttonStyle(.plain)

                    Spacer()

                    Text(verbatim: String(displayedYear))
                        .font(.subheadline.weight(.bold))

                    Spacer()

                    Button {
                        calendarSelectedDay = nil
                        if let displayedYearIndex,
                           displayedYearIndex < availableYears.index(before: availableYears.endIndex) {
                            calendarYear = availableYears[displayedYearIndex + 1]
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(
                                displayedYearIndex.map { $0 < availableYears.count - 1 } == true
                                    ? SippedThemeColor.accent
                                    : SippedThemeColor.secondaryText
                            )
                    }
                    .disabled(displayedYearIndex.map { $0 == availableYears.count - 1 } ?? true)
                    .buttonStyle(.plain)
                }

                if let projection {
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
                                // Horizontal lazy stacks construct only the visible weeks. Calendar
                                // dates and membership are already prepared by the value calculator.
                                LazyHStack(spacing: calendarRowSpacing) {
                                    ForEach(projection.weeks.indices, id: \.self) { index in
                                        let week = projection.weeks[index]
                                        let previousDate = index > 0
                                            ? projection.weeks[index - 1].days.first?.date
                                            : nil
                                        Text(monthAxisLabel(
                                            for: week.days.first?.date,
                                            previous: previousDate
                                        ))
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
                                // cross-axis proposal unless constrained.
                                .frame(height: calendarMonthHeaderHeight, alignment: .top)

                                LazyHStack(alignment: .top, spacing: calendarRowSpacing) {
                                    ForEach(projection.weeks) { week in
                                        VStack(spacing: calendarRowSpacing) {
                                            ForEach(week.days) { day in
                                                let isOutOfRange = day.date < projection.yearStart
                                                    || day.date > projection.latestVisibleDay
                                                let drinkCountLabel = day.count == 1 ? "drink" : "drinks"
                                                let accessibilityLabel = "\(day.date.formatted(date: .abbreviated, time: .omitted)): \(day.count) unique \(drinkCountLabel)"
                                                Button {
                                                    if day.count > 0 {
                                                        SippedHaptics.selection()
                                                        calendarSelectedDay = calendarSelectedDay == day.date
                                                            ? nil
                                                            : day.date
                                                    }
                                                } label: {
                                                    RoundedRectangle(cornerRadius: 3)
                                                        .fill(
                                                            heatmapColor(for: day.count)
                                                                .opacity(isOutOfRange ? 0 : 1)
                                                        )
                                                        .overlay(
                                                            RoundedRectangle(cornerRadius: 3)
                                                                .stroke(
                                                                    SippedThemeColor.primaryText.opacity(
                                                                        isOutOfRange ? 0 : 0.16
                                                                    ),
                                                                    lineWidth: 0.7
                                                                )
                                                        )
                                                        .frame(
                                                            width: calendarCellSize,
                                                            height: calendarCellSize
                                                        )
                                                }
                                                .buttonStyle(.plain)
                                                .disabled(isOutOfRange || day.count == 0)
                                                .accessibilityHidden(isOutOfRange || day.count == 0)
                                                .accessibilityLabel(accessibilityLabel)
                                                .accessibilityHint("Opens the drinks logged on this date.")
                                            }
                                        }
                                        .id(week.id)
                                    }
                                }
                                .frame(height: calendarGridHeight, alignment: .top)
                            }
                        }
                        // The system starts at the trailing edge without a post-layout scrollTo
                        // mutation, so the newest week is visible without disturbing vertical scroll.
                        .defaultScrollAnchor(.trailing)
                        .id(displayedYear)
                        .frame(height: calendarContentHeight, alignment: .top)
                    }
                } else {
                    // This path is transient only while a replacement snapshot publishes. Reserve
                    // the grid's exact height so filter changes cannot move the vertical content.
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .frame(height: calendarContentHeight)
                        .accessibilityLabel("Preparing calendar")
                }
            }
        }
        // A single stable presenter survives LazyHStack recycling and avoids hundreds of competing
        // presentation modifiers. The selected date still comes from the exact tapped heatmap cell.
        .popover(isPresented: Binding(
            get: { selectedCalendarDay != nil },
            set: { if !$0 { calendarSelectedDay = nil } }
        )) {
            if let selectedCalendarDay {
                CalendarDayPopover(
                    date: selectedCalendarDay.date,
                    cans: selectedCalendarDay.canIDs.compactMap { liveCansByID[$0] },
                    onSelectCan: { can in
                        // openTrackedDrink owns the popover-to-stack handoff so dismissal and the
                        // route/theme mutation cannot compete inside the same SwiftUI transaction.
                        openTrackedDrink(can)
                    }
                )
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

}
