import SwiftUI
import SwiftData

struct FilterSortSheet: View {
    @Binding var filter: CollectionFilter

    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Tag.name) private var allTags: [Tag]
    @Query private var allCans: [Can]

    @State private var workingFilter: CollectionFilter

    init(filter: Binding<CollectionFilter>) {
        self._filter = filter
        self._workingFilter = State(initialValue: filter.wrappedValue)
    }

    private var flavourTags: [Tag] { allTags.filter { $0.kind == .flavour } }
    private var editionTags: [Tag] { allTags.filter { $0.kind == .edition } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Order", selection: $workingFilter.sortOrder) {
                        ForEach(CollectionSortOrder.allCases) { order in
                            Text(order.displayName).tag(order)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Sort").foregroundStyle(Color.monsterGreen)
                }

                Section {
                    Picker("Status", selection: $workingFilter.status) {
                        Text("Any").tag(CanStatus?.none)
                        ForEach(CanStatus.allCases) { status in
                            Text(status.rawValue).tag(CanStatus?.some(status))
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Status").foregroundStyle(Color.monsterGreen)
                }

                Section {
                    Stepper(value: $workingFilter.minimumRating, in: 0...5, step: 0.5) {
                        // ZStack with a hidden max-size ghost prevents any height shift when label content changes
                        ZStack(alignment: .leading) {
                            HStack(spacing: 6) {
                                StarRatingDisplay(rating: 5, size: 13)
                                Text("& above")
                            }
                            .hidden()

                            if workingFilter.minimumRating == 0 {
                                Text("Any rating")
                            } else {
                                HStack(spacing: 6) {
                                    StarRatingDisplay(rating: workingFilter.minimumRating, size: 13)
                                    Text("& above")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Rating").foregroundStyle(Color.monsterGreen)
                }

                Section {
                    dateFilterRow(
                        title: "Bought after",
                        date: Binding(
                            get: { workingFilter.dateBoughtAfter ?? .now },
                            set: { workingFilter.dateBoughtAfter = $0 }
                        ),
                        isEnabled: Binding(
                            get: { workingFilter.dateBoughtAfter != nil },
                            set: { workingFilter.dateBoughtAfter = $0 ? .now : nil }
                        )
                    )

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
                } header: {
                    Text("Dates").foregroundStyle(Color.monsterGreen)
                }

                if !flavourTags.isEmpty {
                    Section {
                        ForEach(flavourTags) { tag in
                            toggleRow(
                                title: tag.name,
                                isOn: workingFilter.flavourTagIDs.contains(tag.persistentModelID),
                                toggle: {
                                    if workingFilter.flavourTagIDs.contains(tag.persistentModelID) {
                                        workingFilter.flavourTagIDs.remove(tag.persistentModelID)
                                    } else {
                                        workingFilter.flavourTagIDs.insert(tag.persistentModelID)
                                    }
                                }
                            )
                        }
                    } header: {
                        Text("Flavour").foregroundStyle(Color.monsterGreen)
                    }
                }

                if !editionTags.isEmpty {
                    Section {
                        ForEach(editionTags) { tag in
                            toggleRow(
                                title: tag.name,
                                isOn: workingFilter.editionTagIDs.contains(tag.persistentModelID),
                                toggle: {
                                    if workingFilter.editionTagIDs.contains(tag.persistentModelID) {
                                        workingFilter.editionTagIDs.remove(tag.persistentModelID)
                                    } else {
                                        workingFilter.editionTagIDs.insert(tag.persistentModelID)
                                    }
                                }
                            )
                        }
                    } header: {
                        Text("Edition").foregroundStyle(Color.monsterGreen)
                    }
                }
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

    private func toggleRow(title: String, isOn: Bool, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            HStack {
                Text(title)
                    .foregroundStyle(.primary)
                Spacer()
                if isOn {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.monsterGreen)
                        .fontWeight(.semibold)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func dateFilterRow(title: String, date: Binding<Date>, isEnabled: Binding<Bool>) -> some View {
        VStack(spacing: 8) {
            Toggle(title, isOn: isEnabled)
            if isEnabled.wrappedValue {
                DatePicker(title, selection: date, displayedComponents: .date)
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.vertical, 4)
    }
}
