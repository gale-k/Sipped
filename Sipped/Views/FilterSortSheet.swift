import SwiftUI
import SwiftData

struct FilterSortSheet: View {
    @Binding var filter: CollectionFilter
    let showsSort: Bool
    let brandScope: BrandScope?

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
    @Query(sort: \Tag.name) private var allTags: [Tag]
    @Query private var allCans: [Can]

    @State private var workingFilter: CollectionFilter
    @State private var flavourExpanded: Bool
    @State private var editionExpanded: Bool
    @State private var specialExpanded: Bool

    init(
        filter: Binding<CollectionFilter>,
        showsSort: Bool = true,
        brandScope: BrandScope? = nil
    ) {
        self._filter = filter
        self._workingFilter = State(initialValue: filter.wrappedValue)
        self._flavourExpanded = State(initialValue: !filter.wrappedValue.flavourTagIDs.isEmpty)
        self._editionExpanded = State(initialValue: !filter.wrappedValue.editionTagIDs.isEmpty)
        self._specialExpanded = State(initialValue: !filter.wrappedValue.specialTagIDs.isEmpty)
        self.showsSort = showsSort
        self.brandScope = brandScope
    }

    private var cans: [Can] {
        guard let brandScope else { return allCans }
        return allCans.filter {
            brandScope.includes(
                brandID: $0.resolvedBrandID,
                preferences: brandPreferencesController.document
            )
        }
    }

    private var scopedTags: [Tag] {
        guard let brandScope else { return allTags }
        return allTags.filter { tag in
            // Special tags are app-wide; edition and flavour tags use persisted brand identity.
            if tag.kind == .special { return true }
            guard let brandID = tag.resolvedBrandID else { return false }
            return brandScope.includes(
                brandID: brandID,
                preferences: brandPreferencesController.document
            )
        }
    }

    private var flavourTags: [Tag] { scopedTags.filter { $0.kind == .flavour } }
    private var editionTags: [Tag] { scopedTags.filter { $0.kind == .edition } }
    private var specialTags: [Tag] { scopedTags.filter { $0.kind == .special } }
    private var hasTags: Bool { !flavourTags.isEmpty || !editionTags.isEmpty || !specialTags.isEmpty }
    private var workingMatchesCount: Int { workingFilter.apply(to: cans).count }
    private var hasWorkingChanges: Bool { workingFilter != filter }
    private var hasInvalidDateRange: Bool {
        guard let after = workingFilter.dateDrankAfter,
              let before = workingFilter.dateDrankBefore else { return false }
        return Calendar.current.startOfDay(for: after) > Calendar.current.startOfDay(for: before)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    filterSummaryCard
                    if hasTags { matchModeCard }
                    if showsSort { sortCard }
                    detailsCard
                    if hasTags { tagsCard }
                    datesCard
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .sippedScrollableBottomInset(132)
            // Keep the sheet's scroll area aligned with the selected theme instead of the default surface.
            .sippedScreenBackground()
            .navigationTitle("Filter & Sort")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .foregroundStyle(SippedThemeColor.accent)
                }
            }
            .safeAreaInset(edge: .bottom) {
                sheetActionBar
            }
        }
        .sippedThemeTint()
        .sippedThemeResponsive()
        .presentationBackground(SippedThemeColor.background.opacity(0.86))
    }

    private var filterSummaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Label("\(workingMatchesCount) match\(workingMatchesCount == 1 ? "" : "es")", systemImage: "line.3.horizontal.decrease.circle.fill")
                    .font(.headline)
                    .foregroundStyle(SippedThemeColor.accent)
                Spacer()
                if workingFilter.isActive {
                    Text("\(workingFilter.activeFilterCount) active")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(SippedThemeColor.onAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(SippedThemeColor.accent, in: Capsule())
                }
            }

            if activeSummaryItems.isEmpty {
                Text("No filters yet. Sorting still applies when you tap Apply.")
                    .font(.subheadline)
                    .foregroundStyle(SippedThemeColor.secondaryText)
            } else {
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(activeSummaryItems, id: \.self) { item in
                        FilterSummaryPill(title: item)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(SippedThemeColor.card.opacity(0.96), in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(SippedThemeColor.strongSurfaceStroke, lineWidth: 1)
        )
        .animation(.snappy(duration: 0.22), value: workingFilter)
    }

    private var sheetActionBar: some View {
        HStack(spacing: 10) {
            Button {
                SippedHaptics.selection()
                withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                    workingFilter = CollectionFilter()
                }
            } label: {
                Label("Reset", systemImage: "arrow.counterclockwise")
                    .frame(maxWidth: .infinity)
            }
            .sippedSecondaryAction()
            .disabled(!workingFilter.hasAppliedCriteria)

            Button {
                SippedHaptics.notification(.success)
                // Apply the new filter set with the same spring the collection grid uses so the
                // cards animate as one rearranging surface instead of snapping to a new state.
                withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                    filter = workingFilter
                }
                dismiss()
            } label: {
                Label("Apply", systemImage: hasWorkingChanges ? "checkmark.circle.fill" : "checkmark")
                    .frame(maxWidth: .infinity)
            }
            .sippedPrimaryAction()
            .disabled(hasInvalidDateRange)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background(.regularMaterial)
        .overlay(Rectangle().fill(SippedThemeColor.surfaceStroke).frame(height: 1), alignment: .top)
    }

    private var activeSummaryItems: [String] {
        var items: [String] = []
        items.append(contentsOf: workingFilter.statuses.map(\.rawValue).sorted())
        if let buyAgain = workingFilter.buyAgain {
            items.append("Buy again: \(buyAgain.shortLabel)")
        }
        if workingFilter.minimumRating > 0 {
            items.append(String(format: "%.1f★ and up", workingFilter.minimumRating))
        }
        if workingFilter.favouritesOnly {
            items.append("Favourites")
        }
        if let date = workingFilter.dateDrankAfter {
            items.append("After \(date.formatted(date: .abbreviated, time: .omitted))")
        }
        if let date = workingFilter.dateDrankBefore {
            items.append("Before \(date.formatted(date: .abbreviated, time: .omitted))")
        }
        items.append(contentsOf: selectedTagNames(in: workingFilter.editionTagIDs, from: editionTags))
        items.append(contentsOf: selectedTagNames(in: workingFilter.specialTagIDs, from: specialTags))
        items.append(contentsOf: selectedTagNames(in: workingFilter.flavourTagIDs, from: flavourTags))
        return items
    }

    private func selectedTagNames(in ids: Set<PersistentIdentifier>, from tags: [Tag]) -> [String] {
        // Summary pills resolve stored SwiftData IDs back to names without changing the filter model.
        tags.filter { ids.contains($0.persistentModelID) }.map(\.name).sorted()
    }

    // MARK: - Match Mode

    private var matchModeCard: some View {
        filterCard(title: "Tag Match Mode", systemImage: "slider.horizontal.3") {
            Picker("Match Mode", selection: $workingFilter.tagMatchAll) {
                Text("Any tag (OR)").tag(false)
                Text("All tags (AND)").tag(true)
            }
            .pickerStyle(.segmented)
        }
    }

    // MARK: - Sort

    private var sortCard: some View {
        filterCard(title: "Sort", systemImage: "arrow.up.arrow.down") {
            HStack(spacing: 10) {
                Picker("Sort by", selection: $workingFilter.sortField) {
                    ForEach(CollectionSortField.allCases) { field in
                        Text(field.displayName).tag(field)
                    }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    SippedHaptics.selection()
                    withAnimation(.snappy(duration: 0.2)) {
                        workingFilter.sortDirection.toggle()
                    }
                } label: {
                    // Names use an alphabetic direction mark; numeric and date fields use
                    // the more familiar ascending/descending arrow requested for the filter.
                    Group {
                        if workingFilter.sortField == .name {
                            Text(workingFilter.sortDirection == .ascending ? "A–Z" : "Z–A")
                                .font(.caption.weight(.bold))
                                .monospaced()
                        } else {
                            Image(systemName: workingFilter.sortDirection == .ascending ? "arrow.up" : "arrow.down")
                                .font(.body.weight(.bold))
                        }
                    }
                    .frame(width: 44, height: 34)
                    .background(SippedThemeColor.elevatedCard.opacity(0.9), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(SippedThemeColor.strongSurfaceStroke, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Sort direction")
                .accessibilityValue(workingFilter.sortDescription)
            }
        }
    }

    // MARK: - Can Details

    private var detailsCard: some View {
        filterCard(title: "Can Details", systemImage: "info.circle") {
            VStack(alignment: .leading, spacing: 10) {
                filterSection(label: "Status") {
                    FlowLayout(spacing: 6, lineSpacing: 6) {
                        OptionChip(label: "Any", systemImage: "square.grid.2x2.fill", isSelected: workingFilter.statuses.isEmpty) {
                            withAnimation(.snappy(duration: 0.2)) {
                                SippedHaptics.selection()
                                workingFilter.statuses.removeAll()
                            }
                        }
                        ForEach(CanStatus.allCases) { status in
                            OptionChip(
                                label: status.rawValue,
                                systemImage: status.systemImage,
                                isSelected: workingFilter.statuses.contains(status),
                                semanticAccent: status.tint
                            ) {
                                withAnimation(.snappy(duration: 0.2)) {
                                    SippedHaptics.selection()
                                    if workingFilter.statuses.contains(status) {
                                        workingFilter.statuses.remove(status)
                                    } else {
                                        workingFilter.statuses.insert(status)
                                    }
                                }
                            }
                        }
                    }
                }

                Divider().opacity(0.4)

                filterSection(label: "Favourites") {
                    FlowLayout(spacing: 6, lineSpacing: 6) {
                        OptionChip(label: "Any", systemImage: "square.grid.2x2.fill", isSelected: !workingFilter.favouritesOnly) {
                            withAnimation(.snappy(duration: 0.2)) {
                                SippedHaptics.selection()
                                workingFilter.favouritesOnly = false
                            }
                        }
                        OptionChip(
                            label: "Favourites",
                            systemImage: "heart.fill",
                            isSelected: workingFilter.favouritesOnly,
                            semanticAccent: .favourite,
                            semanticSelectedForeground: .onFavourite,
                            semanticSelectedStroke: .favourite.opacity(0.46)
                        ) {
                            withAnimation(.snappy(duration: 0.2)) {
                                SippedHaptics.selection()
                                workingFilter.favouritesOnly.toggle()
                            }
                        }
                    }
                }

                Divider().opacity(0.4)

                filterSection(label: "Min Rating") {
                    VStack(alignment: .leading, spacing: 8) {
                        // Reuse the app's half-star clicker so the threshold is faster and more
                        // direct to set than the previous plus/minus stepper.
                        StarRatingView(rating: $workingFilter.minimumRating, size: 24, spacing: 7)

                        Text(workingFilter.minimumRating == 0
                            ? "Any rating"
                            : String(format: "%.1f stars & above", workingFilter.minimumRating))
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(SippedThemeColor.secondaryText)
                            .contentTransition(.numericText())
                            .accessibilityLabel("Minimum rating")
                            .accessibilityValue(workingFilter.minimumRating == 0
                                ? "Any rating"
                                : String(format: "%.1f stars and above", workingFilter.minimumRating))
                    }
                }

                Divider().opacity(0.4)

                filterSection(label: "Buy Again") {
                    FlowLayout(spacing: 6, lineSpacing: 6) {
                        OptionChip(label: "Any", systemImage: "square.grid.2x2.fill", isSelected: workingFilter.buyAgain == nil) {
                            withAnimation(.snappy(duration: 0.2)) {
                                SippedHaptics.selection()
                                workingFilter.buyAgain = nil
                            }
                        }
                        ForEach(BuyAgain.allCases) { option in
                            OptionChip(
                                label: option.shortLabel,
                                systemImage: option.systemImage,
                                isSelected: workingFilter.buyAgain == option,
                                semanticAccent: option.tint
                            ) {
                                withAnimation(.snappy(duration: 0.2)) {
                                    SippedHaptics.selection()
                                    workingFilter.buyAgain = workingFilter.buyAgain == option ? nil : option
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Tags

    private var tagsCard: some View {
        filterCard(title: "Tags", systemImage: "tag") {
            VStack(alignment: .leading, spacing: 8) {
                if !editionTags.isEmpty {
                    tagDisclosure(
                        title: "Edition",
                        systemImage: "sparkles",
                        tags: editionTags,
                        selectedIDs: $workingFilter.editionTagIDs,
                        isExpanded: $editionExpanded
                    )
                }
                if !specialTags.isEmpty && !editionTags.isEmpty {
                    Divider().opacity(0.4)
                }
                if !specialTags.isEmpty {
                    tagDisclosure(
                        title: "Special",
                        systemImage: "seal.fill",
                        tags: specialTags,
                        selectedIDs: $workingFilter.specialTagIDs,
                        isExpanded: $specialExpanded
                    )
                }
                if !flavourTags.isEmpty && (!editionTags.isEmpty || !specialTags.isEmpty) {
                    Divider().opacity(0.4)
                }
                if !flavourTags.isEmpty {
                    tagDisclosure(
                        title: "Flavour",
                        systemImage: "tag",
                        tags: flavourTags,
                        selectedIDs: $workingFilter.flavourTagIDs,
                        isExpanded: $flavourExpanded
                    )
                }

            }
        }
    }

    private func tagDisclosure(
        title: String,
        systemImage: String,
        tags: [Tag],
        selectedIDs: Binding<Set<PersistentIdentifier>>,
        isExpanded: Binding<Bool>
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                    isExpanded.wrappedValue.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: systemImage)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.primaryText)
                    if !selectedIDs.wrappedValue.isEmpty {
                        Text("\(selectedIDs.wrappedValue.count)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(SippedThemeColor.onAccent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(SippedThemeColor.accent, in: Capsule())
                    }
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .rotationEffect(.degrees(isExpanded.wrappedValue ? 0 : -90))
                        .animation(.spring(response: 0.28, dampingFraction: 0.8), value: isExpanded.wrappedValue)
                }
            }
            .buttonStyle(.plain)

            if isExpanded.wrappedValue {
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(tags) { tag in
                        let isOn = selectedIDs.wrappedValue.contains(tag.persistentModelID)
                        OptionChip(
                            label: tag.name,
                            systemImage: tag.kind == .edition ? "sparkles" : "tag",
                            isSelected: isOn,
                            semanticAccent: semanticTagAccent(for: tag.kind)
                        ) {
                            withAnimation(.snappy(duration: 0.2)) {
                                SippedHaptics.selection()
                                if isOn {
                                    selectedIDs.wrappedValue.remove(tag.persistentModelID)
                                } else {
                                    selectedIDs.wrappedValue.insert(tag.persistentModelID)
                                }
                            }
                        }
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    // MARK: - Dates

    private var datesCard: some View {
        filterCard(title: "Dates", systemImage: "calendar") {
            VStack(alignment: .leading, spacing: 10) {
                dateFilterRow(
                    title: "Drank after",
                    date: Binding(
                        get: { workingFilter.dateDrankAfter ?? .now },
                        set: { newValue in
                            workingFilter.dateDrankAfter = newValue
                            if let before = workingFilter.dateDrankBefore, newValue > before {
                                workingFilter.dateDrankBefore = newValue
                            }
                        }
                    ),
                    isEnabled: Binding(
                        get: { workingFilter.dateDrankAfter != nil },
                        set: { workingFilter.dateDrankAfter = $0 ? .now : nil }
                    )
                )

                Divider().opacity(0.4)

                dateFilterRow(
                    title: "Drank before",
                    date: Binding(
                        get: { workingFilter.dateDrankBefore ?? .now },
                        set: { newValue in
                            workingFilter.dateDrankBefore = newValue
                            if let after = workingFilter.dateDrankAfter, newValue < after {
                                workingFilter.dateDrankAfter = newValue
                            }
                        }
                    ),
                    isEnabled: Binding(
                        get: { workingFilter.dateDrankBefore != nil },
                        set: { workingFilter.dateDrankBefore = $0 ? .now : nil }
                    )
                )
            }
        }
    }

    private func dateFilterRow(title: String, date: Binding<Date>, isEnabled: Binding<Bool>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: isEnabled) {
                Text(title)
                    .font(.subheadline.weight(.medium))
            }
            .sippedThemeTint()
            if isEnabled.wrappedValue {
                DatePicker(title, selection: date, displayedComponents: .date)
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - Helpers

    private func filterCard<Content: View>(
        title: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .foregroundStyle(SippedThemeColor.accent)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(SippedThemeColor.primaryText.opacity(0.08), lineWidth: 1)
        )
    }

    private func filterSection<Content: View>(
        label: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(SippedThemeColor.secondaryText)
                .textCase(.uppercase)
                .tracking(0.4)
            content()
        }
    }

    private func semanticTagAccent(for kind: TagKind) -> SippedThemeColor {
        // Tag identity is persisted data, but its visible colour is a theme role so brand and
        // high-contrast palettes can change without rewriting the stored tag.
        switch kind {
        case .flavour: .flavourTag
        case .edition: .editionTag
        case .special: .warning
        }
    }
}

// MARK: - OptionChip

private struct OptionChip: View {
    let label: String
    var systemImage: String? = nil
    let isSelected: Bool
    var accentColor: Color? = nil
    var semanticAccent: SippedThemeColor = .accent
    var selectedForegroundColor: Color? = nil
    var semanticSelectedForeground: SippedThemeColor = .onAccent
    var selectedStrokeColor: Color? = nil
    var semanticSelectedStroke: SippedThemeColor? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption.weight(.bold))
                }
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.caption.weight(.bold))
                }
                Text(label)
                    .lineLimit(1)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 38)
            .background(
                isSelected
                    ? selectedBackgroundStyle
                    : AnyShapeStyle(SippedThemeColor.elevatedCard.opacity(0.9)),
                in: Capsule()
            )
            .foregroundStyle(
                isSelected
                    ? selectedForegroundStyle
                    : AnyShapeStyle(SippedThemeColor.primaryText)
            )
            .overlay(
                Capsule()
                    .stroke(
                        isSelected
                            ? selectedOutlineStyle
                            : AnyShapeStyle(SippedThemeColor.strongSurfaceStroke),
                        lineWidth: isSelected ? 1.5 : 1
                    )
                )
            // Keep explicit status-series shadows and semantic theme shadows separate so neither
            // needs to be flattened into the process-global legacy palette.
            .shadow(color: accentColor?.opacity(isSelected ? 0.16 : 0) ?? .clear, radius: 6, y: 2)
            .shadow(
                color: semanticAccent.opacity(accentColor == nil && isSelected ? 0.16 : 0),
                radius: 6,
                y: 2
            )
        }
        .buttonStyle(.plain)
    }

    private var selectedBackgroundStyle: AnyShapeStyle {
        accentColor.map(AnyShapeStyle.init) ?? AnyShapeStyle(semanticAccent)
    }

    private var selectedForegroundStyle: AnyShapeStyle {
        selectedForegroundColor.map(AnyShapeStyle.init) ?? AnyShapeStyle(semanticSelectedForeground)
    }

    private var selectedOutlineStyle: AnyShapeStyle {
        if let selectedStrokeColor { return AnyShapeStyle(selectedStrokeColor) }
        if let semanticSelectedStroke { return AnyShapeStyle(semanticSelectedStroke) }
        if let selectedForegroundColor { return AnyShapeStyle(selectedForegroundColor.opacity(0.4)) }
        return AnyShapeStyle(semanticSelectedForeground.opacity(0.4))
    }
}

private struct FilterSummaryPill: View {
    let title: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "checkmark.circle.fill")
                .font(.caption2.weight(.bold))
            Text(title)
                .lineLimit(1)
        }
        .font(.caption.weight(.bold))
        .foregroundStyle(SippedThemeColor.accent)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(SippedThemeColor.accent.opacity(0.14), in: Capsule())
        .overlay(Capsule().stroke(SippedThemeColor.accent.opacity(0.42), lineWidth: 1))
    }
}
