import Foundation
import SwiftData

// Shelf events travel with the managed store across adoption, account rollback and reviewed local
// imports. Hydration projects the same rows directly; no UserDefaults/file cache can overwrite them.
nonisolated struct SippedV10SmartShelfAdoptionSnapshot: Codable, Equatable, Sendable {
  let rows: [SmartShelfMutationValue]

  @MainActor static func capture(from container: ModelContainer) throws -> Self? {
    guard !container.mainContext.hasChanges else {
      throw SippedV4VerificationError.destinationHasPendingChanges
    }
    return try capture(from: ModelContext(container))
  }

  static func capture(from context: ModelContext) throws -> Self? {
    let captured = try SmartShelfStore.rows(in: context)
    guard !captured.isEmpty else { return nil }
    try SmartShelfStore.preflight([], in: context)
    let rows = Dictionary(grouping: captured, by: \.id).values.compactMap(\.first)
      .sorted { $0.id.uuidString < $1.id.uuidString }
    return Self(rows: rows)
  }

  @MainActor func preflight(in destination: ModelContainer) throws {
    try SmartShelfStore.preflight(rows, in: ModelContext(destination))
  }

  @MainActor func copy(to destination: ModelContainer) throws {
    let context = ModelContext(destination)
    context.autosaveEnabled = false
    do {
      try SmartShelfStore.insert(rows, in: context)
      try context.saveWithRollback()
    } catch { context.rollback(); throw error }
    let stored = try SmartShelfStore.rows(in: ModelContext(destination))
    guard rows.allSatisfy(stored.contains) else {
      throw SmartShelfError.invalid("The copied Smart Shelves could not be verified.")
    }
  }
}
