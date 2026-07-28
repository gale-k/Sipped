import Foundation
import SwiftData

// V3 adds explicit per-can applicability switches without changing the frozen V1 or V2 schemas.
nonisolated enum SippedSchemaV3: VersionedSchema {
  static let versionIdentifier = Schema.Version(3, 0, 0)

  static var models: [any PersistentModel.Type] {
    [Can.self, Tag.self, ExpeditionPack.self, ExpeditionItem.self, GlobalDrinkAssociation.self]
  }
}

// The additive Boolean defaults make V2 to V3 a lightweight migration. Existing cans continue to
// participate in Story completeness and begin with Texture off until the user explicitly enables it.
nonisolated enum SippedMigrationPlan: SchemaMigrationPlan {
  static var schemas: [any VersionedSchema.Type] {
    [SippedSchemaV1.self, SippedSchemaV2.self, SippedSchemaV3.self]
  }

  static var stages: [MigrationStage] {
    [v1ToV2, v2ToV3]
  }

  private static let v1ToV2 = MigrationStage.custom(
    fromVersion: SippedSchemaV1.self,
    toVersion: SippedSchemaV2.self,
    willMigrate: nil,
    didMigrate: { context in
      try SippedV1ToV2Migration.assignProvenBrandMetadata(in: context)
    }
  )

  private static let v2ToV3 = MigrationStage.lightweight(
    fromVersion: SippedSchemaV2.self,
    toVersion: SippedSchemaV3.self
  )
}

extension SippedStoreConfiguration {
  nonisolated static var currentSchema: Schema {
    Schema(versionedSchema: SippedSchemaV3.self)
  }

  nonisolated static var currentStoreURL: URL {
    // Constructing the explicit local configuration is read-only and resolves the same default
    // URL used by makeCurrentContainer without opening or migrating the preserved store.
    ModelConfiguration(
      nil,
      schema: currentSchema,
      isStoredInMemoryOnly: false,
      allowsSave: true,
      groupContainer: .none,
      cloudKitDatabase: .none
    ).url
  }

  nonisolated static func makeCurrentContainer(
    isStoredInMemoryOnly: Bool = false
  ) throws -> ModelContainer {
    let schema = currentSchema
    // The existing V3 store is the rollback source and is always local. Cloud adoption must copy
    // into a fresh V4 store rather than reopening this configuration with CloudKit enabled.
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
      migrationPlan: SippedMigrationPlan.self,
      configurations: [configuration]
    )
  }

  nonisolated static func makeCurrentContainer(at url: URL) throws -> ModelContainer {
    let schema = currentSchema
    // Migration, recovery and test URLs remain explicitly local for the same V3 safety boundary.
    let configuration = ModelConfiguration(
      nil,
      schema: schema,
      url: url,
      allowsSave: true,
      cloudKitDatabase: .none
    )
    return try ModelContainer(
      for: schema,
      migrationPlan: SippedMigrationPlan.self,
      configurations: [configuration]
    )
  }

  // Live aliases now point at V4, so previews must use the V4-only in-memory role. Historical V3
  // migration tests continue to call makeCurrentContainer explicitly and never discover CloudKit.
  nonisolated static func makePreviewContainer() -> ModelContainer {
    do {
      return try makeV4PreviewContainer()
    } catch {
      preconditionFailure("Unable to create the local preview store: \(error)")
    }
  }
}
