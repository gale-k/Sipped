import SwiftUI
import SwiftData
import Charts

extension StatsView {
    // Silly stats are a separate section with their own chart interactions and share-card helpers.
    var sillyRatingBreakdownCard: some View {
        let maxBreakdownCount = Double(max(sillyRatingComparison.map(\.count).max() ?? 1, 1))

        return StatsCard(title: "Rating Breakdown") {
            StatsRevealProgress { revealProgress in
            Chart(sillyRatingComparison) { bucket in
                BarMark(
                    x: .value("Rating", bucket.ratingLabel),
                    y: .value("Count", animatedChartValue(bucket.count == 0 ? 0.2 : Double(bucket.count), progress: revealProgress)),
                    width: .fixed(12)
                )
                .foregroundStyle(by: .value("Series", bucket.series))
                .position(by: .value("Series", bucket.series))
                .cornerRadius(3)
                .opacity(sillyRatingBreakdownOpacity(for: bucket))
            }
            .chartForegroundStyleScale([
                "Rating": Color.statYellow,
                "Silly Avg": Color.monsterGreen
            ])
            .chartXAxis {
                AxisMarks(values: ["1.0★", "2.0★", "3.0★", "4.0★", "5.0★"]) { value in
                    AxisGridLine().foregroundStyle(Color.monsterPrimaryText.opacity(0.08))
                    AxisTick().foregroundStyle(Color.monsterPrimaryText.opacity(0.35))
                    AxisValueLabel {
                        if let label = value.as(String.self) {
                            Text(label.replacingOccurrences(of: ".0", with: ""))
                                .font(.caption)
                                .foregroundStyle(Color.monsterPrimaryText.opacity(0.75))
                        }
                    }
                }
            }
            .chartXScale(domain: Self.ratingBreakdownValues.map { String(format: "%.1f★", $0) })
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine().foregroundStyle(Color.monsterPrimaryText.opacity(0.08))
                    AxisTick().foregroundStyle(Color.monsterPrimaryText.opacity(0.35))
                    AxisValueLabel()
                        .foregroundStyle(Color.monsterPrimaryText.opacity(0.75))
                        .font(.caption)
                }
            }
            .chartLegend(position: .bottom, alignment: .center)
            .chartYScale(domain: 0.0...maxBreakdownCount)
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    Rectangle()
                        .fill(Color.clear)
                        .contentShape(Rectangle())
                        .gesture(
                            SpatialTapGesture()
                                .onEnded { value in
                                    updateSelectedSillyRatingLabel(at: value.location, proxy: proxy, geometry: geometry)
                                }
                        )
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let location):
                                updateSelectedSillyRatingLabel(at: location, proxy: proxy, geometry: geometry)
                            case .ended:
                                selectedSillyRatingLabel = nil
                            }
                        }
                }
            }
            .frame(height: 160)
            }

            if let selectedSillyRatingBreakdown {
                SillyRatingBreakdownPopover(details: selectedSillyRatingBreakdown)
            }
        }
    }

    var sillyStatsPage: some View {
        ScrollView {
            sillyStatsContent
                .padding()
                .frame(maxWidth: .infinity)
        }
        .sippedScrollableBottomInset()
        .sippedScreenBackground()
        .navigationTitle("Silly Stats")
        .sippedInlineNavigationTitle()
        .sippedNavBarStyle()
        .tint(.monsterGreen)
        .sippedThemeResponsive()
        .onAppear {
            // Reset the award reveal each time the page is opened so the grid gently wakes up again.
            didAnimateSillyAwards = false
        }
    }

    @ViewBuilder
    var sillyStatsContent: some View {
        if sillyRatedCans.isEmpty {
            StatsCard(title: "Silly Stats") {
                Text("No silly ratings yet. Add taste, design, chaos, or emotional attachment ratings to unlock this section.")
                    .font(.subheadline)
                    .foregroundStyle(Color.monsterSecondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
            }
        } else {
            LazyVStack(alignment: .leading, spacing: 18) {
                StatsCard(title: "Silly Awards") {
                    VStack(alignment: .leading, spacing: 12) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                SillyHighlightCategoryChip(
                                    category: nil,
                                    count: sillyHighlights.count,
                                    isSelected: selectedSillyHighlightCategory == nil
                                ) {
                                    selectedSillyHighlightCategory = nil
                                }

                                ForEach(sillyHighlightCategories) { category in
                                    SillyHighlightCategoryChip(
                                        category: category,
                                        count: sillyHighlights.filter { $0.categories.contains(category) }.count,
                                        isSelected: selectedSillyHighlightCategory == category
                                    ) {
                                        selectedSillyHighlightCategory = category
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }

                        HStack {
                            Text("\(visibleSillyHighlights.count) award\(visibleSillyHighlights.count == 1 ? "" : "s")")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.monsterSecondaryText)

                            Spacer()

                            if let image = sillyAwardsImage(highlights: shareableSillyHighlights, category: selectedSillyHighlightCategory) {
                                ShareLink(
                                    item: image,
                                    preview: SharePreview("Silly Awards", image: image)
                                ) {
                                    Label("Share this nonsense", systemImage: "square.and.arrow.up")
                                        .labelStyle(.titleAndIcon)
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.monsterGreen)
                            }
                        }

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 10)], spacing: 10) {
                            ForEach(Array(visibleSillyHighlights.enumerated()), id: \.element.id) { index, highlight in
                                SillyHighlightCard(
                                    highlight: highlight,
                                    isSelected: selectedSillyHighlightID == highlight.id,
                                    appearDelay: Double(index) * 0.035,
                                    animateIn: didAnimateSillyAwards
                                ) {
                                    SippedHaptics.selection()
                                    selectedSillyHighlightID = selectedSillyHighlightID == highlight.id ? nil : highlight.id
                                }
                            }
                        }
                    }

                    if let selectedSillyHighlight {
                        SillyHighlightInfoPanel(highlight: selectedSillyHighlight)
                    } else {
                        Text("Click an award to see how to unlock it or why it was chosen.")
                            .font(.caption)
                            .foregroundStyle(Color.monsterSecondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                    }
                }
                .onAppear {
                    guard !didAnimateSillyAwards else { return }
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                        didAnimateSillyAwards = true
                    }
                }

                sillyRatingBreakdownCard
                ratingVsSillyAverageCard
                sillyTopChartsCard
                tasteVsChaosCard
                editionSillyAveragesCard
                sillyScorecardCard
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    var sillyTopChartsCard: some View {
        if !topSillyAverageRows.isEmpty || !topCanDesignRows.isEmpty {
            StatsCard(title: "Silly Charts") {
                VStack(alignment: .leading, spacing: 18) {
                    if !topSillyAverageRows.isEmpty {
                        sillyBarChart(
                            title: "Top 5 by Average Silly Score",
                            rows: topSillyAverageRows,
                            color: .monsterGreen
                        )
                    }

                    if !topCanDesignRows.isEmpty {
                        sillyBarChart(
                            title: "Top 5 by Can Design",
                            rows: topCanDesignRows,
                            color: .flavourTag
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder
    var tasteVsChaosCard: some View {
        if !sillyScatterRows.isEmpty {
            StatsCard(title: "Taste vs Chaos") {
                VStack(alignment: .leading, spacing: 10) {
                    Chart(sillyScatterRows) { point in
                        PointMark(
                            x: .value("Taste", point.taste),
                            y: .value("Chaos", point.chaos)
                        )
                        .foregroundStyle(by: .value("Buy Again", point.buyAgainLabel))
                        .symbolSize(selectedSillyScatterPoint?.id == point.id ? 140 : 80)
                        .opacity(selectedSillyScatterPoint == nil || selectedSillyScatterPoint?.id == point.id ? 1.0 : 0.3)

                        if selectedSillyScatterPoint?.id == point.id {
                            RuleMark(
                                x: .value("Selected Taste", point.taste),
                                yStart: .value("Chaos Start", 0),
                                yEnd: .value("Chaos End", point.chaos)
                            )
                            .foregroundStyle(Color.monsterPrimaryText.opacity(0.25))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                        }
                    }
                    .chartForegroundStyleScale([
                        "Yes": Color.successGreen,
                        "No": Color.statRed,
                        "Unsure": Color.statOrange
                    ])
                    .chartLegend(position: .bottom, alignment: .center)
                    .chartXAxisLabel(position: .bottom, alignment: .center) {
                        Text("Taste")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.statYellow)
                    }
                    .chartYAxisLabel(position: .leading, alignment: .center) {
                        Text("Chaos")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.statRed)
                    }
                    .chartXAxis { ratingXAxis() }
                    .chartYAxis { ratingXAxis() }
                    .chartXScale(domain: 0...5)
                    .chartYScale(domain: 0...5)
                    .chartOverlay { proxy in
                        GeometryReader { geometry in
                            Rectangle()
                                .fill(Color.clear)
                                .contentShape(Rectangle())
                                .gesture(
                                    SpatialTapGesture()
                                        .onEnded { value in
                                            let tappedKey = nearestScatterKey(at: value.location, proxy: proxy, geometry: geometry)
                                            selectedSillyScatterKey = tappedKey == selectedSillyScatterKey ? nil : tappedKey
                                        }
                                )
                        }
                    }
                    .frame(height: 240)

                    Group {
                        if let point = selectedSillyScatterPoint {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(point.can.name)
                                        .font(.subheadline.weight(.bold))
                                        .lineLimit(2)
                                    HStack(spacing: 6) {
                                        Label(String(format: "%.1f", point.taste), systemImage: "mouth.fill")
                                            .foregroundStyle(Color.statYellow)
                                        Label(String(format: "%.1f", point.chaos), systemImage: "sparkles")
                                            .foregroundStyle(Color.statRed)
                                        Text(point.buyAgainLabel)
                                            .foregroundStyle(Color.monsterSecondaryText)
                                    }
                                    .font(.caption.weight(.medium))
                                }
                                .layoutPriority(1)
                                Spacer(minLength: 8)
                                Button {
                                    selectedSillyScatterKey = nil
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(Color.monsterSecondaryText)
                                        .imageScale(.medium)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity)
                            .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 10))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(Color.monsterPrimaryText.opacity(0.1), lineWidth: 1)
                            )
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        } else {
                            Text("Tap a point to identify the drink")
                                .font(.caption)
                                .foregroundStyle(Color.monsterSecondaryText)
                                .frame(maxWidth: .infinity)
                                .transition(.opacity)
                        }
                    }
                }
                .animation(.easeInOut(duration: 0.15), value: selectedSillyScatterKey)
            }
        }
    }

    @ViewBuilder
    var editionSillyAveragesCard: some View {
        if !sillyCategoryAverages.isEmpty {
            StatsCard(title: "Edition Silly Avg") {
                StatsRevealProgress { revealProgress in
                Chart(sillyCategoryAverages) { bucket in
                    BarMark(
                        x: .value("Average", animatedChartValue(bucket.average, progress: revealProgress)),
                        y: .value("Category", bucket.category)
                    )
                    .foregroundStyle(by: .value("Metric", bucket.metric))
                    .position(by: .value("Metric", bucket.metric))
                    .cornerRadius(4)
                }
                .chartForegroundStyleScale([
                    "Taste": Color.statYellow,
                    "Chaos": Color.statRed,
                    "Design": Color.flavourTag,
                    "Attachment": Color.statOrange
                ])
                .chartXAxis { ratingXAxis() }
                .chartYAxis { categoryYAxis() }
                .chartXScale(domain: 0...5)
                .chartLegend(position: .bottom, alignment: .center)
                .frame(height: chartHeight(for: Set(sillyCategoryAverages.map(\.category)).count))
                }
            }
        }
    }

    @ViewBuilder
    var ratingVsSillyAverageCard: some View {
        if !ratingVsSillyAverageRows.isEmpty {
            StatsCard(title: "Rating vs Silly Avg", initiallyCollapsed: true) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Compare each drink's main rating with its average silly score.")
                            .font(.caption)
                            .foregroundStyle(Color.monsterSecondaryText)
                        Spacer(minLength: 8)
                        if let image = ratingVsSillyAverageImage(rows: ratingVsSillyAverageRows) {
                            ShareLink(
                                item: image,
                                preview: SharePreview("Rating vs Silly Avg", image: image)
                            ) {
                                Image(systemName: "square.and.arrow.up")
                            }
                            .foregroundStyle(Color.monsterGreen)
                        }
                    }

                    ratingVsSillyAverageChart()
                }
            }
        }
    }

    @ViewBuilder
    var sillyScorecardCard: some View {
        if let sillySelectedCan {
            StatsCard(title: "Silly Scoreboard") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Spacer()
                        if let image = sillyScorecardImage(for: sillySelectedCan, average: sillyAverage(for: sillySelectedCan)) {
                            ShareLink(
                                item: image,
                                preview: SharePreview("\(sillySelectedCan.name) Silly Scorecard", image: image)
                            ) {
                                Image(systemName: "square.and.arrow.up")
                            }
                            .foregroundStyle(Color.monsterGreen)
                        }
                        Menu {
                            ForEach(sillyRatedCans.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) { can in
                                Button {
                                    selectedSillyDrinkKey = sillyKey(for: can)
                                } label: {
                                    if sillyKey(for: can) == sillyKey(for: sillySelectedCan) {
                                        Label(can.name, systemImage: "checkmark")
                                    } else {
                                        Text(can.name)
                                    }
                                }
                            }
                        } label: {
                            Label(sillySelectedCan.name, systemImage: "chevron.up.chevron.down")
                                .labelStyle(.titleAndIcon)
                        }
                    }

                    SillyScoreGrid(can: sillySelectedCan, average: sillyAverage(for: sillySelectedCan))
                }
            }
        }
    }

    func sillyBarChart(title: String, rows: [SillyDrinkScore], color: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.bold))
            StatsRevealProgress { revealProgress in
            Chart(rows) { row in
                BarMark(
                    x: .value("Score", animatedChartValue(row.score, progress: revealProgress)),
                    y: .value("Drink", row.can.name)
                )
                .foregroundStyle(color.gradient)
                .cornerRadius(4)
                .annotation(position: .trailing) {
                    Text(String(format: "%.1f", row.score))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.monsterPrimaryText)
                }
            }
            .chartXAxis { ratingXAxis() }
            .chartYAxis { categoryYAxis() }
            .chartXScale(domain: 0...5)
            .chartPlotStyle { $0.padding(.trailing, 26) }
            .frame(height: chartHeight(for: rows.count))
            }
        }
    }

    func ratingVsSillyAverageChart(showsTitle: Bool = false) -> some View {
        let drinkCount = Set(ratingVsSillyAverageRows.map { $0.can.persistentModelID }).count

        return VStack(alignment: .leading, spacing: 10) {
            if showsTitle {
                Text("Rating vs Silly Avg")
                    .font(.subheadline.weight(.bold))
            }

            StatsRevealProgress { revealProgress in
            Chart(ratingVsSillyAverageRows) { row in
                BarMark(
                    x: .value("Score", animatedChartValue(row.score, progress: revealProgress)),
                    y: .value("Drink", row.can.name),
                    height: .fixed(8)
                )
                .foregroundStyle(by: .value("Score Type", row.series))
                .position(by: .value("Score Type", row.series))
                .cornerRadius(3)
                .annotation(position: .trailing) {
                    Text(String(format: "%.1f", row.score))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.monsterPrimaryText)
                }
            }
            .chartForegroundStyleScale([
                "Rating": Color.statYellow,
                "Silly Avg": Color.monsterGreen
            ])
            .chartXAxis { ratingXAxis() }
            .chartYAxis { categoryYAxis() }
            .chartXScale(domain: 0...5)
            .chartLegend(position: .bottom, alignment: .center)
            .chartPlotStyle { $0.padding(.trailing, 26) }
            .frame(height: chartHeight(for: drinkCount))
            }
        }
    }

    var headToHeadCard: some View {
        StatsCard(title: "Head to Head") {
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    comparisonPicker(title: "Drink A", selection: $comparisonCanAID)
                    comparisonPicker(title: "Drink B", selection: $comparisonCanBID)
                }

                if let first = comparisonCan(for: comparisonCanAID),
                   let second = comparisonCan(for: comparisonCanBID) {
                    HStack(alignment: .top, spacing: 12) {
                        NavigationLink(value: first) {
                            ComparisonDrinkCard(can: first)
                        }
                        .buttonStyle(.plain)
                        NavigationLink(value: second) {
                            ComparisonDrinkCard(can: second)
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    Text("Pick two drinks to compare rating, dates, tags, size, and price.")
                        .font(.subheadline)
                        .foregroundStyle(Color.monsterSecondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    var statusChartCard: some View {
        StatsCard(title: "Status Breakdown", initiallyCollapsed: true) {
            StatsRevealProgress { revealProgress in
            Chart(statusBreakdown) { bucket in
                SectorMark(
                    angle: .value("Count", animatedChartValue(Double(bucket.count), progress: revealProgress)),
                    innerRadius: .ratio(0.58),
                    angularInset: 2
                )
                .cornerRadius(4)
                .foregroundStyle(by: .value("Status", bucket.status.rawValue))
                .opacity(selectedStatusBucket == nil || selectedStatusBucket?.status == bucket.status ? 1 : 0.4)
                .annotation(position: .overlay) {
                    if bucket.count > 0 {
                        Text("\(bucket.count)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.monsterOnAccent)
                    }
                }
            }
            .chartForegroundStyleScale([
                CanStatus.drank.rawValue: Color.successGreen,
                CanStatus.bought.rawValue: Color.statOrange,
                CanStatus.wishlist.rawValue: Color.statYellow
            ])
            .chartLegend(position: .bottom, alignment: .center, spacing: 12)
            .chartAngleSelection(value: $selectedStatusAngle)
            .frame(height: 260)
            }

            if let bucket = selectedStatusBucket {
                StatusDrilldownPopover(
                    bucket: bucket,
                    cans: filteredCans.filter { $0.status == bucket.status }
                )
                .transition(.opacity)
            }
        }
    }

    var flavourChartCard: some View {
        let maxFlavourCount = Double(max(flavourBreakdown.map(\.count).max() ?? 1, 1))

        return StatsCard(title: "Cans per Flavour", initiallyCollapsed: true) {
            StatsRevealProgress { revealProgress in
            Chart(flavourBreakdown) { bucket in
                BarMark(
                    x: .value("Count", animatedChartValue(Double(bucket.count), progress: revealProgress)),
                    y: .value("Flavour", bucket.category)
                )
                .foregroundStyle(Color.flavourTag.gradient)
                .cornerRadius(4)
                .annotation(position: .trailing) {
                    Text("\(bucket.count)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.monsterPrimaryText)
                        .padding(.leading, 2)
                }

                if selectedFlavourCategory == bucket.category {
                    RuleMark(y: .value("Flavour", bucket.category))
                        .foregroundStyle(Color.monsterPrimaryText.opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                }
            }
            .chartXAxis { countXAxis() }
            .chartYAxis { categoryYAxis() }
            .chartXAxisLabel("Number of Cans", position: .bottom, alignment: .center)
            .chartXScale(domain: 0.0...maxFlavourCount)
            .chartPlotStyle { $0.padding(.trailing, 24) }
            .chartYSelection(value: $selectedFlavourCategory)
            .frame(height: chartHeight(for: flavourBreakdown.count))
            }

            if let selectedFlavourCategory {
                CategoryDrinksPopover(
                    title: selectedFlavourCategory,
                    cans: drinks(in: selectedFlavourCategory, by: \.flavourTags)
                )
            }
        }
    }

    var flavourRatingChartCard: some View {
        StatsCard(title: "Rating per Flavour", initiallyCollapsed: true) {
            if flavourRatingBreakdown.isEmpty {
                Text("No rated drank drinks match the current filters.")
                    .font(.subheadline)
                    .foregroundStyle(Color.monsterSecondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                StatsRevealProgress { revealProgress in
                Chart(flavourRatingBreakdown) { bucket in
                    BarMark(
                        x: .value("Average Rating", animatedChartValue(bucket.average, progress: revealProgress)),
                        y: .value("Flavour", bucket.category)
                    )
                    .foregroundStyle(Color.flavourRating.gradient)
                    .cornerRadius(4)
                    .annotation(position: .trailing) {
                        Text(String(format: "%.1f", bucket.average))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.monsterPrimaryText)
                            .padding(.leading, 2)
                    }

                    if selectedRatingFlavourCategory == bucket.category {
                        RuleMark(y: .value("Flavour", bucket.category))
                            .foregroundStyle(Color.monsterPrimaryText.opacity(0.45))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                    }
                }
                .chartXAxis { ratingXAxis() }
                .chartYAxis { categoryYAxis() }
                .chartXAxisLabel("Average Rating", position: .bottom, alignment: .center)
                .chartXScale(domain: 0...5)
                .chartPlotStyle { $0.padding(.trailing, 24) }
                .chartYSelection(value: $selectedRatingFlavourCategory)
                .frame(height: chartHeight(for: flavourRatingBreakdown.count))
                }

                if let selectedRatingFlavourCategory {
                    CategoryDrinksPopover(
                        title: selectedRatingFlavourCategory,
                        cans: ratedDrinks(in: selectedRatingFlavourCategory, by: \.flavourTags)
                    )
                }
            }
        }
    }

    var timelineChartCard: some View {
        let allTimelinePoints = growthTimeline + drankGrowthTimeline
        let timelineStart = allTimelinePoints.map(\.date).min() ?? .now
        let rawTimelineEnd = allTimelinePoints.map(\.date).max() ?? timelineStart
        let timelineEnd = rawTimelineEnd > timelineStart
            ? rawTimelineEnd
            : (Calendar.current.date(byAdding: .day, value: 1, to: timelineStart) ?? timelineStart.addingTimeInterval(86_400))
        let maxTimelineCount = Double(max(allTimelinePoints.map(\.count).max() ?? 1, 1))

        return StatsCard(title: "Collection Growth") {
            HStack(spacing: 14) {
                if showBoughtLine {
                    Label("Bought", systemImage: "circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.statOrange)
                }
                if showDrankLine {
                    Label("Drank", systemImage: "circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.successGreen)
                }
                Spacer()
            }

            StatsRevealProgress { revealProgress in
            Chart {
                    if showBoughtLine {
                        ForEach(animatedTimelinePoints(growthTimeline, progress: revealProgress)) { point in
                            LineMark(
                                x: .value("Date", point.date),
                                y: .value("Cans", point.count),
                                series: .value("Type", "Bought")
                            )
                            .foregroundStyle(by: .value("Type", "Bought"))
                            .lineStyle(StrokeStyle(lineWidth: 2.5))
                            .interpolationMethod(.monotone)
                        }
                    }

                    if showDrankLine {
                        ForEach(animatedTimelinePoints(drankGrowthTimeline, progress: revealProgress)) { point in
                            LineMark(
                                x: .value("Date", point.date),
                                y: .value("Cans", point.count),
                                series: .value("Type", "Drank")
                            )
                            .foregroundStyle(by: .value("Type", "Drank"))
                            .lineStyle(StrokeStyle(lineWidth: 2.5))
                            .interpolationMethod(.monotone)
                        }
                    }

                    ForEach(timelineBoundaries) { boundary in
                        RuleMark(x: .value("Boundary", boundary.date))
                            .foregroundStyle(boundary.isYear ? Color.monsterPrimaryText.opacity(0.35) : Color.monsterPrimaryText.opacity(0.1))
                            .lineStyle(StrokeStyle(lineWidth: boundary.isYear ? 1.5 : 1, dash: boundary.isYear ? [] : [3, 3]))
                            .annotation(position: .top, alignment: .center, spacing: 2) {
                                Text(boundary.label)
                                    .font(.caption2.weight(boundary.isYear ? .bold : .regular))
                                    .foregroundStyle(boundary.isYear ? Color.monsterPrimaryText.opacity(0.55) : Color.monsterSecondaryText.opacity(0.8))
                            }
                    }

                    if let selectedTimelineSummary {
                        RuleMark(x: .value("Selected date", selectedTimelineSummary.date))
                            .foregroundStyle(Color.monsterPrimaryText.opacity(0.5))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                    }
            }
            .chartForegroundStyleScale(["Bought": Color.statOrange, "Drank": Color.successGreen])
            .chartLegend(.hidden)
            .chartXAxis { dateXAxis() }
            .chartYAxis { countYAxis() }
            .chartYAxisLabel("Cans", position: .leading)
            // Fixed axes make the animated point slice read as a line being drawn, not a chart rescaling.
            .chartXScale(domain: timelineStart...timelineEnd)
            .chartYScale(domain: 0.0...maxTimelineCount)
            .chartXSelection(value: $selectedGrowthDate)
            .frame(height: 220)
            }
            // Recreate the reveal state each time the Stats tab reopens so the line draws from left
            // to right on every visit instead of staying at the finished state.
            .id(timelineReplayID)

            TimelineSelectionSummary(selection: selectedTimelineSummary)
        }
    }
}
