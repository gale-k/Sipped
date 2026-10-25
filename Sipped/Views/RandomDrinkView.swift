import SwiftUI
import SwiftData

struct RandomDrinkView: View {
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
    @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
    @Query private var allCans: [Can]

    @State private var filter: CollectionFilter = CollectionFilter()
    @State private var showingFilters: Bool = false
    @State private var selectedCan: Can?
    @State private var rouletteCan: Can?
    @State private var selectedOccasion: String?
    @State private var recommendationEvidence: OccasionRecommendationEvidence?
    @State private var isShuffling = false
    @State private var shuffleTask: Task<Void, Never>?
    @State private var trackingSelectionHint: TrackingRouteSelectionHint?
    @Binding var navigationPath: [AppRoute]
    let brandScope: BrandScope
    let selectScope: (BrandScope) -> Void
    let manageBrands: () -> Void
    let showsNavigationChrome: Bool
    let dismiss: (() -> Void)?

    init(
        navigationPath: Binding<[AppRoute]>,
        brandScope: BrandScope = .allEnabled,
        selectScope: @escaping (BrandScope) -> Void = { _ in },
        manageBrands: @escaping () -> Void = {},
        showsNavigationChrome: Bool = true,
        dismiss: (() -> Void)? = nil
    ) {
        self._navigationPath = navigationPath
        self.brandScope = brandScope
        self.selectScope = selectScope
        self.manageBrands = manageBrands
        self.showsNavigationChrome = showsNavigationChrome
        self.dismiss = dismiss
    }

    private var cans: [Can] {
        allCans.filter {
            brandScope.includes(
                brandID: $0.resolvedBrandID,
                preferences: brandPreferencesController.document
            )
        }
    }

    private var canNavigationPath: Binding<[Can]> {
        CanNavigationPathBindingAdapter.binding(
            appRoutes: $navigationPath,
            resolveCan: { brandID, backupID in
                // Random remains scoped to its eligible cans while route publication stays atomic.
                uniqueTrackingRecord(
                    brandID: brandID,
                    backupID: backupID,
                    selectionHint: trackingSelectionHint,
                    in: cans
                )
            },
            didSetCanPath: { newPath in
                // Previous/Next changes the live selected row before publishing its durable route.
                trackingSelectionHint = newPath.last.map(TrackingRouteSelectionHint.init(can:))
            }
        )
    }

    private func openTrackedDrink(_ can: Can) {
        // Possible Picks and the final shuffle result both hold an exact SwiftData object. Retain
        // that store-local identity so duplicate legacy UUIDs remain individually navigable.
        trackingSelectionHint = TrackingRouteSelectionHint(can: can)
        navigationPath.append(
            .drink(brandID: can.resolvedBrandID, backupID: can.backupID)
        )
    }

    private var matchingCans: [Can] {
        filter.apply(to: cans)
    }

    private var availableOccasions: [String] {
        // Only offer contexts the user has actually logged, preserving the personal vocabulary of
        // their collection instead of presenting unused presets as if evidence already existed.
        OccasionRecommendationEngine.loggedOccasions(in: cans.flatMap(\.displayOccasionTags))
    }

    private func matchCountText(for count: Int) -> String {
        "\(count) match\(count == 1 ? "" : "es")"
    }

    // During the shuffle animation we surface the temporary roulette pick, then settle on the final can.
    private var displayedCan: Can? {
        selectedCan ?? rouletteCan
    }

    // The hero starts as an invitation to pick, then becomes the featured result once selection begins.
    private var showsResultHero: Bool {
        displayedCan != nil
    }

    var body: some View {
        Group {
            if showsNavigationChrome {
                navigableRandomScreen
            } else {
                randomScreenContent
            }
        }
        .sippedThemeTint()
        .sippedThemeResponsive()
        .onChange(of: filter) { _, _ in
            // A result must always belong to the current filters, not a candidate list captured
            // before the user changed the sheet.
            cancelShuffle(clearingResult: true)
        }
        .onChange(of: selectedOccasion) { _, _ in
            // A result and its explanation belong to the context under which they were calculated.
            cancelShuffle(clearingResult: true)
        }
        .onChange(of: brandScope) { _, _ in
            // A roulette result belongs to the scope that produced it. Clearing both the final
            // and in-flight choices prevents a stale brand result remaining actionable.
            cancelShuffle(clearingResult: true)
        }
        .onDisappear {
            cancelShuffle()
        }
    }

    private var navigableRandomScreen: some View {
        let matches = matchingCans

        return NavigationStack(path: $navigationPath) {
            randomScreenContent
                .navigationTitle("Random")
                .sippedInlineNavigationTitle()
                .toolbar {
                    if let dismiss {
                        // Fridge owns this modal presentation, so Random exposes an explicit close
                        // action without coupling its reusable selection content to RootView.
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close", action: dismiss)
                        }
                    }

                    ToolbarItem(placement: .principal) {
                        BrandScopeSwitcher(
                            scope: brandScope,
                            includesAllEnabled: true,
                            select: selectScope,
                            manageBrands: manageBrands
                        )
                    }

                }
                .navigationDestination(for: AppRoute.self) { route in
                    AnyView(Group {
                      if case .drink(let brandID, let backupID) = route,
                         let can = uniqueTrackingRecord(
                             brandID: brandID,
                             backupID: backupID,
                             selectionHint: trackingSelectionHint,
                             in: cans
                         ) {
                          CanDetailView(
                              can: can,
                              cans: matches.filter { $0.resolvedBrandID == brandID },
                              allCans: cans.filter { $0.resolvedBrandID == brandID },
                              navigationPath: canNavigationPath
                          )
                      } else {
                          UnsupportedAppRouteView(fallbackMessage: "This random-selection destination is unavailable.")
                      }
                    })
                }
                .sheet(isPresented: $showingFilters) {
                    FilterSortSheet(
                        filter: $filter,
                        showsSort: false,
                        brandScope: brandScope
                    )
                }
                .sippedNavBarStyle()
        }
    }

    private var randomScreenContent: some View {
        let matches = matchingCans

        return ScrollView {
            LazyVStack(spacing: 18) {
                randomPickerCard(matches: matches)
                if let displayCan = displayedCan {
                    resultCard(can: displayCan, isFinal: selectedCan != nil && !isShuffling)
                        .transition(
                            .move(edge: .bottom)
                                .combined(with: .opacity)
                                .combined(with: .scale(scale: 0.98))
                        )
                }
                filterSummaryCard(matchCount: matches.count)
                matchingPreview(matches: matches)
            }
            // Random is a card-oriented Fridge flow, so it shares the same responsive page lane as
            // the three root tabs and will inherit future layout-token changes automatically.
            .sippedPrimaryContentLayout()
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.86), value: showsResultHero)
        // The shared inset keeps the last result card above the floating tab bar without carving
        // out a huge empty buffer at the bottom of the screen.
        .sippedScrollableBottomInset()
        // Paint the full random picker surface so the selected theme shows behind every card.
        .sippedScreenBackground()
    }

    private func randomPickerCard(matches: [Can]) -> some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(SippedThemeColor.accent.opacity(0.14))
                    .frame(width: 104, height: 104)
                Image(systemName: "shuffle.circle.fill")
                    .font(.system(size: 72, weight: .bold))
                    .foregroundStyle(SippedThemeColor.accentText)
                    .rotationEffect(.degrees(isShuffling ? 18 : 0))
                    .scaleEffect(isShuffling ? 1.08 : 1)
            }
            .animation(.spring(response: 0.2, dampingFraction: 0.55).repeatCount(isShuffling ? 6 : 1, autoreverses: true), value: isShuffling)

            VStack(spacing: 6) {
                Text(isShuffling ? "Shuffling..." : "Pick a drink")
                    .font(.title2.weight(.bold))
                Text(filter.isActive ? "Random will choose from your filtered matches." : "Add filters to narrow down what random can pick.")
                    .font(.subheadline)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .multilineTextAlignment(.center)
            }


            occasionPicker

            if !showsResultHero {
                // The intro card keeps the original first-pick action, then steps out once a result exists.
                Button(action: startShuffle) {
                    Label("Pick a Drink", systemImage: "shuffle")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .sippedPrimaryAction()
                .disabled(matches.isEmpty || isShuffling)
            }

            if matches.isEmpty {
                Text(cans.isEmpty ? "Add cans before using random." : "No drinks match these filters.")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(SippedThemeColor.secondaryText)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .sippedCardStyle()
    }

    private var occasionPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("What is this for?")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SippedThemeColor.primaryText)

            Menu {
                Button {
                    selectedOccasion = nil
                } label: {
                    Label("Any Occasion", systemImage: selectedOccasion == nil ? "checkmark" : "shuffle")
                }

                if !availableOccasions.isEmpty {
                    Divider()
                    ForEach(availableOccasions, id: \.self) { occasion in
                        // A newly arrived case variant still represents the selected context.
                        let isSelected = selectedOccasion.map(OccasionRecommendationEngine.normalisedOccasion)
                            == OccasionRecommendationEngine.normalisedOccasion(occasion)
                        Button {
                            if !isSelected { selectedOccasion = occasion }
                        } label: {
                            Label(occasionDisplayName(occasion), systemImage: isSelected ? "checkmark" : occasionIcon(for: occasion))
                        }
                    }
                }
            } label: {
                HStack {
                    Label(
                        selectedOccasion.map(occasionDisplayName) ?? "Any Occasion",
                        systemImage: selectedOccasion.map(occasionIcon) ?? "shuffle"
                    )
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption.weight(.bold))
                }
                .frame(maxWidth: .infinity)
            }
            .sippedSecondaryAction()
            .accessibilityLabel("Occasion preference")
            .accessibilityValue(selectedOccasion.map(occasionDisplayName) ?? "Any occasion")

            Text(availableOccasions.isEmpty
                 ? "Log an occasion on a consumed drink to unlock context-aware picks."
                 : "Choose one of your logged occasions, or keep normal random selection.")
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func resultCard(can: Can, isFinal: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                resultPhoto(for: can)

                VStack(alignment: .leading, spacing: 8) {
                    Text(isFinal ? randomResultCaption(for: can) : "Shuffling through...")
                        .font(.caption.weight(.bold))
                        .textCase(.uppercase)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                    Text(can.name)
                        .accessibilityIdentifier("random.result.name")
                        .font(.title3.weight(.heavy))
                        .foregroundStyle(SippedThemeColor.primaryText)
                        .lineLimit(2)

                    if can.rating > 0 {
                        StarRatingDisplay(rating: can.rating, size: 14, spacing: 2)
                    }

                    FlowLayout(spacing: 6, lineSpacing: 6) {
                        ForEach(Array((can.editionTags + can.specialTags + can.flavourTags).prefix(4))) { tag in
                            Text(tag.name)
                                .font(.caption.weight(.bold))
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .foregroundStyle(SippedThemeColor(tag.kind.tint))
                                .background(SippedThemeColor(tag.kind.tint).opacity(0.14), in: Capsule())
                                .overlay(Capsule().stroke(SippedThemeColor(tag.kind.tint).opacity(0.38), lineWidth: 1))
                        }
                    }
                }
            }

            if isFinal, let selectedOccasion {
                recommendationReason(for: selectedOccasion)
            }

            if isFinal {
                HStack(spacing: 10) {
                    Button {
                        SippedHaptics.selection()
                        openTrackedDrink(can)
                    } label: {
                        Label("Open", systemImage: "arrow.up.right.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .sippedPrimaryAction()

                    Button(action: startShuffle) {
                        Label("Reroll", systemImage: "shuffle")
                            .frame(maxWidth: .infinity)
                    }
                    .sippedSecondaryAction()
                    .disabled(isShuffling)
                }
            } else {
                // Keep the card height steady while shuffling so the filter card below does not jump.
                ProgressView("Choosing for you...")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.secondaryText)
            }
        }
        .padding(16)
        // Keep the shuffle result card aligned to the same full-width lane as the rest of the random
        // screen so card swaps do not make the layout wobble as different cans appear.
        .frame(maxWidth: .infinity, alignment: .leading)
        .sippedCardStyle(cornerRadius: 18, fill: SippedThemeColor.card.opacity(0.98), stroke: isFinal ? SippedThemeColor.accent.opacity(0.42) : SippedThemeColor.surfaceStroke)
        .scaleEffect(isFinal ? 1 : 0.98)
        .animation(.spring(response: 0.3, dampingFraction: 0.78), value: isFinal)
    }

    @ViewBuilder
    private func recommendationReason(for occasion: String) -> some View {
        let name = occasionDisplayName(occasion)
        VStack(alignment: .leading, spacing: 5) {
            Label(
                recommendationEvidence == nil ? "Occasion: \(name)" : "Recommended for \(name)",
                systemImage: occasionIcon(for: occasion)
            )
                .font(.subheadline.weight(.bold))
                .foregroundStyle(occasionPreset(occasion)?.tint ?? SippedThemeColor.accent)

            if let evidence = recommendationEvidence {
                Text("Previously rated \(evidence.averageRating.formatted(.number.precision(.fractionLength(1))))★ across \(evidence.ratedLogCount) \(name.lowercased()) logs.")
                    .accessibilityLabel("Previously rated \(evidence.averageRating.formatted(.number.precision(.fractionLength(1)))) out of 5 across \(evidence.ratedLogCount) \(name.lowercased()) logs.")
            } else {
                Text("Not enough \(name) history yet, so this pick uses your normal random settings.")
            }

            Button("Clear Occasion") {
                SippedHaptics.selection()
                selectedOccasion = nil
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(SippedThemeColor.accentText)
            .padding(.top, 3)
        }
        .font(.subheadline)
        .foregroundStyle(SippedThemeColor.secondaryText)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func occasionPreset(_ occasion: String) -> CanOccasion? {
        // Legacy presets supply presentation only; custom names remain selectable without one.
        CanOccasion(rawValue: OccasionRecommendationEngine.normalisedOccasion(occasion))
    }

    private func occasionDisplayName(_ occasion: String) -> String {
        occasionPreset(occasion)?.displayName ?? occasion
    }

    private func occasionIcon(for occasion: String) -> String {
        // Preserve familiar preset symbols while giving every custom/historical name a fallback.
        switch occasionPreset(occasion) {
        case .study: "book.fill"
        case .coding: "chevron.left.forwardslash.chevron.right"
        case .gaming: "gamecontroller.fill"
        case .travel: "airplane"
        case .tired: "bed.double.fill"
        case .treat: "gift.fill"
        case .work: "briefcase.fill"
        case .workout: "figure.run"
        case .social: "person.2.fill"
        case .relaxing: "cup.and.saucer.fill"
        case nil: "tag.fill"
        }
    }

    private func randomResultCaption(for can: Can) -> String {
        if let selectedOccasion, recommendationEvidence != nil {
            return "recommended for \(occasionDisplayName(selectedOccasion))"
        }
        let captions = [
            "the can oracle has spoken",
            "today's questionable cylinder",
            "fate has selected this one",
            "the fridge gremlin demands it",
            "sip happens"
        ]
        // Tie the chaos caption to the selected can so rerenders do not reshuffle the joke mid-result.
        let signature = "\(can.name)|\(can.dateAdded.timeIntervalSinceReferenceDate)"
        return captions[Int(signature.hashValue.magnitude % UInt(captions.count))]
    }

    private func resultPhoto(for can: Can) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14)
                .fill(SippedThemeColor.elevatedCard)

            CachedDrinkThumbnail(
                photoData: can.photoData,
                cacheKey: ThumbnailCache.key(
                    for: can.persistentModelID,
                    photoRevision: can.photoRevision,
                    photoData: can.photoData,
                    variant: "random-result"
                ),
                maxPixelSize: 300
            ) {
                AnyView(
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(SippedThemeColor.accentText)
                )
            }
        }
        .frame(width: 104, height: 132)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(SippedThemeColor.strongSurfaceStroke, lineWidth: 1)
        )
    }

    private func filterSummaryCard(matchCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label(matchCountText(for: matchCount), systemImage: "line.3.horizontal.decrease.circle")
                    .font(.headline)
                    .foregroundStyle(SippedThemeColor.accentText)
                Spacer()
                if filter.isActive {
                    Button("Clear") {
                        SippedHaptics.selection()
                        filter = CollectionFilter()
                        selectedCan = nil
                        rouletteCan = nil
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.accentText)
                }
            }

            if filter.isActive {
                Text("\(filter.activeFilterCount) filter\(filter.activeFilterCount == 1 ? "" : "s") active")
                    .font(.subheadline)
                    .foregroundStyle(SippedThemeColor.secondaryText)
            } else {
                Text("No filters active")
                    .font(.subheadline)
                    .foregroundStyle(SippedThemeColor.secondaryText)
            }

            Button {
                SippedHaptics.selection()
                cancelShuffle()
                showingFilters = true
            } label: {
                Label("Choose Filters", systemImage: "slider.horizontal.3")
                    .frame(maxWidth: .infinity)
            }
            .sippedSecondaryAction()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .sippedCardStyle()
    }

    @ViewBuilder
    private func matchingPreview(matches: [Can]) -> some View {
        if !matches.isEmpty {
            let previewCans = Array(matches.prefix(6))

            VStack(alignment: .leading, spacing: 12) {
                Text("Possible Picks")
                    .font(.headline)
                    .foregroundStyle(SippedThemeColor.accentText)

                ForEach(previewCans) { can in
                    Button {
                        SippedHaptics.selection()
                        openTrackedDrink(can)
                    } label: {
                        HStack(spacing: 12) {
                            if WishlistFeatureVisibility.presents(
                                status: can.status,
                                isEnabled: wishlistFeaturesEnabled
                            ) {
                                Image(systemName: can.status.systemImage)
                                    .foregroundStyle(can.status.tint)
                                    .frame(width: 24)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(can.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(SippedThemeColor.primaryText)
                                    .lineLimit(1)
                                if WishlistFeatureVisibility.presents(
                                    status: can.status,
                                    isEnabled: wishlistFeaturesEnabled
                                ) {
                                    Text(can.status.rawValue)
                                        .font(.caption)
                                        .foregroundStyle(SippedThemeColor.secondaryText)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(SippedThemeColor.secondaryText)
                        }
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)

                    if can.persistentModelID != previewCans.last?.persistentModelID {
                        Divider().opacity(0.4)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .sippedCardStyle()
        }
    }

    private func startShuffle() {
        let candidates = matchingCans
        guard !isShuffling, !candidates.isEmpty else { return }
        isShuffling = true
        selectedCan = nil
        recommendationEvidence = nil
        shuffleTask?.cancel()

        let candidateSnapshots = candidates.map { OccasionRecommendationDrink(can: $0) }
        let historySnapshots = cans.map { OccasionRecommendationDrink(can: $0) }
        let result = OccasionRecommendationEngine.pick(
            eligible: candidateSnapshots,
            history: historySnapshots,
            occasion: selectedOccasion,
            excluding: rouletteCan?.persistentModelID
        )

        shuffleTask = Task { @MainActor in
            // The picker cycles through real matches before landing so the result feels chosen, not teleported.
            for step in 0..<12 {
                guard !Task.isCancelled else { return }
                rouletteCan = candidates.randomElement()
                SippedHaptics.selection()
                try? await Task.sleep(for: .milliseconds(Int64(55 + step * 10)))
            }

            guard !Task.isCancelled else { return }
            selectedCan = result.flatMap { result in
                // Resolve the exact selected row, even when several legacy records share a UUID.
                candidates.first { $0.persistentModelID == result.drinkID }
            } ?? candidates.randomElement()
            recommendationEvidence = result?.evidence
            rouletteCan = selectedCan
            isShuffling = false
            shuffleTask = nil
            SippedHaptics.notification(.success)
        }
    }

    private func cancelShuffle(clearingResult: Bool = false) {
        shuffleTask?.cancel()
        shuffleTask = nil
        isShuffling = false
        if clearingResult {
            selectedCan = nil
            rouletteCan = nil
            recommendationEvidence = nil
        }
    }
}

#Preview {
    @Previewable @State var path: [AppRoute] = []
    RandomDrinkView(navigationPath: $path)
        .modelContainer(SippedStoreConfiguration.makePreviewContainer())
        .environmentObject(BrandPreferencesController(document: .defaultDocument()))
}
