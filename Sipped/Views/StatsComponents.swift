import SwiftUI
import SwiftData
import Charts

struct TimelineSelectionSummary: View {
    let selection: TimelineSelection?

    var body: some View {
        HStack {
            if let selection {
                Text(selection.date.formatted(date: .abbreviated, time: .omitted))
                    .foregroundStyle(Color.monsterPrimaryText)
                Spacer()
                Label("\(selection.boughtCount) Bought", systemImage: "circle.fill")
                    .foregroundStyle(Color.statOrange)
                Label("\(selection.drankCount) Drank", systemImage: "circle.fill")
                    .foregroundStyle(Color.successGreen)
            } else {
                Text(" ")
                Spacer()
            }
        }
        .font(.caption)
        .padding(8)
        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.monsterPrimaryText.opacity(0.12), lineWidth: 1)
        )
    }
}

struct StatusDrilldownPopover: View {
    let bucket: StatusBucket
    let cans: [Can]

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: bucket.status.systemImage)
                .font(.headline)
                .foregroundStyle(bucket.status.tint)
                .frame(width: 32, height: 32)
                .background(bucket.status.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(bucket.status.rawValue)
                        .fontWeight(.bold)
                        .foregroundStyle(Color.monsterPrimaryText)
                    Spacer()
                    Text("\(bucket.count) can\(bucket.count == 1 ? "" : "s")")
                        .foregroundStyle(Color.monsterSecondaryText)
                }

                if !cans.isEmpty {
                    Divider().opacity(0.4)
                    ForEach(Array(cans.prefix(5))) { can in
                        NavigationLink(value: can) {
                            Text(can.name)
                                .lineLimit(1)
                                .foregroundStyle(Color.monsterPrimaryText)
                        }
                        .buttonStyle(.plain)
                    }
                    if cans.count > 5 {
                        Text("+ \(cans.count - 5) more")
                            .foregroundStyle(Color.monsterSecondaryText.opacity(0.7))
                    }
                }
            }
        }
        .font(.caption)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(bucket.status.tint.opacity(0.25), lineWidth: 1)
        )
    }
}

struct CategoryDrinksPopover: View {
    let title: String
    let cans: [Can]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .fontWeight(.bold)
                .foregroundStyle(Color.monsterPrimaryText)

            ForEach(Array(cans.prefix(6))) { can in
                NavigationLink(value: can) {
                    Text(can.name)
                        .lineLimit(1)
                        .foregroundStyle(Color.monsterPrimaryText)
                }
                .buttonStyle(.plain)
            }

            if cans.count > 6 {
                Text("+ \(cans.count - 6) more")
                    .foregroundStyle(Color.monsterSecondaryText)
            }
        }
        .font(.caption)
        .padding(8)
        .frame(maxWidth: 220, alignment: .leading)
        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.monsterPrimaryText.opacity(0.12), lineWidth: 1)
        )
    }
}

struct SillyRatingBreakdownPopover: View {
    let details: SillyRatingBreakdownDetails

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(details.ratingLabel)
                .fontWeight(.bold)
                .foregroundStyle(Color.monsterPrimaryText)

            ratingSection(title: "Rating", values: details.mainRatings, color: Color.statYellow)
            ratingSection(title: "Silly Avg", values: details.sillyAverages, color: Color.monsterGreen)
        }
        .font(.caption)
        .padding(8)
        .frame(maxWidth: 280, alignment: .leading)
        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.monsterPrimaryText.opacity(0.12), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func ratingSection(title: String, values: [SillyRatingDrinkValue], color: Color) -> some View {
        if !values.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .fontWeight(.semibold)
                    .foregroundStyle(color)

                ForEach(Array(values.prefix(6))) { value in
                    NavigationLink(value: value.can) {
                        HStack(spacing: 8) {
                            Text(value.can.name)
                                .lineLimit(1)
                                .foregroundStyle(Color.monsterPrimaryText)
                            Spacer(minLength: 8)
                            Text(value.valueLabel)
                                .fontWeight(.semibold)
                                .foregroundStyle(color)
                        }
                    }
                    .buttonStyle(.plain)
                }

                if values.count > 6 {
                    Text("+ \(values.count - 6) more")
                        .foregroundStyle(Color.monsterSecondaryText)
                }
            }
        }
    }
}

struct SummaryStat: View {
    let label: String
    let systemImage: String
    let count: Int
    let color: Color
    var isRecord: Bool = false

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.caption.weight(.bold))
                .foregroundStyle(color)
            RollingRecordNumber(value: Double(count), style: .integer, isActive: isRecord)
                .font(.title3.weight(.bold))
                .foregroundStyle(Color.monsterPrimaryText)
            Text(label)
                .font(.caption)
                .foregroundStyle(Color.monsterSecondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(color.opacity(0.45), lineWidth: 1.5)
        )
        .shadow(color: isRecord ? color.opacity(0.16) : .clear, radius: isRecord ? 10 : 0, y: 3)
        .sippedThemeResponsive()
    }
}

struct MeasurementStat: View {
    let label: String
    let systemImage: String
    let value: String
    let color: Color
    var numericValue: Double?
    var numericStyle: RecordNumberStyle = .integer
    var isRecord: Bool = false

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.caption.weight(.bold))
                .foregroundStyle(color)
            if let numericValue {
                RollingRecordNumber(value: numericValue, style: numericStyle, isActive: isRecord)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Color.monsterPrimaryText)
            } else {
                Text(value)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Color.monsterPrimaryText)
            }
            Text(label)
                .font(.caption)
                .foregroundStyle(Color.monsterSecondaryText)
        }
        .frame(minWidth: 150, maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(color.opacity(0.45), lineWidth: 1.5)
        )
        .shadow(color: isRecord ? color.opacity(0.16) : .clear, radius: isRecord ? 10 : 0, y: 3)
    }
}

struct MeasurementStatGrid: View {
    let items: [MeasurementStatItem]
    @AppStorage(SippedAppTheme.storageKey) private var appThemeRaw: String = SippedAppTheme.classic.rawValue

    // An adaptive grid keeps the cards visible on narrow phones while still expanding to
    // multiple columns on wider layouts like iPad and Mac.
    private let columns = [
        GridItem(.adaptive(minimum: 150), spacing: 10, alignment: .top)
    ]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
            statCards
        }
        .frame(maxWidth: .infinity)
        // Refresh the whole grid on theme changes instead of assigning the same ID to
        // every repeated card, which confuses LazyVGrid's child identity tracking.
        .id("measurement-stats-\(appThemeRaw)")
    }

    @ViewBuilder
    private var statCards: some View {
        ForEach(items) { item in
            MeasurementStat(
                label: item.label,
                systemImage: item.systemImage,
                value: item.value,
                color: item.color
            )
        }
    }
}

struct StatsRevealProgress<Content: View>: View {
    var duration: Double = 0.7
    @ViewBuilder var content: (Double) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress = 0.0

    var body: some View {
        content(progress)
            .onAppear {
                // Restarting on appear lets collapsed stats cards animate when the user opens them.
                progress = reduceMotion ? 1.0 : 0.0
                guard !reduceMotion else { return }

                withAnimation(.easeOut(duration: duration)) {
                    progress = 1.0
                }
            }
            .onDisappear {
                progress = 0.0
            }
    }
}

struct TopRatingCard: View {
    let title: String
    let bucket: AverageRatingBucket
    var isRecord: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "crown.fill")
                    .foregroundStyle(bucket.color)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.monsterSecondaryText)
                Spacer()
                if isRecord {
                    // The top summary cards only need a tiny celebratory marker, not the full text pill.
                    RecordEmojiBadge(accent: bucket.color)
                }
            }

            Text(bucket.category)
                .font(.headline.weight(.bold))
                .lineLimit(1)

            HStack(spacing: 8) {
                StarRatingDisplay(rating: bucket.average, size: 13, spacing: 1)
                RollingRecordNumber(value: bucket.average, style: .oneDecimal, isActive: isRecord)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(bucket.color)
            }

            Text("\(bucket.count) rated drink\(bucket.count == 1 ? "" : "s")")
                .font(.caption)
                .foregroundStyle(Color.monsterSecondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(bucket.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(bucket.color.opacity(0.3), lineWidth: 1)
        )
        .shadow(color: isRecord ? bucket.color.opacity(0.16) : .clear, radius: isRecord ? 12 : 0, y: 4)
    }
}

struct SillyHighlightCard: View {
    let highlight: SillyHighlight
    let isSelected: Bool
    let appearDelay: Double
    let animateIn: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: highlight.systemImage)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(highlight.color)
                        .frame(width: 34, height: 34)
                        .background(highlight.color.opacity(isSelected ? 0.24 : 0.14), in: RoundedRectangle(cornerRadius: 9))
                    Text(highlight.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.monsterSecondaryText)
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(highlight.color)
                    }
                }

                if let can = highlight.can {
                    Text(can.name)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(2)
                        .foregroundStyle(Color.monsterPrimaryText)

                    if let value = highlight.value {
                        HStack(spacing: 6) {
                            StarRatingDisplay(rating: value, size: 11, spacing: 1)
                            Text(String(format: "%.1f", value))
                                .font(.caption.weight(.bold))
                                .foregroundStyle(highlight.color)
                        }
                    }
                } else {
                    Text(highlight.unlockPrompt)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.monsterSecondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
            .padding(12)
            .background(
                LinearGradient(
                    colors: [
                        highlight.color.opacity(isSelected ? 0.24 : 0.13),
                        Color.monsterCardElevated.opacity(0.96)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 12)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(highlight.color.opacity(isSelected ? 0.65 : 0.28), lineWidth: isSelected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(highlight.title)
        .accessibilityHint("Shows award details below the awards grid")
        .opacity(animateIn ? 1 : 0)
        .offset(y: animateIn ? 0 : 8)
        .scaleEffect(animateIn ? 1 : 0.98)
        .animation(.spring(response: 0.34, dampingFraction: 0.88).delay(appearDelay), value: animateIn)
    }
}

struct SillyHighlightInfoPanel: View {
    let highlight: SillyHighlight

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: highlight.systemImage)
                    .foregroundStyle(highlight.color)
                Text(highlight.title)
                    .font(.subheadline.weight(.bold))
                Spacer()
            }

            Text(highlight.unlockPrompt)
                .foregroundStyle(Color.monsterSecondaryText)

            Text("Criteria: \(highlight.criteria)")
                .fontWeight(.semibold)
                .foregroundStyle(highlight.color)
        }
        .font(.caption)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(highlight.color.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(highlight.color.opacity(0.28), lineWidth: 1)
        )
        .padding(.top, 4)
    }
}

struct SillyHighlightCategoryChip: View {
    let category: SillyHighlightCategory?
    let count: Int
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let category {
                    Image(systemName: category.symbolName)
                        .font(.caption.weight(.bold))
                } else {
                    Image(systemName: "circle.grid.3x3.fill")
                        .font(.caption.weight(.bold))
                }

                Text(category?.title ?? "All")
                    .font(.subheadline.weight(.semibold))

                Text("\(count)")
                    .font(.caption.weight(.bold))
                    .padding(.vertical, 2)
                    .padding(.horizontal, 6)
                    .background(Color.monsterCard.opacity(0.7), in: Capsule())
            }
            .foregroundStyle(isSelected ? Color.monsterOnAccent : Color.monsterPrimaryText)
            .padding(.vertical, 10)
            .padding(.horizontal, 14)
            .background(isSelected ? Color.monsterGreen : Color.monsterCard, in: Capsule())
            .overlay(
                Capsule()
                    .stroke(isSelected ? Color.clear : Color.monsterSurfaceStrokeStrong, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

struct SillyAwardsShareCard: View {
    let highlights: [SillyHighlight]
    let selectedCategory: SillyHighlightCategory?
    let style: SippedShareCardStyle

    private var columns: [GridItem] {
        [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
    }

    private var height: CGFloat {
        let rows = ceil(Double(max(highlights.count, 1)) / 2.0)
        return max(520, CGFloat(rows) * 120 + 220)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                Label("Sipped", systemImage: "bolt.fill")
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(style.theme.accent)
                Spacer()
                Text("Silly Awards")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(style.mutedText)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Share This Nonsense")
                    .font(.system(size: 32, weight: .heavy, design: .rounded))
                    .foregroundStyle(style.primaryText)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Text(selectedCategory?.title ?? "All award categories")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(style.theme.accent)
                    .lineLimit(1)
            }

            if highlights.isEmpty {
                Text("No unlocked awards yet.")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(style.mutedText)
                    .padding(.vertical, 8)
            } else {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(highlights) { highlight in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Image(systemName: highlight.systemImage)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(highlight.color)
                                    .frame(width: 28, height: 28)
                                    .background(highlight.color.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
                                Text(highlight.title)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(style.subtleText)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }

                            Text(highlight.can?.name ?? highlight.unlockPrompt)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(style.primaryText)
                                .lineLimit(2)
                                .minimumScaleFactor(0.8)

                            Text(highlight.criteria)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(highlight.color)
                                .lineLimit(2)
                                .minimumScaleFactor(0.82)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
                        .background(style.overlaySurface, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(style.surfaceStroke, lineWidth: 1)
                        )
                    }
                }
            }
        }
        .padding(26)
        .frame(width: 560, height: height, alignment: .topLeading)
        .background(SippedShareCardBackground(style: style))
    }
}

struct SillyScoreGrid: View {
    let can: Can
    let average: Double?

    private var rows: [SillyScoreMetric] {
        [
            SillyScoreMetric(title: "Taste", systemImage: "mouth.fill", value: can.tasteRating, color: .statYellow),
            SillyScoreMetric(title: "Design", systemImage: "paintpalette.fill", value: can.canDesignRating, color: .flavourTag),
            SillyScoreMetric(title: "Chaos", systemImage: "sparkles", value: can.chaosRating, color: .statRed),
            SillyScoreMetric(title: "Attachment", systemImage: "heart.fill", value: can.emotionalAttachmentRating, color: .statOrange),
            SillyScoreMetric(title: "Silly Avg", systemImage: "star.circle.fill", value: average, color: .monsterGreen)
        ]
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], spacing: 10) {
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 8) {
                    Label(row.title, systemImage: row.systemImage)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(row.color)
                    if let value = row.value {
                        StarRatingDisplay(rating: value, size: 12, spacing: 1)
                        Text(String(format: "%.1f", value))
                            .font(.title3.weight(.bold))
                    } else {
                        Text("Not rated")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.monsterSecondaryText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }
}

struct ReviewMetric: View {
    let label: String
    let value: String
    let systemImage: String
    let color: Color
    var numericValue: Double?
    var numericStyle: RecordNumberStyle = .integer
    var isRecord: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: systemImage)
                .font(.headline.weight(.bold))
                .foregroundStyle(color)
            if let numericValue {
                RollingRecordNumber(value: numericValue, style: numericStyle, isActive: isRecord)
                    .font(.headline.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            } else {
                Text(value)
                    .font(.headline.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Text(label)
                .font(.caption)
                .foregroundStyle(Color.monsterSecondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
        .padding(12)
        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 10))
        .sippedThemeResponsive()
        .shadow(color: isRecord ? color.opacity(0.16) : .clear, radius: isRecord ? 10 : 0, y: 3)
        .overlay(alignment: .topTrailing) {
            if isRecord {
                RecordBadgePill(text: "New record", accent: color, playsHaptic: false)
                    .padding(.top, 6)
                    .padding(.trailing, 6)
            }
        }
    }
}

struct ComparisonDrinkCard: View {
    let can: Can

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(can.name)
                .font(.headline.weight(.bold))
                .lineLimit(2)
            if can.rating > 0 {
                StarRatingDisplay(rating: can.rating, size: 13, spacing: 1)
            }
            Text(can.dateDrank?.formatted(date: .abbreviated, time: .omitted) ?? "Not logged")
                .font(.caption)
                .foregroundStyle(Color.monsterSecondaryText)
            Text(can.displaySizeDescription)
                .font(.caption.weight(.semibold))
            Text(String(format: "£%.2f", can.estimatedPrice))
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.monsterGreen)
            Text((can.editionTags + can.specialTags + can.flavourTags).map(\.name).joined(separator: ", "))
                .font(.caption)
                .foregroundStyle(Color.monsterSecondaryText)
                .lineLimit(3)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 12))
    }
}

struct YearReviewShareCard: View {
    let summary: YearReviewSummary
    let style: SippedShareCardStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Label("Sipped", systemImage: "bolt.fill")
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(style.theme.accent)
                Spacer()
                Text(verbatim: String(summary.year))
                    .font(.title2.weight(.bold))
                    .foregroundStyle(style.mutedText)
            }

            Text("Year in Review")
                .font(.system(size: 42, weight: .heavy, design: .rounded))
                .foregroundStyle(style.primaryText)
                .lineLimit(2)
                .minimumScaleFactor(0.82)

            VStack(spacing: 12) {
                shareMetric("Total cans", "\(summary.totalCans)", "bolt.fill", style.theme.accent)
                shareMetric("Top flavour", summary.topFlavour, "tag.fill", style.palette.flavourTag)
                shareMetric("Top rated", summary.topRated, "star.fill", style.palette.rating)
                shareMetric("Longest streak", "\(summary.longestStreak) days", "calendar.badge.checkmark", style.palette.success)
                shareMetric("Estimated spend", String(format: "£%.2f", summary.estimatedSpend), "sterlingsign.circle.fill", style.theme.accent)
            }

            Spacer()
        }
        .padding(28)
        .background(SippedShareCardBackground(style: style))
    }

    private func shareMetric(_ label: String, _ value: String, _ systemImage: String, _ color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.headline.weight(.bold))
                .foregroundStyle(color)
                .frame(width: 36, height: 36)
                .background(color.opacity(0.18), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(style.subtleText)
                    .lineLimit(1)
                Text(value)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(style.primaryText)
                    .lineLimit(2)
                    .minimumScaleFactor(0.72)
            }
            Spacer()
        }
        .padding(14)
        .background(style.overlaySurface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(style.surfaceStroke, lineWidth: 1)
        )
    }
}

struct YearReviewView: View {
    let summary: YearReviewSummary
    let shareImage: Image?

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                StatsCard(
                    title: "Year in Review",
                ) {
                    VStack(alignment: .leading, spacing: 12) {
                        // The year chip keeps the review anchored to a plain numeric year so the heading never depends on locale formatting.
                        HStack(spacing: 10) {
                            yearChip(year: summary.year)
                            if summary.isRecordTotalCans || summary.isRecordTopRated || summary.isRecordLongestStreak || summary.isRecordEstimatedSpend {
                                RecordBadgePill(text: "New record", playsHaptic: false)
                            }
                        }

                        FlowLayout(spacing: 8, lineSpacing: 8) {
                            recordLegendChip(color: .monsterGreen, label: "Cans / spend")
                            recordLegendChip(color: .statYellow, label: "Rating")
                            recordLegendChip(color: .successGreen, label: "Streak")
                        }

                        HStack(spacing: 10) {
                            ReviewMetric(label: "Cans", value: "\(summary.totalCans)", systemImage: "bolt.fill", color: .monsterGreen, numericValue: Double(summary.totalCans), isRecord: summary.isRecordTotalCans)
                            ReviewMetric(label: "Top Flavour", value: summary.topFlavour, systemImage: "tag.fill", color: .flavourTag)
                            ReviewMetric(label: "Best Rated", value: summary.topRated, systemImage: "star.fill", color: .statYellow, isRecord: summary.isRecordTopRated)
                            ReviewMetric(label: "Streak", value: "\(summary.longestStreak)d", systemImage: "calendar.badge.checkmark", color: .successGreen, numericValue: Double(summary.longestStreak), isRecord: summary.isRecordLongestStreak)
                        }

                        HStack(spacing: 10) {
                            ReviewMetric(
                                label: "Estimated Spend",
                                value: String(format: "£%.2f", summary.estimatedSpend),
                                systemImage: "sterlingsign.circle.fill",
                                color: .monsterGreen,
                                numericValue: summary.estimatedSpend,
                                numericStyle: .currency(code: "GBP"),
                                isRecord: summary.isRecordEstimatedSpend
                            )
                        }

                        if let shareImage {
                            ShareLink(
                                item: shareImage,
                                preview: SharePreview("Sipped \(summary.year) Review", image: shareImage)
                            ) {
                                Label("Share Year in Review", systemImage: "square.and.arrow.up")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Year in Review")
        .sippedInlineNavigationTitle()
        .sippedScreenBackground()
        .sippedThemeResponsive()
    }

    private func yearChip(year: Int) -> some View {
        Text(verbatim: String(year))
            .font(.subheadline.weight(.bold))
            .foregroundStyle(Color.monsterPrimaryText)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.monsterCardElevated, in: Capsule())
            .overlay(
                Capsule()
                    .stroke(Color.monsterSurfaceStroke, lineWidth: 1)
            )
            .monospacedDigit()
    }

    private func recordLegendChip(color: Color, label: String) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.monsterSecondaryText)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(color.opacity(0.08), in: Capsule())
        .overlay(
            Capsule()
                .stroke(color.opacity(0.26), lineWidth: 1)
        )
    }
}

struct MonthlyReportView: View {
    let cans: [Can]
    @Binding private var navigationPath: [Can]

    init(cans: [Can], navigationPath: Binding<[Can]>) {
        self.cans = cans
        self._navigationPath = navigationPath
    }

    private var monthlyReportRows: [MonthlyReportRow] {
        let calendar = Calendar.current
        let drankCans = cans.filter { $0.status == .drank }
        let grouped = Dictionary(grouping: drankCans) { can in
            calendar.dateInterval(of: .month, for: can.dateDrank ?? can.dateAdded)?.start ?? calendar.startOfDay(for: can.dateAdded)
        }

        return grouped.map { monthStart, monthCans in
            let ratings = monthCans.map(\.rating).filter { $0 > 0 }
            let average = ratings.isEmpty ? 0 : ratings.reduce(0, +) / Double(ratings.count)
            let newFlavours = Set(monthCans.flatMap { $0.flavourTags.map(\.persistentModelID) }).count
            return MonthlyReportRow(
                monthDate: monthStart,
                month: monthStart.formatted(.dateTime.month(.abbreviated).year()),
                count: monthCans.count,
                averageRating: average,
                newFlavours: newFlavours
            )
        }
        .sorted { $0.monthDate > $1.monthDate }
        .prefix(6)
        .map { $0 }
    }

    var body: some View {
        let mostCans = monthlyReportRows.map(\.count).max() ?? 0
        let bestAverage = monthlyReportRows
            .filter { $0.averageRating > 0 }
            .map(\.averageRating)
            .max() ?? 0

        ScrollView {
            VStack(spacing: 18) {
                StatsCard(title: "Monthly Report Card") {
                    VStack(spacing: 10) {
                        // The legend explains the two record colours so the monthly rows stay compact without feeling cryptic.
                        HStack(spacing: 10) {
                            monthlyRecordLegendChip(color: .monsterGreen, label: "Most cans")
                            monthlyRecordLegendChip(color: .statYellow, label: "Best average")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        ForEach(monthlyReportRows) { row in
                            monthRow(
                                row,
                                isMostCans: row.count == mostCans && mostCans > 0,
                                isBestAverage: row.averageRating > 0 && row.averageRating == bestAverage
                            )
                        }

                        NavigationLink {
                            MonthlyBreakdownView(cans: cans, navigationPath: $navigationPath)
                        } label: {
                            HStack {
                                Text("View full breakdown")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.monsterGreen)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.monsterGreen.opacity(0.7))
                            }
                            .padding(10)
                            .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Monthly Report")
        .sippedInlineNavigationTitle()
        .sippedScreenBackground()
        .sippedThemeResponsive()
    }

    private func monthlyRecordLegendChip(color: Color, label: String) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.monsterSecondaryText)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(color.opacity(0.08), in: Capsule())
        .overlay(
            Capsule()
                .stroke(color.opacity(0.26), lineWidth: 1)
        )
    }

    private func monthRow(_ row: MonthlyReportRow, isMostCans: Bool, isBestAverage: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.month)
                        .font(.subheadline.weight(.bold))
                    HStack(spacing: 6) {
                        RollingRecordNumber(value: Double(row.count), style: .integer, isActive: isMostCans)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.monsterSecondaryText)
                        Text("can\(row.count == 1 ? "" : "s")")
                            .font(.caption)
                            .foregroundStyle(Color.monsterSecondaryText)
        }
    }

                Spacer()

                if isMostCans || isBestAverage {
                    RecordBadgePill(
                        text: "New record",
                        accent: isBestAverage && !isMostCans ? .statYellow : .monsterGreen,
                        playsHaptic: false
                    )
                }
            }

            HStack(spacing: 10) {
                StarRatingDisplay(rating: row.averageRating, size: 12, spacing: 1)
                Text("\(row.newFlavours) new flavours")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.flavourTag)
            }
        }
        .padding(10)
        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 10))
        .shadow(color: (isMostCans || isBestAverage) ? Color.monsterGreen.opacity(0.12) : .clear, radius: (isMostCans || isBestAverage) ? 10 : 0, y: 3)
    }
}

struct SillyScoreShareCard: View {
    let can: Can
    let average: Double?
    let style: SippedShareCardStyle

    private var rows: [SillyScoreMetric] {
        [
            SillyScoreMetric(title: "Taste", systemImage: "mouth.fill", value: can.tasteRating, color: style.palette.rating),
            SillyScoreMetric(title: "Can Design", systemImage: "paintpalette.fill", value: can.canDesignRating, color: style.palette.flavourTag),
            SillyScoreMetric(title: "Chaos", systemImage: "sparkles", value: can.chaosRating, color: style.palette.danger),
            SillyScoreMetric(title: "Attachment", systemImage: "heart.fill", value: can.emotionalAttachmentRating, color: style.palette.warning),
            SillyScoreMetric(title: "Silly Avg", systemImage: "star.circle.fill", value: average, color: style.theme.accent)
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Label("Sipped", systemImage: "bolt.fill")
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(style.theme.accent)
                Spacer()
                Text("Silly Stats")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(style.mutedText)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(can.name)
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(style.primaryText)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                Text("Silly Scorecard")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(style.theme.accent)
            }

            VStack(spacing: 12) {
                ForEach(rows) { row in
                    HStack(spacing: 12) {
                        Image(systemName: row.systemImage)
                            .font(.headline.weight(.bold))
                            .foregroundStyle(row.color)
                            .frame(width: 36, height: 36)
                            .background(row.color.opacity(0.18), in: RoundedRectangle(cornerRadius: 9))

                        VStack(alignment: .leading, spacing: 4) {
                            Text(row.title)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(style.subtleText)
                                .lineLimit(1)
                            if let value = row.value {
                                StarRatingDisplay(rating: value, size: 14, spacing: 2)
                            } else {
                                Text("Not rated")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(style.mutedText)
                            }
                        }

                        Spacer()

                        Text(row.value.map { String(format: "%.1f", $0) } ?? "-")
                            .font(.title2.weight(.heavy))
                            .foregroundStyle(style.primaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(14)
                    .background(style.overlaySurface, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(style.surfaceStroke, lineWidth: 1)
                    )
                }
            }

            Spacer()
        }
        .padding(28)
        .background(SippedShareCardBackground(style: style))
    }
}

struct RatingVsSillyAverageShareCard: View {
    let rows: [DrinkRatingComparison]
    let style: SippedShareCardStyle

    private var drinkCount: Int {
        Set(rows.map { $0.can.persistentModelID }).count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                Label("Sipped", systemImage: "bolt.fill")
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(style.theme.accent)
                Spacer()
                Text("Rating vs Silly Avg")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(style.mutedText)
            }

            Text("Main rating compared with average silly score")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(style.mutedText)

            Chart(rows) { row in
                BarMark(
                    x: .value("Score", row.score),
                    y: .value("Drink", row.can.name),
                    height: .fixed(9)
                )
                .foregroundStyle(by: .value("Score Type", row.series))
                .position(by: .value("Score Type", row.series))
                .cornerRadius(3)
                .annotation(position: .trailing) {
                    Text(String(format: "%.1f", row.score))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(style.primaryText)
                }
            }
            .chartForegroundStyleScale([
                "Rating": style.palette.rating,
                "Silly Avg": style.theme.accent
            ])
            .chartXAxis {
                AxisMarks(values: Array(stride(from: 0.0, through: 5.0, by: 1.0))) { _ in
                    AxisGridLine().foregroundStyle(style.primaryText.opacity(0.12))
                    AxisValueLabel().foregroundStyle(style.mutedText)
                }
            }
            .chartYAxis {
                AxisMarks { _ in
                    AxisValueLabel().foregroundStyle(style.mutedText)
                }
            }
            .chartXScale(domain: 0...5)
            .chartLegend(position: .bottom, alignment: .center)
            .frame(height: max(240, CGFloat(drinkCount) * 34))

            Spacer(minLength: 0)
        }
        .padding(26)
        .background(SippedShareCardBackground(style: style))
    }
}

struct CalendarDayPopover: View {
    let date: Date
    let cans: [Can]
    let onSelectCan: (Can) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(date.formatted(date: .abbreviated, time: .omitted))
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.monsterSecondaryText)

            ForEach(cans, id: \.persistentModelID) { can in
                Button {
                    onSelectCan(can)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "bolt.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color.monsterGreen)
                        Text(can.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.monsterPrimaryText)
                        if can.rating > 0 {
                            Spacer()
                            StarRatingDisplay(rating: can.rating, size: 10, spacing: 2)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .presentationCompactAdaptation(.popover)
    }
}

struct StatsCard<Content: View>: View {
    let title: String
    var initiallyCollapsed: Bool = false
    var recordBadge: String? = nil
    var recordAccent: Color = .monsterGreen
    @ViewBuilder var content: () -> Content
    @State private var isCollapsed: Bool = false

    init(
        title: String,
        initiallyCollapsed: Bool = false,
        recordBadge: String? = nil,
        recordAccent: Color = .monsterGreen,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.initiallyCollapsed = initiallyCollapsed
        self.recordBadge = recordBadge
        self.recordAccent = recordAccent
        self._isCollapsed = State(initialValue: initiallyCollapsed)
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isCollapsed ? 0 : 12) {
            Button {
                SippedHaptics.selection()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    isCollapsed.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(Color.monsterPrimaryText)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.monsterSecondaryText)
                        .rotationEffect(.degrees(isCollapsed ? -90 : 0))
                        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isCollapsed)
                }
                .contentShape(Rectangle())
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)

            if !isCollapsed {
                content()
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .sippedCardStyle(cornerRadius: 20)
        .shadow(color: recordBadge == nil ? .clear : recordAccent.opacity(0.16), radius: recordBadge == nil ? 0 : 14, x: 0, y: 4)
        .overlay(alignment: .topTrailing) {
            if let recordBadge {
                RecordBadgePill(text: recordBadge, accent: recordAccent)
                    .padding(.top, 10)
                    .padding(.trailing, 12)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isCollapsed)
    }
}

struct MonthlyBreakdownView: View {
    let cans: [Can]
    @Binding private var navigationPath: [Can]

    init(cans: [Can], navigationPath: Binding<[Can]>) {
        self.cans = cans
        self._navigationPath = navigationPath
    }

    private struct MonthSection: Identifiable {
        let monthDate: Date
        let label: String
        let cans: [Can]
        let averageRating: Double
        let topFlavour: String?
        var id: Date { monthDate }
    }

    private var sections: [MonthSection] {
        let calendar = Calendar.current
        let drankCans = cans.filter { $0.status == .drank }
        let grouped = Dictionary(grouping: drankCans) { can in
            calendar.dateInterval(of: .month, for: can.dateDrank ?? can.dateAdded)?.start
                ?? calendar.startOfDay(for: can.dateAdded)
        }
        return grouped.map { monthStart, monthCans in
            let ratings = monthCans.map(\.rating).filter { $0 > 0 }
            let avg = ratings.isEmpty ? 0.0 : ratings.reduce(0, +) / Double(ratings.count)
            var flavourCounts: [String: Int] = [:]
            for can in monthCans {
                for tag in can.flavourTags { flavourCounts[tag.name, default: 0] += 1 }
            }
            let topFlavour = flavourCounts.max(by: { $0.value < $1.value })?.key
            return MonthSection(
                monthDate: monthStart,
                label: monthStart.formatted(.dateTime.month(.wide).year()),
                cans: monthCans.sorted { ($0.dateDrank ?? $0.dateAdded) > ($1.dateDrank ?? $1.dateAdded) },
                averageRating: avg,
                topFlavour: topFlavour
            )
        }
        .sorted { $0.monthDate > $1.monthDate }
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                ForEach(sections) { section in
                    monthCard(for: section)
                }
            }
            .padding()
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Monthly Breakdown")
        .sippedInlineNavigationTitle()
        .sippedScreenBackground()
        .sippedThemeResponsive()
    }

    private func monthCard(for section: MonthSection) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(section.label)
                        .font(.headline.weight(.bold))
                    HStack(spacing: 10) {
                        Label {
                            Text(verbatim: "\(section.cans.count) can\(section.cans.count == 1 ? "" : "s")")
                        } icon: {
                            Image(systemName: "bolt.fill")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.monsterGreen)
                        if section.averageRating > 0 {
                            StarRatingDisplay(rating: section.averageRating, size: 10, spacing: 1)
                        }
                    }
                }
                Spacer()
                if let topFlavour = section.topFlavour {
                    Text(topFlavour)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.monsterInverseText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.flavourTag, in: Capsule())
                }
            }

            Divider()

            VStack(spacing: 6) {
                ForEach(section.cans, id: \.persistentModelID) { can in
                    Button {
                        navigationPath.append(can)
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(can.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.monsterPrimaryText)
                                Text(BrandRegistry.supported.definition(for: can.resolvedBrandID)?.displayName
                                    ?? "Unknown brand (\(can.resolvedBrandID.rawValue))")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color.monsterSecondaryText)
                                if let date = can.dateDrank {
                                    Text(date.formatted(.dateTime.day().month(.abbreviated)))
                                        .font(.caption)
                                        .foregroundStyle(Color.monsterSecondaryText)
                                }
                            }
                            Spacer()
                            if can.rating > 0 {
                                StarRatingDisplay(rating: can.rating, size: 10, spacing: 1)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.monsterSecondaryText)
                        }
                        .padding(10)
                        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .sippedCardStyle(cornerRadius: 16)
    }
}
