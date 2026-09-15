import XCTest

@testable import Sipped

@MainActor
final class BrandDataFootprintTests: XCTestCase {
  func testIndexCountsEveryBrandOwnedEntityAndExcludesGlobalSpecialTags() throws {
    let monsterCan = Can(name: "Monster", brandIDRaw: BrandID.monsterEnergy.rawValue)
    let redBullCan = Can(name: "Red Bull", brandIDRaw: BrandID.redBull.rawValue)
    let monsterEdition = Tag(
      name: "Ultra",
      kind: .edition,
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    let globalSpecial = Tag(name: "Imported", kind: .special, brandIDRaw: nil)
    let monsterPack = ExpeditionPack(
      packID: "monster-energy:test-pack",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      packType: .custom,
      title: "Test Pack",
      countryOrRegion: nil,
      lastUpdated: .now,
      sourceNotes: "Fixture"
    )
    let monsterItem = ExpeditionItem(
      itemID: "fixture",
      globalDrinkKey: "monster-energy:fixture",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      canonicalName: "Fixture",
      brand: "Monster Energy",
      aliases: [],
      availability: "Current",
      rarity: "Common",
      priority: 0,
      bestStores: [],
      itemNotes: "",
      originalOrder: 0
    )
    let monsterAssociation = GlobalDrinkAssociation(
      globalDrinkKey: "monster-energy:fixture",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      targetDrinkBackupID: monsterCan.backupID,
      lastKnownDrinkName: monsterCan.name,
      source: .manual
    )

    let index = BrandDataFootprint.makeIndex(
      cans: [monsterCan, redBullCan],
      tags: [monsterEdition, globalSpecial],
      expeditionPacks: [monsterPack],
      expeditionItems: [monsterItem],
      associations: [monsterAssociation]
    )
    let monster = try XCTUnwrap(index[.monsterEnergy])
    let redBull = try XCTUnwrap(index[.redBull])

    XCTAssertEqual(monster.canRecords, 1)
    XCTAssertEqual(monster.scopedTags, 1)
    XCTAssertEqual(monster.expeditionPacks, 1)
    XCTAssertEqual(monster.expeditionItems, 1)
    XCTAssertEqual(monster.drinkAssociations, 1)
    XCTAssertTrue(monster.hasPreservedData)
    XCTAssertEqual(
      monster.retainedDataDescription,
      "1 drink record, 1 brand tag, 1 expedition pack, 1 expedition item, 1 drink link"
    )
    XCTAssertEqual(redBull.canRecords, 1)
    XCTAssertEqual(redBull.scopedTags, 0)
    XCTAssertNil(index[BrandID(rawValue: "")])
  }

  func testPackagingOnlyBrandIsPreservedWhileDeletionTombstonesAreExcluded() {
    let family = DrinkFamily(
      familyIDRaw: DrinkFamilyID.user(UUID()).rawValue, brandIDRaw: BrandID.redBull.rawValue,
      displayName: "Saved family", isArchived: true
    )
    let variant = PackagingVariant(
      familyIDRaw: family.familyIDRaw, brandIDRaw: family.brandIDRaw, displayLabel: "Archived", isArchived: true
    )
    // An unused definition still belongs to the collector, even with no Can or active assignment.
    func footprint() -> BrandDataFootprint? {
      BrandDataFootprint.makeIndex(
        cans: [], tags: [], expeditionPacks: [], expeditionItems: [], associations: [],
        drinkFamilies: [family], packagingVariants: [variant]
      )[.redBull]
    }
    XCTAssertEqual(footprint()?.drinkFamilies, 1)
    XCTAssertEqual(footprint()?.packagingVariants, 1)
    XCTAssertEqual(footprint()?.hasPreservedData, true)
    family.isTombstoned = true
    variant.isTombstoned = true
    XCTAssertNil(footprint())
  }

  func testEmptyFootprintHasNeutralDescription() {
    let footprint = BrandDataFootprint(brandID: .redBull)

    XCTAssertFalse(footprint.hasPreservedData)
    XCTAssertEqual(footprint.retainedDataDescription, "No saved user data")
  }
}
