import Foundation

// One entry stores only local user choices for a stable brand identifier. Catalogue facts and
// capability metadata remain in BrandRegistry, so updating a pack cannot rewrite these choices.
nonisolated struct BrandPreference: Codable, Equatable, Sendable, Identifiable {
  let brandIDRaw: String
  var isEnabled: Bool
  var isVisibleInFridge: Bool
  var logicalOrder: Int
  var selectedThemeRawID: String?

  var id: BrandID { BrandID(rawValue: brandIDRaw) }

  init(
    brandIDRaw: String,
    isEnabled: Bool,
    isVisibleInFridge: Bool,
    logicalOrder: Int,
    selectedThemeRawID: String? = nil
  ) {
    self.brandIDRaw = brandIDRaw
    self.isEnabled = isEnabled
    self.isVisibleInFridge = isVisibleInFridge
    self.logicalOrder = logicalOrder
    self.selectedThemeRawID = selectedThemeRawID
  }
}

// The document is deliberately independent from UserDefaults and SwiftData. It can later join
// complete-app backups without coupling brand choices to a device's collection store.
nonisolated struct BrandPreferencesDocument: Codable, Equatable, Sendable {
  static let currentFormatVersion = 1

  var formatVersion: Int
  var brands: [BrandPreference]
  var lastOpenedBrandIDRaw: String?
  var startupModeRaw: String?
  var lastNavigationSnapshot: AppNavigationSnapshot?

  init(
    formatVersion: Int = currentFormatVersion,
    brands: [BrandPreference],
    lastOpenedBrandIDRaw: String? = nil,
    startupModeRaw: String? = nil,
    lastNavigationSnapshot: AppNavigationSnapshot? = nil
  ) {
    self.formatVersion = formatVersion
    self.brands = brands
    self.lastOpenedBrandIDRaw = lastOpenedBrandIDRaw
    self.startupModeRaw = startupModeRaw
    self.lastNavigationSnapshot = lastNavigationSnapshot
  }

  private enum CodingKeys: String, CodingKey {
    case formatVersion
    case brands
    case lastOpenedBrandIDRaw
    case startupModeRaw
    case lastNavigationSnapshot
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    formatVersion = try container.decode(Int.self, forKey: .formatVersion)
    brands = try container.decode([BrandPreference].self, forKey: .brands)
    lastOpenedBrandIDRaw = try container.decodeIfPresent(
      String.self,
      forKey: .lastOpenedBrandIDRaw
    )
    startupModeRaw = try container.decodeIfPresent(String.self, forKey: .startupModeRaw)
    // Navigation convenience state must never make the authoritative brand preferences unreadable.
    // A newer route kind or scope is discarded independently and startup safely returns to Home.
    lastNavigationSnapshot = try? container.decodeIfPresent(
      AppNavigationSnapshot.self,
      forKey: .lastNavigationSnapshot
    )
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(formatVersion, forKey: .formatVersion)
    try container.encode(brands, forKey: .brands)
    try container.encodeIfPresent(lastOpenedBrandIDRaw, forKey: .lastOpenedBrandIDRaw)
    try container.encodeIfPresent(startupModeRaw, forKey: .startupModeRaw)
    try container.encodeIfPresent(lastNavigationSnapshot, forKey: .lastNavigationSnapshot)
  }

  var startupMode: AppStartupMode {
    AppStartupMode(rawValue: startupModeRaw ?? "") ?? .alwaysFridge
  }

  mutating func setStartupMode(_ mode: AppStartupMode) {
    startupModeRaw = mode.rawValue
  }

  mutating func recordNavigationSnapshot(_ snapshot: AppNavigationSnapshot) {
    lastNavigationSnapshot = snapshot
    if case .brand(let brandID) = snapshot.scope {
      lastOpenedBrandIDRaw = brandID.rawValue
    } else if let brandID = snapshot.path.last?.brandID {
      lastOpenedBrandIDRaw = brandID.rawValue
    }
  }

  static func defaultDocument(
    registry: BrandRegistry = .supported,
    legacyThemeRawID: String? = nil
  ) -> BrandPreferencesDocument {
    let entries = registry.allBrands.map { definition in
      let isMonster = definition.id == .monsterEnergy
      return BrandPreference(
        brandIDRaw: definition.id.rawValue,
        isEnabled: isMonster,
        isVisibleInFridge: isMonster,
        logicalOrder: definition.defaultOrder,
        // Nil always means inherit the global theme. The legacy global value remains in AppStorage
        // and is not copied into a per-brand override during preference creation or repair.
        selectedThemeRawID: nil
      )
    }
    return BrandPreferencesDocument(brands: entries)
  }

  var orderedBrands: [BrandPreference] {
    brands.sorted { lhs, rhs in
      if lhs.logicalOrder != rhs.logicalOrder { return lhs.logicalOrder < rhs.logicalOrder }
      return lhs.brandIDRaw < rhs.brandIDRaw
    }
  }

  func preference(for brandID: BrandID) -> BrandPreference? {
    brands.first { $0.brandIDRaw == brandID.rawValue }
  }

  mutating func setEnabled(_ enabled: Bool, for brandID: BrandID) {
    guard let index = index(for: brandID) else { return }
    brands[index].isEnabled = enabled
    if !enabled {
      // Disabled is always also absent from the fridge; re-enabling remains hidden until the user
      // explicitly chooses visibility, keeping the two settings meaningfully distinct.
      brands[index].isVisibleInFridge = false
    }
  }

  mutating func setVisibleInFridge(_ visible: Bool, for brandID: BrandID) {
    guard let index = index(for: brandID), brands[index].isEnabled else { return }
    brands[index].isVisibleInFridge = visible
  }

  mutating func setSelectedThemeRawID(_ themeRawID: String?, for brandID: BrandID) {
    guard let index = index(for: brandID) else { return }
    // Nil means follow the global theme. Unknown non-empty IDs are preserved so a
    // preference written by a newer Sipped version survives a temporary downgrade.
    brands[index].selectedThemeRawID = themeRawID?.isEmpty == true ? nil : themeRawID
  }

  mutating func setLogicalOrder(_ orderedBrandIDs: [BrandID]) {
    let supplied = Set(orderedBrandIDs.map(\.rawValue))
    let remaining = orderedBrands.filter { !supplied.contains($0.brandIDRaw) }.map(\.id)
    for (order, brandID) in (orderedBrandIDs + remaining).enumerated() {
      guard let index = index(for: brandID) else { continue }
      brands[index].logicalOrder = order
    }
  }

  mutating func move(_ brandID: BrandID, by offset: Int) {
    var ids = orderedBrands.map(\.id)
    guard let source = ids.firstIndex(of: brandID) else { return }
    let destination = min(max(source + offset, ids.startIndex), ids.index(before: ids.endIndex))
    guard source != destination else { return }
    let moved = ids.remove(at: source)
    ids.insert(moved, at: destination)
    setLogicalOrder(ids)
  }

  func restoringDefaultOrder(registry: BrandRegistry = .supported) -> BrandPreferencesDocument {
    var restored = self
    let knownIDs = registry.allBrands.sorted { $0.defaultOrder < $1.defaultOrder }.map(\.id)
    let unknownIDs = orderedBrands.map(\.id).filter { registry.definition(for: $0) == nil }
    restored.setLogicalOrder(knownIDs + unknownIDs)
    return restored
  }

  func restoringKnownBrandDefaults(
    registry: BrandRegistry = .supported,
    legacyThemeRawID: String? = nil
  ) -> BrandPreferencesDocument {
    let defaults = Self.defaultDocument(
      registry: registry,
      legacyThemeRawID: legacyThemeRawID
    )
    // Unknown entries remain byte-identifiable and follow known brands. Restoring app-owned
    // defaults must not silently discard future or retired identifiers.
    let unknown = orderedBrands.filter { registry.definition(for: $0.id) == nil }
    var restored = BrandPreferencesDocument(
      brands: defaults.brands + unknown,
      lastOpenedBrandIDRaw: lastOpenedBrandIDRaw,
      startupModeRaw: startupModeRaw,
      lastNavigationSnapshot: lastNavigationSnapshot
    )
    restored = restored.repaired(registry: registry, legacyThemeRawID: legacyThemeRawID)
    return restored
  }

  func repaired(
    registry: BrandRegistry = .supported,
    legacyThemeRawID: String? = nil
  ) -> BrandPreferencesDocument {
    let source = brands.enumerated().filter {
      !$0.element.brandIDRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    var seen: Set<String> = []
    var retained: [(sourceIndex: Int, preference: BrandPreference)] = []

    for (sourceIndex, var preference) in source {
      // First occurrence wins deterministically when a malformed document repeats a stable ID.
      guard seen.insert(preference.brandIDRaw).inserted else { continue }
      if !preference.isEnabled { preference.isVisibleInFridge = false }
      if preference.selectedThemeRawID?.isEmpty == true { preference.selectedThemeRawID = nil }
      retained.append((sourceIndex, preference))
    }

    let defaults = Self.defaultDocument(
      registry: registry,
      legacyThemeRawID: legacyThemeRawID
    )
    for preference in defaults.brands where !seen.contains(preference.brandIDRaw) {
      seen.insert(preference.brandIDRaw)
      retained.append((Int.max, preference))
    }

    retained.sort { lhs, rhs in
      if lhs.preference.logicalOrder != rhs.preference.logicalOrder {
        return lhs.preference.logicalOrder < rhs.preference.logicalOrder
      }
      if lhs.sourceIndex != rhs.sourceIndex { return lhs.sourceIndex < rhs.sourceIndex }
      let lhsDefault = registry.definition(for: lhs.preference.id)?.defaultOrder ?? Int.max
      let rhsDefault = registry.definition(for: rhs.preference.id)?.defaultOrder ?? Int.max
      if lhsDefault != rhsDefault { return lhsDefault < rhsDefault }
      return lhs.preference.brandIDRaw < rhs.preference.brandIDRaw
    }

    let normalised = retained.enumerated().map { order, value in
      var preference = value.preference
      preference.logicalOrder = order
      return preference
    }
    let validLastOpened = lastOpenedBrandIDRaw.flatMap { candidate in
      normalised.contains(where: { $0.brandIDRaw == candidate }) ? candidate : nil
    }
    return BrandPreferencesDocument(
      brands: normalised,
      lastOpenedBrandIDRaw: validLastOpened,
      startupModeRaw: startupModeRaw,
      lastNavigationSnapshot: lastNavigationSnapshot
    )
  }

  private func index(for brandID: BrandID) -> Int? {
    brands.firstIndex { $0.brandIDRaw == brandID.rawValue }
  }
}

nonisolated enum BrandPreferencesDocumentError: LocalizedError, Equatable {
  case unsupportedVersion(Int)
  case verificationFailed
  case unresolvedLoadFailure
  case staleWrite

  var errorDescription: String? {
    switch self {
    case .unsupportedVersion(let version):
      "These brand settings use unsupported format version \(version). Update Sipped before editing them."
    case .verificationFailed:
      "Sipped could not verify the saved brand settings. Your previous file has been left in place."
    case .unresolvedLoadFailure:
      "Sipped could not read the existing brand settings, so it will not overwrite them."
    case .staleWrite:
      "Brand settings changed in another window. Close this editor and reopen it to use the latest settings."
    }
  }
}
