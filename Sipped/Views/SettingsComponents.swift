import SwiftUI
import SwiftData
import UniformTypeIdentifiers

extension View {
    // Immediate settings actions share a save error presentation so a failed managed write never
    // looks like a choice the user made successfully.
    func portablePreferenceSaveAlert(_ error: Binding<String?>) -> some View {
        alert("Couldn’t Save Setting", isPresented: Binding(
            get: { error.wrappedValue != nil },
            set: { if !$0 { error.wrappedValue = nil } }
        )) {
            Button("OK", role: .cancel) { error.wrappedValue = nil }
        } message: {
            Text(error.wrappedValue ?? "Please try again.")
        }
    }
}

// Reusable settings and restore views are separate so SettingsView focuses on app state and actions.
struct SippedSettingsPage<Content: View>: View {
    let title: String
    let accessibilityIdentifier: String
    let content: Content

    init(
        title: String,
        accessibilityIdentifier: String,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.accessibilityIdentifier = accessibilityIdentifier
        self.content = content()
    }

    var body: some View {
        ScrollView {
            // Every Settings destination now consumes the same readable lane, vertical rhythm and
            // safe-area treatment while its feature-specific controls remain supplied by the caller.
            VStack(
                alignment: .leading,
                spacing: SippedPrimaryContentLayout.settingsSectionSpacing
            ) {
                content
            }
            .sippedPrimaryContentLayout(
                topPadding: SippedPrimaryContentLayout.settingsPagePadding,
                bottomPadding: SippedPrimaryContentLayout.settingsPagePadding
            )
        }
        .sippedScrollableBottomInset(SippedScrollableChrome.floatingTabBarClearance)
        .sippedScreenBackground()
        .navigationTitle(title)
        .sippedInlineNavigationTitle()
        .accessibilityIdentifier(accessibilityIdentifier)
    }
}

struct SippedSettingsSectionHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        // Direct headings sit on the page background so hierarchy is consistent even when the
        // section content is a picker surface, a card, or a disclosure region.
        VStack(alignment: .leading, spacing: SippedPrimaryContentLayout.settingsHeaderSpacing) {
            Text(title)
                .font(.title3.bold())
                .foregroundStyle(SippedThemeColor.primaryText)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sippedThemeResponsive()
    }
}

struct SippedSettingsSection<Content: View>: View {
    let title: String
    let subtitle: String
    let content: Content

    init(
        title: String,
        subtitle: String,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.content = content()
    }

    var body: some View {
        // One direct heading pattern protects flattened pages such as Defaults and Tags from
        // regaining intermediate navigation-style cards during later visual changes.
        VStack(alignment: .leading, spacing: SippedPrimaryContentLayout.settingsContentSpacing) {
            SippedSettingsSectionHeader(title: title, subtitle: subtitle)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SippedSettingsContentCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        // Feature controls keep their established bindings inside one shared card shell; this view
        // owns presentation only and deliberately introduces no local or persisted state.
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(SippedPrimaryContentLayout.cardPadding)
            .sippedPrimaryCardStyle()
    }
}

struct SippedSettingsControlSurface<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(
            cornerRadius: SippedPrimaryContentLayout.settingsControlCornerRadius
        )

        // Pickers and similarly compact controls use the same elevated labelled surface on every
        // page, including Defaults, Tags and Missing Data.
        content
            // Menu-backed pickers can wrap to multiple lines at accessibility sizes. Preserve
            // their ideal vertical height so the shared surface never trims the final line.
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(SippedPrimaryContentLayout.settingsControlPadding)
            .frame(minHeight: SippedPrimaryContentLayout.settingsActionMinimumHeight)
            .background(SippedThemeColor.elevatedCard, in: shape)
            .overlay(shape.stroke(SippedThemeColor.strongSurfaceStroke, lineWidth: 1))
            .sippedThemeResponsive()
    }
}

struct SippedSettingsControlSection<Content: View>: View {
    let title: String
    let subtitle: String
    let content: Content

    init(
        title: String,
        subtitle: String,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.content = content()
    }

    var body: some View {
        // Composing the shared heading and control surface prevents picker labels from becoming
        // unlabeled floating menus or one-off full cards on different Settings destinations.
        SippedSettingsSection(title: title, subtitle: subtitle) {
            SippedSettingsControlSurface {
                content
            }
        }
    }
}

struct SippedSettingsMenuValueLabel: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let value: String

    var body: some View {
        // A custom menu label avoids the fixed internal height used by menu-style Picker, which
        // trims multiline selected values at accessibility text sizes.
        HStack(alignment: .center, spacing: 12) {
            Text(value)
                .font(.headline)
                .foregroundStyle(SippedThemeColor.accentText)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)

            Image(systemName: "chevron.up.chevron.down")
                .font(.caption.weight(.bold))
                .foregroundStyle(SippedThemeColor.accentText)
                .fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct SippedSettingsSectionDivider: View {
    var body: some View {
        // A semantic divider separates sibling direct sections without creating another container.
        Divider()
            .overlay(SippedThemeColor.strongSurfaceStroke)
            .accessibilityHidden(true)
    }
}

struct SippedSettingsDisclosureSection<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let title: String
    let subtitle: String
    let systemImage: String
    @Binding var isExpanded: Bool
    let content: Content

    init(
        title: String,
        subtitle: String,
        systemImage: String,
        isExpanded: Binding<Bool>,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        _isExpanded = isExpanded
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SippedPrimaryContentLayout.settingsContentSpacing) {
            Button {
                SippedHaptics.selection()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    isExpanded.toggle()
                }
            } label: {
                disclosureLabel
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .accessibilityHint(isExpanded ? "Collapses this settings section." : "Expands this settings section.")

            if isExpanded {
                SippedSettingsContentCard {
                    content
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isExpanded)
    }

    @ViewBuilder
    private var disclosureLabel: some View {
        if dynamicTypeSize.isAccessibilitySize {
            // Accessibility text receives the full content lane below the compact icon row,
            // preventing the icon and chevron from compressing either heading into fragments.
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    disclosureIcon
                    Spacer(minLength: 0)
                    disclosureChevron
                }
                SippedSettingsSectionHeader(title: title, subtitle: subtitle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            // Standard text sizes keep the familiar single-row disclosure presentation.
            HStack(alignment: .top, spacing: 12) {
                disclosureIcon
                SippedSettingsSectionHeader(title: title, subtitle: subtitle)
                disclosureChevron
            }
        }
    }

    private var disclosureIcon: some View {
        Image(systemName: systemImage)
            .font(.headline.weight(.semibold))
            .foregroundStyle(SippedThemeColor.accentText)
            .frame(width: 28, height: 28)
    }

    private var disclosureChevron: some View {
        Image(systemName: "chevron.down")
            .font(.caption.weight(.semibold))
            .foregroundStyle(SippedThemeColor.secondaryText)
            .rotationEffect(.degrees(isExpanded ? 0 : -90))
            .frame(minHeight: 28)
    }
}

enum SippedSettingsActionKind {
    case primary
    case reset
    case destructive
}

struct SippedSettingsActionButton: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let title: String
    let subtitle: String?
    let systemImage: String
    let kind: SippedSettingsActionKind
    let action: () -> Void

    init(
        title: String,
        subtitle: String? = nil,
        systemImage: String,
        kind: SippedSettingsActionKind,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.kind = kind
        self.action = action
    }

    var body: some View {
        // The role controls semantics and colour together: resets remain neutral, primary actions
        // use the accent, and only irreversible operations receive the destructive treatment.
        switch kind {
        case .primary:
            actionButton
                .sippedPrimaryAction()
        case .reset:
            actionButton
                .sippedSecondaryAction()
        case .destructive:
            destructiveActionButton
                .sippedDestructiveAction()
        }
    }

    private var actionButton: some View {
        Button(action: action) {
            actionLabel
        }
    }

    private var destructiveActionButton: some View {
        Button(role: .destructive, action: action) {
            actionLabel
        }
    }

    @ViewBuilder
    private var actionLabel: some View {
        // The button style applies padding and the 44-point minimum to the finished control.
        // Giving the label its own minimum would add that padding on top and inflate every reset.
        if dynamicTypeSize.isAccessibilitySize {
            // Moving the symbol above the copy leaves the whole button width available to large
            // text while allowing the styled surface to grow with the content.
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: systemImage)
                actionCopy
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                actionCopy
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var actionCopy: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .fontWeight(.regular)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SettingsMetricTile: View {
    let label: String
    let value: Int
    let systemImage: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.title3.weight(.bold))
                .foregroundStyle(SippedThemeColor.accentText)
                .frame(width: 34, height: 34)
                .background(SippedThemeColor.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                Text("\(value)")
                    .font(.title2.weight(.bold))
                Text(label)
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
        .sippedThemeResponsive()
    }
}

struct SettingsActionLabel: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let title: String
    let subtitle: String
    let systemImage: String

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                // Keeping navigation chrome on its own row gives the title and explanation the
                // full card width at accessibility sizes instead of forcing narrow word wrapping.
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        actionIcon
                        Spacer(minLength: 0)
                        actionChevron
                    }
                    actionCopy
                }
            } else {
                HStack(spacing: 12) {
                    actionIcon
                    actionCopy
                    Spacer(minLength: 0)
                    actionChevron
                }
            }
        }
        // Two-line destination rows keep room for their explanation without oversized icon tiles
        // or surplus padding; accessibility copy still determines the height when it wraps.
        .padding(12)
        .frame(minHeight: 60)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(SippedThemeColor.strongSurfaceStroke, lineWidth: 1)
        )
        .sippedThemeResponsive()
    }

    private var actionIcon: some View {
        Image(systemName: systemImage)
            .font(.headline.weight(.semibold))
            .foregroundStyle(SippedThemeColor.onAccent)
            .frame(width: 32, height: 32)
            .background(SippedThemeColor.accent, in: RoundedRectangle(cornerRadius: 10))
    }

    private var actionCopy: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SippedThemeColor.primaryText)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var actionChevron: some View {
        Image(systemName: "chevron.right")
            .font(.caption.weight(.bold))
            .foregroundStyle(SippedThemeColor.secondaryText)
    }
}

nonisolated enum MissingDataCategory: String, CaseIterable, Identifiable, Hashable, Sendable {
    case image
    case flavourTags
    case rating
    case originMarket
    case contextTags
    case notes
    case story

    var id: String { rawValue }

    static func availableCategories(showsStories: Bool) -> [MissingDataCategory] {
        // Story maintenance is meaningful only while the selected brand presents stories. Keeping
        // the category out of the row list also removes its zero count from the page total.
        allCases.filter { category in
            category != .story || showsStories
        }
    }

    func isAvailable(showsStories: Bool) -> Bool {
        self != .story || showsStories
    }

    var title: String {
        switch self {
        case .image: "Image"
        case .flavourTags: "Flavour tags"
        case .rating: "Rating"
        // The model does not store an origin or market field; an edition tag is the available
        // collection metadata this maintenance row can actually help the user complete.
        case .originMarket: "Edition tag"
        case .contextTags: "Context tags"
        case .notes: "Notes"
        case .story: "Can Story"
        }
    }

    var listHeading: String {
        // Destination navigation keeps the concise category name while the first card explains
        // exactly what is missing instead of duplicating that title.
        switch self {
        case .image: "Missing shelf photos"
        case .flavourTags: "Missing flavour tags"
        case .rating: "Missing ratings"
        case .originMarket: "Missing edition tags"
        case .contextTags: "Missing context tags"
        case .notes: "Missing notes"
        case .story: "Missing can stories"
        }
    }

    var systemImage: String {
        switch self {
        case .image: "photo"
        case .flavourTags: "tag"
        case .rating: "star.fill"
        case .originMarket: "globe.europe.africa.fill"
        case .contextTags: "message.fill"
        case .notes: "note.text"
        case .story: "book.closed.fill"
        }
    }

    var emptyMessage: String {
        switch self {
        case .image: "Every drink has a picture ready for the shelf."
        case .flavourTags: "Every drink has flavour tags to help browsing."
        case .rating: "Every consumed drink has a rating."
        case .originMarket: "Every drink has an edition tag."
        case .contextTags: "Every drink has context tags tucked away."
        case .notes: "Every drink has a note tucked away."
        case .story: "Every drink has its can story recorded."
        }
    }

    var listSubtitle: String {
        switch self {
        case .image: "Drinks without shelf photos."
        case .flavourTags: "Drinks that could use flavour tags."
        case .rating: "Consumed drinks waiting for a rating."
        case .originMarket: "Drinks without an edition tag."
        case .contextTags: "Drinks without context tags."
        case .notes: "Drinks without collection notes."
        case .story: "Drinks without their printed can story."
        }
    }

    func matchingCans(in cans: [Can], showsStories: Bool = true) -> [Can] {
        // The maintenance list is intentionally sorted by name so cleanup feels predictable.
        cans
            .filter { matches($0, showsStories: showsStories) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func matches(_ can: Can, showsStories: Bool) -> Bool {
        // Missing-data cleanup only applies to drinks that have actually been tried.
        guard can.status == .drank else { return false }

        switch self {
        case .image:
            return can.photoData == nil
        case .flavourTags:
            return can.flavourTags.isEmpty
        case .rating:
            return can.status == .drank && can.rating <= 0
        case .originMarket:
            return can.editionTags.isEmpty
        case .contextTags:
            // Quick Context persists its current selections as occasion and mood arrays.
            // A drink has context as soon as either group contains a value, matching Stats.
            return can.displayOccasionTags.isEmpty && can.displayMoodTags.isEmpty
        case .notes:
            return can.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .story:
            // The brand is the feature gate, while the persisted per-can choice says whether an
            // empty printed story is genuinely missing for this particular drink.
            return showsStories
                && can.hasStory
                && can.story.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}

struct MissingDataSettingsSection: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let brandID: BrandID
    let showsStories: Bool
    let indexSnapshot: SettingsTaxonomyIndexSnapshot
    let onSelect: (MissingDataCategory) -> Void

    private var rows: [(category: MissingDataCategory, count: Int)] {
        // Every category comes from the same immutable revision, so the badge and rows cannot mix
        // counts from separate per-category scans during one SwiftUI evaluation.
        indexSnapshot.missingRows(brandID: brandID, showsStories: showsStories)
    }

    private var totalMissing: Int {
        rows.reduce(0) { $0 + $1.count }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if indexSnapshot.isReady {
                missingDataSummary

                VStack(spacing: 8) {
                    ForEach(rows, id: \.category) { row in
                        Button {
                            onSelect(row.category)
                        } label: {
                            MissingDataCategoryRow(category: row.category, count: row.count)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("settings.missing-data.\(row.category.rawValue)")
                    }
                }
            } else {
                // A cold direct route presents an honest loading state instead of publishing a
                // transient "All tidy" result before the first complete index has arrived.
                ProgressView("Checking collection…")
                    .font(.subheadline)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .frame(maxWidth: .infinity, minHeight: 88, alignment: .center)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sippedThemeResponsive()
    }

    @ViewBuilder
    private var missingDataSummary: some View {
        if dynamicTypeSize.isAccessibilitySize {
            // The status badge moves below the explanation so both remain readable without
            // forcing the explanatory sentence into a one-word-wide column.
            VStack(alignment: .leading, spacing: 10) {
                missingDataExplanation
                missingDataCountBadge
            }
        } else {
            HStack(alignment: .top, spacing: 12) {
                missingDataExplanation
                Spacer(minLength: 0)
                missingDataCountBadge
            }
        }
    }

    private var missingDataExplanation: some View {
        Text("Find drinks that could use a little more collection detail.")
            .font(.subheadline)
            .foregroundStyle(SippedThemeColor.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var missingDataCountBadge: some View {
        Text(totalMissing == 0 ? "All tidy" : "\(totalMissing) to review")
            .font(.caption.weight(.bold))
            .foregroundStyle(totalMissing == 0 ? SippedThemeColor.success : SippedThemeColor.secondaryText)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(SippedThemeColor.elevatedCard, in: Capsule())
            .overlay(Capsule().stroke(SippedThemeColor.strongSurfaceStroke, lineWidth: 1))
    }
}

private struct MissingDataCategoryRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let category: MissingDataCategory
    let count: Int

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                // The icon, count and navigation affordance retain a compact first row while the
                // category copy receives the full card width below it.
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        categoryIcon
                        Spacer(minLength: 0)
                        categoryCount
                        categoryChevron
                    }
                    categoryCopy
                }
            } else {
                HStack(spacing: 12) {
                    categoryIcon
                    categoryCopy
                    Spacer(minLength: 0)
                    categoryCount
                    categoryChevron
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(SippedThemeColor.strongSurfaceStroke, lineWidth: 1)
        )
    }

    private var categoryIcon: some View {
        Image(systemName: category.systemImage)
            .font(.headline.weight(.semibold))
            .foregroundStyle(count == 0 ? SippedThemeColor.success : SippedThemeColor.accent)
            .frame(width: 36, height: 36)
            .background(
                (count == 0 ? SippedThemeColor.success : SippedThemeColor.accent).opacity(0.14),
                in: RoundedRectangle(cornerRadius: 8)
            )
    }

    private var categoryCopy: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(category.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SippedThemeColor.primaryText)
            Text(count == 0 ? category.emptyMessage : "\(count) drink\(count == 1 ? "" : "s") to fill in")
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var categoryCount: some View {
        Text("\(count)")
            .font(.callout.weight(.bold))
            .foregroundStyle(count == 0 ? SippedThemeColor.success : SippedThemeColor.primaryText)
            .monospacedDigit()
            .frame(minWidth: 28, alignment: .trailing)
    }

    private var categoryChevron: some View {
        Image(systemName: "chevron.right")
            .font(.caption.weight(.bold))
            .foregroundStyle(SippedThemeColor.secondaryText)
    }
}

struct MissingDataDrinkListView: View {
    let category: MissingDataCategory
    let drinks: [Can]
    let isIndexReady: Bool
    let openDrink: (Can) -> Void

    init(
        category: MissingDataCategory,
        drinks: [Can],
        isIndexReady: Bool = true,
        openDrink: @escaping (Can) -> Void
    ) {
        self.category = category
        self.drinks = drinks
        self.isIndexReady = isIndexReady
        self.openDrink = openDrink
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Label(category.listHeading, systemImage: category.systemImage)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(SippedThemeColor.primaryText)

                    Text(drinks.isEmpty ? category.emptyMessage : category.listSubtitle)
                        .font(.subheadline)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))

                if !isIndexReady {
                    ProgressView("Checking collection…")
                        .frame(maxWidth: .infinity, minHeight: 160)
                } else if drinks.isEmpty {
                    MissingDataEmptyState(category: category)
                } else {
                    VStack(spacing: 10) {
                        ForEach(drinks) { can in
                            Button {
                                openDrink(can)
                            } label: {
                                MissingDataDrinkRow(can: can, category: category)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .sippedPrimaryContentLayout(topPadding: 16, bottomPadding: 16)
        }
        .navigationTitle(category.title)
        .sippedInlineNavigationTitle()
        .sippedScrollableBottomInset(SippedScrollableChrome.floatingTabBarClearance)
        .sippedScreenBackground()
        .sippedThemeResponsive()
    }
}

private struct MissingDataDrinkRow: View {
    @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
    let can: Can
    let category: MissingDataCategory

    private var tagSummary: String {
        let names = (can.editionTags + can.specialTags + can.flavourTags).map(\.name)
        if !names.isEmpty { return names.joined(separator: ", ") }
        return WishlistFeatureVisibility.presents(
            status: can.status,
            isEnabled: wishlistFeaturesEnabled
        ) ? can.status.rawValue : "No tags"
    }

    var body: some View {
        HStack(spacing: 12) {
            CachedDrinkThumbnail(
                photoData: can.photoData,
                cacheKey: ThumbnailCache.key(
                    for: can.persistentModelID,
                    photoRevision: can.photoRevision,
                    photoData: can.photoData,
                    variant: "missing-data"
                )
            ) {
                AnyView(
                    Image(systemName: category.systemImage)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(SippedThemeColor.accentText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(SippedThemeColor.accent.opacity(0.12))
                )
            }
            .frame(width: 52, height: 68)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(SippedThemeColor.surfaceStroke, lineWidth: 1)
            )

            VStack(alignment: .leading, spacing: 4) {
                Text(can.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.primaryText)
                    .lineLimit(1)

                Text(tagSummary)
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .lineLimit(1)

                if can.status == .drank, can.rating > 0 {
                    StarRatingDisplay(rating: can.rating, size: 10, spacing: 1)
                }
            }

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(SippedThemeColor.secondaryText)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(SippedThemeColor.primaryText.opacity(0.08), lineWidth: 1)
        )
    }
}

private struct MissingDataEmptyState: View {
    let category: MissingDataCategory

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.seal.fill")
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(SippedThemeColor.successText)

            Text(category.emptyMessage)
                .font(.headline)
                .foregroundStyle(SippedThemeColor.primaryText)
                .multilineTextAlignment(.center)

            Text("Nothing needs attention here right now.")
                .font(.subheadline)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(SippedThemeColor.success.opacity(0.28), lineWidth: 1)
        )
    }
}

enum BackupRestoreConflictDecision: String, CaseIterable, Identifiable {
    case skip = "Skip"
    case replace = "Replace"

    var id: String { rawValue }
}

// A single presentation model keeps progress copy truthful in both Settings and the restore
// preview. Cancellation is offered only while no persistent or preference mutation has started.
struct BackupRestoreOperationProgress: Equatable {
    let title: String
    let detail: String
    let completed: Int?
    let total: Int?
    let isCancellable: Bool

    var fractionCompleted: Double? {
        guard let completed, let total, total > 0 else { return nil }
        return min(max(Double(completed) / Double(total), 0), 1)
    }

    static let snapshotting = BackupRestoreOperationProgress(
        title: "Preparing backup analysis",
        detail: "Taking a safe snapshot of the current collection.",
        completed: nil,
        total: nil,
        isCancellable: true
    )

    static let preparingRestore = BackupRestoreOperationProgress(
        title: "Preparing restore",
        detail: "Checking the selected choices before any data changes.",
        completed: nil,
        total: nil,
        isCancellable: true
    )

    static let creatingRecovery = BackupRestoreOperationProgress(
        title: "Creating recovery backup",
        detail: "Writing and verifying a local recovery ZIP before replacement begins.",
        completed: nil,
        total: nil,
        isCancellable: true
    )

    static let applying = BackupRestoreOperationProgress(
        title: "Applying restore",
        detail: "Sipped is updating the collection. This phase cannot be cancelled safely.",
        completed: nil,
        total: nil,
        isCancellable: false
    )

    static func applying(completed: Int, total: Int) -> Self {
        BackupRestoreOperationProgress(
            title: "Applying restore",
            detail: "Sipped is updating the collection. This phase cannot be cancelled safely.",
            completed: completed,
            total: total,
            isCancellable: false
        )
    }

    static let saving = BackupRestoreOperationProgress(
        title: "Saving restored data",
        detail: "Sipped is making the complete restore durable. This cannot be cancelled.",
        completed: nil,
        total: nil,
        isCancellable: false
    )

    static func analysis(_ progress: BackupRestoreAnalysisProgress) -> Self {
        let title: String
        let detail: String
        switch progress.phase {
        case .readingArchive:
            title = "Reading backup"
            detail = "Verifying the ZIP and decoding collection.json."
        case .validatingArchive:
            title = "Validating backup"
            detail = "Checking record identities, values and restore scope."
        case .matchingDrinks:
            title = "Comparing drinks"
            detail = "Finding exact matches, new drinks and conflicts."
        case .matchingExpeditions:
            title = "Comparing Expedition packs"
            detail = "Checking pack ownership, identities and saved links."
        }
        return BackupRestoreOperationProgress(
            title: title,
            detail: detail,
            completed: progress.completed,
            total: progress.total,
            isCancellable: true
        )
    }
}

struct BackupRestoreProgressOverlay: View {
    let progress: BackupRestoreOperationProgress
    let onCancel: (() -> Void)?

    var body: some View {
        ZStack {
            Color.black.opacity(0.36)
                .ignoresSafeArea()
            VStack(spacing: 12) {
                if let fraction = progress.fractionCompleted {
                    ProgressView(value: fraction)
                        .progressViewStyle(.linear)
                } else {
                    ProgressView()
                        .controlSize(.large)
                }
                Text(progress.title)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                Text(progress.detail)
                    .font(.subheadline)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .multilineTextAlignment(.center)
                if progress.isCancellable, let onCancel {
                    Button("Cancel", action: onCancel)
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("backup.restore.progress.cancel")
                }
            }
            .padding(22)
            .frame(maxWidth: 360)
            .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 18))
            .padding(24)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("backup.restore.progress")
    }
}

struct BackupRestorePreviewView: View {
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
    let analysis: BackupRestoreAnalysis
    let progress: BackupRestoreOperationProgress?
    let onCancel: () -> Void
    let onRestore: (Set<UUID>, Set<UUID>, Set<String>, Set<String>, Bool, BackupRestoreMode) -> Void

    @State private var replacingIDs: Set<UUID> = []
    @State private var replacingExpeditionPackIDs: Set<UUID> = []
    @State private var replacingPackagingConflictIDs: Set<String> = []
    @State private var replacingTagConflictIDs: Set<String> = []
    @State private var restoresPersonalisation: Bool
    @State private var restoreMode: BackupRestoreMode = .merge
    @State private var showingReplaceConfirmation = false

    private var replacementCount: Int {
        replacingIDs.count + replacingExpeditionPackIDs.count
            + replacingPackagingConflictIDs.count + replacingTagConflictIDs.count
    }

    private var skippedCount: Int {
        analysis.duplicates.count + analysis.expeditionPackConflicts.count
            + analysis.packagingConflicts.count + analysis.tagConflicts.count - replacementCount
    }

    init(
        analysis: BackupRestoreAnalysis,
        progress: BackupRestoreOperationProgress? = nil,
        onCancel: @escaping () -> Void,
        onRestore: @escaping (Set<UUID>, Set<UUID>, Set<String>, Set<String>, Bool, BackupRestoreMode) -> Void
    ) {
        self.analysis = analysis
        self.progress = progress
        self.onCancel = onCancel
        self.onRestore = onRestore
        // A preferences-only archive has no useful action without its settings. Other backups
        // keep personalisation opt-in so restoring drinks never surprises the user.
        _restoresPersonalisation = State(
            initialValue: analysis.scope.kind == .preferencesOnly
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(scopeTitle)
                            .font(.headline)
                        Text("Backup v\(analysis.export.version), created \(analysis.export.exportDate.formatted(date: .abbreviated, time: .shortened)).")
                            .font(.subheadline)
                            .foregroundStyle(SippedThemeColor.secondaryText)
                        Text(restoreModeDescription)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(SippedThemeColor.primaryText)
                        Text("If iCloud Sync is active, restored uploads and deletions can propagate to your other devices. Sipped does not wait for iCloud to become idle.")
                            .font(.caption)
                            .foregroundStyle(SippedThemeColor.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))

                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 132), spacing: 10)],
                        spacing: 10
                    ) {
                        BackupRestorePreviewMetric(label: "New drinks", value: analysis.newCans.count)
                        BackupRestorePreviewMetric(
                            label: "Exact matches skipped",
                            value: analysis.exactDuplicateCount
                        )
                        BackupRestorePreviewMetric(label: "Drink conflicts", value: analysis.duplicates.count)
                        BackupRestorePreviewMetric(label: "Tags", value: analysis.export.tagNutrition.count)
                        if !analysis.tagConflicts.isEmpty {
                            BackupRestorePreviewMetric(label: "Tag conflicts", value: analysis.tagConflicts.count)
                        }
                        BackupRestorePreviewMetric(
                            label: "Expedition packs",
                            value: analysis.export.expeditions?.packs.count ?? 0
                        )
                        BackupRestorePreviewMetric(
                            label: "Pack conflicts",
                            value: analysis.expeditionPackConflicts.count
                        )
                        BackupRestorePreviewMetric(
                            label: "Packaging variants",
                            value: analysis.export.packagingVariants?.variants.count ?? 0
                        )
                        BackupRestorePreviewMetric(
                            label: "Packaging conflicts",
                            value: analysis.packagingConflicts.count
                        )
                        BackupRestorePreviewMetric(
                            label: "Notification history",
                            value: analysis.export.achievementNotificationHistory?
                                .handledIdentities.count ?? 0
                        )
                        if let shelves = analysis.export.smartShelves {
                            BackupRestorePreviewMetric(label: "Smart Shelves", value: shelves.filter { !$0.isDeleted }.count)
                            BackupRestorePreviewMetric(label: "Shelf deletions", value: shelves.filter(\.isDeleted).count)
                        }
                    }

                    if analysis.export.smartShelves != nil {
                        Text("Smart Shelves are merged in both restore modes. Only saved deletions remove shelves; omitted shelves stay unchanged.")
                            .font(.footnote)
                            .foregroundStyle(SippedThemeColor.secondaryText)
                    }

                    if analysis.export.version >= 14 {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Restore behaviour")
                                .font(.headline)
                            Picker("Restore behaviour", selection: $restoreMode) {
                                Text("Merge").tag(BackupRestoreMode.merge)
                                Text("Replace backup scope").tag(BackupRestoreMode.replace)
                            }
                            .pickerStyle(.segmented)
                            .accessibilityIdentifier("backup.restore.mode")
                            Text(restoreMode == .merge
                                ? "Merge keeps local-only records and reconciles matching stable sync IDs."
                                : "Replace removes records in this backup’s scope that are absent from the ZIP. A verified local recovery ZIP is created first.")
                                .font(.caption)
                                .foregroundStyle(
                                    restoreMode == .replace
                                        ? SippedThemeColor.warning
                                        : SippedThemeColor.secondaryText
                                )
                        }
                        .padding(14)
                        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
                    }

                    if !analysis.includedBrandIDs.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Included brands")
                                .font(.subheadline.weight(.bold))
                            ForEach(analysis.includedBrandIDs) { brandID in
                                Label(brandDescription(brandID), systemImage: "shippingbox.fill")
                                    .font(.subheadline)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
                    }

                    if analysis.export.personalisation != nil {
                        Toggle("Restore themes, fridge and preferences", isOn: $restoresPersonalisation)
                            .disabled(analysis.scope.kind == .preferencesOnly)
                            .accessibilityIdentifier("backup.restore.personalisation")
                        Text("Per-device app icon selection and system notification permission are never restored.")
                            .font(.caption)
                            .foregroundStyle(SippedThemeColor.secondaryText)
                    }

                    if !analysis.duplicates.isEmpty
                        || !analysis.expeditionPackConflicts.isEmpty
                        || !analysis.packagingConflicts.isEmpty || !analysis.tagConflicts.isEmpty {
                        Text("Changed matching records")
                            .font(.headline)

                        ViewThatFits(in: .horizontal) {
                            HStack {
                                conflictChoiceButtons
                                Spacer()
                                conflictChoiceSummary
                            }
                            VStack(alignment: .leading, spacing: 8) {
                                conflictChoiceButtons
                                conflictChoiceSummary
                            }
                        }

                        ForEach(analysis.duplicates) { duplicate in
                            BackupRestoreConflictRow(
                                duplicate: duplicate,
                                decision: conflictDecision(for: duplicate),
                                brandName: displayName(for: duplicate.incoming.brandIDRaw)
                            )
                        }
                        ForEach(analysis.expeditionPackConflicts) { conflict in
                            ExpeditionPackRestoreConflictRow(
                                conflict: conflict,
                                replacesExisting: replacingExpeditionPackIDs.contains(conflict.id),
                                setReplacesExisting: { replaces in
                                    if replaces {
                                        replacingExpeditionPackIDs.insert(conflict.id)
                                    } else {
                                        replacingExpeditionPackIDs.remove(conflict.id)
                                    }
                                }
                            )
                        }
                        ForEach(analysis.packagingConflicts) { conflict in
                            PackagingRestoreConflictRow(
                                conflict: conflict,
                                decision: packagingConflictDecision(for: conflict)
                            )
                        }
                        ForEach(analysis.tagConflicts) { conflict in
                            TagRestoreConflictRow(
                                conflict: conflict,
                                existingOwner: tagOwnerName(for: conflict.existing),
                                incomingOwner: tagOwnerName(for: conflict.incoming),
                                decision: tagConflictDecision(for: conflict)
                            )
                            .disabled(restoreMode == .replace)
                        }
                    }
                }
                .sippedPrimaryContentLayout(topPadding: 16, bottomPadding: 16)
            }
            .sippedScreenBackground()
            .navigationTitle("Restore Preview")
            .accessibilityIdentifier("backup.restore.preview")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                        .disabled(progress?.isCancellable == false)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Restore") {
                        if restoreMode == .replace {
                            showingReplaceConfirmation = true
                        } else {
                            submitRestore()
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(progress != nil)
                    .accessibilityIdentifier("backup.restore.confirm")
                }
            }
        }
        .allowsHitTesting(progress == nil)
        .accessibilityHidden(progress != nil)
        .overlay {
            if let progress {
                BackupRestoreProgressOverlay(
                    progress: progress,
                    onCancel: progress.isCancellable ? onCancel : nil
                )
            }
        }
        .interactiveDismissDisabled(progress != nil)
        .sippedThemeTint()
        .sippedThemeResponsive()
        .alert("Replace synced data?", isPresented: $showingReplaceConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Replace Synced Data", role: .destructive, action: submitRestore)
        } message: {
            Text("Sipped will first create and verify a local recovery ZIP. It will then delete data absent from this backup’s scope; those deletions may sync to your other devices.")
        }
    }

    private var restoreModeDescription: String {
        restoreMode == .merge
            ? "Merge never deletes local-only records."
            : "Replace makes this device’s selected backup scope match the ZIP."
    }

    private func submitRestore() {
        onRestore(
            replacingIDs,
            replacingExpeditionPackIDs,
            replacingPackagingConflictIDs,
            replacingTagConflictIDs,
            restoresPersonalisation,
            restoreMode
        )
    }

    private var scopeTitle: String {
        switch analysis.scope.kind {
        case .completeApp: "Complete app backup"
        case .selectedBrand: "One-brand backup"
        case .preferencesOnly: "Preferences-only backup"
        }
    }

    private var conflictChoiceButtons: some View {
        HStack {
            Button("Skip All Conflicts") {
                replacingIDs.removeAll()
                replacingExpeditionPackIDs.removeAll()
                replacingPackagingConflictIDs.removeAll()
                replacingTagConflictIDs.removeAll()
            }
                .buttonStyle(.bordered)
            Button("Replace All Conflicts") {
                replacingIDs = Set(analysis.duplicates.map(\.id))
                replacingExpeditionPackIDs = Set(analysis.expeditionPackConflicts.map(\.id))
                replacingPackagingConflictIDs = Set(analysis.packagingConflicts.map(\.id))
                replacingTagConflictIDs = Set(analysis.tagConflicts.map(\.id))
            }
            .buttonStyle(.bordered)
        }
    }

    private var conflictChoiceSummary: some View {
        Text("\(replacementCount) replace, \(skippedCount) skip")
            .font(.caption.weight(.semibold))
            .foregroundStyle(SippedThemeColor.secondaryText)
    }

    private func brandDescription(_ brandID: BrandID) -> String {
        let name = analysis.displayName(
            for: brandID,
            currentPreferences: brandPreferencesController.document
        )
        let enabled = brandPreferencesController.document.preference(for: brandID)?.isEnabled == true
        return enabled ? name : "\(name) (disabled)"
    }

    private func displayName(for rawBrandID: String?) -> String {
        guard let rawBrandID else { return "Unknown brand" }
        return analysis.displayName(
            for: BrandID(rawValue: rawBrandID),
            currentPreferences: brandPreferencesController.document
        )
    }

    private func conflictDecision(for duplicate: BackupRestoreConflictItem) -> Binding<BackupRestoreConflictDecision> {
        Binding(
            get: {
                replacingIDs.contains(duplicate.id) ? .replace : .skip
            },
            set: { decision in
                switch decision {
                case .skip:
                    replacingIDs.remove(duplicate.id)
                case .replace:
                    replacingIDs.insert(duplicate.id)
                }
            }
        )
    }

    private func packagingConflictDecision(
        for conflict: PackagingRestoreConflict
    ) -> Binding<BackupRestoreConflictDecision> {
        Binding(
            get: {
                replacingPackagingConflictIDs.contains(conflict.id) ? .replace : .skip
            },
            set: { decision in
                switch decision {
                case .skip:
                    replacingPackagingConflictIDs.remove(conflict.id)
                case .replace:
                    replacingPackagingConflictIDs.insert(conflict.id)
                }
            }
        )
    }

    private func tagOwnerName(for tag: TagNutritionExport) -> String {
        tag.brandIDRaw.map { displayName(for: $0) } ?? String(localized: "Global")
    }

    private func tagConflictDecision(for conflict: BackupRestoreTagConflict) -> Binding<BackupRestoreConflictDecision> {
        // Replace mode already requires a separate confirmation for the whole scope.
        if restoreMode == .replace { return .constant(.replace) }
        return Binding(
            get: { replacingTagConflictIDs.contains(conflict.id) ? .replace : .skip },
            set: { decision in
                switch decision {
                case .skip: replacingTagConflictIDs.remove(conflict.id)
                case .replace: replacingTagConflictIDs.insert(conflict.id)
                }
            }
        )
    }
}

private struct TagRestoreConflictRow: View {
    let conflict: BackupRestoreTagConflict
    let existingOwner: String
    let incomingOwner: String
    @Binding var decision: BackupRestoreConflictDecision

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tag conflict")
                .font(.caption.weight(.bold))
                .foregroundStyle(SippedThemeColor.secondaryText)
            Text(conflict.incoming.name).font(.headline)
            details("On this device", tag: conflict.existing, owner: existingOwner)
            details("In backup", tag: conflict.incoming, owner: incomingOwner)
            Text("Skipping keeps the current tag and its values on linked drinks.")
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
            Picker("Tag action", selection: $decision) {
                Text("Skip").tag(BackupRestoreConflictDecision.skip)
                Text("Replace").tag(BackupRestoreConflictDecision.replace)
            }
            .pickerStyle(.segmented)
        }
        .padding(14)
        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .contain)
    }

    // Show raw overrides because a missing value and an explicit zero have different meanings.
    private func details(_ title: LocalizedStringKey, tag: TagNutritionExport, owner: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.semibold))
            Text("\(tag.name) · \(TagKind(rawValue: tag.kind)?.displayName ?? tag.kind) · \(owner)")
            if tag.kind == TagKind.edition.rawValue {
                LabeledContent("Caffeine", value: tag.caffeineMilligrams.map { String(localized: "\($0) mg") } ?? String(localized: "Default"))
                LabeledContent("Taurine", value: tag.taurineMilligrams.map { String(localized: "\($0) mg") } ?? String(localized: "Default"))
                LabeledContent("Sugar", value: tag.sugarGrams.map { String(localized: "\($0) g") } ?? String(localized: "Default"))
                LabeledContent("Completion total", value: tag.completionTotal?.formatted() ?? String(localized: "Automatic"))
            }
        }
        .font(.subheadline)
    }
}

private struct PackagingRestoreConflictRow: View {
    let conflict: PackagingRestoreConflict
    @Binding var decision: BackupRestoreConflictDecision

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(conflict.kind.rawValue)
                .font(.caption.weight(.bold))
                .foregroundStyle(SippedThemeColor.secondaryText)
            Text(conflict.title)
                .font(.headline)
            LabeledContent("On this device", value: conflict.existingDetail)
            LabeledContent("In backup", value: conflict.incomingDetail)
            Picker("Restore decision", selection: $decision) {
                Text("Skip").tag(BackupRestoreConflictDecision.skip)
                Text("Replace").tag(BackupRestoreConflictDecision.replace)
            }
            .pickerStyle(.segmented)
        }
        .padding(14)
        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .contain)
    }
}

// Adoption reuses the same compact metric tile as manual backup conflict previews so both review
// flows present held-back records consistently.
struct BackupRestorePreviewMetric: View {
    let label: String
    let value: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)").font(.title2.weight(.bold))
            Text(label)
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
    }
}

struct BackupRestoreConflictRow: View {
    @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
    let duplicate: BackupRestoreConflictItem
    @Binding var decision: BackupRestoreConflictDecision
    let brandName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(duplicate.incoming.name)
                    .font(.headline)
                Text(brandName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.accentText)
                Text("Added \(duplicate.incoming.dateAdded.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                Text("Stable ID: \(duplicate.id.uuidString.lowercased())")
                    .font(.caption2.monospaced())
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .textSelection(.enabled)
                Text("Changed: \(changedFieldLabels.joined(separator: ", "))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 10) { comparisonCards }
                VStack(alignment: .leading, spacing: 10) { comparisonCards }
            }

            Text("Replace swaps the complete tracking record, including notes, story, photo, dates and personal fields shown in the change summary.")
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            Picker("Duplicate Action", selection: $decision) {
                ForEach(BackupRestoreConflictDecision.allCases) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(14)
        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(decision == .replace ? SippedThemeColor.accent.opacity(0.5) : SippedThemeColor.primaryText.opacity(0.08), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var comparisonCards: some View {
        BackupRestoreCanSummary(
            title: "Existing",
            status: WishlistFeatureVisibility.presents(
                status: duplicate.existing.status,
                isEnabled: wishlistFeaturesEnabled
            ) ? duplicate.existing.status.rawValue : nil,
            rating: duplicate.existing.rating,
            size: duplicate.existing.displaySizeDescription,
            tags: (duplicate.existing.editionTags + duplicate.existing.specialTags
                + duplicate.existing.flavourTags).map(\.name)
        )
        BackupRestoreCanSummary(
            title: "From backup",
            status: WishlistFeatureVisibility.presents(
                statusRawValue: duplicate.incoming.status,
                isEnabled: wishlistFeaturesEnabled
            ) ? duplicate.incoming.status : nil,
            rating: duplicate.incoming.rating,
            size: duplicate.incoming.size ?? CanSize.ml500.rawValue,
            tags: duplicate.incoming.editionTags + duplicate.incoming.specialTags
                + duplicate.incoming.flavourTags
        )
    }

    private var changedFieldLabels: [String] {
        var labels: [String] = []
        let existing = duplicate.existing
        let incoming = duplicate.incoming
        if existing.name != incoming.name { labels.append("name") }
        if existing.catalogueDrinkIDRaw != incoming.catalogueDrinkIDRaw
            || existing.aliases != incoming.aliases
            || existing.manuallyStoredBarcodes != incoming.manuallyStoredBarcodes {
            labels.append("identity metadata")
        }
        if existing.status.rawValue != incoming.status
            || existing.buyAgain?.rawValue != incoming.buyAgain {
            labels.append("status")
        }
        if archiveSecond(existing.dateAdded) != archiveSecond(incoming.dateAdded)
            || existing.displayDateBought.map(archiveSecond) != incoming.dateBought.map(archiveSecond)
            || existing.dateDrank.map(archiveSecond) != incoming.dateDrank.map(archiveSecond) {
            labels.append("dates")
        }
        if existing.rating != incoming.rating
            || existing.tasteRating != incoming.tasteRating
            || existing.canDesignRating != incoming.canDesignRating
            || existing.chaosRating != incoming.chaosRating
            || existing.emotionalAttachmentRating != incoming.emotionalAttachmentRating {
            labels.append("ratings")
        }
        if existing.notes != incoming.notes { labels.append("notes") }
        if existing.story != incoming.story || existing.hasStory != incoming.hasStory {
            labels.append("story")
        }
        if existing.hasTexture != incoming.hasTexture { labels.append("can texture") }
        if existing.photoData.map({ Data($0) }) != duplicate.photoData { labels.append("photo") }
        if Set(existing.flavourTags.map(\.name)) != Set(incoming.flavourTags)
            || Set(existing.editionTags.map(\.name)) != Set(incoming.editionTags)
            || Set(existing.specialTags.map(\.name)) != Set(incoming.specialTags) {
            labels.append("tags")
        }
        if existing.customPrice != incoming.customPrice
            || existing.customCaffeineMilligrams != incoming.customCaffeineMilligrams
            || existing.customTaurineMilligrams != incoming.customTaurineMilligrams
            || existing.customSugarGrams != incoming.customSugarGrams
            || existing.customSizeMilliliters != incoming.customSizeMilliliters
            || existing.displaySize.rawValue != incoming.size {
            labels.append("size or nutrition")
        }
        if existing.isFavourite != incoming.isFavourite
            || existing.displayShelfNames.sorted() != incoming.shelfNames.sorted()
            || existing.displayContextTags.sorted() != incoming.contextTags.sorted()
            || existing.displayOccasionTags.sorted() != incoming.occasionTags.sorted()
            || existing.displayMoodTags.sorted() != incoming.moodTags.sorted()
            || existing.temperature?.rawValue != incoming.temperature {
            labels.append("personal tracking")
        }
        return labels.isEmpty ? ["record data"] : labels
    }

    private func archiveSecond(_ date: Date) -> Int64 {
        Int64(floor(date.timeIntervalSince1970))
    }
}

private struct ExpeditionPackRestoreConflictRow: View {
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
    let conflict: ExpeditionPackRestoreConflict
    let replacesExisting: Bool
    let setReplacesExisting: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(conflict.incoming.title)
                .font(.headline)
            Text(brandName)
                .font(.caption.weight(.semibold))
                .foregroundStyle(SippedThemeColor.accentText)
            Text("Stable pack ID: \(conflict.id.uuidString.lowercased())")
                .font(.caption2.monospaced())
                .foregroundStyle(SippedThemeColor.secondaryText)
                .textSelection(.enabled)
            Text("Changed: \(changedFields.joined(separator: ", "))")
                .font(.caption.weight(.semibold))
            Text("Replace swaps the complete pack definition and its items. It does not delete collection records.")
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            Picker(
                "Expedition Pack Action",
                selection: Binding(
                    get: { replacesExisting ? BackupRestoreConflictDecision.replace : .skip },
                    set: { setReplacesExisting($0 == .replace) }
                )
            ) {
                ForEach(BackupRestoreConflictDecision.allCases) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(14)
        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(
                    replacesExisting
                        ? SippedThemeColor.accent.opacity(0.5)
                        : SippedThemeColor.primaryText.opacity(0.08),
                    lineWidth: 1
                )
        )
    }

    private var brandName: String {
        guard let rawValue = conflict.incoming.brandIDRaw else { return "Unresolved brand" }
        return brandPreferencesController.document.preference(for: BrandID(rawValue: rawValue))?
            .resolvedDisplayName() ?? "Unknown brand"
    }

    private var changedFields: [String] {
        let existing = conflict.existing
        let incoming = conflict.incoming
        var values: [String] = []
        if existing.packID != incoming.packID || existing.title != incoming.title {
            values.append("identity text")
        }
        if existing.packType != incoming.packType
            || existing.countryOrRegion != incoming.countryOrRegion {
            values.append("type or region")
        }
        if existing.sourceNotes != incoming.sourceNotes || existing.customIcon != incoming.customIcon {
            values.append("notes or icon")
        }
        if existing.items.count != incoming.items.count
            || Set(existing.items.map(\.globalDrinkKey)) != Set(incoming.items.map(\.globalDrinkKey)) {
            values.append("drink list")
        } else {
            // Matching keys can still carry updated aliases, availability or store notes.
            let existingBackups = ExpeditionStore.makeBackup(
                packs: [existing],
                associations: []
            ).packs.first?.items ?? []
            if existingBackups != incoming.items { values.append("drink details") }
        }
        if Int64(existing.lastUpdated.timeIntervalSince1970)
            != Int64(incoming.lastUpdated.timeIntervalSince1970) {
            values.append("last updated")
        }
        return values.isEmpty ? ["pack data"] : values
    }
}

struct BackupExportOptionsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
    let brandIDs: [BrandID]
    let onSelect: (BackupExportSelection) -> Void

    @State private var selectedBrandID: BrandID?

    init(brandIDs: [BrandID], onSelect: @escaping (BackupExportSelection) -> Void) {
        self.brandIDs = brandIDs
        self.onSelect = onSelect
        _selectedBrandID = State(initialValue: brandIDs.first)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Backup type") {
                    exportButton(
                        title: "Complete App",
                        detail: "All brands, images, expeditions, Smart Shelves, themes, fridge settings and notification history.",
                        selection: .completeApp
                    )

                    if brandIDs.isEmpty {
                        Text("Create a brand before exporting a selected-brand backup.")
                            .foregroundStyle(SippedThemeColor.secondaryText)
                    } else {
                        Picker("Brand", selection: $selectedBrandID) {
                            ForEach(brandIDs) { brandID in
                                Text(brandName(brandID)).tag(Optional(brandID))
                            }
                        }
                        if let selectedBrandID {
                            exportButton(
                                title: "Selected Brand",
                                detail: "This brand's records, tags, expeditions, theme and wholly single-brand Smart Shelves. Use Complete App for shelves spanning brands.",
                                selection: .selectedBrand(selectedBrandID)
                            )
                        }
                    }

                    exportButton(
                        title: "Preferences Only",
                        detail: "Themes, brand visibility, fridge layout, Smart Shelves and portable app settings; no drinks or images.",
                        selection: .preferencesOnly
                    )
                }

                Section("Privacy") {
                    Text("Backups may contain dates, ratings, prices, notes, stories, photos and saved Smart Shelf names and searches. App icon selection, system permissions and recent activity are excluded.")
                        .font(.footnote)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }
            }
            .navigationTitle("Create Backup")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .sippedThemeTint()
        .sippedThemeResponsive()
    }

    private func exportButton(
        title: String,
        detail: String,
        selection: BackupExportSelection
    ) -> some View {
        Button {
            onSelect(selection)
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("backup.export.\(title.localizedLowercase.replacingOccurrences(of: " ", with: "-"))")
    }

    private func brandName(_ brandID: BrandID) -> String {
        // User-created brands have no compiled registry definition, so always resolve through
        // the same persisted preference document used elsewhere in Settings.
        brandPreferencesController.document.displayName(for: brandID)
    }
}

struct BackupRestoreCanSummary: View {
    let title: String
    let status: String?
    let rating: Double
    let size: String
    let tags: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(SippedThemeColor.accentText)
            if let status {
                Text(status)
                    .font(.subheadline.weight(.semibold))
            }
            Text(size)
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
            if rating > 0 {
                StarRatingDisplay(rating: rating, size: 10, spacing: 1)
            }
            if !tags.isEmpty {
                Text(tags.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .topLeading)
        .padding(10)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
    }
}

struct ZipExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.sippedZip] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

extension UTType {
    static var sippedZip: UTType {
        UTType(filenameExtension: "zip") ?? .data
    }
}
