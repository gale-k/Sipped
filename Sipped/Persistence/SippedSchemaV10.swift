import Foundation
import SwiftData

// V10 adds private saved-view mutation records. V4–V9 entities and store URLs stay unchanged.
nonisolated enum SippedSchemaV10: VersionedSchema {
  static let versionIdentifier = Schema.Version(10, 0, 0)
  static var models: [any PersistentModel.Type] {
    SippedSchemaV9.models + [SmartShelfMutation.self]
  }
}

nonisolated enum SippedV10MigrationPlan: SchemaMigrationPlan {
  static var schemas: [any VersionedSchema.Type] {
    [SippedSchemaV4.self, SippedSchemaV5.self, SippedSchemaV6.self,
     SippedSchemaV7.self, SippedSchemaV8.self, SippedSchemaV9.self, SippedSchemaV10.self]
  }
  static var stages: [MigrationStage] {
    SippedV9MigrationPlan.stages + [
      MigrationStage.lightweight(fromVersion: SippedSchemaV9.self, toVersion: SippedSchemaV10.self)
    ]
  }
}

extension SippedStoreConfiguration {
  nonisolated static var v10Schema: Schema { Schema(versionedSchema: SippedSchemaV10.self) }

  nonisolated static func v10ProductionCloudConfiguration() -> ModelConfiguration {
    ModelConfiguration(
      SippedCloudContainer.productionStoreName,
      schema: v10Schema,
      isStoredInMemoryOnly: false,
      allowsSave: true,
      groupContainer: .none,
      cloudKitDatabase: .private(SippedCloudContainer.identifier)
    )
  }
  nonisolated static var v10ProductionCloudStoreURL: URL { v10ProductionCloudConfiguration().url }

  @MainActor static func makeV10ProductionCloudContainer() throws -> ModelContainer {
    guard SippedCloudPlatformPolicy.usesPrivateCloudDatabase else {
      throw SippedCloudStoreError.privateCloudUnavailableOnPlatform
    }
    return try ModelContainer(for: v10Schema, migrationPlan: SippedV10MigrationPlan.self,
                              configurations: [v10ProductionCloudConfiguration()])
  }

  nonisolated static func v10LocalConfiguration(role: SippedV4LocalStoreRole,
                                                isStoredInMemoryOnly: Bool) -> ModelConfiguration {
    ModelConfiguration(role.rawValue, schema: v10Schema,
                       isStoredInMemoryOnly: isStoredInMemoryOnly, allowsSave: true,
                       groupContainer: .none, cloudKitDatabase: .none)
  }
  nonisolated static func v10LocalConfiguration(role: SippedV4LocalStoreRole,
                                                at url: URL) -> ModelConfiguration {
    ModelConfiguration(role.rawValue, schema: v10Schema, url: url, allowsSave: true,
                       cloudKitDatabase: .none)
  }
  nonisolated static var v10LocalApplicationStoreURL: URL {
    v10LocalConfiguration(role: .localApplication, isStoredInMemoryOnly: false).url
  }

  @MainActor static func makeV10ProductionContainer() throws -> ModelContainer {
    if SippedCloudPlatformPolicy.usesPrivateCloudDatabase {
      return try makeV10ProductionCloudContainer()
    }
    return try makeV10LocalApplicationContainer()
  }
  nonisolated static func makeV10LocalApplicationContainer() throws -> ModelContainer {
    try makeV10LocalContainer(role: .localApplication, isStoredInMemoryOnly: false)
  }
  nonisolated static func makeV10LocalApplicationContainer(at url: URL) throws -> ModelContainer {
    try makeV10LocalContainer(role: .localApplication, at: url)
  }
  nonisolated static func makeV10TestContainer() throws -> ModelContainer {
    try makeV10LocalContainer(role: .tests, isStoredInMemoryOnly: true)
  }
  nonisolated static func makeV10PreviewContainer() throws -> ModelContainer {
    try makeV10LocalContainer(role: .previews, isStoredInMemoryOnly: true)
  }
  nonisolated static func makeV10RecoveryContainer(at url: URL) throws -> ModelContainer {
    try makeV10LocalContainer(role: .recoveryRollback, at: url)
  }

  private nonisolated static func makeV10LocalContainer(role: SippedV4LocalStoreRole,
                                                        isStoredInMemoryOnly: Bool) throws -> ModelContainer {
    try ModelContainer(for: v10Schema, migrationPlan: SippedV10MigrationPlan.self,
                       configurations: [v10LocalConfiguration(role: role,
                                                              isStoredInMemoryOnly: isStoredInMemoryOnly)])
  }
  private nonisolated static func makeV10LocalContainer(role: SippedV4LocalStoreRole,
                                                        at url: URL) throws -> ModelContainer {
    try ModelContainer(for: v10Schema, migrationPlan: SippedV10MigrationPlan.self,
                       configurations: [v10LocalConfiguration(role: role, at: url)])
  }
}
