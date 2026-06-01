import Foundation
import SwiftData

@Model
final class Can {
    static let defaultEstimatedPriceKey = "defaultEstimatedPrice"
    static let defaultSizeKey = "defaultCanSize"

    static var defaultEstimatedPrice: Double {
        UserDefaults.standard.object(forKey: defaultEstimatedPriceKey) as? Double ?? 2.0
    }

    static var defaultSize: CanSize {
        let raw = UserDefaults.standard.string(forKey: defaultSizeKey) ?? CanSize.ml500.rawValue
        return CanSize(rawValue: raw) ?? .ml500
    }

    var name: String
    var status: CanStatus
    var notes: String
    var rating: Double
    var tasteRating: Double?
    var canDesignRating: Double?
    var chaosRating: Double?
    var emotionalAttachmentRating: Double?
    @Attribute(.externalStorage) var photoData: Data?
    var dateAdded: Date
    var dateBought: Date?
    var dateDrank: Date?
    var customPrice: Double?
    var customSugarGrams: Int?
    var shelfNames: [String]?
    var contextTags: [String]?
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
        name: String = "",
        status: CanStatus = .drank,
        buyAgain: BuyAgain? = nil,
        notes: String = "",
        rating: Double = 0,
        tasteRating: Double? = nil,
        canDesignRating: Double? = nil,
        chaosRating: Double? = nil,
        emotionalAttachmentRating: Double? = nil,
        photoData: Data? = nil,
        dateAdded: Date = .now,
        dateBought: Date? = nil,
        dateDrank: Date? = nil,
        customPrice: Double? = nil,
        customSugarGrams: Int? = nil,
        shelfNames: [String] = [],
        contextTags: [String] = [],
        temperature: DrinkTemperature? = nil,
        size: CanSize = .ml500,
        flavourTags: [Tag] = [],
        editionTags: [Tag] = [],
        specialTags: [Tag] = []
    ) {
        self.name = name
        self.status = status
        self.buyAgain = buyAgain
        self.notes = notes
        self.rating = rating
        self.tasteRating = tasteRating
        self.canDesignRating = canDesignRating
        self.chaosRating = chaosRating
        self.emotionalAttachmentRating = emotionalAttachmentRating
        self.photoData = photoData
        self.dateAdded = dateAdded
        self.dateBought = dateBought
        self.dateDrank = dateDrank
        self.customPrice = customPrice
        self.customSugarGrams = customSugarGrams
        self.shelfNames = shelfNames
        self.contextTags = contextTags
        self.temperature = temperature
        self.size = size
        self.flavourTags = flavourTags
        self.editionTags = editionTags
        self.specialTags = specialTags
    }

    var estimatedPrice: Double {
        customPrice ?? Self.defaultEstimatedPrice
    }

    var displayShelfNames: [String] {
        get { shelfNames ?? [] }
        set { shelfNames = newValue }
    }

    var displayContextTags: [String] {
        get { contextTags ?? [] }
        set { contextTags = newValue }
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

    func clearRatings() {
        rating = 0
        tasteRating = nil
        canDesignRating = nil
        chaosRating = nil
        emotionalAttachmentRating = nil
    }
}
