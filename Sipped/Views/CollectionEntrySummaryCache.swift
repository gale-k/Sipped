import Combine
import Observation
import SwiftData
import os

// Observe exactly the fields used by a projection. The lock invalidates synchronously even though
// SwiftUI publication must wait until the setter finishes; obsolete projections own separate flags.
@MainActor
final class ObservedCollectionValue<Value> {
  let value: Value
  private let invalidated: OSAllocatedUnfairLock<Bool>
  var isCurrent: Bool { !invalidated.withLock { $0 } }

  init(make: () -> Value, onChange: @escaping @MainActor @Sendable () -> Void) {
    let invalidated = OSAllocatedUnfairLock(initialState: false)
    self.invalidated = invalidated
    value = withObservationTracking(make) {
      invalidated.withLock { $0 = true }
      Task { @MainActor in onChange() }
    }
  }
}

// Navigation and theme updates reuse one Home summary instead of mapping and sorting the complete
// collection for every card/column getter. Membership, preferences and layout remain explicit keys.
@MainActor
final class FridgeHomeSnapshotCache: ObservableObject {
  @Published private var revision: UInt64 = 0
  private var cans: [Can] = []
  private var brands: [BrandPreference] = []
  private var layout: FridgeLayoutDocument?
  private var projection: ObservedCollectionValue<FridgeHomeSnapshot>?
  private(set) var captureCount = 0

  func snapshot(
    cans: [Can], preferences: BrandPreferencesDocument, layout: FridgeLayoutDocument
  ) -> FridgeHomeSnapshot {
    _ = revision
    if let projection, projection.isCurrent,
       cans.elementsEqual(self.cans, by: { $0 === $1 }),
       brands == preferences.brands, self.layout == layout {
      return projection.value
    }
    self.cans = cans
    brands = preferences.brands
    self.layout = layout
    let projection = ObservedCollectionValue {
      FridgeHomeSnapshot.make(preferences: preferences, layout: layout, drinks: cans.map {
        FridgeDrinkSnapshot(brandID: $0.resolvedBrandID, status: $0.status, rating: $0.rating,
          isFavourite: $0.isFavourite, dateAdded: $0.dateAdded, dateDrank: $0.dateDrank)
      })
    } onChange: { [weak self] in
      self?.revision &+= 1
    }
    self.projection = projection
    captureCount += 1
    return projection.value
  }
}

// Root retains a small set of active-pack summaries across collection destinations. The actual
// matching implementation establishes observation, including item relationships and associations,
// so edits without a save/revision bump cannot leave an old found/wishlisted count on screen.
@MainActor
final class CollectionExpeditionSummaryCache: ObservableObject {
  private struct Entry {
    let pack: ExpeditionPack
    let cans: [Can]
    let associations: [GlobalDrinkAssociation]
    let projection: ObservedCollectionValue<ExpeditionProgressSummary>
  }

  @Published private var revision: UInt64 = 0
  private var entries: [PersistentIdentifier: Entry] = [:]
  private(set) var captureCount = 0

  func summary(
    pack: ExpeditionPack, cans: [Can], associations: [GlobalDrinkAssociation]
  ) -> ExpeditionProgressSummary {
    _ = revision
    let id = pack.persistentModelID
    if let entry = entries[id], entry.pack === pack, entry.projection.isCurrent,
       cans.elementsEqual(entry.cans, by: { $0 === $1 }),
       associations.elementsEqual(entry.associations, by: { $0 === $1 }) {
      return entry.projection.value
    }
    // Eviction only costs a later rebuild; never retain every historical pack or deleted model.
    if entries.count >= 8 && entries[id] == nil { entries.removeAll() }
    let projection = ObservedCollectionValue {
      ExpeditionProgressSummary(pack: pack, cans: cans, associations: associations)
    } onChange: { [weak self] in
      self?.revision &+= 1
    }
    entries[id] = Entry(pack: pack, cans: cans, associations: associations, projection: projection)
    captureCount += 1
    return projection.value
  }
}
