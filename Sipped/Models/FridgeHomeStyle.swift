import Foundation

// The Fridge/List choice is persisted independently from the visual fridge style. Keeping the
// established key and raw values here lets Settings and the Fridge read one shared preference.
nonisolated enum FridgeHomePresentation: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
  case fridge
  case list

  static let storageKey = "fridgeHomePresentation"
  static let defaultValue = FridgeHomePresentation.fridge

  var id: String { rawValue }

  var title: String {
    switch self {
    case .fridge: "Fridge"
    case .list: "List"
    }
  }

  var explanation: String {
    switch self {
    case .fridge: "Show the selected visual fridge style."
    case .list: "Show the same brands and summaries in an accessible list."
    }
  }

  // Unknown future values retain the long-standing visual fridge fallback without rewriting disk.
  static func resolve(_ rawValue: String?) -> FridgeHomePresentation {
    rawValue.flatMap(FridgeHomePresentation.init(rawValue:)) ?? defaultValue
  }
}

// The visual fridge choice is a user preference rather than navigation state. Raw string storage
// keeps the option stable across launches and lets future builds add styles without a migration.
nonisolated enum FridgeHomeStyle: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
  case legacy
  case display
  case allBrands = "all-brands"

  static let storageKey = "fridgeHomeStyle"
  static let defaultValue = FridgeHomeStyle.legacy

  var id: String { rawValue }

  var title: String {
    switch self {
    // Short labels keep all three native segments readable on compact iPhone widths. The
    // surrounding Fridge Style heading and explanation provide the full context.
    case .legacy: "Legacy"
    case .display: "By Brand"
    case .allBrands: "All Brands"
    }
  }

  var explanation: String {
    switch self {
    case .legacy:
      "Keep the original Sipped cooler with one glass brand card in each bay."
    case .display:
      "Show every brand inside its own lit glass-front cabinet with stocked shelves."
    case .allBrands:
      "Put every visible brand in one shared display fridge, stocked by how many drinks you have finished from each brand."
    }
  }

  // Unknown future values fail safely to the established presentation without rewriting storage.
  static func resolve(_ rawValue: String?) -> FridgeHomeStyle {
    rawValue.flatMap(FridgeHomeStyle.init(rawValue:)) ?? defaultValue
  }
}

// Layout customisation follows the effective Fridge Style without introducing another preference.
// List takes precedence over the preserved visual style, matching the same resolution used by Home.
nonisolated enum FridgeLayoutEditingMode: Equatable, Sendable {
  case legacy
  case byBrand
  case allBrands
  case list

  static func resolve(
    presentationRaw: String?,
    styleRaw: String?
  ) -> FridgeLayoutEditingMode {
    if FridgeHomePresentation.resolve(presentationRaw) == .list { return .list }
    switch FridgeHomeStyle.resolve(styleRaw) {
    case .legacy: return .legacy
    case .display: return .byBrand
    case .allBrands: return .allBrands
    }
  }

  var settingsActionTitle: String {
    switch self {
    case .legacy: "Customise Legacy Layout"
    case .byBrand: "Customise By Brand Layout"
    case .allBrands: "Customise All Brands Layout"
    case .list: "Customise List Order"
    }
  }

  var editorTitle: String {
    switch self {
    case .legacy: "Legacy Layout"
    case .byBrand: "By Brand Layout"
    case .allBrands: "All Brands Layout"
    case .list: "List Order"
    }
  }

  var visibleSectionTitle: String {
    switch self {
    case .legacy: "Visible fridge bays"
    case .byBrand: "Brand cabinet order"
    case .allBrands: "Shared fridge shelf order"
    case .list: "Visible list order"
    }
  }

  var explanation: String {
    switch self {
    case .legacy:
      "Arrange brands across the Legacy fridge’s two-bay shelves."
    case .byBrand:
      "Choose the order of the individual brand cabinets."
    case .allBrands:
      "Choose the top-to-bottom brand shelf order inside the shared fridge."
    case .list:
      "Choose the top-to-bottom order used by the List presentation."
    }
  }

  var addBrandPlacementText: String {
    switch self {
    case .legacy: "Adds a shelf if needed"
    case .byBrand: "Adds a brand cabinet"
    case .allBrands: "Adds a shared-fridge shelf"
    case .list: "Adds it to the list"
    }
  }

  var logicalMoveColumns: Int { self == .legacy ? FridgeLayoutEditor.logicalColumns : 1 }

  func positionText(index: Int, placement: FridgePlacement?) -> String {
    switch self {
    case .legacy:
      guard let placement else { return "Position pending" }
      return "Shelf \(placement.shelf + 1), position \(placement.slot + 1)"
    case .byBrand: return "Cabinet \(index + 1)"
    case .allBrands: return "Shared shelf \(index + 1)"
    case .list: return "List item \(index + 1)"
    }
  }
}

// The shared display fridge gives every visible brand one bounded shelf. Drank totals alone drive
// its fill, matching the user's requested meaning while capping decorative work for large histories.
nonisolated struct FridgeAllBrandsStockPlan: Equatable, Sendable {
  static let slotsPerBrand = 5

  let slots: [FridgeDisplayStockSlot]
  let drankCount: Int

  var filledCount: Int { min(max(drankCount, 0), Self.slotsPerBrand) }
  var overflowCount: Int { max(drankCount - Self.slotsPerBrand, 0) }

  static func make(drankCount: Int) -> FridgeAllBrandsStockPlan {
    let safeDrankCount = max(drankCount, 0)
    let visibleCount = min(safeDrankCount, slotsPerBrand)
    let slots = (0..<slotsPerBrand).map { position in
      FridgeDisplayStockSlot(
        shelf: 0,
        position: position,
        state: position < visibleCount ? .drank : .empty
      )
    }
    return FridgeAllBrandsStockPlan(slots: slots, drankCount: safeDrankCount)
  }
}

// Brand creation already stores these open string tokens. Resolving them once into a closed visual
// choice keeps malformed or future metadata from changing the geometry of the display fridge.
nonisolated enum FridgeCanSilhouette: String, Equatable, Sendable {
  case standard
  case slim

  static func resolve(preferredRaw: String?, fallbackRaw: String) -> FridgeCanSilhouette {
    let preferred = preferredRaw?.trimmingCharacters(in: .whitespacesAndNewlines)
    switch preferred {
    case "slim-can": return .slim
    case "standard-can": return .standard
    default: return fallbackRaw == "slim-can" ? .slim : .standard
    }
  }
}

// Stock status changes only the decorative treatment of a can. The whole cabinet remains the one
// interactive brand button, so Home never introduces nested controls or a second routing contract.
nonisolated enum FridgeDisplayStockState: Equatable, Sendable {
  case drank
  case bought
  case wishlist
  case empty
}

nonisolated struct FridgeDisplayStockSlot: Equatable, Sendable, Identifiable {
  let shelf: Int
  let position: Int
  let state: FridgeDisplayStockState

  // Shelf and position are fixed physical coordinates, providing stable SwiftUI identity even
  // when collection counts change between renders.
  var id: Int { (shelf * FridgeDisplayStockPlan.slotsPerShelf) + position }
}

// A bounded plan turns arbitrarily large collections into three predictable shelves. Exact counts
// remain visible in the cabinet footer, while the view creates at most twelve inexpensive cans.
nonisolated struct FridgeDisplayStockPlan: Equatable, Sendable {
  static let shelfCount = 3
  static let slotsPerShelf = 4
  static let capacity = shelfCount * slotsPerShelf

  let shelves: [[FridgeDisplayStockSlot]]
  let trackedCount: Int

  var filledCount: Int { min(max(trackedCount, 0), Self.capacity) }
  var overflowCount: Int { max(trackedCount - Self.capacity, 0) }

  static func make(
    trackedCount: Int,
    drankCount: Int,
    wishlistCount: Int
  ) -> FridgeDisplayStockPlan {
    let safeTrackedCount = max(trackedCount, 0)
    let visibleCount = min(safeTrackedCount, capacity)
    var remaining = visibleCount

    // Clamp each status independently so malformed imported totals can never overrun the cabinet.
    let visibleDrank = min(max(drankCount, 0), remaining)
    remaining -= visibleDrank
    let inferredBought = max(safeTrackedCount - max(drankCount, 0) - max(wishlistCount, 0), 0)
    let visibleBought = min(inferredBought, remaining)
    remaining -= visibleBought
    let visibleWishlist = min(max(wishlistCount, 0), remaining)
    remaining -= visibleWishlist

    // Any inconsistent remainder receives a neutral bought treatment rather than disappearing.
    let states =
      Array(repeating: FridgeDisplayStockState.drank, count: visibleDrank)
      + Array(repeating: .bought, count: visibleBought + remaining)
      + Array(repeating: .wishlist, count: visibleWishlist)

    let shelves = (0..<shelfCount).map { shelf in
      (0..<slotsPerShelf).map { position in
        let linearIndex = (shelf * slotsPerShelf) + position
        return FridgeDisplayStockSlot(
          shelf: shelf,
          position: position,
          state: linearIndex < states.count ? states[linearIndex] : .empty
        )
      }
    }
    return FridgeDisplayStockPlan(shelves: shelves, trackedCount: safeTrackedCount)
  }
}
