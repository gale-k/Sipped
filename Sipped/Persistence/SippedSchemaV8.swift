import Foundation
import SwiftData

// V8 adds independently syncable photo attachments while preserving every V7 model unchanged.
nonisolated enum SippedSchemaV8: VersionedSchema {
  static let versionIdentifier = Schema.Version(8, 0, 0)

  static var models: [any PersistentModel.Type] {
    SippedSchemaV7.models + [PhotoAttachment.self]
  }
}

// Adding a defaulted CloudKit-compatible model is a lightweight, in-place migration.
nonisolated enum SippedV8MigrationPlan: SchemaMigrationPlan {
  static var schemas: [any VersionedSchema.Type] {
    [
      SippedSchemaV4.self, SippedSchemaV5.self, SippedSchemaV6.self,
      SippedSchemaV7.self, SippedSchemaV8.self,
    ]
  }

  static var stages: [MigrationStage] {
    SippedV7MigrationPlan.stages + [
      MigrationStage.lightweight(fromVersion: SippedSchemaV7.self, toVersion: SippedSchemaV8.self)
    ]
  }
}

extension SippedStoreConfiguration {
  nonisolated static var v8Schema: Schema { Schema(versionedSchema: SippedSchemaV8.self) }

  nonisolated static func v8ProductionCloudConfiguration() -> ModelConfiguration {
    ModelConfiguration(
      SippedCloudContainer.productionStoreName,
      schema: v8Schema,
      isStoredInMemoryOnly: false,
      allowsSave: true,
      groupContainer: .none,
      cloudKitDatabase: .private(SippedCloudContainer.identifier)
    )
  }

  nonisolated static var v8ProductionCloudStoreURL: URL { v8ProductionCloudConfiguration().url }

  @MainActor
  static func makeV8ProductionCloudContainer() throws -> ModelContainer {
    guard SippedCloudPlatformPolicy.usesPrivateCloudDatabase else {
      throw SippedCloudStoreError.privateCloudUnavailableOnPlatform
    }
    return try ModelContainer(
      for: v8Schema,
      migrationPlan: SippedV8MigrationPlan.self,
      configurations: [v8ProductionCloudConfiguration()]
    )
  }

  nonisolated static func v8LocalConfiguration(
    role: SippedV4LocalStoreRole,
    isStoredInMemoryOnly: Bool
  ) -> ModelConfiguration {
    ModelConfiguration(
      role.rawValue,
      schema: v8Schema,
      isStoredInMemoryOnly: isStoredInMemoryOnly,
      allowsSave: true,
      groupContainer: .none,
      cloudKitDatabase: .none
    )
  }

  nonisolated static func v8LocalConfiguration(
    role: SippedV4LocalStoreRole,
    at url: URL
  ) -> ModelConfiguration {
    ModelConfiguration(
      role.rawValue,
      schema: v8Schema,
      url: url,
      allowsSave: true,
      cloudKitDatabase: .none
    )
  }

  nonisolated static var v8LocalApplicationStoreURL: URL {
    v8LocalConfiguration(role: .localApplication, isStoredInMemoryOnly: false).url
  }

  @MainActor
  static func makeV8ProductionContainer() throws -> ModelContainer {
    if SippedCloudPlatformPolicy.usesPrivateCloudDatabase {
      return try makeV8ProductionCloudContainer()
    }
    return try makeV8LocalApplicationContainer()
  }

  nonisolated static func makeV8LocalApplicationContainer() throws -> ModelContainer {
    try makeV8LocalContainer(role: .localApplication, isStoredInMemoryOnly: false)
  }

  nonisolated static func makeV8LocalApplicationContainer(at url: URL) throws -> ModelContainer {
    try makeV8LocalContainer(role: .localApplication, at: url)
  }

  nonisolated static func makeV8TestContainer() throws -> ModelContainer {
    try makeV8LocalContainer(role: .tests, isStoredInMemoryOnly: true)
  }

  nonisolated static func makeV8PreviewContainer() throws -> ModelContainer {
    try makeV8LocalContainer(role: .previews, isStoredInMemoryOnly: true)
  }

  nonisolated static func makeV8RecoveryContainer(at url: URL) throws -> ModelContainer {
    try makeV8LocalContainer(role: .recoveryRollback, at: url)
  }

  private nonisolated static func makeV8LocalContainer(
    role: SippedV4LocalStoreRole,
    isStoredInMemoryOnly: Bool
  ) throws -> ModelContainer {
    try ModelContainer(
      for: v8Schema,
      migrationPlan: SippedV8MigrationPlan.self,
      configurations: [v8LocalConfiguration(role: role, isStoredInMemoryOnly: isStoredInMemoryOnly)]
    )
  }

  private nonisolated static func makeV8LocalContainer(
    role: SippedV4LocalStoreRole,
    at url: URL
  ) throws -> ModelContainer {
    try ModelContainer(
      for: v8Schema,
      migrationPlan: SippedV8MigrationPlan.self,
      configurations: [v8LocalConfiguration(role: role, at: url)]
    )
  }
}
