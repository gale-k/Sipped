import Foundation

// This disposable projection is read by entity queries before a scene/store is ready. It contains
// only stable IDs, names and scope/availability labels; it is never a writable shelf/brand store.
nonisolated struct SippedShortcutCatalog: Codable, Equatable, Sendable {
  struct Brand: Codable, Equatable, Sendable {
    let id: String
    let name: String
    let isAvailable: Bool
  }

  struct Shelf: Codable, Equatable, Sendable {
    let id: UUID
    let name: String
    let scopeName: String
    let isAvailable: Bool
  }

  var version = 1
  var generatedAt: Date
  var brands: [Brand]
  var shelves: [Shelf]

  func isFresh(at now: Date) -> Bool {
    let age = now.timeIntervalSince(generatedAt)
    return version == 1 && age.isFinite && age >= -300 && age <= 86_400
  }

  static func make(
    preferences: BrandPreferencesDocument,
    rows: [SmartShelfMutationValue],
    now: Date = .now
  ) -> Self {
    let brands = preferences.orderedBrands.filter(\.hasUserManagedIdentity).map {
      Brand(id: $0.brandIDRaw, name: $0.resolvedDisplayName(), isAvailable: $0.isEnabled)
    }
    let shelves = SmartShelfMerge.shelves(rows).map { shelf in
      let recipe = shelf.criteria
      let referencedBrands = (recipe?.brandIDs ?? []) + (recipe?.scope.brandID.map { [$0] } ?? [])
      // Scope compatibility is advisory here. Tags/packaging and the current definition are always
      // resolved by the ordinary shelf destination, which owns the complete fail-closed checks.
      let available = recipe != nil && referencedBrands.allSatisfy {
        preferences.preference(for: $0)?.isEnabled == true
      }
      return Shelf(id: shelf.id, name: shelf.name,
        scopeName: recipe.map { BrandScopePresentation.displayName(for: $0.scope,
          preferences: preferences, registry: .supported) } ?? String(localized: "Unavailable shelf"),
        isAvailable: available)
    }
    return Self(generatedAt: now, brands: brands, shelves: shelves)
  }
}

// Only the app publishes this small file, using one atomic replacement. Readers never create
// directories, open SwiftData/CloudKit, migrate anything, or repair stale/malformed bytes.
nonisolated struct SippedShortcutCatalogStore: Sendable {
  let fileURL: URL

  static func appStore() -> Self? {
    guard !SippedTestHostIsolation.isActive else { return nil }
    #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
    if ProcessInfo.processInfo.environment["SIPPED_UI_TESTING"] == "1" {
      return Self(fileURL: FileManager.default.temporaryDirectory
        .appendingPathComponent("Sipped-UI-Tests", isDirectory: true)
        .appendingPathComponent(SippedProcessDefaults.uiTestSessionID, isDirectory: true)
        .appendingPathComponent("shortcut-catalog.json"))
    }
    #endif
    return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first.map {
      Self(fileURL: $0.appendingPathComponent("Sipped/AppShortcuts/catalog-v1.json"))
    }
  }

  func load(now: Date = .now) -> SippedShortcutCatalog? {
    guard let data = try? Data(contentsOf: fileURL),
          let value = try? JSONDecoder().decode(SippedShortcutCatalog.self, from: data),
          value.isFresh(at: now), Set(value.brands.map(\.id)).count == value.brands.count,
          Set(value.shelves.map(\.id)).count == value.shelves.count else { return nil }
    return value
  }

  func write(_ catalog: SippedShortcutCatalog) throws {
    let data = try JSONEncoder().encode(catalog)
    // Validate the complete value before replacing the last good projection.
    guard try JSONDecoder().decode(SippedShortcutCatalog.self, from: data) == catalog else {
      throw CocoaError(.fileWriteUnknown)
    }
    try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
      withIntermediateDirectories: true)
    try data.write(to: fileURL, options: .atomic)
  }
}
