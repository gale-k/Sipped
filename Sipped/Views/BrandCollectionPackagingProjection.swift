import Foundation
import SwiftData

// Startup and live collection refresh use the identical packaging projection, including duplicate
// reconciliation. Keeping it shared prevents the first frame from briefly losing variant labels.
@MainActor
enum BrandCollectionPackagingProjection {
  static func apply(
    to records: [BrandCollectionRecordSnapshot],
    families packagingFamilies: [DrinkFamily],
    variants packagingVariants: [PackagingVariant],
    links packagingLinks: [PackagingVariantLink]
  ) -> [BrandCollectionRecordSnapshot] {
    let linksByCanID: [UUID: PackagingVariantLink] = Dictionary(
      grouping: packagingLinks.filter(\.isLinked),
      by: \.canSyncID
    ).compactMapValues { candidates -> PackagingVariantLink? in
      guard let canSyncID = candidates.first?.canSyncID else { return nil }
      return PackagingVariantStore.activeLink(canSyncID: canSyncID, links: candidates)
    }
    let variantsByID: [UUID: PackagingVariant] = Dictionary(
      grouping: packagingVariants,
      by: \.syncID
    ).compactMapValues { candidates -> PackagingVariant? in
      guard let variantID = candidates.first?.syncID else { return nil }
      return PackagingVariantStore.canonicalVariant(id: variantID, variants: candidates)
    }
    let familiesByID: [String: DrinkFamily] = Dictionary(
      grouping: packagingFamilies,
      by: \.familyIDRaw
    ).compactMapValues { candidates -> DrinkFamily? in
      guard let familyIDRaw = candidates.first?.familyIDRaw else { return nil }
      return PackagingVariantStore.canonicalFamily(
        id: DrinkFamilyID(rawValue: familyIDRaw),
        families: candidates
      )
    }
    return records.map { record in
      guard let syncID = record.syncID else { return record }
      let link = linksByCanID[syncID]
      return record.applyingPackaging(
        link: link,
        variant: link.flatMap { variantsByID[$0.variantID] },
        family: link.flatMap { familiesByID[$0.familyIDRaw] }
      )
    }
  }

  // Include membership and editable fields, not just timestamps: unsaved edits and newly imported
  // links must invalidate a prepared first frame before their next save notification arrives.
  static func revision(
    families packagingFamilies: [DrinkFamily],
    variants packagingVariants: [PackagingVariant],
    links packagingLinks: [PackagingVariantLink]
  ) -> Int {
    var hasher = Hasher()
    for family in packagingFamilies.sorted(by: PackagingVariantStore.familyMutationPrecedes) {
      hasher.combine(family.syncID)
      hasher.combine(family.revision)
      hasher.combine(family.updatedAt)
      hasher.combine(family.familyIDRaw)
      hasher.combine(family.brandIDRaw)
      hasher.combine(family.catalogueDrinkIDRaw)
      hasher.combine(family.displayName)
      hasher.combine(family.isArchived)
      hasher.combine(family.isTombstoned)
    }
    for variant in packagingVariants.sorted(by: PackagingVariantStore.variantMutationPrecedes) {
      hasher.combine(variant.syncID)
      hasher.combine(variant.revision)
      hasher.combine(variant.updatedAt)
      hasher.combine(variant.familyIDRaw)
      hasher.combine(variant.brandIDRaw)
      hasher.combine(variant.displayLabel)
      hasher.combine(variant.releaseYear)
      hasher.combine(variant.periodLabel)
      hasher.combine(variant.market)
      hasher.combine(variant.distinguishingNote)
      hasher.combine(variant.logicalOrder)
      hasher.combine(variant.isArchived)
      hasher.combine(variant.isTombstoned)
    }
    for link in packagingLinks.sorted(by: PackagingVariantStore.linkMutationPrecedes) {
      hasher.combine(link.syncID)
      hasher.combine(link.revision)
      hasher.combine(link.updatedAt)
      hasher.combine(link.canSyncID)
      hasher.combine(link.variantID)
      hasher.combine(link.familyIDRaw)
      hasher.combine(link.brandIDRaw)
      hasher.combine(link.isLinked)
      hasher.combine(link.requiresResolution)
    }
    return hasher.finalize()
  }
}
