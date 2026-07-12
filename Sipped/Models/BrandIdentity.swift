import Foundation

// Brand identifiers are open raw strings so backups and routes can preserve a future or imported
// brand even when the installed app does not yet have a registry definition for it.
nonisolated struct BrandID: RawRepresentable, Codable, Hashable, Sendable, Identifiable {
  let rawValue: String

  static let monsterEnergy = BrandID(rawValue: "monster-energy")
  static let redBull = BrandID(rawValue: "red-bull")

  var id: String { rawValue }

  init(rawValue: String) {
    // Deliberately retain the source bytes instead of trimming or normalising an unknown ID.
    self.rawValue = rawValue
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    self.init(rawValue: try container.decode(String.self))
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(rawValue)
  }
}

// Catalogue identity is separate from a user's Can.backupID. Two brands may intentionally reuse
// the same catalogue-local ID without referring to the same drink.
nonisolated struct DrinkKey: Codable, Hashable, Sendable {
  let brandID: BrandID
  let catalogueDrinkID: String

  init(brandID: BrandID, catalogueDrinkID: String) {
    self.brandID = brandID
    self.catalogueDrinkID = catalogueDrinkID
  }
}

// BrandScope models query intent directly. In particular, all-enabled and include-disabled are
// real cases rather than sentinel BrandID values that could collide with imported brands.
nonisolated enum BrandScope: Hashable, Sendable {
  case brand(BrandID)
  case allEnabled
  case allIncludingDisabled

  var brandID: BrandID? {
    guard case .brand(let brandID) = self else { return nil }
    return brandID
  }

  var includesDisabledBrands: Bool {
    if case .allIncludingDisabled = self { return true }
    return false
  }
}

extension BrandScope: Codable {
  private enum CodingKeys: String, CodingKey {
    case kind
    case brandID
  }

  private enum Kind: String, Codable {
    case brand
    case allEnabled = "all-enabled"
    case allIncludingDisabled = "all-including-disabled"
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    switch try container.decode(Kind.self, forKey: .kind) {
    case .brand:
      self = .brand(try container.decode(BrandID.self, forKey: .brandID))
    case .allEnabled:
      self = .allEnabled
    case .allIncludingDisabled:
      self = .allIncludingDisabled
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case .brand(let brandID):
      try container.encode(Kind.brand, forKey: .kind)
      try container.encode(brandID, forKey: .brandID)
    case .allEnabled:
      try container.encode(Kind.allEnabled, forKey: .kind)
    case .allIncludingDisabled:
      try container.encode(Kind.allIncludingDisabled, forKey: .kind)
    }
  }
}
