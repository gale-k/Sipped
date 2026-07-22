import Foundation

// The Home screen needs only small immutable values. Keeping SwiftData models and catalogue packs
// out of this layer prevents a fridge redraw from decoding artwork or the complete product range.
nonisolated struct FridgeDrinkSnapshot: Equatable, Sendable {
  let brandID: BrandID
  let status: CanStatus
  let rating: Double
  let isFavourite: Bool
  let dateAdded: Date
  let dateDrank: Date?

  init(
    brandID: BrandID,
    status: CanStatus,
    rating: Double,
    isFavourite: Bool = false,
    dateAdded: Date = .distantPast,
    dateDrank: Date? = nil
  ) {
    self.brandID = brandID
    self.status = status
    self.rating = rating
    self.isFavourite = isFavourite
    // The default keeps existing fixtures source-compatible while live records always supply their
    // saved creation date. No date is persisted or migrated by this transient Home snapshot.
    self.dateAdded = dateAdded
    self.dateDrank = dateDrank
  }

  // Recent fridge activity means either adding the record or drinking it, whichever happened
  // later. Malformed imports with an older drank date therefore cannot displace a newer add date.
  var latestFridgeActivityDate: Date {
    guard let dateDrank else { return dateAdded }
    return max(dateAdded, dateDrank)
  }
}

// One summary contains the neutral presentation metadata and inexpensive user-record totals needed
// by both the visual fridge and its accessible list alternative.
nonisolated struct FridgeBrandSummary: Identifiable, Equatable, Sendable {
  let id: BrandID
  let displayName: String
  let shortDisplayName: String?
  let monogram: String
  let accentHex: String
  let configuredFridgeColourHex: String?
  // This legacy resolution remains available to existing snapshot consumers, but current can
  // artwork deliberately ignores it so every design uses one consistent Red Bull-sized frame.
  let canSilhouette: FridgeCanSilhouette
  let canDesign: CanDesignPreset
  let canDesignSecondaryColour: CanDesignSecondaryColour
  let trackedCount: Int
  let drankCount: Int
  let wishlistCount: Int
  let unratedCount: Int
  let recentStockItems: [FridgeDisplayStockItem]
  let recentDrankItems: [FridgeDisplayStockItem]

  init(
    id: BrandID,
    displayName: String,
    shortDisplayName: String?,
    monogram: String,
    accentHex: String,
    configuredFridgeColourHex: String?,
    canSilhouette: FridgeCanSilhouette,
    canDesign: CanDesignPreset = .defaultValue,
    canDesignSecondaryColour: CanDesignSecondaryColour = .defaultValue,
    trackedCount: Int,
    drankCount: Int,
    wishlistCount: Int,
    unratedCount: Int,
    recentStockItems: [FridgeDisplayStockItem] = [],
    recentDrankItems: [FridgeDisplayStockItem] = []
  ) {
    self.id = id
    self.displayName = displayName
    self.shortDisplayName = shortDisplayName
    self.monogram = monogram
    self.accentHex = accentHex
    self.configuredFridgeColourHex = configuredFridgeColourHex
    self.canSilhouette = canSilhouette
    // The default keeps source compatibility for neutral summaries created outside Home while all
    // real fridge snapshots still pass the brand's resolved preference explicitly.
    self.canDesign = canDesign
    self.canDesignSecondaryColour = canDesignSecondaryColour
    self.trackedCount = trackedCount
    self.drankCount = drankCount
    self.wishlistCount = wishlistCount
    self.unratedCount = unratedCount
    // Ordered lightweight stock values remain independent from the exact totals shown in the footer.
    self.recentStockItems = recentStockItems
    self.recentDrankItems = recentDrankItems
  }

  var primaryCountText: String {
    "\(trackedCount) tracked"
  }

  func accessibilityValue(wishlistFeaturesEnabled: Bool = true) -> String {
    // Wishlist records remain part of the neutral tracked total, while the dedicated phrase is
    // omitted with the rest of the feature's presentation when the preference is disabled.
    let visibleParts = [
      "\(trackedCount) tracked",
      "\(drankCount) drank",
      wishlistFeaturesEnabled ? "\(wishlistCount) wishlisted" : nil,
      "\(unratedCount) unrated",
    ]
    return visibleParts.compactMap(\.self).joined(separator: ", ")
  }
}

nonisolated struct FridgeHomeSnapshot: Equatable, Sendable {
  let brands: [FridgeBrandSummary]

  // Preference order is the durable logical order. Physical shelf and slot placement deliberately
  // remain a separate #41 concern so rendering this screen never rewrites a saved layout.
  static func make(
    preferences: BrandPreferencesDocument,
    layout: FridgeLayoutDocument,
    registry: BrandRegistry = .supported,
    drinks: [FridgeDrinkSnapshot]
  ) -> FridgeHomeSnapshot {
    let drinksByBrand = Dictionary(grouping: drinks, by: \.brandID)
    let preferenceByID = Dictionary(uniqueKeysWithValues: preferences.brands.map { ($0.id, $0) })
    let orderedIDs = FridgeLayoutEditor().orderedVisibleBrandIDs(
      preferences: preferences,
      layout: layout
    )
    let summaries = orderedIDs.compactMap { brandID -> FridgeBrandSummary? in
      guard let preference = preferenceByID[brandID] else { return nil }

      let visual = preference.resolvedFallbackVisual(registry: registry)
      let matchingDrinks = drinksByBrand[preference.id] ?? []
      let recentStockItems = matchingDrinks.enumerated()
        .sorted { lhs, rhs in
          // Preserve incoming order for equal timestamps so old imports with coarse dates do not
          // flicker between status treatments across otherwise identical snapshot rebuilds.
          let lhsDate = lhs.element.latestFridgeActivityDate
          let rhsDate = rhs.element.latestFridgeActivityDate
          if lhsDate == rhsDate { return lhs.offset < rhs.offset }
          return lhsDate > rhsDate
        }
        .map {
          FridgeDisplayStockItem(
            status: $0.element.status,
            isFavourite: $0.element.isFavourite
          )
        }
      // All Brands needs only the six newest drank records; precomputing that bounded subset keeps
      // filtering out of every SwiftUI shelf-row reconstruction.
      let recentDrankItems = Array(
        recentStockItems.lazy
          .filter { $0.status == .drank }
          .prefix(FridgeAllBrandsStockPlan.slotsPerBrand)
      )
      return FridgeBrandSummary(
        id: preference.id,
        displayName: preference.resolvedDisplayName(registry: registry),
        shortDisplayName: nil,
        monogram: visual.monogram,
        accentHex: visual.accentHex,
        configuredFridgeColourHex: preference.resolvedConfiguredColourHex,
        canSilhouette: FridgeCanSilhouette.resolve(
          preferredRaw: preference.defaultShelfStyleRaw,
          fallbackRaw: visual.silhouetteToken
        ),
        // Resolve the open persistence value once per brand. Every bounded shelf can then receives
        // the same cheap enum value, avoiding repeated string work inside SwiftUI's render tree.
        canDesign: preferences.canDesign(for: preference.id),
        canDesignSecondaryColour: preferences.canDesignSecondaryColour(for: preference.id),
        trackedCount: matchingDrinks.count,
        drankCount: matchingDrinks.lazy.filter { $0.status == .drank }.count,
        wishlistCount: matchingDrinks.lazy.filter { $0.status == .wishlist }.count,
        // Only consumed drinks are expected to have ratings; wishlist and bought rows therefore do
        // not inflate the useful "to rate" count shown on the fridge.
        unratedCount: matchingDrinks.lazy.filter { $0.status == .drank && $0.rating <= 0 }.count,
        recentStockItems: recentStockItems,
        recentDrankItems: recentDrankItems
      )
    }
    return FridgeHomeSnapshot(brands: summaries)
  }
}

private nonisolated struct FridgeBrandPresentation: Sendable {
  let displayName: String
  let shortDisplayName: String?
  let monogram: String
  let accentHex: String
}

private extension BrandResolution {
  // Unknown brand identifiers remain visible and textual instead of being guessed as Monster or
  // silently removed. Their neutral visual tokens are supplied by the registry fallback.
  nonisolated var fridgePresentation: FridgeBrandPresentation {
    switch self {
    case .known(let definition):
      FridgeBrandPresentation(
        displayName: definition.displayName,
        shortDisplayName: definition.shortDisplayName,
        monogram: definition.fallbackVisual.monogram,
        accentHex: definition.fallbackVisual.accentHex
      )
    case .unknown(let definition):
      FridgeBrandPresentation(
        displayName: "Unknown brand",
        shortDisplayName: nil,
        monogram: definition.fallbackVisual.monogram,
        accentHex: definition.fallbackVisual.accentHex
      )
    }
  }
}
