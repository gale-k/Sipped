import SwiftUI
import Charts
import SwiftData

// These value models keep context calculations independent from SwiftUI so they can be tested
// directly and reused by future recap or recommendation features.
enum ContextInsightsMode: String, CaseIterable, Identifiable {
    case moods = "Moods"
    case occasions = "Occasions"
    case pairings = "Pairings"

    var id: String { rawValue }
}

struct ContextMetric: Identifiable, Equatable, Sendable {
    let name: String
    let count: Int
    let percentage: Double
    let averageRating: Double?
    let ratedCount: Int
    let drinkIDs: [PersistentIdentifier]

    var id: String { name }
}

struct ContextPairingMetric: Identifiable, Equatable, Sendable {
    let mood: String
    let occasion: String
    let count: Int
    let averageRating: Double?
    let ratedCount: Int
    let mostCommonDrink: String?
    let drinkIDs: [PersistentIdentifier]

    nonisolated var name: String { "\(ContextInsightsBuilder.displayName(mood)) + \(ContextInsightsBuilder.displayName(occasion))" }
    var id: String { "\(mood.localizedLowercase)|\(occasion.localizedLowercase)" }
}

struct ContextInsightsSummary: Equatable, Sendable {
    let totalDrankLogs: Int
    let logsWithContext: Int
    let logsWithoutContext: Int
    let moodEligibleLogs: Int
    let occasionEligibleLogs: Int
    let moods: [ContextMetric]
    let occasions: [ContextMetric]
    let pairings: [ContextPairingMetric]

    static let empty = ContextInsightsSummary(
        totalDrankLogs: 0, logsWithContext: 0, logsWithoutContext: 0,
        moodEligibleLogs: 0, occasionEligibleLogs: 0, moods: [], occasions: [], pairings: []
    )

    var topMood: ContextMetric? { moods.first }
    var topOccasion: ContextMetric? { occasions.first }
    var topPairing: ContextPairingMetric? { pairings.first }
    var singletonPairingCount: Int { pairings.filter { $0.count == 1 }.count }

    var highestRatedPairing: ContextPairingMetric? {
        pairings
            .filter { $0.ratedCount >= ContextInsightsBuilder.minimumRatedSample && $0.averageRating != nil }
            .sorted(by: ContextInsightsBuilder.ratingPrecedes)
            .first
    }
}

// The calculator consumes this immutable projection so Stats can aggregate context away from the
// main actor without sending SwiftData model objects across an isolation boundary.
struct ContextInsightsLog: Equatable, Sendable {
    let persistentModelID: PersistentIdentifier
    let name: String
    let status: CanStatus
    let rating: Double
    let moodNames: [String]
    let occasionNames: [String]

    nonisolated init(
        persistentModelID: PersistentIdentifier,
        name: String,
        status: CanStatus,
        rating: Double,
        moodNames: [String],
        occasionNames: [String]
    ) {
        self.persistentModelID = persistentModelID
        self.name = name
        self.status = status
        self.rating = rating
        self.moodNames = moodNames
        self.occasionNames = occasionNames
    }

    @MainActor
    init(can: Can) {
        persistentModelID = can.persistentModelID
        name = can.name
        status = can.status
        rating = can.rating
        moodNames = can.displayMoodTags
        occasionNames = can.displayOccasionTags
    }
}

enum ContextInsightsBuilder {
    static let minimumRatedSample = 3

    // One drank Can is one log in Sipped's current architecture. Values are normalised per log
    // before aggregation so duplicated imported tags never inflate counts or pairings.
    static func build(from cans: [Can]) -> ContextInsightsSummary {
        build(from: cans.map(ContextInsightsLog.init(can:)))
    }

    // Both the live-model adapter above and Stats' background pipeline use this canonical value
    // implementation, preventing cached results from drifting from uncached Context Insights.
    nonisolated static func build(from source: [ContextInsightsLog]) -> ContextInsightsSummary {
        let logs = source.filter { $0.status == .drank }
        let moodEligible = logs.filter { !$0.moodNames.isEmpty }.count
        let occasionEligible = logs.filter { !$0.occasionNames.isEmpty }.count
        let withContext = logs.filter { !$0.moodNames.isEmpty || !$0.occasionNames.isEmpty }.count

        return ContextInsightsSummary(
            totalDrankLogs: logs.count,
            logsWithContext: withContext,
            logsWithoutContext: logs.count - withContext,
            moodEligibleLogs: moodEligible,
            occasionEligibleLogs: occasionEligible,
            moods: metrics(in: logs, values: { $0.moodNames }, denominator: moodEligible),
            occasions: metrics(in: logs, values: { $0.occasionNames }, denominator: occasionEligible),
            pairings: pairingMetrics(in: logs)
        )
    }

    nonisolated static func displayName(_ rawValue: String) -> String {
        rawValue.replacingOccurrences(of: "_", with: " ").capitalized
    }

    nonisolated private static func metrics(
        in logs: [ContextInsightsLog],
        values: (ContextInsightsLog) -> [String],
        denominator: Int
    ) -> [ContextMetric] {
        var buckets: [String: (display: String, logs: [ContextInsightsLog])] = [:]
        for log in logs {
            for value in unique(values(log)) {
                let key = value.localizedLowercase
                buckets[key, default: (value, [])].logs.append(log)
            }
        }

        return buckets.values.map { bucket in
            let rated = bucket.logs.map(\.rating).filter { $0 > 0 }
            return ContextMetric(
                name: displayName(bucket.display),
                count: bucket.logs.count,
                percentage: denominator == 0 ? 0 : Double(bucket.logs.count) / Double(denominator) * 100,
                averageRating: rated.isEmpty ? nil : rated.reduce(0, +) / Double(rated.count),
                ratedCount: rated.count,
                drinkIDs: bucket.logs.map(\.persistentModelID)
            )
        }.sorted(by: usagePrecedes)
    }

    nonisolated private static func pairingMetrics(
        in logs: [ContextInsightsLog]
    ) -> [ContextPairingMetric] {
        var buckets: [String: (mood: String, occasion: String, logs: [ContextInsightsLog])] = [:]
        for log in logs {
            for mood in unique(log.moodNames) {
                for occasion in unique(log.occasionNames) {
                    let key = "\(mood.localizedLowercase)|\(occasion.localizedLowercase)"
                    var bucket = buckets[key] ?? (mood, occasion, [])
                    bucket.logs.append(log)
                    buckets[key] = bucket
                }
            }
        }

        return buckets.values.map { bucket in
            let rated = bucket.logs.map(\.rating).filter { $0 > 0 }
            let drinkCounts = Dictionary(grouping: bucket.logs, by: \.name).mapValues(\.count)
            let commonDrink = drinkCounts.sorted {
                $0.value == $1.value
                    ? $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending
                    : $0.value > $1.value
            }.first?.key
            return ContextPairingMetric(
                mood: bucket.mood,
                occasion: bucket.occasion,
                count: bucket.logs.count,
                averageRating: rated.isEmpty ? nil : rated.reduce(0, +) / Double(rated.count),
                ratedCount: rated.count,
                mostCommonDrink: commonDrink,
                drinkIDs: bucket.logs.map(\.persistentModelID)
            )
        }.sorted(by: usagePrecedes)
    }

    nonisolated private static func unique(_ values: [String]) -> [String] {
        var seen: Set<String> = []
        return values.filter { seen.insert($0.localizedLowercase).inserted }
    }

    nonisolated private static func usagePrecedes(_ lhs: ContextMetric, _ rhs: ContextMetric) -> Bool {
        lhs.count == rhs.count
            ? lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            : lhs.count > rhs.count
    }

    nonisolated static func usagePrecedes(_ lhs: ContextPairingMetric, _ rhs: ContextPairingMetric) -> Bool {
        lhs.count == rhs.count
            ? lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            : lhs.count > rhs.count
    }

    nonisolated static func ratingPrecedes(_ lhs: ContextPairingMetric, _ rhs: ContextPairingMetric) -> Bool {
        if lhs.averageRating != rhs.averageRating { return (lhs.averageRating ?? 0) > (rhs.averageRating ?? 0) }
        if lhs.count != rhs.count { return lhs.count > rhs.count }
        return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
    }
}

struct ContextDrinkSelection: Identifiable {
    let title: String
    let drinkIDs: [PersistentIdentifier]
    var id: String { title }
}

// Context Insights owns a private typed route so navigation inside its sheet never leaks into the
// Stats stack. Brand and backup identity remain the durable route contract, while the store-local
// identifier disambiguates malformed legacy rows that happen to share the same durable UUID.
struct ContextDrinkRoute: Hashable {
    let brandID: BrandID
    let backupID: UUID
    let persistentModelID: PersistentIdentifier

    init(can: Can) {
        brandID = can.resolvedBrandID
        backupID = can.backupID
        persistentModelID = can.persistentModelID
    }

    @MainActor
    func resolve(in cans: [Can]) -> Can? {
        if let exactRecord = cans.first(where: {
            $0.resolvedBrandID == brandID
                && $0.backupID == backupID
                && $0.persistentModelID == persistentModelID
        }) {
            return exactRecord
        }

        // The durable pair remains a safe fallback if SwiftData refreshes the in-session object.
        return uniqueTrackingRecord(brandID: brandID, backupID: backupID, in: cans)
    }

    var accessibilityIdentifier: String {
        "context-insights.drink.\(brandID.rawValue).\(backupID.uuidString)"
    }
}

nonisolated enum ContextDrinkThemePolicy {
    static func context(for path: [ContextDrinkRoute]) -> ThemePresentationContext {
        // Only the visible destination owns the sheet palette. Returning global for an empty path
        // also restores the list colour during completed or cancelled interactive back navigation.
        path.last.map { .brand($0.brandID) } ?? .global
    }
}

extension StatsView {
    var contextInsightsCard: some View {
        StatsCard(title: "Context Insights", initiallyCollapsed: true) {
            // A cold Stats mount renders its explicit loading shell, so this card never needs to
            // repeat context aggregation synchronously as a render-time fallback.
            let summary = currentStatsSnapshot?.contextInsights ?? .empty
            contextInsightsContent(summary)
        }
    }

    @ViewBuilder
    private func contextInsightsContent(_ summary: ContextInsightsSummary) -> some View {
        if summary.logsWithContext == 0 {
            ContentUnavailableView(
                "No context insights yet",
                systemImage: "sparkles",
                description: Text("Add a mood or occasion when logging a drink to see patterns here.")
            )
        } else {
            VStack(alignment: .leading, spacing: 14) {
                contextHighlights(summary)

                ContextCoverageStrip(
                    logsWithContext: summary.logsWithContext,
                    logsWithoutContext: summary.logsWithoutContext
                )

                Picker("Context view", selection: $selectedContextMode) {
                    ForEach(ContextInsightsMode.allCases) { mode in Text(mode.rawValue).tag(mode) }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("Context insight type")

                switch selectedContextMode {
                case .moods:
                    contextMetricList(summary.moods, denominatorLabel: "mood-tagged logs", color: .editionTag)
                case .occasions:
                    contextMetricList(summary.occasions, denominatorLabel: "occasion-tagged logs", color: .warning)
                case .pairings:
                    contextPairingList(summary)
                }
            }
            .sheet(item: $selectedContextDrinks) { selection in
                ContextDrinkList(title: selection.title, cans: filteredCans.filter { selection.drinkIDs.contains($0.persistentModelID) })
            }
        }
    }

    @ViewBuilder
    private func contextHighlights(_ summary: ContextInsightsSummary) -> some View {
        let highlights = [
            summary.topMood.map { ContextHighlight(title: "Top Mood", value: $0.name, count: $0.count, color: .editionTag) },
            summary.topOccasion.map { ContextHighlight(title: "Top Occasion", value: $0.name, count: $0.count, color: .warning) },
            summary.topPairing.map { ContextHighlight(title: "Top Pairing", value: $0.name, count: $0.count, color: .accent) }
        ].compactMap { $0 }
        // Three equal columns avoid the orphaned third tile produced by an adaptive grid on iPhone.
        // At very large Dynamic Type sizes, ViewThatFits falls back to a vertical stack.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(highlights) { highlight in
                    ContextHighlightTile(highlight: highlight)
                        .frame(maxWidth: .infinity)
                }
            }

            VStack(spacing: 8) {
                ForEach(highlights) { highlight in
                    ContextHighlightTile(highlight: highlight)
                }
            }
        }
    }

    @ViewBuilder
    private func contextMetricList(
        _ metrics: [ContextMetric],
        denominatorLabel: String,
        color: SippedThemeColor
    ) -> some View {
        if metrics.isEmpty {
            Text("No matching context in this view.")
                .foregroundStyle(SippedThemeColor.secondaryText)
        } else {
            let visible = showsAllContextRows ? metrics : Array(metrics.prefix(6))
            let maximum = max(metrics.first?.count ?? 1, 1)
            VStack(spacing: 8) {
                ForEach(visible) { metric in
                    Button {
                        selectedContextDrinks = ContextDrinkSelection(title: metric.name, drinkIDs: metric.drinkIDs)
                    } label: {
                        ContextMetricRow(metric: metric, maximumCount: maximum, color: color, denominatorLabel: denominatorLabel)
                    }
                    .buttonStyle(.plain)
                    .frame(minHeight: 44)
                }
            }
            if metrics.allSatisfy({ $0.ratedCount < ContextInsightsBuilder.minimumRatedSample }) {
                Text("Not enough rated logs yet.")
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
            }
            if metrics.count > 6 {
                Button(showsAllContextRows ? "Show Less" : "Show All") { showsAllContextRows.toggle() }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.accentText)
            }
        }
    }

    private func contextPairingList(_ summary: ContextInsightsSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let top = summary.topPairing {
                ContextPairingRow(title: "Most common", detail: top.name, footnote: "\(top.count) logs", color: .accent)
            }
            if let rated = summary.highestRatedPairing, let average = rated.averageRating {
                ContextPairingRow(title: "Highest rated", detail: rated.name, footnote: String(format: "%.1f★ from %d rated logs", average, rated.ratedCount), color: .rating)
            } else {
                Text("Not enough rated logs yet.")
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
            }
            if let top = summary.topPairing, let drink = top.mostCommonDrink {
                ContextPairingRow(title: "Common drink", detail: drink, footnote: "For \(top.name)", color: .flavourTag)
            }
            Text("\(summary.pairings.count) distinct pairings · \(summary.singletonPairingCount) used once")
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
        }
    }
}

private struct ContextHighlight: Identifiable {
    let title: String
    let value: String
    let count: Int
    // Context categories carry semantic roles so their tiles follow the enclosing brand theme.
    let color: SippedThemeColor
    var id: String { title }
}

private struct ContextHighlightTile: View {
    let highlight: ContextHighlight
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(highlight.title)
                .font(.caption2.weight(.bold))
                .foregroundStyle(SippedThemeColor.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(highlight.value)
                .font(.subheadline.weight(.bold))
                .lineLimit(2)
                .minimumScaleFactor(0.78)
            Spacer(minLength: 1)
            Text("\(highlight.count) log\(highlight.count == 1 ? "" : "s")")
                .font(.caption.weight(.semibold))
                .foregroundStyle(highlight.color)
        }
        .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
        .padding(9)
        .background(highlight.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(highlight.color.opacity(0.18), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

private struct ContextCoverageStrip: View {
    let logsWithContext: Int
    let logsWithoutContext: Int

    var body: some View {
        HStack(spacing: 12) {
            Label("\(logsWithContext) tagged", systemImage: "sparkles")
                .foregroundStyle(SippedThemeColor.accentText)
            Spacer(minLength: 4)
            Label("\(logsWithoutContext) without", systemImage: "circle.dashed")
                .foregroundStyle(SippedThemeColor.secondaryText)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(SippedThemeColor.elevatedCard.opacity(0.62), in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(SippedThemeColor.surfaceStroke, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(logsWithContext) logs with context, \(logsWithoutContext) logs without context")
    }
}

private struct ContextMetricRow: View {
    let metric: ContextMetric
    let maximumCount: Int
    let color: SippedThemeColor
    let denominatorLabel: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(metric.name).font(.subheadline.weight(.bold)).lineLimit(2)
                Spacer()
                Text("\(metric.count) logs").font(.caption.weight(.bold))
            }
            GeometryReader { proxy in
                Capsule().fill(SippedThemeColor.elevatedCard)
                    .overlay(alignment: .leading) {
                        Capsule().fill(color).frame(width: proxy.size.width * Double(metric.count) / Double(maximumCount))
                    }
            }.frame(height: 8)
            HStack(spacing: 6) {
                Text(String(format: "%.0f%% of %@", metric.percentage, denominatorLabel))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                if let rating = metric.averageRating {
                    Label(String(format: "%.1f (%d)", rating, metric.ratedCount), systemImage: "star.fill")
                        .foregroundStyle(SippedThemeColor.ratingText)
                }
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(SippedThemeColor.secondaryText)
        }
        .padding(10)
        .background(SippedThemeColor.elevatedCard.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(metric.name), \(metric.count) logs, \(Int(metric.percentage.rounded())) percent, \(metric.averageRating.map { String(format: "%.1f stars from %d rated logs", $0, metric.ratedCount) } ?? "no rated logs")")
    }
}

private struct ContextPairingRow: View {
    let title: String
    let detail: String
    let footnote: String
    let color: SippedThemeColor
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption.weight(.bold)).foregroundStyle(color)
                Text(detail).font(.subheadline.weight(.bold))
                Text(footnote).font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
            }
            Spacer()
        }.padding(10).background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct ContextDrinkList: View {
    let title: String
    let cans: [Can]
    @Environment(\.dismiss) private var dismiss
    // This path belongs only to the presented Context Insights sheet. Previous, Next, Similar and
    // Back therefore mutate one real owner without changing the root Stats navigation history.
    @State private var navigationPath: [ContextDrinkRoute] = []

    private var themeContext: ThemePresentationContext {
        // Context Insights owns a private NavigationStack, so its local route must also own the
        // palette context. Without this route-derived scope a branded Drink Detail inherits the
        // global Stats sheet colour forever, even after the push has completed.
        ContextDrinkThemePolicy.context(for: navigationPath)
    }

    private var canNavigationPath: Binding<[Can]> {
        Binding(
            get: {
                navigationPath.compactMap { $0.resolve(in: cans) }
            },
            set: { newPath in
                // Can Detail works with live model objects; publish their stable typed identities
                // back to NavigationStack in one write so route replacement never exposes a gap.
                navigationPath = newPath.map { ContextDrinkRoute(can: $0) }
            }
        )
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            List(cans) { can in
                NavigationLink(value: ContextDrinkRoute(can: can)) {
                    VStack(alignment: .leading) {
                        Text(can.name)
                            .foregroundStyle(SippedThemeColor.primaryText)
                        if let date = can.dateDrank {
                            Text(date.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption)
                                .foregroundStyle(SippedThemeColor.secondaryText)
                        }
                    }
                }
                // The durable identity lets UI automation select the intended row even when two
                // different saved drinks deliberately share the same display name.
                .accessibilityIdentifier(ContextDrinkRoute(can: can).accessibilityIdentifier)
                // Native List rows otherwise retain an opaque platform fill, which hides the
                // selected Sipped palette even after the surrounding scroll background is themed.
                .listRowBackground(SippedThemeColor.elevatedCard)
            }
            .scrollContentBackground(.hidden)
            .sippedScreenBackground()
            .navigationTitle(title)
            .sippedInlineNavigationTitle()
            .navigationDestination(for: ContextDrinkRoute.self) { route in
                if let can = route.resolve(in: cans) {
                    CanDetailView(
                        can: can,
                        cans: cans,
                        allCans: cans,
                        navigationPath: canNavigationPath
                    )
                } else {
                    UnsupportedAppRouteView(
                        fallbackMessage: "This context drink is no longer available."
                    )
                }
            }
            .toolbar {
                // Done keeps its established list-level behaviour after the local detail path pops.
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(SippedThemeColor.accentText)
                        .accessibilityIdentifier("context-insights.done")
                }
            }
            .sippedNavBarStyle()
        }
        // Apply the same semantic tint and responsive theme environment as the app's other
        // sheet-local navigation stacks, including content reached from this list.
        .sippedScreenBackground()
        .sippedThemeTint()
        .sippedThemeResponsive()
        .presentationBackground(SippedThemeColor.background.opacity(0.86))
        .sippedThemeScope(themeContext, transitionProbeID: "context-insights")
    }
}
