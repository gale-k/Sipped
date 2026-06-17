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
                    ForEach(CanStatus.allCases) { status in
                        Label(status.rawValue, systemImage: status.systemImage).tag(CanStatus?.some(status))
                    }
                }
                .pickerStyle(.segmented)

                // Keep the three tag filters on one row so the stats header uses less vertical space.
                HStack(alignment: .top, spacing: 10) {
                    if !editionNames.isEmpty {
                        Picker("Edition", selection: $selectedEditionName) {
                            Label("Editions", systemImage: "square.grid.2x2.fill").tag(Self.allTagSelection)
                            ForEach(editionNames, id: \.self) { name in
                                Text(name).tag(name)
                            }
                        }
                        .font(.caption)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if !specialNames.isEmpty {
                        Picker("Special", selection: $selectedSpecialName) {
                            Label("Special", systemImage: "square.grid.2x2.fill").tag(Self.allTagSelection)
                            ForEach(specialNames, id: \.self) { name in
                                Text(name).tag(name)
                            }
                        }
                        .font(.caption)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if !flavourNames.isEmpty {
                        Picker("Flavour", selection: $selectedFlavourName) {
                            Label("Flavours", systemImage: "square.grid.2x2.fill").tag(Self.allTagSelection)
                            ForEach(flavourNames, id: \.self) { name in
                                Text(name).tag(name)
                            }
                        }
                        .font(.caption)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    var summaryCard: some View {
        let total = filteredCans.count
        let knownTotal = drankCount + boughtCount + wishlistCount
        let percentComplete = knownTotal > 0 ? Double(drankCount) / Double(knownTotal) * 100.0 : 0.0

        return VStack(spacing: 14) {
            Text("Total cans")
                .font(.caption.weight(.bold))
                .textCase(.uppercase)
                .foregroundStyle(Color.monsterSecondaryText)

            Text("\(total)")
                .font(.system(size: 56, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.monsterGreen)

            // The completion pill only belongs on the unfiltered "All" view, where the percentage
            // describes the whole collection instead of a sliced-up subset.
            if isShowingAllStats && knownTotal > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill")
                    Text(String(format: "%.0f%% complete", percentComplete))
                }
                .font(.callout.weight(.bold))
                .foregroundStyle(.black)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.monsterGreen))
            }

            if selectedStatus == nil {
                HStack(spacing: 10) {
                    SummaryStat(label: "Drank", systemImage: CanStatus.drank.systemImage, count: drankCount, color: .successGreen)
                    SummaryStat(label: "Bought", systemImage: CanStatus.bought.systemImage, count: boughtCount, color: .statOrange)
                    SummaryStat(label: "Wishlist", systemImage: CanStatus.wishlist.systemImage, count: wishlistCount, color: .statYellow)
                }
                .padding(.top, 4)
            }

            // Keep the strongest rating takeaways inside the collection summary so they read as part of the headline stats.
            if topEditionRating != nil || topFlavourRating != nil {
                HStack(alignment: .top, spacing: 12) {
                    if let topEditionRating {
                        TopRatingCard(title: "Top Edition", bucket: topEditionRating, isRecord: true)
                    }
                    if let topFlavourRating {
                        TopRatingCard(title: "Top Flavour", bucket: topFlavourRating, isRecord: true)
                    }
                }
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(Color.monsterCard)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay(
            RoundedRectangle(cornerRadius: 22)
                .stroke(Color.monsterSurfaceStroke, lineWidth: 1)
        )
    }

    var collectionBreakdownCard: some View {
        StatsCard(title: "Collection Breakdown", initiallyCollapsed: true) {
            VStack(spacing: 14) {
                MeasurementStatGrid(items: nutritionAndSpendStats)
                // Tag counts stay grouped with the other collection totals so the section reads as one breakdown.
                HStack(spacing: 10) {
                    SummaryStat(label: "Edition Tags", systemImage: "sparkles", count: editionTagCount, color: .editionTag)
                    SummaryStat(label: "Special Tags", systemImage: "seal.fill", count: specialTagCount, color: .statOrange)
                    SummaryStat(label: "Flavour Tags", systemImage: "tag", count: flavourTagCount, color: .statMint)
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
        .tint(.monsterGreen)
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
                    .foregroundStyle(Color.monsterGreen)
                }
            }
        }
        .tint(.monsterGreen)
        .sippedThemeResponsive()
        #endif
    }

    private var flavourTagCloudHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("Flavour Cloud")
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(Color.monsterPrimaryText)

            Spacer(minLength: 12)

            Button("Done") {
                showingFlavourTagCloudMenu = false
            }
            .font(.headline.weight(.bold))
            .foregroundStyle(Color.monsterGreen)
            .padding(.horizontal, 22)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(
                Capsule()
                    .stroke(Color.monsterOnAccent.opacity(0.24), lineWidth: 1)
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
            .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 14))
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
                        .foregroundStyle(Color.monsterPrimaryText)

                    Text("\(matches.count)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.monsterOnAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.monsterGreen, in: Capsule())

                    Spacer(minLength: 0)
                }

                if matches.isEmpty {
                    Text("No drinks match this flavour in the current source mode.")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.monsterSecondaryText)
                } else {
                    FlavourMatchingCanList(cans: matches)
                }
            }
        } else {
            Text("Tap a flavour to see the matching monsters.")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.monsterSecondaryText)
        }
    }

    var yearReviewSummary: YearReviewSummary {
        let calendar = Calendar.current
        let currentYear = calendar.component(.year, from: .now)
        let allYearDrinks = cans.filter { $0.status == .drank && $0.dateDrank != nil }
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

        let preloadedStats = defaultPreloadedStats
        let liveCansByDate: [Date: [Can]] = preloadedStats == nil
            ? drankCansForStats.reduce(into: [:]) { dict, can in
                guard let date = can.dateDrank else { return }
                dict[calendar.startOfDay(for: date), default: []].append(can)
            }
            : [:]
        let counts = preloadedStats?.calendarCountsByDay ?? liveCansByDate.mapValues { cans in
            Set(cans.map(\.persistentModelID)).count
        }

        let earliestYear = preloadedStats?.calendarEarliestYear
            ?? drankCansForStats.compactMap(\.dateDrank)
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
                                    .foregroundStyle(calendarYear > earliestYear ? Color.monsterGreen : Color.monsterSecondaryText)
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
                                    .foregroundStyle(calendarYear < currentYear ? Color.monsterGreen : Color.monsterSecondaryText)
                            }
                            .disabled(calendarYear >= currentYear)
                            .buttonStyle(.plain)
                        }

                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .trailing, spacing: 4) {
                                Text("")
                                    .font(.caption2)
                                    .frame(height: 14)
                                let weekdayLabels = ["M", "T", "W", "T", "F", "S", "S"]
                                ForEach(weekdayLabels.indices, id: \.self) { index in
                                    Text(weekdayLabels[index])
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Color.monsterSecondaryText)
                                        .frame(width: 12, height: 12)
                                }
                            }

                            ScrollView(.horizontal, showsIndicators: false) {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 4) {
                                        ForEach(weeks.indices, id: \.self) { index in
                                            let week = weeks[index]
                                            Text(monthAxisLabel(for: week.first, previous: index > 0 ? weeks[index - 1].first : nil))
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(Color.monsterSecondaryText)
                                                .frame(width: 12, height: 14, alignment: .leading)
                                        }
                                    }

                                    HStack(alignment: .top, spacing: 4) {
                                        ForEach(weeks.indices, id: \.self) { index in
                                            VStack(spacing: 4) {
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
                                                    RoundedRectangle(cornerRadius: 3)
                                                        .fill(isOutOfRange ? Color.clear : heatmapColor(for: count))
                                                        .overlay(
                                                            RoundedRectangle(cornerRadius: 3)
                                                                // A faint stroke keeps the day cells readable when the fill sits close to the background hue.
                                                                .stroke(isOutOfRange ? Color.clear : Color.monsterPrimaryText.opacity(0.16), lineWidth: 0.7)
                                                        )
                                                        .opacity(isOutOfRange ? 1.0 : cellOpacity)
                                                        .frame(width: 12, height: 12)
                                                        .onTapGesture {
                                                            if count > 0 {
                                                                SippedHaptics.selection()
                                                                calendarSelectedDay = calendarSelectedDay == dayStart ? nil : dayStart
                                                            }
                                                        }
                                                        .popover(isPresented: Binding(
                                                            get: { calendarSelectedDay == dayStart },
                                                            set: { if !$0 { calendarSelectedDay = nil } }
                                                        )) {
                                                            CalendarDayPopover(
                                                                date: dayStart,
                                                                cans: calendarCans(on: dayStart, fallback: liveCansByDate[dayStart] ?? []),
                                                                onSelectCan: { can in
                                                                    calendarSelectedDay = nil
                                                                    navigationPath.append(can)
                                                                }
                                                            )
                                                        }
                                                        .accessibilityLabel("\(day.formatted(date: .abbreviated, time: .omitted)): \(count) unique drink\(count == 1 ? "" : "s")")
                                                }
                                            }
                                            .id(weeks[index].first)
                                        }
                                    }
                                }
                                .padding(.vertical, 4)
                            }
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
                                .foregroundStyle(Color.monsterSecondaryText)
                        }
                        ProgressView(value: Double(row.tried), total: Double(max(row.total, 1)))
                            // Edition completion uses the edition tag accent so progress bars match the active theme.
                            .tint(.editionTag)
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
                .foregroundStyle(Color.statYellow.gradient)
                .cornerRadius(4)
                .opacity(snappedRatingSelection == nil || snappedRatingSelection == bucket.rating ? 1.0 : 0.35)
                .annotation(position: .top, alignment: .center) {
                    if bucket.count > 0 {
                        Text("\(bucket.count)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color.monsterPrimaryText)
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: [1.0, 2.0, 3.0, 4.0, 5.0]) { value in
                    AxisGridLine().foregroundStyle(Color.monsterPrimaryText.opacity(0.08))
                    AxisTick().foregroundStyle(Color.monsterPrimaryText.opacity(0.35))
                    AxisValueLabel {
                        if let v = value.as(Double.self) {
                            Text("\(Int(v))★")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.monsterPrimaryText.opacity(0.86))
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine().foregroundStyle(Color.monsterPrimaryText.opacity(0.08))
                    AxisTick().foregroundStyle(Color.monsterPrimaryText.opacity(0.35))
                    AxisValueLabel()
                        .foregroundStyle(Color.monsterPrimaryText.opacity(0.86))
                        .font(.caption.weight(.semibold))
                }
            }
            .chartXScale(domain: 0.0...5.5)
            .chartYScale(domain: 0.0...maxHistogramCount)
            .chartXSelection(value: $selectedRatingValue)
            .frame(height: 160)
            }

            if ratingHistogram.allSatisfy({ $0.count == 0 }) {
                Text("No rated drinks in current filter.")
                    .font(.subheadline)
                    .foregroundStyle(Color.monsterSecondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            } else if let snapped = snappedRatingSelection {
                CategoryDrinksPopover(
                    title: String(format: "%.1f★", snapped),
                    cans: cans(ratedAt: snapped)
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
