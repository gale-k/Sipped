import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import Combine
import os

// Detached import workers report through an operation-scoped relay. A cancelled or superseded
// file can therefore never publish stale progress or replace the preview from a newer selection.
final class ExpeditionImportProgressRelay: ObservableObject {
    nonisolated private struct OperationBoundaryState: Sendable {
        var operationID: UUID?
        var isCancellable = false
        var cancellationRequested = false
    }

    @Published private(set) var progress: ExpeditionImportProgress?
    private var operationID: UUID?
    private let operationBoundary = OSAllocatedUnfairLock(
        initialState: OperationBoundaryState()
    )

    func begin(_ operationID: UUID, progress: ExpeditionImportProgress) {
        self.operationID = operationID
        self.progress = progress
        operationBoundary.withLock { state in
            state.operationID = operationID
            state.isCancellable = progress.isCancellable
            state.cancellationRequested = false
        }
    }

    func update(_ progress: ExpeditionImportProgress, for operationID: UUID) {
        guard self.operationID == operationID else { return }
        self.progress = progress
    }

    func finish(_ operationID: UUID) {
        guard self.operationID == operationID else { return }
        self.operationID = nil
        progress = nil
        operationBoundary.withLock { state in
            guard state.operationID == operationID else { return }
            state = OperationBoundaryState()
        }
    }

    func isCurrent(_ operationID: UUID) -> Bool {
        self.operationID == operationID
    }

    nonisolated func report(_ progress: ExpeditionImportProgress, operationID: UUID) {
        let belongsToCurrentOperation = operationBoundary.withLock { state in
            guard state.operationID == operationID else { return false }
            // The detached worker crosses its cancellation boundary synchronously here. A cancel
            // request either wins this lock and is observed before mutation, or loses and cannot
            // claim that the now-applying transaction was cancelled.
            state.isCancellable = progress.isCancellable
            return true
        }
        guard belongsToCurrentOperation else { return }
        Task { @MainActor [weak self] in
            self?.update(progress, for: operationID)
        }
    }

    nonisolated func requestCancellation() -> Bool {
        operationBoundary.withLock { state in
            guard state.operationID != nil, state.isCancellable else { return false }
            state.cancellationRequested = true
            return true
        }
    }

    nonisolated func cancellationWasRequested(for operationID: UUID) -> Bool {
        operationBoundary.withLock { state in
            state.operationID == operationID && state.cancellationRequested
        }
    }
}

// Matching uses a private context, so any other context save invalidates the values it indexed.
// The lock is read synchronously by the worker immediately before mutation and durable save.
private final class ExpeditionImportStoreChangeMonitor: @unchecked Sendable {
    private let observedSave = OSAllocatedUnfairLock(initialState: false)
    private let notificationCenter: NotificationCenter
    private var observer: NSObjectProtocol?

    init(notificationCenter: NotificationCenter = .default) {
        self.notificationCenter = notificationCenter
        observer = notificationCenter.addObserver(
            forName: ModelContext.didSave,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.observedSave.withLock { $0 = true }
        }
    }

    nonisolated var hasObservedSave: Bool {
        observedSave.withLock { $0 }
    }

    deinit {
        if let observer {
            notificationCenter.removeObserver(observer)
        }
    }
}

private struct ExpeditionImportProgressOverlay: View {
    let progress: ExpeditionImportProgress
    let cancel: () -> Void

    private var title: String {
        switch progress.phase {
        case .readingFile: "Reading expedition file…"
        case .parsing: "Parsing expedition pack…"
        case .validating: "Validating expedition pack…"
        case .matching: "Matching collection drinks…"
        case .applying: "Applying expedition import…"
        case .saving: "Saving expedition import…"
        }
    }

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.black.opacity(0.24))
                .ignoresSafeArea()
            VStack(spacing: 14) {
                ProgressView(
                    value: Double(progress.completed),
                    total: Double(max(progress.total, 1))
                )
                .sippedThemeTint()
                Text(title)
                    .font(.headline)
                    .foregroundStyle(SippedThemeColor.primaryText)
                    .multilineTextAlignment(.center)
                if progress.isCancellable {
                    Button("Cancel", role: .cancel, action: cancel)
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("expedition.import.progress.cancel")
                } else {
                    Text("This final save cannot be cancelled safely.")
                        .font(.caption)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: 320)
            .padding(22)
            .sippedGlassCardStyle(cornerRadius: 18)
            .padding()
        }
        .accessibilityIdentifier("expedition.import.progress")
    }
}

struct ExpeditionProgressSummary {
    let found: Int
    let wishlisted: Int
    let missing: Int

    var total: Int { found + wishlisted + missing }
    var fraction: Double { total == 0 ? 0 : Double(found) / Double(total) }

    func presented(wishlistFeaturesEnabled: Bool) -> ExpeditionProgressSummary {
        // A wishlist match behaves like a missing item only in presentation while the feature is
        // hidden. The original match and association remain untouched for instant restoration.
        ExpeditionProgressSummary(
            found: found,
            wishlisted: WishlistFeatureVisibility.expeditionWishlistedCount(
                wishlisted,
                isEnabled: wishlistFeaturesEnabled
            ),
            missing: WishlistFeatureVisibility.expeditionMissingCount(
                missing: missing,
                wishlisted: wishlisted,
                isEnabled: wishlistFeaturesEnabled
            )
        )
    }

    private init(found: Int, wishlisted: Int, missing: Int) {
        self.found = found
        self.wishlisted = wishlisted
        self.missing = missing
    }

    @MainActor
    init(pack: ExpeditionPack, cans: [Can], associations: [GlobalDrinkAssociation]) {
        self.init(
            pack: pack,
            matchingIndex: ExpeditionStore.MatchingIndex(
                cans: cans,
                associations: associations
            )
        )
    }

    @MainActor
    init(pack: ExpeditionPack, matchingIndex: ExpeditionStore.MatchingIndex) {
        var found = 0
        var wishlisted = 0
        var missing = 0
        for item in pack.items {
            switch matchingIndex.match(item: item).state {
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
    @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
    let pack: ExpeditionPack
    let cans: [Can]
    let associations: [GlobalDrinkAssociation]
    var preparedSummary: ExpeditionProgressSummary? = nil
    @AppStorage(ExpeditionHomeBasePreference.storageKey) private var homeBaseIdentifier = ""

    var body: some View {
        let summary = (preparedSummary ?? ExpeditionProgressSummary(
            pack: pack,
            cans: cans,
            associations: associations
        )).presented(wishlistFeaturesEnabled: wishlistFeaturesEnabled)
        let presentation = ExpeditionPresentationFormatter.presentation(
            packType: pack.packType,
            geography: pack.countryOrRegion,
            homeIdentifier: homeBaseIdentifier,
            missing: summary.missing,
            wishlisted: summary.wishlisted,
            wishlistFeaturesEnabled: wishlistFeaturesEnabled
        )
        let previewTitle = presentation.relationship == .exactHome ? "Home Base" : "Active Expedition"
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                ExpeditionPackIcon(pack: pack)
                VStack(alignment: .leading, spacing: 2) {
                    Text(previewTitle)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                    Text(pack.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(SippedThemeColor.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Text("\(summary.found)/\(summary.total)")
                    .font(.subheadline.monospacedDigit().weight(.bold))
                    .foregroundStyle(SippedThemeColor.accentText)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(SippedThemeColor.secondaryText)
            }
            ProgressView(value: summary.fraction)
                .sippedThemeTint()
            Text(presentation.progressText)
                .font(.caption.weight(.semibold))
                .foregroundStyle(SippedThemeColor.secondaryText)
            if !presentation.contextText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(presentation.contextText)
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .sippedGlassCardStyle(cornerRadius: 16)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(previewTitle), \(pack.title), \(summary.found) of \(summary.total) found")
    }
}

struct ExpeditionPacksView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
    @Query(sort: \ExpeditionPack.importedAt, order: .reverse) private var packs: [ExpeditionPack]
    @Query private var cans: [Can]
    @Query private var associations: [GlobalDrinkAssociation]
    @AppStorage(ExpeditionHomeBasePreference.storageKey) private var homeBaseIdentifier = ""

    let brandID: BrandID
    let openPack: (ExpeditionPack) -> Void
    let openLinks: () -> Void

    @State private var showingFileImporter = false
    @State private var showingPasteImporter = false
    @State private var pendingImport: PreparedExpeditionImport?
    @State private var forcedReplacement: ExpeditionPack?
    @State private var iconEditingPack: ExpeditionPack?
    @State private var packPendingDeletion: ExpeditionPack?
    @State private var message: String?
    @State private var importTask: Task<Void, Never>?
    @StateObject private var importProgressRelay = ExpeditionImportProgressRelay()

    private var brandPacks: [ExpeditionPack] {
        ExpeditionStore.packs(for: brandID, among: packs)
    }

    private var brandName: String {
        brandPreferencesController.document.displayName(for: brandID)
    }

    private var orderedPacks: [ExpeditionPack] {
        // The deterministic per-brand active expedition remains first even if a malformed legacy
        // store still contains duplicate raw active flags.
        let activePack = ExpeditionStore.activePack(for: brandID, among: packs)
        return brandPacks.sorted { left, right in
            let leftIsActive = left === activePack
            let rightIsActive = right === activePack
            if leftIsActive != rightIsActive { return leftIsActive }
            return left.importedAt > right.importedAt
        }
    }

    var body: some View {
        // All pack cards share this owner-scoped projection for the current render, so adding a
        // second pack does not rebuild or rescan the complete Can/association graph.
        let matchingIndex = ExpeditionStore.MatchingIndex(
            cans: cans,
            associations: associations
        )
        ScrollView {
            LazyVStack(spacing: 14) {
                // Keep the navigation title short while preserving the selected-brand context in the screen itself.
                Text(brandName)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(SippedThemeColor.primaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                if brandPacks.isEmpty {
                    ContentUnavailableView(
                        "No \(brandName) Expedition Packs",
                        systemImage: "map.fill",
                        description: Text("Import a \(brandName) JSON checklist to start exploring.")
                    )
                    .padding(.top, 70)
                } else {
                    ForEach(orderedPacks) { pack in
                        packCard(pack, matchingIndex: matchingIndex)
                    }
                }
            }
            .padding()
        }
        .sippedScreenBackground()
        .navigationTitle("Expeditions")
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
                    .accessibilityIdentifier("expedition.import.file")
                    Button("Paste Raw JSON", systemImage: "doc.on.clipboard") {
                        forcedReplacement = nil
                        showingPasteImporter = true
                    }
                    .accessibilityIdentifier("expedition.import.paste")
                } label: {
                    Label("Import Pack", systemImage: "plus")
                }
                .accessibilityIdentifier("expedition.import.menu")
            }
        }
        .fileImporter(isPresented: $showingFileImporter, allowedContentTypes: [.json]) { result in
            handleFileImport(result)
        }
        .sheet(isPresented: $showingPasteImporter) {
            PasteExpeditionJSONView { json in
                showingPasteImporter = false
                startPastedAnalysis(json)
            }
        }
        .sheet(item: $pendingImport) { pendingImport in
            ExpeditionImportPreviewView(
                analysis: pendingImport.analysis,
                assignment: pendingImport.assignment,
                matchingPacks: brandPacks.filter {
                    $0.packID == pendingImport.analysis.document.packID
                },
                forcedReplacement: forcedReplacement,
                progress: importProgressRelay.progress,
                onCancelOperation: cancelImportOperation,
                onImport: { replacement in
                    importPack(pendingImport, replacing: replacement)
                }
            )
        }
        .sheet(item: $iconEditingPack) { pack in
            ExpeditionPackIconEditor(pack: pack)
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
        .overlay {
            // Commit progress is rendered by the presented preview itself so it remains visible
            // above the sheet. Analysis progress belongs to this owning screen.
            if pendingImport == nil, let progress = importProgressRelay.progress {
                ExpeditionImportProgressOverlay(
                    progress: progress,
                    cancel: cancelImportOperation
                )
            }
        }
    }

    private func packCard(
        _ pack: ExpeditionPack,
        matchingIndex: ExpeditionStore.MatchingIndex
    ) -> some View {
        let isActive = ExpeditionStore.activePack(for: brandID, among: packs) === pack
        let summary = ExpeditionProgressSummary(
            pack: pack,
            matchingIndex: matchingIndex
        ).presented(wishlistFeaturesEnabled: wishlistFeaturesEnabled)
        let presentation = ExpeditionPresentationFormatter.presentation(
            packType: pack.packType,
            geography: pack.countryOrRegion,
            homeIdentifier: homeBaseIdentifier,
            missing: summary.missing,
            wishlisted: summary.wishlisted,
            wishlistFeaturesEnabled: wishlistFeaturesEnabled
        )
        return VStack(alignment: .leading, spacing: 12) {
            Button {
                SippedHaptics.selection()
                openPack(pack)
            } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    ExpeditionPackIcon(pack: pack, font: .title3.weight(.bold))
                        .frame(minWidth: 42, minHeight: 42)
                        .background(SippedThemeColor.accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 11))
                    VStack(alignment: .leading, spacing: 4) {
                        VStack(alignment: .leading, spacing: 7) {
                            Text(pack.title)
                                .font(.headline.weight(.bold))
                                .foregroundStyle(SippedThemeColor.primaryText)
                                .fixedSize(horizontal: false, vertical: true)
                            if isActive {
                                Text("Active")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(SippedThemeColor.onAccent)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(SippedThemeColor.accent, in: Capsule())
                            }
                        }
                        Text([pack.packType.displayName, pack.countryOrRegion].compactMap { $0 }.joined(separator: " • "))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(SippedThemeColor.secondaryText)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }
                ProgressView(value: summary.fraction).sippedThemeTint()
                Text(presentation.availabilityText)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                ViewThatFits(in: .horizontal) {
                    HStack { packMetrics(summary) }
                    VStack(spacing: 8) { packMetrics(summary) }
                }
            }
            }
            .buttonStyle(.plain)

            Button {
                SippedHaptics.selection()
                setActive(isActive ? nil : pack)
            } label: {
                Label(
                    isActive ? "Active Expedition — Tap to Deactivate" : "Set as Active Expedition",
                    systemImage: isActive ? "checkmark.circle.fill" : "flag.fill"
                )
                .font(.subheadline.weight(.bold))
                .foregroundStyle(isActive ? SippedThemeColor.onAccent : SippedThemeColor.accentText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(
                    isActive ? SippedThemeColor.accent : SippedThemeColor.accent.opacity(0.13),
                    in: RoundedRectangle(cornerRadius: 11)
                )
            }
            .buttonStyle(.plain)
            .accessibilityHint(isActive ? "Stops showing this expedition on the Collection tab." : "Pins this expedition and shows its progress on the Collection tab.")
        }
        .padding(16)
        .sippedGlassCardStyle(cornerRadius: 18)
        .contextMenu {
            Button("Customise Icon", systemImage: "face.smiling") {
                iconEditingPack = pack
            }
            if pack.customIcon != nil {
                Button("Use Automatic Icon", systemImage: "arrow.uturn.backward") {
                    clearCustomIcon(for: pack)
                }
            }
            Button(isActive ? "Deactivate" : "Make Active", systemImage: isActive ? "pause.circle" : "flag.fill") {
                setActive(isActive ? nil : pack)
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

    private func metric(
        _ title: String,
        _ value: Int,
        _ colour: SippedThemeColor.Role
    ) -> some View {
        VStack(spacing: 2) {
            Text("\(value)")
                .font(.headline.monospacedDigit().weight(.bold))
                .foregroundStyle(SippedThemeColor.text(for: colour))
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(SippedThemeColor.secondaryText)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func packMetrics(_ summary: ExpeditionProgressSummary) -> some View {
        metric("Found", summary.found, .success)
        if wishlistFeaturesEnabled {
            metric("Wishlisted", summary.wishlisted, .rating)
        }
        metric("Missing", summary.missing, .danger)
    }

    private func clearCustomIcon(for pack: ExpeditionPack) {
        do {
            pack.customIcon = nil
            try modelContext.saveWithRollback()
        } catch {
            message = error.localizedDescription
        }
    }

    private func handleFileImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            startFileAnalysis(at: url)
        case .failure(let error):
            message = error.localizedDescription
        }
    }

    private func startFileAnalysis(at url: URL) {
        importTask?.cancel()
        let operationID = UUID()
        let ownerBrandID = brandID
        let expectedReplacementPackID = forcedReplacement?.packID
        let container = modelContext.container
        let accessGranted = url.startAccessingSecurityScopedResource()
        importProgressRelay.begin(
            operationID,
            progress: ExpeditionImportProgress(phase: .readingFile, completed: 0, total: 1)
        )
        let progressRelay = importProgressRelay
        importTask = Task {
            defer {
                if accessGranted { url.stopAccessingSecurityScopedResource() }
            }
            do {
                let prepared = try await ExpeditionStore.prepareImportInBackground(
                    at: url,
                    ownerBrandID: ownerBrandID,
                    container: container,
                    progress: { progress in
                        progressRelay.report(progress, operationID: operationID)
                    }
                )
                guard importProgressRelay.isCurrent(operationID) else { return }
                if let expectedReplacementPackID,
                   expectedReplacementPackID != prepared.analysis.document.packID {
                    message = "Replacement JSON must use packID '\(expectedReplacementPackID)'."
                } else {
                    pendingImport = prepared
                }
                importProgressRelay.finish(operationID)
                importTask = nil
            } catch is CancellationError {
                finishCancelledOperation(operationID)
            } catch {
                finishFailedOperation(operationID, error: error)
            }
        }
    }

    private func startPastedAnalysis(_ json: String) {
        importTask?.cancel()
        let operationID = UUID()
        let ownerBrandID = brandID
        let expectedReplacementPackID = forcedReplacement?.packID
        let container = modelContext.container
        importProgressRelay.begin(
            operationID,
            progress: ExpeditionImportProgress(phase: .parsing, completed: 0, total: 1)
        )
        let progressRelay = importProgressRelay
        importTask = Task {
            do {
                let prepared = try await ExpeditionStore.prepareImportInBackground(
                    json: json,
                    ownerBrandID: ownerBrandID,
                    container: container,
                    progress: { progress in
                        progressRelay.report(progress, operationID: operationID)
                    }
                )
                guard importProgressRelay.isCurrent(operationID) else { return }
                if let expectedReplacementPackID,
                   expectedReplacementPackID != prepared.analysis.document.packID {
                    message = "Replacement JSON must use packID '\(expectedReplacementPackID)'."
                } else {
                    pendingImport = prepared
                }
                importProgressRelay.finish(operationID)
                importTask = nil
            } catch is CancellationError {
                finishCancelledOperation(operationID)
            } catch {
                finishFailedOperation(operationID, error: error)
            }
        }
    }

    private func importPack(
        _ pendingImport: PreparedExpeditionImport,
        replacing pack: ExpeditionPack?
    ) {
        importTask?.cancel()
        let operationID = UUID()
        let replacementPackInstanceID = pack?.instanceID
        let isReplacement = replacementPackInstanceID != nil
        let container = modelContext.container
        let changeMonitor = ExpeditionImportStoreChangeMonitor()
        importProgressRelay.begin(
            operationID,
            progress: ExpeditionImportProgress(
                phase: .matching,
                completed: 0,
                total: max(pendingImport.analysis.document.items.count, 1)
            )
        )
        let progressRelay = importProgressRelay
        importTask = Task {
            do {
                let result = try await ExpeditionStore.commitImportInBackground(
                    pendingImport,
                    replacingPackInstanceID: replacementPackInstanceID,
                    container: container,
                    progress: { progress in
                        progressRelay.report(progress, operationID: operationID)
                    },
                    shouldAbort: {
                        changeMonitor.hasObservedSave
                    },
                    shouldCancel: {
                        progressRelay.cancellationWasRequested(for: operationID)
                    }
                )
                guard importProgressRelay.isCurrent(operationID) else { return }
                modelContext.processPendingChanges()
                importProgressRelay.finish(operationID)
                importTask = nil
                self.pendingImport = nil
                forcedReplacement = nil
                if result.didChangeStore {
                    message = isReplacement
                        ? "Expedition pack replaced."
                        : "Expedition pack imported."
                } else {
                    message = "This expedition pack is already up to date."
                }
            } catch is CancellationError {
                // Cancellation is observed only before the `.applying` boundary, so the preview
                // remains open and the user can retry without any partial stored state.
                finishCancelledOperation(operationID)
            } catch {
                guard importProgressRelay.isCurrent(operationID) else { return }
                importProgressRelay.finish(operationID)
                importTask = nil
                self.pendingImport = nil
                forcedReplacement = nil
                message = error.localizedDescription
            }
        }
    }

    private func cancelImportOperation() {
        guard importProgressRelay.requestCancellation() else { return }
        importTask?.cancel()
    }

    private func finishCancelledOperation(_ operationID: UUID) {
        guard importProgressRelay.isCurrent(operationID) else { return }
        importProgressRelay.finish(operationID)
        importTask = nil
    }

    private func finishFailedOperation(_ operationID: UUID, error: Error) {
        guard importProgressRelay.isCurrent(operationID) else { return }
        importProgressRelay.finish(operationID)
        importTask = nil
        message = error.localizedDescription
    }

    private func setActive(_ pack: ExpeditionPack?) {
        do {
            try ExpeditionStore.setActive(
                pack,
                for: brandID,
                among: packs,
                context: modelContext
            )
        } catch {
            message = error.localizedDescription
        }
    }

    private func deletePendingPack() {
        guard let packPendingDeletion else { return }
        modelContext.delete(packPendingDeletion)
        do {
            try modelContext.saveWithRollback()
            self.packPendingDeletion = nil
        } catch {
            message = error.localizedDescription
        }
    }
}

private struct ExpeditionImportPreviewView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
    let analysis: ExpeditionImportAnalysis
    let assignment: ExpeditionBrandAssignment
    let matchingPacks: [ExpeditionPack]
    let forcedReplacement: ExpeditionPack?
    let progress: ExpeditionImportProgress?
    let onCancelOperation: () -> Void
    let onImport: (ExpeditionPack?) -> Void
    @State private var selectedReplacementID: UUID?

    private var ownerBrandName: String {
        brandPreferencesController.document.displayName(for: assignment.ownerBrandID)
    }

    private var sourceIdentityLabel: String {
        // Compatibility metadata adds a friendly label only; the raw source ID remains visible and
        // neither the label nor an alias can select or approve the destination brand.
        let rawID = assignment.sourceBrandID.rawValue
        guard let definition = BrandRegistry.legacyCompatibility.definition(
            for: assignment.sourceBrandID
        ) else { return rawID }
        return "\(definition.displayName) (\(rawID))"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(analysis.document.title).font(.title2.weight(.bold))
                        Text("\(analysis.document.packType.displayName) • \(analysis.document.items.count) drinks")
                            .foregroundStyle(SippedThemeColor.secondaryText)
                        Text("Updated \(analysis.document.lastUpdated)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(SippedThemeColor.secondaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .sippedGlassCardStyle(cornerRadius: 16)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Pack identity: \(sourceIdentityLabel)")
                            .accessibilityIdentifier("expedition.import.preview.source")
                        Text("Import into: \(ownerBrandName)")
                            .accessibilityIdentifier("expedition.import.preview.destination")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.primaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .sippedCardStyle(cornerRadius: 16)

                    if assignment.isNewAssignment {
                        validationCard(
                            title: "New Brand Assignment",
                            messages: [
                                "This first import establishes \(assignment.sourceBrandID.rawValue) as the Expedition Pack identity for \(ownerBrandName). Future packs must use the same identity while related packs or links remain saved."
                            ],
                            colour: .warning
                        )
                        .accessibilityIdentifier("expedition.import.preview.assignment-warning")
                    }

                    if !analysis.warnings.isEmpty {
                        validationCard(title: "Warnings", messages: analysis.warnings, colour: .warning)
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
                                .foregroundStyle(SippedThemeColor.secondaryText)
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
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(progress != nil)
                }
                ToolbarItemGroup(placement: .confirmationAction) {
                    if matchingPacks.isEmpty {
                        Button("Import into \(ownerBrandName)") { onImport(nil) }
                            .disabled(progress != nil)
                            .accessibilityIdentifier("expedition.import.preview.confirm")
                    } else {
                        Menu {
                            Button("Replace Existing") {
                                onImport(selectedReplacement)
                            }
                            Button("Keep Both") { onImport(nil) }
                        } label: {
                            Text("Import into \(ownerBrandName)")
                        }
                        .disabled(progress != nil)
                        .accessibilityIdentifier("expedition.import.preview.confirm")
                    }
                }
            }
            .onAppear {
                selectedReplacementID = forcedReplacement?.instanceID
                    ?? matchingPacks.first(where: \ExpeditionPack.isActive)?.instanceID
                    ?? matchingPacks.max(by: { $0.importedAt < $1.importedAt })?.instanceID
            }
            .overlay {
                if let progress {
                    ExpeditionImportProgressOverlay(
                        progress: progress,
                        cancel: onCancelOperation
                    )
                }
            }
        }
        .interactiveDismissDisabled(progress != nil)
    }

    private var selectedReplacement: ExpeditionPack? {
        matchingPacks.first { $0.instanceID == selectedReplacementID }
    }

    private func validationCard(
        title: String,
        messages: [String],
        colour: SippedThemeColor.Role
    ) -> some View {
        let semanticColour = SippedThemeColor(colour)
        return VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(semanticColour)
            ForEach(messages, id: \.self) { Text("• \($0)").font(.footnote).foregroundStyle(SippedThemeColor.secondaryText) }
        }
        .padding(16)
        .background(semanticColour.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct PasteExpeditionJSONView: View {
    @Environment(\.dismiss) private var dismiss
    let onPreview: (String) -> Void
    @State private var json = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("Paste a complete schemaVersion 2 pack, or a proven legacy Monster version 1 pack.")
                    .font(.subheadline)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                TextEditor(text: $json)
                    .font(.body.monospaced())
                    .padding(10)
                    .scrollContentBackground(.hidden)
                    .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityIdentifier("expedition.import.paste.editor")
            }
            .padding()
            .sippedScreenBackground()
            .navigationTitle("Paste JSON")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Preview") { preview() }
                        .disabled(json.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("expedition.import.paste.preview")
                }
            }
        }
    }

    private func preview() {
        // The parent owns the detached task and progress relay; this sheet contributes only the
        // immutable source string, then dismisses so analysis progress remains visible.
        onPreview(json)
        dismiss()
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
    @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
    @Query private var cans: [Can]
    @Query private var tags: [Tag]
    @Query private var associations: [GlobalDrinkAssociation]
    @AppStorage(ExpeditionHomeBasePreference.storageKey) private var homeBaseIdentifier = ""
    let pack: ExpeditionPack
    let openCan: (Can) -> Void
    let openLinks: () -> Void

    @State private var filter: ExpeditionDetailFilter = .all
    @State private var presentedSheet: ExpeditionAssociationSheet?
    @State private var message: String?
    @State private var catalogueLoad: CollectionCatalogueLoad?

    private func rows(
        using matchingIndex: ExpeditionStore.MatchingIndex
    ) -> [ExpeditionDisplayRow] {
        let mapped = pack.items.map { item in
            let resolution = matchingIndex.resolve(item: item)
            return ExpeditionDisplayRow(
                item: item,
                match: resolution.result,
                can: resolution.can
            )
        }
        let filtered = mapped.filter { row in
            let state = presentedState(for: row)
            return switch filter {
            case .all: true
            case .missing: state == .missing
            case .found: state == .found
            case .wishlisted: state == .wishlisted
            case .highPriority: row.item.priority >= 4
            }
        }
        return ExpeditionMatchingEngine.sorted(
            filtered,
            state: { presentedState(for: $0) },
            priority: { $0.item.priority },
            originalOrder: { $0.item.originalOrder }
        )
    }

    var body: some View {
        // Rows, header counts and link actions share one immutable projection for this render.
        // This keeps navigation proportional to the number of models instead of their cross-product.
        let matchingIndex = ExpeditionStore.MatchingIndex(
            cans: cans,
            associations: associations
        )
        let visibleRows = rows(using: matchingIndex)
        ScrollView {
            LazyVStack(spacing: 14) {
                header(matchingIndex: matchingIndex)
                filterBar
                ForEach(visibleRows) { row in
                    itemCard(row, matchingIndex: matchingIndex)
                }
            }
            .padding()
        }
        .sippedScreenBackground()
        .navigationTitle(pack.title)
        .sippedInlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                HStack {
                    Button {
                        presentedSheet = .customIcon(.init())
                    } label: {
                        Label("Customise Icon", systemImage: "face.smiling")
                            .foregroundStyle(SippedThemeColor.accentText)
                    }
                    Button(action: openLinks) { Label("Manage Links", systemImage: "link")
                            // The expedition toolbar action should read as app chrome, not a default black system button.
                            .foregroundStyle(SippedThemeColor.accentText)
                    }
                }
            }
        }
        .task(id: pack.instanceID) {
            let changeMonitor = ExpeditionImportStoreChangeMonitor()
            do {
                _ = try await ExpeditionStore.saveAutomaticMatchesInBackground(
                    forPackInstanceID: pack.instanceID,
                    container: modelContext.container,
                    shouldAbort: { changeMonitor.hasObservedSave }
                )
                modelContext.processPendingChanges()
            } catch is CancellationError {
                // Leaving Pack Detail cancels planning before any private-context mutation begins.
            } catch {
                message = error.localizedDescription
            }
        }
        .task(id: pack.resolvedBrandID) {
            guard let brandID = pack.resolvedBrandID else {
                catalogueLoad = nil
                return
            }
            // Prediction eligibility is resolved from the immutable catalogue key. The item name
            // and notes are never used as an identity fallback or model input.
            catalogueLoad = await CatalogueRepository.shared.load(
                scope: .brand(brandID),
                preferences: brandPreferencesController.document
            )
        }
        .onChange(of: wishlistFeaturesEnabled, initial: true) { _, isEnabled in
            // A previously selected wishlist-only filter falls back to Missing, where those
            // preserved matches are presented while the feature is disabled.
            if !isEnabled, filter == .wishlisted {
                filter = .missing
            }
        }
        .sheet(item: $presentedSheet, onDismiss: resetPresentedSheet) { sheet in
            switch sheet {
            case .link(let request):
                DrinkLinkPicker(request: request)
            case .add(let request):
                if let brandID = request.item.resolvedBrandID ?? pack.resolvedBrandID {
                    CanFormView(
                        draft: CanFormDraft(
                            name: request.prefilledName,
                            status: request.status,
                            trackingContext: TrackingRecordContext(
                                brandID: brandID,
                                factualName: request.prefilledName,
                                aliases: request.item.aliases
                            )
                        ),
                        onSaveCompletion: { can in setLink(request.item, can) }
                    )
                } else {
                    UnsupportedAppRouteView(
                        fallbackMessage: "This legacy expedition item has no proven brand identity, so Sipped will not guess where to create its tracking record."
                    )
                }
            case .fuzzyReview(let request):
                FuzzyMatchConfirmationView(request: request)
            case .customIcon:
                ExpeditionPackIconEditor(pack: pack)
            case .prediction(let request):
                NavigationStack {
                    RatingPredictionView(
                        candidate: request.candidate,
                        records: cans.compactMap(RatingPredictionRecord.init(can:)),
                        openContributor: { contributor in
                            guard let can = cans.first(where: {
                                $0.backupID == contributor.id
                                  && $0.resolvedBrandID == contributor.brandID
                            }) else { return }
                            presentedSheet = nil
                            // Dismiss the modal before changing the owning Expedition path.
                            Task { @MainActor in
                                await Task.yield()
                                openCan(can)
                            }
                        }
                    )
                    .padding()
                    .sippedScreenBackground()
                    .navigationTitle("Predicted for you")
                    .sippedInlineNavigationTitle()
                }
            }
        }
        .alert("Expedition", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
    }

    private func header(
        matchingIndex: ExpeditionStore.MatchingIndex
    ) -> some View {
        let summary = ExpeditionProgressSummary(
            pack: pack,
            matchingIndex: matchingIndex
        ).presented(wishlistFeaturesEnabled: wishlistFeaturesEnabled)
        let presentation = ExpeditionPresentationFormatter.presentation(
            packType: pack.packType,
            geography: pack.countryOrRegion,
            homeIdentifier: homeBaseIdentifier,
            missing: summary.missing,
            wishlisted: summary.wishlisted,
            wishlistFeaturesEnabled: wishlistFeaturesEnabled
        )
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 7) {
                    ExpeditionPackIcon(pack: pack)
                    Text(pack.packType.displayName)
                }
                .font(.headline).foregroundStyle(SippedThemeColor.accentText)
                Spacer()
                Text("\(summary.found)/\(summary.total)").font(.title3.monospacedDigit().weight(.bold))
            }
            if let geography = pack.countryOrRegion { Text(geography).font(.subheadline.weight(.semibold)) }
            Text(presentation.availabilityText)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SippedThemeColor.primaryText)
                .fixedSize(horizontal: false, vertical: true)
            ProgressView(value: summary.fraction).sippedThemeTint()
            Text("\(presentation.progressText) • updated \(pack.lastUpdated.formatted(date: .abbreviated, time: .omitted))")
                .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
            Text(presentation.contextText)
                .font(.footnote)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            if !pack.sourceNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(pack.sourceNotes).font(.footnote).foregroundStyle(SippedThemeColor.secondaryText)
            }
        }
        .padding(16)
        .sippedGlassCardStyle(cornerRadius: 18)
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(visibleFilters) { option in
                    Button(option.rawValue) { filter = option }
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .foregroundStyle(filter == option ? SippedThemeColor.onAccent : SippedThemeColor.primaryText)
                        .background(filter == option ? SippedThemeColor.accent : SippedThemeColor.elevatedCard, in: Capsule())
                }
            }
        }
    }

    private func itemCard(
        _ row: ExpeditionDisplayRow,
        matchingIndex: ExpeditionStore.MatchingIndex
    ) -> some View {
        let state = presentedState(for: row)
        return VStack(alignment: .leading, spacing: 12) {
            Button {
                if let can = row.can { openCan(can) }
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: stateImage(state))
                        .foregroundStyle(SippedThemeColor(stateColour(state)))
                        .font(.title3.weight(.bold))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.item.canonicalName).font(.headline.weight(.bold)).foregroundStyle(SippedThemeColor.primaryText)
                        Text(row.item.brand).font(.caption.weight(.semibold)).foregroundStyle(SippedThemeColor.secondaryText)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(state.displayName)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(SippedThemeColor(stateColour(state)))
                        Text("Priority \(row.item.priority)").font(.caption2.weight(.semibold)).foregroundStyle(SippedThemeColor.secondaryText)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(row.can == nil)

            HStack(spacing: 8) {
                Label(homeAwareAvailability(for: row.item), systemImage: "calendar")
                Label(row.item.rarity, systemImage: "sparkles")
            }
            .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)

            if !row.item.bestStores.isEmpty {
                Label(row.item.bestStores.joined(separator: ", "), systemImage: "storefront")
                    .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
            }
            if !row.item.itemNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(row.item.itemNotes).font(.footnote).foregroundStyle(SippedThemeColor.secondaryText)
            }

            if row.can == nil {
                GlassEffectContainer {
                    Menu {
                        Button("Add to Collection", systemImage: "checkmark.seal.fill") { presentedSheet = .add(.init(item: row.item, status: .drank)) }
                        Button("Add as Bought", systemImage: "cart.fill") { presentedSheet = .add(.init(item: row.item, status: .bought)) }
                        if wishlistFeaturesEnabled {
                            Button("Add to Wishlist", systemImage: "star.fill") { presentedSheet = .add(.init(item: row.item, status: .wishlist)) }
                        }
                        Divider()
                        Button("Link to Existing Drink", systemImage: "link") {
                            presentedSheet = .link(linkRequest(for: row.item, matchingIndex: matchingIndex))
                        }
                        Button("Rerun Automatic Matching", systemImage: "arrow.clockwise") { rerun(row.item) }
                        if pack.isActive,
                           let candidate = expeditionPredictionCandidate(for: row.item) {
                            Divider()
                            Button("Predict rating", systemImage: "wand.and.stars") {
                                presentedSheet = .prediction(.init(candidate: candidate))
                            }
                        }
                    } label: {
                        ExpeditionMenuPillLabel(title: "Add or Link")
                    }
                    // The complete pill is drawn inside the label, so no outer button style can create a second drifting source.
                    .buttonStyle(.plain)
                }
            } else {
                GlassEffectContainer {
                    Menu {
                        if let can = row.can { Button("View \(can.name)", systemImage: "arrow.right.circle") { openCan(can) } }
                        Button("Change Linked Drink", systemImage: "link.badge.plus") {
                            presentedSheet = .link(linkRequest(for: row.item, matchingIndex: matchingIndex))
                        }
                        Button("Remove Association", systemImage: "link.badge.minus", role: .destructive) { removeLink(row.item) }
                        Button("Rerun Automatic Matching", systemImage: "arrow.clockwise") { rerun(row.item) }
                    } label: {
                        ExpeditionMenuPillLabel(title: "Manage Link")
                    }
                    // Keep the matched-state menu on the same single, label-owned dismissal source.
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .sippedGlassCardStyle(cornerRadius: 18)
    }

    private func expeditionPredictionCandidate(
        for item: ExpeditionItem
    ) -> RatingPredictionCandidate? {
        guard let brandID = item.resolvedBrandID ?? pack.resolvedBrandID else { return nil }
        let prefix = "\(brandID.rawValue):"
        guard item.globalDrinkKey.hasPrefix(prefix) else { return nil }
        let catalogueID = String(item.globalDrinkKey.dropFirst(prefix.count))
        guard !catalogueID.isEmpty,
              let definition = catalogueLoad?.packsByBrand[brandID]?.drinks.first(where: {
                  $0.id == catalogueID
              }) else { return nil }
        return RatingPredictionFeatures.candidate(
            key: DrinkKey(brandID: brandID, catalogueDrinkID: catalogueID),
            definition: definition,
            tags: tags
        )
    }

    private func setLink(_ item: ExpeditionItem, _ can: Can) {
        guard let ownerBrandID = item.resolvedBrandID ?? pack.resolvedBrandID else {
            message = "This legacy expedition item has no proven local owner."
            return
        }
        do {
            // The global key proves portable source identity; the stored owner scopes the target Can.
            try ExpeditionStore.link(
                globalDrinkKey: item.globalDrinkKey,
                ownerBrandID: ownerBrandID,
                to: can,
                source: .manual,
                associations: associations,
                context: modelContext
            )
        } catch { message = error.localizedDescription }
    }

    private var visibleFilters: [ExpeditionDetailFilter] {
        wishlistFeaturesEnabled
            ? ExpeditionDetailFilter.allCases
            : ExpeditionDetailFilter.allCases.filter { $0 != .wishlisted }
    }

    private func presentedState(for row: ExpeditionDisplayRow) -> ExpeditionItemState {
        WishlistFeatureVisibility.expeditionState(
            row.match.state,
            isEnabled: wishlistFeaturesEnabled
        )
    }

    private func homeAwareAvailability(for item: ExpeditionItem) -> String {
        let presentation = ExpeditionPresentationFormatter.presentation(
            packType: pack.packType,
            geography: pack.countryOrRegion,
            homeIdentifier: homeBaseIdentifier,
            missing: 0,
            wishlisted: 0
        )
        // The source availability remains visible; home context is appended without inventing acquisition history.
        return "\(item.availability) • \(presentation.availabilityText)"
    }

    private func linkRequest(
        for item: ExpeditionItem,
        matchingIndex: ExpeditionStore.MatchingIndex
    ) -> ExpeditionLinkRequest {
        ExpeditionLinkRequest(
            ownerBrandID: item.resolvedBrandID ?? pack.resolvedBrandID,
            globalDrinkKey: item.globalDrinkKey,
            currentDrinkBackupID: matchingIndex.linkedCan(for: item)?.backupID
        )
    }

    private func removeLink(_ item: ExpeditionItem) {
        guard let ownerBrandID = item.resolvedBrandID ?? pack.resolvedBrandID else {
            message = "This legacy expedition item has no proven local owner."
            return
        }
        do {
            try ExpeditionStore.remove(
                globalDrinkKey: item.globalDrinkKey,
                ownerBrandID: ownerBrandID,
                associations: associations,
                context: modelContext
            )
        }
        catch { message = error.localizedDescription }
    }

    private func rerun(_ item: ExpeditionItem) {
        guard let brandID = item.resolvedBrandID ?? pack.resolvedBrandID else {
            message = "This legacy expedition item has no proven brand identity."
            return
        }
        guard let candidate = ExpeditionStore.fuzzyCandidate(for: item, cans: cans) else {
            message = "No similar collection drink was found."
            return
        }
        presentedSheet = .fuzzyReview(.init(
            item: item,
            candidate: candidate,
            ownerBrandID: brandID
        ))
    }

    private func resetPresentedSheet() {
        // Interactive dismissal must clear the route so the same fuzzy search can be opened again immediately.
        presentedSheet = nil
    }
}

private struct ExpeditionMenuPillLabel: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(SippedThemeColor.primaryText)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .frame(minHeight: 44)
            .background(SippedThemeColor.elevatedCard.opacity(0.86), in: Capsule())
            .overlay(Capsule().stroke(SippedThemeColor.strongSurfaceStroke, lineWidth: 1.25))
            .contentShape(Capsule())
            .sippedThemeResponsive()
            // Apply identity glass once, after every visual modifier, so text and capsule share one scrolling anchor.
            .glassEffect(.identity)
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

private struct ExpeditionLinkRequest: Identifiable {
    let id = UUID()
    let ownerBrandID: BrandID?
    let globalDrinkKey: String
    let currentDrinkBackupID: UUID?
}

private struct ExpeditionFuzzyReviewRequest: Identifiable {
    let id = UUID()
    let globalDrinkKey: String
    let expeditionDrinkName: String
    let candidateDrinkBackupID: UUID
    let candidateDrinkName: String
    let similarityScore: Double
    let ownerBrandID: BrandID

    init(item: ExpeditionItem, candidate: ExpeditionFuzzyMatchCandidate, ownerBrandID: BrandID) {
        globalDrinkKey = item.globalDrinkKey
        let canonical = item.canonicalName.trimmingCharacters(in: .whitespacesAndNewlines)
        let brand = item.brand.trimmingCharacters(in: .whitespacesAndNewlines)
        expeditionDrinkName = ExpeditionMatchingEngine.normalizedName(canonical).hasPrefix(ExpeditionMatchingEngine.normalizedName(brand))
            ? canonical
            : "\(brand) \(canonical)"
        candidateDrinkBackupID = candidate.drinkBackupID
        candidateDrinkName = candidate.drinkName
        similarityScore = candidate.score
        self.ownerBrandID = ownerBrandID
    }

    init(
        ownerBrandID: BrandID,
        globalDrinkKey: String,
        expeditionDrinkName: String,
        candidate: ExpeditionFuzzyMatchCandidate
    ) {
        self.ownerBrandID = ownerBrandID
        self.globalDrinkKey = globalDrinkKey
        self.expeditionDrinkName = expeditionDrinkName
        candidateDrinkBackupID = candidate.drinkBackupID
        candidateDrinkName = candidate.drinkName
        similarityScore = candidate.score
    }
}

private struct ExpeditionIconEditorRequest: Identifiable {
    let id = UUID()
}

private struct ExpeditionPredictionRequest: Identifiable {
    let id = UUID()
    let candidate: RatingPredictionCandidate
}

private enum ExpeditionAssociationSheet: Identifiable {
    case link(ExpeditionLinkRequest)
    case add(ExpeditionAddRequest)
    case fuzzyReview(ExpeditionFuzzyReviewRequest)
    case customIcon(ExpeditionIconEditorRequest)
    case prediction(ExpeditionPredictionRequest)

    var id: UUID {
        switch self {
        case .link(let request): request.id
        case .add(let request): request.id
        case .fuzzyReview(let request): request.id
        case .customIcon(let request): request.id
        case .prediction(let request): request.id
        }
    }
}

private struct DrinkLinkPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
    @Query(sort: \Can.name) private var cans: [Can]
    @Query private var associations: [GlobalDrinkAssociation]
    let request: ExpeditionLinkRequest
    @State private var searchText = ""
    @State private var selectedDrinkBackupID: UUID?
    @State private var saveError: String?

    init(request: ExpeditionLinkRequest) {
        self.request = request
        // Existing links begin selected so changing a link remains deliberate and reversible.
        _selectedDrinkBackupID = State(initialValue: request.currentDrinkBackupID)
    }

    private var visibleCans: [Can] {
        guard let ownerBrandID = request.ownerBrandID else { return [] }
        let brandCans = cans.filter { $0.resolvedBrandID == ownerBrandID }
        guard !searchText.isEmpty else { return brandCans }
        return brandCans.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    private var selectedCan: Can? {
        guard let selectedDrinkBackupID else { return nil }
        return visibleCans.first { $0.backupID == selectedDrinkBackupID }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if visibleCans.isEmpty {
                    ContentUnavailableView(
                        "No Drinks Found",
                        systemImage: "magnifyingglass",
                        description: Text("Try another collection search.")
                    )
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .padding(.top, 56)
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(visibleCans) { can in
                            drinkSelectionButton(for: can)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .sippedScrollableBottomInset(96)
            .sippedScreenBackground()
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    if let selectedCan {
                        Text("Link to \(selectedCan.name)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(SippedThemeColor.secondaryText)
                            .lineLimit(1)
                    }
                    Button("Confirm Link", systemImage: "link", action: confirmSelection)
                        .frame(maxWidth: .infinity)
                        .sippedPrimaryAction()
                        .disabled(selectedCan == nil)
                        .opacity(selectedCan == nil ? 0.45 : 1)
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 8)
                .background(.ultraThinMaterial)
            }
            .searchable(text: $searchText, prompt: "Search collection")
            .navigationTitle("Link Drink")
            .sippedInlineNavigationTitle()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .alert("Could Not Link Drink", isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveError ?? "Please try again.")
            }
        }
        .sippedThemeTint()
        .sippedThemeResponsive()
    }

    private func confirmSelection() {
        guard let can = selectedCan else { return }
        guard let ownerBrandID = request.ownerBrandID else {
            saveError = "This legacy expedition item has no proven local owner."
            return
        }
        do {
            // The picker owns the transaction and only dismisses after SwiftData confirms the link was saved.
            try ExpeditionStore.link(
                globalDrinkKey: request.globalDrinkKey,
                ownerBrandID: ownerBrandID,
                to: can,
                source: .manual,
                associations: associations,
                context: modelContext
            )
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func drinkSelectionButton(for can: Can) -> some View {
        let isSelected = can.backupID == selectedDrinkBackupID
        return Button {
            SippedHaptics.selection()
            selectedDrinkBackupID = can.backupID
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(
                        isSelected ? SippedThemeColor.accent : SippedThemeColor.secondaryText
                    )
                VStack(alignment: .leading, spacing: 4) {
                    Text(can.name)
                        .font(.headline)
                        .foregroundStyle(SippedThemeColor.primaryText)
                    if WishlistFeatureVisibility.presents(
                        status: can.status,
                        isEnabled: wishlistFeaturesEnabled
                    ) {
                        Text(can.status.rawValue)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(can.status.tint)
                    }
                }
                Spacer()
            }
            .padding(16)
            .contentShape(Rectangle())
            .sippedGlassCardStyle(cornerRadius: 16)
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(
                        SippedThemeColor.accent.opacity(isSelected ? 0.8 : 0),
                        lineWidth: 1.5
                    )
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Select \(can.name)")
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
    }
}

private struct FuzzyMatchConfirmationView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var cans: [Can]
    @Query private var associations: [GlobalDrinkAssociation]
    let request: ExpeditionFuzzyReviewRequest
    @State private var saveError: String?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Label("Suggested Name Match", systemImage: "sparkles")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(SippedThemeColor.accentText)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Expedition drink").font(.caption.weight(.bold)).foregroundStyle(SippedThemeColor.secondaryText)
                    Text(request.expeditionDrinkName).font(.headline)
                    Divider()
                    Text("Collection drink").font(.caption.weight(.bold)).foregroundStyle(SippedThemeColor.secondaryText)
                    Text(request.candidateDrinkName).font(.headline)
                }
                .padding(16)
                .sippedGlassCardStyle(cornerRadius: 18)

                Text("\(Int((request.similarityScore * 100).rounded()))% name similarity. Sipped will only save this global link if you confirm it.")
                    .font(.footnote)
                    .foregroundStyle(SippedThemeColor.secondaryText)

                Button("Confirm Match", systemImage: "checkmark.circle.fill", action: confirm)
                    .sippedPrimaryAction()
                Button("Not a Match", role: .cancel) { dismiss() }
                    .sippedSecondaryAction()
                Spacer()
            }
            .padding(18)
            .sippedScreenBackground()
            .navigationTitle("Review Match")
            .sippedInlineNavigationTitle()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .alert("Could Not Save Match", isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveError ?? "Please try again.")
            }
        }
    }

    private func confirm() {
        guard let can = cans.first(where: {
            $0.backupID == request.candidateDrinkBackupID
                && $0.resolvedBrandID == request.ownerBrandID
        }) else {
            saveError = "That collection drink is no longer available."
            return
        }
        do {
            try ExpeditionStore.link(
                globalDrinkKey: request.globalDrinkKey,
                ownerBrandID: request.ownerBrandID,
                to: can,
                source: .automatic,
                associations: associations,
                context: modelContext
            )
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }
}

struct GlobalDrinkLinksView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \GlobalDrinkAssociation.globalDrinkKey) private var associations: [GlobalDrinkAssociation]
    @Query private var cans: [Can]
    @Query private var items: [ExpeditionItem]
    @State private var presentedSheet: ExpeditionAssociationSheet?
    @State private var message: String?
    let brandID: BrandID

    private var visibleAssociations: [GlobalDrinkAssociation] {
        associations.filter { $0.resolvedBrandID == brandID }
    }

    private var visibleCans: [Can] {
        cans.filter { $0.resolvedBrandID == brandID }
    }

    private var visibleItems: [ExpeditionItem] {
        items.filter { $0.resolvedBrandID == brandID }
    }

    var body: some View {
        List {
            if visibleAssociations.isEmpty {
                ContentUnavailableView("No Global Drink Links", systemImage: "link", description: Text("Unique automatic and manual matches will appear here."))
                    // Empty states sit directly over the shared backdrop instead of inheriting the
                    // stock opaque List row that caused this destination to leave Sipped's theme.
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } else {
                ForEach(visibleAssociations) { association in
                    linkRow(association)
                        // Each association is its own themed card, matching the Expedition page
                        // that links here while preserving List's scrolling and accessibility.
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .sippedScrollableBottomInset(SippedScrollableChrome.floatingTabBarClearance)
        .sippedScreenBackground()
        .navigationTitle("Global Drink Links")
        .sippedInlineNavigationTitle()
        .sippedNavBarStyle()
        .sippedThemeTint()
        .sippedThemeResponsive()
        .sheet(item: $presentedSheet, onDismiss: resetPresentedSheet) { sheet in
            switch sheet {
            case .link(let request):
                DrinkLinkPicker(request: request)
            case .fuzzyReview(let request):
                FuzzyMatchConfirmationView(request: request)
            case .add:
                EmptyView()
            case .customIcon:
                EmptyView()
            case .prediction:
                EmptyView()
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
        let displayName = can?.name
            ?? association.lastKnownDrinkName.ifEmpty("Needs a collection drink")
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    // The drink name is the useful identity; the portable global key remains
                    // available as secondary technical context without dominating the row.
                    Text(displayName)
                        .font(.headline)
                        .foregroundStyle(
                            unresolved ? SippedThemeColor.warningText : SippedThemeColor.primaryText
                        )
                        .fixedSize(horizontal: false, vertical: true)
                    Text(association.globalDrinkKey)
                        .font(.caption.monospaced())
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Text(unresolved ? "Needs Attention" : association.source.rawValue.capitalized)
                    .font(.caption2.weight(.bold)).foregroundStyle(unresolved ? SippedThemeColor.warning : SippedThemeColor.success)
            }
            Menu("Manage") {
                Button("Change Linked Drink", systemImage: "link.badge.plus") {
                    presentedSheet = .link(.init(
                        ownerBrandID: brandID,
                        globalDrinkKey: association.globalDrinkKey,
                        currentDrinkBackupID: can?.backupID
                    ))
                }
                Button("Remove Association", systemImage: "link.badge.minus", role: .destructive) { remove(association) }
                Button("Rerun Automatic Matching", systemImage: "arrow.clockwise") { rerun(association) }
            }
            .font(.caption.weight(.semibold))
        }
        .padding(14)
        .sippedGlassCardStyle(cornerRadius: 16)
    }

    private func linkedCan(_ association: GlobalDrinkAssociation) -> Can? {
        guard !association.requiresResolution, let syncID = association.targetCanSyncID else {
            return nil
        }
        return visibleCans.first {
            $0.syncID == syncID && association.hasMatchingBrand(with: $0)
        }
    }

    private func remove(_ association: GlobalDrinkAssociation) {
        do {
            try ExpeditionStore.remove(
                globalDrinkKey: association.globalDrinkKey,
                ownerBrandID: brandID,
                associations: associations,
                context: modelContext
            )
        }
        catch { message = error.localizedDescription }
    }

    private func rerun(_ association: GlobalDrinkAssociation) {
        guard let item = visibleItems.first(where: {
            $0.globalDrinkKey == association.globalDrinkKey
        }) else {
            message = "No imported expedition item currently uses this key."
            return
        }
        guard let candidate = ExpeditionStore.fuzzyCandidate(for: item, cans: visibleCans) else {
            message = "No similar collection drink was found."
            return
        }
        presentedSheet = .fuzzyReview(.init(
            ownerBrandID: brandID,
            globalDrinkKey: association.globalDrinkKey,
            expeditionDrinkName: "\(item.brand) \(item.canonicalName)",
            candidate: candidate
        ))
    }

    private func resetPresentedSheet() {
        // A cancelled or swiped-away suggestion is deliberately transient and never suppresses future retries.
        presentedSheet = nil
    }
}

private func stateColour(_ state: ExpeditionItemState) -> SippedThemeColor.Role {
    switch state {
    case .missing: .danger
    case .wishlisted: .rating
    case .found: .success
    }
}

private func stateImage(_ state: ExpeditionItemState) -> String {
    switch state {
    case .missing: "questionmark.circle.fill"
    case .wishlisted: "star.fill"
    case .found: "checkmark.seal.fill"
    }
}

private struct ExpeditionPackIcon: View {
    let pack: ExpeditionPack
    var font: Font = .body

    var body: some View {
        if let customIcon = pack.customIcon?.trimmingCharacters(in: .whitespacesAndNewlines),
           !customIcon.isEmpty {
            Text(String(customIcon.prefix(1)))
                .font(font)
                .accessibilityHidden(true)
        } else if pack.packType == .country,
           let flag = ExpeditionCountryFlag.emoji(for: pack.countryOrRegion) {
            Text(flag)
                .font(font)
                .accessibilityHidden(true)
        } else {
            Image(systemName: pack.packType.systemImage)
                .font(font)
                .foregroundStyle(SippedThemeColor.accentText)
                .accessibilityHidden(true)
        }
    }
}

private struct ExpeditionPackIconEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    let pack: ExpeditionPack
    @State private var iconText: String
    @State private var saveError: String?

    private let suggestions = ["🥤", "🌍", "🗺️", "🧳", "❄️", "🎃", "🎁", "⭐️", "🔥", "🧪", "🏁", "🕰️"]

    init(pack: ExpeditionPack) {
        self.pack = pack
        _iconText = State(initialValue: pack.customIcon ?? "")
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Text("Choose one emoji or symbol. It will override the automatic flag or pack-type icon.")
                    .font(.footnote)
                    .foregroundStyle(SippedThemeColor.secondaryText)

                HStack(spacing: 14) {
                    Text(iconText.isEmpty ? "?" : String(iconText.prefix(1)))
                        .font(.system(size: 42))
                        .frame(width: 70, height: 70)
                        .sippedGlassCardStyle(cornerRadius: 18)
                    TextField("Paste an emoji", text: $iconText)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: iconText) { _, newValue in
                            // A Character preserves composed emoji such as flags and skin-tone variants as one icon.
                            iconText = String(newValue.prefix(1))
                        }
                }

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6), spacing: 10) {
                    ForEach(suggestions, id: \.self) { suggestion in
                        Button(suggestion) {
                            SippedHaptics.selection()
                            iconText = suggestion
                        }
                        .font(.title2)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .sippedGlassCardStyle(cornerRadius: 12)
                    }
                }

                if pack.customIcon != nil {
                    Button("Use Automatic Icon", systemImage: "arrow.uturn.backward") {
                        save(nil)
                    }
                    .sippedSecondaryAction()
                }
                Spacer()
            }
            .padding(18)
            .sippedScreenBackground()
            .navigationTitle("Pack Icon")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(iconText) }
                        .fontWeight(.bold)
                        .disabled(iconText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .alert("Could Not Save Icon", isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveError ?? "Please try again.")
            }
        }
        .sippedThemeTint()
        .sippedThemeResponsive()
    }

    private func save(_ value: String?) {
        do {
            let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            pack.customIcon = trimmed.isEmpty ? nil : String(trimmed.prefix(1))
            try modelContext.saveWithRollback()
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }
}

private extension String {
    func ifEmpty(_ replacement: String) -> String { isEmpty ? replacement : self }
}
