import Foundation
import SwiftData

@Model
final class Can {
    var name: String
    var status: CanStatus
    var notes: String
    var rating: Double
    @Attribute(.externalStorage) var photoData: Data?
    var dateAdded: Date
    var dateBought: Date?
    var dateDrank: Date?

    @Relationship(deleteRule: .nullify)
    var flavourTags: [Tag] = []

    @Relationship(deleteRule: .nullify)
    var editionTags: [Tag] = []

    init(
        name: String = "",
        status: CanStatus = .drank,
        notes: String = "",
        rating: Double = 0,
        photoData: Data? = nil,
        dateAdded: Date = .now,
        dateBought: Date? = nil,
        dateDrank: Date? = nil,
        flavourTags: [Tag] = [],
        editionTags: [Tag] = []
    ) {
        self.name = name
        self.status = status
        self.notes = notes
        self.rating = rating
        self.photoData = photoData
        self.dateAdded = dateAdded
        self.dateBought = dateBought
        self.dateDrank = dateDrank
        self.flavourTags = flavourTags
        self.editionTags = editionTags
    }
}
