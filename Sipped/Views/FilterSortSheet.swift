import SwiftUI
import SwiftData

struct FilterSortSheet: View {
    @Binding var filter: CollectionFilter
    let showsSort: Bool

    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Tag.name) private var allTags: [Tag]
    @Query private var cans: [Can]

    @State private var workingFilter: CollectionFilter
    @State private var flavourExpanded: Bool
    @State private var editionExpanded: Bool

    init(filter: Binding<CollectionFilter>, showsSort: Bool = true) {
        self._filter = filter
        self._workingFilter = State(initialValue: filter.wrappedValue)
        self._flavourExpanded = State(initialValue: !filter.wrappedValue.flavourTagIDs.isEmpty)
        self._editionExpanded = State(initialValue: !filter.wrappedValue.editionTagIDs.isEmpty)
        self.showsSort = showsSort
    }

    private var flavourTags: [Tag] { allTags.filter { $0.kind == .flavour } }
    private var editionTags: [Tag] { allTags.filter { $0.kind == .edition } }
    private var shelfNames: [String] {
        Array(Set(cans.flatMap(\.displayShelfNames)))
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
    private var hasTags: Bool { !flavourTags.isEmpty || !editionTags.isEmpty }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    if hasTags { matchModeCard }
                    if showsSort { sortCard }
                    detailsCard
                    if !shelfNames.isEmpty { shelvesCard }
                    if hasTags { tagsCard }
                    datesCard
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Filter & Sort")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset") {
                        workingFilter = CollectionFilter()
                    }
                    .foregroundStyle(Color.monsterGreen)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        filter = workingFilter
                        dismiss()
                    }
                    .foregroundStyle(Color.monsterGreen)
                    .fontWeight(.bold)
                }
            }
        }
        .tint(.monsterGreen)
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
            Picker("Sort by", selection: $workingFilter.sortOrder) {
                ForEach(CollectionSortOrder.allCases) { order in
                    Text(order.displayName).tag(order)
                }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Can Details

    private var detailsCard: some View {
        filterCard(title: "Can Details", systemImage: "info.circle") {
            VStack(alignment: .leading, spacing: 10) {
                filterSection(label: "Status") {
                    FlowLayout(spacing: 6, lineSpacing: 6) {
                        OptionChip(label: "Any", systemImage: "square.grid.2x2.fill", isSelected: workingFilter.statuses.isEmpty) {
                            workingFilter.statuses.removeAll()
                        }
                        ForEach(CanStatus.allCases) { status in
                            OptionChip(
                                label: status.rawValue,
                                systemImage: status.systemImage,
                                isSelected: workingFilter.statuses.contains(status),
                                accentColor: status.tint
                            ) {
                                if workingFilter.statuses.contains(status) {
                                    workingFilter.statuses.remove(status)
                                } else {
                                    workingFilter.statuses.insert(status)
                                }
                            }
                        }
                    }
                }

                Divider().opacity(0.4)

                filterSection(label: "Min Rating") {
                    Stepper(value: $workingFilter.minimumRating, in: 0...5, step: 0.5) {
                        ZStack(alignment: .leading) {
                            HStack(spacing: 6) {
                                StarRatingDisplay(rating: 5, size: 13)
                                Text("& above")
                            }
                            .hidden()

                            if workingFilter.minimumRating == 0 {
                                Text("Any rating")
                                    .foregroundStyle(.secondary)
                            } else {
                                HStack(spacing: 6) {
                                    StarRatingDisplay(rating: workingFilter.minimumRating, size: 13)
                                    Text("& above")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                Divider().opacity(0.4)

                filterSection(label: "Buy Again") {
                    FlowLayout(spacing: 6, lineSpacing: 6) {
                        OptionChip(label: "Any", systemImage: "square.grid.2x2.fill", isSelected: workingFilter.buyAgain == nil) {
                            workingFilter.buyAgain = nil
                        }
                        ForEach(BuyAgain.allCases) { option in
                            OptionChip(
                                label: option.shortLabel,
                                systemImage: option.systemImage,
                                isSelected: workingFilter.buyAgain == option,
                                accentColor: option.tint
                            ) {
                                workingFilter.buyAgain = workingFilter.buyAgain == option ? nil : option
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Tags

    private var shelvesCard: some View {
        filterCard(title: "Shelves", systemImage: "books.vertical") {
            FlowLayout(spacing: 6, lineSpacing: 6) {
                OptionChip(label: "Any", systemImage: "square.grid.2x2.fill", isSelected: workingFilter.shelfName == nil) {
                    workingFilter.shelfName = nil
                }
                ForEach(shelfNames, id: \.self) { shelfName in
                    OptionChip(label: shelfName, systemImage: "books.vertical", isSelected: workingFilter.shelfName == shelfName) {
                        workingFilter.shelfName = workingFilter.shelfName == shelfName ? nil : shelfName
                    }
                }
            }
        }
    }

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
                if !flavourTags.isEmpty && !editionTags.isEmpty {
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
                        .foregroundStyle(.secondary)
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    if !selectedIDs.wrappedValue.isEmpty {
                        Text("\(selectedIDs.wrappedValue.count)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.monsterGreen, in: Capsule())
                    }
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded.wrappedValue ? 0 : -90))
                        .animation(.spring(response: 0.28, dampingFraction: 0.8), value: isExpanded.wrappedValue)
                }
            }
            .buttonStyle(.plain)

            if isExpanded.wrappedValue {
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(tags) { tag in
                        let isOn = selectedIDs.wrappedValue.contains(tag.persistentModelID)
                        OptionChip(label: tag.name, systemImage: tag.kind == .edition ? "sparkles" : "tag", isSelected: isOn, accentColor: tag.kind.tint) {
                            if isOn {
                                selectedIDs.wrappedValue.remove(tag.persistentModelID)
                            } else {
                                selectedIDs.wrappedValue.insert(tag.persistentModelID)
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
                        set: { workingFilter.dateDrankAfter = $0 }
                    ),
                    isEnabled: Binding(
                        get: { workingFilter.dateDrankAfter != nil },
                        set: { workingFilter.dateDrankAfter = $0 ? .now : nil }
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
            .tint(.monsterGreen)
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
                .foregroundStyle(Color.monsterGreen)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.monsterCard, in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func filterSection<Content: View>(
        label: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .tracking(0.4)
            content()
        }
    }
}

// MARK: - OptionChip

private struct OptionChip: View {
    let label: String
    var systemImage: String? = nil
    let isSelected: Bool
    var accentColor: Color = .monsterGreen
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.caption.weight(.bold))
                }
                Text(label)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(
                isSelected
                    ? accentColor.opacity(0.18)
                    : Color.monsterCardElevated,
                in: Capsule()
            )
            .foregroundStyle(isSelected ? accentColor : Color.primary)
            .overlay(
                Capsule()
                    .stroke(
                        isSelected ? accentColor.opacity(0.6) : Color.primary.opacity(0.1),
                        lineWidth: 1
                    )
                )
        }
        .buttonStyle(.plain)
    }
}
