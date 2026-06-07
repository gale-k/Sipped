import SwiftUI
import SwiftData

struct CanDetailView: View {
    let can: Can
    let cans: [Can]
    @Binding var navigationPath: [Can]
    let heroNamespace: Namespace.ID?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var sipLogAnimator: SipLoggingAnimationCoordinator
    @Query private var allCans: [Can]
    @State private var showingEdit: Bool = false
    @State private var shareCardImage: Image?
    @State private var hasPlayedHeroEntrance: Bool = false
    @State private var hasRevealedTags: Bool = false
    @State private var saveToast: SaveToastPayload?
    @State private var heroGlobalFrame: CGRect?
    @AppStorage(DrinkDetailHeaderLayout.storageKey) private var detailHeaderLayoutRaw: String = DrinkDetailHeaderLayout.fullHero.rawValue
    @AppStorage(SippedShareCardStyle.themeStorageKey) private var shareCardThemeRaw: String = SippedShareCardStyle.current.theme.rawValue
    @AppStorage(SippedShareCardAppearanceMode.storageKey) private var shareCardAppearanceRaw: String = SippedShareCardAppearanceMode.dark.rawValue

    init(
        can: Can,
        cans: [Can],
        navigationPath: Binding<[Can]>,
        heroNamespace: Namespace.ID? = nil
    ) {
        self.can = can
        self.cans = cans
        self._navigationPath = navigationPath
        self.heroNamespace = heroNamespace
    }

    private var previousCan: Can? {
        guard let currentIndex, currentIndex > 0 else { return nil }
        return cans[currentIndex - 1]
    }

    private var nextCan: Can? {
        guard let currentIndex, currentIndex + 1 < cans.endIndex else { return nil }
        return cans[currentIndex + 1]
    }

    private var similarDrinks: [Can] {
        let tagIDs = Set((can.editionTags + can.specialTags + can.flavourTags).map(\.persistentModelID))
        guard !tagIDs.isEmpty else { return [] }

        return allCans
            .compactMap { other -> (Can, Int)? in
                guard other.persistentModelID != can.persistentModelID else { return nil }
                let otherTagIDs = Set((other.editionTags + other.specialTags + other.flavourTags).map(\.persistentModelID))
                let overlap = otherTagIDs.intersection(tagIDs).count
                guard overlap > 0 else { return nil }
                return (other, overlap)
            }
            .sorted {
                if $0.1 != $1.1 { return $0.1 > $1.1 }
                return $0.0.name.localizedCaseInsensitiveCompare($1.0.name) == .orderedAscending
            }
            .prefix(5)
            .map(\.0)
    }

    private func refreshShareCardImage() async {
        await Task.yield()
        shareCardImage = makeShareCardImage()
    }

    private func makeShareCardImage() -> Image? {
        renderedShareImage(width: 420, height: 640) {
            DrinkShareCardView(can: can, style: SippedShareCardStyle.current)
        }
    }

    private var currentIndex: Int? {
        cans.firstIndex { $0.persistentModelID == can.persistentModelID }
    }

    private var hasContextNavigation: Bool {
        cans.count > 1
    }

    private var detailHeaderLayout: DrinkDetailHeaderLayout {
        DrinkDetailHeaderLayout(rawValue: detailHeaderLayoutRaw) ?? .fullHero
    }

    private var usesCompactHeader: Bool {
        detailHeaderLayout == .compact
    }

    private var trimmedNotes: String {
        can.notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasVisibleRating: Bool {
        can.status == .drank && (can.rating > 0 || can.averageCatalogueRating != nil)
    }

    private var highestRatedDrink: Can? {
        // Only the best tie-broken can gets the collection record badge when several drinks share a rating.
        allCans
            .filter { $0.status == .drank && $0.rating > 0 }
            .sorted(by: Can.topRatedPrecedes)
            .first
    }

    private var isHighestRatedDrink: Bool {
        can.status == .drank && can.rating > 0 && highestRatedDrink?.persistentModelID == can.persistentModelID
    }

    private var highestPrice: Double {
        let customPrices = allCans.compactMap(\.customPrice)
        if let customHighest = customPrices.max() {
            return customHighest
        }
        return allCans.map(\.estimatedPrice).max() ?? 0
    }

    private var highestCaffeine: Int {
        allCans.map(\.caffeineMilligrams).max() ?? 0
    }

    private var highestSugar: Int {
        allCans.map(\.sugarGrams).max() ?? 0
    }

    private var hasCompactInfoContent: Bool {
        if can.status != .wishlist, can.temperature != nil {
            return true
        }

        return can.status == .drank
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // In compact mode the header card can change height from can to can, so the page controls stay pinned above it.
                if usesCompactHeader {
                    canNavigationControls
                }

                headerSection

                if !usesCompactHeader {
                    canNavigationControls
                }

                if !usesCompactHeader {
                    titleSection
                        .offset(y: hasPlayedHeroEntrance ? 0 : 14)
                        .opacity(hasPlayedHeroEntrance ? 1 : 0)
                }

                ratingSection

                stateActionSection

                if !usesCompactHeader {
                    tagsSection
                        .offset(y: hasRevealedTags ? 0 : 18)
                        .opacity(hasRevealedTags ? 1 : 0)
                }

                datesSection

                infoSection

                sillyBreakdownSection

                if !trimmedNotes.isEmpty {
                    notesCard
                }

                similarDrinksSection

                Spacer(minLength: 44)
            }
            .padding()
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        // Use the shared tab-bar inset so the final section can clear the floating bar without
        // leaving the old oversized gap below the last card.
        .sippedScrollableBottomInset()
        // The detail page needs a themed root surface so the window background does not leak through.
        .sippedScreenBackground()
        .sippedThemeResponsive()
        .sippedInlineNavigationTitle()
        .heroNavigationTransition(sourceID: can.persistentModelID, namespace: heroNamespace)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if let shareCardImage {
                    ShareLink(
                        item: shareCardImage,
                        preview: SharePreview(can.name, image: shareCardImage)
                    ) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .foregroundStyle(Color.monsterGreen)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") {
                    showingEdit = true
                }
                .foregroundStyle(Color.monsterGreen)
                .fontWeight(.semibold)
            }
        }
        .task {
            await refreshShareCardImage()
        }
        .onAppear {
            playDetailEntrance()
        }
        .sheet(isPresented: $showingEdit, onDismiss: {
            Task { await refreshShareCardImage() }
        }) {
            CanFormView(
                can: can,
                onSave: { toast in
                    // The detail screen shows the toast after edit-sheet dismissal so
                    // the save confirmation feels attached to the record being viewed.
                    saveToast = toast
                },
                onDelete: {
                    dismiss()
                }
            )
        }
        .onChange(of: shareCardThemeRaw) {
            Task { await refreshShareCardImage() }
        }
        .onChange(of: shareCardAppearanceRaw) {
            Task { await refreshShareCardImage() }
        }
        .saveToast($saveToast)
        .sippedNavBarStyle()
    }

    private func playDetailEntrance() {
        guard !hasPlayedHeroEntrance else { return }

        if reduceMotion {
            hasPlayedHeroEntrance = true
            hasRevealedTags = true
            return
        }

        Task {
            // The text waits for the zoomed photo to settle so the detail screen feels like it lands around the hero image.
            try? await Task.sleep(for: .milliseconds(220))
            await MainActor.run {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.88)) {
                    hasPlayedHeroEntrance = true
                }
            }

            try? await Task.sleep(for: .milliseconds(120))
            await MainActor.run {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
                    hasRevealedTags = true
                }
            }
        }
    }

    @ViewBuilder
    private var canNavigationControls: some View {
        if hasContextNavigation {
            HStack(spacing: 10) {
                Button {
                    navigate(to: previousCan)
                } label: {
                    Label("Previous", systemImage: "chevron.left")
                        .labelStyle(.iconOnly)
                        .frame(width: 18, height: 18)
                }
                .sippedSecondaryAction()
                .disabled(previousCan == nil)
                .opacity(previousCan == nil ? 0.46 : 1)
                .accessibilityLabel("Previous drink")

                if let currentIndex {
                    Text("\(currentIndex + 1) of \(cans.count)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.monsterSecondaryText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.monsterCardElevated.opacity(0.76), in: Capsule())
                        .accessibilityLabel("Drink \(currentIndex + 1) of \(cans.count)")
                }

                Button {
                    navigate(to: nextCan)
                } label: {
                    Label("Next", systemImage: "chevron.right")
                        .labelStyle(.iconOnly)
                        .frame(width: 18, height: 18)
                }
                .sippedSecondaryAction()
                .disabled(nextCan == nil)
                .opacity(nextCan == nil ? 0.46 : 1)
                .accessibilityLabel("Next drink")
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func navigate(to destination: Can?) {
        guard let destination else { return }
        if !navigationPath.isEmpty {
            navigationPath.removeLast()
        }
        navigationPath.append(destination)
    }

    private var headerSection: some View {
        Group {
            switch detailHeaderLayout {
            case .fullHero:
                FullHeroDrinkHeader(
                    can: can,
                    onPhotoFrameChange: { heroGlobalFrame = $0 }
                )
            case .compact:
                CompactDrinkHeader(
                    can: can,
                    onPhotoFrameChange: { heroGlobalFrame = $0 }
                )
            }
        }
        .scaleEffect(sipLogAnimator.isAnimating(can.persistentModelID) ? 1.02 : 1)
        .offset(y: sipLogAnimator.isAnimating(can.persistentModelID) ? -8 : 0)
    }

    private var titleSection: some View {
        VStack(spacing: 12) {
            Text(can.name)
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(Color.monsterPrimaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            FlowLayout(spacing: 8, lineSpacing: 8) {
                statusBadge
                if can.status == .drank, can.buyAgain != nil {
                    buyAgainBadge
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var ratingSection: some View {
        if hasVisibleRating {
            VStack(alignment: .center, spacing: 6) {
                if can.rating > 0 {
                    HStack(alignment: .center, spacing: 10) {
                        PoppingStarRatingDisplay(
                            rating: can.rating,
                            isActive: reduceMotion || hasPlayedHeroEntrance,
                            size: 18,
                            spacing: 3
                        )
                        RollingRecordNumber(value: can.rating, style: .oneDecimal, isActive: isHighestRatedDrink)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Color.monsterPrimaryText)
                        Text("Main")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Color.monsterPrimaryText)

                        sillyAverageBadge
                    }
                }

                if isHighestRatedDrink {
                    // The centered record callout stays below the whole rating row so awards never separate the two ratings.
                    HStack(alignment: .center, spacing: 8) {
                        RecordBadgePill(text: "New record")
                        Text("Highest rated drink in the collection")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.monsterSecondaryText)
                    }
                    .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private var sillyAverageBadge: some View {
        if let average = can.averageCatalogueRating, !can.vibeRatings.isEmpty {
            Text(String(format: "Avg %.1f", average))
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.statYellow)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Color.statYellow.opacity(0.14), in: Capsule())
        }
    }

    @ViewBuilder
    private var stateActionSection: some View {
        switch can.status {
        case .drank:
            EmptyView()
        case .bought:
            Button {
                markDrank()
            } label: {
                Label("Mark as Drank", systemImage: CanStatus.drank.systemImage)
                    .frame(maxWidth: .infinity)
            }
            .sippedPrimaryAction()
        case .wishlist:
            Button {
                markBought()
            } label: {
                Label("Mark as Bought", systemImage: CanStatus.bought.systemImage)
                    .frame(maxWidth: .infinity)
            }
            .sippedPrimaryAction()
        }
    }

    private var buyAgainBadge: some View {
        let value = can.buyAgain ?? .unsure
        return HStack(spacing: 6) {
            Image(systemName: value.systemImage)
            Text(value.rawValue)
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(value.tint.opacity(0.15), in: Capsule())
        .foregroundStyle(value.tint)
        .overlay(Capsule().stroke(value.tint.opacity(0.5), lineWidth: 1))
    }

    private var statusBadge: some View {
        HStack(spacing: 6) {
            Image(systemName: can.status.systemImage)
            Text(can.status.rawValue)
        }
        .font(.subheadline.weight(.bold))
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(can.status.tint.opacity(0.18), in: Capsule())
        .foregroundStyle(can.status.tint)
        .overlay(Capsule().stroke(can.status.tint.opacity(0.6), lineWidth: 1))
    }

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Notes")
                .font(.headline)
                .foregroundStyle(Color.monsterGreen)
            Text(trimmedNotes)
                .foregroundStyle(Color.monsterPrimaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .sippedCardStyle(stroke: Color.monsterSurfaceStroke)
    }

    @ViewBuilder
    private var tagsSection: some View {
        let groups = tagGroups
        if !groups.isEmpty {
            compactSection(title: "Tags", systemImage: "tag.fill") {
                FlowLayout(spacing: 7, lineSpacing: 7) {
                    ForEach(groups.flatMap(\.tags)) { tag in
                        tagChip(tag)
                    }
                }
            }
        }
    }

    private var tagGroups: [(title: String, tags: [Tag])] {
        [
            ("Edition", can.editionTags),
            ("Special", can.specialTags),
            ("Flavour", can.flavourTags)
        ].filter { !$0.tags.isEmpty }
    }

    private func tagChip(_ tag: Tag) -> some View {
        Text(tag.name)
            .font(.subheadline.weight(.medium))
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(tag.kind.tint)
            .background(tag.kind.tint.opacity(0.16), in: Capsule())
            .overlay(Capsule().stroke(tag.kind.tint.opacity(0.45), lineWidth: 1))
    }

    private var datesSection: some View {
        compactSection(title: "Dates", systemImage: "calendar") {
            FlowLayout(spacing: 8, lineSpacing: 8) {
                metadataChip(label: "Added", value: can.dateAdded.formatted(date: .abbreviated, time: .omitted))
                if let dateBought = can.displayDateBought {
                    metadataChip(label: "Bought", value: dateBought.formatted(date: .abbreviated, time: .omitted))
                }
                if can.status == .drank, let dateDrank = can.dateDrank {
                    metadataChip(label: "Drank", value: dateDrank.formatted(date: .abbreviated, time: .omitted))
                }
            }
        }
    }

    @ViewBuilder
    private var infoSection: some View {
        if !usesCompactHeader || hasCompactInfoContent {
            compactSection(title: "Info", systemImage: "info.circle.fill") {
                VStack(alignment: .leading, spacing: 8) {
                    FlowLayout(spacing: 8, lineSpacing: 8) {
                        // Compact headers already show size and price, so the info section only repeats them for the full hero layout.
                        if !usesCompactHeader {
                            metadataChip(label: "Size", value: can.displaySizeDescription)
                            metadataChip(
                                label: "Price",
                                value: String(format: "£%.2f", can.estimatedPrice),
                                numericValue: can.estimatedPrice,
                                numericStyle: .currency(code: "GBP"),
                                isRecord: can.estimatedPrice == highestPrice && highestPrice > 0
                            )
                        }
                        if can.status != .wishlist, let temperature = can.temperature {
                            metadataChip(label: "Temp", value: temperature.rawValue)
                        }
                    }

                    if can.status == .drank {
                        FlowLayout(spacing: 8, lineSpacing: 8) {
                            metadataChip(
                                label: "Caffeine",
                                value: "\(can.caffeineMilligrams)mg",
                                numericValue: Double(can.caffeineMilligrams),
                                numericStyle: .integer,
                                unit: "mg",
                                isRecord: can.caffeineMilligrams == highestCaffeine && highestCaffeine > 0
                            )
                            metadataChip(
                                label: "Taurine",
                                value: "\(can.taurineMilligrams)mg",
                                numericValue: Double(can.taurineMilligrams),
                                numericStyle: .integer,
                                unit: "mg"
                            )
                            metadataChip(
                                label: "Sugar",
                                value: "\(can.sugarGrams)g",
                                numericValue: Double(can.sugarGrams),
                                numericStyle: .integer,
                                unit: "g",
                                isRecord: can.sugarGrams == highestSugar && highestSugar > 0
                            )
                        }
                    }
                }
            }
        }
    }

    private func compactSection<Content: View>(
        title: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: systemImage)
                .font(.headline.weight(.bold))
                .foregroundStyle(Color.monsterGreen)

            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .sippedCardStyle(stroke: Color.monsterSurfaceStroke)
    }

    private func metadataChip(
        label: String,
        value: String,
        numericValue: Double? = nil,
        numericStyle: RecordNumberStyle = .integer,
        unit: String? = nil,
        isRecord: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: isRecord ? 5 : 0) {
            HStack(spacing: 6) {
                Text(label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.monsterSecondaryText)
                if let numericValue {
                    RollingRecordNumber(value: numericValue, style: numericStyle, isActive: isRecord)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.monsterPrimaryText)
                    if let unit {
                        // The unit sits beside the animated value so the chip still reads correctly once the numeric label is rolling.
                        Text(unit)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.monsterSecondaryText)
                    }
                } else {
                    Text(value)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.monsterPrimaryText)
                }
            }
            .lineLimit(1)

            if isRecord {
                // Record badges become a second line inside the chip, which avoids overlaying neighboring chips or ratings.
                RecordBadgePill(text: "New record", playsHaptic: false)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(Color.monsterSurfaceStroke, lineWidth: 1))
        .shadow(color: isRecord ? Color.monsterGreen.opacity(0.16) : .clear, radius: isRecord ? 9 : 0, y: 3)
    }

    @ViewBuilder
    private var sillyBreakdownSection: some View {
        let metrics = sillyMetrics
        if !metrics.isEmpty {
            compactSection(title: "Silly Breakdown", systemImage: "sparkles") {
                FlowLayout(spacing: 7, lineSpacing: 7) {
                    ForEach(metrics) { metric in
                        sillyMetricChip(metric)
                    }
                }
            }
        }
    }

    private var sillyMetrics: [SillyMetric] {
        [
            SillyMetric(label: "Silly Avg", systemImage: "star.circle.fill", value: can.averageCatalogueRating, tint: .monsterGreen),
            SillyMetric(label: "Taste", systemImage: "mouth.fill", value: can.tasteRating, tint: .statYellow),
            SillyMetric(label: "Design", systemImage: "paintpalette.fill", value: can.canDesignRating, tint: .flavourTag),
            SillyMetric(label: "Chaos", systemImage: "sparkles", value: can.chaosRating, tint: .statRed),
            SillyMetric(label: "Attachment", systemImage: "heart.fill", value: can.emotionalAttachmentRating, tint: .statOrange)
        ].compactMap { metric in
            guard let value = metric.value, value > 0 else { return nil }
            return SillyMetric(label: metric.label, systemImage: metric.systemImage, value: value, tint: metric.tint)
        }
    }

    private func sillyMetricChip(_ metric: SillyMetric) -> some View {
        HStack(spacing: 6) {
            Image(systemName: metric.systemImage)
                .font(.caption.weight(.bold))
            Text(metric.label)
                .font(.caption.weight(.semibold))
            Text(String(format: "%.1f", metric.value ?? 0))
                .font(.caption.weight(.bold))
        }
        .foregroundStyle(metric.tint)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(metric.tint.opacity(0.14), in: Capsule())
        .overlay(Capsule().stroke(metric.tint.opacity(0.4), lineWidth: 1))
    }

    @ViewBuilder
    private var similarDrinksSection: some View {
        if !similarDrinks.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Similar Drinks")
                    .font(.headline)
                    .foregroundStyle(Color.monsterGreen)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(similarDrinks) { similarCan in
                            Button {
                                navigationPath.append(similarCan)
                            } label: {
                                SimilarDrinkCard(can: similarCan)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 1)
                    .padding(.bottom, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .sippedCardStyle(stroke: Color.monsterSurfaceStroke)
        }
    }

    private func markDrank() {
        Task { await logSip() }
    }

    @MainActor
    private func logSip() async {
        SippedHaptics.notification(.success)

        let snapshot = SipLoggingAnimationCoordinator.Snapshot(
            photoData: can.photoData,
            fallbackSystemImage: can.status.systemImage
        )
        await sipLogAnimator.play(
            sourceID: can.persistentModelID,
            sourceFrame: heroGlobalFrame,
            snapshot: snapshot
        )

        can.status = .drank
        if can.dateBought == nil {
            can.dateBought = can.dateAdded
        }
        if can.dateDrank == nil {
            can.dateDrank = .now
        }
        if can.buyAgain == nil {
            can.buyAgain = .unsure
        }
        try? modelContext.save()
        saveToast = SaveToastPayload(message: "Sip logged", systemImage: "takeoutbag.and.cup.and.straw.fill")
        Task { await refreshShareCardImage() }
    }

    private func markBought() {
        SippedHaptics.notification(.success)
        can.status = .bought
        can.clearRatings()
        can.buyAgain = nil
        can.dateDrank = nil
        if can.dateBought == nil {
            can.dateBought = can.dateAdded
        }
        try? modelContext.save()
        saveToast = SaveToastPayload(message: "Saved to the fridge", systemImage: "cart.fill")
        Task { await refreshShareCardImage() }
    }
}

private struct SillyMetric: Identifiable {
    let id = UUID()
    let label: String
    let systemImage: String
    let value: Double?
    let tint: Color
}

private struct PoppingStarRatingDisplay: View {
    let rating: Double
    let isActive: Bool
    var maxRating: Int = 5
    var size: CGFloat = 12
    var spacing: CGFloat = 2

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(1...maxRating, id: \.self) { star in
                starImage(for: star)
                    .font(.system(size: size))
                    .foregroundStyle(rating >= Double(star) - 0.5 ? Color.statYellow : Color.monsterSecondaryText.opacity(0.45))
                    .scaleEffect(isActive ? 1 : 0.55)
                    .opacity(isActive ? 1 : 0)
                    .animation(
                        .spring(response: 0.26, dampingFraction: 0.62)
                            .delay(Double(star - 1) * 0.055),
                        value: isActive
                    )
            }
        }
        .sippedThemeResponsive()
    }

    private func starImage(for star: Int) -> Image {
        if rating >= Double(star) {
            return Image(systemName: "star.fill")
        } else if rating >= Double(star) - 0.5 {
            return Image(systemName: "star.leadinghalf.filled")
        } else {
            return Image(systemName: "star")
        }
    }
}

private extension View {
    @ViewBuilder
    func heroNavigationTransition(sourceID: PersistentIdentifier, namespace: Namespace.ID?) -> some View {
        #if os(iOS)
        if let namespace {
            self.navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        } else {
            self
        }
        #else
        self
        #endif
    }
}

private struct SimilarDrinkCard: View {
    let can: Can

    private let cardWidth: CGFloat = 112
    private let photoSize: CGFloat = 112

    private var firstTag: Tag? {
        (can.editionTags + can.specialTags + can.flavourTags).first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.monsterCardElevated)

                if let data = can.photoData, let image = Image(canPhotoData: data) {
                    image
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(Color.monsterGreen)
                }
            }
            .frame(width: photoSize, height: photoSize)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.monsterSurfaceStroke, lineWidth: 1)
            )

            Text(can.name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.monsterPrimaryText)
                .lineLimit(2)
                .frame(width: cardWidth, height: 34, alignment: .topLeading)

            if let firstTag {
                Text(firstTag.name)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(firstTag.kind.tint)
                    .lineLimit(1)
                    .frame(width: cardWidth, height: 14, alignment: .leading)
            } else {
                Text("No tags")
                    .font(.caption2.weight(.semibold))
                    .hidden()
                    .frame(width: cardWidth, height: 14, alignment: .leading)
            }
        }
        .frame(width: cardWidth, height: 176, alignment: .topLeading)
    }
}

private struct DrinkShareCardView: View {
    let can: Can
    let style: SippedShareCardStyle

    private var visibleTags: [Tag] {
        Array((can.editionTags + can.specialTags + can.flavourTags).prefix(6))
    }

    private var notesSnippet: String? {
        let trimmed = can.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.count <= 120 { return trimmed }
        return String(trimmed.prefix(120)) + "..."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            photo

            VStack(alignment: .leading, spacing: 10) {
                Text(can.name)
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(style.primaryText)
                    .lineLimit(2)

                HStack(spacing: 8) {
                    statusBadge
                    if can.status == .drank, can.rating > 0 {
                        StarRatingDisplay(rating: can.rating, size: 18, spacing: 3)
                    }
                }
            }

            tagSummary

            if let notesSnippet {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Notes")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(style.theme.accent)
                    Text(notesSnippet)
                        .font(.callout)
                        .foregroundStyle(style.primaryText.opacity(0.88))
                        .lineLimit(4)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(style.overlaySurface, in: RoundedRectangle(cornerRadius: 14))
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(style.surfaceStroke, lineWidth: 1)
                )
            }

            Spacer(minLength: 0)

            HStack {
                Label("Sipped", systemImage: "bolt.fill")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(style.theme.accent)
                Spacer()
                if let dateDrank = can.dateDrank {
                    Text(dateDrank.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(style.mutedText)
                }
            }
        }
        .padding(24)
        .background(SippedShareCardBackground(style: style))
    }

    private var photo: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22)
                .fill(style.overlaySurface)

            if let data = can.photoData, let image = Image(canPhotoData: data) {
                image
                    .resizable()
                    .scaledToFit()
                    .padding(14)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 72, weight: .bold))
                        .foregroundStyle(style.theme.accent)
                    Text("No photo")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(style.mutedText)
                }
            }
        }
        .frame(height: 260)
        .frame(maxWidth: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: 22)
                .stroke(style.strongSurfaceStroke, lineWidth: 1)
        )
    }

    private var statusBadge: some View {
        let tint = statusTint(can.status)

        // The local tint keeps this share badge theme-aware while the explicit return satisfies opaque View inference.
        return HStack(spacing: 6) {
            Image(systemName: can.status.systemImage)
            Text(can.status.rawValue)
        }
        .font(.subheadline.weight(.bold))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(tint.opacity(0.2), in: Capsule())
        .foregroundStyle(tint)
        .overlay(Capsule().stroke(tint.opacity(0.45), lineWidth: 1))
    }

    @ViewBuilder
    private var tagSummary: some View {
        if !visibleTags.isEmpty {
            FlowLayout(spacing: 7, lineSpacing: 7) {
                ForEach(visibleTags) { tag in
                    let tint = tagTint(tag.kind)

                    Text(tag.name)
                        .font(.caption.weight(.bold))
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .foregroundStyle(tint)
                        .background(tint.opacity(0.18), in: Capsule())
                        .overlay(Capsule().stroke(tint.opacity(0.42), lineWidth: 1))
                }
            }
        }
    }

    private func statusTint(_ status: CanStatus) -> Color {
        // Status badges use the share-card palette instead of the live app palette so exported cards are self-contained.
        switch status {
        case .drank:
            return style.palette.success
        case .bought:
            return style.palette.warning
        case .wishlist:
            return style.palette.rating
        }
    }

    private func tagTint(_ kind: TagKind) -> Color {
        // Tag kind colors mirror the app's semantic mapping while resolving through the selected share-card theme.
        switch kind {
        case .flavour:
            return style.palette.flavourTag
        case .edition:
            return style.palette.editionTag
        case .special:
            return style.palette.warning
        }
    }
}
