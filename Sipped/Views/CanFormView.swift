import SwiftUI
import SwiftData
import PhotosUI

struct CanFormView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    var can: Can?
    var onDelete: (() -> Void)?

    @State private var name: String = ""
    @State private var status: CanStatus = .drank
    @State private var notes: String = ""
    @State private var rating: Double = 0
    @State private var photoData: Data? = nil
    @State private var selectedItem: PhotosPickerItem? = nil
    @State private var flavourTags: [Tag] = []
    @State private var editionTags: [Tag] = []
    @State private var hasDateBought: Bool = false
    @State private var dateBought: Date = .now
    @State private var hasDateDrank: Bool = false
    @State private var dateDrank: Date = .now
    @State private var hasLoadedFromCan: Bool = false

    private var isEditing: Bool { can != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    formCard(title: "Photo", systemImage: "photo.on.rectangle.angled") {
                        photoSection
                    }

                    formCard(title: "Details", systemImage: "text.cursor") {
                        VStack(spacing: 14) {
                            labeledField("Name") {
                                TextField("Can name", text: $name)
                                    .textFieldStyle(.roundedBorder)
                            }

                            VStack(alignment: .leading, spacing: 8) {
                                Text("Status")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Picker("Status", selection: $status) {
                                    ForEach(CanStatus.allCases) { status in
                                        Text(status.rawValue).tag(status)
                                    }
                                }
                                .pickerStyle(.segmented)
                            }
                        }
                    }

                    HStack(alignment: .top, spacing: 18) {
                        formCard(title: "Flavour Tags", systemImage: "tag") {
                            TagPickerView(kind: .flavour, selectedTags: $flavourTags)
                        }

                        formCard(title: "Edition Tags", systemImage: "sparkles") {
                            TagPickerView(kind: .edition, selectedTags: $editionTags)
                        }
                    }

                    HStack(alignment: .top, spacing: 18) {
                        formCard(title: "Dates", systemImage: "calendar") {
                            VStack(spacing: 14) {
                                dateToggleRow(
                                    title: "Bought",
                                    isOn: $hasDateBought,
                                    date: $dateBought
                                )

                                Divider()

                                dateToggleRow(
                                    title: "Drank",
                                    isOn: $hasDateDrank,
                                    date: $dateDrank
                                )
                            }
                        }

                        formCard(title: "Rating", systemImage: "star.fill") {
                            HStack(spacing: 14) {
                                StarRatingView(rating: $rating, size: 30)
                                Spacer()
                                if rating > 0 {
                                    Button("Clear") { rating = 0 }
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(Color.monsterGreen)
                                }
                            }
                            .frame(minHeight: 42)
                        }
                    }

                    formCard(title: "Notes", systemImage: "note.text") {
                        TextField("Add notes…", text: $notes, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .lineLimit(4...9)
                    }

                    if isEditing {
                        formCard(title: "Danger Zone", systemImage: "trash") {
                            Button(role: .destructive, action: deleteCan) {
                                Label("Delete Can", systemImage: "trash")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
                .padding(24)
                .frame(maxWidth: 920)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollIndicators(.visible)
            .navigationTitle(isEditing ? "Edit Can" : "New Can")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Color.monsterGreen)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .foregroundStyle(Color.monsterGreen)
                        .fontWeight(.bold)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear(perform: loadFromCanIfNeeded)
            .onChange(of: status) { _, newStatus in
                applyDateDefaults(for: newStatus)
            }
            .onChange(of: selectedItem) { _, newValue in
                Task { await loadSelectedImage(newValue) }
            }
        }
        .tint(.monsterGreen)
        .frame(minWidth: 760, idealWidth: 860, maxWidth: 980, minHeight: 700, idealHeight: 820)
    }

    private func formCard<Content: View>(
        title: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .foregroundStyle(Color.monsterGreen)

            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Color.monsterCard, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func labeledField<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 120, alignment: .leading)

            content()
        }
    }

    private func dateToggleRow(title: String, isOn: Binding<Bool>, date: Binding<Date>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(title, isOn: isOn)
                .font(.subheadline.weight(.semibold))

            if isOn.wrappedValue {
                DatePicker(title, selection: date, displayedComponents: .date)
                    .labelsHidden()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var photoSection: some View {
        if let data = photoData, let image = Image(canPhotoData: data) {
            image
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity)
                .frame(maxHeight: 220)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }

        PhotosPicker(selection: $selectedItem, matching: .images, photoLibrary: .shared()) {
            Label(photoData == nil ? "Choose Photo" : "Change Photo", systemImage: "photo.on.rectangle.angled")
                .foregroundStyle(Color.monsterGreen)
        }

        if photoData != nil {
            Button(role: .destructive) {
                photoData = nil
                selectedItem = nil
            } label: {
                Label("Remove Photo", systemImage: "trash")
            }
        }
    }

    private func loadFromCanIfNeeded() {
        guard let can, !hasLoadedFromCan else { return }
        name = can.name
        status = can.status
        notes = can.notes
        rating = can.rating
        photoData = can.photoData
        flavourTags = can.flavourTags
        editionTags = can.editionTags
        if let existingDateBought = can.dateBought {
            hasDateBought = true
            dateBought = existingDateBought
        }
        if let existingDateDrank = can.dateDrank {
            hasDateDrank = true
            dateDrank = existingDateDrank
        }
        hasLoadedFromCan = true
    }

    private func applyDateDefaults(for status: CanStatus) {
        switch status {
        case .bought:
            if !hasDateBought {
                hasDateBought = true
                dateBought = .now
            }
        case .drank:
            if !hasDateDrank {
                hasDateDrank = true
                dateDrank = .now
            }
        case .wishlist:
            break
        }
    }

    private func loadSelectedImage(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        if let data = try? await item.loadTransferable(type: Data.self) {
            await MainActor.run { photoData = data }
        }
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        guard !trimmedName.isEmpty else { return }

        if let can {
            can.name = trimmedName
            can.status = status
            can.notes = notes
            can.rating = rating
            can.photoData = photoData
            can.dateBought = hasDateBought ? dateBought : nil
            can.dateDrank = hasDateDrank ? dateDrank : nil
            can.flavourTags = flavourTags
            can.editionTags = editionTags
        } else {
            let newCan = Can(
                name: trimmedName,
                status: status,
                notes: notes,
                rating: rating,
                photoData: photoData,
                dateAdded: .now,
                dateBought: hasDateBought ? dateBought : nil,
                dateDrank: hasDateDrank ? dateDrank : nil,
                flavourTags: flavourTags,
                editionTags: editionTags
            )
            modelContext.insert(newCan)
        }
        dismiss()
    }

    private func deleteCan() {
        if let can {
            modelContext.delete(can)
        }
        dismiss()
        DispatchQueue.main.async {
            onDelete?()
        }
    }
}
