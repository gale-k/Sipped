import SwiftUI
import SwiftData

struct RandomDrinkView: View {
    @Query private var cans: [Can]

    @State private var filter: CollectionFilter = CollectionFilter()
    @State private var showingFilters: Bool = false
    @Binding var navigationPath: [Can]

    private var matchingCans: [Can] {
        filter.apply(to: cans)
    }

    private var matchCountText: String {
        "\(matchingCans.count) match\(matchingCans.count == 1 ? "" : "es")"
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ScrollView {
                VStack(spacing: 18) {
                    randomPickerCard
                    filterSummaryCard
                    matchingPreview
                }
                .padding()
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Random")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingFilters = true
                    } label: {
                        Label("Filter", systemImage: filter.isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    }
                }
            }
            .navigationDestination(for: Can.self) { can in
                CanDetailView(
                    can: can,
                    cans: matchingCans,
                    navigationPath: $navigationPath
                )
            }
            .sheet(isPresented: $showingFilters) {
                FilterSortSheet(filter: $filter, showsSort: false)
            }
            .sippedNavBarStyle()
        }
        .tint(.monsterGreen)
    }

    private var randomPickerCard: some View {
        VStack(spacing: 16) {
            Image(systemName: "shuffle.circle.fill")
                .font(.system(size: 72, weight: .bold))
                .foregroundStyle(Color.monsterGreen)

            VStack(spacing: 6) {
                Text("Pick a drink")
                    .font(.title2.weight(.bold))
                Text(filter.isActive ? "Random will choose from your filtered matches." : "Add filters to narrow down what random can pick.")
                    .font(.subheadline)
                    .foregroundStyle(Color.monsterSecondaryText)
                    .multilineTextAlignment(.center)
            }

            Button(action: pickRandomDrink) {
                Label("Random Drink", systemImage: "shuffle")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(.monsterGreen)
            .disabled(matchingCans.isEmpty)

            if matchingCans.isEmpty {
                Text(cans.isEmpty ? "Add cans before using random." : "No drinks match these filters.")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(Color.monsterCard, in: RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private var filterSummaryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label(matchCountText, systemImage: "line.3.horizontal.decrease.circle")
                    .font(.headline)
                    .foregroundStyle(Color.monsterGreen)
                Spacer()
                if filter.isActive {
                    Button("Clear") {
                        filter = CollectionFilter()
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
                showingFilters = true
            } label: {
                Label("Choose Filters", systemImage: "slider.horizontal.3")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.monsterCard, in: RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var matchingPreview: some View {
        if !matchingCans.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Possible Picks")
                    .font(.headline)
                    .foregroundStyle(Color.monsterGreen)

                ForEach(matchingCans.prefix(6)) { can in
                    Button {
                        navigationPath.append(can)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: can.status.systemImage)
                                .foregroundStyle(can.status.tint)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(can.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(can.status.rawValue)
                                    .font(.caption)
                                    .foregroundStyle(Color.monsterSecondaryText)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)

                    if can.persistentModelID != matchingCans.prefix(6).last?.persistentModelID {
                        Divider().opacity(0.4)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color.monsterCard, in: RoundedRectangle(cornerRadius: 18))
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
    }

    private func pickRandomDrink() {
        guard let can = matchingCans.randomElement() else { return }
        navigationPath.append(can)
    }
}

#Preview {
    @Previewable @State var path: [Can] = []
    RandomDrinkView(navigationPath: $path)
        .modelContainer(for: [Can.self, Tag.self], inMemory: true)
}
