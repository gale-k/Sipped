import Foundation
import SwiftData
#if os(iOS)
import UIKit
#endif

// V4 remains separate from SippedMigrationPlan. Existing users reach it only through the verified
// cross-store adoption copy; adding V4 to the live plan would rewrite V3 in place and remove the
// guaranteed rollback boundary.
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

// A V4-only plan can create and reopen fresh stores without ever treating a V3 store as a migration
// source. The production cloud factory and every local-only role share this isolated plan.
nonisolated enum SippedV4OnlyMigrationPlan: SchemaMigrationPlan {
  static var schemas: [any VersionedSchema.Type] {
    [SippedSchemaV4.self]
  }

  static var stages: [MigrationStage] {
    []
  }
}

// Every local role is named explicitly so an entitlement change can never make a test, preview,
// fixture or recovery store discover CloudKit through ModelConfiguration's automatic behaviour.
nonisolated enum SippedV4LocalStoreRole: String, CaseIterable, Sendable {
  case localApplication = "SippedLocalV4"
  case tests = "SippedTestsV4"
  case previews = "SippedPreviewsV4"
  case fixtures = "SippedFixturesV4"
  case migrationStaging = "SippedMigrationStagingV4"
  case recoveryRollback = "SippedRecoveryRollbackV4"
}

// The identifier is an app-level contract shared by the entitlements and the explicit SwiftData
// configuration. Changing it after schema deployment would select a different private database.
nonisolated enum SippedCloudContainer {
  static let identifier = "iCloud.Kai.Sipped"
  static let productionStoreName = "SippedCloudV4"
}

// Device classes are explicit so an iPad build cannot join CloudKit merely because it shares the
// iOS executable and entitlements with iPhone.
nonisolated enum SippedCloudDeviceClass: Sendable {
  case phone
  case tablet
  case desktop
  case spatial
}

// iPhone and native macOS participate in the first sync release. iPad and visionOS remain local
// until each has a complete multi-device verification matrix.
nonisolated enum SippedCloudPlatformPolicy {
  nonisolated static func usesPrivateCloudDatabase(
    for deviceClass: SippedCloudDeviceClass
  ) -> Bool {
    deviceClass == .phone || deviceClass == .desktop
  }

  @MainActor
  static var currentDeviceClass: SippedCloudDeviceClass {
    #if os(iOS)
    UIDevice.current.userInterfaceIdiom == .phone ? .phone : .tablet
    #elseif os(macOS)
    .desktop
    #else
    .spatial
    #endif
  }

  @MainActor
  static var usesPrivateCloudDatabase: Bool {
    usesPrivateCloudDatabase(for: currentDeviceClass)
  }
}

extension SippedStoreConfiguration {
  nonisolated static var v4Schema: Schema {
    Schema(versionedSchema: SippedSchemaV4.self)
  }

  // The production name guarantees a fresh V4 store URL. In particular, this factory can never
  // reopen the existing default V3 store with CloudKit enabled.
  nonisolated static func v4ProductionCloudConfiguration() -> ModelConfiguration {
    let schema = v4Schema
    return ModelConfiguration(
      SippedCloudContainer.productionStoreName,
      schema: schema,
      isStoredInMemoryOnly: false,
      allowsSave: true,
      groupContainer: .none,
      cloudKitDatabase: .private(SippedCloudContainer.identifier)
    )
  }

  nonisolated static var v4ProductionCloudStoreURL: URL {
    v4ProductionCloudConfiguration().url
  }

  @MainActor
  static func makeV4ProductionCloudContainer() throws -> ModelContainer {
    guard SippedCloudPlatformPolicy.usesPrivateCloudDatabase else {
      throw SippedCloudStoreError.privateCloudUnavailableOnPlatform
    }
    return try ModelContainer(
      for: v4Schema,
      migrationPlan: SippedV4OnlyMigrationPlan.self,
      configurations: [v4ProductionCloudConfiguration()]
    )
  }

  // The adoption ledger selects this platform-aware entry point only after its safety checks.
  // iPad and visionOS receive a separate local V4 store and cannot discover CloudKit through
  // ModelConfiguration because that configuration explicitly passes `.none`.
  @MainActor
  static func makeV4ProductionContainer() throws -> ModelContainer {
    if SippedCloudPlatformPolicy.usesPrivateCloudDatabase {
      return try makeV4ProductionCloudContainer()
    }
    return try makeV4LocalApplicationContainer()
  }

  nonisolated static func v4LocalConfiguration(
    role: SippedV4LocalStoreRole,
    isStoredInMemoryOnly: Bool
  ) -> ModelConfiguration {
    let schema = v4Schema
    return ModelConfiguration(
      role.rawValue,
      schema: schema,
      isStoredInMemoryOnly: isStoredInMemoryOnly,
      allowsSave: true,
      groupContainer: .none,
      cloudKitDatabase: .none
    )
  }

  nonisolated static func v4LocalConfiguration(
    role: SippedV4LocalStoreRole,
    at url: URL
  ) -> ModelConfiguration {
    ModelConfiguration(
      role.rawValue,
      schema: v4Schema,
      url: url,
      allowsSave: true,
      cloudKitDatabase: .none
    )
  }

  nonisolated static func makeV4LocalApplicationContainer() throws -> ModelContainer {
    try makeV4LocalContainer(role: .localApplication, isStoredInMemoryOnly: false)
  }

  nonisolated static var v4LocalApplicationStoreURL: URL {
    v4LocalConfiguration(
      role: .localApplication,
      isStoredInMemoryOnly: false
    ).url
  }

  nonisolated static func makeV4LocalApplicationContainer(
    at url: URL
  ) throws -> ModelContainer {
    try makeV4LocalContainer(role: .localApplication, at: url)
  }

  nonisolated static func makeV4TestContainer() throws -> ModelContainer {
    try makeV4LocalContainer(role: .tests, isStoredInMemoryOnly: true)
  }

  nonisolated static func makeV4PreviewContainer() throws -> ModelContainer {
    try makeV4LocalContainer(role: .previews, isStoredInMemoryOnly: true)
  }

  nonisolated static func makeV4FixtureContainer(at url: URL) throws -> ModelContainer {
    try makeV4LocalContainer(role: .fixtures, at: url)
  }

  nonisolated static func makeV4MigrationStagingContainer(at url: URL) throws -> ModelContainer {
    try makeV4LocalContainer(role: .migrationStaging, at: url)
  }

  nonisolated static func makeV4RecoveryContainer(at url: URL) throws -> ModelContainer {
    try makeV4LocalContainer(role: .recoveryRollback, at: url)
  }

  private nonisolated static func makeV4LocalContainer(
    role: SippedV4LocalStoreRole,
    isStoredInMemoryOnly: Bool
  ) throws -> ModelContainer {
    try ModelContainer(
      for: v4Schema,
      migrationPlan: SippedV4OnlyMigrationPlan.self,
      configurations: [
        v4LocalConfiguration(
          role: role,
          isStoredInMemoryOnly: isStoredInMemoryOnly
        )
      ]
    )
  }

  private nonisolated static func makeV4LocalContainer(
    role: SippedV4LocalStoreRole,
    at url: URL
  ) throws -> ModelContainer {
    return try ModelContainer(
      for: v4Schema,
      migrationPlan: SippedV4OnlyMigrationPlan.self,
      configurations: [v4LocalConfiguration(role: role, at: url)]
    )
  }
}

nonisolated enum SippedCloudStoreError: LocalizedError, Equatable {
  case privateCloudUnavailableOnPlatform

  var errorDescription: String? {
    switch self {
    case .privateCloudUnavailableOnPlatform:
      "Private CloudKit storage is deliberately unavailable on this device in the first sync release."
    }
  }
}
