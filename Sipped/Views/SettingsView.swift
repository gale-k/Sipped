import SwiftUI
import SwiftData
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

private enum SettingsScreenSection: Int, CaseIterable, Identifiable {
    case collection
    case brandsAndFridge
    case appearance
    case missingData
    case editionDefaults
    case overallDefaults
    case expeditions
    case tags
    case achievementNotifications
    case notificationDebug
    case backup
    case exportError
    case dangerZone

    var id: Int { rawValue }
}

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorSchemeContrast) var colorSchemeContrast
    @ObservedObject private var achievementNotificationService: AchievementNotificationService
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
    @EnvironmentObject private var fridgeLayoutController: FridgeLayoutController
    @EnvironmentObject var appIconController: AppIconSelectionController
    @EnvironmentObject var dailyAppearanceController: DailyAppearanceController
    @Query private var cans: [Can]
    @Query private var tags: [Tag]
    @Query private var expeditionPacks: [ExpeditionPack]
    @Query private var expeditionItems: [ExpeditionItem]
    @Query private var expeditionAssociations: [GlobalDrinkAssociation]

    @State private var exportURL: URL?
    @State private var exportDocument: ZipExportDocument?
    @State private var exportFilename: String = "sipped-collection.zip"
    @State private var exportError: String?
    @State private var exportCreatedAt: Date?
    @State private var isGeneratingExport: Bool = false
    @State private var showingExporter: Bool = false
    @State private var showingImporter: Bool = false
    @State private var showingExportOptions: Bool = false
    @State private var lastExportSelection: BackupExportSelection = .completeApp
    @State private var pendingImport: ImportAnalysis?
    // Debug UI automation uses this one-shot guard to exercise the real preview without opening
    // the system document picker or touching a normal simulator collection.
    @State private var hasPreparedUITestImportPreview = false
    @State private var importMessage: ImportMessage?
    @State var selectedEditionID: PersistentIdentifier?
    @State private var editingTagID: PersistentIdentifier?
    @State private var editingTagName: String = ""
    @State private var tagsExpanded: Bool = false
    @State private var tagPendingDeletionID: PersistentIdentifier?
    @State private var showingTagDeleteConfirmation: Bool = false
    @State private var showingCollectionDeleteWarning: Bool = false
    @State private var showingCollectionDeleteFinalConfirmation: Bool = false
    @Binding private var navigationPath: [AppRoute]
    @State var showingAppearanceResetConfirmation: Bool = false
    @State private var missingDataExpanded: Bool = false
    @State private var nutritionExpanded: Bool = false
    @State private var defaultsExpanded: Bool = false
    @State private var expeditionsExpanded: Bool = false
    @State private var backupExpanded: Bool = true
    @State private var dangerZoneExpanded: Bool = false
    @State private var achievementNotificationsExpanded: Bool = true
    @State private var notificationDebugExpanded: Bool = false
    @State private var notificationTestMessage: String?
    @State private var showingBrandsAndFridge: Bool = false
    @State private var showingFridgeEditor: Bool = false
    @State private var startsRedBullOnboardingFromImport: Bool = false
    @AppStorage(Can.defaultEstimatedPriceKey) private var defaultEstimatedPrice: Double = 2.0
    @AppStorage(Can.defaultSizeKey) private var defaultSizeRaw: String = CanSize.ml500.rawValue
    @AppStorage(SippedAppTheme.storageKey) var appThemeRaw: String = SippedAppTheme.classic.rawValue
    @AppStorage(SippedThemeMode.storageKey) var themeModeRaw: String = SippedThemeMode.constant.rawValue
    @AppStorage(SippedAppearanceMode.storageKey) var appearanceModeRaw: String = SippedAppearanceMode.system.rawValue
    @AppStorage(DrinkDetailHeaderLayout.storageKey) var detailHeaderLayoutRaw: String = DrinkDetailHeaderLayout.fullHero.rawValue
    @AppStorage(SippedBackgroundMotionPreference.storageKey) var reduceBackgroundMotion: Bool = false
    @AppStorage(SippedImageTintPreference.enabledStorageKey) var imageTintEnabled: Bool = false
    @AppStorage(SippedImageTintPreference.intensityStorageKey) var imageTintIntensity: Double = 0.25
    @AppStorage(CollectionShelfPreference.storageKey) var collectionShelfViewEnabled: Bool = false
    @AppStorage(CollectionShelfFavouriteColour.storageKey) var collectionShelfFavouriteColourRaw: String = CollectionShelfFavouriteColour.defaultValue.rawValue
    @AppStorage(FlavourTagCloudPreference.storageKey) var showFlavourTagCloud: Bool = true
    @AppStorage(AchievementNotificationPreference.normalEnabledKey) private var normalAchievementNotificationsEnabled = false
    @AppStorage(AchievementNotificationPreference.sillyEnabledKey) private var sillyAchievementNotificationsEnabled = false
    @State var draftThemeRaw: String
    let selectedBrandID: BrandID?
    let selectBrand: (BrandID) -> Void
    let showsNavigationChrome: Bool
    let brandsAndFridgePresentationChanged: (Bool) -> Void

    init(
        notificationService: AchievementNotificationService,
        navigationPath: Binding<[AppRoute]>,
        selectedBrandID: BrandID? = .monsterEnergy,
        selectBrand: @escaping (BrandID) -> Void = { _ in },
        showsNavigationChrome: Bool = true,
        brandsAndFridgePresentationChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        // The appearance picker starts from the saved theme, then lets the user try on a draft before applying it.
        // UI-test launches use the named session suite, while production continues to read the
        // ordinary app domain. This keeps even the initial theme draft isolated from personal data.
        _draftThemeRaw = State(initialValue: SippedProcessDefaults.current.string(forKey: SippedAppTheme.storageKey) ?? SippedAppTheme.classic.rawValue)
        _achievementNotificationService = ObservedObject(wrappedValue: notificationService)
        _navigationPath = navigationPath
        self.selectedBrandID = selectedBrandID
        self.selectBrand = selectBrand
        self.showsNavigationChrome = showsNavigationChrome
        self.brandsAndFridgePresentationChanged = brandsAndFridgePresentationChanged
    }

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

    var selectedThemeMode: Binding<SippedThemeMode> {
        Binding(
            get: { SippedThemeMode(rawValue: themeModeRaw) ?? .constant },
            set: { themeModeRaw = $0.rawValue }
        )
    }

    var draftTheme: Binding<SippedAppTheme> {
        Binding(
            get: { SippedAppTheme(rawValue: draftThemeRaw) ?? selectedTheme.wrappedValue },
            set: { draftThemeRaw = $0.rawValue }
        )
    }

    var previewTheme: SippedAppTheme {
        draftTheme.wrappedValue
    }

    var hasPendingThemeChange: Bool {
        draftThemeRaw != appThemeRaw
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

    var selectedCollectionShelfFavouriteColour: Binding<CollectionShelfFavouriteColour> {
        Binding(
            get: { CollectionShelfFavouriteColour.resolve(collectionShelfFavouriteColourRaw) },
            set: { collectionShelfFavouriteColourRaw = $0.rawValue }
        )
    }

    var selectedDetailHeaderLayout: Binding<DrinkDetailHeaderLayout> {
        Binding(
            get: { DrinkDetailHeaderLayout(rawValue: detailHeaderLayoutRaw) ?? .fullHero },
            set: { detailHeaderLayoutRaw = $0.rawValue }
        )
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

    private var activeMissingDataCategory: MissingDataCategory? {
        // Detail navigation from a maintenance list keeps the same matching set so next/previous stays focused.
        navigationPath.compactMap { destination in
            if case .missingData(_, let categoryRaw) = destination {
                return MissingDataCategory(rawValue: categoryRaw)
            }
            return nil
        }.last
    }

    private var settingsCanNavigationPath: Binding<[Can]> {
        Binding(
            get: {
                // CanDetailView expects a can-only path; the settings stack also contains maintenance routes.
                navigationPath.compactMap { destination in
                    guard case .drink(let brandID, let backupID) = destination else { return nil }
                    return uniqueTrackingRecord(brandID: brandID, backupID: backupID, in: cans)
                }
            },
            set: { newPath in
                navigationPath.removeAll(where: \AppRoute.isDrink)
                navigationPath.append(contentsOf: newPath.map {
                    .drink(brandID: $0.resolvedBrandID, backupID: $0.backupID)
                })
            }
        )
    }

    var selectedEdition: Tag? {
        if let selectedEditionID,
           let tag = editionTags.first(where: { $0.persistentModelID == selectedEditionID }) {
            return tag
        }
        return editionTags.first
    }

    private enum ImportMessage: Identifiable {
        case success(added: Int, replaced: Int, skipped: Int, offersRedBullSetup: Bool)
        case failure(String)

        var id: String {
            switch self {
            case .success(let added, let replaced, let skipped, let offersRedBullSetup):
                "success-\(added)-\(replaced)-\(skipped)-\(offersRedBullSetup)"
            case .failure(let s): "failure-\(s)"
            }
        }
    }

    var body: some View {
        Group {
            if showsNavigationChrome {
                navigableSettingsScreen
            } else {
                settingsScreenContent
            }
        }
        .sippedThemeTint()
        .sippedThemeResponsive()
        // Keep the settings screen on the committed app theme so only the preview card shows the draft palette.
        .onChange(of: appThemeRaw) {
            // External theme changes should reset any uncommitted preview instead of leaving a stale draft selected.
            draftThemeRaw = appThemeRaw
        }
        .task {
            await achievementNotificationService.refreshAuthorisationStatus()
            consumeBrandManagementRoute()
            #if DEBUG
            prepareUITestImportPreviewIfRequested()
            #endif
        }
        .onChange(of: navigationPath) { _, _ in consumeBrandManagementRoute() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await achievementNotificationService.refreshAuthorisationStatus() }
        }
        .onChange(of: normalAchievementNotificationsEnabled) { _, enabled in
            guard enabled else { return }
            Task { await achievementNotificationService.requestAuthorisationIfNeeded() }
        }
        .onChange(of: sillyAchievementNotificationsEnabled) { _, enabled in
            guard enabled else { return }
            Task { await achievementNotificationService.requestAuthorisationIfNeeded() }
        }
        .sheet(
            isPresented: $showingBrandsAndFridge,
            onDismiss: { startsRedBullOnboardingFromImport = false }
        ) {
            // The sheet owns a draft until Done, so swiping it away or choosing Cancel cannot
            // partially persist enablement, visibility or order changes.
            BrandsAndFridgeSettingsView(
                controller: brandPreferencesController,
                footprints: brandDataFootprints,
                initiallyShowsRedBullOnboarding: startsRedBullOnboardingFromImport
            )
        }
        .onChange(of: showingBrandsAndFridge) { _, isPresented in
            // Root pauses process-route draining while this staged editor owns modal focus.
            brandsAndFridgePresentationChanged(isPresented)
        }
        .sheet(isPresented: $showingFridgeEditor) {
            // Layout editing owns copies of both local documents. Dismissing this sheet is
            // therefore equivalent to Cancel and cannot leak a partial visibility or move edit.
            FridgeEditView(
                preferencesController: brandPreferencesController,
                layoutController: fridgeLayoutController
            )
        }
    }

    private var navigableSettingsScreen: some View {
        NavigationStack(path: $navigationPath) {
            settingsScreenContent
                .navigationTitle("Settings")
                .sippedInlineNavigationTitle()
                .navigationDestination(for: AppRoute.self) { destination in
                    settingsDestinationView(for: destination)
                }
                .toolbar {
                    #if os(macOS)
                    // Keep the custom principal title on macOS, where toolbar titles do not inherit
                    // the same inline navigation styling as iOS.
                    ToolbarItem(placement: .principal) {
                        SippedNavigationTitle(title: "Settings")
                    }
                    #endif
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
                .sheet(isPresented: $showingExportOptions) {
                    BackupExportOptionsView(brandIDs: backupBrandIDs) { selection in
                        generateExport(selection: selection)
                    }
                }
                .sheet(item: $pendingImport) { analysis in
                    BackupImportPreviewView(
                        analysis: analysis,
                        onCancel: {
                            pendingImport = nil
                        },
                        onImport: {
                            replacingIDs,
                            replacingExpeditionPackIDs,
                            importsPersonalisation in
                            completeImport(
                                analysis,
                                replacingIDs: replacingIDs,
                                replacingExpeditionPackIDs: replacingExpeditionPackIDs,
                                importsPersonalisation: importsPersonalisation
                            )
                        }
                    )
                }
                .alert(item: $importMessage) { message in
                    switch message {
                    case .success(let added, let replaced, let skipped, let offersRedBullSetup):
                        if offersRedBullSetup {
                            return Alert(
                                title: Text("Import complete"),
                                message: Text(
                                    "\(importSummary(added: added, replaced: replaced, skipped: skipped)) Red Bull data was preserved and remains hidden until you enable the brand."
                                ),
                                primaryButton: .default(Text("Set Up Red Bull")) {
                                    startsRedBullOnboardingFromImport = true
                                    showingBrandsAndFridge = true
                                },
                                secondaryButton: .cancel(Text("Keep Stored & Hidden"))
                            )
                        }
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
    }

    @ViewBuilder
    private func settingsDestinationView(for destination: AppRoute) -> some View {
        switch destination {
        case .missingData(let brandID, let categoryRaw):
            if let category = MissingDataCategory(rawValue: categoryRaw) {
                let brandCans = cans.filter { $0.resolvedBrandID == brandID }
                MissingDataDrinkListView(
                    category: category,
                    drinks: category.matchingCans(in: brandCans),
                    openDrink: { can in
                        SippedHaptics.selection()
                        navigationPath.append(
                            .drink(brandID: can.resolvedBrandID, backupID: can.backupID)
                        )
                    }
                )
            } else {
                UnsupportedAppRouteView(fallbackMessage: "This missing-data category is unavailable.")
            }
        case .drink(let brandID, let backupID):
            if let can = uniqueTrackingRecord(
                brandID: brandID,
                backupID: backupID,
                in: cans
            ) {
                let scopedCans = cans.filter { $0.resolvedBrandID == brandID }
                if brandID == .monsterEnergy {
                    CanDetailView(
                        can: can,
                        cans: activeMissingDataCategory?.matchingCans(in: scopedCans) ?? scopedCans,
                        allCans: scopedCans,
                        navigationPath: settingsCanNavigationPath
                    )
                } else {
                    TrackedBrandDrinkDetailView(can: can)
                }
            } else {
                UnsupportedAppRouteView(fallbackMessage: "This drink is no longer available.")
            }
        case .notificationSettings:
            ScrollView {
                achievementNotificationSettings
                    .padding(24)
                    .frame(maxWidth: 680)
                    .frame(maxWidth: .infinity)
            }
            .sippedScreenBackground()
            .navigationTitle("Achievement Notifications")
            .sippedInlineNavigationTitle()
        case .appearanceSettings:
            ScrollView {
                appearanceSettings
                    .padding(24)
                    .frame(maxWidth: 680)
                    .frame(maxWidth: .infinity)
            }
            .sippedScrollableBottomInset()
            .sippedScreenBackground()
            .navigationTitle("Appearance")
            .sippedInlineNavigationTitle()
            .confirmationDialog(
                "Reset all appearance settings?",
                isPresented: $showingAppearanceResetConfirmation,
                titleVisibility: .visible
            ) {
                Button("Reset All Appearance Settings", role: .destructive) {
                    resetAllAppearanceSettings()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This restores the default theme, icon, drink header, collection presentation, image effects and motion. Your drinks, favourites, logs and other settings are not changed.")
            }
        default:
            UnsupportedAppRouteView(fallbackMessage: "This destination is unavailable in Settings.")
        }
    }

    private func consumeBrandManagementRoute() {
        guard navigationPath.last == .brandManagement else { return }
        // Brand management is intentionally a staged sheet. The typed route is consumed once,
        // then Cancel or interactive dismissal can discard its draft without altering the stack.
        navigationPath.removeLast()
        showingBrandsAndFridge = true
    }

    private var settingsScreenContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Each row is constructed through its own AnyView boundary. Keeping this root
                // type shallow prevents the physical-device Swift metadata decoder from walking
                // the entire Settings screen's deeply nested generic view tree during launch.
                ForEach(visibleSettingsSections) { section in
                    settingsScreenSection(section)
                }
            }
            .padding(28)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        .sippedScrollableBottomInset()
        .sippedScreenBackground()
    }

    private var visibleSettingsSections: [SettingsScreenSection] {
        SettingsScreenSection.allCases.filter { section in
            // Omitting absent conditional rows avoids leaving empty vertical spacing behind.
            if section == .exportError, exportError == nil {
                return false
            }
            #if !DEBUG
            if section == .notificationDebug {
                return false
            }
            #endif
            return true
        }
    }

    private func settingsScreenSection(_ section: SettingsScreenSection) -> AnyView {
        // The dispatcher only calls separately compiled helpers; placing large card builders
        // directly in this switch would recreate the same deeply nested metadata problem here.
        switch section {
        case .collection:
            return collectionSettingsCard
        case .brandsAndFridge:
            return brandsAndFridgeSettingsCard
        case .appearance:
            return appearanceSettingsCard
        case .missingData:
            return missingDataSettingsCard
        case .editionDefaults:
            return editionDefaultsSettingsCard
        case .overallDefaults:
            return overallDefaultsSettingsCard
        case .expeditions:
            return expeditionsSettingsCard
        case .tags:
            return tagsSettingsCard
        case .achievementNotifications:
            return AnyView(achievementNotificationSettings)
        case .notificationDebug:
            #if DEBUG
            return AnyView(notificationDebugSettings)
            #else
            return AnyView(EmptyView())
            #endif
        case .backup:
            return backupSettingsCard
        case .exportError:
            return exportErrorSettingsCard
        case .dangerZone:
            return AnyView(dangerZoneCard)
        }
    }

    private var collectionSettingsCard: AnyView {
        AnyView(
            settingsCard(title: "Collection", systemImage: "square.grid.2x2.fill") {
                HStack(alignment: .top, spacing: 14) {
                    SettingsMetricTile(label: "Cans", value: cans.count, systemImage: "bolt.fill")
                    SettingsMetricTile(label: "Tags", value: tags.count, systemImage: "tag.fill")
                }
            }
        )
    }

    private var brandsAndFridgeSettingsCard: AnyView {
        AnyView(
            settingsCard(title: "Brands & Fridge", systemImage: "refrigerator.fill") {
                Text("Choose which brands you track, which appear in your fridge and their saved order.")
                    .font(.subheadline)
                    .foregroundStyle(SippedThemeColor.secondaryText)

                HStack(spacing: 10) {
                    Label("\(enabledKnownBrandCount) enabled", systemImage: "checkmark.circle.fill")
                    Label("\(visibleKnownBrandCount) visible", systemImage: "eye.fill")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(SippedThemeColor.secondaryText)

                Button {
                    SippedHaptics.selection()
                    showingBrandsAndFridge = true
                } label: {
                    HStack {
                        Label("Manage Brands & Fridge", systemImage: "slider.horizontal.3")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("settings.brands-fridge.manage")
                .accessibilityHint("Opens staged brand enablement, fridge visibility and ordering controls.")

                Button {
                    SippedHaptics.selection()
                    showingFridgeEditor = true
                } label: {
                    HStack {
                        Label("Edit Fridge Layout", systemImage: "square.grid.2x2")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("settings.fridge.edit")
                .accessibilityHint("Opens staged shelf placement, move, hide and restore controls.")
            }
        )
    }

    private var appearanceSettingsCard: AnyView {
        AnyView(
            Button {
                SippedHaptics.selection()
                navigationPath.append(.appearanceSettings)
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "paintpalette.fill")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(SippedThemeColor.accent)
                        .frame(width: 42, height: 42)
                        .background(
                            SippedThemeColor.accent.opacity(0.14),
                            in: RoundedRectangle(cornerRadius: 12)
                        )

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Appearance")
                            .font(.headline)
                            .foregroundStyle(SippedThemeColor.primaryText)
                        Text("Themes, colours, icons and visual preferences")
                            .font(.subheadline)
                            .foregroundStyle(SippedThemeColor.secondaryText)
                            .multilineTextAlignment(.leading)
                    }

                    Spacer(minLength: 0)

                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(SippedThemeColor.primaryText.opacity(0.08), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.appearance.open")
            .accessibilityHint("Opens themes, icons and visual presentation settings.")
        )
    }

    private var missingDataSettingsCard: AnyView {
        AnyView(
            collapsibleSettingsCard(
                title: "Missing Data",
                systemImage: "checklist",
                isExpanded: $missingDataExpanded
            ) {
                if let selectedBrandID {
                    HStack {
                        Text("Brand")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        BrandScopeSwitcher(
                            scope: .brand(selectedBrandID),
                            includesAllEnabled: false,
                            select: { scope in
                                guard case .brand(let brandID) = scope else { return }
                                selectBrand(brandID)
                            },
                            manageBrands: { showingBrandsAndFridge = true }
                        )
                    }

                    MissingDataSettingsSection(brandID: selectedBrandID) { category in
                        SippedHaptics.selection()
                        navigationPath.append(
                            .missingData(brandID: selectedBrandID, categoryRaw: category.rawValue)
                        )
                    }
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("No enabled brands", systemImage: "refrigerator")
                            .font(.headline)
                        Text("Enable a brand before using its missing-data tools.")
                            .font(.subheadline)
                            .foregroundStyle(SippedThemeColor.secondaryText)
                        Button("Manage Brands") { showingBrandsAndFridge = true }
                            .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        )
    }

    private var editionDefaultsSettingsCard: AnyView {
        AnyView(
            collapsibleSettingsCard(
                // The label reflects edition-level nutrition and completion presets.
                title: "Edition Defaults",
                systemImage: "bolt.fill",
                isExpanded: $nutritionExpanded
            ) {
                editionNutritionSettings
            }
        )
    }

    private var overallDefaultsSettingsCard: AnyView {
        AnyView(
            collapsibleSettingsCard(
                // These controls provide app-wide starter values for new cans.
                title: "Overall Defaults",
                systemImage: "slider.horizontal.3",
                isExpanded: $defaultsExpanded
            ) {
                VStack(spacing: 14) {
                    Stepper(value: $defaultEstimatedPrice, in: 0...20, step: 0.05) {
                        HStack(spacing: 12) {
                            Image(systemName: "sterlingsign.circle.fill")
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(SippedThemeColor.accent)
                                .frame(width: 34, height: 34)
                                .background(
                                    SippedThemeColor.accent.opacity(0.14),
                                    in: RoundedRectangle(cornerRadius: 8)
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Default cost")
                                    .font(.caption)
                                    .foregroundStyle(SippedThemeColor.secondaryText)
                                Text(String(format: "£%.2f", defaultEstimatedPrice))
                                    .font(.title3.weight(.bold))
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity)
                    .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Image(systemName: "cylinder.fill")
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(SippedThemeColor.flavourTag)
                                .frame(width: 34, height: 34)
                                .background(
                                    SippedThemeColor.flavourTag.opacity(0.14),
                                    in: RoundedRectangle(cornerRadius: 8)
                                )
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Default size")
                                    .font(.caption)
                                    .foregroundStyle(SippedThemeColor.secondaryText)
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
                    .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
                }
            }
        )
    }

    private var expeditionsSettingsCard: AnyView {
        AnyView(
            collapsibleSettingsCard(
                title: "Expeditions",
                systemImage: "map.fill",
                isExpanded: $expeditionsExpanded
            ) {
                HomeBaseSettingsView(packs: expeditionPacks)
            }
        )
    }

    private var tagsSettingsCard: AnyView {
        AnyView(
            VStack(alignment: .leading, spacing: tagsExpanded ? 14 : 0) {
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        tagsExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Label("Tags", systemImage: "tag.fill")
                            .font(.headline)
                            .foregroundStyle(SippedThemeColor.accent)
                        Spacer()
                        Text("\(tags.count)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(SippedThemeColor.secondaryText)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(SippedThemeColor.secondaryText)
                            .rotationEffect(.degrees(tagsExpanded ? 0 : -90))
                            .animation(
                                .spring(response: 0.3, dampingFraction: 0.8),
                                value: tagsExpanded
                            )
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
            .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(SippedThemeColor.primaryText.opacity(0.08), lineWidth: 1)
            )
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: tagsExpanded)
        )
    }

    private var backupSettingsCard: AnyView {
        AnyView(
            collapsibleSettingsCard(
                title: "Backup & Restore",
                systemImage: "arrow.trianglehead.2.clockwise.rotate.90",
                isExpanded: $backupExpanded
            ) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Create a complete, one-brand or preferences-only backup and import it back into Sipped.")
                        .font(.subheadline)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        SippedHaptics.selection()
                        showingExportOptions = true
                    } label: {
                        SettingsActionLabel(
                            title: isGeneratingExport ? "Generating ZIP Export" : "Generate ZIP Export",
                            subtitle: isGeneratingExport
                                ? "Building your backup in the background."
                                : "Choose exactly which portable data to include.",
                            systemImage: isGeneratingExport ? "hourglass" : "doc.zipper"
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isGeneratingExport)

                    if let exportURL, let exportCreatedAt {
                        exportSuccessCard(exportURL: exportURL, createdAt: exportCreatedAt)
                    }

                    Text("Preview every Sipped backup before merging it. Exact matches skip automatically, while changed stable IDs require your choice.")
                        .font(.subheadline)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        SippedHaptics.selection()
                        showingImporter = true
                    } label: {
                        SettingsActionLabel(
                            title: "Import from ZIP",
                            subtitle: "Select a backup file from Files.",
                            systemImage: "square.and.arrow.down"
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("backup.import.open-picker")
                }
            }
        )
    }

    private var exportErrorSettingsCard: AnyView {
        guard let exportError else {
            return AnyView(EmptyView())
        }
        return AnyView(
            settingsCard(title: "Issue", systemImage: "exclamationmark.triangle") {
                Text(exportError)
                    .foregroundStyle(SippedThemeColor.danger)
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
            }
        )
    }

    private var achievementNotificationSettings: some View {
        collapsibleSettingsCard(
            title: "Achievement Notifications",
            systemImage: "bell.badge.fill",
            isExpanded: $achievementNotificationsExpanded
        ) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Choose which achievement unlocks can appear as system notifications. Achievements will still be tracked and shown inside Sipped when notifications are disabled.")
                    .font(.subheadline)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                Toggle("Normal achievement notifications", isOn: $normalAchievementNotificationsEnabled)
                    .accessibilityHint("Allows system notifications for standard achievement unlocks.")
                Toggle("Silly achievement notifications", isOn: $sillyAchievementNotificationsEnabled)
                    .accessibilityHint("Allows system notifications for silly-rating achievement unlocks.")

                notificationPermissionStatus
            }
        }
    }

    #if DEBUG
    private var notificationDebugSettings: some View {
        // Debug builds expose both categories so their final system presentation can be checked without unlocking data.
        collapsibleSettingsCard(
            title: "Notification Debug",
            systemImage: "wrench.and.screwdriver.fill",
            isExpanded: $notificationDebugExpanded
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Send the same styled notification payload used by real achievement unlocks.")
                    .font(.subheadline)
                    .foregroundStyle(SippedThemeColor.secondaryText)

                HStack(spacing: 10) {
                    notificationTestButton(title: "Test Normal", category: .normal, systemImage: "rosette")
                    notificationTestButton(title: "Test Silly", category: .silly, systemImage: "party.popper.fill")
                }

                if let notificationTestMessage {
                    Text(notificationTestMessage)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }
            }
        }
    }

    private func notificationTestButton(
        title: String,
        category: AchievementNotificationCategory,
        systemImage: String
    ) -> some View {
        Button {
            Task {
                // Route tests through the production notification service so permission and payload behaviour stay representative.
                let sent = await achievementNotificationService.sendTestNotification(for: category)
                notificationTestMessage = sent
                    ? "Test sent. Background Sipped to view the notification presentation."
                    : "Notification permission is unavailable. Check the system status above."
            }
        } label: {
            Label(title, systemImage: systemImage)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .sippedThemeTint(category == .normal ? .accent : .flavourTag)
        .accessibilityHint("Sends a test \(category.rawValue) achievement system notification.")
    }
    #endif

    @ViewBuilder
    private var notificationPermissionStatus: some View {
        switch achievementNotificationService.authorisationStatus {
        case .denied:
            VStack(alignment: .leading, spacing: 10) {
                Label("Notifications are blocked in system settings.", systemImage: "bell.slash.fill")
                    .foregroundStyle(SippedThemeColor.danger)
                Button("Open System Settings") {
                    openNotificationSystemSettings()
                }
                .buttonStyle(.bordered)
                .accessibilityHint("Opens the system settings where Sipped notification permission can be changed.")
            }
        case .authorised, .provisional, .ephemeral:
            Label("System notifications are allowed.", systemImage: "checkmark.circle.fill")
                .font(.footnote)
                .foregroundStyle(SippedThemeColor.accent)
        case .notDetermined:
            Text("Permission will be requested when you enable either option.")
                .font(.footnote)
                .foregroundStyle(SippedThemeColor.secondaryText)
        }
    }

    private func openNotificationSystemSettings() {
        #if os(iOS)
        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
        UIApplication.shared.open(url)
        #elseif os(macOS)
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
        #endif
    }

    private func settingsCard<Content: View>(
        title: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .foregroundStyle(SippedThemeColor.accent)

            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(SippedThemeColor.primaryText.opacity(0.08), lineWidth: 1)
        )
        .sippedThemeResponsive()
    }

    private func collapsibleSettingsCard<Content: View>(
        title: String,
        systemImage: String,
        isExpanded: Binding<Bool>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: isExpanded.wrappedValue ? 14 : 0) {
            Button {
                SippedHaptics.selection()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    isExpanded.wrappedValue.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Label(title, systemImage: systemImage)
                        .font(.headline)
                        .foregroundStyle(SippedThemeColor.accent)

                    Spacer()

                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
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
        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(SippedThemeColor.primaryText.opacity(0.08), lineWidth: 1)
        )
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isExpanded.wrappedValue)
        .sippedThemeResponsive()
    }

    private func exportSuccessCard(exportURL: URL, createdAt: Date) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(SippedThemeColor.onAccent)
                    .frame(width: 42, height: 42)
                    .background(SippedThemeColor.success, in: RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 4) {
                    Text("Backup saved")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(SippedThemeColor.primaryText)
                    Text("Created \(createdAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                    Text(exportFilename)
                        .font(.caption)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 0)
            }

            ShareLink(
                item: exportURL,
                preview: SharePreview("Sipped Collection", image: Image(systemName: "bolt.fill"))
            ) {
                SettingsActionLabel(
                    title: "Open Share Sheet",
                    subtitle: "Send this backup somewhere safe.",
                    systemImage: "square.and.arrow.up"
                )
            }

            HStack(spacing: 10) {
                Button {
                    SippedHaptics.selection()
                    prepareFileExport(from: exportURL)
                } label: {
                    Label("Save Copy", systemImage: "folder")
                        .frame(maxWidth: .infinity)
                }
                .sippedSecondaryAction()

                Button {
                    SippedHaptics.selection()
                    generateExport(selection: lastExportSelection)
                } label: {
                    Label("Export Again", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                }
                .sippedSecondaryAction()
                .disabled(isGeneratingExport)
            }
        }
        .padding(14)
        .background(SippedThemeColor.success.opacity(0.11), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(SippedThemeColor.success.opacity(0.38), lineWidth: 1)
        )
        .sippedThemeResponsive()
    }

    @ViewBuilder
    private var tagsManagementSection: some View {
        if tags.isEmpty {
            Text("No tags yet. Add edition, special, and flavour tags when logging drinks.")
                .font(.subheadline)
                .foregroundStyle(SippedThemeColor.secondaryText)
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
                .foregroundStyle(SippedThemeColor.secondaryText)

            ForEach(tags) { tag in
                tagRow(for: tag)
            }
        }
    }

    private var dangerZoneCard: some View {
        VStack(alignment: .leading, spacing: dangerZoneExpanded ? 14 : 0) {
            Button {
                SippedHaptics.selection()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    dangerZoneExpanded.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Label("Danger Zone", systemImage: "exclamationmark.triangle.fill")
                        .font(.headline)
                        .foregroundStyle(SippedThemeColor.danger)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.danger.opacity(0.85))
                        .rotationEffect(.degrees(dangerZoneExpanded ? 0 : -90))
                }
                .contentShape(Rectangle())
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)

            if dangerZoneExpanded {
            VStack(alignment: .leading, spacing: 12) {
                Text("Delete your entire Sipped collection from this device.")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.primaryText)

                Text("This removes every drink and tag, including photos, ratings, dates, notes, shelves, contexts, and custom values. Export a ZIP backup first unless you are absolutely sure.")
                    .font(.footnote)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                Button(role: .destructive) {
                    SippedHaptics.notification(.warning)
                    showingCollectionDeleteWarning = true
                } label: {
                    SettingsActionLabel(
                        title: "Delete Entire Collection",
                        subtitle: collectionDeleteSummary,
                        systemImage: "trash.fill"
                    )
                }
                .sippedDestructiveAction()
                .disabled(cans.isEmpty && tags.isEmpty)
            }
            .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(SippedThemeColor.danger.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(SippedThemeColor.danger.opacity(0.42), lineWidth: 1.25)
        )
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: dangerZoneExpanded)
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
                    .sippedTextFieldStyle()
                    .onSubmit { commitRename(tag) }
                Button("Done") { commitRename(tag) }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.accent)
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tag.name)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(SippedThemeColor.primaryText)
                    Text(drinkUsageText(for: tag))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }
                Spacer()
                Button {
                    editingTagID = tag.persistentModelID
                    editingTagName = tag.name
                } label: {
                    Image(systemName: "pencil")
                        .font(.footnote)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }
                Button(role: .destructive) {
                    SippedHaptics.notification(.warning)
                    tagPendingDeletionID = tag.persistentModelID
                    showingTagDeleteConfirmation = true
                } label: {
                    Image(systemName: "trash")
                        .font(.footnote)
                        .foregroundStyle(SippedThemeColor.danger.opacity(0.7))
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 8))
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
        do {
            try modelContext.saveWithRollback()
            tagPendingDeletionID = nil
            exportError = nil
        } catch {
            exportError = error.localizedDescription
        }
    }

    private func exportCollectionBeforeDeletion() {
        generateExport(selection: .completeApp, showFileExporterAfterGeneration: true)
    }

    private func deleteEntireCollection() {
        do {
            let cansToDelete = try modelContext.fetch(FetchDescriptor<Can>())
            let tagsToDelete = try modelContext.fetch(FetchDescriptor<Tag>())
            try ExpeditionStore.invalidateAssociations(
                targeting: Set(cansToDelete.map(\.backupID)),
                context: modelContext
            )

            for can in cansToDelete {
                resolveCanFaults(can)
                // The persisted thumbnail cache mirrors photoData, so collection wipes remove cached image files too.
                ThumbnailCache.invalidate(for: can.persistentModelID)
                _ = can.replacePhotoData(with: nil)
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
            try modelContext.saveWithRollback()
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
        guard !trimmed.isEmpty else { return }
        tag.name = trimmed
        do {
            try modelContext.saveWithRollback()
            editingTagID = nil
            editingTagName = ""
            exportError = nil
        } catch {
            exportError = error.localizedDescription
        }
    }

    private func generateExport(
        selection: BackupExportSelection,
        showFileExporterAfterGeneration: Bool = false
    ) {
        guard !isGeneratingExport else { return }
        isGeneratingExport = true
        exportError = nil
        lastExportSelection = selection

        // SwiftData models stay on the main actor; the immutable snapshot can safely cross into the detached export task.
        let snapshot = CollectionExporter.makeSnapshot(
            from: cans,
            tags: tags,
            expeditionPacks: expeditionPacks,
            expeditionAssociations: expeditionAssociations,
            selection: selection,
            brandPreferences: brandPreferencesController.document,
            fridgeLayout: fridgeLayoutController.document,
            appSettings: BackupAppSettings.snapshot(),
            achievementNotificationHistory: AchievementNotificationHistory().backupDocument
        )

        Task {
            do {
                let url = try await Task.detached(priority: .userInitiated) {
                    try CollectionExporter.writeExportFile(snapshot: snapshot)
                }.value
                let completedAt = Date()
                exportURL = url
                exportFilename = url.lastPathComponent
                exportCreatedAt = completedAt
                exportError = nil
                isGeneratingExport = false
                if showFileExporterAfterGeneration {
                    prepareFileExport(from: url)
                }
            } catch {
                exportError = error.localizedDescription
                exportURL = nil
                exportCreatedAt = nil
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
                let analysis = try CollectionImporter.analyze(
                    at: url,
                    existingCans: cans,
                    existingExpeditionPacks: expeditionPacks
                )
                // Every archive receives a complete preview, including conflict-free imports.
                // Nothing mutates until the user confirms this sheet.
                pendingImport = analysis
            } catch {
                importMessage = .failure(error.localizedDescription)
            }
        case .failure(let error):
            importMessage = .failure(error.localizedDescription)
        }
    }

    #if DEBUG
    private func prepareUITestImportPreviewIfRequested() {
        let environment = ProcessInfo.processInfo.environment
        guard environment["SIPPED_UI_TESTING"] == "1",
              environment["SIPPED_TEST_IMPORT_PREVIEW"] == "1",
              !hasPreparedUITestImportPreview else { return }
        hasPreparedUITestImportPreview = true

        do {
            // A structurally proven, empty v12 document is enough to exercise parsing and every
            // preview surface while guaranteeing that confirmation could not add a user record.
            let json = """
            {"version":12,"exportDate":"2026-07-18T00:00:00Z","cans":[],"tagNutrition":[]}
            """
            let fixtureURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("sipped-ui-test-import.json")
            try Data(json.utf8).write(to: fixtureURL, options: .atomic)
            pendingImport = try CollectionImporter.analyze(
                at: fixtureURL,
                existingCans: cans,
                existingExpeditionPacks: expeditionPacks
            )
        } catch {
            importMessage = .failure(error.localizedDescription)
        }
    }
    #endif

    private func completeImport(
        _ analysis: ImportAnalysis,
        replacingIDs: Set<UUID>,
        replacingExpeditionPackIDs: Set<UUID>,
        importsPersonalisation: Bool
    ) {
        let previousPreferences = brandPreferencesController.document
        let previousLayout = fridgeLayoutController.document
        let previousSettings = BackupAppSettings.snapshot()
        let history = AchievementNotificationHistory()
        let previousHistory = history.backupDocument
        var appliedPreferences: BrandPreferencesDocument?
        var appliedLayout: FridgeLayoutDocument?
        var appliedSettings = false
        var appliedHistory = false

        do {
            if importsPersonalisation, let personalisation = analysis.export.personalisation {
                let mergedPreferences = personalisation.mergingBrandPreferences(
                    into: previousPreferences
                )
                let mergedLayoutDraft = try personalisation.mergingFridgeLayout(
                    into: previousLayout
                )
                let mergedLayout = FridgeLayoutEditor().normalised(
                    preferences: mergedPreferences,
                    layout: mergedLayoutDraft
                )
                // Preflight both compare-and-swap stores before publishing either one. If a later
                // stage fails, the catch block restores these exact pre-import documents.
                try brandPreferencesController.preflightCommit(expectedSource: previousPreferences)
                try fridgeLayoutController.preflightCommit(expectedSource: previousLayout)
                if mergedPreferences != previousPreferences {
                    try brandPreferencesController.commit(
                        mergedPreferences,
                        expectedSource: previousPreferences
                    )
                    appliedPreferences = mergedPreferences
                }
                if mergedLayout != previousLayout {
                    try fridgeLayoutController.commit(
                        mergedLayout,
                        expectedSource: previousLayout
                    )
                    appliedLayout = mergedLayout
                }
                if let appSettings = personalisation.appSettings {
                    try appSettings.apply()
                    dailyAppearanceController.reloadFromDefaults(
                        profile: DailyAppearanceAccessibilityProfile(
                            increasedContrast: colorSchemeContrast == .increased
                        )
                    )
                    appliedSettings = true
                }
            }
            if let importedHistory = analysis.export.achievementNotificationHistory {
                try history.mergeBackupDocument(importedHistory)
                appliedHistory = true
            }

            _ = try CollectionImporter.execute(
                analysis,
                replacingIDs: replacingIDs,
                replacingExpeditionPackIDs: replacingExpeditionPackIDs,
                context: modelContext,
                existingTags: tags
            )
            // Import success is only shown after every new/updated model is durable on disk.
            try modelContext.saveWithRollback()
            achievementNotificationService.suppressNextTransitionForExternalDataChange()
            pendingImport = nil
            importMessage = .success(
                added: analysis.newCans.count,
                replaced: replacingIDs.count + replacingExpeditionPackIDs.count,
                skipped: analysis.exactDuplicateCount
                    + analysis.duplicates.count - replacingIDs.count
                    + analysis.exactExpeditionPackCount
                    + analysis.expeditionPackConflicts.count
                    - replacingExpeditionPackIDs.count,
                offersRedBullSetup: RedBullOnboardingPolicy.shouldOfferAfterImport(
                    importedBrandIDRaws: importedBrandIDRaws(in: analysis.export),
                    redBullIsEnabled: brandPreferencesController.document
                        .preference(for: .redBull)?.isEnabled == true
                )
            )
        } catch {
            // SwiftData's rollback removes all unsaved inserts and relationship edits. Portable
            // settings live in separate stores, so compensate each published stage in reverse.
            modelContext.rollback()
            var recoveryFailures: [String] = []
            if appliedHistory {
                do { try history.replaceWithBackupDocument(previousHistory) }
                catch { recoveryFailures.append("notification history") }
            }
            if appliedSettings {
                do {
                    try previousSettings.apply()
                    dailyAppearanceController.reloadFromDefaults(
                        profile: DailyAppearanceAccessibilityProfile(
                            increasedContrast: colorSchemeContrast == .increased
                        )
                    )
                }
                catch { recoveryFailures.append("app settings") }
            }
            if let appliedLayout {
                do {
                    try fridgeLayoutController.commit(
                        previousLayout,
                        expectedSource: appliedLayout
                    )
                } catch {
                    recoveryFailures.append("fridge layout")
                    fridgeLayoutController.enterTransactionRecoveryState(
                        restoring: previousLayout,
                        detail: "Backup recovery could not verify the fridge layout. Relaunch Sipped before editing it again."
                    )
                }
            }
            if let appliedPreferences {
                do {
                    try brandPreferencesController.commit(
                        previousPreferences,
                        expectedSource: appliedPreferences
                    )
                } catch {
                    recoveryFailures.append("brand preferences")
                    brandPreferencesController.enterTransactionRecoveryState(
                        restoring: previousPreferences,
                        detail: "Backup recovery could not verify brand preferences. Relaunch Sipped before editing them again."
                    )
                }
            }
            let recoveryDetail = recoveryFailures.isEmpty
                ? ""
                : " Sipped could not verify recovery of \(recoveryFailures.joined(separator: ", ")). Relaunch and review those settings before making more changes."
            importMessage = .failure(error.localizedDescription + recoveryDetail)
        }
    }

    private func importSummary(added: Int, replaced: Int, skipped: Int) -> String {
        let addedText = "Added \(added) new can\(added == 1 ? "" : "s")."
        guard replaced > 0 || skipped > 0 else { return addedText }
        return "\(addedText) Replaced \(replaced) duplicate\(replaced == 1 ? "" : "s") and skipped \(skipped)."
    }

    private func importedBrandIDRaws(in export: CollectionExport) -> [String?] {
        let expeditionBrands = export.expeditions.map { payload in
            payload.packs.flatMap { pack in
                [pack.brandIDRaw] + pack.items.map(\.brandIDRaw)
            } + payload.associations.map(\.brandIDRaw)
        } ?? []
        // Only explicit backup fields are inspected; legacy display names never become identity.
        return export.cans.map(\.brandIDRaw)
            + export.tagNutrition.map(\.brandIDRaw)
            + expeditionBrands
    }

    private var brandDataFootprints: [BrandID: BrandDataFootprint] {
        // Compute one lightweight index for the sheet instead of repeatedly filtering every model
        // for every brand row. Global special tags intentionally do not belong to any footprint.
        BrandDataFootprint.makeIndex(
            cans: cans,
            tags: tags,
            expeditionPacks: expeditionPacks,
            expeditionItems: expeditionItems,
            associations: expeditionAssociations
        )
    }

    private var backupBrandIDs: [BrandID] {
        var IDs = Set(BrandRegistry.supported.allBrands.map(\.id))
        IDs.formUnion(brandPreferencesController.document.brands.map(\.id))
        IDs.formUnion(cans.map(\.resolvedBrandID))
        IDs.formUnion(tags.compactMap { $0.brandIDRaw.map(BrandID.init(rawValue:)) })
        IDs.formUnion(expeditionPacks.compactMap(\.resolvedBrandID))
        IDs.formUnion(expeditionAssociations.compactMap(\.resolvedBrandID))
        return IDs.sorted { lhs, rhs in
            let lhsOrder = BrandRegistry.supported.definition(for: lhs)?.defaultOrder ?? Int.max
            let rhsOrder = BrandRegistry.supported.definition(for: rhs)?.defaultOrder ?? Int.max
            return lhsOrder == rhsOrder ? lhs.rawValue < rhs.rawValue : lhsOrder < rhsOrder
        }
    }

    private var enabledKnownBrandCount: Int {
        brandPreferencesController.document.brands.filter {
            $0.isEnabled && BrandRegistry.supported.definition(for: $0.id) != nil
        }.count
    }

    private var visibleKnownBrandCount: Int {
        brandPreferencesController.document.brands.filter {
            $0.isEnabled && $0.isVisibleInFridge
                && BrandRegistry.supported.definition(for: $0.id) != nil
        }.count
    }
}


#Preview {
    @Previewable @State var path: [AppRoute] = []
    SettingsView(
        notificationService: AchievementNotificationService(),
        navigationPath: $path,
        selectBrand: { _ in }
    )
        .environmentObject(BrandPreferencesController(
            document: .defaultDocument(legacyThemeRawID: SippedAppTheme.classic.rawValue)
        ))
        .environmentObject(FridgeLayoutController(
            document: .defaultDocument(preferences: .defaultDocument())
        ))
        .environmentObject(AppIconSelectionController())
        .environmentObject(DailyAppearanceController())
        .modelContainer(
            for: [Can.self, Tag.self, ExpeditionPack.self, ExpeditionItem.self, GlobalDrinkAssociation.self],
            inMemory: true
        )
}
