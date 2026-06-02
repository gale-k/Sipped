import SwiftUI
import SwiftData

struct CollectionView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var cans: [Can]

    @State private var searchText: String = ""
    @State private var filter: CollectionFilter = CollectionFilter()
    @State private var showingAdd: Bool = false
    @State private var showingFilters: Bool = false
    @Binding var navigationPath: [Can]
    @State private var isSelecting: Bool = false
    @State private var selectedCanIDs: Set<PersistentIdentifier> = []
    @State private var showingMassEdit: Bool = false

    private let columns: [GridItem] = [
        GridItem(.adaptive(minimum: 150), spacing: 14)
    ]

    private var filteredCans: [Can] {
        var result = cans
        if !searchText.isEmpty {
            result = result.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
        }
        return filter.apply(to: result)
    }

    private var selectedCount: Int {
        selectedCanIDs.count
    }

    var body: some View {
        let visibleCans = filteredCans

        NavigationStack(path: $navigationPath) {
            VStack(spacing: 0) {
                statusQuickBar

                if isSelecting {
                    selectionBanner
                }

                if filter.isActive {
                    activeFilterBanner
                }

                if visibleCans.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(visibleCans) { can in
                                canGridButton(for: can)
                            }
                        }
                        .padding(.horizontal)
                        .padding(.top, 8)
                        .padding(.bottom, 24)
                    }
                    .background(Color.monsterBackground)
                }
            }
            // Paint the full collection surface so themed backgrounds show behind bars, grids, and empty states.
            .background(Color.monsterBackground.ignoresSafeArea())
            .navigationTitle("Sipped")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: sippedCollectionLeadingToolbarPlacement) {
                    collectionLeadingToolbarAction
                }

                ToolbarItem(placement: .principal) {
                    SippedNavigationTitle(title: "Sipped")
                }

                ToolbarItemGroup(placement: sippedCollectionTrailingToolbarPlacement) {
                    collectionTrailingToolbarActions(visibleCans: visibleCans)
                }
            }
            .searchable(text: $searchText, prompt: "Search by name")
            .navigationDestination(for: Can.self) { can in
                CanDetailView(
                    can: can,
                    cans: visibleCans,
                    navigationPath: $navigationPath
                )
            }
            .sheet(isPresented: $showingAdd) {
                CanFormView()
            }
            .sheet(isPresented: $showingFilters) {
                FilterSortSheet(filter: $filter)
            }
            .sheet(isPresented: $showingMassEdit) {
                let selected = cans.filter { selectedCanIDs.contains($0.persistentModelID) }
                MassEditSheet(selectedCans: selected) {
                    endSelection()
                }
            }
            .sippedNavBarStyle()
            .task {
                normalizeDateBoughtDefaults()
            }
        }
        .tint(.monsterGreen)
    }

    @ViewBuilder
    private var collectionLeadingToolbarAction: some View {
        if !isSelecting {
            Button {
                showingAdd = true
            } label: {
                Label("Add Can", systemImage: "plus.circle.fill")
                    .labelStyle(.iconOnly)
            }
            .accessibilityLabel("Add Can")
        }
    }

    @ViewBuilder
    private func collectionTrailingToolbarActions(visibleCans: [Can]) -> some View {
        if isSelecting {
            // Group selection actions on the trailing side so the centered title keeps its own stable space.
            Menu {
                Button {
                    showingMassEdit = true
                } label: {
                    Label("Mass Edit…", systemImage: "slider.horizontal.3")
                }
                .disabled(selectedCanIDs.isEmpty)

                Divider()

                ForEach(CanStatus.allCases) { status in
                    Button {
                        bulkChangeStatus(to: status)
                    } label: {
                        Label("Set \(status.rawValue)", systemImage: status.systemImage)
                    }
                }
            } label: {
                Label("Actions", systemImage: "ellipsis.circle")
            }
            .disabled(selectedCanIDs.isEmpty)

            Button("Done", action: endSelection)
        } else {
            Button {
                showingFilters = true
            } label: {
                Label("Filter & Sort", systemImage: filter.isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    .labelStyle(.iconOnly)
            }
            .accessibilityLabel("Filter and Sort")

            if !visibleCans.isEmpty {
                Button(action: beginSelection) {
                    Label("Select", systemImage: "checkmark.circle")
                        .labelStyle(.iconOnly)
                }
                .accessibilityLabel("Select Cans")
            }
        }
    }

    private func canGridButton(for can: Can) -> some View {
        Button {
            if isSelecting {
                toggleSelection(for: can)
            } else {
                navigationPath.append(can)
            }
        } label: {
            CanGridItem(can: can)
                .overlay(alignment: .topLeading) {
                    if isSelecting {
                        selectionIndicator(isSelected: selectedCanIDs.contains(can.persistentModelID))
                            .padding(8)
                    }
                }
                .overlay {
                    if isSelecting && selectedCanIDs.contains(can.persistentModelID) {
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(Color.monsterGreen, lineWidth: 3)
                    }
                }
        }
        .buttonStyle(.plain)
    }

    private func selectionIndicator(isSelected: Bool) -> some View {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .font(.title3.weight(.bold))
            .foregroundStyle(isSelected ? Color.monsterGreen : Color.white.opacity(0.85))
            .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
    }

    private var selectionBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.monsterGreen)
            Text("\(selectedCount) selected")
                .font(.footnote.weight(.medium))
            Spacer()
            Button("Clear") {
                selectedCanIDs.removeAll()
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.monsterGreen)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color.monsterCard)
    }

    private func beginSelection() {
        isSelecting = true
    }

    private func endSelection() {
        isSelecting = false
        selectedCanIDs.removeAll()
    }

    private func toggleSelection(for can: Can) {
        if selectedCanIDs.contains(can.persistentModelID) {
            selectedCanIDs.remove(can.persistentModelID)
        } else {
            selectedCanIDs.insert(can.persistentModelID)
        }
    }

    private func normalizeDateBoughtDefaults() {
        var didChange = false
        for can in cans {
            let previousDateBought = can.dateBought
            can.normalizeDateBought()
            if can.dateBought != previousDateBought {
                didChange = true
            }
        }
        if didChange {
            try? modelContext.save()
        }
    }

    private func bulkChangeStatus(to status: CanStatus) {
        let selectedCans = cans.filter { selectedCanIDs.contains($0.persistentModelID) }
        for can in selectedCans {
            can.status = status
            switch status {
            case .drank:
                if can.dateBought == nil {
                    can.dateBought = can.dateAdded
                }
                if can.dateDrank == nil {
                    can.dateDrank = .now
                }
                if can.buyAgain == nil {
                    can.buyAgain = .unsure
                }
            case .bought:
                can.clearRatings()
                can.buyAgain = nil
                can.dateDrank = nil
                if can.dateBought == nil {
                    can.dateBought = can.dateAdded
                }
            case .wishlist:
                can.clearRatings()
                can.buyAgain = nil
                can.dateBought = nil
                can.dateDrank = nil
            }
        }
        endSelection()
    }

    private var statusQuickBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(title: "All", systemImage: "square.grid.2x2.fill", count: cans.count, isSelected: filter.statuses.isEmpty) {
                    filter.statuses.removeAll()
                }
                ForEach(CanStatus.allCases) { status in
                    FilterChip(
                        title: status.rawValue,
                        systemImage: status.systemImage,
                        count: cans.filter { $0.status == status }.count,
                        isSelected: filter.statuses.contains(status),
                        accent: status.tint
                    ) {
                        if filter.statuses.contains(status) {
                            filter.statuses.removeAll()
                        } else {
                            filter.statuses = [status]
                        }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
        }
    }

    private var activeFilterBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal.decrease.circle.fill")
                .foregroundStyle(Color.monsterGreen)
            Text("\(filter.activeFilterCount) filter\(filter.activeFilterCount == 1 ? "" : "s") active")
                .font(.footnote.weight(.medium))
            Spacer()
            Button("Clear") {
                filter = CollectionFilter()
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.monsterGreen)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color.monsterCard)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: filter.isActive ? "magnifyingglass" : "bolt.circle.fill")
                .font(.system(size: 72))
                .foregroundStyle(Color.monsterGreen)
            Text(filter.isActive || !searchText.isEmpty ? "No matches" : "No cans yet")
                .font(.title2.weight(.bold))
            Text(filter.isActive || !searchText.isEmpty ? "Try adjusting your filters." : "Tap + to add your first Monster")
                .font(.subheadline)
                .foregroundStyle(Color.monsterSecondaryText)
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

struct FilterChip: View {
    let title: String
    let systemImage: String
    let count: Int
    let isSelected: Bool
    var accent: Color = .monsterGreen
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.caption.weight(.bold))
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("\(count)")
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(minWidth: 18)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule().fill(isSelected ? Color.black.opacity(0.2) : Color.primary.opacity(0.1))
                    )
            }
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(isSelected ? Color.black : Color.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                Capsule().fill(isSelected ? accent : Color.monsterCard)
            )
            .overlay(
                Capsule().stroke(isSelected ? Color.clear : Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
    }
}

private var sippedCollectionLeadingToolbarPlacement: ToolbarItemPlacement {
    #if os(iOS)
    .topBarLeading
    #else
    .navigation
    #endif
}

private var sippedCollectionTrailingToolbarPlacement: ToolbarItemPlacement {
    #if os(iOS)
    .topBarTrailing
    #else
    .primaryAction
    #endif
}

#Preview {
    @Previewable @State var path: [Can] = []
    CollectionView(navigationPath: $path)
        .modelContainer(for: [Can.self, Tag.self], inMemory: true)
}
