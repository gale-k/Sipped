import XCTest

@testable import Sipped

final class FridgeHomeStyleTests: XCTestCase {
  func testStyleUsesStableRawValuesAndLegacyFallback() {
    XCTAssertEqual(FridgeHomeStyle.storageKey, "fridgeHomeStyle")
    XCTAssertEqual(FridgeHomeStyle.legacy.rawValue, "legacy")
    XCTAssertEqual(FridgeHomeStyle.display.rawValue, "display")
    XCTAssertEqual(FridgeHomeStyle.allBrands.rawValue, "all-brands")
    XCTAssertEqual(FridgeHomeStyle.resolve("display"), .display)
    XCTAssertEqual(FridgeHomeStyle.resolve("all-brands"), .allBrands)
    XCTAssertEqual(FridgeHomeStyle.resolve("future-fridge"), .legacy)
    XCTAssertEqual(FridgeHomeStyle.resolve(nil), .legacy)
    XCTAssertEqual(FridgeHomeStyle.allCases.map(\.title), ["Legacy", "By Brand", "All Brands"])
  }

  func testPresentationUsesExistingStorageContractAndSafeFallback() {
    // Moving the control into Settings must not migrate or replace any saved List/Fridge choice.
    XCTAssertEqual(FridgeHomePresentation.storageKey, "fridgeHomePresentation")
    XCTAssertEqual(FridgeHomePresentation.fridge.rawValue, "fridge")
    XCTAssertEqual(FridgeHomePresentation.list.rawValue, "list")
    XCTAssertEqual(FridgeHomePresentation.allCases.map(\.title), ["Fridge", "List"])
    XCTAssertEqual(FridgeHomePresentation.resolve("list"), .list)
    XCTAssertEqual(FridgeHomePresentation.resolve("future-presentation"), .fridge)
    XCTAssertEqual(FridgeHomePresentation.resolve(nil), .fridge)
  }

  func testLayoutEditingModeFollowsTheEffectivePresentationAndStyle() {
    XCTAssertEqual(
      FridgeLayoutEditingMode.resolve(presentationRaw: "fridge", styleRaw: "legacy"),
      .legacy
    )
    XCTAssertEqual(
      FridgeLayoutEditingMode.resolve(presentationRaw: "fridge", styleRaw: "display"),
      .byBrand
    )
    XCTAssertEqual(
      FridgeLayoutEditingMode.resolve(presentationRaw: "fridge", styleRaw: "all-brands"),
      .allBrands
    )
    XCTAssertEqual(
      FridgeLayoutEditingMode.resolve(presentationRaw: "list", styleRaw: "all-brands"),
      .list
    )

    // List overrides the preserved visual style, while only Legacy retains two-dimensional moves.
    XCTAssertEqual(FridgeLayoutEditingMode.legacy.logicalMoveColumns, 2)
    XCTAssertEqual(FridgeLayoutEditingMode.byBrand.logicalMoveColumns, 1)
    XCTAssertEqual(FridgeLayoutEditingMode.allBrands.logicalMoveColumns, 1)
    XCTAssertEqual(FridgeLayoutEditingMode.list.logicalMoveColumns, 1)
    XCTAssertEqual(FridgeLayoutEditingMode.list.settingsActionTitle, "Customise List Order")
  }

  func testAllBrandsStockUsesOnlyDrankCountAndKeepsIntentionalEmptySlots() {
    let lightlyDrank = FridgeAllBrandsStockPlan.make(drankCount: 1)
    let oftenDrank = FridgeAllBrandsStockPlan.make(drankCount: 4)

    XCTAssertEqual(lightlyDrank.filledCount, 1)
    XCTAssertEqual(lightlyDrank.slots.filter { $0.state == .drank }.count, 1)
    XCTAssertEqual(lightlyDrank.slots.filter { $0.state == .empty }.count, 4)
    XCTAssertEqual(oftenDrank.filledCount, 4)
    XCTAssertEqual(oftenDrank.slots.filter { $0.state == .drank }.count, 4)
    XCTAssertEqual(oftenDrank.slots.filter { $0.state == .empty }.count, 1)
  }

  func testAllBrandsStockCapsLargeHistoriesAndReportsExactOverflow() {
    let plan = FridgeAllBrandsStockPlan.make(drankCount: 1_000)

    XCTAssertEqual(plan.slots.count, FridgeAllBrandsStockPlan.slotsPerBrand)
    XCTAssertEqual(plan.filledCount, FridgeAllBrandsStockPlan.slotsPerBrand)
    XCTAssertEqual(plan.overflowCount, 1_000 - FridgeAllBrandsStockPlan.slotsPerBrand)
    XCTAssertTrue(plan.slots.allSatisfy { $0.state == .drank })
  }

  func testAllBrandsStockClampsMalformedNegativeCountToEmpty() {
    let plan = FridgeAllBrandsStockPlan.make(drankCount: -8)

    XCTAssertEqual(plan.drankCount, 0)
    XCTAssertEqual(plan.filledCount, 0)
    XCTAssertEqual(plan.overflowCount, 0)
    XCTAssertTrue(plan.slots.allSatisfy { $0.state == .empty })
  }

  func testCanSilhouettePrefersSavedChoiceThenUsesBrandFallback() {
    XCTAssertEqual(
      FridgeCanSilhouette.resolve(preferredRaw: "slim-can", fallbackRaw: "standard-can"),
      .slim
    )
    XCTAssertEqual(
      FridgeCanSilhouette.resolve(preferredRaw: nil, fallbackRaw: "slim-can"),
      .slim
    )
    XCTAssertEqual(
      FridgeCanSilhouette.resolve(preferredRaw: "future-shape", fallbackRaw: "slim-can"),
      .slim
    )
  }

  func testEmptyCollectionKeepsThreeIntentionalEmptyShelves() {
    let plan = FridgeDisplayStockPlan.make(
      trackedCount: 0,
      drankCount: 0,
      wishlistCount: 0
    )

    XCTAssertEqual(plan.shelves.count, 3)
    XCTAssertTrue(plan.shelves.allSatisfy { $0.count == 4 })
    XCTAssertTrue(plan.shelves.flatMap { $0 }.allSatisfy { $0.state == .empty })
    XCTAssertEqual(Set(plan.shelves.flatMap { $0 }.map(\.id)).count, 12)
  }

  func testPartialCollectionProducesVisibleStockAndEmptyShelfSpaces() {
    let plan = FridgeDisplayStockPlan.make(
      trackedCount: 5,
      drankCount: 2,
      wishlistCount: 1
    )
    let states = plan.shelves.flatMap { $0 }.map(\.state)

    XCTAssertEqual(plan.filledCount, 5)
    XCTAssertEqual(states.filter { $0 == .drank }.count, 2)
    XCTAssertEqual(states.filter { $0 == .bought }.count, 2)
    XCTAssertEqual(states.filter { $0 == .wishlist }.count, 1)
    XCTAssertEqual(states.filter { $0 == .empty }.count, 7)
  }

  func testLargeCollectionCapsRenderedCansAndReportsOverflow() {
    let plan = FridgeDisplayStockPlan.make(
      trackedCount: 1_000,
      drankCount: 700,
      wishlistCount: 200
    )

    XCTAssertEqual(plan.shelves.flatMap { $0 }.count, FridgeDisplayStockPlan.capacity)
    XCTAssertEqual(plan.filledCount, FridgeDisplayStockPlan.capacity)
    XCTAssertEqual(plan.overflowCount, 1_000 - FridgeDisplayStockPlan.capacity)
    XCTAssertFalse(plan.shelves.flatMap { $0 }.contains { $0.state == .empty })
  }

  func testInconsistentImportedCountsNeverOverrunCapacity() {
    let plan = FridgeDisplayStockPlan.make(
      trackedCount: 3,
      drankCount: 99,
      wishlistCount: 99
    )

    XCTAssertEqual(plan.filledCount, 3)
    XCTAssertEqual(plan.shelves.flatMap { $0 }.filter { $0.state != .empty }.count, 3)
  }

  func testSnapshotCarriesValidatedBrandColourAndShelfChoice() throws {
    let preferences = BrandPreferencesDocument(brands: [
      BrandPreference(
        brandIDRaw: "user:styled",
        isEnabled: true,
        isVisibleInFridge: true,
        logicalOrder: 0,
        displayName: "Styled",
        colourHex: "7a5cfa",
        defaultShelfStyleRaw: "slim-can"
      )
    ])
    let snapshot = FridgeHomeSnapshot.make(
      preferences: preferences,
      layout: .defaultDocument(preferences: preferences),
      drinks: []
    )
    let summary = try XCTUnwrap(snapshot.brands.first)

    XCTAssertEqual(summary.configuredFridgeColourHex, "#7A5CFA")
    XCTAssertEqual(summary.canSilhouette, .slim)
  }

  func testSnapshotLeavesInvalidOrMissingBrandColourForThemeFallback() throws {
    let preferences = BrandPreferencesDocument(brands: [
      BrandPreference(
        brandIDRaw: "user:theme-fallback",
        isEnabled: true,
        isVisibleInFridge: true,
        logicalOrder: 0,
        displayName: "Theme Fallback",
        colourHex: "not-a-colour"
      )
    ])
    let snapshot = FridgeHomeSnapshot.make(
      preferences: preferences,
      layout: .defaultDocument(preferences: preferences),
      drinks: []
    )

    XCTAssertNil(try XCTUnwrap(snapshot.brands.first).configuredFridgeColourHex)
  }
}
