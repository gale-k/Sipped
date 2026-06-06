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
    @Query private var allCans: [Can]
    @State private var showingEdit: Bool = false
    @State private var shareCardImage: Image?
    @State private var hasPlayedHeroEntrance: Bool = false
    @State private var hasRevealedTags: Bool = false
    @State private var saveToast: SaveToastPayload?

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
        let card = DrinkShareCardView(can: can)
            .frame(width: 420, height: 640)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3

        #if canImport(UIKit)
        if let image = renderer.uiImage {
            return Image(uiImage: image)
        }
        #elseif canImport(AppKit)
        if let image = renderer.nsImage {
            return Image(nsImage: image)
        }
        #endif

        return nil
    }

    private var currentIndex: Int? {
        cans.firstIndex { $0.persistentModelID == can.persistentModelID }
    }

    private var hasContextNavigation: Bool {
        cans.count > 1
    }

    private var trimmedNotes: String {
        can.notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasVisibleRating: Bool {
        can.status == .drank && (can.rating > 0 || can.averageCatalogueRating != nil)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                heroSection

                titleSection
                .offset(y: hasPlayedHeroEntrance ? 0 : 14)
                .opacity(hasPlayedHeroEntrance ? 1 : 0)

                ratingSection

                stateActionSection

                tagsSection
                    .offset(y: hasRevealedTags ? 0 : 18)
                    .opacity(hasRevealedTags ? 1 : 0)

                if !trimmedNotes.isEmpty {
                    notesCard
                }

                datesSection

                infoSection

                similarDrinksSection

                Spacer(minLength: 44)
            }
            .padding()
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .sippedScrollableBottomInset(132)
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

    private var heroSection: some View {
        VStack(spacing: 12) {
            photo
            canNavigationControls
        }
    }

    @ViewBuilder
    private var photo: some View {
        if let data = can.photoData, let image = Image(canPhotoData: data) {
            photoHero(image: image)
        } else {
            compactPhotoPlaceholder
        }
    }

    private func photoHero(image: Image) -> some View {
        ZStack {
            image
                .resizable()
                .scaledToFill()
                .blur(radius: 28)
                .saturation(1.12)
                .opacity(0.38)
                .clipped()

            LinearGradient(
                colors: [
                    Color.monsterCard.opacity(0.82),
                    Color.monsterCardElevated.opacity(0.54)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            // The sharp foreground image floats over its own blurred photo, filling the card without cropping the can.
            image
                .resizable()
                .scaledToFit()
                .padding(16)
                .shadow(color: Color.monsterShadow.opacity(0.24), radius: 18, y: 10)
        }
        .frame(height: 286)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.monsterSurfaceStrokeStrong, lineWidth: 1)
        )
        .shadow(color: Color.monsterShadow.opacity(0.12), radius: 18, y: 8)
    }

    private var compactPhotoPlaceholder: some View {
        HStack(spacing: 14) {
            Image(systemName: "bolt.fill")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(Color.monsterGreen)
                .frame(width: 58, height: 58)
                .background(Color.monsterGreen.opacity(0.13), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text("No photo yet")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(Color.monsterPrimaryText)
                Text("Still safely in the collection log.")
                    .font(.subheadline)
                    .foregroundStyle(Color.monsterSecondaryText)
            }

            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
        .sippedCardStyle(cornerRadius: 20, stroke: Color.monsterSurfaceStrokeStrong)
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
            HStack(alignment: .center, spacing: 10) {
                if can.rating > 0 {
                    PoppingStarRatingDisplay(
                        rating: can.rating,
                        isActive: reduceMotion || hasPlayedHeroEntrance,
                        size: 18,
                        spacing: 3
                    )
                    Text(String(format: "Main %.1f", can.rating))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color.monsterPrimaryText)
                }

                if let average = can.averageCatalogueRating, !can.vibeRatings.isEmpty {
                    Text(String(format: "Avg %.1f", average))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.statYellow)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.statYellow.opacity(0.14), in: Capsule())
                }
            }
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
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(groups, id: \.title) { group in
                        tagGroup(title: group.title, tags: group.tags)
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

    private func tagGroup(title: String, tags: [Tag]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.caption.weight(.bold))
                .textCase(.uppercase)
                .foregroundStyle(Color.monsterSecondaryText)

            FlowLayout(spacing: 7, lineSpacing: 7) {
                ForEach(tags) { tag in
                    tagChip(tag)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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

    private var infoSection: some View {
        compactSection(title: "Info", systemImage: "info.circle.fill") {
            VStack(alignment: .leading, spacing: 8) {
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    metadataChip(label: "Size", value: can.displaySizeDescription)
                    metadataChip(label: "Price", value: String(format: "£%.2f", can.estimatedPrice))
                    if can.status != .wishlist, let temperature = can.temperature {
                        metadataChip(label: "Temp", value: temperature.rawValue)
                    }
                }

                if can.status == .drank {
                    FlowLayout(spacing: 8, lineSpacing: 8) {
                        metadataChip(label: "Caffeine", value: "\(can.caffeineMilligrams)mg")
                        metadataChip(label: "Taurine", value: "\(can.taurineMilligrams)mg")
                        metadataChip(label: "Sugar", value: "\(can.sugarGrams)g")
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

    private func metadataChip(label: String, value: String) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.monsterSecondaryText)
            Text(value)
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.monsterPrimaryText)
        }
        .lineLimit(1)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.monsterCardElevated, in: Capsule())
        .overlay(Capsule().stroke(Color.monsterSurfaceStroke, lineWidth: 1))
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
        SippedHaptics.notification(.success)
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
        saveToast = SaveToastPayload(message: "sip logged", systemImage: "takeoutbag.and.cup.and.straw.fill")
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
        saveToast = SaveToastPayload(message: "saved to the fridge", systemImage: "cart.fill")
        Task { await refreshShareCardImage() }
    }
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
                    .foregroundStyle(Color.monsterInverseText)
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
                        .foregroundStyle(Color.monsterGreen)
                    Text(notesSnippet)
                        .font(.callout)
                        .foregroundStyle(Color.monsterInverseText.opacity(0.88))
                        .lineLimit(4)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.monsterOverlaySurface, in: RoundedRectangle(cornerRadius: 14))
            }

            Spacer(minLength: 0)

            HStack {
                Label("Sipped", systemImage: "bolt.fill")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(Color.monsterGreen)
                Spacer()
                if let dateDrank = can.dateDrank {
                    Text(dateDrank.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.monsterInverseText.opacity(0.7))
                }
            }
        }
        .padding(24)
        .background(SippedShareCardBackground())
    }

    private var photo: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22)
                .fill(Color.monsterOverlaySurface)

            if let data = can.photoData, let image = Image(canPhotoData: data) {
                image
                    .resizable()
                    .scaledToFit()
                    .padding(14)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 72, weight: .bold))
                        .foregroundStyle(Color.monsterGreen)
                    Text("No photo")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.monsterInverseText.opacity(0.7))
                }
            }
        }
        .frame(height: 260)
        .frame(maxWidth: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: 22)
                .stroke(Color.monsterSurfaceStrokeStrong, lineWidth: 1)
        )
    }

    private var statusBadge: some View {
        HStack(spacing: 6) {
            Image(systemName: can.status.systemImage)
            Text(can.status.rawValue)
        }
        .font(.subheadline.weight(.bold))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(can.status.tint.opacity(0.2), in: Capsule())
        .foregroundStyle(can.status.tint)
        .overlay(Capsule().stroke(can.status.tint.opacity(0.45), lineWidth: 1))
    }

    @ViewBuilder
    private var tagSummary: some View {
        if !visibleTags.isEmpty {
            FlowLayout(spacing: 7, lineSpacing: 7) {
                ForEach(visibleTags) { tag in
                    Text(tag.name)
                        .font(.caption.weight(.bold))
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .foregroundStyle(tag.kind.tint)
                        .background(tag.kind.tint.opacity(0.18), in: Capsule())
                        .overlay(Capsule().stroke(tag.kind.tint.opacity(0.42), lineWidth: 1))
                }
            }
        }
    }
}
