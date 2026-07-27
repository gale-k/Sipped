import Foundation
import SwiftData

// V4 is intentionally separate from SippedMigrationPlan. Issue #150 will copy a verified V3
// source into a fresh V4 destination; adding V4 to the live plan here would rewrite the user's
// existing store before adoption and remove the guaranteed rollback boundary.
nonisolated enum SippedSchemaV4: VersionedSchema {
  static let versionIdentifier = Schema.Version(4, 0, 0)

  static var models: [any PersistentModel.Type] {
    [
      Can.self,
      Tag.self,
      ExpeditionPack.self,
      ExpeditionItem.self,
      GlobalDrinkAssociation.self,
      PortableBrandPreference.self,
      PortableAppPreference.self,
      FridgeLayout.self,
    ]
  }
}

// A V4-only plan can create and reopen fresh staging stores without ever treating a V3 store as a
// migration source. All configurations in this issue explicitly disable CloudKit.
nonisolated enum SippedV4OnlyMigrationPlan: SchemaMigrationPlan {
  static var schemas: [any VersionedSchema.Type] {
    [SippedSchemaV4.self]
  }

  static var stages: [MigrationStage] {
    []
  }
}

extension SippedStoreConfiguration {
  nonisolated static var v4Schema: Schema {
    Schema(versionedSchema: SippedSchemaV4.self)
  }

  nonisolated static func makeV4LocalContainer(
    isStoredInMemoryOnly: Bool = true
  ) throws -> ModelContainer {
    let schema = v4Schema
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
      migrationPlan: SippedV4OnlyMigrationPlan.self,
      configurations: [configuration]
    )
  }

  nonisolated static func makeV4LocalContainer(at url: URL) throws -> ModelContainer {
    let schema = v4Schema
    let configuration = ModelConfiguration(
      nil,
      schema: schema,
      url: url,
      allowsSave: true,
      cloudKitDatabase: .none
    )
    return try ModelContainer(
      for: schema,
      migrationPlan: SippedV4OnlyMigrationPlan.self,
      configurations: [configuration]
    )
  }
}
