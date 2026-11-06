import Foundation
import SwiftData

extension SippedSchemaV10 {
  // Append-only mutations avoid CloudKit merging half of one recipe with half of another.
  // Every device creates a fresh event UUID; the shelf UUID stays unchanged through all edits.
  @Model final class SmartShelfMutation {
    private(set) var syncID: UUID = UUID()
    var shelfID: UUID = UUID()
    var generation: Int64 = 0
    var modifiedAt: Date = Foundation.Date.now
    var isTombstoned: Bool = false
    var definitionData: Data?

    init(_ value: SmartShelfMutationValue) {
      syncID = value.id
      shelfID = value.shelfID
      generation = value.generation
      modifiedAt = value.modifiedAt
      isTombstoned = value.isDeleted
      definitionData = value.definitionData
    }
  }
}

typealias SmartShelfMutation = SippedSchemaV10.SmartShelfMutation

// This envelope remains readable when the inner criteria version is newer than this app.
// Unknown recipes can be listed, renamed, moved, exported and deleted without decoding them.
nonisolated struct SmartShelfDefinition: Codable, Equatable, Identifiable, Sendable {
  var id: UUID
  var name: String
  var order: Double
  var criteriaData: Data
  // Nil is the v19/legacy default. Pin ordering is independent of library and brand order.
  var fridgePinOrder: Double?

  var criteria: SmartShelfCriteria? { try? SmartShelfCriteria.decode(criteriaData) }

  static func validatedName(_ source: String) throws -> String {
    let name = source.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { throw SmartShelfError.invalid("Enter a name for this Smart Shelf.") }
    return name
  }

  func encoded() throws -> Data {
    guard name == (try Self.validatedName(name)), order.isFinite,
          fridgePinOrder?.isFinite != false, !criteriaData.isEmpty else {
      throw SmartShelfError.invalid("The Smart Shelf definition is incomplete.")
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return try encoder.encode(self)
  }
}

nonisolated struct SmartShelfMutationValue: Codable, Equatable, Identifiable, Sendable {
  var id: UUID = UUID()
  var shelfID: UUID
  var generation: Int64
  // Backup envelopes use whole-second ISO-8601 dates, so canonicalize before the first write.
  var modifiedAt: Date = Date(timeIntervalSince1970: Date.now.timeIntervalSince1970.rounded(.down))
  var isDeleted = false
  var definitionData: Data

  var definition: SmartShelfDefinition? { try? JSONDecoder().decode(SmartShelfDefinition.self, from: definitionData) }

  func validated() throws -> Self {
    guard generation >= 0, modifiedAt.timeIntervalSince1970.isFinite,
          let definition, definition.id == shelfID else {
      throw SmartShelfError.invalid("A Smart Shelf mutation has invalid identity or metadata.")
    }
    _ = try definition.encoded()
    // Future criteria bytes deliberately remain opaque. Current criteria must be fully valid.
    let header = try JSONDecoder().decode(SmartShelfVersionHeader.self, from: definition.criteriaData)
    guard header.version > 0 else { throw SmartShelfError.invalid("Invalid Smart Shelf criteria version.") }
    if header.version <= SmartShelfCriteria.currentVersion { _ = try SmartShelfCriteria.decode(definition.criteriaData) }
    return self
  }
}

private nonisolated struct SmartShelfVersionHeader: Decodable { var version: Int }

nonisolated enum SmartShelfMerge {
  // Deletion is permanent for this shelf UUID. An offline edit can never resurrect a tombstone.
  // Equal generations use a timestamp then event UUID, giving every replica the same winner.
  static func precedes(_ lhs: SmartShelfMutationValue, _ rhs: SmartShelfMutationValue) -> Bool {
    if lhs.isDeleted != rhs.isDeleted { return !lhs.isDeleted }
    if lhs.generation != rhs.generation { return lhs.generation < rhs.generation }
    if lhs.modifiedAt != rhs.modifiedAt { return lhs.modifiedAt < rhs.modifiedAt }
    return lhs.id.uuidString < rhs.id.uuidString
  }

  static func winners(_ rows: [SmartShelfMutationValue]) -> [SmartShelfMutationValue] {
    Dictionary(grouping: rows, by: \.shelfID).values.compactMap { $0.max(by: precedes) }
      .sorted { $0.shelfID.uuidString < $1.shelfID.uuidString }
  }

  static func shelves(_ rows: [SmartShelfMutationValue]) -> [SmartShelfDefinition] {
    winners(rows).filter { !$0.isDeleted }.compactMap(\.definition).sorted {
      $0.order == $1.order ? $0.id.uuidString < $1.id.uuidString : $0.order < $1.order
    }
  }

  static func pinnedShelves(_ rows: [SmartShelfMutationValue]) -> [SmartShelfDefinition] {
    // Do not truncate reconciled pins: concurrent offline additions may temporarily exceed the
    // local creation limit, and every surviving identity must remain visible and manageable.
    shelves(rows).filter { $0.fridgePinOrder != nil }.sorted {
      $0.fridgePinOrder == $1.fridgePinOrder
        ? $0.id.uuidString < $1.id.uuidString : $0.fridgePinOrder! < $1.fridgePinOrder!
    }
  }
}

nonisolated enum SmartShelfStore {
  static let maximumLocalPins = 6
  static func supports(_ context: ModelContext) -> Bool {
    context.container.schema.entitiesByName["SmartShelfMutation"] != nil
  }

  static func value(_ model: SmartShelfMutation) -> SmartShelfMutationValue {
    SmartShelfMutationValue(id: model.syncID, shelfID: model.shelfID,
      generation: model.generation, modifiedAt: model.modifiedAt,
      isDeleted: model.isTombstoned, definitionData: model.definitionData ?? Data())
  }

  static func rows(in context: ModelContext) throws -> [SmartShelfMutationValue] {
    guard supports(context) else { return [] }
    return try context.fetch(FetchDescriptor<SmartShelfMutation>()).map(value)
  }

  // Preflight the entire union before touching a context. Event-ID collisions with different
  // bytes are corruption, not a reason to silently choose a recipe or overwrite unrelated data.
  static func preflight(_ incoming: [SmartShelfMutationValue], in context: ModelContext) throws {
    guard incoming.isEmpty || supports(context) else {
      throw SmartShelfError.invalid("The destination store does not support Smart Shelves.")
    }
    var seen: [UUID: SmartShelfMutationValue] = [:]
    for row in try rows(in: context) + incoming {
      _ = try row.validated()
      if let existing = seen[row.id], existing != row {
        throw SmartShelfError.invalid("A Smart Shelf event identity contains conflicting data.")
      }
      seen[row.id] = row
    }
  }

  static func insert(_ incoming: [SmartShelfMutationValue], in context: ModelContext) throws {
    try preflight(incoming, in: context)
    var existing = Set(try rows(in: context).map(\.id))
    for row in incoming where existing.insert(row.id).inserted { context.insert(SmartShelfMutation(row)) }
  }

  @MainActor
  static func save(
    _ definition: SmartShelfDefinition, deleted: Bool = false,
    expectedEventID: UUID? = nil, in context: ModelContext,
    persist: ((ModelContext) throws -> Void)? = nil
  ) throws {
    guard supports(context) else { throw SmartShelfError.invalid("Smart Shelves are waiting for the managed store.") }
    // A private transaction context prevents a failed shelf save from rolling back drink edits.
    let transaction = ModelContext(context.container)
    transaction.autosaveEnabled = false
    let current = SmartShelfMerge.winners(try rows(in: transaction)).first { $0.shelfID == definition.id }
    guard current?.isDeleted != true else { throw SmartShelfError.invalid("This shelf was deleted on another device. Save as New to keep your variation.") }
    if let expectedEventID, current?.id != expectedEventID {
      throw SmartShelfError.invalid("This shelf changed on another device. Revert to review it, or Save as New to keep your variation.")
    }
    let next = (current?.generation ?? -1).addingReportingOverflow(1)
    guard !next.overflow else { throw SmartShelfError.invalid("This shelf's mutation counter is exhausted.") }
    let row = try SmartShelfMutationValue(shelfID: definition.id, generation: next.partialValue,
      isDeleted: deleted, definitionData: definition.encoded()).validated()
    do {
      try insert([row], in: transaction)
      if let persist { try persist(transaction) } else { try transaction.saveWithRollback() }
    } catch { transaction.rollback(); throw error }
  }

  @MainActor
  static func reorder(_ ordered: [SmartShelfDefinition], in context: ModelContext) throws {
    let transaction = ModelContext(context.container)
    transaction.autosaveEnabled = false
    let winners = Dictionary(uniqueKeysWithValues: SmartShelfMerge.winners(try rows(in: transaction)).map { ($0.shelfID, $0) })
    var mutations: [SmartShelfMutationValue] = []
    for (index, definition) in ordered.enumerated() {
      guard let current = winners[definition.id], !current.isDeleted,
            var latest = current.definition else { continue }
      guard latest.order != Double(index) else { continue }
      latest.order = Double(index)
      let next = current.generation.addingReportingOverflow(1)
      guard !next.overflow else { throw SmartShelfError.invalid("This shelf's mutation counter is exhausted.") }
      mutations.append(try SmartShelfMutationValue(shelfID: latest.id, generation: next.partialValue,
        definitionData: latest.encoded()).validated())
    }
    do { try insert(mutations, in: transaction); try transaction.saveWithRollback() }
    catch { transaction.rollback(); throw error }
  }

  @MainActor
  static func setPinned(_ pinned: Bool, shelfID: UUID, in context: ModelContext) throws {
    // Fetch the authoritative definition at the action boundary, retaining remote renames/edits.
    let rows = try rows(in: ModelContext(context.container))
    guard let current = SmartShelfMerge.winners(rows).first(where: { $0.shelfID == shelfID }),
          !current.isDeleted, var definition = current.definition else {
      throw SmartShelfError.invalid("This shelf is unavailable or was deleted. Wait for its saved definition.")
    }
    guard (definition.fridgePinOrder != nil) != pinned else { return }
    let pins = SmartShelfMerge.pinnedShelves(rows)
    guard !pinned || pins.count < maximumLocalPins else {
      throw SmartShelfError.invalid("You can pin up to six Smart Shelves. Unpin one before adding another.")
    }
    definition.fridgePinOrder = pinned ? (pins.compactMap(\.fridgePinOrder).max() ?? -1) + 1 : nil
    try save(definition, expectedEventID: current.id, in: context)
  }

  @MainActor
  static func reorderPins(_ ids: [UUID], in context: ModelContext) throws {
    let transaction = ModelContext(context.container)
    transaction.autosaveEnabled = false
    let winners = SmartShelfMerge.winners(try rows(in: transaction))
    var mutations: [SmartShelfMutationValue] = []
    for (index, id) in ids.enumerated() {
      guard let current = winners.first(where: { $0.shelfID == id }), !current.isDeleted,
            var definition = current.definition, definition.fridgePinOrder != nil else { continue }
      guard definition.fridgePinOrder != Double(index) else { continue }
      definition.fridgePinOrder = Double(index)
      let next = current.generation.addingReportingOverflow(1)
      guard !next.overflow else { throw SmartShelfError.invalid("This shelf's mutation counter is exhausted.") }
      mutations.append(try SmartShelfMutationValue(shelfID: id, generation: next.partialValue,
        definitionData: definition.encoded()).validated())
    }
    // A reorder is one local transaction; concurrent whole-definition edits follow shelf LWW.
    do { try insert(mutations, in: transaction); try transaction.saveWithRollback() }
    catch { transaction.rollback(); throw error }
  }
}

// Backup scopes select complete recipes. A selected-brand archive includes only single-brand
// shelves for that brand; dynamic/multi-brand and unknown future recipes require a complete ZIP.
nonisolated enum SmartShelfBackup {
  static func projected(_ rows: [SmartShelfMutationValue], scope: BackupExportScope) -> [SmartShelfMutationValue] {
    SmartShelfMerge.winners(rows).filter { row in
      switch scope.kind {
      case .completeApp, .preferencesOnly: return true
      case .selectedBrand:
        guard let recipe = row.definition?.criteria, let brand = recipe.scope.brandID else { return false }
        return brand.rawValue == scope.selectedBrandIDRaw
          && recipe.brandIDs.allSatisfy { $0 == brand }
          && recipe.references.allSatisfy { $0.brandID == nil || $0.brandID == brand }
          && (recipe.exactPackaging == nil || recipe.exactPackaging?.brandID == brand)
      }
    }
  }

  static func validate(_ rows: [SmartShelfMutationValue]?, version: Int, scope: BackupExportScope) throws {
    guard version >= 19 else {
      guard rows == nil else { throw SmartShelfError.invalid("Older backups cannot contain Smart Shelves.") }
      return
    }
    guard let rows else { throw SmartShelfError.invalid("The v19 backup is missing its Smart Shelves payload.") }
    guard Set(rows.map(\.id)).count == rows.count else { throw SmartShelfError.invalid("Duplicate Smart Shelf mutation identities.") }
    for row in rows { _ = try row.validated() }
    guard projected(rows, scope: scope).count == rows.count else {
      throw SmartShelfError.invalid("A Smart Shelf lies outside the selected backup scope.")
    }
  }

  // Scope replacement still unions shelf events. Absence is never deletion, including old ZIPs;
  // only an explicit archived tombstone deletes a saved view. Drinks retain normal replace rules.
  static func restore(_ rows: [SmartShelfMutationValue]?, in context: ModelContext) throws {
    if let rows { try SmartShelfStore.insert(rows, in: context) }
  }
}
