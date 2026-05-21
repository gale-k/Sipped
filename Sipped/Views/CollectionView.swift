import SwiftUI
import SwiftData

struct CollectionView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var cans: [Can]

    @State private var searchText: String = ""
    @State private var filter: CollectionFilter = CollectionFilter()
    @State private var showingAdd: Bool = false
    @State private var showingFilters: Bool = false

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

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                statusQuickBar

                if filter.isActive {
                    activeFilterBanner
                }

                if filteredCans.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(filteredCans) { can in
                                NavigationLink(value: can) {
                                    CanGridItem(can: can)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal)
                        .padding(.top, 8)
                        .padding(.bottom, 24)
                    }
                }
            }
            .navigationTitle("Sipped")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingAdd = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                            .foregroundStyle(Color.monsterGreen)
                    }
                }
                ToolbarItem(placement: .secondaryAction) {
                    Button {
                        showingFilters = true
                    } label: {
                        Label("Filter & Sort", systemImage: filter.isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search by name")
            .navigationDestination(for: Can.self) { can in
                CanDetailView(can: can)
            }
            .sheet(isPresented: $showingAdd) {
                CanFormView()
            }
            .sheet(isPresented: $showingFilters) {
                FilterSortSheet(filter: $filter)
            }
            .sippedNavBarStyle()
        }
        .tint(.monsterGreen)
    }

    private var statusQuickBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(title: "All", count: cans.count, isSelected: filter.status == nil) {
                    filter.status = nil
                }
                ForEach(CanStatus.allCases) { status in
                    FilterChip(
                        title: status.rawValue,
                        count: cans.filter { $0.status == status }.count,
                        isSelected: filter.status == status,
                        accent: status.tint
                    ) {
                        filter.status = (filter.status == status) ? nil : status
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
    let count: Int
    let isSelected: Bool
    var accent: Color = .monsterGreen
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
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

#Preview {
    CollectionView()
        .modelContainer(for: [Can.self, Tag.self], inMemory: true)
}
