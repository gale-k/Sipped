import XCTest

@testable import Sipped

final class FridgeHomeLayoutOrderTests: XCTestCase {
  func testCustomLayoutOrderOverridesPreferenceOrderWithoutMutatingEitherDocument() {
    let preferences = BrandPreferencesDocument(brands: [
      BrandPreference(
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        isEnabled: true,
        isVisibleInFridge: true,
        logicalOrder: 0
      ),
      BrandPreference(
        brandIDRaw: BrandID.redBull.rawValue,
        isEnabled: true,
        isVisibleInFridge: true,
        logicalOrder: 1
      ),
    ])
    let layout = FridgeLayoutDocument(placements: [
      FridgePlacement(brandIDRaw: BrandID.redBull.rawValue, shelf: 0, slot: 0),
      FridgePlacement(brandIDRaw: BrandID.monsterEnergy.rawValue, shelf: 0, slot: 1),
    ])
    let originalPreferences = preferences
    let originalLayout = layout

    let snapshot = FridgeHomeSnapshot.make(
      preferences: preferences,
      layout: layout,
      drinks: []
    )

    XCTAssertEqual(snapshot.brands.map(\.id), [.redBull, .monsterEnergy])
    XCTAssertEqual(preferences, originalPreferences)
    XCTAssertEqual(layout, originalLayout)
  }
}
