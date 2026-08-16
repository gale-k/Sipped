import AppIntents
import SwiftUI
import WidgetKit

struct SippedWidgetEntry: TimelineEntry {
  let date: Date
  let scopeID: String
  let state: SippedWidgetContentState

  static let placeholder = SippedWidgetEntry(
    date: .now,
    scopeID: SippedWidgetScopeID.allEnabled,
    state: .ready(
      SippedWidgetResolvedContent(
        scopeID: SippedWidgetScopeID.allEnabled,
        title: "All Enabled",
        metrics: SippedWidgetMetrics(
          trackedCount: 24,
          loggedCount: 18,
          favouriteCount: 5,
          averageRating: 4.2,
          loggedThisMonthCount: 3,
          recentDrink: SippedWidgetRecentDrink(name: "Recent drink", date: .now)
        ),
        accentHex: "#33D161"
      )
    )
  )
}

// The provider reads only the App Group JSON snapshot. Hourly reevaluation keeps staleness and
// month-boundary presentation correct even when the app has not asked WidgetCenter to reload.
struct SippedWidgetProvider: AppIntentTimelineProvider {
  typealias Intent = SippedWidgetConfigurationIntent
  typealias Entry = SippedWidgetEntry

  func placeholder(in context: Context) -> SippedWidgetEntry {
    .placeholder
  }

  func snapshot(for configuration: SippedWidgetConfigurationIntent, in context: Context) async
    -> SippedWidgetEntry
  {
    entry(for: configuration, now: .now)
  }

  func timeline(for configuration: SippedWidgetConfigurationIntent, in context: Context) async
    -> Timeline<SippedWidgetEntry>
  {
    let now = Date.now
    let entry = entry(for: configuration, now: now)
    let refreshDate = Calendar.autoupdatingCurrent.date(byAdding: .hour, value: 1, to: now)
      ?? now.addingTimeInterval(60 * 60)
    return Timeline(entries: [entry], policy: .after(refreshDate))
  }

  private func entry(
    for configuration: SippedWidgetConfigurationIntent,
    now: Date
  ) -> SippedWidgetEntry {
    let scopeID = configuration.scope?.id ?? SippedWidgetScopeID.allEnabled
    let state = SippedWidgetSnapshotResolver.resolve(
      scopeID: scopeID,
      loadResult: SippedWidgetSnapshotStore.appGroupStore().load(),
      now: now
    )
    return SippedWidgetEntry(date: now, scopeID: scopeID, state: state)
  }
}

// A compact common header gives every widget a visible scope and consistent theme accent while
// allowing the system to recolour that accent group for tinted and Liquid Glass appearances.
private struct SippedWidgetHeader: View {
  let title: String
  let systemImage: String
  let accent: Color

  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: systemImage)
        .foregroundStyle(accent)
        .widgetAccentable()
      Text(title)
        .font(.caption.weight(.semibold))
        .lineLimit(1)
      Spacer(minLength: 0)
    }
  }
}

private struct SippedWidgetUnavailableView: View {
  let state: SippedWidgetContentState

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Image(systemName: systemImage)
        .font(.title2)
        .accessibilityHidden(true)
      Text(title)
        .font(.headline)
      Text(detail)
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
    }
    .accessibilityElement(children: .combine)
  }

  private var title: String {
    switch state {
    case .noEnabledBrands: "Add a brand first"
    case .unavailableBrand(let name): name ?? "Brand unavailable"
    case .staleData: "Open Sipped to refresh"
    case .unavailableData: "Open Sipped to set up"
    case .ready: "Sipped"
    }
  }

  private var detail: String {
    switch state {
    case .noEnabledBrands: "Enable a brand in Sipped before using this widget."
    case .unavailableBrand: "Choose another enabled brand in the widget settings."
    case .staleData: "Saved widget data is out of date."
    case .unavailableData: "Widget data is not available yet."
    case .ready: ""
    }
  }

  private var systemImage: String {
    switch state {
    case .noEnabledBrands: "plus.circle"
    case .unavailableBrand: "exclamationmark.triangle"
    case .staleData: "arrow.clockwise"
    case .unavailableData: "iphone.and.arrow.forward"
    case .ready: "bolt.fill"
    }
  }
}

private struct QuickLogWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let entry: SippedWidgetEntry

  var body: some View {
    Group {
      switch entry.state {
      case .ready(let content):
        let accent = Color(sippedHex: content.accentHex)
        VStack(alignment: .leading, spacing: family == .systemSmall ? 10 : 8) {
          SippedWidgetHeader(title: content.title, systemImage: "bolt.fill", accent: accent)
          Spacer(minLength: 0)
          HStack(alignment: .center, spacing: 12) {
            Image(systemName: "plus.circle.fill")
              .font(.system(size: family == .systemSmall ? 42 : 34, weight: .semibold))
              .foregroundStyle(accent)
              .widgetAccentable()
              .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
              Text("Quick Log")
                .font(family == .systemSmall ? .title3.bold() : .headline)
              Text("Open the new drink form")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            }
            if family != .systemSmall { Spacer(minLength: 0) }
          }
        }
        .widgetURL(SippedWidgetDeepLink.url(for: .newDrink, scopeID: content.scopeID))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Quick Log for \(content.title)")
        .accessibilityHint("Opens Sipped's new drink form. Nothing is saved until you confirm.")
      case .noEnabledBrands, .unavailableBrand, .unavailableData, .staleData:
        SippedWidgetUnavailableView(state: entry.state)
          .widgetURL(URL(string: "sipped://v1/global/home"))
      }
    }
    .containerBackground(for: .widget) { Color(.systemBackground) }
  }
}

private struct TotalLoggedWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let entry: SippedWidgetEntry

  var body: some View {
    Group {
      switch entry.state {
      case .ready(let content):
        let accent = Color(sippedHex: content.accentHex)
        VStack(alignment: .leading, spacing: 8) {
          SippedWidgetHeader(title: content.title, systemImage: "checkmark.circle.fill", accent: accent)
          Spacer(minLength: 0)
          if family == .systemSmall {
            Text(content.metrics.loggedCount, format: .number)
              .font(.system(size: 46, weight: .bold, design: .rounded))
              .minimumScaleFactor(0.7)
            Text("Total logged")
              .font(.caption)
              .foregroundStyle(.secondary)
          } else {
            HStack(alignment: .firstTextBaseline, spacing: 18) {
              metricColumn(
                value: content.metrics.loggedCount,
                label: "Total logged",
                accent: accent
              )
              metricColumn(
                value: content.metrics.loggedThisMonthCount,
                label: "This month",
                accent: accent
              )
              Spacer(minLength: 0)
            }
            if let recent = content.metrics.recentDrink {
              Text("Recent: \(recent.name)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            } else {
              Text("No logged drinks yet")
                .font(.caption)
                .foregroundStyle(.secondary)
            }
          }
        }
        .widgetURL(SippedWidgetDeepLink.url(for: .timeline, scopeID: content.scopeID))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
          "\(content.title), \(content.metrics.loggedCount) total logged, "
            + "\(content.metrics.loggedThisMonthCount) this month"
        )
        .accessibilityHint("Opens the matching Timeline in Sipped.")
      case .noEnabledBrands, .unavailableBrand, .unavailableData, .staleData:
        SippedWidgetUnavailableView(state: entry.state)
          .widgetURL(URL(string: "sipped://v1/global/home"))
      }
    }
    .containerBackground(for: .widget) { Color(.systemBackground) }
  }

  private func metricColumn(value: Int, label: String, accent: Color) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(value, format: .number)
        .font(.title.bold())
        .foregroundStyle(accent)
        .widgetAccentable()
      Text(label)
        .font(.caption2)
        .foregroundStyle(.secondary)
    }
  }
}

private struct OverviewWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let entry: SippedWidgetEntry

  var body: some View {
    Group {
      switch entry.state {
      case .ready(let content):
        let accent = Color(sippedHex: content.accentHex)
        VStack(alignment: .leading, spacing: 10) {
          SippedWidgetHeader(title: content.title, systemImage: "chart.bar.xaxis", accent: accent)
          LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3),
            alignment: .leading,
            spacing: 10
          ) {
            overviewMetric("Tracked", content.metrics.trackedCount, accent: accent)
            overviewMetric("Logged", content.metrics.loggedCount, accent: accent)
            overviewMetric("Favourites", content.metrics.favouriteCount, accent: accent)
            overviewMetric("This month", content.metrics.loggedThisMonthCount, accent: accent)
            VStack(alignment: .leading, spacing: 2) {
              Text("Average")
                .font(.caption2)
                .foregroundStyle(.secondary)
              Text(
                content.metrics.averageRating.map { String(format: "%.1f", $0) } ?? "—"
              )
              .font(.headline.bold())
            }
          }
          if family == .systemLarge {
            Divider()
            if let recent = content.metrics.recentDrink {
              VStack(alignment: .leading, spacing: 3) {
                Text("Most recent")
                  .font(.caption.weight(.semibold))
                Text(recent.name)
                  .font(.headline)
                  .lineLimit(2)
                Text(recent.date, style: .relative)
                  .font(.caption)
                  .foregroundStyle(.secondary)
              }
            } else {
              Text("No logged drinks yet")
                .font(.caption)
                .foregroundStyle(.secondary)
            }
          }
          Spacer(minLength: 0)
        }
        .widgetURL(SippedWidgetDeepLink.url(for: .stats, scopeID: content.scopeID))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
          "\(content.title) overview: \(content.metrics.trackedCount) tracked, "
            + "\(content.metrics.loggedCount) logged, "
            + "\(content.metrics.favouriteCount) favourites"
        )
        .accessibilityHint("Opens the matching Stats scope in Sipped.")
      case .noEnabledBrands, .unavailableBrand, .unavailableData, .staleData:
        SippedWidgetUnavailableView(state: entry.state)
          .widgetURL(URL(string: "sipped://v1/global/home"))
      }
    }
    .containerBackground(for: .widget) { Color(.systemBackground) }
  }

  private func overviewMetric(_ label: String, _ value: Int, accent: Color) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(label)
        .font(.caption2)
        .foregroundStyle(.secondary)
      Text(value, format: .number)
        .font(.headline.bold())
        .foregroundStyle(accent)
        .widgetAccentable()
    }
  }
}

// Widget colours come from a validated six-digit app snapshot. Invalid future tokens fall back to
// the current Sipped green instead of producing transparent or illegible content.
private extension Color {
  init(sippedHex value: String) {
    let trimmed = value.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
    var rgb: UInt64 = 0x33D161
    if trimmed.count == 6 { Scanner(string: trimmed).scanHexInt64(&rgb) }
    self.init(
      red: Double((rgb >> 16) & 0xFF) / 255,
      green: Double((rgb >> 8) & 0xFF) / 255,
      blue: Double(rgb & 0xFF) / 255
    )
  }
}

struct SippedQuickLogWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: SippedWidgetConstants.quickLogKind,
      intent: SippedWidgetConfigurationIntent.self,
      provider: SippedWidgetProvider()
    ) { entry in
      QuickLogWidgetView(entry: entry)
    }
    .configurationDisplayName("Quick Log")
    .description("Open Sipped's new drink form for the configured brand scope.")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}

struct SippedTotalLoggedWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: SippedWidgetConstants.totalLoggedKind,
      intent: SippedWidgetConfigurationIntent.self,
      provider: SippedWidgetProvider()
    ) { entry in
      TotalLoggedWidgetView(entry: entry)
    }
    .configurationDisplayName("Total Logged")
    .description("Show confirmed all-time and current-month logged drink totals.")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}

struct SippedOverviewWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: SippedWidgetConstants.overviewKind,
      intent: SippedWidgetConfigurationIntent.self,
      provider: SippedWidgetProvider()
    ) { entry in
      OverviewWidgetView(entry: entry)
    }
    .configurationDisplayName("Sipped Overview")
    .description("See the matching Sipped Stats headline metrics at a glance.")
    .supportedFamilies([.systemMedium, .systemLarge])
  }
}

@main
struct SippedWidgetBundle: WidgetBundle {
  var body: some Widget {
    SippedQuickLogWidget()
    SippedTotalLoggedWidget()
    SippedOverviewWidget()
  }
}
