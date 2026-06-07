import Foundation
import Combine
import SwiftData
import SwiftUI

struct StatsSnapshot {
    let signature: Int
    let filteredCans: [Can]
    let flavourNames: [String]
    let editionNames: [String]
    let specialNames: [String]
    let drankCount: Int
    let boughtCount: Int
    let wishlistCount: Int
    let flavourTagCount: Int
    let editionTagCount: Int
    let specialTagCount: Int
    let totalCaffeineMilligrams: Int
    let totalTaurineMilligrams: Int
    let totalSugarGrams: Int
    let totalEstimatedSpend: Double
    let statusBreakdown: [StatusBucket]
    let flavourBreakdown: [CategoryBucket]
    let editionRatingBreakdown: [AverageRatingBucket]
    let flavourRatingBreakdown: [AverageRatingBucket]
    let drankCansForStats: [Can]
    let growthTimeline: [GrowthPoint]
    let drankGrowthTimeline: [GrowthPoint]
    let ratingHistogram: [RatingBucket]
    let editionCompletionRows: [EditionCompletionRow]
    let monthlyReportRows: [MonthlyReportRow]
}

@MainActor
final class StatsDerivedResults: ObservableObject {
    @Published private(set) var snapshot: StatsSnapshot?

    func update(
        cans: [Can],
        tags: [Tag],
        selectedStatus: CanStatus?,
        selectedEditionName: String,
        selectedSpecialName: String,
        selectedFlavourName: String,
        allTagSelection: String,
        signature: Int
    ) {
        guard snapshot?.signature != signature else { return }

        let startedAt = CFAbsoluteTimeGetCurrent()
        let filteredCans = cans.filter { can in
            if let selectedStatus, can.status != selectedStatus { return false }
            if selectedFlavourName != allTagSelection,
               !can.flavourTags.contains(where: { $0.name == selectedFlavourName }) {
                return false
            }
            if selectedEditionName != allTagSelection,
               !can.editionTags.contains(where: { $0.name == selectedEditionName }) {
                return false
            }
            if selectedSpecialName != allTagSelection,
               !can.specialTags.contains(where: { $0.name == selectedSpecialName }) {
                return false
            }
            return true
        }

        let drankCans = filteredCans.filter { $0.status == .drank }
        let baselineDate = Self.timelineBaselineDate(in: filteredCans)
        let growth = Self.growthTimeline(in: filteredCans, baselineDate: baselineDate)
        let drankGrowth = Self.drankGrowthTimeline(in: filteredCans, baselineDate: baselineDate)

        snapshot = StatsSnapshot(
            signature: signature,
            filteredCans: filteredCans,
            flavourNames: Self.tagNames(for: .flavour, tags: tags),
            editionNames: Self.tagNames(for: .edition, tags: tags),
            specialNames: Self.tagNames(for: .special, tags: tags),
            drankCount: drankCans.count,
            boughtCount: filteredCans.filter { $0.status == .bought }.count,
            wishlistCount: filteredCans.filter { $0.status == .wishlist }.count,
            flavourTagCount: Set(filteredCans.flatMap { $0.flavourTags.map(\.persistentModelID) }).count,
            editionTagCount: Set(filteredCans.flatMap { $0.editionTags.map(\.persistentModelID) }).count,
            specialTagCount: Set(filteredCans.flatMap { $0.specialTags.map(\.persistentModelID) }).count,
            totalCaffeineMilligrams: filteredCans.reduce(0) { $0 + $1.caffeineMilligrams },
            totalTaurineMilligrams: filteredCans.reduce(0) { $0 + $1.taurineMilligrams },
            totalSugarGrams: filteredCans.reduce(0) { $0 + $1.sugarGrams },
            totalEstimatedSpend: filteredCans.filter { $0.status != .wishlist }.reduce(0) { $0 + $1.estimatedPrice },
            statusBreakdown: CanStatus.allCases.map { status in
                StatusBucket(status: status, count: filteredCans.filter { can in can.status == status }.count)
            },
            flavourBreakdown: Array(Self.bucket(cans: filteredCans, by: \.flavourTags).prefix(5)),
            editionRatingBreakdown: Self.averageRatingBuckets(cans: filteredCans, by: \.editionTags, color: .editionTag),
            flavourRatingBreakdown: Array(Self.averageRatingBuckets(cans: filteredCans, by: \.flavourTags, color: .flavourTag).prefix(5)),
            drankCansForStats: drankCans,
            growthTimeline: growth,
            drankGrowthTimeline: drankGrowth,
            ratingHistogram: Self.ratingHistogram(cans: drankCans),
            editionCompletionRows: Self.editionCompletionRows(cans: cans, tags: tags, editionNames: Self.tagNames(for: .edition, tags: tags), selectedStatus: selectedStatus),
            monthlyReportRows: Self.monthlyReportRows(cans: drankCans)
        )

        #if DEBUG
        let duration = (CFAbsoluteTimeGetCurrent() - startedAt) * 1000
        if duration > 5 {
            print("StatsSnapshot recomputed \(filteredCans.count)/\(cans.count) cans in \(String(format: "%.1f", duration))ms")
        }
        #endif
    }

    private static func tagNames(for kind: TagKind, tags: [Tag]) -> [String] {
        tags
            .filter { $0.kind == kind }
            .map(\.name)
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private static func bucket(cans: [Can], by keyPath: KeyPath<Can, [Tag]>) -> [CategoryBucket] {
        var counts: [String: Int] = [:]
        for can in cans {
            let tags = can[keyPath: keyPath]
            if tags.isEmpty {
                counts["Unspecified", default: 0] += 1
            } else {
                for tag in tags {
                    counts[tag.name, default: 0] += 1
                }
            }
        }
        return counts.map { CategoryBucket(category: $0.key, count: $0.value) }
            .sorted {
                if $0.count == $1.count {
                    return $0.category.localizedCaseInsensitiveCompare($1.category) == .orderedAscending
                }
                return $0.count > $1.count
            }
    }

    private static func averageRatingBuckets(cans: [Can], by keyPath: KeyPath<Can, [Tag]>, color: Color) -> [AverageRatingBucket] {
        var ratingsByTag: [String: [Double]] = [:]
        for can in cans where can.status == .drank && can.rating > 0 {
            for tag in can[keyPath: keyPath] {
                ratingsByTag[tag.name, default: []].append(can.rating)
            }
        }
        return ratingsByTag.compactMap { name, ratings in
            guard !ratings.isEmpty else { return nil }
            return AverageRatingBucket(category: name, average: ratings.reduce(0, +) / Double(ratings.count), count: ratings.count, color: color)
        }
        .sorted {
            if $0.average == $1.average {
                if $0.count == $1.count {
                    return $0.category.localizedCaseInsensitiveCompare($1.category) == .orderedAscending
                }
                return $0.count > $1.count
            }
            return $0.average > $1.average
        }
    }

    private static func timelineBaselineDate(in cans: [Can]) -> Date? {
        let boughtFirst = cans.filter { $0.status == .bought || $0.status == .drank }.map(\.dateAdded).min()
        let drankFirst = cans.filter { $0.status == .drank }.compactMap(\.dateDrank).min()
        return [boughtFirst, drankFirst].compactMap { $0 }.min()
    }

    private static func growthTimeline(in cans: [Can], baselineDate: Date?) -> [GrowthPoint] {
        let points = cans
            .filter { $0.status == .bought || $0.status == .drank }
            .sorted { $0.dateAdded < $1.dateAdded }
            .enumerated()
            .map { GrowthPoint(id: "bought-\($0.offset)", date: $0.element.dateAdded, count: $0.offset + 1) }
        return withBaseline(points, prefix: "bought", baselineDate: baselineDate)
    }

    private static func drankGrowthTimeline(in cans: [Can], baselineDate: Date?) -> [GrowthPoint] {
        let points = cans
            .filter { $0.status == .drank }
            .compactMap { can -> Date? in can.dateDrank }
            .sorted()
            .enumerated()
            .map { GrowthPoint(id: "drank-\($0.offset)", date: $0.element, count: $0.offset + 1) }
        return withBaseline(points, prefix: "drank", baselineDate: baselineDate)
    }

    private static func withBaseline(_ points: [GrowthPoint], prefix: String, baselineDate: Date?) -> [GrowthPoint] {
        guard let baselineDate else { return points }
        return [GrowthPoint(id: "\(prefix)-baseline", date: baselineDate, count: 0)] + points
    }

    private static func ratingHistogram(cans: [Can]) -> [RatingBucket] {
        let counts = Dictionary(grouping: cans.filter { $0.rating > 0 }, by: \.rating).mapValues(\.count)
        return StatsView.ratingBreakdownValues.map { RatingBucket(rating: $0, count: counts[$0, default: 0]) }
    }

    private static func editionCompletionRows(cans: [Can], tags: [Tag], editionNames: [String], selectedStatus: CanStatus?) -> [EditionCompletionRow] {
        editionNames.map { editionName in
            let tag = tags.first { $0.name == editionName && $0.kind == .edition }
            let cansInEdition = cans.filter { $0.editionTags.contains { $0.name == editionName } }
            let tried = cansInEdition.filter { $0.status == (selectedStatus ?? .drank) }.count
            let total = tag?.completionTotal.map { max($0, tried) } ?? max(cansInEdition.count, tried, 1)
            return EditionCompletionRow(name: editionName, tried: tried, total: total)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func monthlyReportRows(cans: [Can]) -> [MonthlyReportRow] {
        let calendar = Calendar.current
        return Dictionary(grouping: cans) { can in
            calendar.dateInterval(of: .month, for: can.dateDrank ?? can.dateAdded)?.start ?? calendar.startOfDay(for: can.dateAdded)
        }
        .map { monthStart, cans in
            let ratings = cans.map(\.rating).filter { $0 > 0 }
            let average = ratings.isEmpty ? 0 : ratings.reduce(0, +) / Double(ratings.count)
            let newFlavours = Set(cans.flatMap { $0.flavourTags.map(\.persistentModelID) }).count
            return MonthlyReportRow(monthDate: monthStart, month: monthStart.formatted(.dateTime.month(.abbreviated).year()), count: cans.count, averageRating: average, newFlavours: newFlavours)
        }
        .sorted { $0.monthDate > $1.monthDate }
        .prefix(6)
        .map { $0 }
    }
}
