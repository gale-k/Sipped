import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var cans: [Can]
    @Query private var tags: [Tag]

    @State private var exportURL: URL?
    @State private var exportDocument: ZipExportDocument?
    @State private var exportFilename: String = "sipped-collection.zip"
    @State private var exportError: String?
    @State private var showingExporter: Bool = false
    @State private var showingImporter: Bool = false
    @State private var pendingImport: ImportAnalysis?
    @State private var importMessage: ImportMessage?
    @State private var selectedEditionID: PersistentIdentifier?
    @State private var editingTagID: PersistentIdentifier?
    @State private var editingTagName: String = ""
    @State private var tagsExpanded: Bool = false
    @State private var tagPendingDeletionID: PersistentIdentifier?
    @State private var showingTagDeleteConfirmation: Bool = false
    @State private var showingCollectionDeleteWarning: Bool = false
    @State private var showingCollectionDeleteFinalConfirmation: Bool = false
    @AppStorage(Can.defaultEstimatedPriceKey) private var defaultEstimatedPrice: Double = 2.0
    @AppStorage(Can.defaultSizeKey) private var defaultSizeRaw: String = CanSize.ml500.rawValue

    private var defaultSize: Binding<CanSize> {
        Binding(
            get: { CanSize(rawValue: defaultSizeRaw) ?? .ml500 },
            set: { defaultSizeRaw = $0.rawValue }
        )
    }

    private var selectedEditionAutoTotal: Int {
        guard let edition = selectedEdition else { return 1 }
        let inEdition = cans.filter { $0.editionTags.contains { $0.name == edition.name } }
        return max(inEdition.count, 1)
    }

    private var tagPendingDeletion: Tag? {
        guard let tagPendingDeletionID else { return nil }
        return tags.first { $0.persistentModelID == tagPendingDeletionID }
    }

    private func completionTotalBinding() -> Binding<Int> {
        Binding(
            get: { selectedEdition?.completionTotal ?? selectedEditionAutoTotal },
            set: { selectedEdition?.completionTotal = $0 }
        )
    }

    private var editionTags: [Tag] {
        tags
            .filter { $0.kind == .edition }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private var flavourTags: [Tag] {
        tags
            .filter { $0.kind == .flavour }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private var specialTags: [Tag] {
        tags
            .filter { $0.kind == .special }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private var selectedEdition: Tag? {
        if let selectedEditionID,
           let tag = editionTags.first(where: { $0.persistentModelID == selectedEditionID }) {
            return tag
        }
        return editionTags.first
    }

    private enum ImportMessage: Identifiable {
        case success(added: Int, replaced: Int, skipped: Int)
        case failure(String)

        var id: String {
            switch self {
            case .success(let added, let replaced, let skipped):
                "success-\(added)-\(replaced)-\(skipped)"
            case .failure(let s): "failure-\(s)"
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    settingsCard(title: "Collection", systemImage: "square.grid.2x2.fill") {
                        HStack(alignment: .top, spacing: 14) {
                            SettingsMetricTile(label: "Cans", value: cans.count, systemImage: "bolt.fill")
                            SettingsMetricTile(label: "Tags", value: tags.count, systemImage: "tag.fill")
                        }
                    }

                    settingsCard(title: "Edition Nutrition", systemImage: "bolt.fill") {
                        editionNutritionSettings
                    }

                    settingsCard(title: "Defaults", systemImage: "slider.horizontal.3") {
                        VStack(spacing: 14) {
                            Stepper(value: $defaultEstimatedPrice, in: 0...20, step: 0.05) {
                                HStack(spacing: 12) {
                                    Image(systemName: "sterlingsign.circle.fill")
                                        .font(.headline.weight(.semibold))
                                        .foregroundStyle(Color.monsterGreen)
                                        .frame(width: 34, height: 34)
                                        .background(Color.monsterGreen.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Default cost")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Text(String(format: "£%.2f", defaultEstimatedPrice))
                                            .font(.title3.weight(.bold))
                                    }
                                }
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity)
                            .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 10))

                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 10) {
                                    Image(systemName: "cylinder.fill")
                                        .font(.headline.weight(.semibold))
                                        .foregroundStyle(Color.flavourTag)
                                        .frame(width: 34, height: 34)
                                        .background(Color.flavourTag.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Default size")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Text(defaultSize.wrappedValue.rawValue)
                                            .font(.title3.weight(.bold))
                                    }
                                }
                                Picker("Default Size", selection: defaultSize) {
                                    ForEach(CanSize.allCases) { size in
                                        Text(size.rawValue).tag(size)
                                    }
                                }
                                .pickerStyle(.segmented)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity)
                            .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }

                    VStack(alignment: .leading, spacing: tagsExpanded ? 14 : 0) {
                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                tagsExpanded.toggle()
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Label("Tags", systemImage: "tag.fill")
                                    .font(.headline)
                                    .foregroundStyle(Color.monsterGreen)
                                Spacer()
                                Text("\(tags.count)")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Color.monsterSecondaryText)
                                Image(systemName: "chevron.down")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.monsterSecondaryText)
                                    .rotationEffect(.degrees(tagsExpanded ? 0 : -90))
                                    .animation(.spring(response: 0.3, dampingFraction: 0.8), value: tagsExpanded)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if tagsExpanded {
                            tagsManagementSection
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
                    .background(Color.monsterCard, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                    )
                    .animation(.spring(response: 0.3, dampingFraction: 0.8), value: tagsExpanded)

                    settingsCard(title: "Export", systemImage: "doc.zipper") {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Create a portable zip backup with collection data, dates, tags, ratings, notes, and images.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)

                            Button(action: generateExport) {
                                SettingsActionLabel(
                                    title: "Generate ZIP Export",
                                    subtitle: "Build a fresh backup from the current collection.",
                                    systemImage: "doc.zipper"
                                )
                            }
                            .buttonStyle(.plain)

                            if let exportURL {
                                ShareLink(
                                    item: exportURL,
                                    preview: SharePreview("Sipped Collection", image: Image(systemName: "bolt.fill"))
                                ) {
                                    SettingsActionLabel(
                                        title: "Share ZIP Export",
                                        subtitle: "Send the generated backup through the share sheet.",
                                        systemImage: "square.and.arrow.up"
                                    )
                                }

                                Button {
                                    prepareFileExport(from: exportURL)
                                } label: {
                                    SettingsActionLabel(
                                        title: "Save ZIP to Files",
                                        subtitle: "Choose an exact location for the export.",
                                        systemImage: "folder"
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    settingsCard(title: "Import", systemImage: "square.and.arrow.down") {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Import a Sipped zip backup. Existing tags are reused by name, and you can choose whether to replace or skip matching cans.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)

                            Button {
                                showingImporter = true
                            } label: {
                                SettingsActionLabel(
                                    title: "Import from ZIP",
                                    subtitle: "Select a backup file from Files.",
                                    systemImage: "square.and.arrow.down"
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if let exportError {
                        settingsCard(title: "Issue", systemImage: "exclamationmark.triangle") {
                            Text(exportError)
                                .foregroundStyle(.red)
                                .font(.footnote)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    dangerZoneCard
                }
                .padding(28)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Settings")
            .fileExporter(
                isPresented: $showingExporter,
                document: exportDocument,
                contentType: .sippedZip,
                defaultFilename: exportFilename
            ) { result in
                if case .failure(let error) = result {
                    exportError = error.localizedDescription
                }
            }
            .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.sippedZip, .json]) { result in
                handleImport(result)
            }
            .sheet(item: $pendingImport) { analysis in
                ImportDuplicateResolutionView(
                    analysis: analysis,
                    onCancel: {
                        pendingImport = nil
                    },
                    onImport: { replacingIDs in
                        completeImport(analysis, replacingIDs: replacingIDs)
                    }
                )
            }
            .alert(item: $importMessage) { message in
                switch message {
                case .success(let added, let replaced, let skipped):
                    return Alert(
                        title: Text("Import complete"),
                        message: Text(importSummary(added: added, replaced: replaced, skipped: skipped)),
                        dismissButton: .default(Text("OK"))
                    )
                case .failure(let detail):
                    return Alert(
                        title: Text("Import failed"),
                        message: Text(detail),
                        dismissButton: .default(Text("OK"))
                    )
                }
            }
            .confirmationDialog(
                "Delete \(tagPendingDeletion?.name ?? "this tag")?",
                isPresented: $showingTagDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete Tag", role: .destructive) {
                    deletePendingTag()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                if let tag = tagPendingDeletion {
                    Text("This removes the tag from settings and from \(drinkUsageText(for: tag)) using it.")
                } else {
                    Text("This removes the tag from settings and from any drinks using it.")
                }
            }
            .confirmationDialog(
                "Delete your whole collection?",
                isPresented: $showingCollectionDeleteWarning,
                titleVisibility: .visible
            ) {
                Button("Export ZIP Backup First") {
                    exportCollectionBeforeDeletion()
                }
                Button("Continue to Delete", role: .destructive) {
                    showingCollectionDeleteFinalConfirmation = true
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will remove \(collectionDeleteSummary). Export first if there is any chance you might want this collection back.")
            }
            .confirmationDialog(
                "Final warning",
                isPresented: $showingCollectionDeleteFinalConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete Entire Collection", role: .destructive) {
                    deleteEntireCollection()
                }
                Button("Export ZIP Backup First") {
                    exportCollectionBeforeDeletion()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This cannot be undone inside Sipped. It deletes every drink and tag currently in the app, including photos, ratings, dates, notes, shelves, contexts, and custom values.")
            }
        }
        .tint(.monsterGreen)
    }

    @ViewBuilder
    private var editionNutritionSettings: some View {
        if editionTags.isEmpty {
            Text("Add an Edition tag before setting custom caffeine, taurine, and sugar values.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 14) {
                Picker(
                    "Edition",
                    selection: Binding<PersistentIdentifier?>(
                        get: { selectedEditionID ?? editionTags.first?.persistentModelID },
                        set: { selectedEditionID = $0 }
                    )
                ) {
                    ForEach(editionTags) { tag in
                        Text(tag.name).tag(Optional(tag.persistentModelID))
                    }
                }
                .pickerStyle(.menu)

                VStack(spacing: 14) {
                    nutritionStepper(
                        title: "Caffeine",
                        systemImage: "bolt.fill",
                        value: nutritionBinding(\.caffeineMilligrams, defaultValue: Tag.defaultCaffeineMilligrams),
                        range: 0...500,
                        step: 5
                    )

                    nutritionStepper(
                        title: "Taurine",
                        systemImage: "drop.fill",
                        value: nutritionBinding(\.taurineMilligrams, defaultValue: Tag.defaultTaurineMilligrams),
                        range: 0...3000,
                        step: 50
                    )

                    nutritionStepper(
                        title: "Sugar",
                        systemImage: "cube.fill",
                        value: nutritionBinding(\.sugarGrams, defaultValue: Tag.defaultSugarGrams),
                        range: 0...100,
                        step: 1,
                        unit: "g"
                    )
                }

                Divider()

                nutritionStepper(
                    title: "Completion Total",
                    systemImage: "list.number",
                    value: completionTotalBinding(),
                    range: 1...999,
                    step: 1,
                    unit: ""
                )

                HStack(spacing: 6) {
                    if selectedEdition?.completionTotal == nil {
                        Image(systemName: "wand.and.stars")
                            .font(.caption2)
                        Text("Auto-detected from collection (\(selectedEditionAutoTotal) can\(selectedEditionAutoTotal == 1 ? "" : "s"))")
                    } else {
                        Image(systemName: "pencil.circle")
                            .font(.caption2)
                        Text("Custom total set")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                Button("Reset Selected Edition to Defaults") {
                    selectedEdition?.caffeineMilligrams = nil
                    selectedEdition?.taurineMilligrams = nil
                    selectedEdition?.sugarGrams = nil
                    selectedEdition?.completionTotal = nil
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.monsterGreen)
            }
        }
    }

    private func nutritionBinding(_ keyPath: ReferenceWritableKeyPath<Tag, Int?>, defaultValue: Int) -> Binding<Int> {
        Binding(
            get: { selectedEdition?[keyPath: keyPath] ?? defaultValue },
            set: { selectedEdition?[keyPath: keyPath] = $0 }
        )
    }

    private func nutritionStepper(
        title: String,
        systemImage: String,
        value: Binding<Int>,
        range: ClosedRange<Int>,
        step: Int,
        unit: String = "mg"
    ) -> some View {
        Stepper(value: value, in: range, step: step) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(Color.monsterGreen)
                    .frame(width: 34, height: 34)
                    .background(Color.monsterGreen.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(value.wrappedValue)\(unit)")
                        .font(.title3.weight(.bold))
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 10))
    }

    private func settingsCard<Content: View>(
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

    @ViewBuilder
    private var tagsManagementSection: some View {
        if tags.isEmpty {
            Text("No tags yet. Add edition, special, and flavour tags when logging drinks.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 14) {
                if !editionTags.isEmpty {
                    tagGroup(title: "Edition Tags", systemImage: "sparkles", tags: editionTags)
                }
                if !specialTags.isEmpty {
                    if !editionTags.isEmpty { Divider() }
                    tagGroup(title: "Special Tags", systemImage: "seal.fill", tags: specialTags)
                }
                if !flavourTags.isEmpty {
                    if !editionTags.isEmpty || !specialTags.isEmpty { Divider() }
                    tagGroup(title: "Flavour Tags", systemImage: "tag", tags: flavourTags)
                }
            }
        }
    }

    private func tagGroup(title: String, systemImage: String, tags: [Tag]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            ForEach(tags) { tag in
                tagRow(for: tag)
            }
        }
    }

    private var dangerZoneCard: some View {
        settingsCard(title: "Danger Zone", systemImage: "exclamationmark.triangle.fill") {
            VStack(alignment: .leading, spacing: 12) {
                Text("Delete your entire Sipped collection from this device.")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                Text("This removes every drink and tag, including photos, ratings, dates, notes, shelves, contexts, and custom values. Export a ZIP backup first unless you are absolutely sure.")
                    .font(.footnote)
                    .foregroundStyle(Color.monsterSecondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                Button(role: .destructive) {
                    showingCollectionDeleteWarning = true
                } label: {
                    SettingsActionLabel(
                        title: "Delete Entire Collection",
                        subtitle: collectionDeleteSummary,
                        systemImage: "trash.fill"
                    )
                }
                .buttonStyle(.plain)
                .disabled(cans.isEmpty && tags.isEmpty)
            }
        }
    }

    private var collectionDeleteSummary: String {
        let canText = cans.count == 1 ? "1 drink" : "\(cans.count) drinks"
        let tagText = tags.count == 1 ? "1 tag" : "\(tags.count) tags"
        return "\(canText) and \(tagText)"
    }

    private func tagRow(for tag: Tag) -> some View {
        HStack(spacing: 10) {
            if editingTagID == tag.persistentModelID {
                TextField("Tag name", text: $editingTagName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { commitRename(tag) }
                Button("Done") { commitRename(tag) }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.monsterGreen)
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tag.name)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    Text(drinkUsageText(for: tag))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.monsterSecondaryText)
                }
                Spacer()
                Button {
                    editingTagID = tag.persistentModelID
                    editingTagName = tag.name
                } label: {
                    Image(systemName: "pencil")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Button(role: .destructive) {
                    tagPendingDeletionID = tag.persistentModelID
                    showingTagDeleteConfirmation = true
                } label: {
                    Image(systemName: "trash")
                        .font(.footnote)
                        .foregroundStyle(.red.opacity(0.7))
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 8))
    }

    private func drinkUsageCount(for tag: Tag) -> Int {
        switch tag.kind {
        case .edition:
            cans.filter { can in
                can.editionTags.contains { $0.persistentModelID == tag.persistentModelID }
            }.count
        case .special:
            cans.filter { can in
                can.specialTags.contains { $0.persistentModelID == tag.persistentModelID }
            }.count
        case .flavour:
            cans.filter { can in
                can.flavourTags.contains { $0.persistentModelID == tag.persistentModelID }
            }.count
        }
    }

    private func drinkUsageText(for tag: Tag) -> String {
        let count = drinkUsageCount(for: tag)
        return count == 1 ? "1 drink" : "\(count) drinks"
    }

    private func deletePendingTag() {
        guard let tag = tagPendingDeletion else { return }
        modelContext.delete(tag)
        tagPendingDeletionID = nil
    }

    private func exportCollectionBeforeDeletion() {
        generateExport()
        if let exportURL {
            prepareFileExport(from: exportURL)
        }
    }

    private func deleteEntireCollection() {
        do {
            let cansToDelete = try modelContext.fetch(FetchDescriptor<Can>())
            let tagsToDelete = try modelContext.fetch(FetchDescriptor<Tag>())

            for can in cansToDelete {
                resolveCanFaults(can)
                can.photoData = nil
                can.flavourTags.removeAll()
                can.editionTags.removeAll()
                can.specialTags.removeAll()
            }

            for can in cansToDelete {
                modelContext.delete(can)
            }
            for tag in tagsToDelete {
                modelContext.delete(tag)
            }
            try modelContext.save()
            exportURL = nil
            exportDocument = nil
            tagPendingDeletionID = nil
            selectedEditionID = nil
            exportError = nil
        } catch {
            exportError = error.localizedDescription
        }
    }

    private func resolveCanFaults(_ can: Can) {
        _ = can.name
        _ = can.status
        _ = can.notes
        _ = can.rating
        _ = can.tasteRating
        _ = can.canDesignRating
        _ = can.chaosRating
        _ = can.emotionalAttachmentRating
        _ = can.dateAdded
        _ = can.dateBought
        _ = can.dateDrank
        _ = can.customPrice
        _ = can.customSugarGrams
        _ = can.shelfNames
        _ = can.contextTags
        _ = can.temperature
        _ = can.size
        _ = can.buyAgain
    }

    private func commitRename(_ tag: Tag) {
        let trimmed = editingTagName.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty {
            tag.name = trimmed
        }
        editingTagID = nil
        editingTagName = ""
    }

    private func generateExport() {
        do {
            let url = try CollectionExporter.writeExportFile(cans: cans)
            exportURL = url
            exportFilename = url.lastPathComponent
            exportError = nil
        } catch {
            exportError = error.localizedDescription
            exportURL = nil
        }
    }

    private func prepareFileExport(from url: URL) {
        do {
            exportDocument = ZipExportDocument(data: try Data(contentsOf: url))
            exportFilename = url.lastPathComponent
            showingExporter = true
            exportError = nil
        } catch {
            exportError = error.localizedDescription
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let accessGranted = url.startAccessingSecurityScopedResource()
            defer { if accessGranted { url.stopAccessingSecurityScopedResource() } }
            do {
                let analysis = try CollectionImporter.analyze(at: url, existingCans: cans)
                if analysis.duplicates.isEmpty {
                    completeImport(analysis, replacingIDs: [])
                } else {
                    pendingImport = analysis
                }
            } catch {
                importMessage = .failure(error.localizedDescription)
            }
        case .failure(let error):
            importMessage = .failure(error.localizedDescription)
        }
    }

    private func completeImport(_ analysis: ImportAnalysis, replacingIDs: Set<UUID>) {
        CollectionImporter.execute(
            analysis,
            replacingIDs: replacingIDs,
            context: modelContext,
            existingTags: tags
        )
        pendingImport = nil
        importMessage = .success(
            added: analysis.newCans.count,
            replaced: replacingIDs.count,
            skipped: analysis.duplicates.count - replacingIDs.count
        )
    }

    private func importSummary(added: Int, replaced: Int, skipped: Int) -> String {
        let addedText = "Added \(added) new can\(added == 1 ? "" : "s")."
        guard replaced > 0 || skipped > 0 else { return addedText }
        return "\(addedText) Replaced \(replaced) duplicate\(replaced == 1 ? "" : "s") and skipped \(skipped)."
    }
}

private struct SettingsMetricTile: View {
    let label: String
    let value: Int
    let systemImage: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.title3.weight(.bold))
                .foregroundStyle(Color.monsterGreen)
                .frame(width: 34, height: 34)
                .background(Color.monsterGreen.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                Text("\(value)")
                    .font(.title2.weight(.bold))
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct SettingsActionLabel: View {
    let title: String
    let subtitle: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.headline.weight(.semibold))
                .foregroundStyle(Color.monsterGreen)
                .frame(width: 36, height: 36)
                .background(Color.monsterGreen.opacity(0.14), in: RoundedRectangle(cornerRadius: 9))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }
}

private enum ImportDuplicateDecision: String, CaseIterable, Identifiable {
    case skip = "Skip"
    case replace = "Replace"

    var id: String { rawValue }
}

private struct ImportDuplicateResolutionView: View {
    let analysis: ImportAnalysis
    let onCancel: () -> Void
    let onImport: (Set<UUID>) -> Void

    @State private var replacingIDs: Set<UUID> = []

    private var replacementCount: Int { replacingIDs.count }
    private var skippedCount: Int { analysis.duplicates.count - replacementCount }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Choose what to do with each matching can.")
                            .font(.headline)
                        Text("\(analysis.newCans.count) new can\(analysis.newCans.count == 1 ? "" : "s") will be added automatically. Duplicates match an existing can by name and date added.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(Color.monsterCard, in: RoundedRectangle(cornerRadius: 14))

                    HStack {
                        Button("Skip All") {
                            replacingIDs.removeAll()
                        }
                        .buttonStyle(.bordered)

                        Button("Replace All") {
                            replacingIDs = Set(analysis.duplicates.map(\.id))
                        }
                        .buttonStyle(.bordered)

                        Spacer()

                        Text("\(replacementCount) replace, \(skippedCount) skip")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.monsterSecondaryText)
                    }

                    ForEach(analysis.duplicates) { duplicate in
                        ImportDuplicateRow(
                            duplicate: duplicate,
                            decision: duplicateDecision(for: duplicate)
                        )
                    }
                }
                .padding()
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .background(Color.monsterBackground.ignoresSafeArea())
            .navigationTitle("Resolve Duplicates")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import") {
                        onImport(replacingIDs)
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .tint(.monsterGreen)
    }

    private func duplicateDecision(for duplicate: ImportDuplicateItem) -> Binding<ImportDuplicateDecision> {
        Binding(
            get: {
                replacingIDs.contains(duplicate.id) ? .replace : .skip
            },
            set: { decision in
                switch decision {
                case .skip:
                    replacingIDs.remove(duplicate.id)
                case .replace:
                    replacingIDs.insert(duplicate.id)
                }
            }
        )
    }
}

private struct ImportDuplicateRow: View {
    let duplicate: ImportDuplicateItem
    @Binding var decision: ImportDuplicateDecision

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(duplicate.incoming.name)
                    .font(.headline)
                Text("Added \(duplicate.incoming.dateAdded.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption)
                    .foregroundStyle(Color.monsterSecondaryText)
            }

            HStack(alignment: .top, spacing: 10) {
                ImportCanSummary(
                    title: "Existing",
                    status: duplicate.existing.status.rawValue,
                    rating: duplicate.existing.rating,
                    size: duplicate.existing.displaySize.rawValue,
                    tags: (duplicate.existing.editionTags + duplicate.existing.specialTags + duplicate.existing.flavourTags).map(\.name)
                )
                ImportCanSummary(
                    title: "Imported",
                    status: duplicate.incoming.status,
                    rating: duplicate.incoming.rating,
                    size: duplicate.incoming.size ?? CanSize.ml500.rawValue,
                    tags: duplicate.incoming.editionTags + duplicate.incoming.specialTags + duplicate.incoming.flavourTags
                )
            }

            Picker("Duplicate Action", selection: $decision) {
                ForEach(ImportDuplicateDecision.allCases) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(14)
        .background(Color.monsterCard, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(decision == .replace ? Color.monsterGreen.opacity(0.5) : Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

private struct ImportCanSummary: View {
    let title: String
    let status: String
    let rating: Double
    let size: String
    let tags: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.monsterGreen)
            Text(status)
                .font(.subheadline.weight(.semibold))
            Text(size)
                .font(.caption)
                .foregroundStyle(.secondary)
            if rating > 0 {
                StarRatingDisplay(rating: rating, size: 10, spacing: 1)
            }
            if !tags.isEmpty {
                Text(tags.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(Color.monsterSecondaryText)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .topLeading)
        .padding(10)
        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct ZipExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.sippedZip] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private extension UTType {
    static var sippedZip: UTType {
        UTType(filenameExtension: "zip") ?? .data
    }
}

#Preview {
    SettingsView()
        .modelContainer(for: [Can.self, Tag.self], inMemory: true)
}
