import Foundation
import SwiftData

// Stable identifiers decouple persisted notification history from user-facing achievement copy.
enum AchievementID: String, CaseIterable, Codable, Sendable {
    case firstSip, brandNew, collector, hoarder, flavourExplorer, flavourMaster, editionHunter
    case pickyDrinker, zeroStars, topShelf, critic, wishfulThinking, windowShopper, onAMission
    case theCompletionist, dedicated, takingABreak, caffeineAddict, sugarRush, sweetReceipt
    case syrupLedger, zeroEvidence, zeroArchivist, noSugarStillDramatic, sweetNothing
    case loyalCustomer, onTheFence, shutterbug, wordsmith, weekendWarrior, mondayMotivation
    case theLibrarian, tagTeam, varietyPack, oneOfEach, newYearNewCan, theHistorian
    case globetrotter, sizeQueen, noNotesNoProblem, bigSpender, harshCritic, generousCritic
    case fiveStarFreak, noSkipButton, extremelyOpinionated, tasteProfessional
    case graphicDesignIsMyPassion, chaosResearcher, sentimentalLittleGuy, neverAgain
    case cabinetGremlin, importGoblin, limitedLittleTreat, ancientRelic, museumCurator
    case overclassified, essayist, loreKeeper, questComplete, receiptKeeper

    var notificationCategory: AchievementNotificationCategory {
        // These IDs mirror the app's established silly-rating achievement set; every other ID is normal.
        switch self {
        case .noSugarStillDramatic, .fiveStarFreak, .noSkipButton, .tasteProfessional,
             .graphicDesignIsMyPassion, .chaosResearcher, .sentimentalLittleGuy:
            return .silly
        default:
            return .normal
        }
    }

    nonisolated var definitionScope: AchievementDefinitionScope {
        // Collection and tag milestones can be earned independently for every supported brand.
        // Edition-count rules remain Monster-specific because only Monster has proven legacy
        // edition semantics; behavioural, nutrition, habit and story rules are lifetime-global.
        switch self {
        case .brandNew, .collector, .hoarder, .flavourExplorer, .flavourMaster,
             .theLibrarian, .tagTeam, .oneOfEach, .cabinetGremlin, .importGoblin,
             .limitedLittleTreat, .ancientRelic, .overclassified:
            return .reusablePerBrand
        case .editionHunter, .varietyPack:
            return .brandSpecific(.monsterEnergy)
        default:
            return .global
        }
    }
}

// Definitions describe where a rule may be instantiated. They are static application metadata,
// not user enablement, so disabling a brand cannot alter achievement truth.
nonisolated enum AchievementDefinitionScope: Hashable, Sendable {
    case global
    case reusablePerBrand
    case brandSpecific(BrandID)
}

nonisolated enum AchievementInstanceScope: Hashable, Codable, Sendable {
    case global
    case brand(BrandID)

    var brandID: BrandID? {
        guard case .brand(let brandID) = self else { return nil }
        return brandID
    }
}

extension AchievementInstanceScope {
    private enum CodingKeys: String, CodingKey {
        case kind
        case brandID
    }

    private enum Kind: String, Codable {
        case global
        case brand
    }

    nonisolated init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .global:
            self = .global
        case .brand:
            self = .brand(try container.decode(BrandID.self, forKey: .brandID))
        }
    }

    nonisolated func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .global:
            try container.encode(Kind.global, forKey: .kind)
        case .brand(let brandID):
            try container.encode(Kind.brand, forKey: .kind)
            try container.encode(brandID, forKey: .brandID)
        }
    }
}

// Identifiable views, transition tracking and notifications all use this composite value. The
// same reusable definition can therefore unlock for two brands without colliding.
nonisolated struct AchievementInstanceID: Hashable, Codable, Sendable {
    let achievementID: AchievementID
    let scope: AchievementInstanceScope

    var stableRawValue: String {
        switch scope {
        case .global:
            return "global.\(achievementID.rawValue)"
        case .brand(let brandID):
            return "brand.\(brandID.rawValue).\(achievementID.rawValue)"
        }
    }
}

// Notification categories are deliberately separate from the existing display groupings.
enum AchievementNotificationCategory: String, CaseIterable, Codable, Sendable {
    case normal
    case silly
}

enum AchievementCategory: String, CaseIterable, Identifiable {
    case collection
    case tracking
    case ratings
    case habits
    case nutrition
    case stories

    var id: String { rawValue }

    var title: String {
        switch self {
        case .collection: "Collection"
        case .tracking: "Tracking"
        case .ratings: "Ratings"
        case .habits: "Habits"
        case .nutrition: "Nutrition"
        case .stories: "Stories"
        }
    }

    var symbolName: String {
        switch self {
        case .collection: "square.grid.2x2.fill"
        case .tracking: "checklist"
        case .ratings: "star.fill"
        case .habits: "calendar"
        case .nutrition: "bolt.fill"
        case .stories: "sparkles"
        }
    }

    static func category(for achievementID: AchievementID) -> AchievementCategory {
        // Stable IDs ensure copy edits cannot silently move achievements between display groups.
        switch achievementID {
        case .brandNew, .collector, .hoarder, .editionHunter, .theLibrarian, .varietyPack,
             .oneOfEach, .tagTeam, .cabinetGremlin, .importGoblin, .limitedLittleTreat,
             .ancientRelic, .overclassified, .flavourExplorer, .flavourMaster:
            return .collection
        case .wishfulThinking, .windowShopper, .onAMission, .theCompletionist, .loyalCustomer,
             .onTheFence, .sweetNothing, .neverAgain, .receiptKeeper:
            return .tracking
        case .firstSip, .pickyDrinker, .zeroStars, .topShelf, .critic, .harshCritic,
             .generousCritic, .extremelyOpinionated, .fiveStarFreak, .noSkipButton,
             .tasteProfessional, .graphicDesignIsMyPassion, .chaosResearcher,
             .sentimentalLittleGuy, .noNotesNoProblem:
            return .ratings
        case .dedicated, .takingABreak, .weekendWarrior, .mondayMotivation, .newYearNewCan,
             .theHistorian, .questComplete, .globetrotter, .sizeQueen, .essayist, .loreKeeper:
            return .habits
        case .caffeineAddict, .sugarRush, .sweetReceipt, .syrupLedger, .zeroEvidence,
             .zeroArchivist, .noSugarStillDramatic, .bigSpender:
            return .nutrition
        case .shutterbug, .wordsmith, .museumCurator:
            return .stories
        }
    }
}

struct Achievement: Identifiable, Sendable {
    let definitionID: AchievementID
    let scope: AchievementInstanceScope
    let name: String
    let description: String
    let systemImage: String
    let unlockedAt: Date?
    let progress: AchievementProgress?

    var id: AchievementInstanceID {
        AchievementInstanceID(achievementID: definitionID, scope: scope)
    }
    var isUnlocked: Bool { unlockedAt != nil }
    var category: AchievementCategory { AchievementCategory.category(for: definitionID) }
    let notificationCategory: AchievementNotificationCategory

    init(
        id: AchievementID,
        name: String,
        description: String,
        systemImage: String,
        unlockedAt: Date?,
        progress: AchievementProgress? = nil,
        scope: AchievementInstanceScope = .global
    ) {
        self.definitionID = id
        self.scope = scope
        self.name = name
        self.description = description
        self.systemImage = systemImage
        self.unlockedAt = unlockedAt
        self.progress = progress
        self.notificationCategory = id.notificationCategory
    }

    func scoped(to scope: AchievementInstanceScope) -> Achievement {
        Achievement(
            id: definitionID,
            name: name,
            description: description,
            systemImage: systemImage,
            unlockedAt: unlockedAt,
            progress: progress,
            scope: scope
        )
    }
}

struct AchievementProgress: Sendable {
    let current: Int
    let target: Int

    var fraction: Double {
        // Clamping progress keeps locked achievement bars stable even if the collection exceeds a target.
        guard target > 0 else { return 0 }
        return min(Double(current) / Double(target), 1)
    }

    var label: String {
        "\(min(current, target)) / \(target)"
    }
}

struct AchievementSnapshot {
    let achievements: [Achievement]

    var unlockedCount: Int {
        achievements.filter(\.isUnlocked).count
    }

    static let empty = AchievementSnapshot(achievements: [])
}

@MainActor
enum AchievementEngine {
    static func makeSnapshot(cans: [Can], allTags: [Tag], calendar: Calendar = .current) -> AchievementSnapshot {
        // The compatibility overload reproduces the historical Monster achievement screen: all
        // lifetime-global rules plus every reusable and Monster-specific rule, totalling 61.
        makeSnapshot(
            cans: cans,
            allTags: allTags,
            scope: .brand(.monsterEnergy),
            preferences: .defaultDocument(),
            calendar: calendar
        )
    }

    static func makeSnapshot(
        cans: [Can],
        allTags: [Tag],
        scope: BrandScope,
        preferences: BrandPreferencesDocument,
        calendar: Calendar = .current,
        registry: BrandRegistry = .supported
    ) -> AchievementSnapshot {
        let brandIDs = presentedBrandIDs(
            for: scope,
            preferences: preferences,
            registry: registry
        )
        return makeSnapshot(
            cans: cans,
            allTags: allTags,
            brandIDs: brandIDs,
            calendar: calendar,
            registry: registry
        )
    }

    static func makeAllInstancesSnapshot(
        cans: [Can],
        allTags: [Tag],
        calendar: Calendar = .current,
        registry: BrandRegistry = .supported
    ) -> AchievementSnapshot {
        // Transition truth intentionally ignores enablement. Presentation may hide a disabled
        // brand, but its unlocked state remains lifetime truth and cannot replay when re-enabled.
        // Lifetime truth follows records, not the now-empty runtime registry. This keeps retained
        // legacy and ordinary user-created achievements stable even while a brand is disabled.
        let brandIDs = Array(Set(cans.map(\.resolvedBrandID))).sorted {
            $0.rawValue < $1.rawValue
        }
        return makeSnapshot(
            cans: cans,
            allTags: allTags,
            brandIDs: brandIDs,
            calendar: calendar,
            registry: registry
        )
    }

    private static func makeSnapshot(
        cans: [Can],
        allTags: [Tag],
        brandIDs: [BrandID],
        calendar: Calendar,
        registry: BrandRegistry
    ) -> AchievementSnapshot {
        let globalContext = AchievementContext(cans: cans, allTags: allTags, calendar: calendar)
        var achievements = globalContext.makeAchievementsWithProgress()
            .filter { $0.definitionID.definitionScope == .global }
            .map { $0.scoped(to: .global) }

        for brandID in brandIDs {
            let brandCans = cans.filter { $0.resolvedBrandID == brandID }
            let context = AchievementContext(
                cans: brandCans,
                allTags: tags(for: brandID, cans: brandCans, allTags: allTags),
                calendar: calendar
            )
            let brandAchievements = context.makeAchievementsWithProgress().filter { achievement in
                switch achievement.definitionID.definitionScope {
                case .global:
                    return false
                case .reusablePerBrand:
                    return true
                case .brandSpecific(let requiredBrandID):
                    return requiredBrandID == brandID
                }
            }.map { $0.scoped(to: .brand(brandID)) }
            achievements.append(contentsOf: brandAchievements)
        }

        achievements = achievements
            .sorted { lhs, rhs in
                switch (lhs.unlockedAt, rhs.unlockedAt) {
                case let (lhsDate?, rhsDate?):
                    if lhsDate == rhsDate, lhs.name == rhs.name {
                        return lhs.id.stableRawValue < rhs.id.stableRawValue
                    }
                    if lhsDate == rhsDate { return lhs.name < rhs.name }
                    return lhsDate > rhsDate
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    if lhs.name == rhs.name { return lhs.id.stableRawValue < rhs.id.stableRawValue }
                    return lhs.name < rhs.name
                }
            }

        return AchievementSnapshot(achievements: achievements)
    }

    private static func presentedBrandIDs(
        for scope: BrandScope,
        preferences: BrandPreferencesDocument,
        registry: BrandRegistry
    ) -> [BrandID] {
        switch scope {
        case .brand(let brandID):
            return [brandID]
        case .allEnabled:
            return preferences.orderedBrands.filter(\.isEnabled).map(\.id)
        case .allIncludingDisabled:
            return preferences.orderedBrands.map(\.id)
        }
    }

    private static func tags(for brandID: BrandID, cans: [Can], allTags: [Tag]) -> [Tag] {
        let attachedSpecialTagIDs = Set(cans.flatMap(\.specialTags).map(\.persistentModelID))
        return allTags.filter { tag in
            if tag.kind == .special {
                // Monster retains the exact legacy unused-special-tag evidence. New brands count
                // only global special tags actually attached to one of their own records.
                return brandID == .monsterEnergy || attachedSpecialTagIDs.contains(tag.persistentModelID)
            }
            return tag.resolvedBrandID == brandID
        }
    }
}

@MainActor
private struct AchievementContext {
    let cans: [Can]
    let allTags: [Tag]
    let calendar: Calendar

    let drankCans: [Can]
    let ratedCans: [Can]
    let uniqueDrankDates: [Date]
    let uniqueTagCount: Int
    let boughtCount: Int
    // Invalid nutrition cannot unlock an achievement or produce a misleading progress value.
    let totalCaffeine: Int?
    let totalSugar: Int?
    let zeroSugarCans: [Can]
    let zeroSugarDrankCans: [Can]
    let buyAgainYesCans: [Can]
    let buyAgainUnsureCans: [Can]
    let buyAgainNoCans: [Can]
    let purchasedCans: [Can]
    let totalSpend: Double
    let collectionEvidenceDate: Date?
    let drankEvidenceDate: Date?
    let recordSnapshotsByID: [PersistentIdentifier: BrandStatisticsRecordSnapshot]

    init(cans: [Can], allTags: [Tag], calendar: Calendar) {
        self.cans = cans
        self.allTags = allTags
        self.calendar = calendar

        let recordSnapshotsByID = Dictionary(uniqueKeysWithValues: cans.map {
            ($0.persistentModelID, BrandStatisticsRecordSnapshot(can: $0))
        })
        self.recordSnapshotsByID = recordSnapshotsByID
        let drankCans = cans.filter { $0.status == .drank }
        let drankSnapshots = drankCans.compactMap { recordSnapshotsByID[$0.persistentModelID] }
        self.drankCans = drankCans
        self.ratedCans = drankCans.filter { $0.rating > 0 }
        self.uniqueDrankDates = Array(
            Set(drankCans.compactMap(\.dateDrank).map { calendar.startOfDay(for: $0) })
        ).sorted()
        self.uniqueTagCount = Set(allTags.map(\.persistentModelID)).count
        self.boughtCount = cans.filter { $0.status == .bought }.count
        // Lifetime-global nutrition rules use the same brand-safe value resolution as Stats.
        // Red Bull and unknown records therefore never inherit Monster's legacy defaults.
        self.totalCaffeine = NutritionMetric.caffeine.total(drankSnapshots.map(\.caffeineMilligrams))
        self.totalSugar = NutritionMetric.sugar.total(drankSnapshots.map(\.sugarGrams))
        self.zeroSugarCans = cans.filter { recordSnapshotsByID[$0.persistentModelID]?.sugarGrams == 0 }
        self.zeroSugarDrankCans = drankCans.filter {
            recordSnapshotsByID[$0.persistentModelID]?.sugarGrams == 0
        }
        // Buy Again is current tracking data only while a record is Drank. Status changes retain
        // its historical value for reversibility, so every related achievement must use these
        // shared eligible arrays instead of accidentally counting hidden Bought/Wishlist history.
        self.buyAgainYesCans = drankCans.filter { $0.buyAgain == .yes }
        self.buyAgainUnsureCans = drankCans.filter { $0.buyAgain == .unsure }
        self.buyAgainNoCans = drankCans.filter { $0.buyAgain == .no }
        self.purchasedCans = cans.filter { $0.status != .wishlist }
        self.totalSpend = purchasedCans
            .compactMap { recordSnapshotsByID[$0.persistentModelID] }
            .compactMap(\.price)
            .reduce(0, +)
        self.collectionEvidenceDate = cans.map(Self.relevantDate).max()
        self.drankEvidenceDate = drankCans.map(Self.relevantDate).max()
    }

    func makeAchievements() -> [Achievement] {
        [
            Achievement(
                id: .firstSip,
                name: "First Sip",
                description: "Add your first Drank drink.",
                systemImage: "cup.and.saucer.fill",
                unlockedAt: nthDate(from: drankCans, threshold: 1, date: Self.relevantDate)
            ),
            Achievement(
                id: .brandNew,
                name: "Brand New",
                description: "Add your very first drink to the collection.",
                systemImage: "plus.circle.fill",
                unlockedAt: nthDate(from: cans, threshold: 1, date: Self.relevantDate)
            ),
            Achievement(
                id: .collector,
                name: "Collector",
                description: "Add 10 drinks to your collection.",
                systemImage: "square.grid.2x2.fill",
                unlockedAt: nthDate(from: cans, threshold: 10, date: Self.relevantDate)
            ),
            Achievement(
                id: .hoarder,
                name: "Hoarder",
                description: "Add 50 drinks to your collection.",
                systemImage: "shippingbox.fill",
                unlockedAt: nthDate(from: cans, threshold: 50, date: Self.relevantDate)
            ),
            Achievement(
                id: .flavourExplorer,
                name: "Flavour Explorer",
                description: "Try 10 different Flavour tags.",
                systemImage: "tag.fill",
                unlockedAt: drankTagThresholdDate(from: drankCans, threshold: 10, keyPath: \.flavourTags)
            ),
            Achievement(
                id: .flavourMaster,
                name: "Flavour Master",
                description: "Try 25 different Flavour tags.",
                systemImage: "tag.fill",
                unlockedAt: drankTagThresholdDate(from: drankCans, threshold: 25, keyPath: \.flavourTags)
            ),
            Achievement(
                id: .editionHunter,
                name: "Edition Hunter",
                description: "Collect drinks across 5 different Edition tags.",
                systemImage: "sparkles",
                unlockedAt: uniqueTagThresholdDate(from: cans, threshold: 5, keyPath: \.editionTags)
            ),
            Achievement(
                id: .pickyDrinker,
                name: "Picky Drinker",
                description: "Rate a drink 1 star.",
                systemImage: "star.leadinghalf.filled",
                unlockedAt: firstEvidenceDate(in: ratedCans.filter { $0.rating <= 1 })
            ),
            Achievement(
                id: .zeroStars,
                name: "Zero Stars",
                description: "Mark at least one drink with Buy Again: No.",
                systemImage: BuyAgain.no.systemImage,
                unlockedAt: firstEvidenceDate(in: buyAgainNoCans)
            ),
            Achievement(
                id: .topShelf,
                name: "Top Shelf",
                description: "Rate a drink 5 stars.",
                systemImage: "star.fill",
                unlockedAt: firstEvidenceDate(in: ratedCans.filter { $0.rating >= 5 })
            ),
            Achievement(
                id: .critic,
                name: "Critic",
                description: "Rate 10 drinks.",
                systemImage: "text.bubble.fill",
                unlockedAt: nthDate(from: ratedCans, threshold: 10, date: Self.relevantDate)
            ),
            Achievement(
                id: .wishfulThinking,
                name: "Wishful Thinking",
                description: "Add 5 drinks to your Wishlist.",
                systemImage: CanStatus.wishlist.systemImage,
                unlockedAt: nthDate(from: cans.filter { $0.status == .wishlist }, threshold: 5, date: \.dateAdded)
            ),
            Achievement(
                id: .windowShopper,
                name: "Window Shopper",
                description: "Add 10 drinks to Wishlist.",
                systemImage: CanStatus.wishlist.systemImage,
                unlockedAt: nthDate(from: cans.filter { $0.status == .wishlist }, threshold: 10, date: \.dateAdded)
            ),
            Achievement(
                id: .onAMission,
                name: "On a Mission",
                description: "Have 10 drinks in Bought status at once.",
                systemImage: CanStatus.bought.systemImage,
                unlockedAt: nthDate(from: cans.filter { $0.status == .bought }, threshold: 10, date: \.dateAdded)
            ),
            Achievement(
                id: .theCompletionist,
                name: "The Completionist",
                description: "Have zero drinks in Bought status and at least 1 Drank.",
                systemImage: "checkmark.seal.fill",
                unlockedAt: boughtCount == 0 && !drankCans.isEmpty ? drankEvidenceDate : nil
            ),
            Achievement(
                id: .dedicated,
                name: "Dedicated",
                description: "Have at least one drank date in each of 4 consecutive calendar weeks.",
                systemImage: "calendar",
                unlockedAt: consecutiveWeekDate(uniqueDrankDates, minimumWeeks: 4)
            ),
            Achievement(
                id: .takingABreak,
                name: "Taking a Break",
                description: "Have a 7-day gap between two consecutive drank dates.",
                systemImage: "pause.circle.fill",
                unlockedAt: drankDateGapDate(uniqueDrankDates, minimumGapDays: 7)
            ),
            Achievement(
                id: .caffeineAddict,
                name: "Caffeine Addict",
                description: "Accumulate 5,000mg total caffeine from Drank drinks.",
                systemImage: "bolt.fill",
                unlockedAt: totalCaffeine.map { $0 >= 5_000 } == true ? cumulativeCaffeineDate(drankCans, threshold: 5_000) : nil
            ),
            Achievement(
                id: .sugarRush,
                name: "Sugar Rush",
                description: "Accumulate 2.5kg total sugar across all Drank drinks.",
                systemImage: "cube.fill",
                unlockedAt: totalSugar.map { $0 >= 2_500 } == true ? cumulativeSugarDate(drankCans, threshold: 2_500) : nil
            ),
            Achievement(
                id: .sweetReceipt,
                name: "Sweet Receipt",
                description: "Log 500g estimated total sugar.",
                systemImage: "cube.fill",
                unlockedAt: totalSugar.map { $0 >= 500 } == true ? cumulativeSugarDate(drankCans, threshold: 500) : nil
            ),
            Achievement(
                id: .syrupLedger,
                name: "Syrup Ledger",
                description: "Log 1,000g estimated total sugar.",
                systemImage: "cube.fill",
                unlockedAt: totalSugar.map { $0 >= 1_000 } == true ? cumulativeSugarDate(drankCans, threshold: 1_000) : nil
            ),
            Achievement(
                id: .zeroEvidence,
                name: "Zero Evidence",
                description: "Add 5 zero sugar drinks to your collection.",
                systemImage: "0.circle.fill",
                unlockedAt: nthDate(from: zeroSugarCans, threshold: 5, date: Self.relevantDate)
            ),
            Achievement(
                id: .zeroArchivist,
                name: "Zero Archivist",
                description: "Add 15 zero sugar drinks to your collection.",
                systemImage: "archivebox.fill",
                unlockedAt: nthDate(from: zeroSugarCans, threshold: 15, date: Self.relevantDate)
            ),
            Achievement(
                id: .noSugarStillDramatic,
                name: "No Sugar, Still Dramatic",
                description: "Rate a zero sugar drink 5 stars for Chaos.",
                systemImage: "sparkles",
                unlockedAt: firstEvidenceDate(in: zeroSugarDrankCans.filter { $0.chaosRating == 5 })
            ),
            Achievement(
                id: .sweetNothing,
                name: "Sweet Nothing",
                description: "Log a zero sugar drink as Buy Again: Yes.",
                systemImage: BuyAgain.yes.systemImage,
                unlockedAt: firstEvidenceDate(in: zeroSugarDrankCans.filter { $0.buyAgain == .yes })
            ),
            Achievement(
                id: .loyalCustomer,
                name: "Loyal Customer",
                description: "Mark 10 drinks with Buy Again: Yes.",
                systemImage: BuyAgain.yes.systemImage,
                unlockedAt: nthDate(from: buyAgainYesCans, threshold: 10, date: Self.relevantDate)
            ),
            Achievement(
                id: .onTheFence,
                name: "On the Fence",
                description: "Mark 5 drinks with Buy Again: Unsure.",
                systemImage: BuyAgain.unsure.systemImage,
                unlockedAt: nthDate(from: buyAgainUnsureCans, threshold: 5, date: Self.relevantDate)
            ),
            Achievement(
                id: .shutterbug,
                name: "Shutterbug",
                description: "Attach a photo to 10 drinks.",
                systemImage: "camera.fill",
                unlockedAt: nthDate(from: cans.filter { $0.photoData != nil }, threshold: 10, date: Self.relevantDate)
            ),
            Achievement(
                id: .wordsmith,
                name: "Wordsmith",
                description: "Add notes to 10 drinks.",
                systemImage: "note.text",
                unlockedAt: nthDate(from: cans.filter { !$0.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }, threshold: 10, date: Self.relevantDate)
            ),
            Achievement(
                id: .weekendWarrior,
                name: "Weekend Warrior",
                description: "Log drinks on both Saturday and Sunday of the same weekend.",
                systemImage: "calendar.day.timeline.left",
                unlockedAt: weekendWarriorDate(uniqueDrankDates)
            ),
            Achievement(
                id: .mondayMotivation,
                name: "Monday Motivation",
                description: "Log any drink on a Monday.",
                systemImage: "calendar.badge.clock",
                unlockedAt: weekdayDrankDate(uniqueDrankDates, weekday: 2)
            ),
            Achievement(
                id: .theLibrarian,
                name: "The Librarian",
                description: "Create 20 unique tags.",
                systemImage: "books.vertical.fill",
                unlockedAt: uniqueTagCount >= 20 ? collectionEvidenceDate : nil
            ),
            Achievement(
                id: .tagTeam,
                name: "Tag Team",
                description: "Add both an edition and a flavour tag to a single drink.",
                systemImage: "tag.circle.fill",
                unlockedAt: cans.filter { !$0.editionTags.isEmpty && !$0.flavourTags.isEmpty }.map(Self.relevantDate).min()
            ),
            Achievement(
                id: .varietyPack,
                name: "Variety Pack",
                description: "Have drinks from 10 different edition tags in your collection.",
                systemImage: "sparkles",
                unlockedAt: uniqueTagThresholdDate(from: cans, threshold: 10, keyPath: \.editionTags)
            ),
            Achievement(
                id: .oneOfEach,
                name: "One of Each",
                description: "Have at least one drink in all three statuses at the same time.",
                systemImage: "circle.grid.3x3.fill",
                unlockedAt: CanStatus.allCases.allSatisfy({ status in cans.contains { $0.status == status } }) ? collectionEvidenceDate : nil
            ),
            Achievement(
                id: .newYearNewCan,
                name: "New Year, New Can",
                description: "Log a drink on January 1st of any year.",
                systemImage: "party.popper.fill",
                unlockedAt: newYearDrankDate(uniqueDrankDates)
            ),
            Achievement(
                id: .theHistorian,
                name: "The Historian",
                description: "Have drank dates spanning more than 365 days apart.",
                systemImage: "clock.fill",
                unlockedAt: historianDate(uniqueDrankDates)
            ),
            Achievement(
                id: .globetrotter,
                name: "Globetrotter",
                description: "Log a drink with a note mentioning a country.",
                systemImage: "globe.europe.africa.fill",
                unlockedAt: firstEvidenceDate(in: drankCans.filter { mentionsCountry($0.notes) })
            ),
            Achievement(
                id: .sizeQueen,
                name: "Size Queen",
                description: "Log two unique can sizes.",
                systemImage: "ruler.fill",
                unlockedAt: sizeQueenDate(drankCans)
            ),
            Achievement(
                id: .noNotesNoProblem,
                name: "No Notes No Problem",
                description: "Have 20 drinks with zero notes.",
                systemImage: "text.badge.xmark",
                unlockedAt: nthDate(from: cans.filter { $0.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }, threshold: 20, date: Self.relevantDate)
            ),
            Achievement(
                id: .bigSpender,
                name: "Big Spender",
                description: "Accumulate £100 estimated total spend.",
                systemImage: "sterlingsign.circle.fill",
                unlockedAt: totalSpend >= 100 ? cumulativeSpendDate(purchasedCans, threshold: 100) : nil
            ),
            Achievement(
                id: .harshCritic,
                name: "Harsh Critic",
                description: "Rate 10 drinks with 2 stars or lower.",
                systemImage: "hand.thumbsdown.circle.fill",
                unlockedAt: nthDate(from: ratedCans.filter { $0.rating <= 2 }, threshold: 10, date: Self.relevantDate)
            ),
            Achievement(
                id: .generousCritic,
                name: "Generous Critic",
                description: "Rate 10 drinks with 4 stars or higher.",
                systemImage: "hand.thumbsup.circle.fill",
                unlockedAt: nthDate(from: ratedCans.filter { $0.rating >= 4 }, threshold: 10, date: Self.relevantDate)
            ),
            Achievement(
                id: .fiveStarFreak,
                name: "Five Star Freak",
                description: "Give 5 stars in every silly rating category for one drink.",
                systemImage: "star.circle.fill",
                unlockedAt: firstEvidenceDate(in: drankCans.filter {
                    $0.tasteRating == 5 && $0.canDesignRating == 5 && $0.chaosRating == 5 && $0.emotionalAttachmentRating == 5
                })
            ),
            Achievement(
                id: .noSkipButton,
                name: "No Skip Button",
                description: "Rate every silly category on 10 drinks.",
                systemImage: "checklist",
                unlockedAt: nthDate(
                    from: drankCans.filter {
                        $0.tasteRating != nil && $0.canDesignRating != nil &&
                        $0.chaosRating != nil && $0.emotionalAttachmentRating != nil
                    },
                    threshold: 10, date: Self.relevantDate
                )
            ),
            Achievement(
                id: .extremelyOpinionated,
                name: "Extremely Opinionated",
                description: "Rate 25 drinks.",
                systemImage: "bubble.left.and.bubble.right.fill",
                unlockedAt: nthDate(from: ratedCans, threshold: 25, date: Self.relevantDate)
            ),
            Achievement(
                id: .tasteProfessional,
                name: "Taste Professional",
                description: "Give a Taste rating to 20 drinks.",
                systemImage: "mouth.fill",
                unlockedAt: nthDate(from: drankCans.filter { $0.tasteRating != nil }, threshold: 20, date: Self.relevantDate)
            ),
            Achievement(
                id: .graphicDesignIsMyPassion,
                name: "Graphic Design Is My Passion",
                description: "Give a Can Design rating to 20 drinks.",
                systemImage: "paintpalette.fill",
                unlockedAt: nthDate(from: drankCans.filter { $0.canDesignRating != nil }, threshold: 20, date: Self.relevantDate)
            ),
            Achievement(
                id: .chaosResearcher,
                name: "Chaos Researcher",
                description: "Give a Chaos rating to 20 drinks.",
                systemImage: "sparkles",
                unlockedAt: nthDate(from: drankCans.filter { $0.chaosRating != nil }, threshold: 20, date: Self.relevantDate)
            ),
            Achievement(
                id: .sentimentalLittleGuy,
                name: "Sentimental Little Guy",
                description: "Give Emotional Attachment 4+ stars to 5 drinks.",
                systemImage: "heart.fill",
                unlockedAt: nthDate(
                    from: drankCans.filter { ($0.emotionalAttachmentRating ?? 0) >= 4 },
                    threshold: 5, date: Self.relevantDate
                )
            ),
            Achievement(
                id: .neverAgain,
                name: "Never Again",
                description: "Mark 10 drinks with Would Buy Again: No.",
                systemImage: "hand.thumbsdown.fill",
                unlockedAt: nthDate(from: buyAgainNoCans, threshold: 10, date: Self.relevantDate)
            ),
            Achievement(
                id: .cabinetGremlin,
                name: "Cabinet Gremlin",
                description: "Add 25 drinks to your collection.",
                systemImage: "cabinet.fill",
                unlockedAt: nthDate(from: cans, threshold: 25, date: Self.relevantDate)
            ),
            Achievement(
                id: .importGoblin,
                name: "Import Goblin",
                description: "Add 5 drinks with an Import tag.",
                systemImage: "airplane.arrival",
                unlockedAt: nthDate(
                    from: cans.filter { can in
                        can.editionTags.contains { $0.name.localizedCaseInsensitiveCompare("Import") == .orderedSame } ||
                        can.specialTags.contains { $0.name.localizedCaseInsensitiveCompare("Import") == .orderedSame } ||
                        can.flavourTags.contains { $0.name.localizedCaseInsensitiveCompare("Import") == .orderedSame }
                    },
                    threshold: 5, date: Self.relevantDate
                )
            ),
            Achievement(
                id: .limitedLittleTreat,
                name: "Limited Little Treat",
                description: "Add 5 drinks tagged Limited Edition.",
                systemImage: "star.fill",
                unlockedAt: nthDate(
                    from: cans.filter { can in
                        can.editionTags.contains { $0.name.range(of: "limited", options: .caseInsensitive) != nil } ||
                        can.specialTags.contains { $0.name.range(of: "limited", options: .caseInsensitive) != nil } ||
                        can.flavourTags.contains { $0.name.range(of: "limited", options: .caseInsensitive) != nil }
                    },
                    threshold: 5, date: Self.relevantDate
                )
            ),
            Achievement(
                id: .ancientRelic,
                name: "Ancient Relic",
                description: "Add a drink tagged Discontinued.",
                systemImage: "clock.badge.xmark",
                unlockedAt: cans.filter { can in
                    can.editionTags.contains { $0.name.localizedCaseInsensitiveCompare("Discontinued") == .orderedSame } ||
                    can.specialTags.contains { $0.name.localizedCaseInsensitiveCompare("Discontinued") == .orderedSame } ||
                    can.flavourTags.contains { $0.name.localizedCaseInsensitiveCompare("Discontinued") == .orderedSame }
                }.map(Self.relevantDate).min()
            ),
            Achievement(
                id: .museumCurator,
                name: "Museum Curator",
                description: "Add photos to 25 drinks.",
                systemImage: "photo.on.rectangle.angled",
                unlockedAt: nthDate(from: cans.filter { $0.photoData != nil }, threshold: 25, date: Self.relevantDate)
            ),
            Achievement(
                id: .overclassified,
                name: "Overclassified",
                description: "Add 5 or more tags to a single drink.",
                systemImage: "tag.fill",
                unlockedAt: cans.filter { $0.editionTags.count + $0.specialTags.count + $0.flavourTags.count >= 5 }.map(Self.relevantDate).min()
            ),
            Achievement(
                id: .essayist,
                name: "Essayist",
                description: "Write a note over 150 characters.",
                systemImage: "doc.text.fill",
                unlockedAt: cans.filter { $0.notes.count > 150 }.map(Self.relevantDate).min()
            ),
            Achievement(
                id: .loreKeeper,
                name: "Lore Keeper",
                description: "Add notes to 25 drinks.",
                systemImage: "note.text",
                unlockedAt: nthDate(
                    from: cans.filter { !$0.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty },
                    threshold: 25, date: Self.relevantDate
                )
            ),
            Achievement(
                id: .questComplete,
                name: "Quest Complete",
                description: "Log a drink with a specific Drank date.",
                systemImage: "checkmark.circle.fill",
                unlockedAt: firstEvidenceDate(in: drankCans.filter { $0.dateDrank != nil })
            ),
            Achievement(
                id: .receiptKeeper,
                name: "Receipt Keeper",
                description: "Add custom prices to 10 drinks.",
                systemImage: "receipt.fill",
                unlockedAt: nthDate(from: cans.filter { $0.customPrice != nil }, threshold: 10, date: Self.relevantDate)
            )
        ]
    }

    func makeAchievementsWithProgress() -> [Achievement] {
        // Progress is layered after unlock-date calculation so achievement rules stay easy to audit.
        makeAchievements().map { achievement in
            Achievement(
                id: achievement.definitionID,
                name: achievement.name,
                description: achievement.description,
                systemImage: achievement.systemImage,
                unlockedAt: achievement.unlockedAt,
                progress: progress(for: achievement.definitionID)
            )
        }
    }

    private func progress(for id: AchievementID) -> AchievementProgress? {
        switch id {
        case .brandNew: AchievementProgress(current: cans.count, target: 1)
        case .firstSip: AchievementProgress(current: drankCans.count, target: 1)
        case .collector: AchievementProgress(current: cans.count, target: 10)
        case .hoarder: AchievementProgress(current: cans.count, target: 50)
        case .flavourExplorer: AchievementProgress(current: uniqueDrankTagCount(\.flavourTags), target: 10)
        case .flavourMaster: AchievementProgress(current: uniqueDrankTagCount(\.flavourTags), target: 25)
        case .editionHunter: AchievementProgress(current: uniqueCollectionTagCount(\.editionTags), target: 5)
        case .critic: AchievementProgress(current: ratedCans.count, target: 10)
        case .wishfulThinking: AchievementProgress(current: cans.filter { $0.status == .wishlist }.count, target: 5)
        case .windowShopper: AchievementProgress(current: cans.filter { $0.status == .wishlist }.count, target: 10)
        case .onAMission: AchievementProgress(current: boughtCount, target: 10)
        // Missing progress is already supported by achievement cards and prevents false unlocks.
        case .caffeineAddict: totalCaffeine.map { AchievementProgress(current: $0, target: 5_000) }
        case .sugarRush: totalSugar.map { AchievementProgress(current: $0, target: 2_500) }
        case .sweetReceipt: totalSugar.map { AchievementProgress(current: $0, target: 500) }
        case .syrupLedger: totalSugar.map { AchievementProgress(current: $0, target: 1_000) }
        case .zeroEvidence: AchievementProgress(current: zeroSugarCans.count, target: 5)
        case .zeroArchivist: AchievementProgress(current: zeroSugarCans.count, target: 15)
        case .loyalCustomer: AchievementProgress(current: buyAgainYesCans.count, target: 10)
        case .onTheFence: AchievementProgress(current: buyAgainUnsureCans.count, target: 5)
        case .shutterbug: AchievementProgress(current: cans.filter { $0.photoData != nil }.count, target: 10)
        case .wordsmith: AchievementProgress(current: cans.filter { !$0.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count, target: 10)
        case .theLibrarian: AchievementProgress(current: uniqueTagCount, target: 20)
        case .varietyPack: AchievementProgress(current: uniqueCollectionTagCount(\.editionTags), target: 10)
        case .bigSpender: AchievementProgress(current: Int(totalSpend.rounded(.down)), target: 100)
        case .harshCritic: AchievementProgress(current: ratedCans.filter { $0.rating <= 2 }.count, target: 10)
        case .generousCritic: AchievementProgress(current: ratedCans.filter { $0.rating >= 4 }.count, target: 10)
        case .extremelyOpinionated: AchievementProgress(current: ratedCans.count, target: 25)
        case .tasteProfessional: AchievementProgress(current: drankCans.filter { $0.tasteRating != nil }.count, target: 20)
        case .chaosResearcher: AchievementProgress(current: drankCans.filter { $0.chaosRating != nil }.count, target: 20)
        case .neverAgain: AchievementProgress(current: buyAgainNoCans.count, target: 10)
        case .museumCurator: AchievementProgress(current: cans.filter { $0.photoData != nil }.count, target: 25)
        case .loreKeeper: AchievementProgress(current: cans.filter { !$0.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count, target: 25)
        case .receiptKeeper: AchievementProgress(current: cans.filter { $0.customPrice != nil }.count, target: 10)
        default: nil
        }
    }

    private func uniqueDrankTagCount(_ keyPath: KeyPath<Can, [Tag]>) -> Int {
        Set(drankCans.flatMap { $0[keyPath: keyPath].map(\.persistentModelID) }).count
    }

    private func uniqueCollectionTagCount(_ keyPath: KeyPath<Can, [Tag]>) -> Int {
        Set(cans.flatMap { $0[keyPath: keyPath].map(\.persistentModelID) }).count
    }

    private static func relevantDate(_ can: Can) -> Date {
        if can.status == .drank, let dateDrank = can.dateDrank { return dateDrank }
        return can.dateAdded
    }

    private func firstEvidenceDate(in cans: [Can]) -> Date? {
        // A Drank record may intentionally omit its consumption date. Its added date still proves
        // the completed action and keeps count-based progress aligned with the unlocked state.
        cans.map(Self.relevantDate).min()
    }

    private func nthDate(from cans: [Can], threshold: Int, date: (Can) -> Date) -> Date? {
        let dates = cans.map(date).sorted()
        guard dates.count >= threshold else { return nil }
        return dates[threshold - 1]
    }

    private func drankDateGapDate(_ dates: [Date], minimumGapDays: Int) -> Date? {
        guard dates.count >= 2 else { return nil }
        for index in dates.indices.dropFirst() {
            let dayDelta = calendar.dateComponents([.day], from: dates[index - 1], to: dates[index]).day ?? 0
            if dayDelta >= minimumGapDays { return dates[index] }
        }
        return nil
    }

    private func uniqueTagThresholdDate(from cans: [Can], threshold: Int, keyPath: KeyPath<Can, [Tag]>) -> Date? {
        var seenIDs: Set<PersistentIdentifier> = []
        let sortedCans = cans.sorted { Self.relevantDate($0) < Self.relevantDate($1) }

        for can in sortedCans {
            for tag in can[keyPath: keyPath] {
                seenIDs.insert(tag.persistentModelID)
            }
            if seenIDs.count >= threshold {
                return Self.relevantDate(can)
            }
        }

        return nil
    }

    private func drankTagThresholdDate(from cans: [Can], threshold: Int, keyPath: KeyPath<Can, [Tag]>) -> Date? {
        var seenIDs: Set<PersistentIdentifier> = []
        let sortedCans = cans.compactMap { can -> (Can, Date)? in
            guard let date = can.dateDrank else { return nil }
            return (can, date)
        }.sorted { $0.1 < $1.1 }

        for (can, drankDate) in sortedCans {
            for tag in can[keyPath: keyPath] {
                seenIDs.insert(tag.persistentModelID)
            }
            if seenIDs.count >= threshold { return drankDate }
        }

        return nil
    }

    private func cumulativeCaffeineDate(_ cans: [Can], threshold: Int) -> Date? {
        cumulativeNutritionDate(cans, threshold: threshold) {
            recordSnapshotsByID[$0.persistentModelID]?.caffeineMilligrams
        }
    }

    private func cumulativeSugarDate(_ cans: [Can], threshold: Int) -> Date? {
        cumulativeNutritionDate(cans, threshold: threshold) {
            recordSnapshotsByID[$0.persistentModelID]?.sugarGrams
        }
    }

    private func cumulativeNutritionDate(
        _ cans: [Can],
        threshold: Int,
        value: (Can) -> Int?
    ) -> Date? {
        var total = 0
        let sorted = cans.compactMap { can -> (Can, Date)? in
            guard let date = can.dateDrank else { return nil }
            return (can, date)
        }.sorted { $0.1 < $1.1 }

        for (can, drankDate) in sorted {
            // Threshold dates use checked addition too, independent of the lifetime-total guard.
            guard let next = NutritionTotals.add(value(can) ?? 0, to: total) else { return nil }
            total = next
            if total >= threshold { return drankDate }
        }

        return nil
    }

    private func weekendWarriorDate(_ dates: [Date]) -> Date? {
        let sundayStarts = Set(
            dates
                .filter { calendar.component(.weekday, from: $0) == 1 }
                .map { calendar.startOfDay(for: $0) }
        )

        return dates.first { date in
            guard calendar.component(.weekday, from: date) == 7,
                  let sunday = calendar.date(byAdding: .day, value: 1, to: date) else {
                return false
            }
            return sundayStarts.contains(calendar.startOfDay(for: sunday))
        }
        .flatMap { calendar.date(byAdding: .day, value: 1, to: $0) }
    }

    private func weekdayDrankDate(_ dates: [Date], weekday: Int) -> Date? {
        dates.first { calendar.component(.weekday, from: $0) == weekday }
    }

    private func newYearDrankDate(_ dates: [Date]) -> Date? {
        dates.first { date in
            let components = calendar.dateComponents([.month, .day], from: date)
            return components.month == 1 && components.day == 1
        }
    }

    private func historianDate(_ dates: [Date]) -> Date? {
        guard let firstDate = dates.first else { return nil }
        return dates.first { date in
            (calendar.dateComponents([.day], from: firstDate, to: date).day ?? 0) > 365
        }
    }

    private func consecutiveWeekDate(_ dates: [Date], minimumWeeks: Int) -> Date? {
        let weeks = Dictionary(grouping: dates) { date in
            // Week-start dates remain naturally consecutive across both 52- and 53-week year boundaries.
            return calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
        }
        .map { weekStart, dates in
            WeekDrankDate(weekStart: weekStart, date: dates.min() ?? .distantPast)
        }
        .sorted { $0.weekStart < $1.weekStart }

        guard weeks.count >= minimumWeeks else { return nil }

        var streak = 1
        for index in weeks.indices.dropFirst() {
            let expectedStart = calendar.date(byAdding: .weekOfYear, value: 1, to: weeks[index - 1].weekStart)
            if expectedStart.map({ calendar.isDate($0, inSameDayAs: weeks[index].weekStart) }) == true {
                streak += 1
                if streak >= minimumWeeks {
                    return weeks[index].date
                }
            } else {
                streak = 1
            }
        }
        return nil
    }

    private func cumulativeSpendDate(_ cans: [Can], threshold: Double) -> Date? {
        var total = 0.0
        for can in cans.sorted(by: { Self.relevantDate($0) < Self.relevantDate($1) }) {
            total += recordSnapshotsByID[can.persistentModelID]?.price ?? 0
            if total >= threshold { return Self.relevantDate(can) }
        }
        return nil
    }

    private func sizeQueenDate(_ cans: [Can]) -> Date? {
        var seenSizes: Set<Int> = []
        let sorted = cans.compactMap { can -> (Can, Date)? in
            guard let date = can.dateDrank else { return nil }
            return (can, date)
        }.sorted { $0.1 < $1.1 }

        for (can, drankDate) in sorted {
            // Custom millilitre values are real can sizes, not merely the nearest preset enum.
            if let size = recordSnapshotsByID[can.persistentModelID]?.sizeMillilitres {
                seenSizes.insert(size)
            }
            if seenSizes.count >= 2 {
                return drankDate
            }
        }

        return nil
    }

    private func mentionsCountry(_ notes: String) -> Bool {
        let lowercased = notes.lowercased()
        let countries = [
            "france", "spain", "italy", "germany", "portugal", "netherlands", "belgium",
            "ireland", "scotland", "wales", "england", "usa", "america", "canada",
            "japan", "china", "korea", "australia", "new zealand", "mexico", "brazil"
        ]
        return countries.contains { lowercased.contains($0) }
    }
}

private struct WeekDrankDate {
    let weekStart: Date
    let date: Date
}
