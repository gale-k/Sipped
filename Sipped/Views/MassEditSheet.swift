import Foundation
import SwiftUI
import SwiftData

// Keeping availability and value resolution in a value-only policy makes bulk texture behaviour
// directly testable without constructing SwiftData records or a presented sheet.
nonisolated enum MassEditCanTexturePolicy {
    static func isAvailable(for settings: [BrandDisplaySettings]) -> Bool {
        !settings.isEmpty && settings.allSatisfy(\.showsCanTexture)
    }

    static func resolvedValue(current: Bool, appliesChange: Bool, newValue: Bool) -> Bool {
        appliesChange ? newValue : current
    }
}

// SwiftData rollback can leave already-observed models showing failed edits. Stage the entire
// sheet in a private context so neither package fields nor family projections leak on failure.
@MainActor
enum MassEditTagMutation {
    enum MutationError: LocalizedError {
        case unsavedChanges
        case missingRecord
        case missingTag

        var errorDescription: String? {
            switch self {
            case .unsavedChanges: "Finish saving the current changes before editing these drinks."
            case .missingRecord: "A selected drink is no longer available. Reopen the selection and try again."
            case .missingTag: "A selected tag is no longer available. Select the tags again."
            }
        }
    }

    @discardableResult
    static func save(
        cans: [Can],
        editionTags: [Tag],
        specialTags: [Tag],
        flavourTags: [Tag],
        stagedTags: [Tag] = [],
        context: ModelContext,
        applyEdits: ([Can]) -> Void = { _ in },
        willSave: () throws -> Void = {}
    ) throws -> [Can] {
        guard !context.hasChanges else { throw MutationError.unsavedChanges }
        let transaction = ModelContext(context.container)
        transaction.autosaveEnabled = false
        let selectedIDs = Set(cans.map(\.syncID))
        let editedCans = try transaction.fetch(FetchDescriptor<Can>())
            .filter { selectedIDs.contains($0.syncID) }
        guard editedCans.count == cans.count else { throw MutationError.missingRecord }
        var tagsByID = Dictionary(
            try transaction.fetch(FetchDescriptor<Tag>()).map { ($0.syncID, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        do {
            // Newly typed tags remain detached from the observed context even after a failed
            // attempt. Clone their draft identity into this transaction and attach only its rows.
            for tag in stagedTags where tagsByID[tag.syncID] == nil {
                let inserted = Tag(syncID: tag.syncID, name: tag.name, kind: tag.kind, brandIDRaw: tag.brandIDRaw)
                transaction.insert(inserted)
                tagsByID[tag.syncID] = inserted
            }
            func resolved(_ tags: [Tag]) throws -> [Tag] {
                try tags.map { tag in
                    guard let stored = tagsByID[tag.syncID] else { throw MutationError.missingTag }
                    return stored
                }
            }
            let editions = try resolved(editionTags)
            let specials = try resolved(specialTags)
            let flavours = try resolved(flavourTags)
            applyEdits(editedCans)
            for can in editedCans {
                append(editions, kind: .edition, brandIDRaw: can.brandIDRaw, to: &can.editionTags)
                append(specials, kind: .special, brandIDRaw: can.brandIDRaw, to: &can.specialTags)
                try PackagingVariantStore.appendFlavourTags(flavours, to: can, context: transaction)
            }
            try willSave()
            try transaction.saveWithRollback()
        } catch {
            transaction.rollback()
            throw error
        }
        // processPendingChanges alone does not refresh retained SwiftData models after another
        // context saves. Refetch the affected types so existing detail/list objects see the commit.
        // Refresh failure must not report an already-committed edit as an unsuccessful save.
        _ = try? context.fetch(FetchDescriptor<Tag>())
        _ = try? context.fetch(FetchDescriptor<DrinkFamily>())
        _ = try? context.fetch(FetchDescriptor<Can>())
        return editedCans
    }

    private static func append(_ tags: [Tag], kind: TagKind, brandIDRaw: String, to existing: inout [Tag]) {
        // Combined-brand selection uses one picker, so only a tag's own brand (or global scope)
        // may receive it. In particular, a first-selected brand's edition must not leak to others.
        for tag in tags where tag.kind == kind && (tag.brandIDRaw == nil || tag.brandIDRaw == brandIDRaw) {
            if !existing.contains(where: { $0.syncID == tag.syncID }) { existing.append(tag) }
        }
    }
}

struct MassEditSheet: View {
    let selectedCans: [Can]
    var onDelete: (() -> Void)?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController

    @State private var showingDeleteConfirmation = false
    @State private var showingHealthBatch = false
    @ObservedObject private var healthController = CaffeineHealthController.shared
    @State private var changeStatus = false
    @State private var newStatus: CanStatus = .drank

    @State private var changeSize = false
    @State private var newSize: CanSize = .ml500

    @State private var changeCost = false
    @State private var newCostText: String = ""

    @State private var changeBuyAgain = false
    @State private var newBuyAgain: BuyAgain = .unsure

    @State private var changeTemperature = false
    @State private var newTemperature: DrinkTemperature = .cold

    @State private var changeCanTexture = false
    @State private var newCanTexture = true

    @State private var addTags = false
    @State private var selectedEditionTags: [Tag] = []
    @State private var selectedSpecialTags: [Tag] = []
    @State private var selectedFlavourTags: [Tag] = []
    @State private var stagedTags: [Tag] = []

    @State private var changeDates = false
    @State private var changeDateAdded = false
    @State private var newDateAdded: Date = .now
    @State private var changeDateBought = false
    @State private var newDateBought: Date = .now
    @State private var changeDateDrank = false
    @State private var newDateDrank: Date = .now
    @State private var saveError: String?

    private var parsedCost: Double? {
        let clean = newCostText.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "£", with: "")
        guard !clean.isEmpty else { return nil }
        return Decimal(string: clean, locale: .current).map { NSDecimalNumber(decimal: $0).doubleValue }
    }

    private var hasInvalidCost: Bool {
        changeCost && (parsedCost == nil || (parsedCost ?? 0) < 0)
    }

    private var trackingContext: TrackingRecordContext {
        selectedCans.first.map(TrackingRecordContext.init(can:)) ?? .monsterUserManaged
    }

    private var hasSelectedTags: Bool {
        !selectedEditionTags.isEmpty || !selectedSpecialTags.isEmpty || !selectedFlavourTags.isEmpty
    }

    private var supportsCanTexture: Bool {
        MassEditCanTexturePolicy.isAvailable(for: selectedCans.map { can in
            brandPreferencesController.document.displaySettings(
                for: can.resolvedBrandID
            )
        })
    }

    private var canApplyChanges: Bool {
        (
            changeStatus
                || changeSize
                || changeCost
                || changeBuyAgain
                || changeTemperature
                || (supportsCanTexture && changeCanTexture)
                || (addTags && hasSelectedTags)
                || (changeDates && (changeDateAdded || changeDateBought || changeDateDrank))
        ) && !hasInvalidCost
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Text("Applying changes to \(selectedCans.count) can\(selectedCans.count == 1 ? "" : "s"). Toggle each field you want to update.")
                        .font(.subheadline)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 4)

                    // Bulk mutations follow the same explicit keep/remove policy as single edits.
                    CaffeineHealthRetentionNotice()

                    if healthController.client.isAvailable {
                        VStack(alignment: .leading, spacing: 8) {
                            Button("Log caffeine to Apple Health") { showingHealthBatch = true }
                                .sippedSecondaryAction()
                                .accessibilityIdentifier("health.batch.open")
                            Text("Review the currently saved Drank cans. Apply any staged collection edits first if you want to use those changes.")
                                .font(.caption)
                                .foregroundStyle(SippedThemeColor.secondaryText)
                        }
                    }

                    massEditRow(title: "Status", systemImage: "arrow.triangle.2.circlepath", isOn: $changeStatus) {
                        Picker("Status", selection: $newStatus) {
                            ForEach(WishlistFeatureVisibility.statuses(isEnabled: wishlistFeaturesEnabled)) { s in
                                Label(s.rawValue, systemImage: s.systemImage).tag(s)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    massEditRow(title: "Add Tags", systemImage: "tag.fill", isOn: $addTags) {
                        VStack(alignment: .leading, spacing: 14) {
                            tagEditSection(title: "Edition", kind: .edition, selectedTags: $selectedEditionTags)
                            tagEditSection(title: "Special", kind: .special, selectedTags: $selectedSpecialTags)
                            tagEditSection(title: "Flavour", kind: .flavour, selectedTags: $selectedFlavourTags)
                        }
                    }

                    massEditRow(title: "Edit Dates", systemImage: "calendar", isOn: $changeDates) {
                        VStack(alignment: .leading, spacing: 12) {
                            dateEditRow(title: "Date Added", isOn: $changeDateAdded, date: $newDateAdded)
                            dateEditRow(title: "Date Bought", isOn: $changeDateBought, date: $newDateBought)
                            Text("Date Bought applies to Bought and Drank cans only.")
                                .font(.caption)
                                .foregroundStyle(SippedThemeColor.secondaryText)
                            dateEditRow(title: "Date Drank", isOn: $changeDateDrank, date: $newDateDrank)
                            Text("Date Drank applies to Drank cans only.")
                                .font(.caption)
                                .foregroundStyle(SippedThemeColor.secondaryText)
                        }
                    }

                    massEditRow(title: "Size", systemImage: "cylinder.fill", isOn: $changeSize) {
                        Picker("Size", selection: $newSize) {
                            ForEach(CanSize.allCases) { s in
                                Text(s.rawValue).tag(s)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    massEditRow(title: "Cost", systemImage: "sterlingsign.circle.fill", isOn: $changeCost) {
                        HStack {
                            Text("£")
                                .foregroundStyle(SippedThemeColor.secondaryText)
                            TextField("0.00", text: $newCostText)
                                .sippedTextFieldStyle()
                                .sippedDecimalKeyboard()
                        }
                        if hasInvalidCost {
                            Label("Enter a non-negative amount before applying.", systemImage: "exclamationmark.circle.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(SippedThemeColor.dangerText)
                        }
                    }

                    massEditRow(title: "Buy Again", systemImage: "hand.thumbsup.fill", isOn: $changeBuyAgain) {
                        Picker("Buy Again", selection: $newBuyAgain) {
                            ForEach(BuyAgain.allCases) { b in
                                Text(b.shortLabel).tag(b)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    massEditRow(title: "Temperature", systemImage: "thermometer.medium", isOn: $changeTemperature) {
                        Picker("Temperature", selection: $newTemperature) {
                            ForEach(DrinkTemperature.allCases) { t in
                                Text(t.rawValue).tag(t)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    if supportsCanTexture {
                        massEditRow(
                            title: "Can Texture",
                            systemImage: "circle.hexagongrid.fill",
                            isOn: $changeCanTexture
                        ) {
                            Toggle("Has can texture", isOn: $newCanTexture)
                                .accessibilityHint(
                                    "Sets the saved texture value for every selected can."
                                )
                                .accessibilityIdentifier("mass-edit.texture.value")
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Label("Danger Zone", systemImage: "trash")
                            .font(.subheadline.weight(.semibold))

                        Button(role: .destructive) {
                            showingDeleteConfirmation = true
                        } label: {
                            Label("Delete Selected Cans", systemImage: "trash")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(14)
                    .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(SippedThemeColor.danger.opacity(0.28), lineWidth: 1)
                    )
                }
                .padding()
            }
            .sippedScreenBackground()
            .navigationTitle("Mass Edit")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        if applyChanges() {
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(!canApplyChanges)
                }
            }
        }
        .confirmationDialog(
            "Delete \(selectedCans.count) can\(selectedCans.count == 1 ? "" : "s")?",
            isPresented: $showingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete Permanently", role: .destructive) {
                deleteSelectedCans()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This cannot be undone. Apple Health entries are kept; manage them separately in Settings → Apple Health on your iPhone.")
        }
        .alert("Could not save changes", isPresented: Binding(
            get: { saveError != nil },
            set: { if !$0 { saveError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(saveError ?? "Please try again.")
        }
        .sippedThemeTint()
        .sippedThemeResponsive()
        .sheet(isPresented: $showingHealthBatch) {
            NavigationStack {
                CaffeineHealthBatchReviewView(cans: selectedCans)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { showingHealthBatch = false }
                                .disabled(healthController.isBusy)
                        }
                    }
            }
        }
        .onChange(of: wishlistFeaturesEnabled, initial: true) { _, isEnabled in
            // A hidden status can never be applied from an already-presented bulk editor.
            if !isEnabled, newStatus == .wishlist {
                newStatus = .drank
            }
        }
    }

    @ViewBuilder
    private func massEditRow<Content: View>(
        title: String,
        systemImage: String,
        isOn: Binding<Bool>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: isOn) {
                Label(title, systemImage: systemImage)
                    .font(.subheadline.weight(.semibold))
            }
            .sippedThemeTint()

            if isOn.wrappedValue {
                content()
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(14)
        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(isOn.wrappedValue ? SippedThemeColor.accent.opacity(0.4) : SippedThemeColor.primaryText.opacity(0.08), lineWidth: 1)
        )
        .animation(.easeInOut(duration: 0.18), value: isOn.wrappedValue)
    }

    private func tagEditSection(title: String, kind: TagKind, selectedTags: Binding<[Tag]>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(SippedThemeColor.secondaryText)
            TagPickerView(
                kind: kind,
                selectedTags: selectedTags,
                trackingContext: trackingContext,
                onCreateTag: stageTag
            )
        }
    }

    private func dateEditRow(title: String, isOn: Binding<Bool>, date: Binding<Date>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(title, isOn: isOn)
                .font(.subheadline.weight(.semibold))
                .sippedThemeTint()

            if isOn.wrappedValue {
                DatePicker(title, selection: date, displayedComponents: .date)
                    .labelsHidden()
            }
        }
        .padding(10)
        .background(SippedThemeColor.background, in: RoundedRectangle(cornerRadius: 10))
    }

    private func applyChanges() -> Bool {
        do {
            let editedCans = try MassEditTagMutation.save(
                cans: selectedCans,
                editionTags: addTags ? selectedEditionTags : [],
                specialTags: addTags ? selectedSpecialTags : [],
                flavourTags: addTags ? selectedFlavourTags : [],
                stagedTags: addTags ? stagedTags : [],
                context: modelContext,
                applyEdits: applyPackageChanges
            )
            for can in editedCans {
                let event = TrackingActivityEvent(
                    brandID: can.resolvedBrandID,
                    backupID: can.backupID,
                    kind: changeStatus ? .statusChanged : .edited,
                    drinkNameSnapshot: can.name,
                    statusRaw: can.status.rawValue
                )
                Task { try? await TrackingActivityStore.shared.record(event) }
            }
            return true
        } catch {
            saveError = error.localizedDescription
            return false
        }
    }

    private func applyPackageChanges(to cans: [Can]) {
        for can in cans {
            let targetStatus = changeStatus ? newStatus : can.status

            if changeStatus {
                // Record today's date only for an explicit mass transition into Drank.
                can.transition(to: targetStatus, recordsDrankNow: targetStatus == .drank)
            }
            if changeSize {
                // A selected preset must win over any prior free-form override.
                can.customSizeMilliliters = nil
                can.displaySize = newSize
            }
            if changeCost {
                can.customPrice = parsedCost
            }
            if changeBuyAgain, targetStatus == .drank {
                can.buyAgain = newBuyAgain
            }
            if changeTemperature, targetStatus == .drank {
                can.temperature = newTemperature
            }
            if supportsCanTexture, changeCanTexture {
                can.hasTexture = MassEditCanTexturePolicy.resolvedValue(
                    current: can.hasTexture,
                    appliesChange: true,
                    newValue: newCanTexture
                )
            }
            if changeDates {
                if changeDateAdded {
                    can.dateAdded = newDateAdded
                    if can.dateBought == nil, can.status != .wishlist {
                        can.dateBought = newDateAdded
                    }
                }
                if changeDateBought, targetStatus != .wishlist {
                    can.dateBought = newDateBought
                }
                if changeDateDrank, targetStatus == .drank {
                    can.dateDrank = newDateDrank
                }
            }

            // Apply additive status defaults last; historical fields are preserved even when the
            // current shelf does not display them, making a bulk status edit reversible.
            can.transition(to: targetStatus)
        }
    }

    private func stageTag(_ tag: Tag) {
        guard !stagedTags.contains(where: { $0 === tag }) else { return }
        stagedTags.append(tag)
    }

    private func deleteSelectedCans() {
        let deletionEvents = selectedCans.map {
            TrackingActivityEvent(
                brandID: $0.resolvedBrandID,
                backupID: $0.backupID,
                kind: .deleted,
                drinkNameSnapshot: $0.name,
                statusRaw: $0.status.rawValue
            )
        }
        do {
            try ExpeditionStore.invalidateAssociations(targeting: selectedCans, context: modelContext)
            for can in selectedCans {
                ThumbnailCache.invalidate(for: can.persistentModelID)
                try CanPhotoGalleryStore.removeGallery(for: can.syncID, in: modelContext)
                try CanVoiceNoteStore.removeRows(for: can.syncID, in: modelContext)
                modelContext.delete(can)
            }
            try modelContext.saveWithRollback()
        } catch {
            saveError = error.localizedDescription
            return
        }
        for event in deletionEvents {
            Task { try? await TrackingActivityStore.shared.record(event) }
        }
        dismiss()
        DispatchQueue.main.async {
            onDelete?()
        }
    }
}
