import Foundation
import SwiftData

// V7 keeps every established physical and packaging identity while adding the optional family
// story authority and separate durable packaging tombstones with non-reserved property names.
nonisolated enum SippedSchemaV7: VersionedSchema {
  static let versionIdentifier = Schema.Version(7, 0, 0)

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
      SippedSchemaV5.PackagingVariantLink.self,
    ]
  }
}

// The optional story and additive tombstone fields form a lightweight migration. The frozen legacy
// `isDeleted` attributes remain because CloudKit-backed stores cannot rename properties in place.
nonisolated enum SippedV7MigrationPlan: SchemaMigrationPlan {
  static var schemas: [any VersionedSchema.Type] {
    [SippedSchemaV4.self, SippedSchemaV5.self, SippedSchemaV6.self, SippedSchemaV7.self]
  }

  static var stages: [MigrationStage] {
    [
      MigrationStage.lightweight(
        fromVersion: SippedSchemaV4.self,
        toVersion: SippedSchemaV5.self
      ),
      MigrationStage.lightweight(
        fromVersion: SippedSchemaV5.self,
        toVersion: SippedSchemaV6.self
      ),
      MigrationStage.lightweight(
        fromVersion: SippedSchemaV6.self,
        toVersion: SippedSchemaV7.self
      ),
    ]
  }
}

extension SippedStoreConfiguration {
  nonisolated static var v7Schema: Schema {
    Schema(versionedSchema: SippedSchemaV7.self)
  }

  nonisolated static func v7ProductionCloudConfiguration() -> ModelConfiguration {
    ModelConfiguration(
      SippedCloudContainer.productionStoreName,
      schema: v7Schema,
      isStoredInMemoryOnly: false,
      allowsSave: true,
      groupContainer: .none,
      cloudKitDatabase: .private(SippedCloudContainer.identifier)
    )
  }

  nonisolated static var v7ProductionCloudStoreURL: URL {
    v7ProductionCloudConfiguration().url
  }

  @MainActor
  static func makeV7ProductionCloudContainer() throws -> ModelContainer {
    guard SippedCloudPlatformPolicy.usesPrivateCloudDatabase else {
      throw SippedCloudStoreError.privateCloudUnavailableOnPlatform
    }
    return try ModelContainer(
      for: v7Schema,
      migrationPlan: SippedV7MigrationPlan.self,
      configurations: [v7ProductionCloudConfiguration()]
    )
  }

  @MainActor
  static func makeV7ProductionContainer() throws -> ModelContainer {
    if SippedCloudPlatformPolicy.usesPrivateCloudDatabase {
      return try makeV7ProductionCloudContainer()
    }
    return try makeV7LocalApplicationContainer()
  }

  nonisolated static func v7LocalConfiguration(
    role: SippedV4LocalStoreRole,
    isStoredInMemoryOnly: Bool
  ) -> ModelConfiguration {
    ModelConfiguration(
      role.rawValue,
      schema: v7Schema,
      isStoredInMemoryOnly: isStoredInMemoryOnly,
      allowsSave: true,
      groupContainer: .none,
      cloudKitDatabase: .none
    )
  }

  nonisolated static func v7LocalConfiguration(
    role: SippedV4LocalStoreRole,
    at url: URL
  ) -> ModelConfiguration {
    ModelConfiguration(
      role.rawValue,
      schema: v7Schema,
      url: url,
      allowsSave: true,
      cloudKitDatabase: .none
    )
  }

  nonisolated static var v7LocalApplicationStoreURL: URL {
    v7LocalConfiguration(role: .localApplication, isStoredInMemoryOnly: false).url
  }

  nonisolated static func makeV7LocalApplicationContainer() throws -> ModelContainer {
    try makeV7LocalContainer(role: .localApplication, isStoredInMemoryOnly: false)
  }

  nonisolated static func makeV7LocalApplicationContainer(at url: URL) throws -> ModelContainer {
    try makeV7LocalContainer(role: .localApplication, at: url)
  }

  nonisolated static func makeV7TestContainer() throws -> ModelContainer {
    try makeV7LocalContainer(role: .tests, isStoredInMemoryOnly: true)
  }

  nonisolated static func makeV7PreviewContainer() throws -> ModelContainer {
    try makeV7LocalContainer(role: .previews, isStoredInMemoryOnly: true)
  }

  nonisolated static func makeV7FixtureContainer(at url: URL) throws -> ModelContainer {
    try makeV7LocalContainer(role: .fixtures, at: url)
  }

  nonisolated static func makeV7MigrationStagingContainer(at url: URL) throws -> ModelContainer {
    try makeV7LocalContainer(role: .migrationStaging, at: url)
  }

  nonisolated static func makeV7RecoveryContainer(at url: URL) throws -> ModelContainer {
    try makeV7LocalContainer(role: .recoveryRollback, at: url)
  }

  private nonisolated static func makeV7LocalContainer(
    role: SippedV4LocalStoreRole,
    isStoredInMemoryOnly: Bool
  ) throws -> ModelContainer {
    try ModelContainer(
      for: v7Schema,
      migrationPlan: SippedV7MigrationPlan.self,
      configurations: [
        v7LocalConfiguration(role: role, isStoredInMemoryOnly: isStoredInMemoryOnly)
      ]
    )
  }

  private nonisolated static func makeV7LocalContainer(
    role: SippedV4LocalStoreRole,
    at url: URL
  ) throws -> ModelContainer {
    try ModelContainer(
      for: v7Schema,
      migrationPlan: SippedV7MigrationPlan.self,
      configurations: [v7LocalConfiguration(role: role, at: url)]
    )
  }
}
