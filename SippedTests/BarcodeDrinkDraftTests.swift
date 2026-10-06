import XCTest
@testable import Sipped

final class BarcodeDrinkDraftTests: XCTestCase {
  func testProductTotalsAndNutritionCannotBecomeInitialCanValues() throws {
    let barcode = try RetailBarcode.parse("5901234123457")
    for amount in [250.0, 1500.0] {
      let product = OpenFoodFactsProduct(code: barcode.digits, name: "Drink", brands: "Untrusted brand",
        quantity: "Package text", productQuantity: amount, productQuantityUnit: "ml",
        nutrition: [.init(source: "manufacturer", preparation: "as_sold", per: "100g",
          perQuantity: nil, perUnit: nil, nutrients: ["caffeine": .init(value: 32, unit: "mg", modifier: nil)])])
      let proposal = BarcodeDraftProposal(barcode: barcode, product: product)
      XCTAssertNil(proposal.sizeMillilitres)
      XCTAssertEqual(proposal.name, "Drink")
      XCTAssertEqual(proposal.source.brandText, "Untrusted brand")
      // Raw sets are retained only for review; no nutrition or brand-ID choice is inferred.
      XCTAssertEqual(proposal.nutrition, product.nutrition)
      XCTAssertEqual(proposal.source.url, product.sourceURL)
    }
  }

  func testMissingProductFieldsStayMissing() throws {
    let barcode = try RetailBarcode.parse("5901234123457")
    let product = OpenFoodFactsProduct(code: barcode.digits, name: nil, brands: nil,
      quantity: nil, productQuantity: nil, productQuantityUnit: nil, nutrition: [])
    let proposal = BarcodeDraftProposal(barcode: barcode, product: product)
    XCTAssertNil(proposal.name); XCTAssertNil(proposal.sizeMillilitres)
    XCTAssertNil(proposal.source.brandText); XCTAssertNil(proposal.source.packageText)
    XCTAssertFalse(BarcodeDrinkDraftPolicy.defaultsToSuggestedName(nil, current: ""))
  }

  func testAnEditedNameRequiresExplicitReplacement() {
    XCTAssertFalse(BarcodeDrinkDraftPolicy.defaultsToSuggestedName("Suggested", current: "My own name"))
    XCTAssertTrue(BarcodeDrinkDraftPolicy.defaultsToSuggestedName("Suggested", current: ""))
    XCTAssertTrue(BarcodeDrinkDraftPolicy.defaultsToSuggestedName("Suggested", current: "Suggested"))
    XCTAssertFalse(BarcodeDrinkDraftPolicy.defaultsToSuggestedName("  ", current: nil))
  }

  func testConfirmedSizeRequiresPositiveWholeMillilitres() {
    for invalid in ["", "0", "-250", "250.5", "1,500", "6 x 250 ml", "NaN", "99999999999999999999999999"] {
      XCTAssertNil(BarcodeDrinkDraftPolicy.confirmedSize(invalid), invalid)
    }
    XCTAssertEqual(BarcodeDrinkDraftPolicy.confirmedSize(" 250 "), 250)
  }

  func testAppendingPreservesLegacyRowsAndEquivalentCodeDoesNotDuplicate() throws {
    let barcode = try RetailBarcode.parse("5901234123457")
    let legacy = " old-code \n0012345678904"
    let appended = BarcodeDrinkDraftPolicy.appending(barcode, to: legacy)
    XCTAssertEqual(appended, legacy + "\n5901234123457")
    XCTAssertEqual(try ManualBarcodeEntryPolicy.values(text: appended,
      original: legacy.components(separatedBy: .newlines)), [" old-code ", "0012345678904", "5901234123457"])
    let equivalent = "old-code\n05901234123457"
    XCTAssertEqual(BarcodeDrinkDraftPolicy.appending(barcode, to: equivalent), equivalent)
  }

  func testPresentationKeepsChosenStableBrandAndNoValuesAreImplicit() throws {
    let chosen = BrandID(rawValue: UUID().uuidString)
    let ordinary = NewDrinkPresentationRequest(brandID: chosen, selectableBrandIDs: [chosen])
    XCTAssertNil(ordinary.initialValues)
    let source = BarcodeDraftSource(title: "Open Food Facts", brandText: "Different spelling", packageText: nil, url: nil)
    let reviewed = NewDrinkPresentationRequest(brandID: chosen, selectableBrandIDs: [chosen],
      initialValues: DrinkDraftInitialValues(name: "Drink", sizeMillilitres: 250,
        barcode: try RetailBarcode.parse("5901234123457"), source: source))
    XCTAssertEqual(reviewed.brandID, chosen)
    XCTAssertEqual(reviewed.initialValues?.sizeMillilitres, 250)
  }
}
