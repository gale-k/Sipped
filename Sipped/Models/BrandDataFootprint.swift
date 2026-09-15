import Foundation

// This lightweight snapshot is the only information the brand settings list needs from SwiftData.
// Preference changes never receive a ModelContext and therefore cannot delete or rewrite user data.
struct BrandDataFootprint: Equatable, Sendable {
  let brandID: BrandID
  var canRecords: Int = 0
  var scopedTags: Int = 0
  var expeditionPacks: Int = 0
  var expeditionItems: Int = 0
  var drinkAssociations: Int = 0
  var drinkFamilies: Int = 0
  var packagingVariants: Int = 0
  var packagingAssignments: Int = 0

  nonisolated var hasPreservedData: Bool {
    canRecords + scopedTags + expeditionPacks + expeditionItems + drinkAssociations
      + drinkFamilies + packagingVariants + packagingAssignments > 0
  }

  nonisolated var retainedDataDescription: String {
    let values: [(Int, String)] = [
      (canRecords, "drink record"),
      (scopedTags, "brand tag"),
      (expeditionPacks, "expedition pack"),
      (expeditionItems, "expedition item"),
      (drinkAssociations, "drink link"),
      (drinkFamilies, "drink family"),
      (packagingVariants, "packaging variant"),
      (packagingAssignments, "packaging assignment"),
    ]
    let parts = values.compactMap { count, label in
      count == 0 ? nil : "\(count) \(label)\(count == 1 ? "" : "s")"
    }
    return parts.isEmpty ? "No saved user data" : parts.joined(separator: ", ")
  }

  static func makeIndex(
    cans: [Can],
    tags: [Tag],
    expeditionPacks: [ExpeditionPack],
    expeditionItems: [ExpeditionItem],
    associations: [GlobalDrinkAssociation],
    drinkFamilies: [DrinkFamily] = [],
    packagingVariants: [PackagingVariant] = [],
    packagingVariantLinks: [PackagingVariantLink] = []
  ) -> [BrandID: BrandDataFootprint] {
    var result: [BrandID: BrandDataFootprint] = [:]

    func update(_ rawValue: String?, _ change: (inout BrandDataFootprint) -> Void) {
      guard let rawValue else { return }
      let brandID = BrandID(rawValue: rawValue)
      var footprint = result[brandID] ?? BrandDataFootprint(brandID: brandID)
      change(&footprint)
      result[brandID] = footprint
    }

    for can in cans { update(can.brandIDRaw) { $0.canRecords += 1 } }
    for tag in tags where tag.kind != .special {
      // Special tags are deliberately global and must not trigger a warning for any one brand.
      update(tag.brandIDRaw) { $0.scopedTags += 1 }
    }
    for pack in expeditionPacks { update(pack.brandIDRaw) { $0.expeditionPacks += 1 } }
    for item in expeditionItems { update(item.brandIDRaw) { $0.expeditionItems += 1 } }
    for association in associations {
      update(association.brandIDRaw) { $0.drinkAssociations += 1 }
    }
    // Archived definitions remain user data even without a physical drink. Deletion tombstones
    // retain synchronization intent but must not make an already deleted brand appear non-empty.
    for family in drinkFamilies where !family.isTombstoned {
      update(family.brandIDRaw) { $0.drinkFamilies += 1 }
    }
    for variant in packagingVariants where !variant.isTombstoned {
      update(variant.brandIDRaw) { $0.packagingVariants += 1 }
    }
    for link in packagingVariantLinks where link.isLinked {
      update(link.brandIDRaw) { $0.packagingAssignments += 1 }
    }
    return result
  }
}
