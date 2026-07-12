import Foundation

nonisolated struct FridgeLogicalSlot: Equatable, Hashable, Sendable {
  let shelf: Int
  let slot: Int
}

nonisolated enum FridgePlacementResolution: Equatable, Sendable {
  case hiddenByChoice
  case visible(FridgePlacement, reusedExisting: Bool)
  case hiddenBecauseFull

  var isVisible: Bool {
    if case .visible = self { return true }
    return false
  }
}

// Onboarding allocates only logical slots. Adaptive column counts and interactive conflict
// resolution belong to the fridge renderer/editor and never rewrite these saved coordinates.
nonisolated struct FridgePlacementPlanner: Sendable {
  static let onboardingSlots = [
    FridgeLogicalSlot(shelf: 0, slot: 0),
    FridgeLogicalSlot(shelf: 0, slot: 1),
    FridgeLogicalSlot(shelf: 1, slot: 0),
    FridgeLogicalSlot(shelf: 1, slot: 1),
  ]

  let candidateSlots: [FridgeLogicalSlot]

  init(candidateSlots: [FridgeLogicalSlot] = Self.onboardingSlots) {
    self.candidateSlots = candidateSlots
  }

  func resolve(
    brandID: BrandID,
    wantsVisible: Bool,
    layout: FridgeLayoutDocument
  ) -> FridgePlacementResolution {
    guard wantsVisible else { return .hiddenByChoice }
    let otherPlacements = layout.placements.filter { $0.brandIDRaw != brandID.rawValue }
    // Filter the finite candidate policy instead of adding slot + span. Imported future layouts
    // may contain Int.max values that are structurally valid but must never overflow arithmetic.
    let occupied = Set(candidateSlots.filter { candidate in
      otherPlacements.contains { placement in covers(candidate, by: placement) }
    })

    if let existing = layout.placements.first(where: { $0.brandIDRaw == brandID.rawValue }) {
      let width = max(existing.span ?? 1, 1)
      let coveredSlots = candidateSlots.filter { covers($0, by: existing) }
      if coveredSlots.count == width,
        !coveredSlots.isEmpty,
        coveredSlots.allSatisfy({ !occupied.contains($0) })
      {
        // Re-enabling restores a still-valid saved position instead of presenting recent activity.
        return .visible(existing, reusedExisting: true)
      }
    }

    guard let free = candidateSlots.first(where: { !occupied.contains($0) }) else {
      return .hiddenBecauseFull
    }
    return .visible(
      FridgePlacement(brandIDRaw: brandID.rawValue, shelf: free.shelf, slot: free.slot),
      reusedExisting: false
    )
  }

  private func covers(
    _ candidate: FridgeLogicalSlot,
    by placement: FridgePlacement
  ) -> Bool {
    guard candidate.shelf == placement.shelf, candidate.slot >= placement.slot else {
      return false
    }
    // Subtraction is safe after ordering because candidate slots are finite non-negative values.
    return candidate.slot - placement.slot < max(placement.span ?? 1, 1)
  }

  func applying(
    _ resolution: FridgePlacementResolution,
    for brandID: BrandID,
    to layout: FridgeLayoutDocument
  ) -> FridgeLayoutDocument {
    guard case .visible(let placement, _) = resolution else {
      // Hidden choices retain any old placement for a future safe re-enable.
      return layout
    }
    var updated = layout
    updated.placements.removeAll { $0.brandIDRaw == brandID.rawValue }
    updated.placements.append(placement)
    return updated
  }
}
