import Foundation

// Compatibility reads expose the implicit Monster identity without mutating V1 records. They are
// intentionally stricter for imported expedition data, whose display names are not proof of brand.
nonisolated enum LegacyBrandCompatibility {
  static func provenBrandID(fromGlobalDrinkKey key: String) -> BrandID? {
    // Early expedition packs used `monster:<drink>` before the stable multi-brand raw ID became
    // `monster-energy`. Both are exact app-owned structural prefixes; display names, aliases and
    // fuzzy matches must never assign an unknown imported brand to Monster.
    guard let encoded = structurallyEncodedBrandID(fromGlobalDrinkKey: key),
      encoded == .monsterEnergy || encoded.rawValue == "monster"
    else { return nil }
    return .monsterEnergy
  }

  static func structurallyEncodedBrandID(fromGlobalDrinkKey key: String) -> BrandID? {
    // V2 validators can compare an explicit brand with any well-formed raw key prefix while the
    // legacy migration helper above remains deliberately Monster-only.
    let parts = key.split(separator: ":", omittingEmptySubsequences: false)
    guard parts.count == 2,
      isSlug(String(parts[0])),
      isSlug(String(parts[1]))
    else {
      return nil
    }
    return BrandID(rawValue: String(parts[0]))
  }

  private static func isSlug(_ value: String) -> Bool {
    value.range(
      of: #"^[a-z0-9]+(?:-[a-z0-9]+)*$"#,
      options: .regularExpression
    ) != nil
  }
}

extension SippedSchemaV1.Can {
  // Every record in the exact legacy Sipped store belongs to the app's original Monster collection.
  var resolvedBrandID: BrandID { .monsterEnergy }

  // Legacy Monster records are user-managed and have no speculative catalogue identity.
  var catalogueDrinkKey: DrinkKey? { nil }
}

extension SippedSchemaV1.Tag {
  // Flavour and edition tags belong to the legacy Monster collection; special tags are global.
  var resolvedBrandID: BrandID? {
    kind == .special ? nil : .monsterEnergy
  }
}

extension SippedSchemaV1.ExpeditionItem {
  // A structured global key may prove Monster identity; the legacy `brand` display string cannot.
  var resolvedBrandID: BrandID? {
    LegacyBrandCompatibility.provenBrandID(fromGlobalDrinkKey: globalDrinkKey)
  }
}

extension SippedSchemaV1.ExpeditionPack {
  // A pack is proven only when every item independently resolves to the same supported brand.
  var resolvedBrandID: BrandID? {
    guard let firstBrand = items.first?.resolvedBrandID,
      items.allSatisfy({ $0.resolvedBrandID == firstBrand })
    else {
      return nil
    }
    return firstBrand
  }
}

extension SippedSchemaV1.GlobalDrinkAssociation {
  // Association identity follows structural key evidence and never the last-known display name.
  var resolvedBrandID: BrandID? {
    LegacyBrandCompatibility.provenBrandID(fromGlobalDrinkKey: globalDrinkKey)
  }
}
