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
    @State private var buyAgain: BuyAgain = .unsure
    @State private var notes: String = ""
    @State private var rating: Double = 0
    @State private var tasteRating: Double = 0
    @State private var canDesignRating: Double = 0
    @State private var chaosRating: Double = 0
    @State private var emotionalAttachmentRating: Double = 0
    @State private var photoData: Data? = nil
    @State private var selectedItem: PhotosPickerItem? = nil
    @State private var flavourTags: [Tag] = []
    @State private var editionTags: [Tag] = []
    @State private var shelvesText: String = ""
    @State private var contextText: String = ""
    @State private var customPriceText: String = ""
    @State private var customSugarText: String = ""
    @State private var temperature: DrinkTemperature = .cold
    @State private var size: CanSize = Can.defaultSize
    @State private var dateAdded: Date = .now
    @State private var hasDateDrank: Bool = false
    @State private var dateDrank: Date = .now
    @State private var hasLoadedFromCan: Bool = false
    @State private var showingDeleteCanConfirmation = false
    @State private var showingRemovePhotoConfirmation = false

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private var isCompact: Bool { horizontalSizeClass == .compact }

    private var isEditing: Bool { can != nil }
    private var showsConsumedFields: Bool { status == .drank }
    private var defaultSugarGramsForCurrentSelection: Int {
        Int((Double(editionTags.first?.sugarGrams ?? Tag.defaultSugarGrams) * size.caffeineMultiplier).rounded())
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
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

                            if showsConsumedFields {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Buy Again?")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    Picker("Buy Again", selection: $buyAgain) {
                                        ForEach(BuyAgain.allCases) { option in
                                            Label(option.shortLabel, systemImage: option.systemImage)
                                                .tag(option)
                                        }
                                    }
                                    .pickerStyle(.segmented)
                                }

                                HStack(spacing: 14) {
                                    labeledMenu("Size", selection: $size) {
                                        ForEach(CanSize.allCases) { size in
                                            Text(size.rawValue).tag(size)
                                        }
                                    }

                                    labeledMenu("Temp", selection: $temperature) {
                                        ForEach(DrinkTemperature.allCases) { temperature in
                                            Text(temperature.rawValue).tag(temperature)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    formCard(title: "Shelves", systemImage: "books.vertical") {
                        TextField("Gym drinks, tried at festivals…", text: $shelvesText)
                            .textFieldStyle(.roundedBorder)
                    }

                    if isCompact {
                        formCard(title: "Edition Tags", systemImage: "sparkles") {
                            TagPickerView(kind: .edition, selectedTags: $editionTags)
                        }
                        formCard(title: "Flavour Tags", systemImage: "tag") {
                            TagPickerView(kind: .flavour, selectedTags: $flavourTags)
                        }
                    } else {
                        HStack(alignment: .top, spacing: 18) {
                            formCard(title: "Edition Tags", systemImage: "sparkles") {
                                TagPickerView(kind: .edition, selectedTags: $editionTags)
                            }
                            formCard(title: "Flavour Tags", systemImage: "tag") {
                                TagPickerView(kind: .flavour, selectedTags: $flavourTags)
                            }
                        }
                    }

                    formCard(title: "Dates", systemImage: "calendar") {
                        VStack(alignment: .leading, spacing: 10) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Date Added")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                DatePicker("Date Added", selection: $dateAdded, displayedComponents: .date)
                                    .labelsHidden()
                            }

                            if showsConsumedFields {
                                Divider()
                                dateToggleRow(
                                    title: "I know when I drank it",
                                    isOn: $hasDateDrank,
                                    date: $dateDrank
                                )
                            }
                        }
                    }

                    if showsConsumedFields {
                        formCard(title: "Ratings", systemImage: "star.fill") {
                            VStack(alignment: .leading, spacing: 12) {
                                ratingRow(title: "Main Rating", systemImage: "star.fill", rating: $rating)

                                Divider()

                                Text("Optional vibe ratings")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.monsterSecondaryText)

                                ratingRow(title: "Taste", systemImage: "mouth.fill", rating: $tasteRating)
                                ratingRow(title: "Can Design", systemImage: "paintpalette.fill", rating: $canDesignRating)
                                ratingRow(title: "Chaos Level", systemImage: "sparkles", rating: $chaosRating)
                                ratingRow(title: "Emotional Attachment", systemImage: "heart.fill", rating: $emotionalAttachmentRating)
                            }
                        }
                    }

                    if showsConsumedFields {
                        formCard(title: "Context", systemImage: "figure.walk") {
                            TextField("Gaming, gym, work…", text: $contextText)
                                .textFieldStyle(.roundedBorder)
                        }
                    }

                    formCard(title: "Price", systemImage: "sterlingsign.circle") {
                        TextField("Default £\(String(format: "%.2f", Can.defaultEstimatedPrice))", text: $customPriceText)
                            .textFieldStyle(.roundedBorder)
                    }

                    formCard(title: "Sugar", systemImage: "cube.fill") {
                        TextField("Default \(defaultSugarGramsForCurrentSelection)g", text: $customSugarText)
                            .textFieldStyle(.roundedBorder)
                    }

                    formCard(title: "Notes", systemImage: "note.text") {
                        TextField("Add notes…", text: $notes, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .lineLimit(4...9)
                    }

                    if isEditing {
                        formCard(title: "Danger Zone", systemImage: "trash") {
                            Button(role: .destructive) {
                                showingDeleteCanConfirmation = true
                            } label: {
                                Label("Delete Can", systemImage: "trash")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
                .padding(18)
                .frame(maxWidth: 820)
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
            .confirmationDialog(
                "Delete this can?",
                isPresented: $showingDeleteCanConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete Can", role: .destructive) {
                    deleteCan()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently removes the can from your collection.")
            }
            .confirmationDialog(
                "Remove this photo?",
                isPresented: $showingRemovePhotoConfirmation,
                titleVisibility: .visible
            ) {
                Button("Remove Photo", role: .destructive) {
                    photoData = nil
                    selectedItem = nil
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes the photo from this can.")
            }
        }
        .tint(.monsterGreen)
        .sippedFormSheetSize()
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

    private func labeledMenu<Selection: Hashable, Content: View>(
        _ title: String,
        selection: Binding<Selection>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            Picker(title, selection: selection) {
                content()
            }
            .pickerStyle(.menu)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func dateToggleRow(title: String, isOn: Binding<Bool>, date: Binding<Date>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(title, isOn: isOn)
                .font(.subheadline.weight(.semibold))

            if isOn.wrappedValue {
                DatePicker(title, selection: date, displayedComponents: .date)
                    .labelsHidden()
            } else {
                Text("Date unknown")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func ratingRow(title: String, systemImage: String, rating: Binding<Double>) -> some View {
        HStack(spacing: 10) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: isCompact ? 140 : 160, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            StarRatingView(rating: rating, size: isCompact ? 21 : 23, spacing: isCompact ? 3 : 4)

            Spacer(minLength: 0)

            if rating.wrappedValue > 0 {
                Button("Clear") { rating.wrappedValue = 0 }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.monsterGreen)
            }
        }
        .frame(minHeight: 34)
    }

    @ViewBuilder
    private var photoSection: some View {
        if let data = photoData, let image = Image(canPhotoData: data) {
            image
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity)
                .frame(maxHeight: 150)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }

        PhotosPicker(selection: $selectedItem, matching: .images, photoLibrary: .shared()) {
            Label(photoData == nil ? "Choose Photo" : "Change Photo", systemImage: "photo.on.rectangle.angled")
                .foregroundStyle(Color.monsterGreen)
        }

        if photoData != nil {
            Button(role: .destructive) {
                showingRemovePhotoConfirmation = true
            } label: {
                Label("Remove Photo", systemImage: "trash")
            }
        }
    }

    private func loadFromCanIfNeeded() {
        guard let can, !hasLoadedFromCan else { return }
        name = can.name
        status = can.status
        buyAgain = can.buyAgain ?? .unsure
        notes = can.notes
        rating = can.rating
        tasteRating = can.tasteRating ?? 0
        canDesignRating = can.canDesignRating ?? 0
        chaosRating = can.chaosRating ?? 0
        emotionalAttachmentRating = can.emotionalAttachmentRating ?? 0
        photoData = can.photoData
        flavourTags = can.flavourTags
        editionTags = can.editionTags
        shelvesText = can.displayShelfNames.joined(separator: ", ")
        contextText = can.displayContextTags.joined(separator: ", ")
        customPriceText = can.customPrice.map { String(format: "%.2f", $0) } ?? ""
        customSugarText = can.customSugarGrams.map(String.init) ?? ""
        temperature = can.temperature ?? .cold
        size = can.displaySize
        dateAdded = can.dateAdded
        if let existingDateDrank = can.dateDrank {
            hasDateDrank = true
            dateDrank = existingDateDrank
        }
        hasLoadedFromCan = true
    }

    private func applyDateDefaults(for status: CanStatus) {
        switch status {
        case .drank:
            break // Unknown date is the default; user opts in by toggling
        case .bought, .wishlist:
            buyAgain = .unsure
            clearRatingFields()
            hasDateDrank = false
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
            can.buyAgain = showsConsumedFields ? buyAgain : nil
            can.notes = notes
            can.rating = showsConsumedFields ? rating : 0
            can.tasteRating = showsConsumedFields ? storedRating(tasteRating) : nil
            can.canDesignRating = showsConsumedFields ? storedRating(canDesignRating) : nil
            can.chaosRating = showsConsumedFields ? storedRating(chaosRating) : nil
            can.emotionalAttachmentRating = showsConsumedFields ? storedRating(emotionalAttachmentRating) : nil
            can.photoData = photoData
            can.dateAdded = dateAdded
            can.dateBought = nil
            can.dateDrank = showsConsumedFields && hasDateDrank ? dateDrank : nil
            can.customPrice = parsedPrice
            can.customSugarGrams = parsedSugarGrams
            can.displayShelfNames = parsedList(from: shelvesText)
            can.displayContextTags = showsConsumedFields ? parsedList(from: contextText) : []
            can.temperature = showsConsumedFields ? temperature : nil
            can.displaySize = size
            can.flavourTags = flavourTags
            can.editionTags = editionTags
        } else {
            let newCan = Can(
                name: trimmedName,
                status: status,
                buyAgain: showsConsumedFields ? buyAgain : nil,
                notes: notes,
                rating: showsConsumedFields ? rating : 0,
                tasteRating: showsConsumedFields ? storedRating(tasteRating) : nil,
                canDesignRating: showsConsumedFields ? storedRating(canDesignRating) : nil,
                chaosRating: showsConsumedFields ? storedRating(chaosRating) : nil,
                emotionalAttachmentRating: showsConsumedFields ? storedRating(emotionalAttachmentRating) : nil,
                photoData: photoData,
                dateAdded: dateAdded,
                dateBought: nil,
                dateDrank: showsConsumedFields && hasDateDrank ? dateDrank : nil,
                customPrice: parsedPrice,
                customSugarGrams: parsedSugarGrams,
                shelfNames: parsedList(from: shelvesText),
                contextTags: showsConsumedFields ? parsedList(from: contextText) : [],
                temperature: showsConsumedFields ? temperature : nil,
                size: size,
                flavourTags: flavourTags,
                editionTags: editionTags
            )
            modelContext.insert(newCan)
        }
        dismiss()
    }

    private var parsedPrice: Double? {
        let trimmed = customPriceText
            .replacingOccurrences(of: "£", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return Double(trimmed)
    }

    private var parsedSugarGrams: Int? {
        let trimmed = customSugarText
            .replacingOccurrences(of: "g", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return Int(trimmed)
    }

    private func storedRating(_ rating: Double) -> Double? {
        rating > 0 ? rating : nil
    }

    private func clearRatingFields() {
        rating = 0
        tasteRating = 0
        canDesignRating = 0
        chaosRating = 0
        emotionalAttachmentRating = 0
    }

    private func parsedList(from text: String) -> [String] {
        text.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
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

private extension View {
    @ViewBuilder
    func sippedFormSheetSize() -> some View {
        #if os(macOS)
        self.frame(width: 820, height: 620)
        #else
        self
        #endif
    }
}
