import SwiftData
import SwiftUI

// Enabling Health never exports history. Automatic logging is a separate opt-in, and a failed
// Health operation cannot roll back a drink or any unrelated collection edits.
struct CaffeineHealthSettingsView: View {
    @ObservedObject private var controller = CaffeineHealthController.shared
    @Query private var cans: [Can]
    @State private var errorMessage: String?

    var body: some View {
        // Use the same page and card surfaces as the other Settings destinations. Native Form
        // rows otherwise keep system white/black fills despite the themed screen behind them.
        SippedSettingsPage(title: "Apple Health", accessibilityIdentifier: "health.settings") {
            SippedSettingsSection(title: "Caffeine only", subtitle: "Log reviewed drinks individually, from Mass Edit, or when saving a new Drank can.") {
                CaffeineHealthCard {
                    Toggle("Caffeine logging", isOn: Binding(
                        get: { controller.isEnabled },
                        set: { enabled in
                            Task {
                                do { try await controller.setEnabled(enabled); errorMessage = nil }
                                catch { errorMessage = error.localizedDescription }
                            }
                        }
                    ))
                    .disabled(!controller.client.isAvailable || controller.isBusy)
                    .accessibilityIdentifier("health.enable")
                    if !controller.client.isAvailable {
                        Text("Available on supported iPhones.")
                    } else if controller.isEnabled && !controller.client.canWrite {
                        Text("Caffeine write permission is off. Allow it in the Health app’s permissions for Sipped.")
                    }
                    if controller.client.isAvailable {
                        Button("Review Health permission") {
                            Task {
                                do { try await controller.setEnabled(true); errorMessage = nil }
                                catch { errorMessage = error.localizedDescription }
                            }
                        }
                        .sippedSecondaryAction()
                        .disabled(controller.isBusy)
                    }
                    Toggle("Automatically log new Drank cans", isOn: Binding(
                        get: { controller.automaticallyLogsNewCans },
                        set: { enabled in
                            do { try controller.setAutomaticLogging(enabled); errorMessage = nil }
                            catch { errorMessage = error.localizedDescription }
                        }
                    ))
                    .disabled(!controller.isEnabled || controller.isBusy)
                    .accessibilityIdentifier("health.automatic")
                    Text("When enabled on this iPhone, the new-can form shows the caffeine amount and consumption time before Save. You can skip Health for an individual can. Existing drinks, edits and imports are not exported automatically.")
                        .font(.caption)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }
                Text("Sipped requests caffeine write access and checks only entries it created. Disabling stops further changes, turns off automatic logging and keeps existing Health entries.")
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
            }

            SippedSettingsSectionDivider()
            SippedSettingsSection(title: "Keep or remove Health entries", subtitle: "Deleting a drink or changing its status keeps its Apple Health entry. You can explicitly remove that entry here, even after deleting the drink.") {
                CaffeineHealthCard {
                    Text("Use the same Apple Health account across your iPhones. Restored and iCloud drinks keep their identity, but this device checks Health before each export. Legacy imports without a sync identity are separate drinks: check Health before logging them again.")
                }
            }

            if let error = controller.storageError ?? errorMessage {
                CaffeineHealthCard { Text(error).foregroundStyle(SippedThemeColor.dangerText) }
            }

            SippedSettingsSectionDivider()
            SippedSettingsSection(title: "Reviewed on this iPhone", subtitle: "Check, correct or remove entries you reviewed on this device.") {
                if controller.records.isEmpty {
                    CaffeineHealthCard {
                        Text("No reviewed entries on this iPhone. Open a saved Drank drink and choose Log caffeine to Apple Health.")
                    }
                }
                ForEach(controller.records.sorted { $0.snapshot.consumedAt > $1.snapshot.consumedAt }) { record in
                    NavigationLink {
                        CaffeineHealthReviewView(
                            drinkID: record.id, drinkName: record.drinkName,
                            can: cans.first { $0.syncID == record.id }, suggestion: nil
                        )
                    } label: {
                        CaffeineHealthCard {
                            HStack {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(record.drinkName).font(.headline)
                                    Text(record.statusText).font(.subheadline)
                                    Text("\(record.snapshot.milligrams) mg · \(record.snapshot.consumedAt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption)
                                        .foregroundStyle(SippedThemeColor.secondaryText)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right")
                                    .foregroundStyle(SippedThemeColor.accentText)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("health.entry.\(record.id)")
                }
            }
        }
        .sippedThemeTint()
        .sippedThemeResponsive()
        // Permission recovery must be visible immediately, including when large text pushes
        // explanatory rows below the viewport. Dismissal clears the transient permission error.
        .alert("Apple Health needs attention", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
    }
}

// Detail computes the exact-size catalogue value with its existing resolver; this adapter adds
// provenance without changing how Sipped's historical estimates or nutrition pills behave.
struct CaffeineHealthDrinkSection: View {
    let can: Can
    let catalogueCaffeine: Int?
    @ObservedObject private var controller = CaffeineHealthController.shared
    @State private var showingReview = false

    private var suggestion: CaffeineHealthSuggestion {
        CaffeineHealthSuggestion.resolve(personal: can.customCaffeineMilligrams,
            edition: Can.nutritionEdition(from: can.editionTags)?.caffeineMilligrams,
            catalogue: catalogueCaffeine,
            legacy: can.resolvedBrandID == .monsterEnergy ? Tag.defaultCaffeineMilligrams : nil)
    }

    var body: some View {
        if controller.client.isAvailable && (can.status == .drank || controller.record(for: can.syncID) != nil) {
            VStack(alignment: .leading, spacing: 12) {
                Label("Apple Health", systemImage: "heart.text.clipboard").font(.headline)
                if let record = controller.record(for: can.syncID) {
                    Text(record.statusText).font(.subheadline)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }
                Button {
                    showingReview = true
                } label: {
                    Label(controller.record(for: can.syncID) == nil ? "Log caffeine to Apple Health" : "Review Health entry",
                          systemImage: "heart")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .sippedSecondaryAction()
                .accessibilityIdentifier("health.review.open")
            }
            .foregroundStyle(SippedThemeColor.primaryText)
            .padding()
            .sippedCardStyle(stroke: SippedThemeColor.surfaceStroke)
            .sheet(isPresented: $showingReview) {
                NavigationStack {
                    CaffeineHealthReviewView(drinkID: can.syncID, drinkName: can.name,
                                             can: can, suggestion: suggestion)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Done") { showingReview = false }
                            }
                        }
                }
            }
        }
    }
}

struct CaffeineHealthReviewView: View {
    let drinkID: UUID
    let drinkName: String
    let can: Can?
    let suggestion: CaffeineHealthSuggestion?
    @ObservedObject private var controller = CaffeineHealthController.shared
    @State private var amountText = ""
    @State private var consumedAt = Date.now
    @State private var confirmed = false
    @State private var errorMessage: String?
    @State private var showingRemoval = false
    @State private var didLoad = false

    private var record: CaffeineHealthRecord? { controller.record(for: drinkID) }
    private var eligible: Bool {
        guard let can, !can.isDeleted, can.modelContext != nil else { return false }
        return can.status == .drank
    }
    private var amount: Int? { NutritionMetric.caffeine.parsedInput(amountText) }
    private var validReview: Bool {
        eligible && confirmed && amount.map { NutritionMetric.caffeine.isValid($0) } == true
            && consumedAt <= .now && record?.needsRetry != true
    }
    private var source: String {
        if let record, amount == record.snapshot.milligrams { return record.snapshot.source }
        if let suggestion, amount == suggestion.milligrams { return suggestion.source }
        return "Amount entered and reviewed for this export"
    }

    var body: some View {
        // The review can be pushed from Settings or presented as a sheet. The shared page shell
        // resolves semantic colours from either presentation's current theme and appearance.
        SippedSettingsPage(title: "Review Caffeine", accessibilityIdentifier: "health.review") {
            CaffeineHealthCard {
                Text(drinkName).font(.headline)
                Text(record?.statusText ?? "Not logged from this iPhone")
                    .accessibilityIdentifier("health.status")
                if let record {
                    Text("Last reviewed: \(record.snapshot.milligrams) mg, \(record.snapshot.consumedAt.formatted(date: .abbreviated, time: .shortened))")
                    Text("Health entries can change outside Sipped. Check this iPhone for the latest linked entry.")
                        .font(.caption)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }
                Button("Check linked entry on this iPhone") {
                    run {
                        try await controller.refresh(drinkID: drinkID, drinkName: drinkName)
                        loadReview()
                    }
                }
                .sippedSecondaryAction()
                .disabled(controller.isBusy || !controller.client.isAvailable)
                .accessibilityIdentifier("health.check")
            }

            if !controller.isEnabled {
                CaffeineHealthCard {
                    Button("Enable Apple Health caffeine logging") {
                        run { try await controller.setEnabled(true) }
                    }
                    .sippedPrimaryAction()
                    .disabled(controller.isBusy || !controller.client.isAvailable)
                    .accessibilityIdentifier("health.review.enable")
                    Text("Enable on this iPhone, then review each drink. Existing drinks are never exported automatically.")
                        .font(.caption)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }
            }

            if record?.needsRetry == true {
                CaffeineHealthCard {
                    Text("Unfinished operation").font(.headline)
                    Text("Retry uses the previously confirmed amount and time. It does not add a second serving.")
                    Button("Retry confirmed operation") {
                        run { try await controller.retry(drinkID: drinkID); loadReview() }
                    }
                    .sippedPrimaryAction()
                    .disabled(!controller.isEnabled || controller.isBusy)
                    .accessibilityIdentifier("health.retry")
                }
            } else if eligible {
                SippedSettingsSection(title: "Review full-drink caffeine", subtitle: "Confirm the total amount consumed and its date and time.") {
                    CaffeineHealthCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Total caffeine (mg)")
                                .font(.subheadline.weight(.semibold))
                            TextField("Enter mg", text: $amountText)
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                            .sippedNumericInputTraits()
                            .sippedTextFieldStyle()
                            .accessibilityIdentifier("health.amount")
                            .accessibilityLabel("Total caffeine, milligrams")
                        }
                        Text(source).font(.caption)
                            .foregroundStyle(SippedThemeColor.secondaryText)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Consumed at").font(.subheadline.weight(.semibold))
                            // A separate visible label lets the native date/time controls keep their
                            // width at large text sizes, matching Sipped's existing date editors.
                            DatePicker("Consumed at", selection: $consumedAt, in: ...Date.now,
                                       displayedComponents: [.date, .hourAndMinute])
                                .labelsHidden()
                                .accessibilityIdentifier("health.consumed-at")
                        }
                        Text("Time zone: \(TimeZone.current.identifier). A drink’s saved date does not confirm its time of day.")
                            .font(.caption)
                            .foregroundStyle(SippedThemeColor.secondaryText)
                        Toggle("I confirm this amount, date and time", isOn: $confirmed)
                            .accessibilityIdentifier("health.confirm")
                        if amount == 0 {
                            Text("Zero creates no caffeine sample. Confirming zero removes any linked caffeine entry Sipped previously created.")
                        }
                        Button(record == nil ? "Save to Apple Health" : "Confirm Health correction") {
                            guard let amount, eligible else { return }
                            run {
                                try await controller.submit(drinkID: drinkID, drinkName: drinkName,
                                    status: can?.status ?? .bought, milligrams: amount,
                                    consumedAt: consumedAt, timeZoneIdentifier: TimeZone.current.identifier,
                                    source: source, confirmed: confirmed)
                                loadReview()
                            }
                        }
                        .sippedPrimaryAction()
                        .disabled(!validReview || !controller.isEnabled || controller.isBusy)
                        .accessibilityIdentifier("health.save")
                    }
                    Text("Enter the total mg consumed, not mg per 100 ml. Confirmation replaces this drink’s linked sample; it never adds another serving. A new confirmation can recreate an entry you removed in Health.")
                        .font(.caption)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }
            } else {
                CaffeineHealthCard {
                    Text("Only a saved Drank drink can export or correct caffeine. You can keep or remove its existing Health entry below.")
                }
            }

            if let record, record.phase != .removed && record.phase != .zero {
                CaffeineHealthCard {
                    Text("Keep or remove").font(.headline)
                    Text("Keeping the entry needs no action. Deleting the drink, changing its status or disabling this feature leaves the Health entry in place.")
                    Button("Remove linked Health entry", role: .destructive) { showingRemoval = true }
                        .sippedDestructiveAction()
                        .disabled(!controller.isEnabled || controller.isBusy)
                        .accessibilityIdentifier("health.remove")
                }
            }
            if controller.isBusy { CaffeineHealthCard { ProgressView("Updating Apple Health…") } }
            if let error = controller.storageError ?? errorMessage {
                CaffeineHealthCard {
                    Text(error).foregroundStyle(SippedThemeColor.dangerText)
                        .accessibilityIdentifier("health.error")
                }
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .sippedThemeTint()
        .sippedThemeResponsive()
        .onAppear { if !didLoad { loadReview(); didLoad = true } }
        // Editing any part of the proposal invalidates its confirmation. The original drink's
        // date-only value is merely a visible starting suggestion, never an implicit consent.
        .onChange(of: amountText) { confirmed = false }
        .onChange(of: consumedAt) { confirmed = false }
        .alert("Apple Health needs attention", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
        .alert("Remove caffeine from Apple Health?", isPresented: $showingRemoval) {
            Button("Remove Health Entry", role: .destructive) {
                run { try await controller.remove(drinkID: drinkID); loadReview() }
            }
            Button("Keep Entry", role: .cancel) {}
        } message: {
            Text("This removes only the caffeine entry Sipped created for this drink. The drink remains saved in Sipped.")
        }
    }

    private func loadReview() {
        amountText = record.map { String($0.snapshot.milligrams) }
            ?? suggestion?.milligrams.map(String.init) ?? ""
        consumedAt = record?.snapshot.consumedAt ?? can?.dateDrank ?? .now
        confirmed = false
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        Task {
            do { try await action(); errorMessage = nil }
            catch { errorMessage = error.localizedDescription }
        }
    }
}

// Editors offer a separate management sheet before a status change or deletion. The explicit
// keep policy also applies to bulk edits, remote deletions and restore replacements.
struct CaffeineHealthRetentionNotice: View {
    @ObservedObject private var controller = CaffeineHealthController.shared
    @State private var showingHealth = false

    var body: some View {
        if controller.client.isAvailable && (controller.isEnabled || !controller.records.isEmpty) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Changing or deleting drinks keeps their Apple Health entries. Remove an entry separately if needed.")
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                Button("Manage Apple Health entries") { showingHealth = true }
                    .sippedSecondaryAction()
            }
            .sheet(isPresented: $showingHealth) {
                NavigationStack {
                    CaffeineHealthSettingsView()
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Done") { showingHealth = false }
                            }
                        }
                }
            }
        }
    }
}

// Group Health controls with the existing Settings card palette, spacing and readable text.
// This is presentation only: state, confirmation and Health operations remain in the caller.
struct CaffeineHealthCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        SippedSettingsContentCard {
            VStack(alignment: .leading, spacing: SippedPrimaryContentLayout.settingsContentSpacing) {
                content
            }
            .foregroundStyle(SippedThemeColor.primaryText)
        }
    }
}
