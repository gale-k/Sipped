import Foundation
import SwiftData

// V6 keeps every established physical and packaging identity while making DrinkFamily the
// authority for shared taste-level data. PackagingVariant and its scalar link do not change shape.
nonisolated enum SippedSchemaV6: VersionedSchema {
  static let versionIdentifier = Schema.Version(6, 0, 0)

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
      SippedSchemaV5.PackagingVariant.self,
      SippedSchemaV5.PackagingVariantLink.self,
    ]
  }
}

// All new family properties are optional or have defaults, so both the established V4 migration
// and a device which already opened V5 can advance without rewriting Can or packaging identities.
nonisolated enum SippedV6MigrationPlan: SchemaMigrationPlan {
  static var schemas: [any VersionedSchema.Type] {
    [SippedSchemaV4.self, SippedSchemaV5.self, SippedSchemaV6.self]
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
    ]
  }
}

extension SippedStoreConfiguration {
  nonisolated static var v6Schema: Schema {
    Schema(versionedSchema: SippedSchemaV6.self)
  }

  nonisolated static func v6ProductionCloudConfiguration() -> ModelConfiguration {
    ModelConfiguration(
      SippedCloudContainer.productionStoreName,
      schema: v6Schema,
      isStoredInMemoryOnly: false,
      allowsSave: true,
      groupContainer: .none,
      cloudKitDatabase: .private(SippedCloudContainer.identifier)
    )
  }

  nonisolated static var v6ProductionCloudStoreURL: URL {
    v6ProductionCloudConfiguration().url
  }

  @MainActor
  static func makeV6ProductionCloudContainer() throws -> ModelContainer {
    guard SippedCloudPlatformPolicy.usesPrivateCloudDatabase else {
      throw SippedCloudStoreError.privateCloudUnavailableOnPlatform
    }
    return try ModelContainer(
      for: v6Schema,
      migrationPlan: SippedV6MigrationPlan.self,
      configurations: [v6ProductionCloudConfiguration()]
    )
  }

  @MainActor
  static func makeV6ProductionContainer() throws -> ModelContainer {
    if SippedCloudPlatformPolicy.usesPrivateCloudDatabase {
      return try makeV6ProductionCloudContainer()
    }
    return try makeV6LocalApplicationContainer()
  }

  nonisolated static func v6LocalConfiguration(
    role: SippedV4LocalStoreRole,
    isStoredInMemoryOnly: Bool
  ) -> ModelConfiguration {
    ModelConfiguration(
      role.rawValue,
      schema: v6Schema,
      isStoredInMemoryOnly: isStoredInMemoryOnly,
      allowsSave: true,
      groupContainer: .none,
      cloudKitDatabase: .none
    )
  }

  nonisolated static func v6LocalConfiguration(
    role: SippedV4LocalStoreRole,
    at url: URL
  ) -> ModelConfiguration {
    ModelConfiguration(
      role.rawValue,
      schema: v6Schema,
      url: url,
      allowsSave: true,
      cloudKitDatabase: .none
    )
  }

  nonisolated static var v6LocalApplicationStoreURL: URL {
    v6LocalConfiguration(role: .localApplication, isStoredInMemoryOnly: false).url
  }

  nonisolated static func makeV6LocalApplicationContainer() throws -> ModelContainer {
    try makeV6LocalContainer(role: .localApplication, isStoredInMemoryOnly: false)
  }

  nonisolated static func makeV6LocalApplicationContainer(at url: URL) throws -> ModelContainer {
    try makeV6LocalContainer(role: .localApplication, at: url)
  }

  nonisolated static func makeV6TestContainer() throws -> ModelContainer {
    try makeV6LocalContainer(role: .tests, isStoredInMemoryOnly: true)
  }

  nonisolated static func makeV6PreviewContainer() throws -> ModelContainer {
    try makeV6LocalContainer(role: .previews, isStoredInMemoryOnly: true)
  }

  nonisolated static func makeV6FixtureContainer(at url: URL) throws -> ModelContainer {
    try makeV6LocalContainer(role: .fixtures, at: url)
  }

  nonisolated static func makeV6MigrationStagingContainer(at url: URL) throws -> ModelContainer {
    try makeV6LocalContainer(role: .migrationStaging, at: url)
  }

  nonisolated static func makeV6RecoveryContainer(at url: URL) throws -> ModelContainer {
    try makeV6LocalContainer(role: .recoveryRollback, at: url)
  }

  private nonisolated static func makeV6LocalContainer(
    role: SippedV4LocalStoreRole,
    isStoredInMemoryOnly: Bool
  ) throws -> ModelContainer {
    try ModelContainer(
      for: v6Schema,
      migrationPlan: SippedV6MigrationPlan.self,
      configurations: [
        v6LocalConfiguration(role: role, isStoredInMemoryOnly: isStoredInMemoryOnly)
      ]
    )
  }

  private nonisolated static func makeV6LocalContainer(
    role: SippedV4LocalStoreRole,
    at url: URL
  ) throws -> ModelContainer {
    try ModelContainer(
      for: v6Schema,
      migrationPlan: SippedV6MigrationPlan.self,
      configurations: [v6LocalConfiguration(role: role, at: url)]
    )
  }
}
