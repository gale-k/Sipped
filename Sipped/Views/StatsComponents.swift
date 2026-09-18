import SwiftUI
import SwiftData
import Charts
#if os(iOS)
import UIKit
#endif

enum StatsChartTapSelectionDimension {
    case x
    case y
    case angle
}

private struct PhoneChartTapSelectionModifier: ViewModifier {
    let dimension: StatsChartTapSelectionDimension

    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .phone {
            content.chartOverlay { proxy in
                GeometryReader { geometry in
                    Rectangle()
                        .fill(.clear)
                        .contentShape(Rectangle())
                        // A spatial tap preserves the native hold-and-drag chart selection while
                        // adding the ordinary, location-aware tap expected on an iPhone.
                        .simultaneousGesture(
                            SpatialTapGesture()
                                .onEnded { value in
                                    selectChartValue(
                                        at: value.location,
                                        proxy: proxy,
                                        geometry: geometry
                                    )
                                }
                        )
                }
            }
        } else {
            // iPad and macOS keep Swift Charts' native interaction exactly as it was.
            content
        }
        #else
        content
        #endif
    }

    #if os(iOS)
    private func selectChartValue(
        at location: CGPoint,
        proxy: ChartProxy,
        geometry: GeometryProxy
    ) {
        guard let plotFrameAnchor = proxy.plotFrame else { return }
        let plotFrame = geometry[plotFrameAnchor]
        guard plotFrame.contains(location) else { return }

        // ChartProxy expects positions relative to the plot itself, while SpatialTapGesture
        // reports its location in the complete chart overlay (including axes and legends).
        let plotLocation = CGPoint(
            x: location.x - plotFrame.minX,
            y: location.y - plotFrame.minY
        )
        switch dimension {
        case .x:
            proxy.selectXValue(at: plotLocation.x)
        case .y:
            proxy.selectYValue(at: plotLocation.y)
        case .angle:
            proxy.selectAngleValue(at: proxy.angle(at: plotLocation))
        }
    }
    #endif
}

extension View {
    func sippedPhoneChartTapSelection(
        _ dimension: StatsChartTapSelectionDimension
    ) -> some View {
        // Centralising the adapter keeps every selectable Stats chart consistent and limits the
        // extra gesture to phones without changing any chart's existing selection binding.
        modifier(PhoneChartTapSelectionModifier(dimension: dimension))
    }
}

struct TimelineSelectionSummary: View {
    let selection: TimelineSelection?

    var body: some View {
        HStack {
            if let selection {
                Text(selection.date.formatted(date: .abbreviated, time: .omitted))
                    .foregroundStyle(SippedThemeColor.primaryText)
                Spacer()
                Label("\(selection.boughtCount) Bought", systemImage: "circle.fill")
                    .foregroundStyle(SippedThemeColor.warningText)
                Label("\(selection.drankCount) Drank", systemImage: "circle.fill")
                    .foregroundStyle(SippedThemeColor.successText)
            } else {
                Text(" ")
                Spacer()
            }
        }
        .font(.caption)
        .padding(8)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(SippedThemeColor.primaryText.opacity(0.12), lineWidth: 1)
        )
    }
}

struct StatusDrilldownPopover: View {
    let bucket: StatusBucket
    let cans: [Can]
    let openDrink: (Can) -> Void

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
                        .foregroundStyle(SippedThemeColor.primaryText)
                    Spacer()
                    Text("\(bucket.count) can\(bucket.count == 1 ? "" : "s")")
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }

                if !cans.isEmpty {
                    Divider().opacity(0.4)
                    ForEach(Array(cans.prefix(5))) { can in
                        Button {
                            // The parent Stats view owns the typed AppRoute path and captures this
                            // exact live record before encoding its stable brand-and-backup identity.
                            openDrink(can)
                        } label: {
                            Text(can.name)
                                .lineLimit(1)
                                .foregroundStyle(SippedThemeColor.primaryText)
                        }
                        .buttonStyle(.plain)
                    }
                    if cans.count > 5 {
                        Text("+ \(cans.count - 5) more")
                            .foregroundStyle(SippedThemeColor.secondaryText.opacity(0.7))
                    }
                }
            }
        }
        .font(.caption)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(bucket.status.tint.opacity(0.25), lineWidth: 1)
        )
        .accessibilityIdentifier("stats.status-drilldown-popover")
    }
}

struct CategoryDrinksPopover: View {
    let title: String
    let cans: [Can]
    let openDrink: (Can) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .fontWeight(.bold)
                .foregroundStyle(SippedThemeColor.primaryText)

            ForEach(Array(cans.prefix(6))) { can in
                Button {
                    // Delegate navigation to Stats so this reusable popover never publishes a
                    // SwiftData model value into the AppRoute-only NavigationStack.
                    openDrink(can)
                } label: {
                    Text(can.name)
                        .lineLimit(1)
                        .foregroundStyle(SippedThemeColor.primaryText)
                }
                .buttonStyle(.plain)
            }

            if cans.count > 6 {
                Text("+ \(cans.count - 6) more")
                    .foregroundStyle(SippedThemeColor.secondaryText)
            }
        }
        .font(.caption)
        .padding(8)
        .frame(maxWidth: 220, alignment: .leading)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(SippedThemeColor.primaryText.opacity(0.12), lineWidth: 1)
        )
        .accessibilityIdentifier("stats.category-drinks-popover")
    }
}

struct SillyRatingBreakdownPopover: View {
    let details: SillyRatingBreakdownDetails
    let openDrink: (Can) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(details.ratingLabel)
                .fontWeight(.bold)
                .foregroundStyle(SippedThemeColor.primaryText)

            ratingSection(title: "Rating", values: details.mainRatings, color: SippedThemeColor.rating)
            ratingSection(title: "Silly Avg", values: details.sillyAverages, color: SippedThemeColor.accent)
        }
        .font(.caption)
        .padding(8)
        .frame(maxWidth: 280, alignment: .leading)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(SippedThemeColor.primaryText.opacity(0.12), lineWidth: 1)
        )
    }

    @ViewBuilder
    // Keeping the section generic over ShapeStyle lets the live semantic theme colour flow
    // through the popover without resolving it through the legacy global theme singleton.
    private func ratingSection<Style: ShapeStyle>(
        title: String,
        values: [SillyRatingDrinkValue],
        color: Style
    ) -> some View {
        if !values.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .fontWeight(.semibold)
                    .foregroundStyle(color)

                ForEach(Array(values.prefix(6))) { value in
                    Button {
                        // Rating rows carry the live Can selected by the chart; the Stats owner
                        // converts it to the one supported typed route without losing duplicates.
                        openDrink(value.can)
                    } label: {
                        HStack(spacing: 8) {
                            Text(value.displayName)
                                .lineLimit(1)
                                .foregroundStyle(SippedThemeColor.primaryText)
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
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }
            }
        }
    }
}

// Lightweight group labels give the lazy Stats rows hierarchy without enclosing another stack of
// cards. Full-height text keeps the same reading order at accessibility sizes and on wide windows.
struct StatsSectionHeading: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.title3.weight(.bold))
                .foregroundStyle(SippedThemeColor.primaryText)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }
}

struct SummaryStat: View {
    let label: String
    let systemImage: String
    let count: Int
    let color: SippedThemeColor.Role
    var isRecord: Bool = false

    var body: some View {
        let semanticColor = SippedThemeColor(color)
        let semanticText = SippedThemeColor.text(for: color)
        VStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.caption.weight(.bold))
                .foregroundStyle(semanticText)
            RollingRecordNumber(value: Double(count), style: .integer, isActive: isRecord)
                .font(.title3.weight(.bold))
                .foregroundStyle(SippedThemeColor.primaryText)
            Text(label)
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(semanticColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        // Colour and typography distinguish metrics without outlining every nested value tile.
        .shadow(color: semanticColor.opacity(isRecord ? 0.16 : 0), radius: isRecord ? 10 : 0, y: 3)
        .sippedThemeResponsive()
    }
}

struct MeasurementStat: View {
    let label: String
    let systemImage: String
    let value: String
    let color: SippedThemeColor.Role
    var numericValue: Double?
    var numericStyle: RecordNumberStyle = .integer
    var isRecord: Bool = false

    var body: some View {
        let semanticColor = SippedThemeColor(color)
        let semanticText = SippedThemeColor.text(for: color)
        VStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.caption.weight(.bold))
                .foregroundStyle(semanticText)
            if let numericValue {
                RollingRecordNumber(value: numericValue, style: numericStyle, isActive: isRecord)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(SippedThemeColor.primaryText)
            } else {
                Text(value)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(SippedThemeColor.primaryText)
            }
            Text(label)
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
        }
        .frame(minWidth: 150, maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(semanticColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(semanticColor.opacity(0.45), lineWidth: 1.5)
        )
        .shadow(color: semanticColor.opacity(isRecord ? 0.16 : 0), radius: isRecord ? 10 : 0, y: 3)
    }
}

struct MeasurementStatGrid: View {
    let items: [MeasurementStatItem]
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // An adaptive grid keeps the cards visible on narrow phones while still expanding to
    // multiple columns on wider layouts like iPad and Mac.
    private var columns: [GridItem] {
        // At accessibility sizes, each measurement owns a full row for its value and label.
        if dynamicTypeSize.isAccessibilitySize {
            return [GridItem(.flexible(), alignment: .top)]
        }
        return [GridItem(.adaptive(minimum: 150), spacing: 10, alignment: .top)]
    }

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
            statCards
        }
        .frame(maxWidth: .infinity)
        // Refresh the whole grid on theme changes instead of assigning the same ID to
        // every repeated card, which confuses LazyVGrid's child identity tracking.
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
    @ViewBuilder var content: (Double) -> Content

    var body: some View {
        // Charts are inserted as the surrounding Stats scroll approaches them. Rendering their
        // final values once avoids rebuilding every mark for 0.7 seconds while the user's gesture
        // is active; card expansion still keeps its lightweight spring transition in StatsCard.
        content(1.0)
    }
}

struct TopRatingCard: View {
    let title: String
    let bucket: AverageRatingBucket
    var isRecord: Bool = false

    var body: some View {
        let semanticColor = SippedThemeColor(bucket.color)
        let semanticText = SippedThemeColor.text(for: bucket.color)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "crown.fill")
                    .foregroundStyle(semanticText)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    // Compacting the label keeps “Top Edition” and “Top Flavour” intact
                    // when the two summary cards share one phone-width row.
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .allowsTightening(true)
                Spacer(minLength: 2)
                if isRecord {
                    // The top summary cards only need a tiny celebratory marker, not the full text pill.
                    RecordEmojiBadge(accent: bucket.color)
                }
            }

            Text(bucket.category)
                .font(.headline.weight(.bold))
                // Both paired cards reserve two compact lines, so the distinguishing part of a
                // long edition remains visible without giving the siblings different heights.
                .lineLimit(2, reservesSpace: true)
                .minimumScaleFactor(0.82)
                .allowsTightening(true)

            HStack(spacing: 8) {
                StarRatingDisplay(rating: bucket.average, size: 13, spacing: 1)
                RollingRecordNumber(value: bucket.average, style: .oneDecimal, isActive: isRecord)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(semanticText)
            }

            Text("\(bucket.count) rated drink\(bucket.count == 1 ? "" : "s")")
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(semanticColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(semanticColor.opacity(0.3), lineWidth: 1)
        )
        .shadow(color: semanticColor.opacity(isRecord ? 0.16 : 0), radius: isRecord ? 12 : 0, y: 4)
    }
}

struct SillyHighlightCard: View {
    let highlight: SillyHighlight
    let isSelected: Bool
    let appearDelay: Double
    let animateIn: Bool
    let onSelect: () -> Void

    var body: some View {
        let semanticColor = SippedThemeColor(highlight.color)
        let semanticText = SippedThemeColor.text(for: highlight.color)
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: highlight.systemImage)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(semanticText)
                        .frame(width: 34, height: 34)
                        .background(semanticColor.opacity(isSelected ? 0.24 : 0.14), in: RoundedRectangle(cornerRadius: 9))
                    Text(highlight.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(semanticText)
                    }
                }

                if let can = highlight.can {
                    Text(highlight.canDisplayName ?? can.name)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(2)
                        .foregroundStyle(SippedThemeColor.primaryText)

                    if let value = highlight.value {
                        HStack(spacing: 6) {
                            StarRatingDisplay(rating: value, size: 11, spacing: 1)
                            Text(String(format: "%.1f", value))
                                .font(.caption.weight(.bold))
                                .foregroundStyle(semanticText)
                        }
                    }
                } else {
                    Text(highlight.unlockPrompt)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
            .padding(12)
            .background(
                SippedAdaptiveLinearGradient(
                    stops: [
                        .semantic(semanticColor.opacity(isSelected ? 0.24 : 0.13)),
                        .semantic(SippedThemeColor.elevatedCard.opacity(0.96))
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 12)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(semanticColor.opacity(isSelected ? 0.65 : 0.28), lineWidth: isSelected ? 2 : 1)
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
        let semanticColor = SippedThemeColor(highlight.color)
        let semanticText = SippedThemeColor.text(for: highlight.color)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: highlight.systemImage)
                    .foregroundStyle(semanticText)
                Text(highlight.title)
                    .font(.subheadline.weight(.bold))
                Spacer()
            }

            Text(highlight.unlockPrompt)
                .foregroundStyle(SippedThemeColor.secondaryText)

            Text("Criteria: \(highlight.criteria)")
                .fontWeight(.semibold)
                .foregroundStyle(semanticText)
        }
        .font(.caption)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(semanticColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(semanticColor.opacity(0.28), lineWidth: 1)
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
                    .background(SippedThemeColor.card.opacity(0.7), in: Capsule())
            }
            .foregroundStyle(isSelected ? SippedThemeColor.onAccent : SippedThemeColor.primaryText)
            .padding(.vertical, 10)
            .padding(.horizontal, 14)
            .background(isSelected ? SippedThemeColor.accent : SippedThemeColor.card, in: Capsule())
            .overlay(
                Capsule()
                    .stroke(
                        isSelected
                            ? AnyShapeStyle(Color.clear)
                            : AnyShapeStyle(SippedThemeColor.strongSurfaceStroke),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
    }
}

struct SillyAwardsShareCard: View {
    let highlights: [SillyHighlightShareSnapshot]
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
                        let highlightColor = style.semanticColor(highlight.color)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Image(systemName: highlight.systemImage)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(highlightColor)
                                    .frame(width: 28, height: 28)
                                    .background(highlightColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
                                Text(highlight.title)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(style.subtleText)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }

                            Text(highlight.displayText)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(style.primaryText)
                                .lineLimit(2)
                                .minimumScaleFactor(0.8)

                            Text(highlight.criteria)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(highlightColor)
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
            SillyScoreMetric(title: "Taste", systemImage: "mouth.fill", value: can.tasteRating, color: .rating),
            SillyScoreMetric(title: "Design", systemImage: "paintpalette.fill", value: can.canDesignRating, color: .flavourTag),
            SillyScoreMetric(title: "Chaos", systemImage: "sparkles", value: can.chaosRating, color: .danger),
            SillyScoreMetric(title: "Attachment", systemImage: "heart.fill", value: can.emotionalAttachmentRating, color: .warning),
            SillyScoreMetric(title: "Silly Avg", systemImage: "star.circle.fill", value: average, color: .accent)
        ]
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], spacing: 10) {
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 8) {
                    Label(row.title, systemImage: row.systemImage)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SippedThemeColor(row.color))
                    if let value = row.value {
                        StarRatingDisplay(rating: value, size: 12, spacing: 1)
                        Text(String(format: "%.1f", value))
                            .font(.title3.weight(.bold))
                    } else {
                        Text("Not rated")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(SippedThemeColor.secondaryText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }
}

struct ReviewMetric: View {
    let label: String
    let value: String
    let systemImage: String
    let color: SippedThemeColor.Role
    var numericValue: Double?
    var numericStyle: RecordNumberStyle = .integer
    var isRecord: Bool = false

    var body: some View {
        let semanticColor = SippedThemeColor(color)
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: systemImage)
                .font(.headline.weight(.bold))
                .foregroundStyle(semanticColor)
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
                .foregroundStyle(SippedThemeColor.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
        .padding(12)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
        .sippedThemeResponsive()
        .shadow(color: semanticColor.opacity(isRecord ? 0.16 : 0), radius: isRecord ? 10 : 0, y: 3)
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
                .foregroundStyle(SippedThemeColor.secondaryText)
            Text(can.displaySizeDescription)
                .font(.caption.weight(.semibold))
            Text(String(format: "£%.2f", can.estimatedPrice))
                .font(.caption.weight(.semibold))
                .foregroundStyle(SippedThemeColor.accentText)
            Text((can.editionTags + can.specialTags + can.flavourTags).map(\.name).joined(separator: ", "))
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .lineLimit(3)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 12))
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
    let scope: BrandScope

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage(SippedShareCardStyle.themeStorageKey) private var shareCardThemeRawValue: String = ""
    @AppStorage(SippedAppTheme.storageKey) private var globalThemeRawValue: String = SippedAppTheme.classic.rawValue
    @AppStorage(SippedShareCardAppearanceMode.storageKey) private var shareCardAppearanceRawValue: String = SippedShareCardAppearanceMode.dark.rawValue

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                StatsCard(
                    // The navigation bar already names the destination; this card describes the
                    // review content instead of repeating the page title directly underneath it.
                    title: "Review Highlights",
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
                            recordLegendChip(color: .accent, label: "Cans / spend")
                            recordLegendChip(color: .rating, label: "Rating")
                            recordLegendChip(color: .success, label: "Streak")
                        }

                        HStack(spacing: 10) {
                            ReviewMetric(label: "Cans", value: "\(summary.totalCans)", systemImage: "bolt.fill", color: .accent, numericValue: Double(summary.totalCans), isRecord: summary.isRecordTotalCans)
                            ReviewMetric(label: "Top Flavour", value: summary.topFlavour, systemImage: "tag.fill", color: .flavourTag)
                            ReviewMetric(label: "Best Rated", value: summary.topRated, systemImage: "star.fill", color: .rating, isRecord: summary.isRecordTopRated)
                            ReviewMetric(label: "Streak", value: "\(summary.longestStreak)d", systemImage: "calendar.badge.checkmark", color: .success, numericValue: Double(summary.longestStreak), isRecord: summary.isRecordLongestStreak)
                        }

                        HStack(spacing: 10) {
                            ReviewMetric(
                                label: "Estimated Spend",
                                value: String(format: "£%.2f", summary.estimatedSpend),
                                systemImage: "sterlingsign.circle.fill",
                                color: .accent,
                                numericValue: summary.estimatedSpend,
                                numericStyle: .currency(code: "GBP"),
                                isRecord: summary.isRecordEstimatedSpend
                            )
                        }

                        ShareLink(
                            item: shareExport,
                            preview: SharePreview(
                                "Sipped \(summary.year) Review",
                                icon: Image(systemName: "bolt.fill")
                            )
                        ) {
                            Label("Share Year in Review", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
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

    private var shareExport: ShareImageExport {
        ShareImageExport.yearReview(
            summary,
            scope: scope,
            configuration: ShareImageRenderConfiguration.observed(
                shareThemeRawValue: shareCardThemeRawValue,
                globalThemeRawValue: globalThemeRawValue,
                appearanceRawValue: shareCardAppearanceRawValue,
                dynamicType: dynamicTypeSize
            )
        )
    }

    private func yearChip(year: Int) -> some View {
        Text(verbatim: String(year))
            .font(.subheadline.weight(.bold))
            .foregroundStyle(SippedThemeColor.primaryText)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(SippedThemeColor.elevatedCard, in: Capsule())
            .overlay(
                Capsule()
                    .stroke(SippedThemeColor.surfaceStroke, lineWidth: 1)
            )
            .monospacedDigit()
    }

    private func recordLegendChip(color: SippedThemeColor.Role, label: String) -> some View {
        let semanticColor = SippedThemeColor(color)
        return HStack(spacing: 6) {
            Circle()
                .fill(semanticColor)
                .frame(width: 8, height: 8)
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(SippedThemeColor.secondaryText)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(semanticColor.opacity(0.08), in: Capsule())
        .overlay(
            Capsule()
                .stroke(semanticColor.opacity(0.26), lineWidth: 1)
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
                            monthlyRecordLegendChip(color: .accent, label: "Most cans")
                            monthlyRecordLegendChip(color: .rating, label: "Best average")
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
                                    .foregroundStyle(SippedThemeColor.accentText)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(SippedThemeColor.accent.opacity(0.7))
                            }
                            .padding(10)
                            .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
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

    private func monthlyRecordLegendChip(color: SippedThemeColor.Role, label: String) -> some View {
        let semanticColor = SippedThemeColor(color)
        return HStack(spacing: 6) {
            Circle()
                .fill(semanticColor)
                .frame(width: 8, height: 8)
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(SippedThemeColor.secondaryText)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(semanticColor.opacity(0.08), in: Capsule())
        .overlay(
            Capsule()
                .stroke(semanticColor.opacity(0.26), lineWidth: 1)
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
                            .foregroundStyle(SippedThemeColor.secondaryText)
                        Text("can\(row.count == 1 ? "" : "s")")
                            .font(.caption)
                            .foregroundStyle(SippedThemeColor.secondaryText)
        }
    }

                Spacer()

                if isMostCans || isBestAverage {
                    RecordBadgePill(
                        text: "New record",
                        accent: isBestAverage && !isMostCans ? .rating : .accent,
                        playsHaptic: false
                    )
                }
            }

            HStack(spacing: 10) {
                StarRatingDisplay(rating: row.averageRating, size: 12, spacing: 1)
                Text("\(row.newFlavours) new flavours")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.flavourTag)
            }
        }
        .padding(10)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
        .shadow(
            color: SippedThemeColor.accent.opacity((isMostCans || isBestAverage) ? 0.12 : 0),
            radius: (isMostCans || isBestAverage) ? 10 : 0,
            y: 3
        )
    }
}

struct SillyScoreShareCard: View {
    let snapshot: SillyScoreShareSnapshot
    let style: SippedShareCardStyle

    private var rows: [SillyScoreShareMetric] {
        [
            SillyScoreShareMetric(title: "Taste", systemImage: "mouth.fill", value: snapshot.tasteRating, color: style.palette.rating),
            SillyScoreShareMetric(title: "Can Design", systemImage: "paintpalette.fill", value: snapshot.canDesignRating, color: style.palette.flavourTag),
            SillyScoreShareMetric(title: "Chaos", systemImage: "sparkles", value: snapshot.chaosRating, color: style.palette.danger),
            SillyScoreShareMetric(title: "Attachment", systemImage: "heart.fill", value: snapshot.emotionalAttachmentRating, color: style.palette.warning),
            SillyScoreShareMetric(title: "Silly Avg", systemImage: "star.circle.fill", value: snapshot.average, color: style.theme.accent)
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
                Text(snapshot.displayName)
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

private struct SillyScoreShareMetric: Identifiable {
    // Share exports own an explicit fixed palette and therefore must not read the live brand scope.
    let title: String
    let systemImage: String
    let value: Double?
    let color: Color
    var id: String { title }
}

struct RatingVsSillyAverageShareCard: View {
    let rows: [DrinkRatingComparisonShareSnapshot]
    let style: SippedShareCardStyle

    private var drinkCount: Int {
        Set(rows.map(\.drinkID)).count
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
                    y: .value("Drink", row.displayName),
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
                .foregroundStyle(SippedThemeColor.secondaryText)

            ForEach(cans, id: \.persistentModelID) { can in
                Button {
                    onSelectCan(can)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "bolt.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(SippedThemeColor.accentText)
                        Text(can.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(SippedThemeColor.primaryText)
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
    var recordAccent: SippedThemeColor.Role = .accent
    @ViewBuilder var content: () -> Content
    @State private var isCollapsed: Bool = false

    init(
        title: String,
        initiallyCollapsed: Bool = false,
        recordBadge: String? = nil,
        recordAccent: SippedThemeColor.Role = .accent,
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
                        .foregroundStyle(SippedThemeColor.primaryText)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .rotationEffect(.degrees(isCollapsed ? -90 : 0))
                        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isCollapsed)
                }
                .contentShape(Rectangle())
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isCollapsed ? "Collapsed" : "Expanded")

            if !isCollapsed {
                content()
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, SippedPrimaryContentLayout.cardPadding)
        // Retain the 44-point disclosure target while removing redundant vertical padding from
        // closed cards; expanded charts keep the established interior spacing.
        .padding(.vertical, isCollapsed ? 8 : SippedPrimaryContentLayout.cardPadding)
        .sippedPrimaryCardStyle()
        .shadow(
            color: SippedThemeColor(recordAccent).opacity(recordBadge == nil ? 0 : 0.16),
            radius: recordBadge == nil ? 0 : 14,
            x: 0,
            y: 4
        )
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
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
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
            .sippedPrimaryContentLayout(topPadding: 16, bottomPadding: 16)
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
                        .foregroundStyle(SippedThemeColor.accentText)
                        if section.averageRating > 0 {
                            StarRatingDisplay(rating: section.averageRating, size: 10, spacing: 1)
                        }
                    }
                }
                Spacer()
                if let topFlavour = section.topFlavour {
                    Text(topFlavour)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.inverseText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(SippedThemeColor.flavourTag, in: Capsule())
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
                                    .foregroundStyle(SippedThemeColor.primaryText)
                                // Monthly drill-downs belong to Stats too, so resolve the saved
                                // brand identity instead of bypassing user-created names.
                                Text(brandPreferencesController.document.displayName(
                                    for: can.resolvedBrandID
                                ))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(SippedThemeColor.secondaryText)
                                if let date = can.dateDrank {
                                    Text(date.formatted(.dateTime.day().month(.abbreviated)))
                                        .font(.caption)
                                        .foregroundStyle(SippedThemeColor.secondaryText)
                                }
                            }
                            Spacer()
                            if can.rating > 0 {
                                StarRatingDisplay(rating: can.rating, size: 10, spacing: 1)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(SippedThemeColor.secondaryText)
                        }
                        .padding(10)
                        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 8))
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
