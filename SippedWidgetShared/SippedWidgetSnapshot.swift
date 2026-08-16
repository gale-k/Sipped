import Foundation

// The app and widget extension exchange only this small value snapshot. The widget must never
// open Sipped's SwiftData/CloudKit store because doing so from another process risks concurrent
// migration and store-coordination failures.
nonisolated enum SippedWidgetConstants {
  static let appGroupIdentifier = "group.Kai.Sipped"
  static let snapshotFilename = "sipped-widget-snapshot-v1.json"

  static let quickLogKind = "Kai.Sipped.widget.quick-log"
  static let totalLoggedKind = "Kai.Sipped.widget.total-logged"
  static let overviewKind = "Kai.Sipped.widget.overview"
}

// Widget configuration persists these opaque IDs. All Enabled is a real scope rather than a fake
// brand, while brand scopes retain the exact stable BrandID raw value owned by the main app.
nonisolated enum SippedWidgetScopeID {
  static let allEnabled = "scope:all-enabled"
  private static let brandPrefix = "scope:brand:"

  static func brand(_ brandIDRaw: String) -> String {
    brandPrefix + brandIDRaw
  }

  static func brandIDRaw(from scopeID: String) -> String? {
    guard scopeID.hasPrefix(brandPrefix) else { return nil }
    let rawValue = String(scopeID.dropFirst(brandPrefix.count))
    return rawValue.isEmpty ? nil : rawValue
  }
}

nonisolated struct SippedWidgetRecentDrink: Codable, Equatable, Sendable {
  let name: String
  let date: Date
}

// These fields intentionally mirror the existing Stats meanings: tracked and favourite counts
// include every scoped record, while logged and average rating include consumed records only.
nonisolated struct SippedWidgetMetrics: Codable, Equatable, Sendable {
  let trackedCount: Int
  let loggedCount: Int
  let favouriteCount: Int
  let averageRating: Double?
  let loggedThisMonthCount: Int
  let recentDrink: SippedWidgetRecentDrink?

  static let zero = SippedWidgetMetrics(
    trackedCount: 0,
    loggedCount: 0,
    favouriteCount: 0,
    averageRating: nil,
    loggedThisMonthCount: 0,
    recentDrink: nil
  )

  func adjustedForMonthRollover(snapshotMonth: String, currentMonth: String) -> Self {
    guard snapshotMonth != currentMonth else { return self }
    // A valid snapshot from the previous month still proves all-time totals. It cannot prove any
    // logs in the new month, so the safe current-month value is a confirmed zero until app refresh.
    return SippedWidgetMetrics(
      trackedCount: trackedCount,
      loggedCount: loggedCount,
      favouriteCount: favouriteCount,
      averageRating: averageRating,
      loggedThisMonthCount: 0,
      recentDrink: recentDrink
    )
  }
}

nonisolated struct SippedWidgetBrandSnapshot: Codable, Equatable, Sendable, Identifiable {
  let id: String
  let displayName: String
  let isEnabled: Bool
  let isAvailable: Bool
  let accentHex: String
  // Metrics are omitted for unavailable or disabled brands so a stale widget configuration never
  // exposes data that is outside the user's current enabled-brand scope.
  let metrics: SippedWidgetMetrics?
}

nonisolated struct SippedWidgetSnapshot: Codable, Equatable, Sendable {
  static let currentFormatVersion = 1

  let formatVersion: Int
  let generatedAt: Date
  let monthIdentifier: String
  let globalAccentHex: String
  let allEnabledMetrics: SippedWidgetMetrics
  let brands: [SippedWidgetBrandSnapshot]

  init(
    formatVersion: Int = currentFormatVersion,
    generatedAt: Date,
    monthIdentifier: String,
    globalAccentHex: String,
    allEnabledMetrics: SippedWidgetMetrics,
    brands: [SippedWidgetBrandSnapshot]
  ) {
    self.formatVersion = formatVersion
    self.generatedAt = generatedAt
    self.monthIdentifier = monthIdentifier
    self.globalAccentHex = globalAccentHex
    self.allEnabledMetrics = allEnabledMetrics
    self.brands = brands
  }
}

nonisolated enum SippedWidgetSnapshotLoadResult: Equatable, Sendable {
  case available(SippedWidgetSnapshot)
  case missing
  case corrupt
  case unsupportedVersion
}

nonisolated enum SippedWidgetSnapshotStoreError: Error, Equatable, Sendable {
  case unavailableAppGroupContainer
}

// The injectable URL keeps every file-system test inside its own temporary directory. Production
// resolves the same App Group container from both targets and performs one atomic replacement.
nonisolated struct SippedWidgetSnapshotStore: Sendable {
  let fileURL: URL?

  init(fileURL: URL?) {
    self.fileURL = fileURL
  }

  static func appGroupStore(fileManager: FileManager = .default) -> Self {
    let container = fileManager.containerURL(
      forSecurityApplicationGroupIdentifier: SippedWidgetConstants.appGroupIdentifier
    )
    return SippedWidgetSnapshotStore(
      fileURL: container?.appendingPathComponent(SippedWidgetConstants.snapshotFilename)
    )
  }

  func load() -> SippedWidgetSnapshotLoadResult {
    guard let fileURL else { return .missing }
    guard FileManager.default.fileExists(atPath: fileURL.path) else { return .missing }
    guard let data = try? Data(contentsOf: fileURL),
      let snapshot = try? Self.makeDecoder().decode(SippedWidgetSnapshot.self, from: data)
    else { return .corrupt }
    guard snapshot.formatVersion == SippedWidgetSnapshot.currentFormatVersion else {
      return .unsupportedVersion
    }
    return .available(snapshot)
  }

  @discardableResult
  func write(_ snapshot: SippedWidgetSnapshot) throws -> Bool {
    guard let fileURL else { throw SippedWidgetSnapshotStoreError.unavailableAppGroupContainer }
    let data = try Self.makeEncoder().encode(snapshot)
    if let existing = try? Data(contentsOf: fileURL), existing == data {
      return false
    }
    try FileManager.default.createDirectory(
      at: fileURL.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    // Data's atomic option writes beside the destination and renames it only after completion, so
    // WidgetKit sees either the previous complete document or the new complete document.
    try data.write(to: fileURL, options: .atomic)
    return true
  }

  private static func makeEncoder() -> JSONEncoder {
    // WidgetKit can request several timelines concurrently. A fresh Foundation coder avoids
    // sharing mutable reference-type codec state between those independent requests.
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.sortedKeys]
    return encoder
  }

  private static func makeDecoder() -> JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return decoder
  }
}

nonisolated struct SippedWidgetResolvedContent: Equatable, Sendable {
  let scopeID: String
  let title: String
  let metrics: SippedWidgetMetrics
  let accentHex: String
}

nonisolated enum SippedWidgetContentState: Equatable, Sendable {
  case ready(SippedWidgetResolvedContent)
  case noEnabledBrands
  case unavailableBrand(String?)
  case unavailableData
  case staleData
}

// Resolution is fail-closed and shared by every widget kind. A valid empty collection returns a
// real zero metric, while missing, corrupt, unsupported, or stale data remains visibly distinct.
nonisolated enum SippedWidgetSnapshotResolver {
  static let maximumAge: TimeInterval = 7 * 24 * 60 * 60

  static func resolve(
    scopeID: String,
    loadResult: SippedWidgetSnapshotLoadResult,
    now: Date,
    calendar: Calendar = .current,
    maximumAge: TimeInterval = maximumAge
  ) -> SippedWidgetContentState {
    guard case .available(let snapshot) = loadResult else { return .unavailableData }
    guard now.timeIntervalSince(snapshot.generatedAt) <= maximumAge else { return .staleData }
    let currentMonth = monthIdentifier(for: now, calendar: calendar)

    if scopeID == SippedWidgetScopeID.allEnabled {
      guard snapshot.brands.contains(where: { $0.isEnabled && $0.isAvailable }) else {
        return .noEnabledBrands
      }
      return .ready(
        SippedWidgetResolvedContent(
          scopeID: scopeID,
          title: "All Enabled",
          metrics: snapshot.allEnabledMetrics.adjustedForMonthRollover(
            snapshotMonth: snapshot.monthIdentifier,
            currentMonth: currentMonth
          ),
          accentHex: snapshot.globalAccentHex
        )
      )
    }

    guard let brandIDRaw = SippedWidgetScopeID.brandIDRaw(from: scopeID) else {
      return .unavailableBrand(nil)
    }
    guard let brand = snapshot.brands.first(where: { $0.id == brandIDRaw }) else {
      return .unavailableBrand(nil)
    }
    guard brand.isEnabled, brand.isAvailable, let metrics = brand.metrics else {
      return .unavailableBrand(brand.displayName)
    }
    return .ready(
      SippedWidgetResolvedContent(
        scopeID: scopeID,
        title: brand.displayName,
        metrics: metrics.adjustedForMonthRollover(
          snapshotMonth: snapshot.monthIdentifier,
          currentMonth: currentMonth
        ),
        accentHex: brand.accentHex
      )
    )
  }

  static func monthIdentifier(for date: Date, calendar: Calendar) -> String {
    let components = calendar.dateComponents([.year, .month], from: date)
    return String(format: "%04d-%02d", components.year ?? 0, components.month ?? 0)
  }
}

nonisolated enum SippedWidgetDeepLink {
  enum Destination {
    case newDrink
    case timeline
    case stats
  }

  static func url(for destination: Destination, scopeID: String) -> URL? {
    var components = URLComponents()
    components.scheme = "sipped"
    components.host = "v1"

    if scopeID == SippedWidgetScopeID.allEnabled {
      components.path = switch destination {
      case .newDrink: "/global/new-drink"
      case .timeline: "/global/log"
      case .stats: "/global/stats"
      }
    } else if let brandIDRaw = SippedWidgetScopeID.brandIDRaw(from: scopeID) {
      components.path = switch destination {
      case .newDrink: "/brand/\(brandIDRaw)/new-drink"
      case .timeline: "/brand/\(brandIDRaw)/log"
      case .stats: "/brand/\(brandIDRaw)/stats"
      }
    } else {
      return nil
    }
    return components.url
  }
}
