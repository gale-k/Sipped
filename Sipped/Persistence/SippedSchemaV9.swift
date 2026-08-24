import Foundation
import SwiftData

// V9 adds a tombstone-capable one-to-one voice-note attachment without changing frozen models.
nonisolated enum SippedSchemaV9: VersionedSchema {
  static let versionIdentifier = Schema.Version(9, 0, 0)
  static var models: [any PersistentModel.Type] {
    SippedSchemaV8.models + [VoiceNoteAttachment.self]
  }
}

nonisolated enum SippedV9MigrationPlan: SchemaMigrationPlan {
  static var schemas: [any VersionedSchema.Type] {
    [SippedSchemaV4.self, SippedSchemaV5.self, SippedSchemaV6.self,
     SippedSchemaV7.self, SippedSchemaV8.self, SippedSchemaV9.self]
  }
  static var stages: [MigrationStage] {
    SippedV8MigrationPlan.stages + [
      MigrationStage.lightweight(fromVersion: SippedSchemaV8.self, toVersion: SippedSchemaV9.self)
    ]
  }
}

extension SippedStoreConfiguration {
  nonisolated static var v9Schema: Schema { Schema(versionedSchema: SippedSchemaV9.self) }

  nonisolated static func v9ProductionCloudConfiguration() -> ModelConfiguration {
    ModelConfiguration(
      SippedCloudContainer.productionStoreName,
      schema: v9Schema,
      isStoredInMemoryOnly: false,
      allowsSave: true,
      groupContainer: .none,
      cloudKitDatabase: .private(SippedCloudContainer.identifier)
    )
  }
  nonisolated static var v9ProductionCloudStoreURL: URL { v9ProductionCloudConfiguration().url }

  @MainActor static func makeV9ProductionCloudContainer() throws -> ModelContainer {
    guard SippedCloudPlatformPolicy.usesPrivateCloudDatabase else {
      throw SippedCloudStoreError.privateCloudUnavailableOnPlatform
    }
    return try ModelContainer(for: v9Schema, migrationPlan: SippedV9MigrationPlan.self,
                              configurations: [v9ProductionCloudConfiguration()])
  }

  nonisolated static func v9LocalConfiguration(role: SippedV4LocalStoreRole,
                                                isStoredInMemoryOnly: Bool) -> ModelConfiguration {
    ModelConfiguration(role.rawValue, schema: v9Schema,
                       isStoredInMemoryOnly: isStoredInMemoryOnly, allowsSave: true,
                       groupContainer: .none, cloudKitDatabase: .none)
  }
  nonisolated static func v9LocalConfiguration(role: SippedV4LocalStoreRole,
                                                at url: URL) -> ModelConfiguration {
    ModelConfiguration(role.rawValue, schema: v9Schema, url: url, allowsSave: true,
                       cloudKitDatabase: .none)
  }
  nonisolated static var v9LocalApplicationStoreURL: URL {
    v9LocalConfiguration(role: .localApplication, isStoredInMemoryOnly: false).url
  }

  @MainActor static func makeV9ProductionContainer() throws -> ModelContainer {
    if SippedCloudPlatformPolicy.usesPrivateCloudDatabase {
      return try makeV9ProductionCloudContainer()
    }
    return try makeV9LocalApplicationContainer()
  }
  nonisolated static func makeV9LocalApplicationContainer() throws -> ModelContainer {
    try makeV9LocalContainer(role: .localApplication, isStoredInMemoryOnly: false)
  }
  nonisolated static func makeV9LocalApplicationContainer(at url: URL) throws -> ModelContainer {
    try makeV9LocalContainer(role: .localApplication, at: url)
  }
  nonisolated static func makeV9TestContainer() throws -> ModelContainer {
    try makeV9LocalContainer(role: .tests, isStoredInMemoryOnly: true)
  }
  nonisolated static func makeV9PreviewContainer() throws -> ModelContainer {
    try makeV9LocalContainer(role: .previews, isStoredInMemoryOnly: true)
  }
  nonisolated static func makeV9RecoveryContainer(at url: URL) throws -> ModelContainer {
    try makeV9LocalContainer(role: .recoveryRollback, at: url)
  }

  private nonisolated static func makeV9LocalContainer(role: SippedV4LocalStoreRole,
                                                        isStoredInMemoryOnly: Bool) throws -> ModelContainer {
    try ModelContainer(for: v9Schema, migrationPlan: SippedV9MigrationPlan.self,
                       configurations: [v9LocalConfiguration(role: role,
                                                              isStoredInMemoryOnly: isStoredInMemoryOnly)])
  }
  private nonisolated static func makeV9LocalContainer(role: SippedV4LocalStoreRole,
                                                        at url: URL) throws -> ModelContainer {
    try ModelContainer(for: v9Schema, migrationPlan: SippedV9MigrationPlan.self,
                       configurations: [v9LocalConfiguration(role: role, at: url)])
  }
}
