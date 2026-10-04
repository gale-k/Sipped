import XCTest
@testable import Sipped

// These checks exercise the exact gate used by VisionKit without needing a live optical source.
final class BarcodeCaptureSessionTests: XCTestCase {
  func testRepeatedCallbacksSelectOneCodeAndExplicitRestartAllowsAnother() throws {
    var gate = BarcodeCaptureGate()
    let token = gate.begin()
    XCTAssertNotNil(try gate.accept(payload: "0012345678905", format: "EAN13", token: token))
    XCTAssertNil(try gate.accept(payload: "5901234123457", format: "EAN13", token: token))
    XCTAssertEqual(gate.selected?.digits, "0012345678905")
    let next = gate.begin()
    XCTAssertNil(try gate.accept(payload: "0012345678905", format: "EAN13", token: token))
    XCTAssertEqual(try gate.accept(payload: "5901234123457", format: "EAN13", token: next)?.digits, "5901234123457")
  }

  func testCancellationAndBackgroundInvalidationRejectQueuedEvents() throws {
    var gate = BarcodeCaptureGate()
    let token = gate.begin()
    gate.invalidate()
    XCTAssertNil(try gate.accept(payload: "0012345678905", format: "EAN13", token: token))
    XCTAssertNil(gate.selected)
  }

  func testInvalidPayloadKeepsAttemptOpenAndNeverRepairsNonRetailPayloads() throws {
    var gate = BarcodeCaptureGate()
    let token = gate.begin()
    for (payload, format) in [("0012345678904", "EAN13"), ("0012345678905", "QR"),
      ("https://example.com/0012345678905", "EAN13"), ("01234565", "Code128")] {
      XCTAssertThrowsError(try gate.accept(payload: payload, format: format, token: token))
      XCTAssertEqual(gate.token, token)
      XCTAssertNil(gate.selected)
    }
    XCTAssertThrowsError(try gate.accept(payload: nil, format: "EAN13", token: token))
    XCTAssertNotNil(try gate.accept(payload: "0012345678905", format: "EAN13", token: token))
  }

  func testRecognizedFormatsRemainAuthoritativeIncludingIdenticalEightDigits() throws {
    let ean = try BarcodeCapturePayloadPolicy.barcode(payload: "01234565", format: "EAN8")
    let upc = try BarcodeCapturePayloadPolicy.barcode(payload: "01234565", format: "UPCE")
    XCTAssertEqual(ean.symbology, .ean8)
    XCTAssertEqual(upc.symbology, .upce)
    XCTAssertNotEqual(ean.canonicalGTIN14, upc.canonicalGTIN14)
    XCTAssertEqual(try BarcodeCapturePayloadPolicy.barcode(payload: "10123456789057", format: "ITF14").symbology, .gtin14)
    // Vision reports UPC-A as EAN-13 with its leading zero: preserve that representation.
    XCTAssertEqual(try BarcodeCapturePayloadPolicy.barcode(payload: "0012345678905", format: "EAN13").digits, "0012345678905")
  }
}
