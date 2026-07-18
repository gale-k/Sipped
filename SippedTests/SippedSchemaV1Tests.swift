import SwiftData
import XCTest

@testable import Sipped

@MainActor
final class SippedSchemaV1Tests: XCTestCase {
  func testV1VersionAndEntityNamesRemainFrozen() throws {
    let schema = SippedStoreConfiguration.v1Schema

    XCTAssertEqual(schema.version, Schema.Version(1, 0, 0))
    XCTAssertEqual(
      Set(schema.entities.map(\.name)),
      Set(["Can", "Tag", "ExpeditionPack", "ExpeditionItem", "GlobalDrinkAssociation"])
    )
  }

  func testV1SchemaExactlyMatchesFrozenPreVersioningDeclarations() {
    let legacySchema = Schema([
      LegacyV1FixtureModels.Can.self,
      LegacyV1FixtureModels.Tag.self,
      LegacyV1FixtureModels.ExpeditionPack.self,
      LegacyV1FixtureModels.ExpeditionItem.self,
      LegacyV1FixtureModels.GlobalDrinkAssociation.self,
    ])

    // The @Model macro evaluates UUID() defaults while constructing each schema. Replacing
    // only those random tokens leaves a complete comparison of types, optionality, remaining
    // defaults, storage options, uniqueness, cardinality, inverses and delete rules.
    XCTAssertEqual(
      canonicalSchemaDescription(SippedStoreConfiguration.v1Schema),
      canonicalSchemaDescription(legacySchema)
    )
  }

  func testV1PropertiesAndRelationshipsRemainFrozen() throws {
    let schema = SippedStoreConfiguration.v1Schema

    try assertEntity(
      named: "Can",
      in: schema,
      attributes: [
        "backupID", "buyAgain", "canDesignRating", "chaosRating", "contextTags",
        "customCaffeineMilligrams", "customPrice", "customSizeMilliliters",
        "customSugarGrams", "customTaurineMilligrams", "dateAdded", "dateBought",
        "dateDrank", "emotionalAttachmentRating", "isFavourite", "moodTag",
        "moodTags", "name", "notes", "occasionTag", "occasionTags", "photoData",
        "photoRevision", "rating", "shelfNames", "size", "status", "story",
        "tasteRating", "temperature",
      ],
      relationships: ["editionTags", "flavourTags", "specialTags"]
    )
    try assertEntity(
      named: "Tag",
      in: schema,
      attributes: [
        "caffeineMilligrams", "completionTotal", "kind", "name", "sugarGrams",
        "taurineMilligrams",
      ],
      relationships: ["editionCans", "flavourCans", "specialCans"]
    )
    try assertEntity(
      named: "ExpeditionPack",
      in: schema,
      attributes: [
        "countryOrRegion", "customIcon", "importedAt", "instanceID", "isActive",
        "lastUpdated", "packID", "packType", "sourceNotes", "title",
      ],
      relationships: ["items"]
    )
    try assertEntity(
      named: "ExpeditionItem",
      in: schema,
      attributes: [
        "aliases", "availability", "bestStores", "brand", "canonicalName",
        "globalDrinkKey", "itemID", "itemNotes", "originalOrder", "priority",
        "rarity", "storageID",
      ],
      relationships: ["pack"]
    )
    try assertEntity(
      named: "GlobalDrinkAssociation",
      in: schema,
      attributes: [
        "globalDrinkKey", "lastKnownDrinkName", "requiresResolution", "source",
        "targetDrinkBackupID", "updatedAt",
      ],
      relationships: []
    )

    let can = try XCTUnwrap(schema.entitiesByName["Can"])
    // V1 photos were stored externally. Losing this option could inflate or corrupt a legacy store.
    XCTAssertTrue(
      try XCTUnwrap(can.attributesByName["photoData"]).debugDescription.contains("external"))

    let pack = try XCTUnwrap(schema.entitiesByName["ExpeditionPack"])
    let item = try XCTUnwrap(schema.entitiesByName["ExpeditionItem"])
    let association = try XCTUnwrap(schema.entitiesByName["GlobalDrinkAssociation"])
    XCTAssertTrue(try XCTUnwrap(pack.attributesByName["instanceID"]).isUnique)
    XCTAssertTrue(try XCTUnwrap(item.attributesByName["storageID"]).isUnique)
    XCTAssertTrue(try XCTUnwrap(association.attributesByName["globalDrinkKey"]).isUnique)

    XCTAssertEqual(try XCTUnwrap(pack.relationshipsByName["items"]).deleteRule, .cascade)
    XCTAssertEqual(pack.relationshipsByName["items"]?.inverseName, "pack")
    XCTAssertEqual(item.relationshipsByName["pack"]?.inverseName, "items")
  }

  func testVersionedV1ContainerOpensAnExistingUnversionedStoreWithoutChangingRecords() throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-v1-schema-\(UUID().uuidString)", isDirectory: true)
    let storeURL = directory.appendingPathComponent("fixture.store")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let backupID = UUID()
    let added = Date(timeIntervalSince1970: 1_700_000_000)
    try createUnversionedV1Fixture(at: storeURL, backupID: backupID, dateAdded: added)

    let container = try SippedStoreConfiguration.makeV1Container(at: storeURL)
    let cans = try container.mainContext.fetch(FetchDescriptor<SippedSchemaV1.Can>())
    let stored = try XCTUnwrap(cans.first)

    // Opening through VersionedSchema must not perform a migration or rewrite user values.
    XCTAssertEqual(cans.count, 1)
    XCTAssertEqual(stored.backupID, backupID)
    XCTAssertEqual(stored.name, "Existing V1 drink")
    XCTAssertEqual(stored.notes, "Preserve every field")
    XCTAssertEqual(stored.rating, 4.5)
    XCTAssertEqual(stored.dateAdded, added)
    XCTAssertEqual(stored.flavourTags.map(\.name), ["Citrus"])
    XCTAssertEqual(stored.photoData, Data([0x56, 0x31]))
    XCTAssertEqual(
      try container.mainContext.fetchCount(FetchDescriptor<SippedSchemaV1.ExpeditionPack>()),
      1
    )
    XCTAssertEqual(
      try container.mainContext.fetchCount(FetchDescriptor<SippedSchemaV1.ExpeditionItem>()),
      1
    )
    XCTAssertEqual(
      try container.mainContext.fetchCount(
        FetchDescriptor<SippedSchemaV1.GlobalDrinkAssociation>()
      ),
      1
    )
  }

  private func assertEntity(
    named name: String,
    in schema: Schema,
    attributes: Set<String>,
    relationships: Set<String>
  ) throws {
    let entity = try XCTUnwrap(schema.entitiesByName[name], "Missing V1 entity \(name)")
    XCTAssertEqual(
      Set(entity.attributesByName.keys), attributes, "V1 attributes changed for \(name)")
    XCTAssertEqual(
      Set(entity.relationshipsByName.keys), relationships, "V1 relationships changed for \(name)")
  }

  private func canonicalSchemaDescription(_ schema: Schema) -> String {
    schema.debugDescription.replacing(
      #/[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}/#,
      with: "<UUID>"
    )
  }

  private func createUnversionedV1Fixture(
    at storeURL: URL,
    backupID: UUID,
    dateAdded: Date
  ) throws {
    let schema = Schema([
      LegacyV1FixtureModels.Can.self,
      LegacyV1FixtureModels.Tag.self,
      LegacyV1FixtureModels.ExpeditionPack.self,
      LegacyV1FixtureModels.ExpeditionItem.self,
      LegacyV1FixtureModels.GlobalDrinkAssociation.self,
    ])
    let configuration = ModelConfiguration(
      nil,
      schema: schema,
      url: storeURL,
      allowsSave: true,
      cloudKitDatabase: .none
    )
    let container = try ModelContainer(for: schema, configurations: [configuration])
    let context = container.mainContext
    let flavour = LegacyV1FixtureModels.Tag(name: "Citrus", kind: .flavour)
    let can = LegacyV1FixtureModels.Can(
      name: "Existing V1 drink",
      backupID: backupID,
      status: .drank,
      notes: "Preserve every field",
      rating: 4.5,
      photoData: Data([0x56, 0x31]),
      dateAdded: dateAdded,
      flavourTags: [flavour]
    )
    let globalKey = "monster-energy:existing-v1-drink"
    let item = LegacyV1FixtureModels.ExpeditionItem(
      storageID: UUID(),
      globalDrinkKey: globalKey
    )
    let pack = LegacyV1FixtureModels.ExpeditionPack(
      instanceID: UUID(),
      packID: "legacy-pack",
      title: "Legacy pack",
      date: dateAdded,
      items: [item]
    )
    let association = LegacyV1FixtureModels.GlobalDrinkAssociation(
      globalDrinkKey: globalKey,
      backupID: backupID,
      date: dateAdded
    )
    context.insert(flavour)
    context.insert(can)
    context.insert(pack)
    context.insert(association)
    try context.save()
  }
}
