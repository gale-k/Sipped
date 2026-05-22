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
    @Attribute(.externalStorage) var photoData: Data?
    var dateAdded: Date
    var dateBought: Date?
    var dateDrank: Date?
    var customPrice: Double?
    var shelfNames: [String]?
    var contextTags: [String]?
    var temperature: DrinkTemperature?
    var size: CanSize?

    var buyAgain: BuyAgain?

    @Relationship(deleteRule: .nullify, inverse: \Tag.flavourCans)
    var flavourTags: [Tag] = []

    @Relationship(deleteRule: .nullify, inverse: \Tag.editionCans)
    var editionTags: [Tag] = []

    init(
        name: String = "",
        status: CanStatus = .drank,
        buyAgain: BuyAgain? = nil,
        notes: String = "",
        rating: Double = 0,
        photoData: Data? = nil,
        dateAdded: Date = .now,
        dateBought: Date? = nil,
        dateDrank: Date? = nil,
        customPrice: Double? = nil,
        shelfNames: [String] = [],
        contextTags: [String] = [],
        temperature: DrinkTemperature? = nil,
        size: CanSize = .ml500,
        flavourTags: [Tag] = [],
        editionTags: [Tag] = []
    ) {
        self.name = name
        self.status = status
        self.buyAgain = buyAgain
        self.notes = notes
        self.rating = rating
        self.photoData = photoData
        self.dateAdded = dateAdded
        self.dateBought = dateBought
        self.dateDrank = dateDrank
        self.customPrice = customPrice
        self.shelfNames = shelfNames
        self.contextTags = contextTags
        self.temperature = temperature
        self.size = size
        self.flavourTags = flavourTags
        self.editionTags = editionTags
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
}
