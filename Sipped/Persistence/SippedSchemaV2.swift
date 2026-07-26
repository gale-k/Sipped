import Foundation
import SwiftData

// V2 is the first persisted multi-brand schema. Its five entity names intentionally match V1;
// only additive brand/catalogue metadata distinguishes the destination schema.
nonisolated enum SippedSchemaV2: VersionedSchema {
  static let versionIdentifier = Schema.Version(2, 0, 0)

  static var models: [any PersistentModel.Type] {
    [Can.self, Tag.self, ExpeditionPack.self, ExpeditionItem.self, GlobalDrinkAssociation.self]
  }
}

// The supported production plan has one evidence-based, idempotent transition. Future schemas
// append new versions and stages; V1 itself remains untouched.
nonisolated enum SippedV1ToV2MigrationPlan: SchemaMigrationPlan {
  static var schemas: [any VersionedSchema.Type] {
    [SippedSchemaV1.self, SippedSchemaV2.self]
  }

  static var stages: [MigrationStage] {
    [v1ToV2]
  }

  private static let v1ToV2 = MigrationStage.custom(
    fromVersion: SippedSchemaV1.self,
    toVersion: SippedSchemaV2.self,
    willMigrate: nil,
    didMigrate: { context in
      try SippedV1ToV2Migration.assignProvenBrandMetadata(in: context)
    }
  )
}

// This callback only assigns identity that the frozen source store can prove. In particular,
// expedition display-brand strings and last-known names never become identity evidence.
nonisolated enum SippedV1ToV2Migration {
  static func assignProvenBrandMetadata(in context: ModelContext) throws {
    let monsterRaw = BrandID.monsterEnergy.rawValue

    for can in try context.fetch(FetchDescriptor<SippedSchemaV2.Can>()) {
      // The legacy Sipped store is definitionally the original Monster collection; the new
      // catalogue fields stay empty because no historical Monster catalogue identity exists.
      can.brandIDRaw = monsterRaw
      can.catalogueDrinkIDRaw = nil
      can.aliases = nil
      can.manuallyStoredBarcodes = nil
    }

    for tag in try context.fetch(FetchDescriptor<SippedSchemaV2.Tag>()) {
      // Special tags describe user context across brands; flavour and edition taxonomies belong
      // to the original Monster collection.
      tag.brandIDRaw = tag.kind == .special ? nil : monsterRaw
    }

    let items = try context.fetch(FetchDescriptor<SippedSchemaV2.ExpeditionItem>())
    for item in items {
      item.brandIDRaw = LegacyBrandCompatibility.provenBrandID(
        fromGlobalDrinkKey: item.globalDrinkKey
      )?.rawValue
    }

    for pack in try context.fetch(FetchDescriptor<SippedSchemaV2.ExpeditionPack>()) {
      // Empty or mixed/unproven packs remain unresolved. A pack is assigned only when every
      // attached item independently proves one identical brand.
      let provenBrands = Set(pack.items.compactMap(\.brandIDRaw))
      pack.brandIDRaw = !pack.items.isEmpty
        && pack.items.allSatisfy { $0.brandIDRaw != nil }
        && provenBrands.count == 1
        ? provenBrands.first
        : nil
    }

    for association in try context.fetch(
      FetchDescriptor<SippedSchemaV2.GlobalDrinkAssociation>()
    ) {
      association.brandIDRaw = LegacyBrandCompatibility.provenBrandID(
        fromGlobalDrinkKey: association.globalDrinkKey
      )?.rawValue
    }

    // Saving inside didMigrate makes the metadata assignment part of SwiftData's migration
    // transaction. A crash cannot publish a partially assigned V2 store as complete.
    try context.save()
  }
}

extension SippedStoreConfiguration {
  nonisolated static var v2Schema: Schema {
    Schema(versionedSchema: SippedSchemaV2.self)
  }

  nonisolated static func makeV2Container(
    isStoredInMemoryOnly: Bool = false
  ) throws -> ModelContainer {
    let schema = v2Schema
    // Frozen V2 migration sources and fixtures are permanently local, even after the app gains
    // iCloud entitlements in issue #149.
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
      migrationPlan: SippedV1ToV2MigrationPlan.self,
      configurations: [configuration]
    )
  }

  nonisolated static func makeV2Container(at url: URL) throws -> ModelContainer {
    let schema = v2Schema
    // Explicit fixture URLs must not inherit CloudKit from a future production entitlement.
    let configuration = ModelConfiguration(
      nil,
      schema: schema,
      url: url,
      allowsSave: true,
      cloudKitDatabase: .none
    )
    return try ModelContainer(
      for: schema,
      migrationPlan: SippedV1ToV2MigrationPlan.self,
      configurations: [configuration]
    )
  }
}
