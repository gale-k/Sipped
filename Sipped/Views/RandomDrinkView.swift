import SwiftUI
import SwiftData

struct RandomDrinkView: View {
    @Query private var cans: [Can]

    @State private var filter: CollectionFilter = CollectionFilter()
    @State private var showingFilters: Bool = false
    @State private var selectedCan: Can?
    @State private var rouletteCan: Can?
    @State private var isShuffling = false
    @State private var shuffleTask: Task<Void, Never>?
    @Binding var navigationPath: [Can]
    let showsNavigationChrome: Bool

    init(navigationPath: Binding<[Can]>, showsNavigationChrome: Bool = true) {
        self._navigationPath = navigationPath
        self.showsNavigationChrome = showsNavigationChrome
    }

    private var matchingCans: [Can] {
        filter.apply(to: cans)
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
        .tint(.monsterGreen)
        .sippedThemeResponsive()
        .onChange(of: filter) { _, _ in
            // A result must always belong to the current filters, not a candidate list captured
            // before the user changed the sheet.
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
                    #if os(macOS)
                    // Keep the custom principal title on macOS, where toolbar titles do not inherit
                    // the same inline navigation styling as iOS.
                    ToolbarItem(placement: .principal) {
                        SippedNavigationTitle(title: "Random")
                    }
                    #endif

                }
                .navigationDestination(for: Can.self) { can in
                    CanDetailView(
                        can: can,
                        cans: matches,
                        allCans: cans,
                        navigationPath: $navigationPath
                    )
                }
                .sheet(isPresented: $showingFilters) {
                    FilterSortSheet(filter: $filter, showsSort: false)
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
            .padding()
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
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
                    .fill(Color.monsterGreen.opacity(0.14))
                    .frame(width: 104, height: 104)
                Image(systemName: "shuffle.circle.fill")
                    .font(.system(size: 72, weight: .bold))
                    .foregroundStyle(Color.monsterGreen)
                    .rotationEffect(.degrees(isShuffling ? 18 : 0))
                    .scaleEffect(isShuffling ? 1.08 : 1)
            }
            .animation(.spring(response: 0.2, dampingFraction: 0.55).repeatCount(isShuffling ? 6 : 1, autoreverses: true), value: isShuffling)

            VStack(spacing: 6) {
                Text(isShuffling ? "Shuffling..." : "Pick a drink")
                    .font(.title2.weight(.bold))
                Text(filter.isActive ? "Random will choose from your filtered matches." : "Add filters to narrow down what random can pick.")
                    .font(.subheadline)
                    .foregroundStyle(Color.monsterSecondaryText)
                    .multilineTextAlignment(.center)
            }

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
                    .foregroundStyle(Color.monsterSecondaryText)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .sippedCardStyle()
    }

    private func resultCard(can: Can, isFinal: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                resultPhoto(for: can)

                VStack(alignment: .leading, spacing: 8) {
                    Text(isFinal ? randomResultCaption(for: can) : "Shuffling through...")
                        .font(.caption.weight(.bold))
                        .textCase(.uppercase)
                        .foregroundStyle(Color.monsterSecondaryText)
                    Text(can.name)
                        .font(.title3.weight(.heavy))
                        .foregroundStyle(Color.monsterPrimaryText)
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
                                .foregroundStyle(tag.kind.tint)
                                .background(tag.kind.tint.opacity(0.14), in: Capsule())
                                .overlay(Capsule().stroke(tag.kind.tint.opacity(0.38), lineWidth: 1))
                        }
                    }
                }
            }

            if isFinal {
                HStack(spacing: 10) {
                    Button {
                        SippedHaptics.selection()
                        navigationPath.append(can)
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
                    .foregroundStyle(Color.monsterSecondaryText)
            }
        }
        .padding(16)
        // Keep the shuffle result card aligned to the same full-width lane as the rest of the random
        // screen so card swaps do not make the layout wobble as different cans appear.
        .frame(maxWidth: .infinity, alignment: .leading)
        .sippedCardStyle(cornerRadius: 18, fill: Color.monsterCard.opacity(0.98), stroke: isFinal ? Color.monsterGreen.opacity(0.42) : Color.monsterSurfaceStroke)
        .scaleEffect(isFinal ? 1 : 0.98)
        .animation(.spring(response: 0.3, dampingFraction: 0.78), value: isFinal)
    }

    private func randomResultCaption(for can: Can) -> String {
        let captions = [
            "the can oracle has spoken",
            "today's questionable cylinder",
            "fate has selected this one",
            "the fridge gremlin demands it",
            "sip happens"
        ]
        // Tie the chaos caption to the selected can so rerenders do not reshuffle the joke mid-result.
        let signature = "\(can.name)|\(can.dateAdded.timeIntervalSinceReferenceDate)"
        return captions[abs(signature.hashValue) % captions.count]
    }

    private func resultPhoto(for can: Can) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14)
                .fill(Color.monsterCardElevated)

            if let data = can.photoData, let image = Image(canPhotoData: data) {
                image
                    .resizable()
                    .scaledToFill()
                    .themedImageTint()
            } else {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(Color.monsterGreen)
            }
        }
        .frame(width: 104, height: 132)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.monsterSurfaceStrokeStrong, lineWidth: 1)
        )
    }

    private func filterSummaryCard(matchCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label(matchCountText(for: matchCount), systemImage: "line.3.horizontal.decrease.circle")
                    .font(.headline)
                    .foregroundStyle(Color.monsterGreen)
                Spacer()
                if filter.isActive {
                    Button("Clear") {
                        SippedHaptics.selection()
                        filter = CollectionFilter()
                        selectedCan = nil
                        rouletteCan = nil
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.monsterGreen)
                }
            }

            if filter.isActive {
                Text("\(filter.activeFilterCount) filter\(filter.activeFilterCount == 1 ? "" : "s") active")
                    .font(.subheadline)
                    .foregroundStyle(Color.monsterSecondaryText)
            } else {
                Text("No filters active")
                    .font(.subheadline)
                    .foregroundStyle(Color.monsterSecondaryText)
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
                    .foregroundStyle(Color.monsterGreen)

                ForEach(previewCans) { can in
                    Button {
                        SippedHaptics.selection()
                        navigationPath.append(can)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: can.status.systemImage)
                                .foregroundStyle(can.status.tint)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(can.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.monsterPrimaryText)
                                    .lineLimit(1)
                                Text(can.status.rawValue)
                                    .font(.caption)
                                    .foregroundStyle(Color.monsterSecondaryText)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.monsterSecondaryText)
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
        shuffleTask?.cancel()

        shuffleTask = Task { @MainActor in
            // The picker cycles through real matches before landing so the result feels chosen, not teleported.
            for step in 0..<12 {
                guard !Task.isCancelled else { return }
                rouletteCan = candidates.randomElement()
                SippedHaptics.selection()
                try? await Task.sleep(for: .milliseconds(Int64(55 + step * 10)))
            }

            guard !Task.isCancelled else { return }
            selectedCan = candidates.randomElement()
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
        }
    }
}

#Preview {
    @Previewable @State var path: [Can] = []
    RandomDrinkView(navigationPath: $path)
        .modelContainer(for: [Can.self, Tag.self], inMemory: true)
}
