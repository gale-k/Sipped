import Foundation
import SwiftData

// V3 keeps V2 frozen while adding per-can optional-field switches. Separate physical model
// classes let SwiftData migrate existing stores without changing either historical checksum.
extension SippedSchemaV3 {
  @Model
  final class Can {
    static let defaultEstimatedPriceKey = "defaultEstimatedPrice"
    static let defaultSizeKey = "defaultCanSize"

    static var defaultEstimatedPrice: Double {
      SippedProcessDefaults.current.object(forKey: defaultEstimatedPriceKey) as? Double ?? 2.0
    }

    static var defaultSize: CanSize {
      let raw = SippedProcessDefaults.current.string(forKey: defaultSizeKey) ?? CanSize.ml500.rawValue
      return CanSize(rawValue: raw) ?? .ml500
    }

    static func defaultValues(for brandID: BrandID) -> BrandDefaultValues {
      // The versioned store resolves legacy Monster values without allowing those personalised
      // settings to leak into another brand's new records or estimated spend.
      BrandDefaultsStore.values(for: brandID)
    }

    static func defaultEstimatedPrice(for brandID: BrandID) -> Double {
      defaultValues(for: brandID).estimatedPrice
    }

    static func defaultSize(for brandID: BrandID) -> CanSize {
      defaultValues(for: brandID).size
    }

    var name: String
    // backupID remains the durable identity of this one user tracking record. It is deliberately
    // not replaced by catalogue identity because several records may refer to the same drink.
    var backupID: UUID = UUID()
    // A literal default allows SwiftData to add the required field before didMigrate runs. The
    // migration still verifies every proven legacy can explicitly instead of trusting inference.
    var brandIDRaw: String = "monster-energy"
    var catalogueDrinkIDRaw: String?
    // User-maintained aliases and barcodes are stored on the tracking record, independently from
    // immutable catalogue aliases and verified catalogue barcodes.
    var aliases: [String]?
    var manuallyStoredBarcodes: [String]?
    var status: CanStatus
    var notes: String
    var story: String = ""
    // These switches record whether the physical can includes each optional packaging feature.
    // Defaults preserve existing story behaviour while making texture opt-in for old records.
    var hasStory: Bool = true
    var hasTexture: Bool = false
    var rating: Double
    var tasteRating: Double?
    var canDesignRating: Double?
    var chaosRating: Double?
    var emotionalAttachmentRating: Double?
    @Attribute(.externalStorage) var photoData: Data?
    var photoRevision: UUID = UUID()
    var dateAdded: Date
    var dateBought: Date?
    var dateDrank: Date?
    var customPrice: Double?
    var customCaffeineMilligrams: Int?
    var customTaurineMilligrams: Int?
    var customSugarGrams: Int?
    var customSizeMilliliters: Int?
    var isFavourite: Bool = false
    var shelfNames: [String]?
    var contextTags: [String]?
    var occasionTag: CanOccasion?
    var moodTag: CanMood?
    var occasionTags: [String]?
    var moodTags: [String]?
    var temperature: DrinkTemperature?
    var size: CanSize?
    var buyAgain: BuyAgain?

    @Relationship(deleteRule: .nullify, inverse: \SippedSchemaV3.Tag.flavourCans)
    var flavourTags: [SippedSchemaV3.Tag] = []

    @Relationship(deleteRule: .nullify, inverse: \SippedSchemaV3.Tag.editionCans)
    var editionTags: [SippedSchemaV3.Tag] = []

    @Relationship(deleteRule: .nullify, inverse: \SippedSchemaV3.Tag.specialCans)
    var specialTags: [SippedSchemaV3.Tag] = []

    init(
      name: String = "",
      backupID: UUID = UUID(),
      brandIDRaw: String,
      catalogueDrinkIDRaw: String? = nil,
      aliases: [String]? = nil,
      manuallyStoredBarcodes: [String]? = nil,
      status: CanStatus = .drank,
      buyAgain: BuyAgain? = nil,
      notes: String = "",
      story: String = "",
      hasStory: Bool = true,
      hasTexture: Bool = false,
      rating: Double = 0,
      tasteRating: Double? = nil,
      canDesignRating: Double? = nil,
      chaosRating: Double? = nil,
      emotionalAttachmentRating: Double? = nil,
      photoData: Data? = nil,
      photoRevision: UUID = UUID(),
      dateAdded: Date = .now,
      dateBought: Date? = nil,
      dateDrank: Date? = nil,
      customPrice: Double? = nil,
      customCaffeineMilligrams: Int? = nil,
      customTaurineMilligrams: Int? = nil,
      customSugarGrams: Int? = nil,
      customSizeMilliliters: Int? = nil,
      isFavourite: Bool = false,
      shelfNames: [String] = [],
      contextTags: [String] = [],
      occasionTag: CanOccasion? = nil,
      moodTag: CanMood? = nil,
      occasionTags: [String]? = nil,
      moodTags: [String]? = nil,
      temperature: DrinkTemperature? = nil,
      size: CanSize = .ml500,
      flavourTags: [SippedSchemaV3.Tag] = [],
      editionTags: [SippedSchemaV3.Tag] = [],
      specialTags: [SippedSchemaV3.Tag] = []
    ) {
      self.name = name
      self.backupID = backupID
      self.brandIDRaw = brandIDRaw
      self.catalogueDrinkIDRaw = catalogueDrinkIDRaw
      self.aliases = aliases
      self.manuallyStoredBarcodes = manuallyStoredBarcodes
      self.status = status
      self.buyAgain = buyAgain
      self.notes = notes
      self.story = story
      self.hasStory = hasStory
      self.hasTexture = hasTexture
      self.rating = rating
      self.tasteRating = tasteRating
      self.canDesignRating = canDesignRating
      self.chaosRating = chaosRating
      self.emotionalAttachmentRating = emotionalAttachmentRating
      self.photoData = photoData
      self.photoRevision = photoRevision
      self.dateAdded = dateAdded
      self.dateBought = dateBought
      self.dateDrank = dateDrank
      self.customPrice = customPrice
      self.customCaffeineMilligrams = customCaffeineMilligrams
      self.customTaurineMilligrams = customTaurineMilligrams
      self.customSugarGrams = customSugarGrams
      self.customSizeMilliliters = customSizeMilliliters
      self.isFavourite = isFavourite
      self.shelfNames = shelfNames
      self.contextTags = contextTags
      self.occasionTag = occasionTag
      self.moodTag = moodTag
      self.occasionTags = occasionTags
      self.moodTags = moodTags
      self.temperature = temperature
      self.size = size
      self.flavourTags = flavourTags
      self.editionTags = editionTags
      self.specialTags = specialTags
    }

    // Raw-string identity preserves brands introduced by later app versions or imported backups.
    var resolvedBrandID: BrandID { BrandID(rawValue: brandIDRaw) }

    var catalogueDrinkKey: DrinkKey? {
      guard let catalogueDrinkIDRaw, !catalogueDrinkIDRaw.isEmpty else { return nil }
      return DrinkKey(brandID: resolvedBrandID, catalogueDrinkID: catalogueDrinkIDRaw)
    }

    @discardableResult
    func replacePhotoData(with newPhotoData: Data?) -> Bool {
      guard photoData != newPhotoData else { return false }
      photoData = newPhotoData
      // Rotating the token invalidates thumbnails without hashing large image data on redraw.
      photoRevision = UUID()
      return true
    }

    var estimatedPrice: Double {
      // V3 records resolve fallback cost by their own stable brand instead of sharing Monster's
      // legacy app-wide value.
      customPrice ?? BrandDefaultsStore.values(for: resolvedBrandID).estimatedPrice
    }

    var displaySizeMilliliters: Int {
      customSizeMilliliters ?? (size ?? .ml500).volumeMilliliters
    }

    var displaySizeDescription: String {
      customSizeMilliliters.map { "\($0)ml" } ?? (size ?? .ml500).rawValue
    }

    // Per-record values win, followed by the selected edition and the global fallback.
    var caffeineMilligrams: Int {
      customCaffeineMilligrams
        ?? Self.nutritionEdition(from: editionTags)?.caffeineMilligrams
        ?? SippedSchemaV3.Tag.defaultCaffeineMilligrams
    }

    var taurineMilligrams: Int {
      customTaurineMilligrams
        ?? Self.nutritionEdition(from: editionTags)?.taurineMilligrams
        ?? SippedSchemaV3.Tag.defaultTaurineMilligrams
    }

    var sugarGrams: Int {
      customSugarGrams
        ?? Self.nutritionEdition(from: editionTags)?.sugarGrams
        ?? SippedSchemaV3.Tag.defaultSugarGrams
    }

    static func nutritionEdition(from tags: [SippedSchemaV3.Tag]) -> SippedSchemaV3.Tag? {
      // Relationship ordering is not persistent, so name order makes legacy multiple-edition data deterministic.
      tags.min { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var displayShelfNames: [String] {
      get { shelfNames ?? [] }
      set { shelfNames = newValue }
    }

    var displayContextTags: [String] {
      get { contextTags ?? [] }
      set { contextTags = newValue }
    }

    // The arrays supersede legacy singular values without rewriting them merely by reading.
    var displayOccasionTags: [String] {
      get { Self.uniqueContextValues(occasionTags ?? occasionTag.map { [$0.rawValue] } ?? []) }
      set { occasionTags = Self.uniqueContextValues(newValue) }
    }

    var displayMoodTags: [String] {
      get { Self.uniqueContextValues(moodTags ?? moodTag.map { [$0.rawValue] } ?? []) }
      set { moodTags = Self.uniqueContextValues(newValue) }
    }

    private static func uniqueContextValues(_ values: [String]) -> [String] {
      var seen: Set<String> = []
      return values.compactMap { value in
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return seen.insert(trimmed.localizedLowercase).inserted ? trimmed : nil
      }
    }

    var displaySize: CanSize {
      get { size ?? .ml500 }
      set { size = newValue }
    }

    var displayDateBought: Date? { status == .wishlist ? nil : dateBought ?? dateAdded }

    func normalizeDateBought() {
      if status == .wishlist {
        dateBought = nil
      } else if dateBought == nil {
        dateBought = dateAdded
      }
    }

    var vibeRatings: [Double] {
      [tasteRating, canDesignRating, chaosRating, emotionalAttachmentRating]
        .compactMap { $0 }
        .filter { $0 > 0 }
    }

    var averageCatalogueRating: Double? {
      let ratings = (rating > 0 ? [rating] : []) + vibeRatings
      guard !ratings.isEmpty else { return nil }
      return ratings.reduce(0, +) / Double(ratings.count)
    }

    var averageSillyRating: Double? {
      guard !vibeRatings.isEmpty else { return nil }
      return vibeRatings.reduce(0, +) / Double(vibeRatings.count)
    }

    static func topRatedPrecedes(_ lhs: Can, _ rhs: Can) -> Bool {
      if lhs.rating != rhs.rating { return lhs.rating > rhs.rating }
      return topRatedTieBreakPrecedes(lhs, rhs)
    }

    static func topRatedTieBreakPrecedes(_ lhs: Can, _ rhs: Can) -> Bool {
      let lhsBuyAgainRank = lhs.buyAgain.topRatedTieBreakRank
      let rhsBuyAgainRank = rhs.buyAgain.topRatedTieBreakRank
      if lhsBuyAgainRank != rhsBuyAgainRank { return lhsBuyAgainRank > rhsBuyAgainRank }
      if lhs.isFavourite != rhs.isFavourite { return lhs.isFavourite }

      let lhsSillyAverage = lhs.averageSillyRating ?? 0
      let rhsSillyAverage = rhs.averageSillyRating ?? 0
      if lhsSillyAverage != rhsSillyAverage { return lhsSillyAverage > rhsSillyAverage }

      let nameComparison = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
      if nameComparison != .orderedSame { return nameComparison == .orderedAscending }
      return lhs.dateAdded < rhs.dateAdded
    }

    // Status normalisation is additive so corrections never destroy historical metadata.
    func normalizeForStatus() {
      switch status {
      case .drank:
        if dateBought == nil { dateBought = dateAdded }
        if buyAgain == nil { buyAgain = .unsure }
      case .bought:
        if dateBought == nil { dateBought = dateAdded }
      case .wishlist:
        break
      }
    }

    func transition(to newStatus: CanStatus, recordsDrankNow: Bool = false) {
      status = newStatus
      if newStatus == .drank, recordsDrankNow, dateDrank == nil { dateDrank = .now }
      normalizeForStatus()
    }
  }

  @Model
  final class Tag {
    static let defaultCaffeineMilligrams = 160
    static let defaultTaurineMilligrams = 2000
    static let defaultSugarGrams = 55

    var name: String
    var kind: TagKind
    // nil means the tag is global. Migration assigns only flavour and edition tags to Monster.
    var brandIDRaw: String?
    var caffeineMilligrams: Int?
    var taurineMilligrams: Int?
    var sugarGrams: Int?
    var completionTotal: Int?
    var flavourCans: [SippedSchemaV3.Can] = []
    var editionCans: [SippedSchemaV3.Can] = []
    var specialCans: [SippedSchemaV3.Can] = []

    init(
      name: String,
      kind: TagKind,
      brandIDRaw: String? = nil,
      caffeineMilligrams: Int? = nil,
      taurineMilligrams: Int? = nil,
      sugarGrams: Int? = nil,
      completionTotal: Int? = nil
    ) {
      self.name = name
      self.kind = kind
      self.brandIDRaw = brandIDRaw
      self.caffeineMilligrams = caffeineMilligrams
      self.taurineMilligrams = taurineMilligrams
      self.sugarGrams = sugarGrams
      self.completionTotal = completionTotal
    }

    var resolvedBrandID: BrandID? { brandIDRaw.map(BrandID.init(rawValue:)) }
  }

  @Model
  final class ExpeditionPack {
    @Attribute(.unique) var instanceID: UUID
    var packID: String
    var brandIDRaw: String?
    var packType: ExpeditionPackType
    var title: String
    var countryOrRegion: String?
    var lastUpdated: Date
    var sourceNotes: String
    var customIcon: String?
    var importedAt: Date
    var isActive: Bool

    @Relationship(deleteRule: .cascade, inverse: \SippedSchemaV3.ExpeditionItem.pack)
    var items: [SippedSchemaV3.ExpeditionItem] = []

    init(
      instanceID: UUID = UUID(),
      packID: String,
      brandIDRaw: String? = nil,
      packType: ExpeditionPackType,
      title: String,
      countryOrRegion: String?,
      lastUpdated: Date,
      sourceNotes: String,
      customIcon: String? = nil,
      importedAt: Date = .now,
      isActive: Bool = false,
      items: [SippedSchemaV3.ExpeditionItem] = []
    ) {
      self.instanceID = instanceID
      self.packID = packID
      self.brandIDRaw = brandIDRaw
      self.packType = packType
      self.title = title
      self.countryOrRegion = countryOrRegion
      self.lastUpdated = lastUpdated
      self.sourceNotes = sourceNotes
      self.customIcon = customIcon
      self.importedAt = importedAt
      self.isActive = isActive
      self.items = items
    }

    var resolvedBrandID: BrandID? { brandIDRaw.map(BrandID.init(rawValue:)) }
  }

  @Model
  final class ExpeditionItem {
    @Attribute(.unique) var storageID: UUID
    var itemID: String
    var globalDrinkKey: String
    var brandIDRaw: String?
    var canonicalName: String
    // The display brand remains for V1 document compatibility only; identity uses brandIDRaw.
    var brand: String
    var aliases: [String]
    var availability: String
    var rarity: String
    var priority: Int
    var bestStores: [String]
    var itemNotes: String
    var originalOrder: Int
    var pack: SippedSchemaV3.ExpeditionPack?

    init(
      storageID: UUID = UUID(),
      itemID: String,
      globalDrinkKey: String,
      brandIDRaw: String? = nil,
      canonicalName: String,
      brand: String,
      aliases: [String],
      availability: String,
      rarity: String,
      priority: Int,
      bestStores: [String],
      itemNotes: String,
      originalOrder: Int
    ) {
      self.storageID = storageID
      self.itemID = itemID
      self.globalDrinkKey = globalDrinkKey
      self.brandIDRaw = brandIDRaw
      self.canonicalName = canonicalName
      self.brand = brand
      self.aliases = aliases
      self.availability = availability
      self.rarity = rarity
      self.priority = priority
      self.bestStores = bestStores
      self.itemNotes = itemNotes
      self.originalOrder = originalOrder
    }

    var resolvedBrandID: BrandID? { brandIDRaw.map(BrandID.init(rawValue:)) }
  }

  @Model
  final class GlobalDrinkAssociation {
    @Attribute(.unique) var globalDrinkKey: String
    var brandIDRaw: String?
    var targetDrinkBackupID: UUID?
    var lastKnownDrinkName: String
    var source: GlobalDrinkAssociationSource
    var requiresResolution: Bool
    var updatedAt: Date

    init(
      globalDrinkKey: String,
      brandIDRaw: String? = nil,
      targetDrinkBackupID: UUID?,
      lastKnownDrinkName: String,
      source: GlobalDrinkAssociationSource,
      requiresResolution: Bool = false,
      updatedAt: Date = .now
    ) {
      self.globalDrinkKey = globalDrinkKey
      self.brandIDRaw = brandIDRaw
      self.targetDrinkBackupID = targetDrinkBackupID
      self.lastKnownDrinkName = lastKnownDrinkName
      self.source = source
      self.requiresResolution = requiresResolution
      self.updatedAt = updatedAt
    }

    var resolvedBrandID: BrandID? { brandIDRaw.map(BrandID.init(rawValue:)) }

    // Callers must validate both halves before using an association. Mismatches remain stored for
    // recovery/repair instead of being silently retargeted across brands.
    func hasMatchingBrand(with can: SippedSchemaV3.Can) -> Bool {
      guard targetDrinkBackupID == can.backupID, let resolvedBrandID else { return false }
      guard resolvedBrandID == can.resolvedBrandID else { return false }
      // A well-formed key carries brand provenance too; an explicit association cannot contradict it.
      return LegacyBrandCompatibility.structurallyEncodedBrandID(
        fromGlobalDrinkKey: globalDrinkKey
      ).map { $0 == resolvedBrandID } ?? true
    }
  }
}
