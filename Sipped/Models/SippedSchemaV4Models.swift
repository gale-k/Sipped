import Foundation
import SwiftData

// V4 uses scalar raw values for persisted enums and optional relationship storage so the generated
// Core Data model stays within CloudKit's supported attribute and relationship shapes.
extension SippedSchemaV4 {
  @Model
  final class Can {
    // These established keys remain the public preference API used by forms, backups and tests.
    // V4 stores their portable values separately without changing the call sites that read them.
    static let defaultEstimatedPriceKey = "defaultEstimatedPrice"
    static let defaultSizeKey = "defaultCanSize"

    static var defaultEstimatedPrice: Double {
      SippedProcessDefaults.current.object(forKey: defaultEstimatedPriceKey) as? Double ?? 2.0
    }

    static var defaultSize: CanSize {
      let raw =
        SippedProcessDefaults.current.string(forKey: defaultSizeKey)
        ?? CanSize.ml500.rawValue
      return CanSize(rawValue: raw) ?? .ml500
    }

    static func defaultValues(for brandID: BrandID) -> BrandDefaultValues {
      BrandDefaultsStore.values(for: brandID)
    }

    static func defaultEstimatedPrice(for brandID: BrandID) -> Double {
      defaultValues(for: brandID).estimatedPrice
    }

    static func defaultSize(for brandID: BrandID) -> CanSize {
      defaultValues(for: brandID).size
    }

    // The setter is private because sync identity is assigned exactly once. It is deliberately
    // independent from backupID, which can legitimately be shared by separate tracking records.
    private(set) var syncID: UUID = UUID()
    var backupID: UUID = UUID()
    var createdAt: Date = Foundation.Date.now
    var updatedAt: Date = Foundation.Date.now
    var revision: Int64 = 0

    var name: String = ""
    var brandIDRaw: String = ""
    var catalogueDrinkIDRaw: String?
    var aliases: [String]?
    var manuallyStoredBarcodes: [String]?
    var statusRaw: String = "Drank"
    var notes: String = ""
    var story: String = ""
    var hasStory: Bool = true
    var hasTexture: Bool = false
    var rating: Double = 0
    var tasteRating: Double?
    var canDesignRating: Double?
    var chaosRating: Double?
    var emotionalAttachmentRating: Double?
    @Attribute(.externalStorage) var photoData: Data?
    var photoRevision: UUID = UUID()
    var dateAdded: Date = Foundation.Date.now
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
    var occasionTagRaw: String?
    var moodTagRaw: String?
    var occasionTags: [String]?
    var moodTags: [String]?
    var temperatureRaw: String?
    var sizeRaw: String?
    var buyAgainRaw: String?

    // CloudKit can deliver either side of a relationship first. The stored relationships are
    // therefore optional; the computed accessors keep future UI code nil-safe and convenient.
    @Relationship(deleteRule: .nullify, inverse: \SippedSchemaV4.Tag.flavourCanRecords)
    var flavourTagRecords: [SippedSchemaV4.Tag]?

    @Relationship(deleteRule: .nullify, inverse: \SippedSchemaV4.Tag.editionCanRecords)
    var editionTagRecords: [SippedSchemaV4.Tag]?

    @Relationship(deleteRule: .nullify, inverse: \SippedSchemaV4.Tag.specialCanRecords)
    var specialTagRecords: [SippedSchemaV4.Tag]?

    var associationRecords: [SippedSchemaV4.GlobalDrinkAssociation]?

    init(
      syncID: UUID = UUID(),
      backupID: UUID = UUID(),
      createdAt: Date = .now,
      updatedAt: Date = .now,
      revision: Int64 = 0,
      name: String = "",
      brandIDRaw: String = "",
      catalogueDrinkIDRaw: String? = nil,
      aliases: [String]? = nil,
      manuallyStoredBarcodes: [String]? = nil,
      statusRaw: String = CanStatus.drank.rawValue,
      status: CanStatus? = nil,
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
      shelfNames: [String]? = nil,
      contextTags: [String]? = nil,
      occasionTagRaw: String? = nil,
      occasionTag: CanOccasion? = nil,
      moodTagRaw: String? = nil,
      moodTag: CanMood? = nil,
      occasionTags: [String]? = nil,
      moodTags: [String]? = nil,
      temperatureRaw: String? = nil,
      temperature: DrinkTemperature? = nil,
      sizeRaw: String? = nil,
      size: CanSize? = nil,
      buyAgainRaw: String? = nil,
      buyAgain: BuyAgain? = nil,
      flavourTagRecords: [SippedSchemaV4.Tag]? = nil,
      flavourTags: [SippedSchemaV4.Tag]? = nil,
      editionTagRecords: [SippedSchemaV4.Tag]? = nil,
      editionTags: [SippedSchemaV4.Tag]? = nil,
      specialTagRecords: [SippedSchemaV4.Tag]? = nil,
      specialTags: [SippedSchemaV4.Tag]? = nil
    ) {
      self.syncID = syncID
      self.backupID = backupID
      self.createdAt = createdAt
      self.updatedAt = updatedAt
      self.revision = revision
      self.name = name
      self.brandIDRaw = brandIDRaw
      self.catalogueDrinkIDRaw = catalogueDrinkIDRaw
      self.aliases = aliases
      self.manuallyStoredBarcodes = manuallyStoredBarcodes
      self.statusRaw = status?.rawValue ?? statusRaw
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
      self.occasionTagRaw = occasionTag?.rawValue ?? occasionTagRaw
      self.moodTagRaw = moodTag?.rawValue ?? moodTagRaw
      self.occasionTags = occasionTags
      self.moodTags = moodTags
      self.temperatureRaw = temperature?.rawValue ?? temperatureRaw
      self.sizeRaw = size?.rawValue ?? sizeRaw
      self.buyAgainRaw = buyAgain?.rawValue ?? buyAgainRaw
      self.flavourTagRecords = flavourTags ?? flavourTagRecords
      self.editionTagRecords = editionTags ?? editionTagRecords
      self.specialTagRecords = specialTags ?? specialTagRecords
    }

    // Preserve the established feature/test construction order while the designated V4 migration
    // initializer keeps sync metadata first. Both routes create the same CloudKit-safe model.
    convenience init(
      syncID: UUID = UUID(),
      name: String = "",
      backupID: UUID = UUID(),
      createdAt: Date? = nil,
      updatedAt: Date? = nil,
      revision: Int64 = 0,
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
      flavourTags: [SippedSchemaV4.Tag] = [],
      editionTags: [SippedSchemaV4.Tag] = [],
      specialTags: [SippedSchemaV4.Tag] = []
    ) {
      self.init(
        syncID: syncID,
        backupID: backupID,
        createdAt: createdAt ?? dateAdded,
        updatedAt: updatedAt ?? dateAdded,
        revision: revision,
        name: name,
        brandIDRaw: brandIDRaw,
        catalogueDrinkIDRaw: catalogueDrinkIDRaw,
        aliases: aliases,
        manuallyStoredBarcodes: manuallyStoredBarcodes,
        status: status,
        notes: notes,
        story: story,
        hasStory: hasStory,
        hasTexture: hasTexture,
        rating: rating,
        tasteRating: tasteRating,
        canDesignRating: canDesignRating,
        chaosRating: chaosRating,
        emotionalAttachmentRating: emotionalAttachmentRating,
        photoData: photoData,
        photoRevision: photoRevision,
        dateAdded: dateAdded,
        dateBought: dateBought,
        dateDrank: dateDrank,
        customPrice: customPrice,
        customCaffeineMilligrams: customCaffeineMilligrams,
        customTaurineMilligrams: customTaurineMilligrams,
        customSugarGrams: customSugarGrams,
        customSizeMilliliters: customSizeMilliliters,
        isFavourite: isFavourite,
        shelfNames: shelfNames,
        contextTags: contextTags,
        occasionTag: occasionTag,
        moodTag: moodTag,
        occasionTags: occasionTags,
        moodTags: moodTags,
        temperature: temperature,
        size: size,
        buyAgain: buyAgain,
        flavourTags: flavourTags,
        editionTags: editionTags,
        specialTags: specialTags
      )
    }

    var status: CanStatus {
      get { CanStatus(rawValue: statusRaw) ?? .drank }
      set { statusRaw = newValue.rawValue }
    }

    var occasionTag: CanOccasion? {
      get { occasionTagRaw.flatMap(CanOccasion.init(rawValue:)) }
      set { occasionTagRaw = newValue?.rawValue }
    }

    var moodTag: CanMood? {
      get { moodTagRaw.flatMap(CanMood.init(rawValue:)) }
      set { moodTagRaw = newValue?.rawValue }
    }

    var temperature: DrinkTemperature? {
      get { temperatureRaw.flatMap(DrinkTemperature.init(rawValue:)) }
      set { temperatureRaw = newValue?.rawValue }
    }

    var size: CanSize? {
      get { sizeRaw.flatMap(CanSize.init(rawValue:)) }
      set { sizeRaw = newValue?.rawValue }
    }

    var buyAgain: BuyAgain? {
      get { buyAgainRaw.flatMap(BuyAgain.init(rawValue:)) }
      set { buyAgainRaw = newValue?.rawValue }
    }

    var flavourTags: [SippedSchemaV4.Tag] {
      get { flavourTagRecords ?? [] }
      set { flavourTagRecords = newValue }
    }

    var editionTags: [SippedSchemaV4.Tag] {
      get { editionTagRecords ?? [] }
      set { editionTagRecords = newValue }
    }

    var specialTags: [SippedSchemaV4.Tag] {
      get { specialTagRecords ?? [] }
      set { specialTagRecords = newValue }
    }

    var globalDrinkAssociations: [SippedSchemaV4.GlobalDrinkAssociation] {
      associationRecords ?? []
    }

    var resolvedBrandID: BrandID { BrandID(rawValue: brandIDRaw) }

    var catalogueDrinkKey: DrinkKey? {
      guard let catalogueDrinkIDRaw, !catalogueDrinkIDRaw.isEmpty else { return nil }
      return DrinkKey(brandID: resolvedBrandID, catalogueDrinkID: catalogueDrinkIDRaw)
    }

    @discardableResult
    func replacePhotoData(with newPhotoData: Data?) -> Bool {
      guard photoData != newPhotoData else { return false }
      photoData = newPhotoData
      photoRevision = UUID()
      recordMutation()
      return true
    }

    var estimatedPrice: Double {
      customPrice ?? BrandDefaultsStore.values(for: resolvedBrandID).estimatedPrice
    }

    var displaySizeMilliliters: Int {
      customSizeMilliliters ?? (size ?? .ml500).volumeMilliliters
    }

    var displaySizeDescription: String {
      customSizeMilliliters.map { "\($0)ml" } ?? (size ?? .ml500).rawValue
    }

    var caffeineMilligrams: Int {
      customCaffeineMilligrams
        ?? Self.nutritionEdition(from: editionTags)?.caffeineMilligrams
        ?? SippedSchemaV4.Tag.defaultCaffeineMilligrams
    }

    var taurineMilligrams: Int {
      customTaurineMilligrams
        ?? Self.nutritionEdition(from: editionTags)?.taurineMilligrams
        ?? SippedSchemaV4.Tag.defaultTaurineMilligrams
    }

    var sugarGrams: Int {
      customSugarGrams
        ?? Self.nutritionEdition(from: editionTags)?.sugarGrams
        ?? SippedSchemaV4.Tag.defaultSugarGrams
    }

    static func nutritionEdition(
      from tags: [SippedSchemaV4.Tag]
    ) -> SippedSchemaV4.Tag? {
      // CloudKit relationship order is not stable, so name order keeps nutrition deterministic.
      tags.min {
        $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
      }
    }

    var displayShelfNames: [String] {
      get { shelfNames ?? [] }
      set { shelfNames = newValue }
    }

    var displayContextTags: [String] {
      get { contextTags ?? [] }
      set { contextTags = newValue }
    }

    var displayOccasionTags: [String] {
      get {
        Self.uniqueContextValues(
          occasionTags ?? occasionTag.map { [$0.rawValue] } ?? []
        )
      }
      set { occasionTags = Self.uniqueContextValues(newValue) }
    }

    var displayMoodTags: [String] {
      get {
        Self.uniqueContextValues(
          moodTags ?? moodTag.map { [$0.rawValue] } ?? []
        )
      }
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

    var displayDateBought: Date? {
      status == .wishlist ? nil : dateBought ?? dateAdded
    }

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
      if lhsBuyAgainRank != rhsBuyAgainRank {
        return lhsBuyAgainRank > rhsBuyAgainRank
      }
      if lhs.isFavourite != rhs.isFavourite { return lhs.isFavourite }

      let lhsSillyAverage = lhs.averageSillyRating ?? 0
      let rhsSillyAverage = rhs.averageSillyRating ?? 0
      if lhsSillyAverage != rhsSillyAverage {
        return lhsSillyAverage > rhsSillyAverage
      }

      let nameComparison = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
      if nameComparison != .orderedSame {
        return nameComparison == .orderedAscending
      }
      return lhs.dateAdded < rhs.dateAdded
    }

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
      if newStatus == .drank, recordsDrankNow, dateDrank == nil {
        dateDrank = .now
      }
      normalizeForStatus()
      recordMutation()
    }

    // Local and remote writers call this only for meaningful user changes. Reconciliation can
    // therefore rank otherwise duplicate records without changing immutable sync identity.
    func recordMutation(at date: Date = .now) {
      revision += 1
      updatedAt = date
    }
  }

  @Model
  final class Tag {
    static let defaultCaffeineMilligrams = 160
    static let defaultTaurineMilligrams = 2000
    static let defaultSugarGrams = 55

    private(set) var syncID: UUID = UUID()
    var createdAt: Date = Foundation.Date.now
    var updatedAt: Date = Foundation.Date.now
    var revision: Int64 = 0

    var name: String = ""
    var kindRaw: String = ""
    var brandIDRaw: String?
    var caffeineMilligrams: Int?
    var taurineMilligrams: Int?
    var sugarGrams: Int?
    var completionTotal: Int?
    var flavourCanRecords: [SippedSchemaV4.Can]?
    var editionCanRecords: [SippedSchemaV4.Can]?
    var specialCanRecords: [SippedSchemaV4.Can]?

    init(
      syncID: UUID = UUID(),
      createdAt: Date = .now,
      updatedAt: Date = .now,
      revision: Int64 = 0,
      name: String = "",
      kindRaw: String = "",
      kind: TagKind? = nil,
      brandIDRaw: String? = nil,
      caffeineMilligrams: Int? = nil,
      taurineMilligrams: Int? = nil,
      sugarGrams: Int? = nil,
      completionTotal: Int? = nil
    ) {
      self.syncID = syncID
      self.createdAt = createdAt
      self.updatedAt = updatedAt
      self.revision = revision
      self.name = name
      self.kindRaw = kind?.rawValue ?? kindRaw
      self.brandIDRaw = brandIDRaw
      self.caffeineMilligrams = caffeineMilligrams
      self.taurineMilligrams = taurineMilligrams
      self.sugarGrams = sugarGrams
      self.completionTotal = completionTotal
    }

    var kind: TagKind {
      get { TagKind(rawValue: kindRaw) ?? .flavour }
      set { kindRaw = newValue.rawValue }
    }

    var flavourCans: [SippedSchemaV4.Can] {
      get { flavourCanRecords ?? [] }
      set { flavourCanRecords = newValue }
    }

    var editionCans: [SippedSchemaV4.Can] {
      get { editionCanRecords ?? [] }
      set { editionCanRecords = newValue }
    }

    var specialCans: [SippedSchemaV4.Can] {
      get { specialCanRecords ?? [] }
      set { specialCanRecords = newValue }
    }

    var reconciliationKey: String {
      SippedV4IdentityCanonicalizer.tagKey(
        kindRaw: kindRaw,
        // Special tags are globally scoped even if malformed legacy data contains a brand.
        brandIDRaw: kind == .special ? nil : brandIDRaw,
        name: name
      )
    }

    var resolvedBrandID: BrandID? { brandIDRaw.map(BrandID.init(rawValue:)) }

    func recordMutation(at date: Date = .now) {
      revision += 1
      updatedAt = date
    }
  }

  @Model
  final class ExpeditionPack {
    // V3's app-owned instanceID becomes the V4 syncID. packID is not a uniqueness key because the
    // product intentionally allows several installed copies of the same public expedition.
    private(set) var syncID: UUID = UUID()
    var createdAt: Date = Foundation.Date.now
    var updatedAt: Date = Foundation.Date.now
    var revision: Int64 = 0

    var packID: String = ""
    var brandIDRaw: String?
    var packTypeRaw: String = ""
    var title: String = ""
    var countryOrRegion: String?
    var lastUpdated: Date = Foundation.Date.now
    var sourceNotes: String = ""
    var customIcon: String?
    var importedAt: Date = Foundation.Date.now
    var isActive: Bool = false

    @Relationship(deleteRule: .cascade, inverse: \SippedSchemaV4.ExpeditionItem.packRecord)
    var itemRecords: [SippedSchemaV4.ExpeditionItem]?

    init(
      syncID: UUID = UUID(),
      createdAt: Date = .now,
      updatedAt: Date = .now,
      revision: Int64 = 0,
      instanceID: UUID? = nil,
      packID: String = "",
      brandIDRaw: String? = nil,
      packTypeRaw: String = "",
      packType: ExpeditionPackType? = nil,
      title: String = "",
      countryOrRegion: String? = nil,
      lastUpdated: Date = .now,
      sourceNotes: String = "",
      customIcon: String? = nil,
      importedAt: Date = .now,
      isActive: Bool = false,
      itemRecords: [SippedSchemaV4.ExpeditionItem]? = nil,
      items: [SippedSchemaV4.ExpeditionItem]? = nil
    ) {
      self.syncID = instanceID ?? syncID
      self.createdAt = createdAt
      self.updatedAt = updatedAt
      self.revision = revision
      self.packID = packID
      self.brandIDRaw = brandIDRaw
      self.packTypeRaw = packType?.rawValue ?? packTypeRaw
      self.title = title
      self.countryOrRegion = countryOrRegion
      self.lastUpdated = lastUpdated
      self.sourceNotes = sourceNotes
      self.customIcon = customIcon
      self.importedAt = importedAt
      self.isActive = isActive
      self.itemRecords = items ?? itemRecords
    }

    var instanceID: UUID { syncID }

    var packType: ExpeditionPackType {
      get { ExpeditionPackType(rawValue: packTypeRaw) ?? .custom }
      set { packTypeRaw = newValue.rawValue }
    }

    var items: [SippedSchemaV4.ExpeditionItem] {
      get { itemRecords ?? [] }
      set { itemRecords = newValue }
    }

    var reconciliationKey: String { syncID.uuidString.lowercased() }
    var activeSelectionKey: String? {
      brandIDRaw.map(SippedV4IdentityCanonicalizer.trimmed)
    }
    var resolvedBrandID: BrandID? { brandIDRaw.map(BrandID.init(rawValue:)) }

    func recordMutation(at date: Date = .now) {
      revision += 1
      updatedAt = date
    }
  }

  @Model
  final class ExpeditionItem {
    // V3's storageID becomes the V4 syncID. itemID is unique only inside a known pack and cannot
    // safely collapse orphaned records whose relationship has not hydrated yet.
    private(set) var syncID: UUID = UUID()
    var createdAt: Date = Foundation.Date.now
    var updatedAt: Date = Foundation.Date.now
    var revision: Int64 = 0

    var itemID: String = ""
    var globalDrinkKey: String = ""
    var brandIDRaw: String?
    var canonicalName: String = ""
    var brand: String = ""
    var aliasValues: [String]?
    var availability: String = ""
    var rarity: String = ""
    var priority: Int = 0
    var bestStoreValues: [String]?
    var itemNotes: String = ""
    var originalOrder: Int = 0
    var packRecord: SippedSchemaV4.ExpeditionPack?

    init(
      syncID: UUID = UUID(),
      createdAt: Date = .now,
      updatedAt: Date = .now,
      revision: Int64 = 0,
      itemID: String = "",
      storageID: UUID? = nil,
      globalDrinkKey: String = "",
      brandIDRaw: String? = nil,
      canonicalName: String = "",
      brand: String = "",
      aliasValues: [String]? = nil,
      aliases: [String]? = nil,
      availability: String = "",
      rarity: String = "",
      priority: Int = 0,
      bestStoreValues: [String]? = nil,
      bestStores: [String]? = nil,
      itemNotes: String = "",
      originalOrder: Int = 0,
      packRecord: SippedSchemaV4.ExpeditionPack? = nil,
      pack: SippedSchemaV4.ExpeditionPack? = nil
    ) {
      self.syncID = storageID ?? syncID
      self.createdAt = createdAt
      self.updatedAt = updatedAt
      self.revision = revision
      self.itemID = itemID
      self.globalDrinkKey = globalDrinkKey
      self.brandIDRaw = brandIDRaw
      self.canonicalName = canonicalName
      self.brand = brand
      self.aliasValues = aliases ?? aliasValues
      self.availability = availability
      self.rarity = rarity
      self.priority = priority
      self.bestStoreValues = bestStores ?? bestStoreValues
      self.itemNotes = itemNotes
      self.originalOrder = originalOrder
      self.packRecord = pack ?? packRecord
    }

    // V3 feature code placed storageID before itemID. Retaining that source-compatible initializer
    // avoids broad call-site rewrites while mapping the same app-owned UUID into V4 syncID.
    convenience init(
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
      self.init(
        syncID: storageID,
        itemID: itemID,
        globalDrinkKey: globalDrinkKey,
        brandIDRaw: brandIDRaw,
        canonicalName: canonicalName,
        brand: brand,
        aliases: aliases,
        availability: availability,
        rarity: rarity,
        priority: priority,
        bestStores: bestStores,
        itemNotes: itemNotes,
        originalOrder: originalOrder
      )
    }

    var storageID: UUID { syncID }

    var aliases: [String] {
      get { aliasValues ?? [] }
      set { aliasValues = newValue }
    }

    var bestStores: [String] {
      get { bestStoreValues ?? [] }
      set { bestStoreValues = newValue }
    }

    var pack: SippedSchemaV4.ExpeditionPack? {
      get { packRecord }
      set { packRecord = newValue }
    }

    var reconciliationKey: String {
      guard let packRecord else { return "sync|\(syncID.uuidString.lowercased())" }
      return SippedV4IdentityCanonicalizer.joinedExactKey([
        "pack",
        packRecord.syncID.uuidString,
        itemID,
      ])
    }

    var resolvedBrandID: BrandID? { brandIDRaw.map(BrandID.init(rawValue:)) }

    func recordMutation(at date: Date = .now) {
      revision += 1
      updatedAt = date
    }
  }

  @Model
  final class GlobalDrinkAssociation {
    private(set) var syncID: UUID = UUID()
    var createdAt: Date = Foundation.Date.now
    var updatedAt: Date = Foundation.Date.now
    var revision: Int64 = 0

    var globalDrinkKey: String = ""
    var brandIDRaw: String?
    // The legacy backup ID remains recoverable, but V4 targets the immutable can sync ID and an
    // optional relationship so two cans sharing one backupID cannot be silently collapsed.
    var targetDrinkBackupID: UUID?
    var targetCanSyncID: UUID?
    var lastKnownDrinkName: String = ""
    var sourceRaw: String = "automatic"
    var requiresResolution: Bool = true

    @Relationship(deleteRule: .nullify, inverse: \SippedSchemaV4.Can.associationRecords)
    var targetCanRecord: SippedSchemaV4.Can?

    init(
      syncID: UUID = UUID(),
      createdAt: Date = .now,
      updatedAt: Date = .now,
      revision: Int64 = 0,
      globalDrinkKey: String = "",
      brandIDRaw: String? = nil,
      targetDrinkBackupID: UUID? = nil,
      targetCanSyncID: UUID? = nil,
      lastKnownDrinkName: String = "",
      sourceRaw: String = GlobalDrinkAssociationSource.automatic.rawValue,
      source: GlobalDrinkAssociationSource? = nil,
      // A newly hydrated row stays unresolved until both its stable target ID and relationship
      // arrive. Feature code must opt into a resolved state only when it has a proven target.
      requiresResolution: Bool = true,
      targetCanRecord: SippedSchemaV4.Can? = nil,
      targetCan: SippedSchemaV4.Can? = nil
    ) {
      self.syncID = syncID
      self.createdAt = createdAt
      self.updatedAt = updatedAt
      self.revision = revision
      self.globalDrinkKey = globalDrinkKey
      self.brandIDRaw = brandIDRaw
      self.targetDrinkBackupID = targetDrinkBackupID ?? targetCan?.backupID
      self.targetCanSyncID = targetCan?.syncID ?? targetCanSyncID
      self.lastKnownDrinkName = lastKnownDrinkName
      self.sourceRaw = source?.rawValue ?? sourceRaw
      self.requiresResolution = requiresResolution
      self.targetCanRecord = targetCan ?? targetCanRecord
    }

    var source: GlobalDrinkAssociationSource {
      get { GlobalDrinkAssociationSource(rawValue: sourceRaw) ?? .automatic }
      set { sourceRaw = newValue.rawValue }
    }

    var targetCan: SippedSchemaV4.Can? {
      get { targetCanRecord }
      set {
        targetCanRecord = newValue
        targetCanSyncID = newValue?.syncID
      }
    }

    var reconciliationKey: String {
      SippedV4IdentityCanonicalizer.trimmed(globalDrinkKey)
    }

    var resolvedBrandID: BrandID? { brandIDRaw.map(BrandID.init(rawValue:)) }

    // Both the backup identity and explicit brand provenance must match before feature code treats
    // an association as a usable link. A partial CloudKit relationship remains unresolved.
    func hasMatchingBrand(with can: SippedSchemaV4.Can) -> Bool {
      guard !requiresResolution,
        targetCanSyncID == can.syncID,
        targetCanRecord?.syncID == can.syncID,
        targetDrinkBackupID == can.backupID,
        let resolvedBrandID
      else { return false }
      guard resolvedBrandID == can.resolvedBrandID else { return false }
      return LegacyBrandCompatibility.structurallyEncodedBrandID(
        fromGlobalDrinkKey: globalDrinkKey
      ).map { $0 == resolvedBrandID } ?? true
    }

    func recordMutation(at date: Date = .now) {
      revision += 1
      updatedAt = date
    }
  }

  // This record contains only the portable portion of BrandPreference. Device navigation and
  // startup state remain in the explicitly local preferences document and never enter CloudKit.
  @Model
  final class PortableBrandPreference {
    private(set) var syncID: UUID = UUID()
    var createdAt: Date = Foundation.Date.now
    var updatedAt: Date = Foundation.Date.now
    var revision: Int64 = 0

    var brandIDRaw: String = ""
    var isEnabled: Bool = false
    var isVisibleInFridge: Bool = false
    var logicalOrder: Int = 0
    var selectedThemeRawID: String?
    var selectedCanDesignRawID: String?
    var selectedCanDesignSecondaryColourRawID: String?
    var showsCanTexture: Bool?
    var showsStories: Bool?
    var displayName: String?
    var colourHex: String?
    var symbolName: String?
    var customEmoji: String?
    var brandDescription: String?
    var defaultShelfStyleRaw: String?

    init(
      syncID: UUID = UUID(),
      createdAt: Date = .now,
      updatedAt: Date = .now,
      revision: Int64 = 0,
      brandIDRaw: String = "",
      isEnabled: Bool = false,
      isVisibleInFridge: Bool = false,
      logicalOrder: Int = 0,
      selectedThemeRawID: String? = nil,
      selectedCanDesignRawID: String? = nil,
      selectedCanDesignSecondaryColourRawID: String? = nil,
      showsCanTexture: Bool? = nil,
      showsStories: Bool? = nil,
      displayName: String? = nil,
      colourHex: String? = nil,
      symbolName: String? = nil,
      customEmoji: String? = nil,
      brandDescription: String? = nil,
      defaultShelfStyleRaw: String? = nil
    ) {
      self.syncID = syncID
      self.createdAt = createdAt
      self.updatedAt = updatedAt
      self.revision = revision
      self.brandIDRaw = brandIDRaw
      self.isEnabled = isEnabled
      self.isVisibleInFridge = isVisibleInFridge
      self.logicalOrder = logicalOrder
      self.selectedThemeRawID = selectedThemeRawID
      self.selectedCanDesignRawID = selectedCanDesignRawID
      self.selectedCanDesignSecondaryColourRawID = selectedCanDesignSecondaryColourRawID
      self.showsCanTexture = showsCanTexture
      self.showsStories = showsStories
      self.displayName = displayName
      self.colourHex = colourHex
      self.symbolName = symbolName
      self.customEmoji = customEmoji
      self.brandDescription = brandDescription
      self.defaultShelfStyleRaw = defaultShelfStyleRaw
    }

    var reconciliationKey: String {
      SippedV4IdentityCanonicalizer.trimmed(brandIDRaw)
    }

    func recordMutation(at date: Date = .now) {
      revision += 1
      updatedAt = date
    }
  }

  // Each long-term scalar or small versioned payload receives its own record. A theme edit therefore
  // cannot overwrite collection, Home Base, context-catalogue or per-brand default preferences.
  @Model
  final class PortableAppPreference {
    private(set) var syncID: UUID = UUID()
    var createdAt: Date = Foundation.Date.now
    var updatedAt: Date = Foundation.Date.now
    var revision: Int64 = 0

    var keyRaw: String = ""
    // Nil means the field has not hydrated yet; an encoded value document represents every valid
    // value, including false, zero, an empty string or intentionally empty binary document.
    var valueData: Data?

    init(
      syncID: UUID = UUID(),
      createdAt: Date = .now,
      updatedAt: Date = .now,
      revision: Int64 = 0,
      keyRaw: String = "",
      valueData: Data? = nil
    ) {
      self.syncID = syncID
      self.createdAt = createdAt
      self.updatedAt = updatedAt
      self.revision = revision
      self.keyRaw = keyRaw
      self.valueData = valueData
    }

    var reconciliationKey: String {
      SippedV4IdentityCanonicalizer.trimmed(keyRaw)
    }

    func decodedValue() throws -> PortablePreferenceValueDocument? {
      guard let valueData else { return nil }
      return try PortablePreferenceValueDocument.decode(valueData)
    }

    func setValue(
      _ value: PortablePreferenceValueDocument,
      at date: Date = .now
    ) throws {
      // Verify the complete payload before changing mutation metadata so a failed edit is atomic.
      valueData = try value.encoded()
      revision += 1
      updatedAt = date
    }
  }

  // The logical placements remain one versioned payload. Treating a reorder as one field update
  // prevents asynchronous per-placement records from manufacturing an invalid hybrid layout.
  @Model
  final class FridgeLayout {
    private(set) var syncID: UUID = UUID()
    var createdAt: Date = Foundation.Date.now
    var updatedAt: Date = Foundation.Date.now
    var revision: Int64 = 0

    var roleRaw: String = "primary"
    var formatVersion: Int = 1
    var layoutVersion: Int = 1
    var placementsData: Data?

    init(
      syncID: UUID = UUID(),
      createdAt: Date = .now,
      updatedAt: Date = .now,
      revision: Int64 = 0,
      roleRaw: String = "primary",
      formatVersion: Int = FridgeLayoutDocument.currentFormatVersion,
      layoutVersion: Int = FridgeLayoutDocument.currentLayoutVersion,
      placementsData: Data? = nil
    ) {
      self.syncID = syncID
      self.createdAt = createdAt
      self.updatedAt = updatedAt
      self.revision = revision
      self.roleRaw = roleRaw
      self.formatVersion = formatVersion
      self.layoutVersion = layoutVersion
      self.placementsData = placementsData
    }

    var reconciliationKey: String {
      SippedV4IdentityCanonicalizer.trimmed(roleRaw)
    }

    func decodedDocument() throws -> FridgeLayoutDocument? {
      // A nil payload means that the CloudKit asset/field has not arrived, not an intentional
      // empty layout. Returning nil preserves that loading state for every future caller.
      guard let placementsData else { return nil }
      let decoded = try JSONDecoder().decode([FridgePlacement].self, from: placementsData)
      // Reading through the model never presents a corrupt or unsupported payload as valid state.
      return try FridgeLayoutDocument(
        formatVersion: formatVersion,
        layoutVersion: layoutVersion,
        placements: decoded
      ).validated()
    }

    func setPlacements(_ placements: [FridgePlacement], at date: Date = .now) throws {
      // Validate before encoding or mutating metadata. A rejected edit therefore leaves the
      // previous payload, revision and timestamp intact for recovery or a later remote repair.
      let validated = try FridgeLayoutDocument(
        formatVersion: formatVersion,
        layoutVersion: layoutVersion,
        placements: placements
      ).validated()
      // Sorted keys make identical logical layouts byte-for-byte stable for migration verification.
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.sortedKeys]
      placementsData = try encoder.encode(validated.placements)
      revision += 1
      updatedAt = date
    }
  }
}

// Reconciliation keys must be stable across device locale changes. They are not display values and
// must never be used to rewrite the user's original spelling or punctuation.
nonisolated enum SippedV4IdentityCanonicalizer {
  // Opaque identifiers retain their spelling and internal whitespace. Trimming only the edges
  // prevents accidental identity changes for values that another system owns.
  static func trimmed(_ value: String) -> String {
    value.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  // Tag names are the one documented case-insensitive identity component. POSIX lowercasing
  // avoids a device locale changing the generated reconciliation key.
  static func caseInsensitiveComponent(_ value: String) -> String {
    trimmed(value).lowercased(with: Locale(identifier: "en_US_POSIX"))
  }

  static func tagKey(kindRaw: String, brandIDRaw: String?, name: String) -> String {
    // Scope is explicitly tagged, so a real brand named "global" cannot collide with nil scope.
    // Length-prefixing makes the tuple injective even when imported values contain separators.
    lengthPrefixed([
      "kind",
      caseInsensitiveComponent(kindRaw),
      "scope",
      brandIDRaw == nil ? "global" : "brand",
      brandIDRaw.map(trimmed) ?? "",
      "name",
      caseInsensitiveComponent(name),
    ])
  }

  static func joinedExactKey(_ values: [String]) -> String {
    lengthPrefixed(values.map(trimmed))
  }

  private static func lengthPrefixed(_ values: [String]) -> String {
    values.map { value in
      "\(value.utf8.count)#\(value)"
    }.joined()
  }
}
