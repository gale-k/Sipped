import Foundation
import SwiftData

@testable import Sipped

// These test-only declarations are a frozen copy of the top-level models from the parent commit.
// They create a store without using the new SippedSchemaV1 model types, proving that #35 can open
// data written by the pre-versioning app rather than merely reopening a store it created itself.
enum LegacyV1FixtureModels {}

extension LegacyV1FixtureModels {
  @Model
  final class Can {
    var name: String
    var backupID: UUID = UUID()
    var status: CanStatus
    var notes: String
    var story: String = ""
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

    @Relationship(deleteRule: .nullify, inverse: \Tag.flavourCans)
    var flavourTags: [Tag] = []
    @Relationship(deleteRule: .nullify, inverse: \Tag.editionCans)
    var editionTags: [Tag] = []
    @Relationship(deleteRule: .nullify, inverse: \Tag.specialCans)
    var specialTags: [Tag] = []

    init(
      name: String,
      backupID: UUID,
      status: CanStatus,
      notes: String,
      rating: Double,
      photoData: Data?,
      dateAdded: Date,
      flavourTags: [Tag]
    ) {
      self.name = name
      self.backupID = backupID
      self.status = status
      self.notes = notes
      self.rating = rating
      self.photoData = photoData
      self.dateAdded = dateAdded
      self.flavourTags = flavourTags
    }
  }
}

extension LegacyV1FixtureModels {
  @Model
  final class Tag {
    var name: String
    var kind: TagKind
    var caffeineMilligrams: Int?
    var taurineMilligrams: Int?
    var sugarGrams: Int?
    var completionTotal: Int?
    var flavourCans: [Can] = []
    var editionCans: [Can] = []
    var specialCans: [Can] = []

    init(name: String, kind: TagKind) {
      self.name = name
      self.kind = kind
    }
  }
}

extension LegacyV1FixtureModels {
  @Model
  final class ExpeditionPack {
    @Attribute(.unique) var instanceID: UUID
    var packID: String
    var packType: ExpeditionPackType
    var title: String
    var countryOrRegion: String?
    var lastUpdated: Date
    var sourceNotes: String
    var customIcon: String?
    var importedAt: Date
    var isActive: Bool

    @Relationship(deleteRule: .cascade, inverse: \ExpeditionItem.pack)
    var items: [ExpeditionItem] = []

    init(
      instanceID: UUID,
      packID: String,
      title: String,
      date: Date,
      items: [ExpeditionItem]
    ) {
      self.instanceID = instanceID
      self.packID = packID
      self.packType = .custom
      self.title = title
      self.lastUpdated = date
      self.sourceNotes = "Legacy fixture"
      self.importedAt = date
      self.isActive = true
      self.items = items
    }
  }
}

extension LegacyV1FixtureModels {
  @Model
  final class ExpeditionItem {
    @Attribute(.unique) var storageID: UUID
    var itemID: String
    var globalDrinkKey: String
    var canonicalName: String
    var brand: String
    var aliases: [String]
    var availability: String
    var rarity: String
    var priority: Int
    var bestStores: [String]
    var itemNotes: String
    var originalOrder: Int
    var pack: ExpeditionPack?

    init(storageID: UUID, globalDrinkKey: String) {
      self.storageID = storageID
      self.itemID = "legacy-item"
      self.globalDrinkKey = globalDrinkKey
      self.canonicalName = "Existing V1 drink"
      self.brand = "Monster Energy"
      self.aliases = ["Legacy"]
      self.availability = "Current"
      self.rarity = "Common"
      self.priority = 5
      self.bestStores = ["Fixture shop"]
      self.itemNotes = "Preserve this item"
      self.originalOrder = 0
    }
  }
}

extension LegacyV1FixtureModels {
  @Model
  final class GlobalDrinkAssociation {
    @Attribute(.unique) var globalDrinkKey: String
    var targetDrinkBackupID: UUID?
    var lastKnownDrinkName: String
    var source: GlobalDrinkAssociationSource
    var requiresResolution: Bool
    var updatedAt: Date

    init(globalDrinkKey: String, backupID: UUID, date: Date) {
      self.globalDrinkKey = globalDrinkKey
      self.targetDrinkBackupID = backupID
      self.lastKnownDrinkName = "Existing V1 drink"
      self.source = .manual
      self.requiresResolution = false
      self.updatedAt = date
    }
  }
}
