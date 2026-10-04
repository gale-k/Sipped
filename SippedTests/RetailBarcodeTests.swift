import XCTest

@testable import Sipped

final class RetailBarcodeTests: XCTestCase {
  func testEquivalentUPCAEAN13AndGTIN14PreserveOriginalRepresentation() throws {
    for raw in ["012345678905", "0012345678905", "00012345678905", "  0123 4567 8905\n"] {
      let value = try RetailBarcode.parse(raw)
      XCTAssertEqual(value.originalValue, raw)
      XCTAssertEqual(value.canonicalGTIN14, "00012345678905")
    }
    XCTAssertEqual(try RetailBarcode.parse("0012345678905", symbology: .ean13).symbology, .ean13)
  }

  func testPackagingIndicatorAndDifferentProductsRemainDistinct() throws {
    let single = try RetailBarcode.parse("012345678905")
    XCTAssertNotEqual(single.canonicalGTIN14, try RetailBarcode.parse("10123456789057").canonicalGTIN14)
    XCTAssertNotEqual(single.canonicalGTIN14, try RetailBarcode.parse("012345678912").canonicalGTIN14)
    // This appended zero happens to form another valid EAN-13; it must remain a different ID.
    XCTAssertNotEqual(single.canonicalGTIN14, try RetailBarcode.parse("0123456789050").canonicalGTIN14)
  }

  func testAllUPCEExpansionBranchesAndBothNumberSystems() throws {
    // Fixed complete UPC-A values exercise every suppression selector, including the 0/1/2 branch.
    let examples = [
      ("01234505", "012000003455"), ("01234514", "012100003454"),
      ("01234523", "012200003453"), ("01234531", "012300000451"),
      ("01234543", "012340000053"), ("01234558", "012345000058"),
      ("01234565", "012345000065"), ("01234572", "012345000072"),
      ("01234589", "012345000089"), ("01234596", "012345000096"),
      ("11234502", "112000003452"),
      // Published GS1 zero-suppression examples provide independent reference cases.
      ("00123457", "001234000057"), ("04567840", "045670000080"),
      ("03456703", "034000005673"), ("09847531", "098400000751"),
    ]
    for (compressed, expanded) in examples {
      let value = try RetailBarcode.parse(compressed, symbology: .upce)
      XCTAssertEqual(value.symbology, .upce)
      XCTAssertEqual(value.digits, compressed)
      XCTAssertEqual(value.canonicalGTIN14, "00" + expanded, compressed)
    }
  }

  func testIdenticalEightDigitsHaveDifferentKnownIdentitiesAndNoInferredIdentity() throws {
    // This exact string passes both checksums. Selecting a format by length or checksum would
    // falsely identify one of two genuinely different products.
    let raw = "01234565"
    let unknown = try RetailBarcode.parse(raw)
    let ean = try RetailBarcode.parse(raw, symbology: .ean8)
    let upc = try RetailBarcode.parse(raw, symbology: .upce)
    XCTAssertNil(unknown.symbology)
    XCTAssertNil(unknown.canonicalGTIN14)
    XCTAssertEqual(ean.canonicalGTIN14, "00000001234565")
    XCTAssertEqual(upc.canonicalGTIN14, "00012345000065")
    XCTAssertNotEqual(ean.canonicalGTIN14, upc.canonicalGTIN14)
    XCTAssertNil(try RetailBarcode.parse("96385074").canonicalGTIN14)
    XCTAssertEqual(try RetailBarcode.parse("96385074", symbology: .ean8).canonicalGTIN14, "00000096385074")
  }

  func testMalformedInputsAreRejectedWithoutTextRepair() {
    for raw in ["", "1234567", "0123456789051", "000012345678905", "0012345678904",
      "0123-45678905", "+012345678905", "012345678905.0", "０１２３４５６７８９０５",
      "٠١٢٣٤٥٦٧٨٩٠٥", "012345\n678905", "https://example.com/012345678905",
      "00000000", "00000000000000", String(repeating: "1", count: 1_000)]
    {
      XCTAssertThrowsError(try RetailBarcode.parse(raw), raw)
    }
    XCTAssertThrowsError(try RetailBarcode.parse("012345678905", symbology: .ean13))
    XCTAssertThrowsError(try RetailBarcode.parse("96385074", symbology: .upce))
  }

  func testUPCERequiresCompleteDigitsValidSuppressionAndExpandedChecksum() {
    for raw in ["123456", "0123456", "21234565", "01234564", "01204531", "01230543", "01234065"] {
      XCTAssertThrowsError(try RetailBarcode.parse(raw, symbology: .upce), raw)
    }
    // The same eight digits can have a valid EAN-8 checksum but fail the expanded UPC-E checksum.
    XCTAssertThrowsError(try RetailBarcode.parse("96385074", symbology: .upce))
  }

  func testOnlyHorizontalPresentationWhitespaceIsAccepted() throws {
    XCTAssertEqual(try RetailBarcode.parse("\t0123\u{00A0}4567 8905\r\n").digits, "012345678905")
    XCTAssertThrowsError(try RetailBarcode.parse("0123\u{200B}45678905"))
    XCTAssertThrowsError(try RetailBarcode.parse("\u{200B}012345678905"))
    XCTAssertThrowsError(try RetailBarcode.parse("0123\r45678905"))
  }

  func testCatalogueFormatNamesMustResolveExplicitly() {
    XCTAssertEqual(RetailBarcodeSymbology(catalogueValue: " ean13 "), .ean13)
    XCTAssertEqual(RetailBarcodeSymbology(catalogueValue: "UPC-E"), .upce)
    XCTAssertNil(RetailBarcodeSymbology(catalogueValue: "QR"))
    XCTAssertNil(RetailBarcodeSymbology(catalogueValue: ""))
  }

  func testLegacyExactKeysNeverAcquireRepairedOrPaddedAliases() {
    XCTAssertTrue(BarcodeComparisonPolicy.storedKeys("0123-45678905").isDisjoint(
      with: BarcodeComparisonPolicy.queryKeys("012345678905")))
    XCTAssertTrue(BarcodeComparisonPolicy.storedKeys("0012345678904").isDisjoint(
      with: BarcodeComparisonPolicy.queryKeys("00012345678904")))
    XCTAssertEqual(BarcodeComparisonPolicy.queryKeys("old-code"), [.legacyExact("old-code")])
    XCTAssertTrue(BarcodeComparisonPolicy.queryKeys("old-code", symbology: .ean13).isEmpty)
    XCTAssertTrue(BarcodeComparisonPolicy.queryKeys("0012345678904", symbology: .ean13).isEmpty)
    XCTAssertTrue(BarcodeComparisonPolicy.storedKeys("012345678905").isDisjoint(
      with: BarcodeComparisonPolicy.queryKeys("\u{200B}012345678905")))
  }

  func testManualDraftPreservesUntouchedOptionalAndLegacyValues() throws {
    XCTAssertNil(try ManualBarcodeEntryPolicy.values(text: "", original: nil))
    XCTAssertEqual(try ManualBarcodeEntryPolicy.values(text: "", original: []), [])
    let legacy = ["  old-Code!  ", "123", "0012345678904", "01234565"]
    XCTAssertEqual(try ManualBarcodeEntryPolicy.values(text: legacy.joined(separator: "\n"), original: legacy), legacy)
    // Appending a valid code is not permission to rewrite, reject or guess any pre-existing row.
    XCTAssertEqual(try ManualBarcodeEntryPolicy.values(
      text: legacy.joined(separator: "\n") + "\n0123 4567 8905", original: legacy
    ), legacy + ["012345678905"])
  }

  func testManualDraftValidatesOnlyNewRowsAndKeepsExplicitClear() throws {
    let legacy = ["old-Code!"]
    XCTAssertThrowsError(try ManualBarcodeEntryPolicy.values(text: "old-Code!\n0012345678904", original: legacy))
    XCTAssertThrowsError(try ManualBarcodeEntryPolicy.values(text: "changed-Code!", original: legacy))
    XCTAssertEqual(try ManualBarcodeEntryPolicy.values(text: "", original: legacy), [])
    XCTAssertEqual(try ManualBarcodeEntryPolicy.values(text: "012345678905\n0123 4567 8905", original: nil), ["012345678905"])
    XCTAssertEqual(try ManualBarcodeEntryPolicy.values(text: "96385074", original: nil), ["96385074"])
    XCTAssertNotNil(ManualBarcodeEntryPolicy.validationMessage(text: "123", original: nil))
  }
}
