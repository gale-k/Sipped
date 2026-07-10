import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct ExpeditionProgressSummary {
    let found: Int
    let wishlisted: Int
    let missing: Int

    var total: Int { found + wishlisted + missing }
    var fraction: Double { total == 0 ? 0 : Double(found) / Double(total) }

    @MainActor
    init(pack: ExpeditionPack, cans: [Can], associations: [GlobalDrinkAssociation]) {
        var found = 0
        var wishlisted = 0
        var missing = 0
        for item in pack.items {
            switch ExpeditionStore.match(item: item, cans: cans, associations: associations).state {
            case .found: found += 1
            case .wishlisted: wishlisted += 1
            case .missing: missing += 1
            }
        }
        self.found = found
        self.wishlisted = wishlisted
        self.missing = missing
    }
}

struct ActiveExpeditionCard: View {
    let pack: ExpeditionPack
    let cans: [Can]
    let associations: [GlobalDrinkAssociation]

    var body: some View {
        let summary = ExpeditionProgressSummary(pack: pack, cans: cans, associations: associations)
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                Image(systemName: pack.packType.systemImage)
                    .foregroundStyle(Color.monsterGreen)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Active Expedition")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.monsterSecondaryText)
                    Text(pack.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color.monsterPrimaryText)
                }
                Spacer()
                Text("\(summary.found)/\(summary.total)")
                    .font(.subheadline.monospacedDigit().weight(.bold))
                    .foregroundStyle(Color.monsterGreen)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.monsterSecondaryText)
            }
            ProgressView(value: summary.fraction)
                .tint(.monsterGreen)
            Text("\(summary.missing) missing • \(summary.wishlisted) wishlisted")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.monsterSecondaryText)
        }
        .padding(14)
        .sippedGlassCardStyle(cornerRadius: 16)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Active expedition, \(pack.title), \(summary.found) of \(summary.total) found")
    }
}

struct ExpeditionPacksView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ExpeditionPack.importedAt, order: .reverse) private var packs: [ExpeditionPack]
    @Query private var cans: [Can]
    @Query private var associations: [GlobalDrinkAssociation]

    let openPack: (ExpeditionPack) -> Void
    let openLinks: () -> Void

    @State private var showingFileImporter = false
    @State private var showingPasteImporter = false
    @State private var pendingAnalysis: ExpeditionImportAnalysis?
    @State private var forcedReplacement: ExpeditionPack?
    @State private var packPendingDeletion: ExpeditionPack?
    @State private var message: String?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                if packs.isEmpty {
                    ContentUnavailableView(
                        "No Expedition Packs",
                        systemImage: "map.fill",
                        description: Text("Import a local JSON checklist to start exploring.")
                    )
                    .padding(.top, 70)
                } else {
                    ForEach(packs) { pack in
                        packCard(pack)
                    }
                }
            }
            .padding()
        }
        .sippedScreenBackground()
        .navigationTitle("Expedition Packs")
        .sippedInlineNavigationTitle()
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button(action: openLinks) {
                    Label("Global Drink Links", systemImage: "link")
                }
                Menu {
                    Button("Choose JSON File", systemImage: "folder") {
                        forcedReplacement = nil
                        showingFileImporter = true
                    }
                    Button("Paste Raw JSON", systemImage: "doc.on.clipboard") {
                        forcedReplacement = nil
                        showingPasteImporter = true
                    }
                } label: {
                    Label("Import Pack", systemImage: "plus")
                }
            }
        }
        .fileImporter(isPresented: $showingFileImporter, allowedContentTypes: [.json]) { result in
            handleFileImport(result)
        }
        .sheet(isPresented: $showingPasteImporter) {
            PasteExpeditionJSONView { analysis in
                pendingAnalysis = analysis
            }
        }
        .sheet(item: $pendingAnalysis) { analysis in
            ExpeditionImportPreviewView(
                analysis: analysis,
                matchingPacks: packs.filter { $0.packID == analysis.document.packID },
                forcedReplacement: forcedReplacement,
                onImport: { replacement in
                    importPack(analysis, replacing: replacement)
                }
            )
        }
        .confirmationDialog(
            "Delete \(packPendingDeletion?.title ?? "this pack")?",
            isPresented: Binding(
                get: { packPendingDeletion != nil },
                set: { if !$0 { packPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Pack", role: .destructive) { deletePendingPack() }
            Button("Cancel", role: .cancel) { packPendingDeletion = nil }
        } message: {
            Text("Collection drinks and global drink links will be preserved.")
        }
        .alert("Expedition Packs", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private func packCard(_ pack: ExpeditionPack) -> some View {
        let summary = ExpeditionProgressSummary(pack: pack, cans: cans, associations: associations)
        return Button {
            SippedHaptics.selection()
            openPack(pack)
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: pack.packType.systemImage)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Color.monsterGreen)
                        .frame(width: 42, height: 42)
                        .background(Color.monsterGreen.opacity(0.13), in: RoundedRectangle(cornerRadius: 11))
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 7) {
                            Text(pack.title)
                                .font(.headline.weight(.bold))
                                .foregroundStyle(Color.monsterPrimaryText)
                            if pack.isActive {
                                Text("Active")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(Color.monsterOnAccent)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.monsterGreen, in: Capsule())
                            }
                        }
                        Text([pack.packType.displayName, pack.countryOrRegion].compactMap { $0 }.joined(separator: " • "))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.monsterSecondaryText)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.monsterSecondaryText)
                }
                ProgressView(value: summary.fraction).tint(.monsterGreen)
                HStack {
                    metric("Found", summary.found, .successGreen)
                    metric("Wishlisted", summary.wishlisted, .statYellow)
                    metric("Missing", summary.missing, .statRed)
                }
            }
            .padding(16)
            .sippedGlassCardStyle(cornerRadius: 18)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(pack.isActive ? "Deactivate" : "Make Active", systemImage: pack.isActive ? "pause.circle" : "flag.fill") {
                setActive(pack.isActive ? nil : pack)
            }
            Button("Replace from JSON", systemImage: "arrow.triangle.2.circlepath") {
                forcedReplacement = pack
                showingFileImporter = true
            }
            Button("Delete Pack", systemImage: "trash", role: .destructive) {
                packPendingDeletion = pack
            }
        }
    }

    private func metric(_ title: String, _ value: Int, _ colour: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(value)").font(.headline.monospacedDigit().weight(.bold)).foregroundStyle(colour)
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(Color.monsterSecondaryText)
        }
        .frame(maxWidth: .infinity)
    }

    private func handleFileImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let accessGranted = url.startAccessingSecurityScopedResource()
            defer { if accessGranted { url.stopAccessingSecurityScopedResource() } }
            do {
                let analysis = try ExpeditionPackParser.analyze(at: url)
                if let forcedReplacement, forcedReplacement.packID != analysis.document.packID {
                    message = "Replacement JSON must use packID '\(forcedReplacement.packID)'."
                } else {
                    pendingAnalysis = analysis
                }
            } catch {
                message = error.localizedDescription
            }
        case .failure(let error):
            message = error.localizedDescription
        }
    }

    private func importPack(_ analysis: ExpeditionImportAnalysis, replacing pack: ExpeditionPack?) {
        do {
            let imported = try ExpeditionStore.importPack(analysis, replacing: pack, context: modelContext)
            try ExpeditionStore.saveAutomaticMatches(
                for: imported.items,
                cans: cans,
                associations: associations,
                context: modelContext
            )
            pendingAnalysis = nil
            forcedReplacement = nil
            message = pack == nil ? "Expedition pack imported." : "Expedition pack replaced."
        } catch {
            message = error.localizedDescription
        }
    }

    private func setActive(_ pack: ExpeditionPack?) {
        do {
            try ExpeditionStore.setActive(pack, among: packs, context: modelContext)
        } catch {
            message = error.localizedDescription
        }
    }

    private func deletePendingPack() {
        guard let packPendingDeletion else { return }
        modelContext.delete(packPendingDeletion)
        do {
            try modelContext.save()
            self.packPendingDeletion = nil
        } catch {
            message = error.localizedDescription
        }
    }
}

private struct ExpeditionImportPreviewView: View {
    @Environment(\.dismiss) private var dismiss
    let analysis: ExpeditionImportAnalysis
    let matchingPacks: [ExpeditionPack]
    let forcedReplacement: ExpeditionPack?
    let onImport: (ExpeditionPack?) -> Void
    @State private var selectedReplacementID: UUID?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(analysis.document.title).font(.title2.weight(.bold))
                        Text("\(analysis.document.packType.displayName) • \(analysis.document.items.count) drinks")
                            .foregroundStyle(Color.monsterSecondaryText)
                        Text("Updated \(analysis.document.lastUpdated)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.monsterSecondaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .sippedGlassCardStyle(cornerRadius: 16)

                    if !analysis.warnings.isEmpty {
                        validationCard(title: "Warnings", messages: analysis.warnings, colour: .statOrange)
                    }

                    if !matchingPacks.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Existing Pack").font(.headline)
                            Picker("Replace", selection: $selectedReplacementID) {
                                ForEach(matchingPacks) { pack in
                                    Text(pack.title + (pack.isActive ? " (Active)" : "")).tag(Optional(pack.instanceID))
                                }
                            }
                            .pickerStyle(.menu)
                            Text("Replace keeps the selected pack's active state. Keep Both creates another local copy.")
                                .font(.caption)
                                .foregroundStyle(Color.monsterSecondaryText)
                        }
                        .padding(16)
                        .sippedCardStyle(cornerRadius: 16)
                    }
                }
                .padding()
            }
            .sippedScreenBackground()
            .navigationTitle("Import Preview")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItemGroup(placement: .confirmationAction) {
                    if matchingPacks.isEmpty {
                        Button("Import") { onImport(nil); dismiss() }
                    } else {
                        Menu {
                            Button("Replace Existing") {
                                onImport(selectedReplacement)
                                dismiss()
                            }
                            Button("Keep Both") { onImport(nil); dismiss() }
                        } label: {
                            Text("Save")
                        }
                    }
                }
            }
            .onAppear {
                selectedReplacementID = forcedReplacement?.instanceID
                    ?? matchingPacks.first(where: \ExpeditionPack.isActive)?.instanceID
                    ?? matchingPacks.max(by: { $0.importedAt < $1.importedAt })?.instanceID
            }
        }
    }

    private var selectedReplacement: ExpeditionPack? {
        matchingPacks.first { $0.instanceID == selectedReplacementID }
    }

    private func validationCard(title: String, messages: [String], colour: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: "exclamationmark.triangle.fill").font(.headline).foregroundStyle(colour)
            ForEach(messages, id: \.self) { Text("• \($0)").font(.footnote).foregroundStyle(Color.monsterSecondaryText) }
        }
        .padding(16)
        .background(colour.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct PasteExpeditionJSONView: View {
    @Environment(\.dismiss) private var dismiss
    let onAnalysis: (ExpeditionImportAnalysis) -> Void
    @State private var json = ""
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("Paste a complete schemaVersion 1 expedition pack.")
                    .font(.subheadline)
                    .foregroundStyle(Color.monsterSecondaryText)
                TextEditor(text: $json)
                    .font(.body.monospaced())
                    .padding(10)
                    .scrollContentBackground(.hidden)
                    .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 14))
                if let errorMessage {
                    Text(errorMessage).font(.footnote).foregroundStyle(Color.statRed)
                }
            }
            .padding()
            .sippedScreenBackground()
            .navigationTitle("Paste JSON")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Preview") { preview() }.disabled(json.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func preview() {
        do {
            let analysis = try ExpeditionPackParser.analyze(data: Data(json.utf8))
            onAnalysis(analysis)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private enum ExpeditionDetailFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case missing = "Missing"
    case found = "Found"
    case wishlisted = "Wishlisted"
    case highPriority = "High Priority"
    var id: String { rawValue }
}

private struct ExpeditionDisplayRow: Identifiable {
    let item: ExpeditionItem
    let match: ExpeditionMatchResult
    let can: Can?
    var id: UUID { item.storageID }
}

struct ExpeditionPackDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var cans: [Can]
    @Query private var associations: [GlobalDrinkAssociation]
    let pack: ExpeditionPack
    let openCan: (Can) -> Void
    let openLinks: () -> Void

    @State private var filter: ExpeditionDetailFilter = .all
    @State private var linkItem: ExpeditionItem?
    @State private var addRequest: ExpeditionAddRequest?
    @State private var message: String?

    private var rows: [ExpeditionDisplayRow] {
        let mapped = pack.items.map { item in
            let match = ExpeditionStore.match(item: item, cans: cans, associations: associations)
            return ExpeditionDisplayRow(
                item: item,
                match: match,
                can: match.drinkBackupID.flatMap { id in cans.first { $0.backupID == id } }
            )
        }
        let filtered = mapped.filter { row in
            switch filter {
            case .all: true
            case .missing: row.match.state == .missing
            case .found: row.match.state == .found
            case .wishlisted: row.match.state == .wishlisted
            case .highPriority: row.item.priority >= 4
            }
        }
        return ExpeditionMatchingEngine.sorted(
            filtered,
            state: { $0.match.state },
            priority: { $0.item.priority },
            originalOrder: { $0.item.originalOrder }
        )
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                header
                filterBar
                ForEach(rows) { row in itemCard(row) }
            }
            .padding()
        }
        .sippedScreenBackground()
        .navigationTitle(pack.title)
        .sippedInlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: openLinks) { Label("Manage Links", systemImage: "link")
                        // The expedition toolbar action should read as app chrome, not a default black system button.
                        .foregroundStyle(Color.monsterGreen)
                }
            }
        }
        .task {
            try? ExpeditionStore.saveAutomaticMatches(
                for: pack.items,
                cans: cans,
                associations: associations,
                context: modelContext
            )
        }
        .sheet(item: $linkItem) { item in
            DrinkLinkPicker(
                globalDrinkKey: item.globalDrinkKey,
                currentCan: ExpeditionStore.linkedCan(for: item, cans: cans, associations: associations),
                onSelect: { can in setLink(item, can) }
            )
        }
        .sheet(item: $addRequest) { request in
            CanFormView(
                draft: CanFormDraft(name: request.prefilledName, status: request.status),
                onSaveCompletion: { can in setLink(request.item, can) }
            )
        }
        .alert("Expedition", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
    }

    private var header: some View {
        let summary = ExpeditionProgressSummary(pack: pack, cans: cans, associations: associations)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(pack.packType.displayName, systemImage: pack.packType.systemImage)
                    .font(.headline).foregroundStyle(Color.monsterGreen)
                Spacer()
                Text("\(summary.found)/\(summary.total)").font(.title3.monospacedDigit().weight(.bold))
            }
            if let geography = pack.countryOrRegion { Text(geography).font(.subheadline.weight(.semibold)) }
            ProgressView(value: summary.fraction).tint(.monsterGreen)
            Text("\(summary.missing) missing • \(summary.wishlisted) wishlisted • updated \(pack.lastUpdated.formatted(date: .abbreviated, time: .omitted))")
                .font(.caption).foregroundStyle(Color.monsterSecondaryText)
            if !pack.sourceNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(pack.sourceNotes).font(.footnote).foregroundStyle(Color.monsterSecondaryText)
            }
        }
        .padding(16)
        .sippedGlassCardStyle(cornerRadius: 18)
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ExpeditionDetailFilter.allCases) { option in
                    Button(option.rawValue) { filter = option }
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .foregroundStyle(filter == option ? Color.monsterOnAccent : Color.monsterPrimaryText)
                        .background(filter == option ? Color.monsterGreen : Color.monsterCardElevated, in: Capsule())
                }
            }
        }
    }

    private func itemCard(_ row: ExpeditionDisplayRow) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                if let can = row.can { openCan(can) }
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: stateImage(row.match.state))
                        .foregroundStyle(stateColour(row.match.state))
                        .font(.title3.weight(.bold))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.item.canonicalName).font(.headline.weight(.bold)).foregroundStyle(Color.monsterPrimaryText)
                        Text(row.item.brand).font(.caption.weight(.semibold)).foregroundStyle(Color.monsterSecondaryText)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(row.match.state.displayName).font(.caption.weight(.bold)).foregroundStyle(stateColour(row.match.state))
                        Text("Priority \(row.item.priority)").font(.caption2.weight(.semibold)).foregroundStyle(Color.monsterSecondaryText)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(row.can == nil)

            HStack(spacing: 8) {
                Label(row.item.availability, systemImage: "calendar")
                Label(row.item.rarity, systemImage: "sparkles")
            }
            .font(.caption).foregroundStyle(Color.monsterSecondaryText)

            if !row.item.bestStores.isEmpty {
                Label(row.item.bestStores.joined(separator: ", "), systemImage: "storefront")
                    .font(.caption).foregroundStyle(Color.monsterSecondaryText)
            }
            if !row.item.itemNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(row.item.itemNotes).font(.footnote).foregroundStyle(Color.monsterSecondaryText)
            }

            if row.can == nil {
                Menu("Add or Link") {
                    Button("Add to Collection", systemImage: "checkmark.seal.fill") { addRequest = .init(item: row.item, status: .drank) }
                    Button("Add as Bought", systemImage: "cart.fill") { addRequest = .init(item: row.item, status: .bought) }
                    Button("Add to Wishlist", systemImage: "star.fill") { addRequest = .init(item: row.item, status: .wishlist) }
                    Divider()
                    Button("Link to Existing Drink", systemImage: "link") { linkItem = row.item }
                    Button("Rerun Automatic Matching", systemImage: "arrow.clockwise") { rerun(row.item) }
                }
                .sippedSecondaryAction()
            } else {
                Menu("Manage Link") {
                    if let can = row.can { Button("View \(can.name)", systemImage: "arrow.right.circle") { openCan(can) } }
                    Button("Change Linked Drink", systemImage: "link.badge.plus") { linkItem = row.item }
                    Button("Remove Association", systemImage: "link.badge.minus", role: .destructive) { removeLink(row.item) }
                    Button("Rerun Automatic Matching", systemImage: "arrow.clockwise") { rerun(row.item) }
                }
                .sippedSecondaryAction()
            }
        }
        .padding(16)
        .sippedGlassCardStyle(cornerRadius: 18)
    }

    private func setLink(_ item: ExpeditionItem, _ can: Can) {
        do {
            try ExpeditionStore.link(globalDrinkKey: item.globalDrinkKey, to: can, source: .manual, associations: associations, context: modelContext)
            linkItem = nil
        } catch { message = error.localizedDescription }
    }

    private func removeLink(_ item: ExpeditionItem) {
        do { try ExpeditionStore.remove(globalDrinkKey: item.globalDrinkKey, associations: associations, context: modelContext) }
        catch { message = error.localizedDescription }
    }

    private func rerun(_ item: ExpeditionItem) {
        do {
            let result = try ExpeditionStore.rerunAutomaticMatch(for: item, cans: cans, associations: associations, context: modelContext)
            message = result.drinkBackupID == nil ? "No unique automatic match was found." : "Automatic match updated."
        } catch { message = error.localizedDescription }
    }
}

private struct ExpeditionAddRequest: Identifiable {
    let id = UUID()
    let item: ExpeditionItem
    let status: CanStatus
    var prefilledName: String {
        let canonical = item.canonicalName.trimmingCharacters(in: .whitespacesAndNewlines)
        let brand = item.brand.trimmingCharacters(in: .whitespacesAndNewlines)
        return ExpeditionMatchingEngine.normalizedName(canonical).hasPrefix(ExpeditionMatchingEngine.normalizedName(brand))
            ? canonical
            : "\(brand) \(canonical)"
    }
}

private struct DrinkLinkPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Can.name) private var cans: [Can]
    let globalDrinkKey: String
    let currentCan: Can?
    let onSelect: (Can) -> Void
    @State private var searchText = ""

    private var visibleCans: [Can] {
        guard !searchText.isEmpty else { return cans }
        return cans.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        NavigationStack {
            List(visibleCans) { can in
                Button {
                    onSelect(can)
                    dismiss()
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(can.name).foregroundStyle(Color.monsterPrimaryText)
                            Text(can.status.rawValue).font(.caption).foregroundStyle(can.status.tint)
                        }
                        Spacer()
                        if can.backupID == currentCan?.backupID { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.monsterGreen) }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search collection")
            .navigationTitle("Link Drink")
            .sippedInlineNavigationTitle()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

struct GlobalDrinkLinksView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \GlobalDrinkAssociation.globalDrinkKey) private var associations: [GlobalDrinkAssociation]
    @Query private var cans: [Can]
    @Query private var items: [ExpeditionItem]
    @State private var editingAssociation: GlobalDrinkAssociation?
    @State private var message: String?

    var body: some View {
        List {
            if associations.isEmpty {
                ContentUnavailableView("No Global Drink Links", systemImage: "link", description: Text("Unique automatic and manual matches will appear here."))
            } else {
                ForEach(associations) { association in
                    linkRow(association)
                }
            }
        }
        .navigationTitle("Global Drink Links")
        .sippedInlineNavigationTitle()
        .sheet(item: $editingAssociation) { association in
            DrinkLinkPicker(globalDrinkKey: association.globalDrinkKey, currentCan: linkedCan(association)) { can in
                update(association, can: can)
            }
        }
        .alert("Global Drink Links", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(message ?? "") }
    }

    private func linkRow(_ association: GlobalDrinkAssociation) -> some View {
        let can = linkedCan(association)
        let unresolved = association.requiresResolution || can == nil
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(association.globalDrinkKey).font(.subheadline.monospaced().weight(.semibold))
                    Text(can?.name ?? association.lastKnownDrinkName.ifEmpty("Needs a collection drink"))
                        .font(.caption).foregroundStyle(unresolved ? Color.statOrange : Color.monsterSecondaryText)
                }
                Spacer()
                Text(unresolved ? "Needs Attention" : association.source.rawValue.capitalized)
                    .font(.caption2.weight(.bold)).foregroundStyle(unresolved ? Color.statOrange : Color.successGreen)
            }
            Menu("Manage") {
                Button("Change Linked Drink", systemImage: "link.badge.plus") { editingAssociation = association }
                Button("Remove Association", systemImage: "link.badge.minus", role: .destructive) { remove(association) }
                Button("Rerun Automatic Matching", systemImage: "arrow.clockwise") { rerun(association) }
            }
            .font(.caption.weight(.semibold))
        }
        .padding(.vertical, 5)
    }

    private func linkedCan(_ association: GlobalDrinkAssociation) -> Can? {
        guard !association.requiresResolution, let id = association.targetDrinkBackupID else { return nil }
        return cans.first { $0.backupID == id }
    }

    private func update(_ association: GlobalDrinkAssociation, can: Can) {
        do {
            try ExpeditionStore.link(globalDrinkKey: association.globalDrinkKey, to: can, source: .manual, associations: associations, context: modelContext)
            editingAssociation = nil
        } catch { message = error.localizedDescription }
    }

    private func remove(_ association: GlobalDrinkAssociation) {
        do { try ExpeditionStore.remove(globalDrinkKey: association.globalDrinkKey, associations: associations, context: modelContext) }
        catch { message = error.localizedDescription }
    }

    private func rerun(_ association: GlobalDrinkAssociation) {
        guard let item = items.first(where: { $0.globalDrinkKey == association.globalDrinkKey }) else {
            message = "No imported expedition item currently uses this key."
            return
        }
        do {
            let result = try ExpeditionStore.rerunAutomaticMatch(for: item, cans: cans, associations: associations, context: modelContext)
            message = result.drinkBackupID == nil ? "No unique automatic match was found." : "Automatic match updated."
        } catch { message = error.localizedDescription }
    }
}

private func stateColour(_ state: ExpeditionItemState) -> Color {
    switch state {
    case .missing: .statRed
    case .wishlisted: .statYellow
    case .found: .successGreen
    }
}

private func stateImage(_ state: ExpeditionItemState) -> String {
    switch state {
    case .missing: "questionmark.circle.fill"
    case .wishlisted: "star.fill"
    case .found: "checkmark.seal.fill"
    }
}

private extension String {
    func ifEmpty(_ replacement: String) -> String { isEmpty ? replacement : self }
}
