import SwiftUI
import SwiftData

struct AchievementsView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Query private var cans: [Can]
    @Query(sort: \Tag.name) private var allTags: [Tag]

    private var achievementColumns: [GridItem] {
        if horizontalSizeClass == .compact {
            return [
                GridItem(.flexible(minimum: 120), spacing: 12),
                GridItem(.flexible(minimum: 120), spacing: 12)
            ]
        }

        return [
            GridItem(.adaptive(minimum: 240, maximum: 340), spacing: 12)
        ]
    }

    var body: some View {
        let snapshot = AchievementEngine.makeSnapshot(cans: cans, allTags: allTags)

        ZStack {
            Color.monsterBackground.ignoresSafeArea()

            if cans.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 8) {
                            Image(systemName: "rosette")
                                .foregroundStyle(Color.monsterGreen)
                            Text("\(snapshot.unlockedCount) of \(snapshot.achievements.count) unlocked")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                        }
                        .padding(.horizontal)

                        LazyVGrid(columns: achievementColumns, spacing: 12) {
                            ForEach(snapshot.achievements) { achievement in
                                AchievementTile(achievement: achievement)
                            }
                        }
                        .padding(.horizontal)
                    }
                    .padding(.vertical)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .navigationTitle("Achievements")
        .sippedInlineNavigationTitle()
        .sippedNavBarStyle()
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
