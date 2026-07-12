import Foundation

// Placements use logical shelf/slot coordinates so compact, regular and macOS layouts can render
// the same saved intent without persisting device-specific pixel positions.
nonisolated struct FridgePlacement: Codable, Equatable, Sendable, Identifiable {
  let brandIDRaw: String
  var shelf: Int
  var slot: Int
  var span: Int?

  var id: BrandID { BrandID(rawValue: brandIDRaw) }

  init(brandIDRaw: String, shelf: Int, slot: Int, span: Int? = nil) {
    self.brandIDRaw = brandIDRaw
    self.shelf = shelf
    self.slot = slot
    self.span = span
  }
}

nonisolated struct FridgeLayoutDocument: Codable, Equatable, Sendable {
  static let currentFormatVersion = 1
  static let currentLayoutVersion = 1

  var formatVersion: Int
  var layoutVersion: Int
  var placements: [FridgePlacement]

  init(
    formatVersion: Int = currentFormatVersion,
    layoutVersion: Int = currentLayoutVersion,
    placements: [FridgePlacement]
  ) {
    self.formatVersion = formatVersion
    self.layoutVersion = layoutVersion
    self.placements = placements
  }

  static func defaultDocument(
    preferences: BrandPreferencesDocument
  ) -> FridgeLayoutDocument {
    let visible = preferences.orderedBrands.filter { $0.isEnabled && $0.isVisibleInFridge }
    let placements = visible.enumerated().map { index, preference in
      // Version one uses a simple two-slot logical shelf. Responsive views may collapse to one
      // column without rewriting this document; #41 owns interactive conflict resolution.
      FridgePlacement(
        brandIDRaw: preference.brandIDRaw,
        shelf: index / 2,
        slot: index % 2
      )
    }
    return FridgeLayoutDocument(placements: placements)
  }

  func validated() throws -> FridgeLayoutDocument {
    guard formatVersion == Self.currentFormatVersion else {
      throw FridgeLayoutDocumentError.unsupportedVersion(formatVersion)
    }
    guard layoutVersion > 0 else { throw FridgeLayoutDocumentError.invalidLayoutVersion }

    var seen: Set<String> = []
    for placement in placements {
      guard !placement.brandIDRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        throw FridgeLayoutDocumentError.emptyBrandID
      }
      guard seen.insert(placement.brandIDRaw).inserted else {
        throw FridgeLayoutDocumentError.duplicateBrandID(placement.brandIDRaw)
      }
      guard placement.shelf >= 0, placement.slot >= 0 else {
        throw FridgeLayoutDocumentError.negativePosition(placement.brandIDRaw)
      }
      guard placement.span.map({ $0 > 0 }) ?? true else {
        throw FridgeLayoutDocumentError.invalidSpan(placement.brandIDRaw)
      }
    }
    return self
  }
}

nonisolated enum FridgeLayoutDocumentError: LocalizedError, Equatable {
  case unsupportedVersion(Int)
  case invalidLayoutVersion
  case emptyBrandID
  case duplicateBrandID(String)
  case negativePosition(String)
  case invalidSpan(String)
  case verificationFailed
  case unresolvedLoadFailure
  case staleWrite

  var errorDescription: String? {
    switch self {
    case .unsupportedVersion(let version):
      "This fridge layout uses unsupported format version \(version)."
    case .invalidLayoutVersion:
      "The fridge layout version is invalid."
    case .emptyBrandID:
      "A fridge placement has no brand identifier."
    case .duplicateBrandID(let brandIDRaw):
      "The fridge layout places '\(brandIDRaw)' more than once."
    case .negativePosition(let brandIDRaw):
      "The fridge position for '\(brandIDRaw)' is invalid."
    case .invalidSpan(let brandIDRaw):
      "The fridge span for '\(brandIDRaw)' is invalid."
    case .verificationFailed:
      "Sipped could not verify the saved fridge layout."
    case .unresolvedLoadFailure:
      "Sipped could not read the existing fridge layout, so it will not overwrite it."
    case .staleWrite:
      "The fridge layout changed in another window. Reopen this editor to use the latest layout."
    }
  }
}
