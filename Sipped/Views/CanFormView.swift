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
            Form {
                Section {
                    photoSection
                } header: {
                    Text("Photo").foregroundStyle(Color.monsterGreen)
                }

                Section {
                    LabeledContent("Name") {
                        TextField("Can name", text: $name)
                            .multilineTextAlignment(.trailing)
                    }
                    .padding(.vertical, 6)
                } header: {
                    Text("Details").foregroundStyle(Color.monsterGreen)
                }

                Section {
                    TagPickerView(kind: .flavour, selectedTags: $flavourTags)
                } header: {
                    Text("Flavour Tags").foregroundStyle(Color.monsterGreen)
                }

                Section {
                    TagPickerView(kind: .edition, selectedTags: $editionTags)
                } header: {
                    Text("Edition Tags").foregroundStyle(Color.monsterGreen)
                }

                Section {
                    Picker("Status", selection: $status) {
                        ForEach(CanStatus.allCases) { status in
                            Text(status.rawValue).tag(status)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.vertical, 6)
                } header: {
                    Text("Status").foregroundStyle(Color.monsterGreen)
                }

                Section {
                    Toggle("Bought date", isOn: $hasDateBought)
                    if hasDateBought {
                        DatePicker("Bought", selection: $dateBought, displayedComponents: .date)
                    }

                    Toggle("Drank date", isOn: $hasDateDrank)
                    if hasDateDrank {
                        DatePicker("Drank", selection: $dateDrank, displayedComponents: .date)
                    }
                } header: {
                    Text("Dates").foregroundStyle(Color.monsterGreen)
                }

                Section {
                    HStack {
                        StarRatingView(rating: $rating, size: 28)
                        Spacer()
                        if rating > 0 {
                            Button("Clear") { rating = 0 }
                                .font(.footnote)
                                .foregroundStyle(Color.monsterGreen)
                        }
                    }
                    .padding(.vertical, 8)
                } header: {
                    Text("Rating").foregroundStyle(Color.monsterGreen)
                }

                Section {
                    TextField("Add notes…", text: $notes, axis: .vertical)
                        .lineLimit(3...8)
                        .padding(.vertical, 6)
                } header: {
                    Text("Notes").foregroundStyle(Color.monsterGreen)
                }

                if isEditing {
                    Section {
                        Button(role: .destructive, action: deleteCan) {
                            HStack {
                                Spacer()
                                Label("Delete Can", systemImage: "trash")
                                Spacer()
                            }
                        }
                    }
                }

                // Bottom breathing room so the last row never sits at the very edge
                Section { Color.clear.frame(height: 1) }
                    .listRowBackground(Color.clear)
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
        .frame(minWidth: 560, idealWidth: 640, minHeight: 640, idealHeight: 760)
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
