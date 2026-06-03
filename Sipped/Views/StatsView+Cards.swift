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
        let percent: Double = knownTotal > 0 ? Double(drankCount) / Double(knownTotal) * 100.0 : 0

        return VStack(spacing: 14) {
            Text("\(total)")
                .font(.system(size: 56, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.monsterGreen)
            Text(total == 1 ? "can in your collection" : "cans in your collection")
                .font(.subheadline)
                .foregroundStyle(Color.monsterSecondaryText)

            if isShowingAllStats && knownTotal > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill")
                    Text(String(format: "%.0f%% complete", percent))
                }
                .font(.callout.weight(.bold))
                .foregroundStyle(.black)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.monsterGreen))
            }

            if selectedStatus == nil {
                HStack(spacing: 10) {
                    SummaryStat(label: "Drank", systemImage: CanStatus.drank.systemImage, count: drankCount, color: .monsterGreen)
                    SummaryStat(label: "Bought", systemImage: CanStatus.bought.systemImage, count: boughtCount, color: .statOrange)
                    SummaryStat(label: "Wishlist", systemImage: CanStatus.wishlist.systemImage, count: wishlistCount, color: .statYellow)
                }
                .padding(.top, 4)
            }

            if selectedStatus != .wishlist {
                MeasurementStatGrid(items: nutritionAndSpendStats)
            }

            HStack(spacing: 10) {
                SummaryStat(label: "Edition Tags", systemImage: "sparkles", count: editionTagCount, color: .editionTag)
                SummaryStat(label: "Special Tags", systemImage: "seal.fill", count: specialTagCount, color: .statOrange)
                SummaryStat(label: "Flavour Tags", systemImage: "tag", count: flavourTagCount, color: .statMint)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(Color.monsterCard)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay(
            RoundedRectangle(cornerRadius: 22)
                .stroke(Color.white.opacity(0.06), lineWidth: 1)
        )
    }

    @ViewBuilder
    var ratingHighlightsCard: some View {
        if topEditionRating != nil || topFlavourRating != nil {
            HStack(alignment: .top, spacing: 12) {
                if let topEditionRating {
                    TopRatingCard(title: "Top Edition", bucket: topEditionRating)
                }
                if let topFlavourRating {
                    TopRatingCard(title: "Top Flavour", bucket: topFlavourRating)
                }
            }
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

    var yearReviewCard: some View {
        let calendar = Calendar.current
        let currentYear = calendar.component(.year, from: .now)
        let yearDrinks = drankCansForStats.filter {
            guard let date = $0.dateDrank else { return false }
            return calendar.component(.year, from: date) == currentYear
        }
        let topFlavour = mostCommonTagName(in: yearDrinks, keyPath: \.flavourTags)
        let topRated = yearDrinks.max { $0.rating < $1.rating }
        let streak = longestConsecutiveStreak(Array(Set(yearDrinks.compactMap(\.dateDrank).map { calendar.startOfDay(for: $0) })).sorted())
        let summary = YearReviewSummary(
            year: currentYear,
            totalCans: yearDrinks.count,
            topFlavour: topFlavour ?? "None",
            topRated: topRated?.name ?? "None",
            longestStreak: streak,
            estimatedSpend: yearDrinks.reduce(0) { $0 + $1.estimatedPrice }
        )

        return StatsCard(title: "Year in Review") {
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    ReviewMetric(label: "Cans", value: "\(summary.totalCans)", systemImage: "bolt.fill", color: .monsterGreen)
                    ReviewMetric(label: "Top Flavour", value: summary.topFlavour, systemImage: "tag.fill", color: .flavourTag)
                    ReviewMetric(label: "Best Rated", value: summary.topRated, systemImage: "star.fill", color: .statYellow)
                    ReviewMetric(label: "Streak", value: "\(summary.longestStreak)d", systemImage: "calendar.badge.checkmark", color: .statOrange)
                }

                if let image = yearReviewImage(summary) {
                    ShareLink(
                        item: image,
                        preview: SharePreview("Sipped \(summary.year) Review", image: image)
                    ) {
                        Label("Share Year in Review", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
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

        let cansByDate: [Date: [Can]] = drankCansForStats.reduce(into: [:]) { dict, can in
            guard let date = can.dateDrank else { return }
            dict[calendar.startOfDay(for: date), default: []].append(can)
        }
        let counts = cansByDate.mapValues { cans in
            Set(cans.map(\.persistentModelID)).count
        }

        let earliestYear = drankCansForStats.compactMap(\.dateDrank)
            .map { calendar.component(.year, from: $0) }
            .min() ?? currentYear

        return StatsCard(title: "Sip Happens Calendar") {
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
                                        ForEach(weeks[index], id: \.self) { day in
                                            let dayStart = calendar.startOfDay(for: day)
                                            let count = counts[dayStart, default: 0]
                                            let isOutOfRange = dayStart < yearStart || dayStart > today
                                            RoundedRectangle(cornerRadius: 3)
                                                .fill(isOutOfRange ? Color.clear : heatmapColor(for: count))
                                                .frame(width: 12, height: 12)
                                                .onTapGesture {
                                                    if count > 0 {
                                                        calendarSelectedDay = calendarSelectedDay == dayStart ? nil : dayStart
                                                    }
                                                }
                                                .popover(isPresented: Binding(
                                                    get: { calendarSelectedDay == dayStart },
                                                    set: { if !$0 { calendarSelectedDay = nil } }
                                                )) {
                                                    CalendarDayPopover(
                                                        date: dayStart,
                                                        cans: cansByDate[dayStart] ?? [],
                                                        onSelectCan: { can in
                                                            calendarSelectedDay = nil
                                                            navigationPath.append(can)
                                                        }
                                                    )
                                                }
                                                .accessibilityLabel("\(day.formatted(date: .abbreviated, time: .omitted)): \(count) unique drink\(count == 1 ? "" : "s")")
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 4)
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
                            .tint(.indigo)
                    }
                }
            }
        }
    }

    var ratingHistogramCard: some View {
        StatsCard(title: "Rating Breakdown") {
            Chart(ratingHistogram) { bucket in
                BarMark(
                    x: .value("Rating", bucket.rating),
                    y: .value("Count", bucket.count == 0 ? 0.2 : Double(bucket.count)),
                    width: .fixed(22)
                )
                .foregroundStyle(Color.statYellow.gradient)
                .cornerRadius(4)
                .opacity(snappedRatingSelection == nil || snappedRatingSelection == bucket.rating ? 1.0 : 0.35)
                .annotation(position: .top, alignment: .center) {
                    if bucket.count > 0 {
                        Text("\(bucket.count)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.primary)
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: [1.0, 2.0, 3.0, 4.0, 5.0]) { value in
                    AxisGridLine().foregroundStyle(Color.primary.opacity(0.08))
                    AxisTick().foregroundStyle(Color.primary.opacity(0.35))
                    AxisValueLabel {
                        if let v = value.as(Double.self) {
                            Text("\(Int(v))★")
                                .font(.caption)
                                .foregroundStyle(Color.primary.opacity(0.75))
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine().foregroundStyle(Color.primary.opacity(0.08))
                    AxisTick().foregroundStyle(Color.primary.opacity(0.35))
                    AxisValueLabel()
                        .foregroundStyle(Color.primary.opacity(0.75))
                        .font(.caption)
                }
            }
            .chartXScale(domain: 0.0...5.5)
            .chartXSelection(value: $selectedRatingValue)
            .frame(height: 160)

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
}
