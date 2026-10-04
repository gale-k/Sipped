import Foundation

// Only retail formats configured in the native adapter are identification evidence. In particular,
// arbitrary Code 128/QR payloads are never reinterpreted as a GTIN just because they contain digits.
nonisolated enum BarcodeCapturePayloadPolicy {
  static func barcode(payload: String?, format: String) throws -> RetailBarcode {
    let symbology: RetailBarcodeSymbology
    switch format {
    case "EAN13": symbology = .ean13
    case "EAN8": symbology = .ean8
    case "UPCE": symbology = .upce
    case "ITF14": symbology = .gtin14
    default: throw BarcodeCaptureError.unsupportedFormat
    }
    guard let payload else { throw BarcodeCaptureError.missingPayload }
    return try SavedBarcodeLookupPolicy.barcode(payload, symbology: symbology)
  }
}

nonisolated enum BarcodeCaptureError: Error, LocalizedError {
  case unsupportedFormat, missingPayload
  var errorDescription: String? {
    switch self {
    case .unsupportedFormat: "This is not a supported retail barcode. Enter the printed digits manually."
    case .missingPayload: "The barcode could not be read completely. Hold the can steady or enter its digits."
    }
  }
}

// Each capture attempt has a fresh token. Selecting, pausing or cancelling invalidates that token
// synchronously, before a camera controller is dismantled or an asynchronous permission reply runs.
nonisolated struct BarcodeCaptureGate {
  private(set) var token: UUID?
  private(set) var selected: RetailBarcode?

  mutating func begin() -> UUID {
    let next = UUID()
    token = next
    selected = nil
    return next
  }

  mutating func accept(payload: String?, format: String, token supplied: UUID) throws -> RetailBarcode? {
    guard token == supplied else { return nil }
    let barcode = try BarcodeCapturePayloadPolicy.barcode(payload: payload, format: format)
    selected = barcode
    token = nil
    return barcode
  }

  mutating func invalidate() { token = nil }
}
