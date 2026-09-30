import Foundation

nonisolated enum FridgeMoveDirection: String, CaseIterable, Sendable {
  case left
  case right
  case up
  case down
}

// Editing operates on logical shelf/slot order only. Renderer column counts can change with device
// width without ever writing screen coordinates back into the persisted document.
nonisolated struct FridgeLayoutEditor: Sendable {
  static let logicalColumns = 2

  func orderedVisibleBrandIDs(
    preferences: BrandPreferencesDocument,
    layout: FridgeLayoutDocument
  ) -> [BrandID] {
    let visible = preferences.orderedBrands.filter { $0.isEnabled && $0.isVisibleInFridge }
    // Use the first value for malformed duplicate identifiers. The file store rejects duplicates,
    // but this pure resolver also serves fixtures and recovery UI and must never trap on bad input.
    var logicalOrder: [BrandID: Int] = [:]
    for preference in visible where logicalOrder[preference.id] == nil {
      logicalOrder[preference.id] = preference.logicalOrder
    }
    var placementByID: [BrandID: FridgePlacement] = [:]
    for placement in layout.placements where placementByID[placement.id] == nil {
      placementByID[placement.id] = placement
    }
    return visible.map(\.id).sorted { lhs, rhs in
      let left = placementByID[lhs]
      let right = placementByID[rhs]
      switch (left, right) {
      case let (.some(left), .some(right)):
        if left.shelf != right.shelf { return left.shelf < right.shelf }
        if left.slot != right.slot { return left.slot < right.slot }
      case (.some, .none):
        return true
      case (.none, .some):
        return false
      case (.none, .none):
        break
      }
      // Malformed collisions and unplaced brands fall back to durable logical order rather than
      // becoming unstable across platforms or dictionary iteration order.
      let leftOrder = logicalOrder[lhs] ?? Int.max
      let rightOrder = logicalOrder[rhs] ?? Int.max
      if leftOrder != rightOrder { return leftOrder < rightOrder }
      return lhs.rawValue < rhs.rawValue
    }
  }

  func normalised(
    preferences: BrandPreferencesDocument,
    layout: FridgeLayoutDocument
  ) -> FridgeLayoutDocument {
    replacingVisiblePlacements(
      in: layout,
      preferences: preferences,
      orderedVisibleBrandIDs: orderedVisibleBrandIDs(preferences: preferences, layout: layout)
    )
  }

  func moving(
    _ brandID: BrandID,
    direction: FridgeMoveDirection,
    preferences: BrandPreferencesDocument,
    layout: FridgeLayoutDocument,
    logicalColumns: Int = Self.logicalColumns
  ) -> FridgeLayoutDocument {
    var ordered = orderedVisibleBrandIDs(preferences: preferences, layout: layout)
    guard let source = ordered.firstIndex(of: brandID) else { return layout }
    // Legacy uses its two-bay shelf geometry. The other effective styles are ordered sequences, so
    // Up/Down move one brand while the same stored layout document continues to serve every style.
    let safeColumns = max(logicalColumns, 1)
    let column = source % safeColumns
    let destination: Int? = switch direction {
    case .left:
      column > 0 ? source - 1 : nil
    case .right:
      column < safeColumns - 1 && source + 1 < ordered.count ? source + 1 : nil
    case .up:
      source >= safeColumns ? source - safeColumns : nil
    case .down:
      source + safeColumns < ordered.count ? source + safeColumns : nil
    }
    // A directional action with no card in that visual direction is a no-op. Never clamp it into
    // a different direction at the first/last row or across a logical shelf boundary.
    guard let destination else { return layout }
    let moved = ordered.remove(at: source)
    ordered.insert(moved, at: destination)
    return replacingVisiblePlacements(
      in: layout,
      preferences: preferences,
      orderedVisibleBrandIDs: ordered
    )
  }

  func moving(
    _ sourceBrandID: BrandID,
    to destinationBrandID: BrandID,
    preferences: BrandPreferencesDocument,
    layout: FridgeLayoutDocument
  ) -> FridgeLayoutDocument {
    var ordered = orderedVisibleBrandIDs(preferences: preferences, layout: layout)
    guard
      sourceBrandID != destinationBrandID,
      let source = ordered.firstIndex(of: sourceBrandID),
      let destination = ordered.firstIndex(of: destinationBrandID)
    else { return layout }
    let moved = ordered.remove(at: source)
    // Inserting at the target's original index gives drop-on-card natural bidirectional
    // semantics: an earlier source lands after the target, while a later source lands before it.
    // It also makes the final card a real end drop target in the two-brand shipped configuration.
    ordered.insert(moved, at: min(destination, ordered.endIndex))
    return replacingVisiblePlacements(
      in: layout,
      preferences: preferences,
      orderedVisibleBrandIDs: ordered
    )
  }

  // Native list offsets describe the insertion point before removal. Reuse placement replacement
  // so hidden/disabled/unknown brands and each visible brand's span survive the new ordering.
  func moving(
    fromOffsets source: IndexSet,
    toOffset destination: Int,
    preferences: BrandPreferencesDocument,
    layout: FridgeLayoutDocument
  ) -> FridgeLayoutDocument {
    var ordered = orderedVisibleBrandIDs(preferences: preferences, layout: layout)
    guard !source.isEmpty, source.allSatisfy({ ordered.indices.contains($0) }),
          (0...ordered.count).contains(destination) else { return layout }
    let moved = source.map { ordered[$0] }
    let insertion = destination - source.filter { $0 < destination }.count
    for index in source.reversed() {
      ordered.remove(at: index)
    }
    ordered.insert(contentsOf: moved, at: insertion)
    return replacingVisiblePlacements(
      in: layout,
      preferences: preferences,
      orderedVisibleBrandIDs: ordered
    )
  }

  func showing(
    _ brandID: BrandID,
    preferences: BrandPreferencesDocument,
    layout: FridgeLayoutDocument
  ) -> (preferences: BrandPreferencesDocument, layout: FridgeLayoutDocument) {
    guard preferences.preference(for: brandID)?.isEnabled == true else {
      return (preferences, layout)
    }
    var updatedPreferences = preferences
    updatedPreferences.setVisibleInFridge(true, for: brandID)
    let updatedLayout = normalised(preferences: updatedPreferences, layout: layout)
    return (updatedPreferences, updatedLayout)
  }

  func hiding(
    _ brandID: BrandID,
    preferences: BrandPreferencesDocument,
    layout: FridgeLayoutDocument
  ) -> (preferences: BrandPreferencesDocument, layout: FridgeLayoutDocument) {
    var updatedPreferences = preferences
    updatedPreferences.setVisibleInFridge(false, for: brandID)
    // Retain the hidden placement byte-for-byte so showing the brand can restore its relative intent
    // where possible. Rendering ignores it while the preference is hidden.
    return (updatedPreferences, layout)
  }

  func restoringDefault(
    preferences: BrandPreferencesDocument,
    layout: FridgeLayoutDocument
  ) -> FridgeLayoutDocument {
    let visibleIDs = preferences.orderedBrands
      .filter { $0.isEnabled && $0.isVisibleInFridge }
      .map(\.id)
    return replacingVisiblePlacements(
      in: layout,
      preferences: preferences,
      orderedVisibleBrandIDs: visibleIDs
    )
  }

  private func replacingVisiblePlacements(
    in layout: FridgeLayoutDocument,
    preferences: BrandPreferencesDocument,
    orderedVisibleBrandIDs: [BrandID]
  ) -> FridgeLayoutDocument {
    let visibleRawIDs = Set(orderedVisibleBrandIDs.map(\.rawValue))
    // Hidden, disabled and unknown placements survive normalisation. Only currently rendered brands
    // are rewritten into a collision-free logical grid.
    let retained = layout.placements.filter { !visibleRawIDs.contains($0.brandIDRaw) }
    let visible = orderedVisibleBrandIDs.enumerated().map { index, brandID in
      // Reordering changes only the origin. Preserve an optional logical span so a future or wider
      // renderer does not lose user intent merely because this editor repaired the sequence.
      let existingSpan = layout.placements.first { $0.id == brandID }?.span
      return FridgePlacement(
        brandIDRaw: brandID.rawValue,
        shelf: index / Self.logicalColumns,
        slot: index % Self.logicalColumns,
        span: existingSpan
      )
    }
    return FridgeLayoutDocument(
      formatVersion: layout.formatVersion,
      layoutVersion: layout.layoutVersion,
      placements: retained + visible
    )
  }
}
