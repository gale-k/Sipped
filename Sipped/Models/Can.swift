import Foundation
import SwiftData

extension SippedSchemaV1 {
// Keep every persisted V1 field inside the frozen schema namespace. The global typealias below
// lets existing feature code continue using Can without changing the entity's stored name.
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

    var name: String
    // This ID survives ZIP backup and restore, unlike SwiftData's store-local persistentModelID.
    // It gives imports a durable way to recognise the same logged can without guessing from its name/date.
    var backupID: UUID = UUID()
    var status: CanStatus
    var notes: String
    // The printed story belongs to the can itself, while notes remain the user's personal commentary.
    var story: String = ""
    var rating: Double
    var tasteRating: Double?
    var canDesignRating: Double?
    var chaosRating: Double?
    var emotionalAttachmentRating: Double?
    @Attribute(.externalStorage) var photoData: Data?
    // Thumbnail keys use this persisted token instead of hashing the full photo during every
    // SwiftUI redraw. It changes only when the stored photo changes, keeping cache lookup O(1).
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
    // Arrays preserve every context value recorded on this drink. The legacy singular fields
    // remain above so existing SwiftData stores can migrate without losing their saved context.
    var occasionTags: [String]?
    var moodTags: [String]?
    var temperature: DrinkTemperature?
    var size: CanSize?

    var buyAgain: BuyAgain?

    @Relationship(deleteRule: .nullify, inverse: \SippedSchemaV1.Tag.flavourCans)
    var flavourTags: [SippedSchemaV1.Tag] = []

    @Relationship(deleteRule: .nullify, inverse: \SippedSchemaV1.Tag.editionCans)
    var editionTags: [SippedSchemaV1.Tag] = []

    @Relationship(deleteRule: .nullify, inverse: \SippedSchemaV1.Tag.specialCans)
    var specialTags: [SippedSchemaV1.Tag] = []

    init(
        name: String = "",
        backupID: UUID = UUID(),
        status: CanStatus = .drank,
        buyAgain: BuyAgain? = nil,
        notes: String = "",
        story: String = "",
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
        flavourTags: [SippedSchemaV1.Tag] = [],
        editionTags: [SippedSchemaV1.Tag] = [],
        specialTags: [SippedSchemaV1.Tag] = []
    ) {
        self.name = name
        self.backupID = backupID
        self.status = status
        self.buyAgain = buyAgain
        self.notes = notes
        self.story = story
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

    @discardableResult
    func replacePhotoData(with newPhotoData: Data?) -> Bool {
        guard photoData != newPhotoData else { return false }
        photoData = newPhotoData
        // A fresh token makes every thumbnail variant miss the old key without reading or hashing
        // the potentially multi-megabyte image on UI render paths.
        photoRevision = UUID()
        return true
    }

    var estimatedPrice: Double {
        customPrice ?? Self.defaultEstimatedPrice
    }

    var displaySizeMilliliters: Int {
        customSizeMilliliters ?? (size ?? .ml500).volumeMilliliters
    }

    var displaySizeDescription: String {
        customSizeMilliliters.map { "\($0)ml" } ?? (size ?? .ml500).rawValue
    }

    // Custom values win first; otherwise each can uses the exact defaults configured for its edition.
    // The shared values are only a fallback for editions that have not been customised in Settings.
    var caffeineMilligrams: Int {
        customCaffeineMilligrams ?? Self.nutritionEdition(from: editionTags)?.caffeineMilligrams ?? Tag.defaultCaffeineMilligrams
    }

    var taurineMilligrams: Int {
        customTaurineMilligrams ?? Self.nutritionEdition(from: editionTags)?.taurineMilligrams ?? Tag.defaultTaurineMilligrams
    }

    var sugarGrams: Int {
        customSugarGrams ?? Self.nutritionEdition(from: editionTags)?.sugarGrams ?? Tag.defaultSugarGrams
    }

    static func nutritionEdition(from tags: [SippedSchemaV1.Tag]) -> SippedSchemaV1.Tag? {
        // SwiftData relationship order is not durable. A stable name order prevents relaunch or
        // import order from changing effective nutrition when legacy data has several editions.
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

    // New arrays take precedence, while singular values transparently migrate older records.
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
            let key = trimmed.localizedLowercase
            return seen.insert(key).inserted ? trimmed : nil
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
        // Top-rated rankings start with the main rating, then use the user's intent signals to break exact ties.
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

    // Apply additive status defaults in one place so form saves, bulk actions, detail actions, and
    // imports agree without deleting historical metadata when a status is later corrected.
    func normalizeForStatus() {
        switch status {
        case .drank:
            if dateBought == nil {
                dateBought = dateAdded
            }
            if buyAgain == nil {
                buyAgain = .unsure
            }
        case .bought:
            // Keep historical drinking metadata when a record is moved between shelves. The UI
            // decides which fields are currently relevant, but changing status must remain reversible.
            if dateBought == nil {
                dateBought = dateAdded
            }
        case .wishlist:
            // Wishlist records may have a prior purchase or drinking history after an accidental
            // or temporary status change, so normalisation deliberately does not destroy it.
            break
        }
    }

    // Status transitions that represent drinking now can opt into recording today's date, while
    // imported/form records retain an intentionally unknown drank date.
    func transition(to newStatus: CanStatus, recordsDrankNow: Bool = false) {
        status = newStatus
        if newStatus == .drank, recordsDrankNow, dateDrank == nil {
            dateDrank = .now
        }
        normalizeForStatus()
    }
}
}

// Feature code now follows the CloudKit-compatible V4 representation. Migration, safety-backup
// and rollback code always names its historical schema explicitly, so switching this alias can
// never cause the preserved V3 store to reopen with CloudKit enabled.
typealias Can = SippedSchemaV4.Can
