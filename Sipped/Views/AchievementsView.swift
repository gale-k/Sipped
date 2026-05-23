import SwiftUI
import SwiftData

struct AchievementsView: View {
    @Query private var cans: [Can]
    @Query(sort: \Tag.name) private var allTags: [Tag]

    var body: some View {
        NavigationStack {
            ZStack {
                Color.monsterBackground.ignoresSafeArea()

                if cans.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            HStack(spacing: 8) {
                                Image(systemName: "rosette")
                                    .foregroundStyle(Color.monsterGreen)
                                Text("\(unlockedAchievementCount) of \(achievements.count) unlocked")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                            }
                            .padding(.horizontal)

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
                                ForEach(achievements) { achievement in
                                    AchievementTile(achievement: achievement)
                                }
                            }
                            .padding(.horizontal)
                        }
                        .padding(.vertical)
                        .frame(maxWidth: 820)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle("Achievements")
            .sippedNavBarStyle()
        }
        .tint(.monsterGreen)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "rosette")
                .font(.system(size: 64))
                .foregroundStyle(Color.monsterGreen)
            Text("No achievements yet")
                .font(.title2.weight(.bold))
                .foregroundStyle(.primary)
            Text("Add some cans to start unlocking achievements.")
                .font(.subheadline)
                .foregroundStyle(Color.monsterSecondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
    }

    // MARK: - Derived data

    private var achievements: [Achievement] {
        makeAchievements()
            .sorted { lhs, rhs in
                switch (lhs.unlockedAt, rhs.unlockedAt) {
                case let (lhsDate?, rhsDate?):
                    if lhsDate == rhsDate { return lhs.name < rhs.name }
                    return lhsDate > rhsDate
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    return lhs.name < rhs.name
                }
            }
    }

    private var unlockedAchievementCount: Int {
        achievements.filter(\.isUnlocked).count
    }

    // MARK: - Achievement computation

    private func relevantDate(_ can: Can) -> Date {
        if can.status == .drank, let dateDrank = can.dateDrank { return dateDrank }
        return can.dateAdded
    }

    private func makeAchievements() -> [Achievement] {
        let drankCans = cans.filter { $0.status == .drank }
        let ratedCans = drankCans.filter { $0.rating > 0 }
        let drankDates = drankCans.compactMap(\.dateDrank).map { Calendar.current.startOfDay(for: $0) }
        let uniqueDrankDates = Array(Set(drankDates)).sorted()
        let uniqueTagCount = Set(allTags.map(\.persistentModelID)).count
        let boughtCount = cans.filter { $0.status == .bought }.count
        let totalCaffeine = drankCans.reduce(0) { $0 + $1.caffeineMilligrams }
        let totalSpend = cans.reduce(0) { $0 + $1.estimatedPrice }
        let collectionEvidenceDate = cans.map(relevantDate).max()
        let drankEvidenceDate = latestEvidenceDate(for: drankCans)

        return [
            Achievement(
                name: "First Sip",
                description: "Add your first Drank drink.",
                systemImage: "cup.and.saucer.fill",
                unlockedAt: nthDate(from: drankCans, threshold: 1, date: \.dateDrank)
            ),
            Achievement(
                name: "Brand New",
                description: "Add your very first drink to the collection.",
                systemImage: "plus.circle.fill",
                unlockedAt: nthDate(from: cans, threshold: 1, date: relevantDate)
            ),
            Achievement(
                name: "Collector",
                description: "Add 10 drinks to your collection.",
                systemImage: "square.grid.2x2.fill",
                unlockedAt: nthDate(from: cans, threshold: 10, date: relevantDate)
            ),
            Achievement(
                name: "Hoarder",
                description: "Add 50 drinks to your collection.",
                systemImage: "shippingbox.fill",
                unlockedAt: nthDate(from: cans, threshold: 50, date: relevantDate)
            ),
            Achievement(
                name: "Flavour Explorer",
                description: "Try 10 different Flavour tags.",
                systemImage: "tag.fill",
                unlockedAt: drankTagThresholdDate(from: drankCans, threshold: 10, keyPath: \.flavourTags)
            ),
            Achievement(
                name: "Flavour Master",
                description: "Try 25 different Flavour tags.",
                systemImage: "tag.fill",
                unlockedAt: drankTagThresholdDate(from: drankCans, threshold: 25, keyPath: \.flavourTags)
            ),
            Achievement(
                name: "Edition Hunter",
                description: "Collect drinks across 5 different Edition tags.",
                systemImage: "sparkles",
                unlockedAt: uniqueTagThresholdDate(from: cans, threshold: 5, keyPath: \.editionTags)
            ),
            Achievement(
                name: "Picky Drinker",
                description: "Rate a drink 1 star.",
                systemImage: "star.leadinghalf.filled",
                unlockedAt: firstEvidenceDate(in: ratedCans.filter { $0.rating <= 1 })
            ),
            Achievement(
                name: "Zero Stars",
                description: "Mark at least one drink with Buy Again: No.",
                systemImage: BuyAgain.no.systemImage,
                unlockedAt: firstEvidenceDate(in: cans.filter { $0.buyAgain == .no })
            ),
            Achievement(
                name: "Top Shelf",
                description: "Rate a drink 5 stars.",
                systemImage: "star.fill",
                unlockedAt: firstEvidenceDate(in: ratedCans.filter { $0.rating >= 5 })
            ),
            Achievement(
                name: "Critic",
                description: "Rate 10 drinks.",
                systemImage: "text.bubble.fill",
                unlockedAt: nthDate(from: ratedCans, threshold: 10, date: \.dateDrank)
            ),
            Achievement(
                name: "Wishful Thinking",
                description: "Add 5 drinks to your Wishlist.",
                systemImage: CanStatus.wishlist.systemImage,
                unlockedAt: nthDate(from: cans.filter { $0.status == .wishlist }, threshold: 5, date: \.dateAdded)
            ),
            Achievement(
                name: "Window Shopper",
                description: "Add 10 drinks to Wishlist.",
                systemImage: CanStatus.wishlist.systemImage,
                unlockedAt: nthDate(from: cans.filter { $0.status == .wishlist }, threshold: 10, date: \.dateAdded)
            ),
            Achievement(
                name: "On a Mission",
                description: "Have 10 drinks in Bought status at once.",
                systemImage: CanStatus.bought.systemImage,
                unlockedAt: nthDate(from: cans.filter { $0.status == .bought }, threshold: 10, date: \.dateAdded)
            ),
            Achievement(
                name: "The Completionist",
                description: "Have zero drinks in Bought status and at least 1 Drank.",
                systemImage: "checkmark.seal.fill",
                unlockedAt: boughtCount == 0 && !drankCans.isEmpty ? drankEvidenceDate : nil
            ),
            Achievement(
                name: "Dedicated",
                description: "Have at least one drank date in each of 4 consecutive calendar weeks.",
                systemImage: "calendar",
                unlockedAt: consecutiveWeekDate(uniqueDrankDates, minimumWeeks: 4)
            ),
            Achievement(
                name: "Taking a Break",
                description: "Have a 7-day gap between two consecutive drank dates.",
                systemImage: "pause.circle.fill",
                unlockedAt: drankDateGapDate(uniqueDrankDates, minimumGapDays: 7)
            ),
            Achievement(
                name: "Century",
                description: "Log 100 total Drank drinks.",
                systemImage: "number.circle.fill",
                unlockedAt: nthDate(from: drankCans, threshold: 100, date: \.dateDrank)
            ),
            Achievement(
                name: "Caffeine Addict",
                description: "Accumulate 10,000mg total caffeine from Drank drinks.",
                systemImage: "bolt.fill",
                unlockedAt: totalCaffeine >= 10_000 ? cumulativeCaffeineDate(drankCans, threshold: 10_000) : nil
            ),
            Achievement(
                name: "Sugar Rush",
                description: "Accumulate 50,000mg total caffeine across all Drank drinks.",
                systemImage: "bolt.fill",
                unlockedAt: totalCaffeine >= 50_000 ? cumulativeCaffeineDate(drankCans, threshold: 50_000) : nil
            ),
            Achievement(
                name: "Loyal Customer",
                description: "Mark 10 drinks with Buy Again: Yes.",
                systemImage: BuyAgain.yes.systemImage,
                unlockedAt: nthDate(from: cans.filter { $0.buyAgain == .yes }, threshold: 10, date: \.dateDrank)
            ),
            Achievement(
                name: "On the Fence",
                description: "Mark 5 drinks with Buy Again: Unsure.",
                systemImage: BuyAgain.unsure.systemImage,
                unlockedAt: nthDate(from: cans.filter { $0.buyAgain == .unsure }, threshold: 5, date: \.dateDrank)
            ),
            Achievement(
                name: "Shutterbug",
                description: "Attach a photo to 10 drinks.",
                systemImage: "camera.fill",
                unlockedAt: nthDate(from: cans.filter { $0.photoData != nil }, threshold: 10, date: relevantDate)
            ),
            Achievement(
                name: "Wordsmith",
                description: "Add notes to 10 drinks.",
                systemImage: "note.text",
                unlockedAt: nthDate(from: cans.filter { !$0.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }, threshold: 10, date: relevantDate)
            ),
            Achievement(
                name: "Weekend Warrior",
                description: "Log drinks on both Saturday and Sunday of the same weekend.",
                systemImage: "calendar.day.timeline.left",
                unlockedAt: weekendWarriorDate(uniqueDrankDates)
            ),
            Achievement(
                name: "Monday Motivation",
                description: "Log any drink on a Monday.",
                systemImage: "calendar.badge.clock",
                unlockedAt: weekdayDrankDate(uniqueDrankDates, weekday: 2)
            ),
            Achievement(
                name: "The Librarian",
                description: "Create 20 unique tags.",
                systemImage: "books.vertical.fill",
                unlockedAt: uniqueTagCount >= 20 ? collectionEvidenceDate : nil
            ),
            Achievement(
                name: "Tag Team",
                description: "Add both an edition and a flavour tag to a single drink.",
                systemImage: "tag.circle.fill",
                unlockedAt: cans.filter { !$0.editionTags.isEmpty && !$0.flavourTags.isEmpty }.map(relevantDate).min()
            ),
            Achievement(
                name: "Variety Pack",
                description: "Have drinks from 10 different edition tags in your collection.",
                systemImage: "sparkles",
                unlockedAt: uniqueTagThresholdDate(from: cans, threshold: 10, keyPath: \.editionTags)
            ),
            Achievement(
                name: "One of Each",
                description: "Have at least one drink in all three statuses at the same time.",
                systemImage: "circle.grid.3x3.fill",
                unlockedAt: CanStatus.allCases.allSatisfy({ status in cans.contains { $0.status == status } }) ? collectionEvidenceDate : nil
            ),
            Achievement(
                name: "New Year, New Can",
                description: "Log a drink on January 1st of any year.",
                systemImage: "party.popper.fill",
                unlockedAt: newYearDrankDate(uniqueDrankDates)
            ),
            Achievement(
                name: "The Historian",
                description: "Have drank dates spanning more than 365 days apart.",
                systemImage: "clock.fill",
                unlockedAt: historianDate(uniqueDrankDates)
            ),
            Achievement(
                name: "Globetrotter",
                description: "Log a drink with a note mentioning a country.",
                systemImage: "globe.europe.africa.fill",
                unlockedAt: firstEvidenceDate(in: drankCans.filter { mentionsCountry($0.notes) })
            ),
            Achievement(
                name: "Size Queen",
                description: "Log a 500ml and a 250ml of the same flavour.",
                systemImage: "ruler.fill",
                unlockedAt: sizeQueenDate(drankCans)
            ),
            Achievement(
                name: "No Notes No Problem",
                description: "Have 20 drinks with zero notes.",
                systemImage: "text.badge.xmark",
                unlockedAt: nthDate(from: cans.filter { $0.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }, threshold: 20, date: relevantDate)
            ),
            Achievement(
                name: "Big Spender",
                description: "Accumulate £100 estimated total spend.",
                systemImage: "sterlingsign.circle.fill",
                unlockedAt: totalSpend >= 100 ? cumulativeSpendDate(cans, threshold: 100) : nil
            )
        ]
    }

    private func firstEvidenceDate(in cans: [Can]) -> Date? {
        cans.compactMap(\.dateDrank).min()
    }

    private func latestEvidenceDate(for cans: [Can]) -> Date? {
        cans.map(relevantDate).max()
    }

    private func nthDate(from cans: [Can], threshold: Int, date: (Can) -> Date) -> Date? {
        let dates = cans.map(date).sorted()
        guard dates.count >= threshold else { return nil }
        return dates[threshold - 1]
    }

    private func nthDate(from cans: [Can], threshold: Int, date: (Can) -> Date?) -> Date? {
        let dates = cans.compactMap(date).sorted()
        guard dates.count >= threshold else { return nil }
        return dates[threshold - 1]
    }

    private func drankDateGapDate(_ dates: [Date], minimumGapDays: Int) -> Date? {
        guard dates.count >= 2 else { return nil }
        for index in dates.indices.dropFirst() {
            let dayDelta = Calendar.current.dateComponents([.day], from: dates[index - 1], to: dates[index]).day ?? 0
            if dayDelta >= minimumGapDays { return dates[index] }
        }
        return nil
    }

    private func uniqueTagThresholdDate(from cans: [Can], threshold: Int, keyPath: KeyPath<Can, [Tag]>) -> Date? {
        var seenIDs: Set<PersistentIdentifier> = []
        let sortedCans = cans.sorted { relevantDate($0) < relevantDate($1) }

        for can in sortedCans {
            for tag in can[keyPath: keyPath] {
                seenIDs.insert(tag.persistentModelID)
            }
            if seenIDs.count >= threshold {
                return relevantDate(can)
            }
        }

        return nil
    }

    private func drankTagThresholdDate(from cans: [Can], threshold: Int, keyPath: KeyPath<Can, [Tag]>) -> Date? {
        var seenIDs: Set<PersistentIdentifier> = []
        let sortedCans = cans.compactMap { c -> (Can, Date)? in
            guard let d = c.dateDrank else { return nil }
            return (c, d)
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
        var total = 0
        let sorted = cans.compactMap { c -> (Can, Date)? in
            guard let d = c.dateDrank else { return nil }
            return (c, d)
        }.sorted { $0.1 < $1.1 }
        for (can, drankDate) in sorted {
            total += can.caffeineMilligrams
            if total >= threshold { return drankDate }
        }
        return nil
    }

    private func weekendWarriorDate(_ dates: [Date]) -> Date? {
        let calendar = Calendar.current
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
        dates.first { Calendar.current.component(.weekday, from: $0) == weekday }
    }

    private func newYearDrankDate(_ dates: [Date]) -> Date? {
        dates.first { date in
            let components = Calendar.current.dateComponents([.month, .day], from: date)
            return components.month == 1 && components.day == 1
        }
    }

    private func historianDate(_ dates: [Date]) -> Date? {
        guard let firstDate = dates.first else { return nil }
        return dates.first { date in
            (Calendar.current.dateComponents([.day], from: firstDate, to: date).day ?? 0) > 365
        }
    }

    private func consecutiveWeekDate(_ dates: [Date], minimumWeeks: Int) -> Date? {
        let calendar = Calendar.current
        let weeks = Dictionary(grouping: dates) { date in
            let components = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
            return WeekKey(year: components.yearForWeekOfYear ?? 0, week: components.weekOfYear ?? 0)
        }
        .map { key, dates in
            WeekDrankDate(key: key, date: dates.min() ?? .distantPast)
        }
        .sorted { $0.key.absoluteIndex < $1.key.absoluteIndex }

        guard weeks.count >= minimumWeeks else { return nil }

        var streak = 1
        for index in weeks.indices.dropFirst() {
            if weeks[index].key.absoluteIndex == weeks[index - 1].key.absoluteIndex + 1 {
                streak += 1
                if streak >= minimumWeeks {
                    return weeks[index].date
                }
            } else if weeks[index].key.absoluteIndex > weeks[index - 1].key.absoluteIndex + 1 {
                streak = 1
            }
        }
        return nil
    }

    private func cumulativeSpendDate(_ cans: [Can], threshold: Double) -> Date? {
        var total = 0.0
        for can in cans.sorted(by: { relevantDate($0) < relevantDate($1) }) {
            total += can.estimatedPrice
            if total >= threshold { return relevantDate(can) }
        }
        return nil
    }

    private func sizeQueenDate(_ cans: [Can]) -> Date? {
        var sizesByFlavour: [PersistentIdentifier: Set<CanSize>] = [:]
        var latestDateByFlavour: [PersistentIdentifier: Date] = [:]
        let sorted = cans.compactMap { c -> (Can, Date)? in
            guard let d = c.dateDrank else { return nil }
            return (c, d)
        }.sorted { $0.1 < $1.1 }
        for (can, drankDate) in sorted {
            for tag in can.flavourTags {
                sizesByFlavour[tag.persistentModelID, default: []].insert(can.displaySize)
                latestDateByFlavour[tag.persistentModelID] = drankDate
                if sizesByFlavour[tag.persistentModelID]?.isSuperset(of: [.ml250, .ml500]) == true {
                    return latestDateByFlavour[tag.persistentModelID]
                }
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

private struct Achievement: Identifiable {
    let name: String
    let description: String
    let systemImage: String
    let unlockedAt: Date?
    var isUnlocked: Bool { unlockedAt != nil }
    var id: String { name }
}

private struct WeekKey: Hashable {
    let year: Int
    let week: Int

    var absoluteIndex: Int {
        year * 53 + week
    }
}

private struct WeekDrankDate {
    let key: WeekKey
    let date: Date
}

private struct AchievementTile: View {
    let achievement: Achievement

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: achievement.systemImage)
                .font(.headline.weight(.bold))
                .foregroundStyle(achievement.isUnlocked ? Color.monsterGreen : Color.secondary)
                .frame(width: 34, height: 34)
                .background(
                    (achievement.isUnlocked ? Color.monsterGreen : Color.secondary).opacity(0.14),
                    in: RoundedRectangle(cornerRadius: 8)
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(achievement.name)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(achievement.isUnlocked ? Color.primary : Color.secondary)
                Text(achievement.description)
                    .font(.caption)
                    .foregroundStyle(Color.monsterSecondaryText)
                    .lineLimit(2)
                if let unlockedAt = achievement.unlockedAt {
                    Text("Unlocked \(unlockedAt.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.monsterGreen)
                } else {
                    Text("Locked")
                        .font(.caption2.weight(.semibold))
                        .hidden()
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 112, maxHeight: 112, alignment: .leading)
        .background(Color.monsterCardElevated.opacity(achievement.isUnlocked ? 1 : 0.55), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(achievement.isUnlocked ? Color.monsterGreen.opacity(0.25) : Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}
