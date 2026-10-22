import SwiftData
import SwiftUI

// Matching the complete request prevents an earlier asynchronous catalogue response from being
// used after the form changes brand, product or serving size. Catalogue decoding stays off body.
struct CaffeineHealthCatalogueRequest: Hashable {
    let brandID: BrandID
    let drinkID: String?
    let size: Int?

    func caffeine(preferences: BrandPreferencesDocument) async -> Int? {
        guard let drinkID, let size else { return nil }
        let loaded = await CatalogueRepository.shared.load(scope: .brand(brandID), preferences: preferences)
        return loaded.packsByBrand[brandID]?.drinks.first { $0.id == drinkID }?
            .nutrition.first { $0.sizeMillilitres == size }?.caffeineMilligrams
    }
}

private struct CaffeineHealthBatchDraft: Identifiable {
    let id: UUID
    let name: String
    let eligible: Bool
    let suggestion: CaffeineHealthSuggestion
    var included: Bool
    var amountText: String
    var consumedAt: Date

    var amount: Int? { NutritionMetric.caffeine.parsedInput(amountText) }
    var valid: Bool { amount.map { NutritionMetric.caffeine.isValid($0) } == true && consumedAt <= .now }
    var source: String {
        amount == suggestion.milligrams ? suggestion.source : "Amount entered and reviewed for this export"
    }
}

// Batch export is separate from Mass Edit's staged collection mutations. Each row is reviewed
// with its own amount and time; existing Health operations are retained instead of overwritten.
struct CaffeineHealthBatchReviewView: View {
    let cans: [Can]
    @EnvironmentObject private var brandPreferences: BrandPreferencesController
    @ObservedObject private var controller = CaffeineHealthController.shared
    @State private var drafts: [CaffeineHealthBatchDraft] = []
    @State private var results: [UUID: CaffeineHealthExportResult] = [:]
    @State private var loaded = false
    @State private var confirmed = false
    @State private var errorMessage: String?

    private var selected: [CaffeineHealthBatchDraft] { drafts.filter { $0.included && $0.eligible } }

    var body: some View {
        SippedSettingsPage(title: "Log Selected Caffeine", accessibilityIdentifier: "health.batch") {
            CaffeineHealthCard {
                Text("Review the total caffeine and consumption time for each selected Drank can. Unknown amounts need your input. These values are used only for Apple Health.")
                Text("Existing entries are kept. Use Review Health entry to correct an entry or retry an unfinished operation.")
                    .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
                if !controller.isEnabled {
                    Button("Enable Apple Health caffeine logging") {
                        Task {
                            do { try await controller.setEnabled(true) }
                            catch { errorMessage = error.localizedDescription }
                        }
                    }
                    .sippedPrimaryAction()
                    .disabled(controller.isBusy)
                    .accessibilityIdentifier("health.batch.enable")
                }
            }
            if !loaded { ProgressView("Loading caffeine values…") }
            ForEach($drafts) { $draft in
                CaffeineHealthCard {
                    Text(draft.name).font(.headline)
                    if draft.eligible {
                        Toggle("Include this can", isOn: $draft.included)
                            .accessibilityIdentifier("health.batch.include.\(draft.id)")
                        if draft.included {
                            Text("Total caffeine (mg)").font(.subheadline.weight(.semibold))
                            TextField("Enter mg", text: $draft.amountText)
                                #if os(iOS)
                                .keyboardType(.numberPad)
                                #endif
                                .sippedNumericInputTraits()
                                .sippedTextFieldStyle()
                                .accessibilityIdentifier("health.batch.amount.\(draft.name)")
                                .accessibilityLabel("\(draft.name), total caffeine, milligrams")
                            Text(draft.source).font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
                            Text("Consumed at").font(.subheadline.weight(.semibold))
                            DatePicker("\(draft.name), consumed at", selection: $draft.consumedAt,
                                       in: ...Date.now, displayedComponents: [.date, .hourAndMinute])
                                .labelsHidden()
                        }
                    } else {
                        Text("Only saved Drank cans can be logged to Apple Health.")
                            .foregroundStyle(SippedThemeColor.secondaryText)
                    }
                    if let result = results[draft.id] {
                        Text(result.message)
                            .foregroundStyle(result.needsAttention ? SippedThemeColor.dangerText : SippedThemeColor.secondaryText)
                            .accessibilityIdentifier("health.batch.result.\(draft.name)")
                    }
                    if controller.record(for: draft.id) != nil {
                        Text(controller.record(for: draft.id)?.statusText ?? "")
                            .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
                        NavigationLink("Review Health entry") {
                            CaffeineHealthReviewView(drinkID: draft.id, drinkName: draft.name,
                                can: cans.first { !$0.isDeleted && $0.modelContext != nil && $0.syncID == draft.id },
                                suggestion: draft.suggestion)
                        }
                        .sippedSecondaryAction()
                    }
                }
                .disabled(controller.isBusy)
            }
            if loaded {
                CaffeineHealthCard {
                    Toggle("I reviewed the included amounts and consumption times", isOn: $confirmed)
                        .accessibilityIdentifier("health.batch.confirm")
                    Button("Log \(selected.count) cans to Apple Health", action: export)
                        .sippedPrimaryAction()
                        .disabled(!controller.isEnabled || controller.isBusy || !confirmed || selected.isEmpty || selected.contains { !$0.valid })
                        .accessibilityIdentifier("health.batch.save")
                    if controller.isBusy { ProgressView("Saving caffeine…") }
                    if !results.isEmpty {
                        Text("Finished reviewing \(results.count) cans. \(results.values.filter(\.needsAttention).count) need attention; see the individual results above.")
                            .font(.subheadline)
                            .accessibilityIdentifier("health.batch.summary")
                    }
                    if selected.contains(where: { !$0.valid }) {
                        Text("Enter an amount from 0 to 10,000 mg and a past or current consumption time for each included can, or turn off Include this can.")
                            .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
                    }
                }
            }
        }
        .sippedThemeTint()
        .sippedThemeResponsive()
        .interactiveDismissDisabled(controller.isBusy)
        .task { await loadDrafts() }
        // Editing a reviewed payload requires confirmation again; results remain as receipts.
        .onChange(of: drafts.map { "\($0.included)-\($0.amountText)-\($0.consumedAt.timeIntervalSince1970)" }) { _, _ in confirmed = false }
        .alert("Apple Health needs attention", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) { Button("OK", role: .cancel) { errorMessage = nil } }
        message: { Text(errorMessage ?? "") }
    }

    private func loadDrafts() async {
        guard !loaded else { return }
        var values: [CaffeineHealthBatchDraft] = []
        var visited = Set<UUID>()
        for can in cans where !can.isDeleted && can.modelContext != nil {
            guard visited.insert(can.syncID).inserted else { continue }
            let request = CaffeineHealthCatalogueRequest(brandID: can.resolvedBrandID,
                drinkID: can.catalogueDrinkIDRaw, size: can.customSizeMilliliters ?? can.size?.volumeMilliliters)
            let catalogue = await request.caffeine(preferences: brandPreferences.document)
            guard !Task.isCancelled, !can.isDeleted, can.modelContext != nil else { continue }
            let currentRequest = CaffeineHealthCatalogueRequest(brandID: can.resolvedBrandID,
                drinkID: can.catalogueDrinkIDRaw, size: can.customSizeMilliliters ?? can.size?.volumeMilliliters)
            // CloudKit can change the serving while the actor loads its pack. Discard that old
            // exact-size fact; the review can still use current personal values or manual input.
            let suggestion = CaffeineHealthSuggestion.resolve(personal: can.customCaffeineMilligrams,
                edition: Can.nutritionEdition(from: can.editionTags)?.caffeineMilligrams,
                catalogue: request == currentRequest ? catalogue : nil,
                legacy: can.resolvedBrandID == .monsterEnergy ? Tag.defaultCaffeineMilligrams : nil)
            let eligible = can.status == .drank
            values.append(.init(id: can.syncID, name: can.name, eligible: eligible,
                suggestion: suggestion, included: eligible && controller.record(for: can.syncID) == nil,
                amountText: suggestion.milligrams.map(String.init) ?? "",
                consumedAt: can.dateDrank ?? .now))
        }
        guard !Task.isCancelled else { return }
        drafts = values
        loaded = true
    }

    private func export() {
        // Recheck live eligibility after review; a remote deletion/status change must not be
        // mistaken for permission to export the stale row. No SwiftData writes occur here.
        let requests = selected.compactMap { draft -> CaffeineHealthExportRequest? in
            guard draft.valid, let amount = draft.amount,
                  let can = cans.first(where: { !$0.isDeleted && $0.modelContext != nil && $0.syncID == draft.id }),
                  can.status == .drank else { return nil }
            return .init(id: draft.id, drinkName: draft.name, status: .drank, milligrams: amount,
                consumedAt: draft.consumedAt, timeZoneIdentifier: TimeZone.current.identifier, source: draft.source)
        }
        guard confirmed, requests.count == selected.count else {
            errorMessage = "A selected can changed or was deleted. Close this review and select the saved Drank cans again."
            return
        }
        Task {
            do {
                let completed = try await controller.exportNewEntries(requests, confirmed: true)
                results = Dictionary(uniqueKeysWithValues: completed.map { ($0.id, $0) })
                confirmed = false
            } catch { errorMessage = error.localizedDescription }
        }
    }
}

// The ordinary form exposes the exact automatic payload before Save. Unknown amount/date skips
// Health without blocking collection logging; the person can also opt out for this one drink.
struct CaffeineHealthNewCanFields: View {
    @Binding var included: Bool
    @Binding var amountText: String
    @Binding var hasDate: Bool
    @Binding var consumedAt: Date
    let suggestion: CaffeineHealthSuggestion

    var body: some View {
        Toggle("Log this can to Apple Health", isOn: $included)
            .accessibilityIdentifier("health.new.include")
        if included {
            Text(suggestion.milligrams.map { "\($0) mg · \(suggestion.source)" } ?? suggestion.source)
                .font(.subheadline).foregroundStyle(SippedThemeColor.secondaryText)
            TextField("Total caffeine (mg)", text: $amountText)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .sippedNumericInputTraits()
                .sippedTextFieldStyle()
                .accessibilityIdentifier("health.new.amount")
                .accessibilityLabel("Personal total caffeine, milligrams")
            if hasDate {
                Text("Consumed at").font(.subheadline.weight(.semibold))
                DatePicker("Consumed at", selection: $consumedAt, in: ...Date.now,
                           displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
            } else {
                Button("Add consumption date and time") { hasDate = true }
                    .sippedSecondaryAction()
            }
            Text(suggestion.milligrams != nil && hasDate && consumedAt <= .now
                 ? "Saving this new Drank can also logs the amount and time shown here. Leave the personal amount blank to use the displayed estimate."
                 : "This can will save without a Health entry until a valid caffeine amount and consumption time are provided.")
                .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
        }
    }
}
