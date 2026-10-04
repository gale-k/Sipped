import Foundation

// Keep the captured format separate from the digits: EAN-8 and UPC-E can print the same eight
// digits while identifying different products. Framework adapters must supply their known format.
nonisolated enum RetailBarcodeSymbology: String, Hashable, Sendable {
  case ean13 = "EAN-13"
  case ean8 = "EAN-8"
  case upca = "UPC-A"
  case upce = "UPC-E"
  case gtin14 = "GTIN-14"

  init?(catalogueValue: String) {
    switch catalogueValue.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
    case "EAN-13", "EAN13": self = .ean13
    case "EAN-8", "EAN8": self = .ean8
    case "UPC-A", "UPCA": self = .upca
    case "UPC-E", "UPCE": self = .upce
    case "GTIN-14", "GTIN14": self = .gtin14
    default: return nil
    }
  }

  var digitCount: Int {
    switch self {
    case .ean8, .upce: 8
    case .upca: 12
    case .ean13: 13
    case .gtin14: 14
    }
  }
}

nonisolated enum RetailBarcodeError: Error, Equatable, LocalizedError {
  case invalidCharacters
  case invalidLength
  case invalidCheckDigit
  case invalidUPCE
  case allZeroes

  var errorDescription: String? {
    switch self {
    case .invalidCharacters: "Use digits 0–9, with optional spaces; do not include punctuation."
    case .invalidLength: "Enter a complete 8, 12, 13 or 14-digit barcode matching its format."
    case .invalidCheckDigit: "The barcode check digit is incorrect. Check the printed digits."
    case .invalidUPCE: "Enter a complete UPC-E code with its number system and check digit."
    case .allZeroes: "A barcode cannot contain only zeroes."
    }
  }
}

// This value is transient. Parsing never changes a stored string, inserts a record or asserts that
// a structurally valid identifier belongs to the intended drink. Unlabelled eight-digit input has
// no canonical identity, even when only one supported checksum happens to pass.
nonisolated struct RetailBarcode: Hashable, Sendable {
  let originalValue: String
  let digits: String
  let symbology: RetailBarcodeSymbology?
  let canonicalGTIN14: String?

  private init(
    originalValue: String,
    digits: String,
    symbology: RetailBarcodeSymbology?,
    canonicalGTIN14: String?
  ) {
    self.originalValue = originalValue
    self.digits = digits
    self.symbology = symbology
    self.canonicalGTIN14 = canonicalGTIN14
  }

  static func parse(
    _ rawValue: String,
    symbology suppliedSymbology: RetailBarcodeSymbology? = nil
  ) throws -> RetailBarcode {
    let digits = try validatedDigits(rawValue)
    guard [8, 12, 13, 14].contains(digits.count),
      suppliedSymbology.map({ $0.digitCount == digits.count }) ?? true
    else { throw RetailBarcodeError.invalidLength }
    guard digits.contains(where: { $0 != "0" }) else { throw RetailBarcodeError.allZeroes }

    let format: RetailBarcodeSymbology?
    if let suppliedSymbology {
      format = suppliedSymbology
    } else {
      switch digits.count {
      case 12: format = .upca
      case 13: format = .ean13
      case 14: format = .gtin14
      default: format = nil
      }
    }

    // A manual eight-digit value can be structurally valid without proving its symbology. Keep
    // it exact-only; only an explicitly identified UPC-E may acquire its expanded GTIN identity.
    guard let format else {
      let expanded = try? expandedUPCA(digits)
      guard hasValidCheckDigit(digits) || expanded.map(hasValidCheckDigit) == true else {
        throw RetailBarcodeError.invalidCheckDigit
      }
      return RetailBarcode(
        originalValue: rawValue, digits: digits, symbology: nil, canonicalGTIN14: nil
      )
    }

    let gtin = try format == .upce ? expandedUPCA(digits) : digits
    guard hasValidCheckDigit(gtin) else { throw RetailBarcodeError.invalidCheckDigit }
    return RetailBarcode(
      originalValue: rawValue,
      digits: digits,
      symbology: format,
      // Left padding preserves every indicator/product digit, including nonzero packaging levels.
      canonicalGTIN14: String(repeating: "0", count: 14 - gtin.count) + gtin
    )
  }

  private static func validatedDigits(_ rawValue: String) throws -> String {
    let trimmed = trimmedInput(rawValue)
    var digits = ""
    for scalar in trimmed.unicodeScalars {
      // Horizontal whitespace is presentation only. Interior newlines, punctuation, Unicode
      // numerals and scanner payload prefixes are rejected rather than repaired into an ID.
      if presentationSpaces.contains(scalar) { continue }
      guard (48...57).contains(scalar.value) else {
        throw RetailBarcodeError.invalidCharacters
      }
      digits.unicodeScalars.append(scalar)
      guard digits.count <= 14 else { throw RetailBarcodeError.invalidLength }
    }
    return digits
  }

  // Foundation's broad whitespace set includes U+200B on this platform. That invisible formatting
  // character must not repair a malformed barcode, so enumerate only visible horizontal spacing.
  fileprivate static let presentationSpaces = CharacterSet(
    charactersIn: " \t\u{00A0}\u{1680}\u{2000}\u{2001}\u{2002}\u{2003}\u{2004}\u{2005}\u{2006}\u{2007}\u{2008}\u{2009}\u{200A}\u{202F}\u{205F}\u{3000}"
  )

  fileprivate static func trimmedInput(_ value: String) -> String {
    value.trimmingCharacters(in: presentationSpaces.union(.newlines))
  }

  private static func hasValidCheckDigit(_ digits: String) -> Bool {
    let bytes = Array(digits.utf8)
    guard let check = bytes.last else { return false }
    // GTIN weighting starts with 3 at the rightmost payload digit, independent of symbol length.
    let total = bytes.dropLast().reversed().enumerated().reduce(0) { sum, item in
      sum + Int(item.element - 48) * (item.offset.isMultiple(of: 2) ? 3 : 1)
    }
    return (10 - total % 10) % 10 == Int(check - 48)
  }

  private static func expandedUPCA(_ digits: String) throws -> String {
    let input = Array(digits.utf8)
    guard input.count == 8, input[0] == 48 || input[0] == 49 else {
      throw RetailBarcodeError.invalidUPCE
    }
    // GS1 zero suppression uses the sixth payload digit to select the omitted positions. The
    // check digit belongs to this expanded number, not to the eight displayed UPC-E digits.
    var expanded = [UInt8](repeating: 48, count: 12)
    expanded[0] = input[0]
    expanded[11] = input[7]
    switch input[6] {
    case 48...50:
      expanded[1...2] = input[1...2]
      expanded[3] = input[6]
      expanded[8...10] = input[3...5]
    case 51:
      guard input[3] >= 51 else { throw RetailBarcodeError.invalidUPCE }
      expanded[1...3] = input[1...3]
      expanded[9...10] = input[4...5]
    case 52:
      guard input[4] != 48 else { throw RetailBarcodeError.invalidUPCE }
      expanded[1...4] = input[1...4]
      expanded[10] = input[5]
    default:
      guard input[5] != 48 else { throw RetailBarcodeError.invalidUPCE }
      expanded[1...5] = input[1...5]
      expanded[10] = input[6]
    }
    return String(decoding: expanded, as: UTF8.self)
  }
}

// Canonical identity and compatibility lookup occupy different namespaces. An invalid legacy
// value may still be found literally, but cannot gain aliases by zero padding or text cleanup.
nonisolated enum BarcodeComparisonKey: Hashable, Sendable {
  case gtin14(String)
  case legacyExact(String)
}

nonisolated enum BarcodeComparisonPolicy {
  static func storedKeys(
    _ rawValue: String,
    symbology: RetailBarcodeSymbology? = nil
  ) -> Set<BarcodeComparisonKey> {
    var keys = legacyKeys(rawValue)
    if let canonical = (try? RetailBarcode.parse(rawValue, symbology: symbology))?.canonicalGTIN14 {
      keys.insert(.gtin14(canonical))
    }
    return keys
  }

  static func queryKeys(
    _ rawValue: String,
    symbology: RetailBarcodeSymbology? = nil
  ) -> Set<BarcodeComparisonKey> {
    // A known scanner/catalogue format requires validation and never falls back to an ambiguous
    // legacy eight-digit value or general text. Ordinary typed search retains literal recovery.
    guard let symbology else { return storedKeys(rawValue) }
    guard let canonical = (try? RetailBarcode.parse(rawValue, symbology: symbology))?.canonicalGTIN14
    else { return [] }
    return [.gtin14(canonical)]
  }

  static func legacyKeys(_ rawValue: String) -> Set<BarcodeComparisonKey> {
    let value = displayValue(rawValue)
    return value.isEmpty ? [] : [.legacyExact(value)]
  }

  static func displayValue(_ rawValue: String) -> String {
    let trimmed = RetailBarcode.trimmedInput(rawValue)
    // Old numeric values retain whitespace-insensitive lookup, including bad historical check
    // digits. Other legacy strings require their literal punctuation/case; no punctuation folding.
    if trimmed.unicodeScalars.allSatisfy({
      (48...57).contains($0.value) || RetailBarcode.presentationSpaces.contains($0)
    }) {
      return trimmed.components(separatedBy: RetailBarcode.presentationSpaces).joined()
    }
    return trimmed
  }
}

// The editor shares new-input validation while retaining untouched legacy rows byte-for-byte.
// Returning the original optional value also distinguishes nil from an explicit empty list.
nonisolated enum ManualBarcodeEntryPolicy {
  static func values(text: String, original: [String]?) throws -> [String]? {
    guard text != (original ?? []).joined(separator: "\n") else { return original }
    let originalRows = Set(original ?? [])
    var values: [String] = []
    var seen: Set<String> = []
    for line in text.components(separatedBy: .newlines) {
      if originalRows.contains(line) {
        values.append(line)
        seen.insert(line)
      } else if !RetailBarcode.trimmedInput(line).isEmpty {
        let barcode = try RetailBarcode.parse(line)
        if seen.insert(barcode.digits).inserted { values.append(barcode.digits) }
      }
    }
    return values
  }

  static func validationMessage(text: String, original: [String]?) -> String? {
    do {
      _ = try values(text: text, original: original)
      return nil
    } catch {
      return error.localizedDescription
    }
  }
}
