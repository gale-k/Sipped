import Foundation
import SwiftData

// V1 is the exact schema used by the pre-multi-brand app. Its nested model declarations are frozen
// so adding V2 fields later cannot silently change the source schema in the migration plan.
nonisolated enum SippedSchemaV1: VersionedSchema {
  static let versionIdentifier = Schema.Version(1, 0, 0)

  static var models: [any PersistentModel.Type] {
    [
      Can.self,
      Tag.self,
      ExpeditionPack.self,
      ExpeditionItem.self,
      GlobalDrinkAssociation.self,
    ]
  }
}

// Backup creation must never know about V2: this source-only plan guarantees that opening the
// legacy store for its final safety snapshot cannot begin migration as a side effect.
nonisolated enum SippedV1OnlyMigrationPlan: SchemaMigrationPlan {
  static var schemas: [any VersionedSchema.Type] {
    [SippedSchemaV1.self]
  }

  static var stages: [MigrationStage] {
    []
  }
}

// Centralising construction prevents a future migration from accidentally using a new store name
// or URL and presenting an empty collection instead of the existing default SwiftData store.
nonisolated enum SippedStoreConfiguration {
  static var v1Schema: Schema {
    Schema(versionedSchema: SippedSchemaV1.self)
  }

  static func makeV1Container(isStoredInMemoryOnly: Bool = false) throws -> ModelContainer {
    let schema = v1Schema
    // Frozen V1 sources and fixtures are local-only; entitlement discovery must never attach the
    // user's safety-copy source store to CloudKit.
    let configuration = ModelConfiguration(
      nil,
      schema: schema,
      isStoredInMemoryOnly: isStoredInMemoryOnly,
      allowsSave: true,
      groupContainer: .none,
      cloudKitDatabase: .none
    )
    return try ModelContainer(
      for: schema,
      migrationPlan: SippedV1OnlyMigrationPlan.self,
      configurations: [configuration]
    )
  }

  static func makeV1Container(at url: URL) throws -> ModelContainer {
    let schema = v1Schema
    // Explicit test/fixture URLs never opt into CloudKit and cannot redirect the production store.
    let configuration = ModelConfiguration(
      nil,
      schema: schema,
      url: url,
      allowsSave: true,
      cloudKitDatabase: .none
    )
    return try ModelContainer(
      for: schema,
      migrationPlan: SippedV1OnlyMigrationPlan.self,
      configurations: [configuration]
    )
  }
}
