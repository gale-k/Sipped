import SwiftUI
import SwiftData
import Charts

extension StatsView {
    // Silly stats are a separate section with their own chart interactions and share-card helpers.
    var sillyRatingBreakdownCard: some View {
        let maxBreakdownCount = Double(max(sillyRatingComparison.map(\.count).max() ?? 1, 1))

        return StatsCard(title: "Rating Breakdown") {
            StatsRevealProgress { revealProgress in
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(Self.ratingBreakdownValues, id: \.self) { rating in
                        let label = String(format: "%.1f★", rating)
                        let buckets = sillyRatingComparison.filter { $0.rating == rating }

                        Button {
                            selectedSillyRatingLabel = selectedSillyRatingLabel == label ? nil : label
                        } label: {
                            VStack(spacing: 5) {
                                HStack(alignment: .bottom, spacing: 2) {
                                    ForEach(buckets) { bucket in
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(bucket.series == "Rating" ? SippedThemeColor.rating : SippedThemeColor.accent)
                                            .frame(
                                                height: max(
                                                    2,
                                                    CGFloat(Double(bucket.count) / maxBreakdownCount)
                                                        * 112
                                                        * revealProgress
                                                )
                                            )
                                            .opacity(sillyRatingBreakdownOpacity(for: bucket))
                                    }
                                }
                                .frame(maxHeight: 112, alignment: .bottom)

                                Text(rating.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(rating))★" : "")
                                    .font(.caption2)
                                    .foregroundStyle(SippedThemeColor.secondaryText)
                                    .frame(height: 12)
                            }
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 132)
            }

            HStack(spacing: 14) {
                sillyLegendItem(label: "Rating", color: .rating)
                sillyLegendItem(label: "Silly Avg", color: .accent)
            }
            .frame(maxWidth: .infinity)

            if let selectedSillyRatingBreakdown {
                SillyRatingBreakdownPopover(
                    details: selectedSillyRatingBreakdown,
                    openDrink: openTrackedDrink
                )
            }
        }
    }

    var sillyStatsPage: some View {
        ScrollView {
            sillyStatsContent
                .sippedPrimaryContentLayout(topPadding: 16, bottomPadding: 16)
        }
        .sippedScrollableBottomInset(SippedScrollableChrome.floatingTabBarClearance)
        .sippedScreenBackground()
        .navigationTitle("Silly Stats")
        .sippedInlineNavigationTitle()
        .sippedNavBarStyle()
        .sippedThemeTint()
        .sippedThemeResponsive()
        .onAppear {
            // Reset the award reveal each time the page is opened so the grid gently wakes up again.
            didAnimateSillyAwards = false
        }
    }

    @ViewBuilder
    var sillyStatsContent: some View {
        if sillyRatedCans.isEmpty {
            // The navigation title owns the destination name; the empty card explains its state.
            StatsCard(title: "No Ratings Yet") {
                Text("Add taste, design, chaos, or emotional attachment ratings to unlock this section.")
                    .font(.subheadline)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
            }
        } else {
            // Keep lower chart cards lazy so opening the page does not render every chart at once.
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
                                .foregroundStyle(SippedThemeColor.secondaryText)

                            Spacer()

                            ShareLink(
                                item: ShareImageExport.sillyAwards(
                                    shareableSillyHighlights.map(\.shareSnapshot),
                                    category: selectedSillyHighlightCategory,
                                    scope: brandScope,
                                    configuration: shareImageConfiguration
                                ),
                                preview: SharePreview(
                                    "Silly Awards",
                                    icon: Image(systemName: "party.popper.fill")
                                )
                            ) {
                                Label("Share this nonsense", systemImage: "square.and.arrow.up")
                                    .labelStyle(.titleAndIcon)
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(SippedThemeColor.accentText)
                        }

                        // Two flexible columns guarantee the phone layout is never reduced to a
                        // single oversized award card; wider primary lanes still retain two-up balance.
                        LazyVGrid(
                            columns: [
                                GridItem(.flexible(minimum: 0), spacing: 10),
                                GridItem(.flexible(minimum: 0))
                            ],
                            spacing: 10
                        ) {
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
                                .accessibilityIdentifier("silly.award.\(highlight.id)")
                            }
                        }
                    }

                    if let selectedSillyHighlight {
                        SillyHighlightInfoPanel(highlight: selectedSillyHighlight)
                    } else {
                        Text("Click an award to see how to unlock it or why it was chosen.")
                            .font(.caption)
                            .foregroundStyle(SippedThemeColor.secondaryText)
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

                // Erase each chart card's large generic SwiftUI type before the lazy stack creates it.
                // On iPhone, retaining the complete nested Chart type tree here can overflow SwiftUI's
                // runtime metadata stack as lower cards enter the viewport during scrolling.
                AnyView(sillyRatingBreakdownCard)
                AnyView(ratingVsSillyAverageCard)
                AnyView(sillyTopChartsCard)
                AnyView(tasteVsChaosCard)
                AnyView(editionSillyAveragesCard)
                AnyView(sillyScorecardCard)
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
                            color: .accent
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
                    GeometryReader { geometry in
                        let inset: CGFloat = 18
                        let plotWidth = max(geometry.size.width - inset * 2, 1)
                        let plotHeight = max(geometry.size.height - inset * 2, 1)

                        ZStack {
                            // Draw a lightweight five-step grid without invoking Swift Charts.
                            ForEach(0...5, id: \.self) { step in
                                Path { path in
                                    let x = inset + plotWidth * CGFloat(step) / 5
                                    path.move(to: CGPoint(x: x, y: inset))
                                    path.addLine(to: CGPoint(x: x, y: inset + plotHeight))
                                }
                                .stroke(SippedThemeColor.primaryText.opacity(0.08), lineWidth: 1)

                                Path { path in
                                    let y = inset + plotHeight * CGFloat(step) / 5
                                    path.move(to: CGPoint(x: inset, y: y))
                                    path.addLine(to: CGPoint(x: inset + plotWidth, y: y))
                                }
                                .stroke(SippedThemeColor.primaryText.opacity(0.08), lineWidth: 1)
                            }

                            ForEach(sillyScatterRows) { point in
                                Button {
                                    selectedSillyScatterKey = selectedSillyScatterKey == point.id ? nil : point.id
                                } label: {
                                    Circle()
                                        .fill(SippedThemeColor(point.buyAgainColorRole))
                                        .frame(
                                            width: selectedSillyScatterPoint?.id == point.id ? 14 : 10,
                                            height: selectedSillyScatterPoint?.id == point.id ? 14 : 10
                                        )
                                        .opacity(selectedSillyScatterPoint == nil || selectedSillyScatterPoint?.id == point.id ? 1 : 0.3)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(
                                    "\(statsDrinkDisplayName(for: point.can)), Taste \(point.taste.formatted()), Chaos \(point.chaos.formatted()), Buy Again \(point.buyAgainLabel)"
                                )
                                .position(
                                    x: inset + plotWidth * CGFloat(point.taste / 5),
                                    y: inset + plotHeight * CGFloat(1 - point.chaos / 5)
                                )
                            }
                        }
                    }
                    .frame(height: 220)

                    HStack(spacing: 12) {
                        sillyLegendItem(label: "Yes", color: .success)
                        sillyLegendItem(label: "No", color: .danger)
                        sillyLegendItem(label: "Unsure", color: .warning)
                    }
                    .frame(maxWidth: .infinity)

                    Group {
                        if let point = selectedSillyScatterPoint {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(statsDrinkDisplayName(for: point.can))
                                        .font(.subheadline.weight(.bold))
                                        .lineLimit(2)
                                    HStack(spacing: 6) {
                                        Label(String(format: "%.1f", point.taste), systemImage: "mouth.fill")
                                            .foregroundStyle(SippedThemeColor.ratingText)
                                        Label(String(format: "%.1f", point.chaos), systemImage: "sparkles")
                                            .foregroundStyle(SippedThemeColor.dangerText)
                                        Text(point.buyAgainLabel)
                                            .foregroundStyle(SippedThemeColor.secondaryText)
                                    }
                                    .font(.caption.weight(.medium))
                                }
                                .layoutPriority(1)
                                Spacer(minLength: 8)
                                Button {
                                    selectedSillyScatterKey = nil
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(SippedThemeColor.secondaryText)
                                        .imageScale(.medium)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity)
                            .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(SippedThemeColor.primaryText.opacity(0.1), lineWidth: 1)
                            )
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        } else {
                            Text("Tap a point to identify the drink")
                                .font(.caption)
                                .foregroundStyle(SippedThemeColor.secondaryText)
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
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(Array(Set(sillyCategoryAverages.map(\.category))).sorted(), id: \.self) { category in
                            VStack(alignment: .leading, spacing: 7) {
                                Text(category)
                                    .font(.caption.weight(.bold))

                                ForEach(sillyCategoryAverages.filter { $0.category == category }) { bucket in
                                    sillyMetricBar(
                                        label: bucket.metric,
                                        value: bucket.average,
                                        color: sillyMetricColor(for: bucket.metric),
                                        progress: revealProgress
                                    )
                                }
                            }
                        }
                    }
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
                            .foregroundStyle(SippedThemeColor.secondaryText)
                        Spacer(minLength: 8)
                        ShareLink(
                            item: ShareImageExport.ratingVsSillyAverage(
                                ratingVsSillyAverageRows.map(\.shareSnapshot),
                                scope: brandScope,
                                configuration: shareImageConfiguration
                            ),
                            preview: SharePreview(
                                "Rating vs Silly Avg",
                                icon: Image(systemName: "chart.bar.fill")
                            )
                        ) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .foregroundStyle(SippedThemeColor.accentText)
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
                        let selectedDisplayName = statsDrinkDisplayName(for: sillySelectedCan)
                        ShareLink(
                            item: ShareImageExport.sillyScorecard(
                                SillyScoreShareSnapshot(
                                    displayName: selectedDisplayName,
                                    tasteRating: sillySelectedCan.tasteRating,
                                    canDesignRating: sillySelectedCan.canDesignRating,
                                    chaosRating: sillySelectedCan.chaosRating,
                                    emotionalAttachmentRating: sillySelectedCan.emotionalAttachmentRating,
                                    average: sillyAverage(for: sillySelectedCan)
                                ),
                                scope: brandScope,
                                configuration: shareImageConfiguration
                            ),
                            preview: SharePreview(
                                "\(selectedDisplayName) Silly Scorecard",
                                icon: Image(systemName: "star.circle.fill")
                            )
                        ) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .foregroundStyle(SippedThemeColor.accentText)
                        Menu {
                            ForEach(sillyRatedCans.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) { can in
                                Button {
                                    selectedSillyDrinkKey = sillyKey(for: can)
                                } label: {
                                    if sillyKey(for: can) == sillyKey(for: sillySelectedCan) {
                                        Label(statsDrinkDisplayName(for: can), systemImage: "checkmark")
                                    } else {
                                        Text(statsDrinkDisplayName(for: can))
                                    }
                                }
                            }
                        } label: {
                            Label(statsDrinkDisplayName(for: sillySelectedCan), systemImage: "chevron.up.chevron.down")
                                .labelStyle(.titleAndIcon)
                        }
                    }

                    SillyScoreGrid(can: sillySelectedCan, average: sillyAverage(for: sillySelectedCan))
                }
            }
        }
    }

    private var shareImageConfiguration: ShareImageRenderConfiguration {
        ShareImageRenderConfiguration.observed(
            shareThemeRawValue: shareCardThemeRawValue,
            globalThemeRawValue: globalThemeRawValue,
            appearanceRawValue: shareCardAppearanceRawValue,
            dynamicType: dynamicTypeSize
        )
    }

    func sillyBarChart(
        title: String,
        rows: [SillyDrinkScore],
        color: SippedThemeColor.Role
    ) -> some View {
        let semanticColor = SippedThemeColor(color)
        return VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.bold))

            StatsRevealProgress { revealProgress in
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(rows) { row in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 8) {
                                Text(statsDrinkDisplayName(for: row.can))
                                    .font(.caption)
                                    .foregroundStyle(SippedThemeColor.primaryText.opacity(0.85))
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)

                                Spacer(minLength: 8)

                                // Keep the exact score visible at the trailing edge even when a drink name wraps.
                                Text(String(format: "%.1f", row.score))
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(SippedThemeColor.primaryText)
                                    .layoutPriority(1)
                            }

                            GeometryReader { geometry in
                                // Native SwiftUI bars avoid the categorical Charts layout trap
                                // seen on-device while retaining the same zero-to-five scale.
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(semanticColor.opacity(0.12))
                                    .overlay(alignment: .leading) {
                                        RoundedRectangle(cornerRadius: 4)
                                            .fill(semanticColor.gradient)
                                            .frame(
                                                width: geometry.size.width
                                                    * min(max(row.score / 5.0, 0.0), 1.0)
                                                    * revealProgress
                                            )
                                    }
                            }
                            .frame(height: 10)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    func ratingVsSillyAverageChart(showsTitle: Bool = false) -> some View {
        let cans = ratingVsSillyAverageRows
            .map(\.can)
            .reduce(into: [PersistentIdentifier: Can]()) { result, can in
                result[can.persistentModelID] = can
            }
            .values
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        return VStack(alignment: .leading, spacing: 10) {
            if showsTitle {
                Text("Rating vs Silly Avg")
                    .font(.subheadline.weight(.bold))
            }

            StatsRevealProgress { revealProgress in
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(cans, id: \.persistentModelID) { can in
                        let rows = ratingVsSillyAverageRows.filter { $0.can.persistentModelID == can.persistentModelID }

                        VStack(alignment: .leading, spacing: 6) {
                            Text(rows.first?.displayName ?? statsDrinkDisplayName(for: can))
                                .font(.caption.weight(.bold))
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)

                            ForEach(rows) { row in
                                sillyMetricBar(
                                    label: row.series,
                                    value: row.score,
                                    color: row.series == "Rating" ? .rating : .accent,
                                    progress: revealProgress
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    func sillyLegendItem(label: String, color: SippedThemeColor.Role) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(SippedThemeColor(color))
                .frame(width: 7, height: 7)
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(SippedThemeColor.secondaryText)
        }
    }

    func sillyMetricBar(
        label: String,
        value: Double,
        color: SippedThemeColor.Role,
        progress: Double
    ) -> some View {
        let semanticColor = SippedThemeColor(color)
        return HStack(spacing: 8) {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(SippedThemeColor.secondaryText)
                .frame(width: 66, alignment: .leading)

            GeometryReader { geometry in
                RoundedRectangle(cornerRadius: 3)
                    .fill(semanticColor.opacity(0.12))
                    .overlay(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(semanticColor.gradient)
                            .frame(
                                width: geometry.size.width
                                    * min(max(value / 5, 0), 1)
                                    * progress
                            )
                    }
            }
            .frame(height: 8)

            Text(String(format: "%.1f", value))
                .font(.caption2.weight(.bold))
                .frame(width: 24, alignment: .trailing)
                // The score is the chart's trailing label, so it wins horizontal space over the bar.
                .layoutPriority(1)
        }
    }

    func sillyMetricColor(for metric: String) -> SippedThemeColor.Role {
        switch metric {
        case "Taste": .rating
        case "Chaos": .danger
        case "Design": .flavourTag
        default: .warning
        }
    }

    var headToHeadCard: some View {
        StatsCard(title: "Head to Head") {
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    comparisonPicker(side: .drinkA)
                    comparisonPicker(side: .drinkB)
                }

                if let first = comparisonCan(for: comparisonCanAID),
                   let second = comparisonCan(for: comparisonCanBID) {
                    HStack(alignment: .top, spacing: 12) {
                        Button {
                            // The comparison retains the exact live record while Stats persists
                            // only the stable brand-and-backup AppRoute on its navigation path.
                            openTrackedDrink(first)
                        } label: {
                            ComparisonDrinkCard(can: first)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("stats.head-to-head.drink-a")
                        Button {
                            // Route the second card through the same owner so duplicate names and
                            // durable IDs receive identical disambiguation behaviour.
                            openTrackedDrink(second)
                        } label: {
                            ComparisonDrinkCard(can: second)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("stats.head-to-head.drink-b")
                    }
                } else {
                    Text("Pick two drinks to compare rating, dates, tags, size, and price.")
                        .font(.subheadline)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    var statusChartCard: some View {
        StatsCard(title: "Status Breakdown", initiallyCollapsed: true) {
            StatsRevealProgress { revealProgress in
                // KeyValuePairs-backed Chart scales are statically shaped, so branch around the
                // shared chart to remove the hidden category from both the marks and the legend.
                if wishlistFeaturesEnabled {
                    statusChart(revealProgress: revealProgress)
                        .chartForegroundStyleScale([
                            CanStatus.drank.rawValue: SippedThemeColor.success,
                            CanStatus.bought.rawValue: SippedThemeColor.warning,
                            CanStatus.wishlist.rawValue: SippedThemeColor.rating
                        ])
                } else {
                    statusChart(revealProgress: revealProgress)
                        .chartForegroundStyleScale([
                            CanStatus.drank.rawValue: SippedThemeColor.success,
                            CanStatus.bought.rawValue: SippedThemeColor.warning
                        ])
                }
            }

            if let bucket = selectedStatusBucket {
                StatusDrilldownPopover(
                    bucket: bucket,
                    cans: filteredCans.filter { $0.status == bucket.status },
                    openDrink: openTrackedDrink
                )
                .transition(.opacity)
            }
        }
    }

    private func statusChart(revealProgress: Double) -> some View {
        Chart(statusBreakdown) { bucket in
            SectorMark(
                angle: .value(
                    "Count",
                    animatedChartValue(Double(bucket.count), progress: revealProgress)
                ),
                innerRadius: .ratio(0.58),
                angularInset: 2
            )
            .cornerRadius(4)
            .foregroundStyle(by: .value("Status", bucket.status.rawValue))
            .opacity(
                selectedStatusBucket == nil || selectedStatusBucket?.status == bucket.status
                    ? 1 : 0.4
            )
            .annotation(position: .overlay) {
                if bucket.count > 0 {
                    Text("\(bucket.count)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(SippedThemeColor.onAccent)
                }
            }
        }
        .chartLegend(position: .bottom, alignment: .center, spacing: 12)
        .chartAngleSelection(value: $selectedStatusAngle)
        .sippedPhoneChartTapSelection(.angle)
        .accessibilityIdentifier("stats.status-chart")
        .frame(height: 260)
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
                .foregroundStyle(SippedThemeColor.flavourTag.gradient)
                .cornerRadius(4)
                .annotation(position: .trailing) {
                    Text("\(bucket.count)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(SippedThemeColor.primaryText)
                        .padding(.leading, 2)
                }

                if selectedFlavourCategory == bucket.category {
                    RuleMark(y: .value("Flavour", bucket.category))
                        .foregroundStyle(SippedThemeColor.primaryText.opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                }
            }
            .chartXAxis { countXAxis() }
            .chartYAxis { categoryYAxis() }
            .chartXAxisLabel("Number of Cans", position: .bottom, alignment: .center)
            .chartXScale(domain: 0.0...maxFlavourCount)
            .chartPlotStyle { $0.padding(.trailing, 24) }
            .chartYSelection(value: $selectedFlavourCategory)
            .sippedPhoneChartTapSelection(.y)
            .accessibilityIdentifier("stats.flavour-count-chart")
            .frame(height: chartHeight(for: flavourBreakdown.count))
            }

            if let selectedFlavourCategory {
                CategoryDrinksPopover(
                    title: selectedFlavourCategory,
                    cans: drinks(in: selectedFlavourCategory, by: \.flavourTags),
                    openDrink: openTrackedDrink
                )
            }
        }
    }

    var flavourRatingChartCard: some View {
        StatsCard(title: "Rating per Flavour", initiallyCollapsed: true) {
            if flavourRatingBreakdown.isEmpty {
                Text("No rated drank drinks match the current filters.")
                    .font(.subheadline)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                StatsRevealProgress { revealProgress in
                Chart(flavourRatingBreakdown) { bucket in
                    BarMark(
                        x: .value("Average Rating", animatedChartValue(bucket.average, progress: revealProgress)),
                        y: .value("Flavour", bucket.category)
                    )
                    .foregroundStyle(SippedThemeColor.flavourRating.gradient)
                    .cornerRadius(4)
                    .annotation(position: .trailing) {
                        Text(String(format: "%.1f", bucket.average))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(SippedThemeColor.primaryText)
                            .padding(.leading, 2)
                    }

                    if selectedRatingFlavourCategory == bucket.category {
                        RuleMark(y: .value("Flavour", bucket.category))
                            .foregroundStyle(SippedThemeColor.primaryText.opacity(0.45))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                    }
                }
                .chartXAxis { ratingXAxis() }
                .chartYAxis { categoryYAxis() }
                .chartXAxisLabel("Average Rating", position: .bottom, alignment: .center)
                .chartXScale(domain: 0...5)
                .chartPlotStyle { $0.padding(.trailing, 24) }
                .chartYSelection(value: $selectedRatingFlavourCategory)
                .sippedPhoneChartTapSelection(.y)
                .accessibilityIdentifier("stats.flavour-rating-chart")
                .frame(height: chartHeight(for: flavourRatingBreakdown.count))
                }

                if let selectedRatingFlavourCategory {
                    CategoryDrinksPopover(
                        title: selectedRatingFlavourCategory,
                        cans: ratedDrinks(in: selectedRatingFlavourCategory, by: \.flavourTags),
                        openDrink: openTrackedDrink
                    )
                }
            }
        }
    }

    var timelineChartCard: some View {
        let allTimelinePoints = growthTimeline + drankGrowthTimeline
        let renderedGrowthTimeline = StatsTimelineRenderer.sampledPoints(growthTimeline)
        let renderedDrankTimeline = StatsTimelineRenderer.sampledPoints(drankGrowthTimeline)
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
                        .foregroundStyle(SippedThemeColor.warningText)
                }
                if showDrankLine {
                    Label("Drank", systemImage: "circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.successText)
                }
                Spacer()
            }

            Chart {
                    if showBoughtLine {
                        ForEach(renderedGrowthTimeline) { point in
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
                        ForEach(renderedDrankTimeline) { point in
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
                            .foregroundStyle(boundary.isYear ? SippedThemeColor.primaryText.opacity(0.35) : SippedThemeColor.primaryText.opacity(0.1))
                            .lineStyle(StrokeStyle(lineWidth: boundary.isYear ? 1.5 : 1, dash: boundary.isYear ? [] : [3, 3]))
                            .annotation(position: .top, alignment: .center, spacing: 2) {
                                if boundary.isYear {
                                    // Monthly rules retain temporal structure, while labelling only
                                    // years avoids dozens of overlapping Text layouts on a phone.
                                    Text(boundary.label)
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(SippedThemeColor.primaryText.opacity(0.55))
                                }
                            }
                    }

                    if let selectedTimelineSummary {
                        RuleMark(x: .value("Selected date", selectedTimelineSummary.date))
                            .foregroundStyle(SippedThemeColor.primaryText.opacity(0.5))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                    }
            }
            .chartForegroundStyleScale(["Bought": SippedThemeColor.warning, "Drank": SippedThemeColor.success])
            .chartLegend(.hidden)
            .chartXAxis { dateXAxis() }
            .chartYAxis { countYAxis() }
            .chartYAxisLabel("Cans", position: .leading)
            // Fixed axes make the animated point slice read as a line being drawn, not a chart
            // rescaling. Padding keeps the final month label clear of the card's trailing edge.
            .chartXScale(
                domain: timelineStart...timelineEnd,
                range: .plotDimension(startPadding: 8, endPadding: 24)
            )
            .chartYScale(domain: 0.0...maxTimelineCount)
            .chartXSelection(value: $selectedGrowthDate)
            .sippedPhoneChartTapSelection(.x)
            .accessibilityIdentifier("stats.collection-growth-chart")
            .frame(height: 220)

            TimelineSelectionSummary(selection: selectedTimelineSummary)
        }
    }
}
