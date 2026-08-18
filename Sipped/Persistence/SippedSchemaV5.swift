import Foundation
import SwiftData

// V5 is deliberately additive. Every established V4 entity keeps its exact model type and entity
// shape, while packaging metadata lives in three new scalar-linked entities. This preserves the
// V4 adoption/rollback boundary and never rewrites Can.syncID, backupID or its CloudKit row.
nonisolated enum SippedSchemaV5: VersionedSchema {
  static let versionIdentifier = Schema.Version(5, 0, 0)

  static var models: [any PersistentModel.Type] {
    [
      SippedSchemaV4.Can.self,
      SippedSchemaV4.Tag.self,
      SippedSchemaV4.ExpeditionPack.self,
      SippedSchemaV4.ExpeditionItem.self,
      SippedSchemaV4.GlobalDrinkAssociation.self,
      SippedSchemaV4.PortableBrandPreference.self,
      SippedSchemaV4.PortableAppPreference.self,
      SippedSchemaV4.FridgeLayout.self,
      DrinkFamily.self,
      PackagingVariant.self,
      PackagingVariantLink.self,
    ]
  }
}

// Adding optional/defaulted scalar entities is a lightweight migration. The production store name
// remains unchanged so existing V4 local and CloudKit replicas migrate in place instead of silently
// selecting an empty database.
nonisolated enum SippedV5MigrationPlan: SchemaMigrationPlan {
  static var schemas: [any VersionedSchema.Type] {
    [SippedSchemaV4.self, SippedSchemaV5.self]
  }

  static var stages: [MigrationStage] {
    [
      MigrationStage.lightweight(
        fromVersion: SippedSchemaV4.self,
        toVersion: SippedSchemaV5.self
      )
    ]
  }
}

extension SippedStoreConfiguration {
  nonisolated static var v5Schema: Schema {
    Schema(versionedSchema: SippedSchemaV5.self)
  }

  nonisolated static func v5ProductionCloudConfiguration() -> ModelConfiguration {
    ModelConfiguration(
      SippedCloudContainer.productionStoreName,
      schema: v5Schema,
      isStoredInMemoryOnly: false,
      allowsSave: true,
      groupContainer: .none,
      cloudKitDatabase: .private(SippedCloudContainer.identifier)
    )
  }

  nonisolated static var v5ProductionCloudStoreURL: URL {
    v5ProductionCloudConfiguration().url
  }

  @MainActor
  static func makeV5ProductionCloudContainer() throws -> ModelContainer {
    guard SippedCloudPlatformPolicy.usesPrivateCloudDatabase else {
      throw SippedCloudStoreError.privateCloudUnavailableOnPlatform
    }
    return try ModelContainer(
      for: v5Schema,
      migrationPlan: SippedV5MigrationPlan.self,
      configurations: [v5ProductionCloudConfiguration()]
    )
  }

  @MainActor
  static func makeV5ProductionContainer() throws -> ModelContainer {
    if SippedCloudPlatformPolicy.usesPrivateCloudDatabase {
      return try makeV5ProductionCloudContainer()
    }
    return try makeV5LocalApplicationContainer()
  }

  nonisolated static func v5LocalConfiguration(
    role: SippedV4LocalStoreRole,
    isStoredInMemoryOnly: Bool
  ) -> ModelConfiguration {
    ModelConfiguration(
      role.rawValue,
      schema: v5Schema,
      isStoredInMemoryOnly: isStoredInMemoryOnly,
      allowsSave: true,
      groupContainer: .none,
      cloudKitDatabase: .none
    )
  }

  nonisolated static func v5LocalConfiguration(
    role: SippedV4LocalStoreRole,
    at url: URL
  ) -> ModelConfiguration {
    ModelConfiguration(
      role.rawValue,
      schema: v5Schema,
      url: url,
      allowsSave: true,
      cloudKitDatabase: .none
    )
  }

  nonisolated static var v5LocalApplicationStoreURL: URL {
    v5LocalConfiguration(
      role: .localApplication,
      isStoredInMemoryOnly: false
    ).url
  }

  nonisolated static func makeV5LocalApplicationContainer() throws -> ModelContainer {
    try makeV5LocalContainer(role: .localApplication, isStoredInMemoryOnly: false)
  }

  nonisolated static func makeV5LocalApplicationContainer(
    at url: URL
  ) throws -> ModelContainer {
    try makeV5LocalContainer(role: .localApplication, at: url)
  }

  nonisolated static func makeV5TestContainer() throws -> ModelContainer {
    try makeV5LocalContainer(role: .tests, isStoredInMemoryOnly: true)
  }

  nonisolated static func makeV5PreviewContainer() throws -> ModelContainer {
    try makeV5LocalContainer(role: .previews, isStoredInMemoryOnly: true)
  }

  nonisolated static func makeV5FixtureContainer(at url: URL) throws -> ModelContainer {
    try makeV5LocalContainer(role: .fixtures, at: url)
  }

  nonisolated static func makeV5MigrationStagingContainer(at url: URL) throws -> ModelContainer {
    try makeV5LocalContainer(role: .migrationStaging, at: url)
  }

  nonisolated static func makeV5RecoveryContainer(at url: URL) throws -> ModelContainer {
    try makeV5LocalContainer(role: .recoveryRollback, at: url)
  }

  private nonisolated static func makeV5LocalContainer(
    role: SippedV4LocalStoreRole,
    isStoredInMemoryOnly: Bool
  ) throws -> ModelContainer {
    try ModelContainer(
      for: v5Schema,
      migrationPlan: SippedV5MigrationPlan.self,
      configurations: [
        v5LocalConfiguration(
          role: role,
          isStoredInMemoryOnly: isStoredInMemoryOnly
        )
      ]
    )
  }

  private nonisolated static func makeV5LocalContainer(
    role: SippedV4LocalStoreRole,
    at url: URL
  ) throws -> ModelContainer {
    try ModelContainer(
      for: v5Schema,
      migrationPlan: SippedV5MigrationPlan.self,
      configurations: [v5LocalConfiguration(role: role, at: url)]
    )
  }
}
