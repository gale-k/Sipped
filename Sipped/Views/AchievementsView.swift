import SwiftUI
import SwiftData
#if canImport(UIKit)
import UIKit
#endif

struct AchievementsView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
    @Query private var cans: [Can]
    @Query(sort: \Tag.name) private var allTags: [Tag]

    @State private var searchText: String = ""
    @State private var selectedCategory: AchievementCategory? = nil
    @State private var visibilityFilter: AchievementVisibilityFilter = .all
    @State private var selectedAchievement: Achievement?
    @State private var celebratingAchievementIDs: Set<AchievementInstanceID> = []
    @State private var previousUnlockedIDs: Set<AchievementInstanceID> = []
    @State private var didSeedUnlockTracking = false
    @State private var consumedFocusPresentationID: UUID?
    @State private var achievementTileHeight: CGFloat = 0
    @StateObject private var snapshotCache = AchievementSnapshotCache()
    let scope: BrandScope
    let focusedAchievementID: AchievementInstanceID?
    let focusPresentationID: UUID

    init(
        scope: BrandScope = .allEnabled,
        focusedAchievementID: AchievementInstanceID? = nil,
        focusPresentationID: UUID = UUID()
    ) {
        self.scope = scope
        self.focusedAchievementID = focusedAchievementID
        self.focusPresentationID = focusPresentationID
    }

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
        let calendar = Calendar.current
        let revision = achievementSnapshotRevision(calendar: calendar)
        let dataSnapshot = snapshotCache.snapshot(revision: revision) {
            AchievementEngine.makeSnapshot(
                cans: cans,
                allTags: allTags,
                scope: scope,
                preferences: brandPreferencesController.document,
                calendar: calendar
            )
        }
        // Filtering the immutable snapshot keeps achievement truth and stored notification history
        // intact while every count, category and focus route uses the same visible achievement set.
        let snapshot = WishlistFeatureVisibility.achievementSnapshot(
            dataSnapshot,
            isEnabled: wishlistFeaturesEnabled
        )
        let visibleAchievements = filteredAchievements(from: snapshot)
        let groupedAchievements = groupedAchievements(from: visibleAchievements)
        let nearCompletionAchievements = nearCompletionAchievements(from: visibleAchievements)
        let filterSignature = unlockSignature(for: snapshot)

        ZStack {
            SippedThemeBackground()

            if snapshot.achievements.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        scopeHeader
                        overviewCard(snapshot: snapshot, visibleAchievements: visibleAchievements)

                        categoryPicker(snapshot: snapshot)

                        filterBar(snapshot: snapshot, visibleCount: visibleAchievements.count)

                        if !nearCompletionAchievements.isEmpty {
                            nearCompletionSection(nearCompletionAchievements)
                        }

                        if groupedAchievements.isEmpty {
                            filteredEmptyState
                        } else {
                            ForEach(groupedAchievements) { section in
                                achievementCategorySection(section)
                            }
                        }
                    }
                    .sippedPrimaryContentLayout(topPadding: 16, bottomPadding: 16)
                }
                // Navigation-bar drawers only exist on iOS, so macOS falls back to the default search affordance.
                #if os(iOS)
                .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search achievements")
                #else
                .searchable(text: $searchText, prompt: "Search achievements")
                #endif
                .sippedScrollableBottomInset(SippedScrollableChrome.floatingTabBarClearance)
            }
        }
        .navigationTitle("Achievements")
        .sippedInlineNavigationTitle()
        .sippedNavBarStyle()
        .sippedThemeTint()
        .sippedThemeResponsive()
        .sheet(item: $selectedAchievement) { achievement in
            AchievementDetailSheet(
                achievement: achievement,
                scopeName: achievementScopeName(
                    achievement,
                    preferences: brandPreferencesController.document
                )
            )
        }
        .task(id: filterSignature) {
            trackUnlockTransitions(snapshot)
        }
        .onPreferenceChange(AchievementTileHeightPreferenceKey.self) { measuredHeight in
            // Retaining the largest measured value makes every grid section use one card height,
            // including rows mounted later by LazyVGrid as the person scrolls.
            if measuredHeight > achievementTileHeight {
                achievementTileHeight = measuredHeight
            }
        }
        .task(id: focusPresentationID) {
            guard consumedFocusPresentationID != focusPresentationID,
                  let focusedAchievementID else { return }
            // Each inbound tap gets one presentation nonce. Data refreshes keep the nonce stable,
            // while a repeated tap on the same exact route receives a fresh nonce and reopens.
            consumedFocusPresentationID = focusPresentationID
            selectedAchievement = snapshot.achievements.first { $0.id == focusedAchievementID }
        }
    }

    private func achievementSnapshotRevision(calendar: Calendar) -> Int {
        var hasher = Hasher()
        hasher.combine(AchievementSnapshotCache.revision(
            cans: cans,
            tags: allTags,
            calendar: calendar
        ))
        hasher.combine(scope)
        // Only enablement and logical order determine which reusable instances appear. Fridge
        // visibility and theme choices are appearance inputs and must not recalculate truth.
        for preference in brandPreferencesController.document.orderedBrands {
            hasher.combine(preference.brandIDRaw)
            hasher.combine(preference.isEnabled)
            hasher.combine(preference.logicalOrder)
        }
        return hasher.finalize()
    }

    private var scopeHeader: some View {
        let name = BrandScopePresentation.displayName(
            for: scope,
            preferences: brandPreferencesController.document
        )
        return Label(name, systemImage: scope.brandID == nil ? "square.stack.3d.up.fill" : "tag.fill")
            .font(.subheadline.weight(.bold))
            .foregroundStyle(SippedThemeColor.accentText)
            .accessibilityLabel("Achievement scope: \(name)")
    }

    private func overviewCard(snapshot: AchievementSnapshot, visibleAchievements: [Achievement]) -> some View {
        let unlockProgress = Double(snapshot.unlockedCount) / Double(max(snapshot.achievements.count, 1))
        let nearCompletionCount = snapshot.achievements.filter { achievement in
            guard !achievement.isUnlocked, let progress = achievement.progress else { return false }
            return progress.fraction >= 0.75
        }.count

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    Circle()
                        .fill(SippedThemeColor.accent.opacity(0.16))
                    Image(systemName: "rosette")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(SippedThemeColor.accentText)
                }
                .frame(width: 56, height: 56)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Overview")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .textCase(.uppercase)
                    Text("\(snapshot.unlockedCount) unlocked")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(SippedThemeColor.primaryText)
                    Text("\(snapshot.achievements.count - snapshot.unlockedCount) still locked, \(nearCompletionCount) almost there")
                        .font(.subheadline)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }

                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: unlockProgress)
                    .tint(SippedThemeColor.accent)
                HStack {
                    Text("Showing \(visibleAchievements.count) achievements with the current filters")
                        .font(.caption)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                    Spacer()
                    Text("\(Int(unlockProgress * 100))% complete")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(SippedThemeColor.accentText)
                }
            }

            HStack(spacing: 10) {
                statPill(title: "Unlocked", value: "\(snapshot.unlockedCount)")
                statPill(title: "Locked", value: "\(snapshot.achievements.count - snapshot.unlockedCount)")
                statPill(title: "Near", value: "\(nearCompletionCount)")
            }
        }
        .padding(16)
        .background(
            SippedLinearGradient(
                colors: [
                    SippedThemeColor.elevatedCard,
                    SippedThemeColor.card
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 20)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(SippedThemeColor.accent.opacity(0.18), lineWidth: 1)
        )
    }

    private func statPill(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2.weight(.bold))
                .foregroundStyle(SippedThemeColor.secondaryText)
                .textCase(.uppercase)
            Text(value)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(SippedThemeColor.primaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(SippedThemeColor.surfaceStroke.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }

    private func categoryPicker(snapshot: AchievementSnapshot) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                categoryChip(
                    title: "All",
                    icon: "circle.grid.3x3.fill",
                    count: snapshot.achievements.count,
                    isSelected: selectedCategory == nil
                ) {
                    selectedCategory = nil
                }

                ForEach(AchievementCategory.allCases) { category in
                    categoryChip(
                        title: category.title,
                        icon: category.symbolName,
                        count: snapshot.achievements.filter { $0.category == category }.count,
                        isSelected: selectedCategory == category
                    ) {
                        selectedCategory = category
                    }
                }
            }
            .padding(.vertical, 2)
            // Extra trailing room lets the final chip scroll beyond the fade and become fully
            // readable, while target layout snaps completed drags to whole category chips.
            .padding(.trailing, 28)
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .mask {
            HStack(spacing: 0) {
                Rectangle()
                // A short fade communicates horizontal continuation without hard-clipping the
                // next category name at the viewport edge.
                LinearGradient(
                    colors: [.black, .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 28)
            }
        }
    }

    private func categoryChip(
        title: String,
        icon: String,
        count: Int,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.caption.weight(.bold))
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text("\(count)")
                    .font(.caption.weight(.bold))
                    .padding(.vertical, 2)
                    .padding(.horizontal, 6)
                    .background(SippedThemeColor.card.opacity(0.7), in: Capsule())
            }
            .foregroundStyle(isSelected ? SippedThemeColor.onAccent : SippedThemeColor.primaryText)
            .padding(.vertical, 10)
            .padding(.horizontal, 14)
            .background(isSelected ? SippedThemeColor.accent : SippedThemeColor.card, in: Capsule())
            .overlay(
                Capsule()
                    .stroke(
                        isSelected
                            ? AnyShapeStyle(Color.clear)
                            : AnyShapeStyle(SippedThemeColor.strongSurfaceStroke),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        // A title-based identifier keeps simulator checks stable when the visible accessibility
        // label also includes the dynamic achievement count rendered inside the chip.
        .accessibilityIdentifier("achievement.category.\(title.lowercased())")
    }

    private func filterBar(snapshot: AchievementSnapshot, visibleCount: Int) -> some View {
        let lockedCount = snapshot.achievements.filter { !$0.isUnlocked }.count
        let unlockedCount = snapshot.unlockedCount

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Filters")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(SippedThemeColor.primaryText)
                Spacer()
                if selectedCategory != nil || !searchText.isEmpty || visibilityFilter != .all {
                    Button("Clear") {
                        // Resetting the filters brings the full achievement set back without touching the data snapshot.
                        selectedCategory = nil
                        searchText = ""
                        visibilityFilter = .all
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.accentText)
                }
            }

            Picker("Achievement status", selection: $visibilityFilter) {
                ForEach(AchievementVisibilityFilter.allCases) { filter in
                    Text(filter.title).tag(filter)
                }
            }
            .pickerStyle(.segmented)

            HStack(spacing: 10) {
                statPill(title: "Visible", value: "\(visibleCount)")
                statPill(title: "Unlocked", value: "\(unlockedCount)")
                statPill(title: "Locked", value: "\(lockedCount)")
            }
        }
        .padding(16)
        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(SippedThemeColor.surfaceStroke.opacity(0.7), lineWidth: 1)
        )
    }

    private func nearCompletionSection(_ achievements: [Achievement]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Near completion", systemImage: "sparkles")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(SippedThemeColor.primaryText)
                Spacer()
                Text("\(achievements.count)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(SippedThemeColor.accentText)
                    .padding(.vertical, 4)
                    .padding(.horizontal, 8)
                    .background(SippedThemeColor.accent.opacity(0.14), in: Capsule())
            }

            LazyVGrid(columns: achievementColumns, spacing: 12) {
                ForEach(achievements) { achievement in
                    AchievementTile(
                        achievement: achievement,
                        scopeName: achievementScopeName(
                            achievement,
                            preferences: brandPreferencesController.document
                        ),
                        equalizedHeight: achievementTileHeight,
                        isCelebrating: celebratingAchievementIDs.contains(achievement.id)
                    ) {
                        selectedAchievement = achievement
                    }
                }
            }
        }
        .padding(16)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(SippedThemeColor.accent.opacity(0.14), lineWidth: 1)
        )
    }

    private func achievementCategorySection(_ section: AchievementSection) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(section.category.title, systemImage: section.category.symbolName)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(SippedThemeColor.primaryText)
                Spacer()
                Text("\(section.achievements.count)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(SippedThemeColor.secondaryText)
            }

            LazyVGrid(columns: achievementColumns, spacing: 12) {
                ForEach(section.achievements) { achievement in
                    AchievementTile(
                        achievement: achievement,
                        scopeName: achievementScopeName(
                            achievement,
                            preferences: brandPreferencesController.document
                        ),
                        equalizedHeight: achievementTileHeight,
                        isCelebrating: celebratingAchievementIDs.contains(achievement.id)
                    ) {
                        selectedAchievement = achievement
                    }
                }
            }
        }
        .padding(16)
        .background(SippedThemeColor.card.opacity(0.72), in: RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(SippedThemeColor.surfaceStroke.opacity(0.8), lineWidth: 1)
        )
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "rosette")
                .font(.system(size: 64))
                .foregroundStyle(SippedThemeColor.accentText)
            Text("No achievements yet")
                .font(.title2.weight(.bold))
                .foregroundStyle(SippedThemeColor.primaryText)
            Text("Add some cans to start unlocking achievements.")
                .font(.subheadline)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
    }

    private var filteredEmptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(SippedThemeColor.accentText)
            Text("No achievements match those filters")
                .font(.headline.weight(.bold))
                .foregroundStyle(SippedThemeColor.primaryText)
            Text("Try another category, clear the status filter, or search something broader.")
                .font(.subheadline)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 18))
    }

    private func filteredAchievements(from snapshot: AchievementSnapshot) -> [Achievement] {
        snapshot.achievements.filter { achievement in
            guard matchesSearch(achievement) else { return false }
            guard matchesCategory(achievement) else { return false }
            guard matchesVisibilityFilter(achievement) else { return false }
            return true
        }
    }

    private func groupedAchievements(from achievements: [Achievement]) -> [AchievementSection] {
        let orderedCategories = AchievementCategory.allCases.filter { category in
            achievements.contains { $0.category == category }
        }

        return orderedCategories.map { category in
            AchievementSection(
                category: category,
                achievements: achievements.filter { $0.category == category }
            )
        }
    }

    private func nearCompletionAchievements(from achievements: [Achievement]) -> [Achievement] {
        achievements.filter { achievement in
            guard !achievement.isUnlocked, let progress = achievement.progress else { return false }
            return progress.fraction >= 0.75
        }
        .sorted { lhs, rhs in
            let lhsProgress = lhs.progress?.fraction ?? 0
            let rhsProgress = rhs.progress?.fraction ?? 0
            if lhsProgress == rhsProgress { return lhs.name < rhs.name }
            return lhsProgress > rhsProgress
        }
    }

    private func matchesSearch(_ achievement: Achievement) -> Bool {
        guard !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return true }

        let query = searchText.lowercased()
        return achievement.name.lowercased().contains(query)
            || achievement.description.lowercased().contains(query)
            || achievement.category.title.lowercased().contains(query)
            || achievementScopeName(
                achievement,
                preferences: brandPreferencesController.document
            ).lowercased().contains(query)
    }

    private func matchesCategory(_ achievement: Achievement) -> Bool {
        guard let selectedCategory else { return true }
        return achievement.category == selectedCategory
    }

    private func matchesVisibilityFilter(_ achievement: Achievement) -> Bool {
        switch visibilityFilter {
        case .all:
            return true
        case .locked:
            return !achievement.isUnlocked
        case .unlocked:
            return achievement.isUnlocked
        }
    }

    private func unlockSignature(for snapshot: AchievementSnapshot) -> String {
        // The signature is tiny but stable, so SwiftUI only re-runs our unlock tracker when the data actually changes.
        snapshot.achievements
            .map { achievement in
                let timestamp = achievement.unlockedAt?.timeIntervalSince1970 ?? -1
                return "\(achievement.id.stableRawValue)-\(timestamp)"
            }
            .joined(separator: "|")
    }

    private func trackUnlockTransitions(_ snapshot: AchievementSnapshot) {
        let unlockedIDs = Set(snapshot.achievements.filter(\.isUnlocked).map(\.id))

        if !didSeedUnlockTracking {
            // We seed the baseline from the current data first so pre-existing unlocks do not fire celebratory effects.
            previousUnlockedIDs = unlockedIDs
            didSeedUnlockTracking = true
            return
        }

        let newlyUnlocked = unlockedIDs.subtracting(previousUnlockedIDs)
        previousUnlockedIDs = unlockedIDs

        guard !newlyUnlocked.isEmpty else { return }

        celebratingAchievementIDs.formUnion(newlyUnlocked)
        playUnlockHaptic()

        Task { @MainActor in
            // The badge pop stays on screen just long enough to read as a reward instead of a blink.
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            celebratingAchievementIDs.subtract(newlyUnlocked)
        }
    }

    private func playUnlockHaptic() {
#if canImport(UIKit)
        // A success haptic gives the unlock a short, satisfying hit without overpowering the visual burst.
        let notificationGenerator = UINotificationFeedbackGenerator()
        notificationGenerator.notificationOccurred(.success)
#endif
    }
}

func achievementScopeName(
    _ achievement: Achievement,
    preferences: BrandPreferencesDocument
) -> String {
    // Reusable achievements retain a stable BrandID, while their visible identity comes from the
    // saved preference document so user-created brands never fall through to the registry fallback.
    switch achievement.scope {
    case .global:
        return "Lifetime global"
    case .brand(let brandID):
        return BrandScopePresentation.displayName(
            for: .brand(brandID),
            preferences: preferences
        )
    }
}

private struct AchievementTile: View {
    let achievement: Achievement
    let scopeName: String
    let equalizedHeight: CGFloat
    let isCelebrating: Bool
    let action: () -> Void

    @State private var badgeScale: CGFloat = 1
    @State private var sparkleOpacity: Double = 0
    @State private var sparkleOffset: CGFloat = 0

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                achievementHeader

                // With the icon moved into its own top row, the description receives the complete
                // card width instead of wrapping inside the former narrow trailing column.
                Text(achievement.description)
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Spacer(minLength: 0)

                achievementProgressRow
            }
            .padding(12)
            .frame(
                maxWidth: .infinity,
                minHeight: equalizedHeight > 0 ? equalizedHeight : nil,
                alignment: .topLeading
            )
            .background {
                GeometryReader { geometry in
                    // The preference only grows to the page's natural maximum, avoiding fixed
                    // heights that would clip longer copy or larger accessibility text.
                    Color.clear.preference(
                        key: AchievementTileHeightPreferenceKey.self,
                        value: geometry.size.height
                    )
                }
            }
            .background(
                achievement.isUnlocked
                    ? SippedThemeColor.elevatedCard
                    : SippedThemeColor.card.opacity(0.62),
                in: RoundedRectangle(cornerRadius: 12)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(
                        achievement.isUnlocked
                            ? SippedThemeColor.accent.opacity(0.38)
                            : SippedThemeColor.primaryText.opacity(0.1),
                        lineWidth: achievement.isUnlocked ? 1.5 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("achievement.card.\(achievement.id.stableRawValue)")
        .onChange(of: isCelebrating) { _, newValue in
            guard newValue else { return }
            runCelebrationAnimation()
        }
    }

    private var achievementHeader: some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack {
                if isCelebrating {
                    // The extra sparkles sit behind the badge so the unlock reads as a quick burst, not a full-screen effect.
                    unlockedSparkles
                }

                Image(systemName: achievement.systemImage)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(
                        achievement.isUnlocked
                            ? SippedThemeColor.onAccent
                            : SippedThemeColor.secondaryText
                    )
                    .frame(width: 40, height: 40)
                    .background(
                        achievement.isUnlocked ? SippedThemeColor.accent : SippedThemeColor.card,
                        in: RoundedRectangle(cornerRadius: 10)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(
                                achievement.isUnlocked
                                    ? SippedThemeColor.accent.opacity(0.7)
                                    : SippedThemeColor.strongSurfaceStroke,
                                lineWidth: 1
                            )
                    )
                    .scaleEffect((achievement.isUnlocked ? 1 : 0.96) * badgeScale)
                    .shadow(
                        color: SippedThemeColor.accent.opacity(
                            achievement.isUnlocked ? (isCelebrating ? 0.35 : 0.16) : 0
                        ),
                        radius: isCelebrating ? 10 : 0
                    )
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(achievement.name)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(
                            achievement.isUnlocked
                                ? SippedThemeColor.primaryText
                                : SippedThemeColor.secondaryText
                        )
                    if achievement.isUnlocked {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(SippedThemeColor.successText)
                    }
                }

                Text(scopeName)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(SippedThemeColor.accentText)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var achievementProgressRow: some View {
        if let progress = achievement.progress {
            // A horizontal progress footer keeps both the bar and its value on the last full-width
            // line for locked and unlocked cards alike.
            HStack(spacing: 8) {
                ProgressView(value: progress.fraction)
                    .tint(SippedThemeColor.accent)
                    .frame(maxWidth: .infinity)

                Text(progress.label)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(SippedThemeColor.secondaryText)
            }
            .frame(maxWidth: .infinity)
        } else {
            HStack {
                if let unlockedAt = achievement.unlockedAt {
                    Label(
                        "Unlocked \(unlockedAt.formatted(date: .abbreviated, time: .omitted))",
                        systemImage: "checkmark.seal.fill"
                    )
                    .foregroundStyle(SippedThemeColor.accentText)
                } else {
                    Label("Locked", systemImage: "lock.fill")
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }
                Spacer(minLength: 0)
            }
            .font(.caption2.weight(.semibold))
            .frame(maxWidth: .infinity)
        }
    }

    private var unlockedSparkles: some View {
        ZStack {
            Image(systemName: "sparkles")
                .font(.caption.weight(.bold))
                .foregroundStyle(SippedThemeColor.accentText)
                .offset(x: -16, y: -14 - sparkleOffset)
                .opacity(sparkleOpacity)

            Image(systemName: "sparkles")
                .font(.caption.weight(.bold))
                .foregroundStyle(SippedThemeColor.accentText)
                .offset(x: 16, y: -12 - sparkleOffset)
                .opacity(sparkleOpacity)
        }
    }

    private func runCelebrationAnimation() {
        sparkleOpacity = 0
        sparkleOffset = 0

        withAnimation(.spring(response: 0.24, dampingFraction: 0.55)) {
            badgeScale = 1.18
            sparkleOpacity = 1
            sparkleOffset = 6
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.74)) {
                badgeScale = 1
                sparkleOffset = 0
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
            withAnimation(.easeOut(duration: 0.22)) {
                sparkleOpacity = 0
            }
        }
    }
}

private struct AchievementTileHeightPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct AchievementDetailSheet: View {
    let achievement: Achievement
    let scopeName: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerCard

                detailCard(title: "About", systemImage: "info.circle.fill") {
                    Text(achievement.description)
                        .font(.body)
                        .foregroundStyle(SippedThemeColor.primaryText)
                }

                if let progress = achievement.progress, !achievement.isUnlocked {
                    detailCard(title: "Progress", systemImage: "chart.line.uptrend.xyaxis") {
                        VStack(alignment: .leading, spacing: 10) {
                            ProgressView(value: progress.fraction)
                                .tint(SippedThemeColor.accent)
                            Text(progress.label)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(SippedThemeColor.secondaryText)
                            Text("You're \(Int(progress.fraction * 100))% of the way there.")
                                .font(.caption)
                                .foregroundStyle(SippedThemeColor.secondaryText)
                        }
                    }
                }

                if achievement.isUnlocked {
                    detailCard(title: "Unlocked", systemImage: "checkmark.seal.fill") {
                        Text("Unlocked on \(achievement.unlockedAt?.formatted(date: .long, time: .omitted) ?? "an earlier date").")
                            .font(.body)
                            .foregroundStyle(SippedThemeColor.primaryText)
                    }
                } else {
                    detailCard(title: "Status", systemImage: "lock.fill") {
                        Text("Locked for now. Keep using the app and this one will light up when you hit the requirement.")
                            .font(.body)
                            .foregroundStyle(SippedThemeColor.primaryText)
                    }
                }
            }
            .padding()
        }
        .background(SippedThemeColor.card)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(SippedThemeColor.accent.opacity(0.16))
                    Image(systemName: achievement.systemImage)
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(achievement.isUnlocked ? SippedThemeColor.accent : SippedThemeColor.secondaryText)
                }
                .frame(width: 60, height: 60)

                VStack(alignment: .leading, spacing: 4) {
                    Text(achievement.name)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(SippedThemeColor.primaryText)
                    Text(achievement.category.title)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(SippedThemeColor.accentText)
                        .textCase(.uppercase)
                    Text(scopeName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }

                Spacer()
            }

            HStack(spacing: 10) {
                statusPill
                if let progress = achievement.progress, !achievement.isUnlocked {
                    Text(progress.label)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .padding(.vertical, 6)
                        .padding(.horizontal, 10)
                        .background(SippedThemeColor.card.opacity(0.8), in: Capsule())
                }
            }
        }
        .padding(16)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(SippedThemeColor.accent.opacity(0.14), lineWidth: 1)
        )
    }

    private var statusPill: some View {
        Group {
            if achievement.isUnlocked {
                Label("Unlocked", systemImage: "checkmark.circle.fill")
            } else {
                Label("Locked", systemImage: "lock.fill")
            }
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(achievement.isUnlocked ? SippedThemeColor.success : SippedThemeColor.secondaryText)
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(SippedThemeColor.card.opacity(0.8), in: Capsule())
    }

    private func detailCard<Content: View>(
        title: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: systemImage)
                .font(.headline.weight(.bold))
                .foregroundStyle(SippedThemeColor.primaryText)

            content()
        }
        .padding(16)
        // Sibling sections share one visual lane even when one contains only a short sentence.
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(SippedThemeColor.surfaceStroke.opacity(0.8), lineWidth: 1)
        )
        // Treat the visual card as an accessibility container while preserving its children, so
        // assistive technologies receive a coherent group and tests can inspect the full bounds.
        .accessibilityElement(children: .contain)
        // A stable identifier avoids depending on body copy or a particular achievement record.
        .accessibilityIdentifier("achievement.detail.\(title)")
    }
}

private struct AchievementSection: Identifiable {
    let category: AchievementCategory
    let achievements: [Achievement]

    var id: String { category.id }
}

private enum AchievementVisibilityFilter: String, CaseIterable, Identifiable {
    case all
    case unlocked
    case locked

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .unlocked: "Unlocked"
        case .locked: "Locked"
        }
    }
}

#Preview {
    AchievementsView(scope: .brand(.monsterEnergy))
        .modelContainer(SippedStoreConfiguration.makePreviewContainer())
        .environmentObject(BrandPreferencesController(document: .defaultDocument()))
}
