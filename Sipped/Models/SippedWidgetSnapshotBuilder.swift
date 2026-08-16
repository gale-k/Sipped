import Foundation

// This scalar projection crosses the persistence-to-file boundary without retaining SwiftData
// models, relationships, or photos after the main actor has completed its committed fetch.
nonisolated struct SippedWidgetRecordProjection: Equatable, Sendable {
  let stableID: String
  let brandIDRaw: String
  let name: String
  let isLogged: Bool
  let rating: Double
  let isFavourite: Bool
  let dateDrank: Date?

  init(
    stableID: String,
    brandIDRaw: String,
    name: String,
    isLogged: Bool,
    rating: Double,
    isFavourite: Bool,
    dateDrank: Date?
  ) {
    self.stableID = stableID
    self.brandIDRaw = brandIDRaw
    self.name = name
    self.isLogged = isLogged
    self.rating = rating
    self.isFavourite = isFavourite
    self.dateDrank = dateDrank
  }

  @MainActor
  init(can: Can) {
    self.init(
      stableID: can.syncID.uuidString.lowercased(),
      brandIDRaw: can.resolvedBrandID.rawValue,
      name: can.name,
      isLogged: can.status == .drank,
      rating: can.rating,
      isFavourite: can.isFavourite,
      dateDrank: can.dateDrank
    )
  }
}

// Snapshot calculation is value-only and deterministic, making the widget's headline numbers use
// the same inclusion rules as BrandStatisticsCalculator without running that larger feature graph.
nonisolated enum SippedWidgetSnapshotBuilder {
  static func make(
    records: [SippedWidgetRecordProjection],
    preferences: BrandPreferencesDocument,
    themeMode: SippedThemeMode,
    globalThemeID: ThemeID,
    now: Date,
    calendar: Calendar
  ) -> SippedWidgetSnapshot {
    let orderedPreferences = preferences.orderedBrands.filter(\.hasUserManagedIdentity)
    let enabledIDs = Set(
      orderedPreferences.filter(\.isEnabled).map(\.brandIDRaw)
    )
    let globalRecords = records.filter { enabledIDs.contains($0.brandIDRaw) }
    let globalResolution = SippedThemeResolver.resolve(
      mode: themeMode,
      globalThemeID: globalThemeID,
      context: .allEnabledBrands,
      preferences: preferences
    )

    let brands = orderedPreferences.map { preference in
      let available = preference.hasUserManagedIdentity
      let brandRecords = records.filter { $0.brandIDRaw == preference.brandIDRaw }
      let resolution = SippedThemeResolver.resolve(
        mode: themeMode,
        globalThemeID: globalThemeID,
        context: .brand(preference.id),
        preferences: preferences
      )
      return SippedWidgetBrandSnapshot(
        id: preference.brandIDRaw,
        displayName: preference.resolvedDisplayName(),
        isEnabled: preference.isEnabled,
        isAvailable: available,
        accentHex: accentHex(for: resolution.resolvedThemeID),
        metrics: preference.isEnabled && available
          ? metrics(for: brandRecords, now: now, calendar: calendar)
          : nil
      )
    }

    return SippedWidgetSnapshot(
      generatedAt: now,
      monthIdentifier: SippedWidgetSnapshotResolver.monthIdentifier(
        for: now,
        calendar: calendar
      ),
      globalAccentHex: accentHex(for: globalResolution.resolvedThemeID),
      allEnabledMetrics: metrics(for: globalRecords, now: now, calendar: calendar),
      brands: brands
    )
  }

  static func metrics(
    for records: [SippedWidgetRecordProjection],
    now: Date,
    calendar: Calendar
  ) -> SippedWidgetMetrics {
    let logged = records.filter(\.isLogged)
    let ratings = logged.map(\.rating).filter { $0 > 0 }
    let currentMonth = calendar.dateInterval(of: .month, for: now)
    let loggedThisMonth = logged.count { record in
      guard let date = record.dateDrank, let currentMonth else { return false }
      return date >= currentMonth.start && date < currentMonth.end
    }
    // A stable ID breaks equal-date ties so repeated snapshot generation cannot reorder the same
    // recent drink merely because SwiftData returned records in a different order.
    let recent = logged
      .compactMap { record -> (SippedWidgetRecordProjection, Date)? in
        record.dateDrank.map { (record, $0) }
      }
      .sorted {
        if $0.1 != $1.1 { return $0.1 > $1.1 }
        return $0.0.stableID < $1.0.stableID
      }
      .first
      .map { record, date in
        let trimmed = record.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return SippedWidgetRecentDrink(
          name: trimmed.isEmpty ? "Unnamed drink" : trimmed,
          date: date
        )
      }

    return SippedWidgetMetrics(
      trackedCount: records.count,
      loggedCount: logged.count,
      favouriteCount: records.count(where: \.isFavourite),
      averageRating: ratings.isEmpty ? nil : ratings.reduce(0, +) / Double(ratings.count),
      loggedThisMonthCount: loggedThisMonth,
      recentDrink: recent
    )
  }

  static func accentHex(for themeID: ThemeID) -> String {
    // Values are the exact sRGB accent components declared by SippedAppTheme. Keeping the compact
    // hex token in the snapshot lets the extension remain independent from the app's SwiftUI theme.
    switch SippedThemeCatalogue.resolvedSupportedID(for: themeID) ?? .classic {
    case .classic: "#33D161"
    case .citrus: "#FA9C1F"
    case .berry: "#C72961"
    case .ocean: "#C72E1A"
    case .grape: "#8547D6"
    case .midnight: "#47B8FF"
    case .cleanGlass: "#007A8F"
    case .monochrome: "#4D5257"
    case .retroCooler: "#00756E"
    case .highContrast: "#FFD100"
    default: "#33D161"
    }
  }
}
