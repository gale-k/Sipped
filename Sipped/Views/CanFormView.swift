import SwiftUI
import SwiftData
import PhotosUI

struct CanFormView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let can: Can?
    let onDelete: (() -> Void)?

    @State private var textDraft: CanFormTextDraft
    @State private var isSaveDisabled: Bool
    @State private var status: CanStatus = .drank
    @State private var buyAgain: BuyAgain = .unsure
    @State private var rating: Double = 0
    @State private var tasteRating: Double = 0
    @State private var canDesignRating: Double = 0
    @State private var chaosRating: Double = 0
    @State private var emotionalAttachmentRating: Double = 0
    @State private var photoData: Data? = nil
    @State private var selectedItem: PhotosPickerItem? = nil
    @State private var flavourTags: [Tag] = []
    @State private var editionTags: [Tag] = []
    @State private var specialTags: [Tag] = []
    @State private var temperature: DrinkTemperature = .cold
    @State private var size: CanSize = Can.defaultSize
    @State private var dateAdded: Date = .now
    @State private var dateBought: Date = .now
    @State private var hasDateDrank: Bool = false
    @State private var dateDrank: Date = .now
    @State private var showingDeleteCanConfirmation = false
    @State private var showingRemovePhotoConfirmation = false

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private var isCompact: Bool { horizontalSizeClass == .compact }

    private var isEditing: Bool { can != nil }
    private var showsBoughtFields: Bool { status != .wishlist }
    private var showsConsumedFields: Bool { status == .drank }
    private var defaultSugarGramsForCurrentSelection: Int {
        Int((Double(editionTags.first?.sugarGrams ?? Tag.defaultSugarGrams) * size.caffeineMultiplier).rounded())
    }

    init(can: Can? = nil, onDelete: (() -> Void)? = nil) {
        self.can = can
        self.onDelete = onDelete

        _textDraft = State(initialValue: CanFormTextDraft(can: can))
        _isSaveDisabled = State(initialValue: (can?.name ?? "").trimmingCharacters(in: .whitespaces).isEmpty)
        _status = State(initialValue: can?.status ?? .drank)
        _buyAgain = State(initialValue: can?.buyAgain ?? .unsure)
        _rating = State(initialValue: can?.rating ?? 0)
        _tasteRating = State(initialValue: can?.tasteRating ?? 0)
        _canDesignRating = State(initialValue: can?.canDesignRating ?? 0)
        _chaosRating = State(initialValue: can?.chaosRating ?? 0)
        _emotionalAttachmentRating = State(initialValue: can?.emotionalAttachmentRating ?? 0)
        _photoData = State(initialValue: can?.photoData)
        _flavourTags = State(initialValue: can?.flavourTags ?? [])
        _editionTags = State(initialValue: can?.editionTags ?? [])
        _specialTags = State(initialValue: can?.specialTags ?? [])
        _temperature = State(initialValue: can?.temperature ?? .cold)
        _size = State(initialValue: can?.displaySize ?? Can.defaultSize)
        _dateAdded = State(initialValue: can?.dateAdded ?? .now)
        _dateBought = State(initialValue: can?.displayDateBought ?? can?.dateAdded ?? .now)
        _hasDateDrank = State(initialValue: can?.dateDrank != nil)
        _dateDrank = State(initialValue: can?.dateDrank ?? .now)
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
                                DraftNameField(draft: textDraft) { isEmpty in
                                    if isSaveDisabled != isEmpty {
                                        isSaveDisabled = isEmpty
                                    }
                                }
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

                    if isCompact {
                        formCard(title: "Edition Tags", systemImage: "sparkles") {
                            TagPickerView(kind: .edition, selectedTags: $editionTags)
                        }
                        formCard(title: "Special Tags", systemImage: "seal.fill") {
                            TagPickerView(kind: .special, selectedTags: $specialTags)
                        }
                        formCard(title: "Flavour Tags", systemImage: "tag") {
                            TagPickerView(kind: .flavour, selectedTags: $flavourTags)
                        }
                    } else {
                        HStack(alignment: .top, spacing: 18) {
                            formCard(title: "Edition Tags", systemImage: "sparkles") {
                                TagPickerView(kind: .edition, selectedTags: $editionTags)
                            }
                            formCard(title: "Special Tags", systemImage: "seal.fill") {
                                TagPickerView(kind: .special, selectedTags: $specialTags)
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

                            if showsBoughtFields {
                                Divider()
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Date Bought")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    DatePicker("Date Bought", selection: $dateBought, displayedComponents: .date)
                                        .labelsHidden()
                                }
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

                    formCard(title: "Price", systemImage: "sterlingsign.circle") {
                        DraftTextField(
                            placeholder: "Default £\(String(format: "%.2f", Can.defaultEstimatedPrice))",
                            initialText: textDraft.customPriceText
                        ) { textDraft.customPriceText = $0 }
                    }

                    formCard(title: "Sugar", systemImage: "cube.fill") {
                        DraftTextField(
                            placeholder: "Default \(defaultSugarGramsForCurrentSelection)g",
                            initialText: textDraft.customSugarText
                        ) { textDraft.customSugarText = $0 }
                    }

                    formCard(title: "Notes", systemImage: "note.text") {
                        DraftNotesField(
                            placeholder: "Add notes…",
                            initialText: textDraft.notes
                        ) { textDraft.notes = $0 }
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
            // Paint the entire form surface so the selected theme shows behind every section.
            .background(Color.monsterBackground.ignoresSafeArea())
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
                        .disabled(isSaveDisabled)
                }
            }
            .onChange(of: status) { _, newStatus in
                applyDateDefaults(for: newStatus)
            }
            .onChange(of: dateAdded) { oldDate, newDate in
                if Calendar.current.isDate(dateBought, inSameDayAs: oldDate) {
                    dateBought = newDate
                }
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

    private func applyDateDefaults(for status: CanStatus) {
        switch status {
        case .drank:
            break // Unknown drank date is the default; user opts in by toggling
        case .bought:
            buyAgain = .unsure
            clearRatingFields()
            hasDateDrank = false
        case .wishlist:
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
        let trimmedName = textDraft.name.trimmingCharacters(in: .whitespaces)
        guard !trimmedName.isEmpty else { return }

        if let can {
            can.name = trimmedName
            can.status = status
            can.buyAgain = showsConsumedFields ? buyAgain : nil
            can.notes = textDraft.notes
            can.rating = showsConsumedFields ? rating : 0
            can.tasteRating = showsConsumedFields ? storedRating(tasteRating) : nil
            can.canDesignRating = showsConsumedFields ? storedRating(canDesignRating) : nil
            can.chaosRating = showsConsumedFields ? storedRating(chaosRating) : nil
            can.emotionalAttachmentRating = showsConsumedFields ? storedRating(emotionalAttachmentRating) : nil
            can.photoData = photoData
            can.dateAdded = dateAdded
            can.dateBought = showsBoughtFields ? dateBought : nil
            can.dateDrank = showsConsumedFields && hasDateDrank ? dateDrank : nil
            can.customPrice = parsedPrice
            can.customSugarGrams = parsedSugarGrams
            can.temperature = showsConsumedFields ? temperature : nil
            can.displaySize = size
            can.flavourTags = flavourTags
            can.editionTags = editionTags
            can.specialTags = specialTags
        } else {
            let newCan = Can(
                name: trimmedName,
                status: status,
                buyAgain: showsConsumedFields ? buyAgain : nil,
                notes: textDraft.notes,
                rating: showsConsumedFields ? rating : 0,
                tasteRating: showsConsumedFields ? storedRating(tasteRating) : nil,
                canDesignRating: showsConsumedFields ? storedRating(canDesignRating) : nil,
                chaosRating: showsConsumedFields ? storedRating(chaosRating) : nil,
                emotionalAttachmentRating: showsConsumedFields ? storedRating(emotionalAttachmentRating) : nil,
                photoData: photoData,
                dateAdded: dateAdded,
                dateBought: showsBoughtFields ? dateBought : nil,
                dateDrank: showsConsumedFields && hasDateDrank ? dateDrank : nil,
                customPrice: parsedPrice,
                customSugarGrams: parsedSugarGrams,
                temperature: showsConsumedFields ? temperature : nil,
                size: size,
                flavourTags: flavourTags,
                editionTags: editionTags,
                specialTags: specialTags
            )
            modelContext.insert(newCan)
        }
        dismiss()
    }

    private var parsedPrice: Double? {
        let trimmed = textDraft.customPriceText
            .replacingOccurrences(of: "£", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return Double(trimmed)
    }

    private var parsedSugarGrams: Int? {
        let trimmed = textDraft.customSugarText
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

private final class CanFormTextDraft {
    var name: String
    var notes: String
    var customPriceText: String
    var customSugarText: String

    init(can: Can?) {
        self.name = can?.name ?? ""
        self.notes = can?.notes ?? ""
        self.customPriceText = can?.customPrice.map { String(format: "%.2f", $0) } ?? ""
        self.customSugarText = can?.customSugarGrams.map(String.init) ?? ""
    }
}

private struct DraftNameField: View {
    let draft: CanFormTextDraft
    let onEmptyChanged: (Bool) -> Void

    @State private var text: String
    @State private var lastIsEmpty: Bool

    init(draft: CanFormTextDraft, onEmptyChanged: @escaping (Bool) -> Void) {
        self.draft = draft
        self.onEmptyChanged = onEmptyChanged
        self._text = State(initialValue: draft.name)
        self._lastIsEmpty = State(initialValue: draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    var body: some View {
        TextField("Can name", text: $text)
            .textFieldStyle(.roundedBorder)
            .onChange(of: text) { _, newValue in
                draft.name = newValue
                let isEmpty = newValue.trimmingCharacters(in: .whitespaces).isEmpty
                if isEmpty != lastIsEmpty {
                    lastIsEmpty = isEmpty
                    onEmptyChanged(isEmpty)
                }
            }
    }
}

private struct DraftTextField: View {
    let placeholder: String
    let onChange: (String) -> Void

    @State private var text: String

    init(placeholder: String, initialText: String, onChange: @escaping (String) -> Void) {
        self.placeholder = placeholder
        self.onChange = onChange
        self._text = State(initialValue: initialText)
    }

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.roundedBorder)
            .onChange(of: text) { _, newValue in
                onChange(newValue)
            }
    }
}

private struct DraftNotesField: View {
    let placeholder: String
    let onChange: (String) -> Void

    @State private var text: String

    init(placeholder: String, initialText: String, onChange: @escaping (String) -> Void) {
        self.placeholder = placeholder
        self.onChange = onChange
        self._text = State(initialValue: initialText)
    }

    var body: some View {
        TextField(placeholder, text: $text, axis: .vertical)
            .textFieldStyle(.roundedBorder)
            .lineLimit(4...9)
            .onChange(of: text) { _, newValue in
                onChange(newValue)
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
