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
    // These labels match the combined Fridge Style picker. The stable raw values remain unchanged,
    // including the historic `display` value now presented as Stylised Brands.
    case .legacy: "Legacy"
    case .display: "Stylised Brands"
    case .allBrands: "Mini Fridge"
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
    case .byBrand: "Customise Stylised Brands Layout"
    case .allBrands: "Customise Mini Fridge Layout"
    case .list: "Customise List Order"
    }
  }

  var editorTitle: String {
    switch self {
    case .legacy: "Legacy Layout"
    case .byBrand: "Stylised Brands Layout"
    case .allBrands: "Mini Fridge Layout"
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

// The shared display fridge gives every visible brand one bounded shelf. Drank records alone drive
// its fill, while lightweight favourite metadata lets their visible badges remain truthful.
nonisolated struct FridgeAllBrandsStockPlan: Equatable, Sendable {
  static let slotsPerBrand = 6

  let slots: [FridgeDisplayStockSlot]
  let drankCount: Int

  var filledCount: Int { min(max(drankCount, 0), Self.slotsPerBrand) }
  var overflowCount: Int { max(drankCount - Self.slotsPerBrand, 0) }

  static func make(
    recentDrankItems: [FridgeDisplayStockItem],
    drankCount: Int
  ) -> FridgeAllBrandsStockPlan {
    let safeDrankCount = max(drankCount, 0)
    // The snapshot supplies a pre-filtered newest-first prefix, keeping repeated SwiftUI row
    // construction bounded even for brands with very large histories.
    let visibleCount = min(safeDrankCount, recentDrankItems.count, slotsPerBrand)
    let visibleItems = Array(recentDrankItems.prefix(visibleCount))
    let slots = (0..<slotsPerBrand).map { position in
      let item = position < visibleItems.count ? visibleItems[position] : nil
      return FridgeDisplayStockSlot(
        shelf: 0,
        position: position,
        state: item == nil ? .empty : .drank,
        isFavourite: item?.isFavourite ?? false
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

  // A tracked record's saved status maps directly to its inexpensive decorative shelf treatment.
  // Keeping this conversion in the model prevents the SwiftUI shelf from reading full Can values.
  init(status: CanStatus) {
    switch status {
    case .drank: self = .drank
    case .bought: self = .bought
    case .wishlist: self = .wishlist
    }
  }
}

// Status and favourite are deliberately independent: a favourite wishlist record must still
// disappear when Wishlist presentation is disabled, even though its visible badge becomes a heart.
nonisolated struct FridgeDisplayStockItem: Equatable, Sendable {
  let status: CanStatus
  let isFavourite: Bool
}

nonisolated struct FridgeDisplayStockSlot: Equatable, Sendable, Identifiable {
  let shelf: Int
  let position: Int
  let state: FridgeDisplayStockState
  let isFavourite: Bool

  init(
    shelf: Int,
    position: Int,
    state: FridgeDisplayStockState,
    isFavourite: Bool = false
  ) {
    self.shelf = shelf
    self.position = position
    self.state = state
    self.isFavourite = isFavourite
  }

  // Shelf and position are fixed physical coordinates, providing stable SwiftUI identity even
  // when collection counts change between renders.
  var id: Int { (shelf * FridgeDisplayStockPlan.slotsPerShelf) + position }

  // A filled heart takes visual priority for favourites while the underlying state remains
  // available to filtering, counts and placeholder rendering.
  var badgeSystemImage: String? {
    guard state != .empty else { return nil }
    if isFavourite { return "heart.fill" }
    switch state {
    case .drank: return "checkmark"
    case .bought: return "bag.fill"
    case .wishlist: return "star.fill"
    case .empty: return nil
    }
  }
}

// A bounded plan turns arbitrarily large collections into three predictable shelves. Exact counts
// remain visible in the cabinet footer, while the view creates at most eighteen inexpensive cans.
nonisolated struct FridgeDisplayStockPlan: Equatable, Sendable {
  static let shelfCount = 3
  static let slotsPerShelf = 6
  static let capacity = shelfCount * slotsPerShelf

  let shelves: [[FridgeDisplayStockSlot]]
  let trackedCount: Int

  var filledCount: Int { min(max(trackedCount, 0), Self.capacity) }
  var overflowCount: Int { max(trackedCount - Self.capacity, 0) }

  static func make(recentItems: [FridgeDisplayStockItem]) -> FridgeDisplayStockPlan {
    let visibleItems = Array(recentItems.prefix(capacity))

    let shelves = (0..<shelfCount).map { shelf in
      (0..<slotsPerShelf).map { position in
        let linearIndex = (shelf * slotsPerShelf) + position
        let item = linearIndex < visibleItems.count ? visibleItems[linearIndex] : nil
        return FridgeDisplayStockSlot(
          shelf: shelf,
          position: position,
          // Row-major placement makes the newest record the first can on the top shelf.
          state: item.map { FridgeDisplayStockState(status: $0.status) } ?? .empty,
          isFavourite: item?.isFavourite ?? false
        )
      }
    }
    return FridgeDisplayStockPlan(shelves: shelves, trackedCount: recentItems.count)
  }
}
