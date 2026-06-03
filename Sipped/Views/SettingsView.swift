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
    @State private var isGeneratingExport: Bool = false
    @State private var showingExporter: Bool = false
    @State private var showingImporter: Bool = false
    @State private var pendingImport: ImportAnalysis?
    @State private var importMessage: ImportMessage?
    @State var selectedEditionID: PersistentIdentifier?
    @State private var editingTagID: PersistentIdentifier?
    @State private var editingTagName: String = ""
    @State private var tagsExpanded: Bool = false
    @State private var tagPendingDeletionID: PersistentIdentifier?
    @State private var showingTagDeleteConfirmation: Bool = false
    @State private var showingCollectionDeleteWarning: Bool = false
    @State private var showingCollectionDeleteFinalConfirmation: Bool = false
    @State private var appearanceExpanded: Bool = false
    @State private var nutritionExpanded: Bool = false
    @State private var defaultsExpanded: Bool = false
    @State private var backupExpanded: Bool = true
    @State private var dangerZoneExpanded: Bool = false
    @AppStorage(Can.defaultEstimatedPriceKey) private var defaultEstimatedPrice: Double = 2.0
    @AppStorage(Can.defaultSizeKey) private var defaultSizeRaw: String = CanSize.ml500.rawValue
    @AppStorage(SippedAppTheme.storageKey) private var appThemeRaw: String = SippedAppTheme.classic.rawValue
    @AppStorage(SippedAppearanceMode.storageKey) private var appearanceModeRaw: String = SippedAppearanceMode.system.rawValue

    private var defaultSize: Binding<CanSize> {
        Binding(
            get: { CanSize(rawValue: defaultSizeRaw) ?? .ml500 },
            set: { defaultSizeRaw = $0.rawValue }
        )
    }

    var selectedEditionAutoTotal: Int {
        guard let edition = selectedEdition else { return 1 }
        let inEdition = cans.filter { $0.editionTags.contains { $0.name == edition.name } }
        return max(inEdition.count, 1)
    }

    var selectedTheme: Binding<SippedAppTheme> {
        Binding(
            get: { SippedAppTheme(rawValue: appThemeRaw) ?? .classic },
            set: { appThemeRaw = $0.rawValue }
        )
    }

    var selectedAppearanceMode: Binding<SippedAppearanceMode> {
        Binding(
            get: { SippedAppearanceMode(rawValue: appearanceModeRaw) ?? .system },
            set: { appearanceModeRaw = $0.rawValue }
        )
    }

    var appearanceMode: SippedAppearanceMode {
        SippedAppearanceMode(rawValue: appearanceModeRaw) ?? .system
    }

    private var tagPendingDeletion: Tag? {
        guard let tagPendingDeletionID else { return nil }
        return tags.first { $0.persistentModelID == tagPendingDeletionID }
    }

    func completionTotalBinding() -> Binding<Int> {
        Binding(
            get: { selectedEdition?.completionTotal ?? selectedEditionAutoTotal },
            set: { selectedEdition?.completionTotal = $0 }
        )
    }

    var editionTags: [Tag] {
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

    var selectedEdition: Tag? {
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

                    collapsibleSettingsCard(
                        title: "Appearance",
                        systemImage: "paintpalette.fill",
                        isExpanded: $appearanceExpanded
                    ) {
                        appearanceSettings
                    }

                    collapsibleSettingsCard(
                        title: "Edition Nutrition",
                        systemImage: "bolt.fill",
                        isExpanded: $nutritionExpanded
                    ) {
                        editionNutritionSettings
                    }

                    collapsibleSettingsCard(
                        title: "Defaults",
                        systemImage: "slider.horizontal.3",
                        isExpanded: $defaultsExpanded
                    ) {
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

                    collapsibleSettingsCard(
                        title: "Backup & Restore",
                        systemImage: "arrow.trianglehead.2.clockwise.rotate.90",
                        isExpanded: $backupExpanded
                    ) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Create a portable zip backup or import one back into Sipped.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)

                            Button {
                                generateExport()
                            } label: {
                                SettingsActionLabel(
                                    title: isGeneratingExport ? "Generating ZIP Export" : "Generate ZIP Export",
                                    subtitle: isGeneratingExport ? "Building your backup in the background." : "Build a fresh backup from the current collection.",
                                    systemImage: isGeneratingExport ? "hourglass" : "doc.zipper"
                                )
                            }
                            .buttonStyle(.plain)
                            .disabled(isGeneratingExport)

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
            .background(Color.monsterBackground.ignoresSafeArea())
            .navigationTitle("Settings")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .principal) {
                    SippedNavigationTitle(title: "Settings")
                }
            }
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

    private func collapsibleSettingsCard<Content: View>(
        title: String,
        systemImage: String,
        isExpanded: Binding<Bool>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: isExpanded.wrappedValue ? 14 : 0) {
            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    isExpanded.wrappedValue.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Label(title, systemImage: systemImage)
                        .font(.headline)
                        .foregroundStyle(Color.monsterGreen)

                    Spacer()

                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.monsterSecondaryText)
                        .rotationEffect(.degrees(isExpanded.wrappedValue ? 0 : -90))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded.wrappedValue {
                content()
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
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isExpanded.wrappedValue)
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
        collapsibleSettingsCard(
            title: "Danger Zone",
            systemImage: "exclamationmark.triangle.fill",
            isExpanded: $dangerZoneExpanded
        ) {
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
        generateExport(showFileExporterAfterGeneration: true)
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

    private func generateExport(showFileExporterAfterGeneration: Bool = false) {
        guard !isGeneratingExport else { return }
        isGeneratingExport = true
        exportError = nil

        // SwiftData models stay on the main actor; the immutable snapshot can safely cross into the detached export task.
        let snapshot = CollectionExporter.makeSnapshot(from: cans)

        Task {
            do {
                let url = try await Task.detached(priority: .userInitiated) {
                    try CollectionExporter.writeExportFile(snapshot: snapshot)
                }.value
                exportURL = url
                exportFilename = url.lastPathComponent
                exportError = nil
                isGeneratingExport = false
                if showFileExporterAfterGeneration {
                    prepareFileExport(from: url)
                }
            } catch {
                exportError = error.localizedDescription
                exportURL = nil
                isGeneratingExport = false
            }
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


#Preview {
    SettingsView()
        .modelContainer(for: [Can.self, Tag.self], inMemory: true)
}
