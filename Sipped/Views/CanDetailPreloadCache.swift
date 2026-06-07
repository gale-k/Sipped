import Foundation
import SwiftData

struct CanDetailPreloadSnapshot {
    let displayByID: [PersistentIdentifier: CanDetailDisplayData]
    let highestRatedDrinkID: PersistentIdentifier?
    let highestPrice: Double
    let highestCaffeine: Int
    let highestSugar: Int
}

enum CanDetailPreloadCache {
    // The launch screen fills this cache before the first detail tap so the detail view can reuse
    // already-computed summary values instead of rebuilding them during the navigation transition.
    nonisolated(unsafe) private static var snapshot: CanDetailPreloadSnapshot?

    nonisolated static func store(_ snapshot: CanDetailPreloadSnapshot) {
        self.snapshot = snapshot
    }

    nonisolated static func currentSnapshot() -> CanDetailPreloadSnapshot? {
        snapshot
    }
}
