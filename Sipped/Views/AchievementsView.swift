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
            SippedThemeBackground()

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
                .sippedScrollableBottomInset()
            }
        }
        .navigationTitle("Achievements")
        .sippedInlineNavigationTitle()
        .sippedNavBarStyle()
        .tint(.monsterGreen)
        .sippedThemeResponsive()
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "rosette")
                .font(.system(size: 64))
                .foregroundStyle(Color.monsterGreen)
            Text("No achievements yet")
                .font(.title2.weight(.bold))
                .foregroundStyle(Color.monsterPrimaryText)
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
    @State private var hasAppeared = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: achievement.systemImage)
                .font(.headline.weight(.bold))
                .foregroundStyle(achievement.isUnlocked ? Color.monsterOnAccent : Color.monsterSecondaryText)
                .frame(width: 40, height: 40)
                .background(
                    achievement.isUnlocked ? Color.monsterGreen : Color.monsterCard,
                    in: RoundedRectangle(cornerRadius: 10)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(achievement.isUnlocked ? Color.monsterGreen.opacity(0.7) : Color.monsterSurfaceStrokeStrong, lineWidth: 1)
                )
                .scaleEffect(achievement.isUnlocked && hasAppeared ? 1 : 0.96)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(achievement.name)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(achievement.isUnlocked ? Color.monsterPrimaryText : Color.monsterSecondaryText)
                    if achievement.isUnlocked {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.successGreen)
                    }
                }
                Text(achievement.description)
                    .font(.caption)
                    .foregroundStyle(Color.monsterSecondaryText)
                    .lineLimit(2)
                if let unlockedAt = achievement.unlockedAt {
                    Text("Unlocked \(unlockedAt.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.monsterGreen)
                } else if let progress = achievement.progress {
                    ProgressView(value: progress.fraction)
                        .tint(Color.monsterGreen)
                    Text(progress.label)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.monsterSecondaryText)
                } else {
                    Label("Locked", systemImage: "lock.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.monsterSecondaryText)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 128, alignment: .leading)
        .background(achievement.isUnlocked ? Color.monsterCardElevated : Color.monsterCard.opacity(0.62), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(achievement.isUnlocked ? Color.monsterGreen.opacity(0.38) : Color.monsterPrimaryText.opacity(0.1), lineWidth: achievement.isUnlocked ? 1.5 : 1)
        )
        .onAppear {
            // The badge settles in once per render, giving unlocked tiles a small celebratory pop without noisy repeats.
            withAnimation(.spring(response: 0.34, dampingFraction: 0.58)) {
                hasAppeared = true
            }
        }
    }
}
