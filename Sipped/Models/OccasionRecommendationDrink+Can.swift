import SwiftData

extension OccasionRecommendationDrink where ID == PersistentIdentifier {
    @MainActor
    init(can: Can) {
        // Selection is transient and local to this query. The exact store identity keeps legacy
        // records with shared backup IDs independently selectable without changing their data.
        self.init(
            id: can.persistentModelID,
            name: can.name,
            occasions: Set(can.displayOccasionTags),
            rating: can.rating
        )
    }
}
