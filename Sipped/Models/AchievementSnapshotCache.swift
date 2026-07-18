import Foundation
import Combine
import SwiftData

// Root navigation and theme updates can redraw frequently without changing achievement evidence.
// This main-actor cache keeps those redraws to one O(n) revision pass instead of rebuilding all
// global and per-brand rule contexts. It never owns or crosses actors with SwiftData models.
@MainActor
final class AchievementSnapshotCache: ObservableObject {
    private var cachedRevision: Int?
    private var cachedSnapshot = AchievementSnapshot.empty
    private(set) var calculationCount = 0

    func snapshot(
        revision: Int,
        calculate: () -> AchievementSnapshot
    ) -> AchievementSnapshot {
        guard cachedRevision != revision else { return cachedSnapshot }
        cachedSnapshot = calculate()
        cachedRevision = revision
        calculationCount += 1
        return cachedSnapshot
    }

    static func revision(
        cans: [Can],
        tags: [Tag],
        calendar: Calendar = .current
    ) -> Int {
        var hasher = Hasher()
        // Streak, weekend and calendar-day rules depend on local calendar boundaries just as much
        // as they depend on records, so travelling or changing week rules invalidates the cache.
        hasher.combine(String(describing: calendar.identifier))
        hasher.combine(calendar.timeZone.identifier)
        hasher.combine(calendar.firstWeekday)
        hasher.combine(calendar.minimumDaysInFirstWeek)

        // Durable-ID ordering makes the revision independent of SwiftData fetch order.
        for can in cans.sorted(by: {
            if $0.backupID != $1.backupID {
                return $0.backupID.uuidString < $1.backupID.uuidString
            }
            // Malformed legacy imports can contain duplicate durable IDs, so persistent identity
            // provides a deterministic local tie-break without merging either record.
            return String(describing: $0.persistentModelID)
                < String(describing: $1.persistentModelID)
        }) {
            hasher.combine(can.backupID)
            hasher.combine(can.brandIDRaw)
            hasher.combine(can.status.rawValue)
            hasher.combine(can.rating)
            hasher.combine(can.buyAgain?.rawValue)
            hasher.combine(can.dateAdded)
            hasher.combine(can.dateBought)
            hasher.combine(can.dateDrank)
            hasher.combine(can.notes)
            hasher.combine(can.photoData != nil)
            hasher.combine(can.photoRevision)
            hasher.combine(can.customPrice)
            hasher.combine(can.customCaffeineMilligrams)
            hasher.combine(can.customTaurineMilligrams)
            hasher.combine(can.customSugarGrams)
            hasher.combine(can.customSizeMilliliters)
            hasher.combine(can.size?.rawValue)
            hasher.combine(can.tasteRating)
            hasher.combine(can.canDesignRating)
            hasher.combine(can.chaosRating)
            hasher.combine(can.emotionalAttachmentRating)
            hasher.combine(can.flavourTags.map { String(describing: $0.persistentModelID) }.sorted())
            hasher.combine(can.editionTags.map { String(describing: $0.persistentModelID) }.sorted())
            hasher.combine(can.specialTags.map { String(describing: $0.persistentModelID) }.sorted())
        }

        for tag in tags.sorted(by: {
            String(describing: $0.persistentModelID) < String(describing: $1.persistentModelID)
        }) {
            hasher.combine(String(describing: tag.persistentModelID))
            hasher.combine(tag.name)
            hasher.combine(tag.kind.rawValue)
            hasher.combine(tag.brandIDRaw)
            hasher.combine(tag.caffeineMilligrams)
            hasher.combine(tag.taurineMilligrams)
            hasher.combine(tag.sugarGrams)
        }
        return hasher.finalize()
    }
}
