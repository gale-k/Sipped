import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import Combine
import os
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

private enum SettingsScreenSection: Int, CaseIterable, Identifiable {
    // CaseIterable preserves this declaration order, which is also the visible Settings order.
    case collection
    case brandsAndFridge
    case appearance
    case statsLayout
    case defaults
    case tags
    case missingData
    case expeditions
    case notifications
    case appleHealth
    // These controls share one discovery card because they all manage the app's stored data.
    case dataManagement

    var id: Int { rawValue }
}

private enum SettingsScrollTarget {
    // A named target remains stable even as Settings sections are expanded or reordered.
    static let exportSuccess = "settings-backup-export-success"
}

// Detached analysis reports through this MainActor relay. Operation IDs prevent a cancelled,
// superseded worker from overwriting progress or results belonging to a newer file selection.
private final class BackupRestoreProgressRelay: ObservableObject {
    @Published private(set) var progress: BackupRestoreOperationProgress?
    private var operationID: UUID?

    func begin(_ operationID: UUID, progress: BackupRestoreOperationProgress) {
        self.operationID = operationID
        self.progress = progress
    }

    func update(_ progress: BackupRestoreOperationProgress, for operationID: UUID) {
        guard self.operationID == operationID else { return }
        self.progress = progress
    }

    func finish(_ operationID: UUID) {
        guard self.operationID == operationID else { return }
        self.operationID = nil
        progress = nil
    }

    func isCurrent(_ operationID: UUID) -> Bool {
        self.operationID == operationID
    }

    nonisolated func reportAnalysis(
        _ analysisProgress: BackupRestoreAnalysisProgress,
        operationID: UUID
    ) {
        Task { @MainActor [weak self] in
            self?.update(.analysis(analysisProgress), for: operationID)
        }
    }

    nonisolated func reportCommit(
        completed: Int,
        total: Int,
        operationID: UUID
    ) {
        Task { @MainActor [weak self] in
            self?.update(
                .applying(completed: completed, total: total),
                for: operationID
            )
        }
    }

    nonisolated func reportSaving(operationID: UUID) {
        Task { @MainActor [weak self] in
            self?.update(.saving, for: operationID)
        }
    }
}

// A private restore context can be prepared safely across awaits, but a different context saving
// the same store would invalidate its preview assumptions. This lock is touched synchronously by
// NotificationCenter on whichever queue performed the save and read on MainActor before commit.
private final class BackupRestoreStoreChangeMonitor: @unchecked Sendable {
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

struct SettingsView: View {
    // Appearance lives in a companion file and uses this context's container to save portable
    // preferences without sharing the screen's pending SwiftData transaction.
    @Environment(\.modelContext) var modelContext
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorSchemeContrast) var colorSchemeContrast
    @Environment(\.sippedAccessibilityOverride) var accessibilityOverride
    @Environment(\.dynamicTypeSize) var dynamicTypeSize
    @ObservedObject private var achievementNotificationService: AchievementNotificationService
    @ObservedObject private var settingsTaxonomyIndex: SettingsTaxonomyIndexStore
    @EnvironmentObject var brandPreferencesController: BrandPreferencesController
    @EnvironmentObject private var fridgeLayoutController: FridgeLayoutController
    @EnvironmentObject var appIconController: AppIconSelectionController
    @EnvironmentObject var dailyAppearanceController: DailyAppearanceController
    @EnvironmentObject private var cloudAdoptionController: SippedCloudAdoptionController
    @Query private var cans: [Can]
    @Query private var tags: [Tag]
    @Query private var expeditionPacks: [ExpeditionPack]
    @Query private var expeditionItems: [ExpeditionItem]
    @Query private var expeditionAssociations: [GlobalDrinkAssociation]
    @Query private var drinkFamilies: [DrinkFamily]
    @Query private var packagingVariants: [PackagingVariant]
    @Query private var packagingVariantLinks: [PackagingVariantLink]
    @Query private var photoAttachments: [CanPhotoAttachment]
    @Query private var voiceNoteAttachments: [CanVoiceNoteAttachment]
    @Query private var smartShelfMutations: [SmartShelfMutation]

    @State private var exportURL: URL?
    @State private var exportDocument: ZipExportDocument?
    @State private var exportFilename: String = "sipped-backup.zip"
    @State private var exportError: String?
    @State private var exportCreatedAt: Date?
    @State private var isGeneratingExport: Bool = false
    @State private var showingExporter: Bool = false
    @State private var showingBackupPicker: Bool = false
    @State private var showingExportOptions: Bool = false
    @State private var lastExportSelection: BackupExportSelection = .completeApp
    @State private var pendingBackupRestore: BackupRestoreAnalysis?
    @StateObject private var backupRestoreProgressRelay = BackupRestoreProgressRelay()
    @State private var backupAnalysisTask: Task<Void, Never>?
    @State private var backupRestoreTask: Task<Void, Never>?
    // A sheet and an alert cannot reliably become active in the same SwiftUI presentation pass.
    // Keep the completed result until the preview has fully dismissed, then present it in onDismiss.
    @State private var deferredBackupRestoreMessage: BackupRestoreMessage?
    // Debug UI automation uses this one-shot guard to exercise the real preview without opening
    // the system document picker or touching a normal simulator collection.
    @State private var hasPreparedUITestBackupRestorePreview = false
    // Each Settings presentation owns its own rendered-frame gate. The Root-owned index may stay
    // warm across tab switches, but a required rebuild must never compete with the new first frame.
    @State private var hasPresentedSettingsFrame = false
    // A value-only token joins the initiating tap to destination frame probes without making the
    // Tags or Missing Data content observe timing state or retain any SwiftData model.
    @State private var taxonomyPerformanceTransition: SettingsTaxonomyPerformanceTransition?
    @State private var backupRestoreMessage: BackupRestoreMessage?
    @State var selectedEditionID: PersistentIdentifier?
    // Defaults deliberately start without a scope so changing a value can never accidentally
    // target whichever brand happened to be active elsewhere in the app.
    @State var defaultsBrandID: BrandID?
    @State private var brandDefaultsError: String?
    @State private var showingCollectionDeleteWarning: Bool = false
    @State private var showingCollectionDeleteFinalConfirmation: Bool = false
    @Binding private var navigationPath: [AppRoute]
    // Missing Data rows are live SwiftData objects. Retaining the tapped store identity lets
    // the destination resolve that exact record even when malformed legacy data duplicated a
    // backup UUID; the persisted route itself remains durable and value-only.
    @State private var trackingSelectionHint: TrackingRouteSelectionHint?
    @State var showingAppearanceResetConfirmation: Bool = false
    // Theme persistence failures stay on the Appearance page so the user is never told an
    // uncommitted preview was applied successfully.
    @State var appearanceErrorMessage: String?
    @State private var dangerZoneExpanded: Bool = false
    @State private var achievementNotificationsExpanded: Bool = true
    @State private var notificationDebugExpanded: Bool = false
    @State private var notificationTestMessage: String?
    @State private var showingFridgeEditor: Bool = false
    @State private var showingCloudAuthorityConfirmation = false
    @State private var showingCloudLocalRestoreConfirmation = false
    @State private var showingAdditionalLocalDataReview = false
    @AppStorage(Can.defaultEstimatedPriceKey) private var defaultEstimatedPrice: Double = 2.0
    @AppStorage(Can.defaultSizeKey) private var defaultSizeRaw: String = CanSize.ml500.rawValue
    @AppStorage(BrandDefaultsStore.storageKey) private var brandDefaultsData: Data = Data()
    @AppStorage(SippedAppTheme.storageKey) var appThemeRaw: String = SippedAppTheme.classic.rawValue
    @AppStorage(SippedThemeMode.storageKey) var themeModeRaw: String = SippedThemeMode.constant.rawValue
    @AppStorage(SippedAppearanceMode.storageKey) var appearanceModeRaw: String = SippedAppearanceMode.system.rawValue
    @AppStorage(DrinkDetailHeaderLayout.storageKey) var detailHeaderLayoutRaw: String = DrinkDetailHeaderLayout.fullHero.rawValue
    @AppStorage(SippedBackgroundMotionPreference.storageKey) var reduceBackgroundMotion: Bool = false
    @AppStorage(SippedImageTintPreference.enabledStorageKey) var imageTintEnabled: Bool = false
    @AppStorage(SippedImageTintPreference.intensityStorageKey) var imageTintIntensity: Double = 0.25
    @AppStorage(CollectionShelfPreference.storageKey) var collectionShelfViewEnabled: Bool = false
    @AppStorage(CollectionShelfFavouriteColour.storageKey) var collectionShelfFavouriteColourRaw: String = CollectionShelfFavouriteColour.defaultValue.rawValue
    // The default-on AppStorage binding is the only writable UI for the shared wishlist feature
    // preference; RootView republishes changes through the environment to every presentation.
    @AppStorage(WishlistFeaturePreference.storageKey) var wishlistFeaturesEnabled =
        WishlistFeaturePreference.defaultValue
    @AppStorage(AchievementNotificationPreference.normalEnabledKey) private var normalAchievementNotificationsEnabled = false
    @AppStorage(AchievementNotificationPreference.sillyEnabledKey) private var sillyAchievementNotificationsEnabled = false
    @State var draftThemeRaw: String
    let selectedBrandID: BrandID?
    let selectBrand: (BrandID) -> Void
    let showsNavigationChrome: Bool
    let brandsAndFridgePresentationChanged: (Bool) -> Void

    init(
        notificationService: AchievementNotificationService,
        settingsTaxonomyIndex: SettingsTaxonomyIndexStore,
        navigationPath: Binding<[AppRoute]>,
        selectedBrandID: BrandID? = nil,
        selectBrand: @escaping (BrandID) -> Void = { _ in },
        showsNavigationChrome: Bool = true,
        brandsAndFridgePresentationChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        // The appearance picker starts from the saved theme, then lets the user try on a draft before applying it.
        // UI-test launches use the named session suite, while production continues to read the
        // ordinary app domain. This keeps even the initial theme draft isolated from personal data.
        _draftThemeRaw = State(initialValue: SippedProcessDefaults.current.string(forKey: SippedAppTheme.storageKey) ?? SippedAppTheme.classic.rawValue)
        _achievementNotificationService = ObservedObject(wrappedValue: notificationService)
        _settingsTaxonomyIndex = ObservedObject(wrappedValue: settingsTaxonomyIndex)
        _navigationPath = navigationPath
        self.selectedBrandID = selectedBrandID
        self.selectBrand = selectBrand
        self.showsNavigationChrome = showsNavigationChrome
        self.brandsAndFridgePresentationChanged = brandsAndFridgePresentationChanged
    }

    // A private UI-test override exercises the same high-contrast decisions without asking UIKit
    // to mutate accessibility settings while a NavigationStack is mounting.
    var effectiveColorSchemeContrast: ColorSchemeContrast {
        accessibilityOverride.increasedContrast.map { $0 ? .increased : .standard }
            ?? colorSchemeContrast
    }

    var selectedEditionAutoTotal: Int {
        guard let edition = selectedEdition else { return 1 }
        // Relationship identity keeps equal Edition names in different brands independent.
        let inEdition = cans.filter { can in
            can.editionTags.contains { $0.persistentModelID == edition.persistentModelID }
        }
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

    func completionTotalBinding() -> Binding<Int> {
        Binding(
            get: { selectedEdition?.completionTotal ?? selectedEditionAutoTotal },
            set: { selectedEdition?.completionTotal = $0 }
        )
    }

    var editionTags: [Tag] {
        tags
            .filter { tag in
                tag.kind == .edition
                    && defaultsBrandID.map { tag.brandIDRaw == $0.rawValue } ?? false
            }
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
        CanNavigationPathBindingAdapter.binding(
            appRoutes: $navigationPath,
            resolveCan: { brandID, backupID in
                // Settings can contain maintenance ancestors, so only drink routes are projected.
                uniqueTrackingRecord(
                    brandID: brandID,
                    backupID: backupID,
                    selectionHint: trackingSelectionHint,
                    in: cans
                )
            },
            didSetCanPath: { newPath in
                // Preserve duplicate-record selection while the adapter performs one typed write.
                trackingSelectionHint = newPath.last.map(TrackingRouteSelectionHint.init(can:))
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

    private enum BackupRestoreMessage: Identifiable {
        case success(added: Int, replaced: Int, skipped: Int, recoveryFilename: String?)
        case failure(String)

        var id: String {
            switch self {
            case .success(let added, let replaced, let skipped, let recoveryFilename):
                "success-\(added)-\(replaced)-\(skipped)-\(recoveryFilename ?? "none")"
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
        .overlay(alignment: .topLeading) {
            // Index capture waits for this display-link callback so Settings can commit its first
            // material frame before any relationship metadata is faulted from SwiftData.
            SippedRenderedFrameProbe {
                hasPresentedSettingsFrame = true
            }
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
        .onAppear {
            settingsTaxonomyIndex.bindPrimaryContext(modelContext)
        }
        .task(id: settingsTaxonomySyncRequest) {
            await refreshSettingsTaxonomyIndex(for: settingsTaxonomySyncRequest)
        }
        // Keep the settings screen on the committed app theme so only the preview card shows the draft palette.
        .onChange(of: appThemeRaw) {
            // External theme changes should reset any uncommitted preview instead of leaving a stale draft selected.
            draftThemeRaw = appThemeRaw
        }
        .task {
            await achievementNotificationService.refreshAuthorisationStatus()
            await cloudAdoptionController.refreshAccount()
            #if DEBUG
            prepareUITestBackupRestorePreviewIfRequested()
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task {
                await achievementNotificationService.refreshAuthorisationStatus()
                await cloudAdoptionController.refreshAccount()
            }
        }
        .onChange(of: normalAchievementNotificationsEnabled) { _, enabled in
            guard enabled else { return }
            Task { await achievementNotificationService.requestAuthorisationIfNeeded() }
        }
        .onChange(of: sillyAchievementNotificationsEnabled) { _, enabled in
            guard enabled else { return }
            Task { await achievementNotificationService.requestAuthorisationIfNeeded() }
        }
        .sheet(isPresented: $showingFridgeEditor) {
            // Layout editing owns copies of both local documents. Dismissing this sheet is
            // therefore equivalent to Cancel and cannot leak a partial visibility or move edit.
            FridgeEditView(
                preferencesController: brandPreferencesController,
                layoutController: fridgeLayoutController
            )
        }
        .sheet(isPresented: $showingAdditionalLocalDataReview) {
            if let review = cloudAdoptionController.additionalLocalDataReview {
                SippedAdditionalLocalDataReviewView(
                    review: review,
                    isImporting: cloudAdoptionController.isPerformingAction,
                    cancel: {
                        cloudAdoptionController.dismissAdditionalLocalDataReview()
                        showingAdditionalLocalDataReview = false
                    },
                    confirm: { replacesPortablePreferences in
                        cloudAdoptionController.importReviewedAdditionalLocalData(
                            replacingPortablePreferences: replacesPortablePreferences
                        )
                        Task {
                            while cloudAdoptionController.isPerformingAction {
                                try? await Task.sleep(for: .milliseconds(100))
                            }
                            if cloudAdoptionController.additionalLocalDataReview == nil {
                                showingAdditionalLocalDataReview = false
                            }
                        }
                    }
                )
            }
        }
        .confirmationDialog(
            "Use this device for the first iCloud copy?",
            isPresented: $showingCloudAuthorityConfirmation,
            titleVisibility: .visible
        ) {
            Button("Use This Device as Initial Copy") {
                cloudAdoptionController.confirmThisDeviceIsAuthoritative()
            }
            Button("Keep On This Device") {
                cloudAdoptionController.cancel()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Sipped will first refresh and verify a v13 ZIP backup, then add this device's stable V4 records to your private iCloud database once. Other devices must restore before uploading any separate local data.")
        }
        .confirmationDialog(
            "Restore the previous local copy?",
            isPresented: $showingCloudLocalRestoreConfirmation,
            titleVisibility: .visible
        ) {
            Button("Use Previous Local Copy", role: .destructive) {
                cloudAdoptionController.restorePreviousLocalCopy()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This changes which preserved store Sipped opens. It does not delete or reset any iCloud records.")
        }
    }

    private var navigableSettingsScreen: some View {
        NavigationStack(path: $navigationPath) {
            settingsScreenContent
                .navigationTitle("Settings")
                .sippedInlineNavigationTitle()
                .navigationDestination(for: AppRoute.self) { destination in
                    // A stable erased boundary prevents destination-builder preferences from
                    // publishing several navigation requests while this stack first mounts.
                    AnyView(settingsDestinationView(for: destination))
                }
                .toolbar {
                    // Root Fridge and Settings both use this shared title view so their centred
                    // navigation titles have identical typography on every supported platform.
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
                .fileImporter(isPresented: $showingBackupPicker, allowedContentTypes: [.sippedZip]) { result in
                    handleBackupSelection(result)
                }
                .sheet(isPresented: $showingExportOptions) {
                    BackupExportOptionsView(brandIDs: backupBrandIDs) { selection in
                        generateExport(selection: selection)
                    }
                }
                .sheet(item: $pendingBackupRestore, onDismiss: presentDeferredBackupRestoreMessage) { analysis in
                    BackupRestorePreviewView(
                        analysis: analysis,
                        progress: backupRestoreProgressRelay.progress,
                        onCancel: {
                            if backupRestoreProgressRelay.progress?.isCancellable == true {
                                cancelBackupRestoreOperation()
                            } else if backupRestoreProgressRelay.progress == nil {
                                pendingBackupRestore = nil
                            }
                        },
                        onRestore: {
                            replacingIDs,
                            replacingExpeditionPackIDs,
                            replacingPackagingConflictIDs,
                            restoresPersonalisation,
                            restoreMode in
                            startBackupRestore(
                                analysis,
                                replacingIDs: replacingIDs,
                                replacingExpeditionPackIDs: replacingExpeditionPackIDs,
                                replacingPackagingConflictIDs: replacingPackagingConflictIDs,
                                restoresPersonalisation: restoresPersonalisation,
                                mode: restoreMode
                            )
                        }
                    )
                }
                .alert(item: $backupRestoreMessage) { message in
                    switch message {
                    case .success(let added, let replaced, let skipped, let recoveryFilename):
                        return Alert(
                            title: Text("Restore complete"),
                            message: Text(
                                restoreSummary(
                                    added: added,
                                    replaced: replaced,
                                    skipped: skipped,
                                    recoveryFilename: recoveryFilename
                                )
                            ),
                            dismissButton: .default(Text("OK"))
                        )
                    case .failure(let detail):
                        return Alert(
                            title: Text("Restore failed"),
                            message: Text(detail),
                            dismissButton: .default(Text("OK"))
                        )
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
                    Text("This cannot be undone inside Sipped. It deletes every drink and tag currently in the app, including photos, ratings, dates, notes, shelves, contexts, and custom values. Apple Health entries are kept and can be managed separately in Settings → Apple Health on your iPhone.")
                }
                .overlay {
                    if pendingBackupRestore == nil,
                       let progress = backupRestoreProgressRelay.progress {
                        BackupRestoreProgressOverlay(
                            progress: progress,
                            onCancel: cancelBackupRestoreOperation
                        )
                    }
                }
                .onDisappear {
                    // Leaving Settings is equivalent to cancelling only before mutation begins.
                    // A non-cancellable restore is allowed to finish its atomic transaction.
                    if backupRestoreProgressRelay.progress?.isCancellable == true {
                        cancelBackupRestoreOperation()
                    }
                }
        }
    }

    @ViewBuilder
    private func settingsDestinationView(for destination: AppRoute) -> some View {
        switch destination {
        case .expeditionSettings:
            expeditionSettingsPage
        case .expeditions(let brandID) where settingsBrandIsEnabled(brandID):
            ExpeditionPacksView(
                brandID: brandID,
                openPack: {
                    navigationPath.append(
                        .expeditionPack(brandID: brandID, instanceID: $0.instanceID)
                    )
                },
                openLinks: { navigationPath.append(.globalDrinkLinks(brandID)) }
            )
        case .expeditionPack(let brandID, let instanceID) where settingsBrandIsEnabled(brandID):
            if let pack = expeditionPacks.first(where: {
                $0.instanceID == instanceID && $0.resolvedBrandID == brandID
            }) {
                ExpeditionPackDetailView(
                    pack: pack,
                    openCan: {
                        navigationPath.append(
                            .drink(brandID: $0.resolvedBrandID, backupID: $0.backupID)
                        )
                    },
                    openLinks: { navigationPath.append(.globalDrinkLinks(brandID)) }
                )
            } else {
                UnsupportedAppRouteView(
                    fallbackMessage: "This expedition pack is no longer available."
                )
            }
        case .globalDrinkLinks(let brandID) where settingsBrandIsEnabled(brandID):
            GlobalDrinkLinksView(brandID: brandID)
        case .missingDataSettings:
            missingDataSettingsPage
        case .missingData(let brandID, let categoryRaw):
            let showsStories = brandPreferencesController.document
                .displaySettings(for: brandID).showsStories
            if let category = MissingDataCategory(rawValue: categoryRaw),
               category.isAvailable(showsStories: showsStories) {
                MissingDataDrinkListView(
                    category: category,
                    drinks: settingsTaxonomyIndex.snapshot
                        .missingCanIDs(brandID: brandID, category: category)
                        .compactMap(settingsTaxonomyIndex.can(for:)),
                    isIndexReady: settingsTaxonomyIndex.snapshot.isReady,
                    openDrink: { can in
                        SippedHaptics.selection()
                        // Capture identity before mutating NavigationPath so SwiftUI's destination
                        // builder can resolve the exact row from the complete store query.
                        trackingSelectionHint = TrackingRouteSelectionHint(can: can)
                        navigationPath.append(
                            .drink(brandID: can.resolvedBrandID, backupID: can.backupID)
                        )
                    }
                )
                .accessibilityIdentifier("settings.page.missing-data.\(category.rawValue)")
                .overlay(alignment: .topLeading) {
                    if category == .image {
                        taxonomyPerformanceOverlay(for: .missingImage)
                    }
                }
            } else {
                UnsupportedAppRouteView(fallbackMessage: "This missing-data category is unavailable.")
            }
        case .drink(let brandID, let backupID):
            if let can = uniqueTrackingRecord(
                brandID: brandID,
                backupID: backupID,
                selectionHint: trackingSelectionHint,
                in: cans
            ) {
                let scopedCans = cans.filter { $0.resolvedBrandID == brandID }
                CanDetailView(
                    can: can,
                    cans: activeMissingDataCategory.map { category in
                        settingsTaxonomyIndex.snapshot.isReady
                            ? settingsTaxonomyIndex.snapshot
                                .missingCanIDs(brandID: brandID, category: category)
                                .compactMap(settingsTaxonomyIndex.can(for:))
                            : [can]
                    } ?? scopedCans,
                    allCans: scopedCans,
                    navigationPath: settingsCanNavigationPath
                )
            } else {
                UnsupportedAppRouteView(fallbackMessage: "This drink is no longer available.")
            }
        case .notificationSettings:
            SippedSettingsPage(
                title: "Notifications",
                accessibilityIdentifier: "settings.page.notifications"
            ) {
                // Both notification tools retain their existing bindings while sharing the same
                // direct disclosure-heading presentation as every other destination section.
                achievementNotificationSettings
                #if DEBUG
                SippedSettingsSectionDivider()
                notificationDebugSettings
                #endif
            }
        case .dataManagementSettings:
            dataManagementSettingsPage
        case .appearanceSettings:
            SippedSettingsPage(
                title: "Appearance",
                accessibilityIdentifier: "settings.page.appearance"
            ) {
                SippedSettingsSection(
                    title: "Visual Preferences",
                    subtitle: "Themes, icons and presentation throughout Sipped"
                ) {
                    appearanceSettings
                }
            }
            .confirmationDialog(
                "Reset all appearance settings?",
                isPresented: $showingAppearanceResetConfirmation,
                titleVisibility: .visible
            ) {
                // Restoring defaults is reversible through the same controls, so the confirmation
                // remains neutral instead of borrowing irreversible deletion semantics.
                Button("Reset All Appearance Settings") {
                    resetAllAppearanceSettings()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This restores the default theme, icon, drink header, collection presentation, image effects and motion. Your drinks, favourites, logs and other settings are not changed.")
            }
            .alert(
                "Couldn’t Apply Theme",
                isPresented: Binding(
                    get: { appearanceErrorMessage != nil },
                    set: { if !$0 { appearanceErrorMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) {
                    appearanceErrorMessage = nil
                }
            } message: {
                Text(appearanceErrorMessage ?? "Sipped could not save this theme.")
            }
        case .brandManagement:
            // The stable route opens the canonical combined destination. Its Manage Brands row
            // then pushes the existing staged editor as a child page, preserving deep links that
            // intentionally target Brand & Fridge rather than the editor itself.
            BrandAndFridgeSettingsView(
                brandPreferencesController: brandPreferencesController,
                brandDataFootprints: brandDataFootprints,
                brandEditorPresentationChanged: brandsAndFridgePresentationChanged,
                editFridge: { showingFridgeEditor = true }
            )
        case .tagsSettings:
            TagsSettingsView(
                selectedBrandID: selectedBrandID,
                indexSnapshot: settingsTaxonomyIndex.snapshot,
                resolveTag: settingsTaxonomyIndex.tag(for:)
            )
            .overlay(alignment: .topLeading) {
                taxonomyPerformanceOverlay(for: .tags)
            }
        case .drinkTagsSettings:
            DrinkTagsSettingsView(
                selectedBrandID: selectedBrandID,
                indexSnapshot: settingsTaxonomyIndex.snapshot,
                resolveTag: settingsTaxonomyIndex.tag(for:)
            )
        case .contextTagsSettings:
            ContextTagsSettingsView(indexSnapshot: settingsTaxonomyIndex.snapshot)
        case .defaultsSettings:
            defaultsSettingsPage
        case .overallDefaultsSettings, .editionDefaultsSettings:
            // Historical deep links now land on the scoped page so neither legacy route can bypass
            // the required brand choice.
            defaultsSettingsPage
        default:
            UnsupportedAppRouteView(fallbackMessage: "This destination is unavailable in Settings.")
        }
    }

    private var settingsScreenContent: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: SippedPrimaryContentLayout.sectionSpacing) {
                    // Each row is constructed through its own AnyView boundary. Keeping this root
                    // type shallow prevents the physical-device Swift metadata decoder from walking
                    // the entire Settings screen's deeply nested generic view tree during launch.
                    ForEach(visibleSettingsSections) { section in
                        settingsScreenSection(section)
                    }
                }
                .sippedPrimaryContentLayout()
            }
            // The floating tab bar overlays the bottom edge on iPhone. The export-success target
            // needs enough scroll room to bring both its buttons above that persistent control.
            .sippedScrollableBottomInset(SippedScrollableChrome.floatingTabBarClearance)
            .onChange(of: exportCreatedAt) { _, createdAt in
                guard createdAt != nil else { return }
                withAnimation(.easeInOut) {
                    proxy.scrollTo(SettingsScrollTarget.exportSuccess, anchor: .bottom)
                }
            }
        }
        .sippedScreenBackground()
    }

    private var visibleSettingsSections: [SettingsScreenSection] {
        // Keep unsupported platforms' Settings unchanged while ordinary drink logging stays available.
        SettingsScreenSection.allCases.filter { $0 != .appleHealth || CaffeineHealthController.shared.client.isAvailable }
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
        case .statsLayout:
            return statsLayoutSettingsCard
        case .missingData:
            return missingDataSettingsCard
        case .defaults:
            return defaultsSettingsCard
        case .expeditions:
            return expeditionsSettingsCard
        case .tags:
            return tagsSettingsCard
        case .notifications:
            return notificationsSettingsCard
        case .appleHealth:
            return appleHealthSettingsCard
        case .dataManagement:
            return dataManagementSettingsCard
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
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("settings.collection")
        )
    }

    private var brandsAndFridgeSettingsCard: AnyView {
        AnyView(
            settingsDestinationCard(
                title: "Brand & Fridge",
                subtitle: "Brand management, fridge style and organisation",
                systemImage: "refrigerator.fill"
            ) {
                navigationPath.append(.brandManagement)
            }
            .accessibilityIdentifier("settings.brand-fridge.open")
            .accessibilityHint("Opens all brand and fridge settings.")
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
                        .foregroundStyle(SippedThemeColor.accentText)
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
                .padding(SippedPrimaryContentLayout.cardPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .sippedPrimaryCardStyle()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.appearance.open")
            .accessibilityHint("Opens themes, icons and visual presentation settings.")
        )
    }

    private var statsLayoutSettingsCard: AnyView {
        AnyView(
            NavigationLink {
                StatsLayoutSettingsView()
            } label: {
                settingsDestinationCardLabel(
                    title: "Stats Layout",
                    subtitle: "Reorder or hide groups on the Stats page",
                    systemImage: "chart.bar.doc.horizontal"
                )
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded { SippedHaptics.selection() })
            .accessibilityIdentifier("settings.stats-layout.open")
            .accessibilityHint("Opens Stats section order and visibility settings.")
        )
    }

    private var appleHealthSettingsCard: AnyView {
        // Health enablement stays on this device, outside the portable Settings document.
        AnyView(NavigationLink {
            CaffeineHealthSettingsView()
        } label: {
            settingsDestinationCardLabel(title: "Apple Health", subtitle: "Review and log caffeine from consumed drinks",
                                         systemImage: "heart.text.clipboard")
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings.apple-health.open"))
    }

    private var missingDataSettingsCard: AnyView {
        AnyView(
            settingsDestinationCard(
                title: "Missing Data",
                subtitle: "Review drinks with incomplete collection details",
                systemImage: "checklist"
            ) {
                beginTaxonomyPerformanceTransition(to: .missingData)
                navigationPath.append(.missingDataSettings)
            }
            .accessibilityIdentifier("settings.missing-data.open")
            .accessibilityHint("Opens missing collection detail tools.")
        )
    }

    private var missingDataSettingsPage: some View {
        SippedSettingsPage(
            title: "Missing Data",
            accessibilityIdentifier: "settings.page.missing-data"
        ) {
            if let selectedBrandID {
                // Keep brand selection on the destination page so counts and category routes always
                // describe the same active brand, now inside the shared labelled picker treatment.
                SippedSettingsControlSection(
                    title: "Brand",
                    subtitle: "Pick which brand’s incomplete collection details to review"
                ) {
                    Menu {
                        ForEach(enabledSettingsBrands) { brand in
                            Button {
                                // Reuse the root brand-selection callback so the collection and
                                // Missing Data continue to share one active brand source of truth.
                                selectBrand(brand.id)
                            } label: {
                                if selectedBrandID == brand.id {
                                    Label(brand.resolvedDisplayName(), systemImage: "checkmark")
                                } else {
                                    Text(brand.resolvedDisplayName())
                                }
                            }
                        }
                    } label: {
                        // Defaults, Tags and Missing Data now render the exact same value label,
                        // chevron, padding and multiline Dynamic Type behaviour.
                        SippedSettingsMenuValueLabel(value: settingsBrandName(selectedBrandID))
                    }
                    .accessibilityIdentifier("brand-scope.switcher")
                    .accessibilityLabel("Active brand: \(settingsBrandName(selectedBrandID))")
                    .accessibilityHint("Opens the brand menu.")
                }

                SippedSettingsSectionDivider()

                SippedSettingsSection(
                    title: "Collection Details",
                    subtitle: "Review incomplete details for \(settingsBrandName(selectedBrandID))"
                ) {
                    SippedSettingsContentCard {
                        MissingDataSettingsSection(
                            brandID: selectedBrandID,
                            showsStories: brandPreferencesController.document
                                .displaySettings(for: selectedBrandID).showsStories,
                            indexSnapshot: settingsTaxonomyIndex.snapshot
                        ) { category in
                            if category == .image {
                                beginTaxonomyPerformanceTransition(to: .missingImage)
                            }
                            SippedHaptics.selection()
                            navigationPath.append(
                                .missingData(brandID: selectedBrandID, categoryRaw: category.rawValue)
                            )
                        }
                    }
                }
            } else {
                SippedSettingsSection(
                    title: "Brand",
                    subtitle: "Missing-data tools require an enabled brand"
                ) {
                    SippedSettingsContentCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("No enabled brands", systemImage: "refrigerator")
                                .font(.headline)
                            Text("Enable a brand before using its missing-data tools.")
                                .font(.subheadline)
                                .foregroundStyle(SippedThemeColor.secondaryText)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .overlay(alignment: .topLeading) {
            taxonomyPerformanceOverlay(for: .missingData)
        }
    }

    private var defaultsSettingsCard: AnyView {
        AnyView(
            settingsDestinationCard(
                title: "Defaults",
                subtitle: "Overall and edition-specific starter values",
                systemImage: "slider.horizontal.3"
            ) {
                navigationPath.append(.defaultsSettings)
            }
            .accessibilityIdentifier("settings.defaults.open")
            .accessibilityHint("Opens overall and edition defaults.")
        )
    }

    // Both groups stay on one page, but no control exists until the person explicitly chooses its
    // stable brand identity. This prevents an app-wide selection from silently redirecting edits.
    private var defaultsSettingsPage: some View {
        SippedSettingsPage(
            title: "Defaults",
            accessibilityIdentifier: "settings.page.defaults"
        ) {
            defaultsBrandPicker

            if let defaultsBrandID {
                SippedSettingsSectionDivider()

                SippedSettingsSection(
                    title: "Overall Defaults",
                    subtitle: "Starter price and can size for \(settingsBrandName(defaultsBrandID))"
                ) {
                    overallDefaultsControls(for: defaultsBrandID)
                }

                SippedSettingsSectionDivider()

                SippedSettingsSection(
                    title: "Edition Defaults",
                    subtitle: "Texture, nutrition and completion totals for \(settingsBrandName(defaultsBrandID))"
                ) {
                    editionNutritionSettings
                }
            } else {
                SippedSettingsContentCard {
                    Label(
                        "Choose a brand to edit its overall and edition defaults.",
                        systemImage: "arrow.up.circle.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.secondaryText)
                }
            }

            if let brandDefaultsError {
                SippedSettingsContentCard {
                    Label(brandDefaultsError, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.dangerText)
                }
            }
        }
        .onChange(of: defaultsBrandID) { _, _ in
            // SwiftData identities are store-local and edition tags are brand-owned, so a scope
            // change must discard the previous edition selection before rendering the new list.
            selectedEditionID = nil
            brandDefaultsError = nil
        }
    }

    private var defaultsBrandPicker: some View {
        SippedSettingsControlSection(
            title: "Brand",
            subtitle: "Pick which brand these defaults belong to"
        ) {
            Menu {
                Button {
                    // The explicit assignment preserves the original optional Picker binding while
                    // allowing the visible label to grow beyond Picker's fixed internal height.
                    defaultsBrandID = nil
                } label: {
                    if defaultsBrandID == nil {
                        Label("Choose a brand", systemImage: "checkmark")
                    } else {
                        Text("Choose a brand")
                    }
                }

                ForEach(enabledSettingsBrands) { brand in
                    Button {
                        defaultsBrandID = brand.id
                    } label: {
                        if defaultsBrandID == brand.id {
                            Label(brand.resolvedDisplayName(), systemImage: "checkmark")
                        } else {
                            Text(brand.resolvedDisplayName())
                        }
                    }
                }
            } label: {
                SippedSettingsMenuValueLabel(
                    value: defaultsBrandID.map(settingsBrandName) ?? "Choose a brand"
                )
            }
            .accessibilityIdentifier("settings.defaults.brand")
            .accessibilityLabel("Brand")
            .accessibilityValue(defaultsBrandID.map(settingsBrandName) ?? "Choose a brand")
            .accessibilityHint("Selects the brand whose overall and edition defaults are shown.")
        }
    }

    private func overallDefaultsControls(for brandID: BrandID) -> some View {
        VStack(spacing: 14) {
            Stepper(value: defaultEstimatedPriceBinding(for: brandID), in: 0...20, step: 0.05) {
                HStack(spacing: 12) {
                    Image(systemName: "sterlingsign.circle.fill")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.accentText)
                        .frame(width: 34, height: 34)
                        .background(
                            SippedThemeColor.accent.opacity(0.14),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Default cost")
                            .font(.caption)
                            .foregroundStyle(SippedThemeColor.secondaryText)
                        Text(String(format: "£%.2f", defaultValues(for: brandID).estimatedPrice))
                            .font(.title3.weight(.bold))
                    }
                }
            }
            .accessibilityHint("Sets the estimated price used when a drink has no custom price.")
            .accessibilityIdentifier("settings.defaults.price")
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
                        Text(defaultValues(for: brandID).size.rawValue)
                            .font(.title3.weight(.bold))
                    }
                }
                Picker("Default Size", selection: defaultSizeBinding(for: brandID)) {
                    ForEach(CanSize.allCases) { size in
                        Text(size.rawValue).tag(size)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("settings.defaults.size")
                .accessibilityHint("Sets the size used when a drink has no custom size.")
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func settingsBrandName(_ brandID: BrandID) -> String {
        // One display-name helper serves every scoped Settings destination without coupling the
        // shared presentation components to the brand preferences controller.
        brandPreferencesController.document.displayName(for: brandID)
    }

    private var decodedBrandDefaults: BrandDefaultsDocument {
        (try? BrandDefaultsStore.decode(brandDefaultsData)) ?? BrandDefaultsDocument()
    }

    func defaultValues(for brandID: BrandID) -> BrandDefaultValues {
        decodedBrandDefaults.values(
            for: brandID,
            legacyMonsterValues: BrandDefaultValues(
                estimatedPrice: defaultEstimatedPrice,
                sizeRaw: defaultSizeRaw
            )
        )
    }

    private func defaultEstimatedPriceBinding(for brandID: BrandID) -> Binding<Double> {
        Binding(
            get: { defaultValues(for: brandID).estimatedPrice },
            set: { newPrice in
                updateDefaultValues(
                    for: brandID,
                    mutation: { values, price in values.estimatedPrice = price },
                    value: newPrice
                )
            }
        )
    }

    private func defaultSizeBinding(for brandID: BrandID) -> Binding<CanSize> {
        Binding(
            get: { defaultValues(for: brandID).size },
            set: { newSize in
                updateDefaultValues(
                    for: brandID,
                    mutation: { values, size in values.sizeRaw = size.rawValue },
                    value: newSize
                )
            }
        )
    }

    func updateDefaultValues<Value>(
        for brandID: BrandID,
        mutation: (inout BrandDefaultValues, Value) -> Void,
        value: Value
    ) {
        do {
            var document = try BrandDefaultsStore.decode(brandDefaultsData)
            var values = defaultValues(for: brandID)
            mutation(&values, value)
            try document.setValues(values, for: brandID)
            brandDefaultsData = try BrandDefaultsStore.encode(document)
            brandDefaultsError = nil
        } catch {
            // Keep the last verified bytes untouched and explain the failed save beside the controls.
            brandDefaultsError = error.localizedDescription
        }
    }

    private var expeditionsSettingsCard: AnyView {
        AnyView(
            settingsDestinationCard(
                title: "Expeditions",
                subtitle: "Home Base and brand expedition packs",
                systemImage: "map.fill"
            ) {
                navigationPath.append(.expeditionSettings)
            }
            .accessibilityIdentifier("settings.expeditions.open")
            .accessibilityHint("Opens Home Base and expedition pack settings.")
        )
    }

    private var enabledSettingsBrands: [BrandPreference] {
        // Only enabled brands can own active expedition routes, matching the collection surface.
        brandPreferencesController.document.orderedBrands.filter(\.isEnabled)
    }

    private func settingsBrandIsEnabled(_ brandID: BrandID) -> Bool {
        brandPreferencesController.document.preference(for: brandID)?.isEnabled == true
    }

    private var expeditionSettingsPage: some View {
        SippedSettingsPage(
            title: "Expeditions",
            accessibilityIdentifier: "settings.page.expeditions"
        ) {
            SippedSettingsSection(
                title: "Home Base",
                subtitle: "Choose the country or region used for expedition context"
            ) {
                SippedSettingsContentCard {
                    HomeBaseSettingsView(packs: expeditionPacks)
                }
            }

            SippedSettingsSectionDivider()

            SippedSettingsSection(
                title: "Expedition Packs",
                subtitle: "Import, replace or manage packs for each enabled brand"
            ) {
                SippedSettingsContentCard {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Choose a brand to import, replace or manage its expedition packs.")
                            .font(.subheadline)
                            .foregroundStyle(SippedThemeColor.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)

                        if enabledSettingsBrands.isEmpty {
                            Text("Enable a brand before adding an expedition pack.")
                                .font(.subheadline)
                                .foregroundStyle(SippedThemeColor.secondaryText)
                        } else {
                            VStack(spacing: 10) {
                                ForEach(enabledSettingsBrands) { brand in
                                    let brandPacks = ExpeditionStore.packs(
                                        for: brand.id,
                                        among: expeditionPacks
                                    )
                                    Button {
                                        SippedHaptics.selection()
                                        navigationPath.append(.expeditions(brand.id))
                                    } label: {
                                        SettingsActionLabel(
                                            title: brand.resolvedDisplayName(),
                                            subtitle: expeditionBrandSubtitle(packCount: brandPacks.count),
                                            systemImage: "map.fill"
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier(
                                        "settings.expeditions.brand.\(brand.id.rawValue)"
                                    )
                                    .accessibilityHint(
                                        "Opens expedition packs and import tools for this brand."
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func expeditionBrandSubtitle(packCount: Int) -> String {
        if packCount == 0 { return "No packs yet • Add an expedition" }
        return "\(packCount) pack\(packCount == 1 ? "" : "s") • Add or manage"
    }

    private var tagsSettingsCard: AnyView {
        AnyView(
            settingsDestinationCard(
                title: "Tags",
                subtitle: "Drink tags, moods and occasions",
                systemImage: "tag.fill"
            ) {
                beginTaxonomyPerformanceTransition(to: .tags)
                navigationPath.append(.tagsSettings)
            }
            .accessibilityIdentifier("settings.tags.open")
            .accessibilityHint("Opens drink and context tag management.")
        )
    }

    private var notificationsSettingsCard: AnyView {
        AnyView(
            settingsDestinationCard(
                title: "Notifications",
                subtitle: "Achievement alerts and system permission",
                systemImage: "bell.badge.fill"
            ) {
                // Reuse the stable route used by notification deep links so every entry point
                // lands on the same page and retains the existing AppStorage-backed controls.
                navigationPath.append(.notificationSettings)
            }
            .accessibilityIdentifier("settings.notifications.open")
            .accessibilityHint("Opens achievement notification preferences and tools.")
        )
    }

    private func settingsDestinationCard(
        title: String,
        subtitle: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            SippedHaptics.selection()
            action()
        } label: {
            settingsDestinationCardLabel(
                title: title,
                subtitle: subtitle,
                systemImage: systemImage
            )
        }
        .buttonStyle(.plain)
    }

    private func settingsDestinationCardLabel(
        title: String,
        subtitle: String,
        systemImage: String
    ) -> some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.title3.weight(.bold))
                .foregroundStyle(SippedThemeColor.accentText)
                .frame(width: 42, height: 42)
                .background(
                    SippedThemeColor.accent.opacity(0.14),
                    in: RoundedRectangle(cornerRadius: 12)
                )
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(SippedThemeColor.primaryText)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SippedThemeColor.secondaryText)
        }
        .padding(SippedPrimaryContentLayout.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sippedPrimaryCardStyle()
    }

    private func beginTaxonomyPerformanceTransition(
        to destination: SettingsTaxonomyPerformanceDestination
    ) {
        if let active = taxonomyPerformanceTransition {
            // Retire an interrupted route before reusing the single Settings-owned trace slot.
            SettingsTaxonomyPerformanceTrace.cancelTransition(active)
        }
        taxonomyPerformanceTransition = SettingsTaxonomyPerformanceTrace.beginTransition(
            to: destination
        )
    }

    private func taxonomyPerformanceOverlay(
        for destination: SettingsTaxonomyPerformanceDestination
    ) -> some View {
        SettingsTaxonomyTransitionPerformanceOverlay(
            transition: taxonomyPerformanceTransition,
            destination: destination,
            isIndexReady: settingsTaxonomyIndex.snapshot.isReady
        )
    }

    private var dataManagementSettingsCard: AnyView {
        AnyView(
            settingsDestinationCard(
                title: "Data Management",
                subtitle: "iCloud sync, backups, restore and destructive actions",
                systemImage: "externaldrive.connected.to.line.below"
            ) {
                // A single route keeps the Settings overview compact while the destination page
                // reuses the existing stateful cards without changing their behaviour.
                navigationPath.append(.dataManagementSettings)
            }
            .accessibilityIdentifier("settings.data-management.open")
            .accessibilityHint("Opens iCloud sync, backup and restore, and danger zone settings.")
        )
    }

    private var dataManagementSettingsPage: some View {
        SippedSettingsPage(
            title: "Data Management",
            accessibilityIdentifier: "settings.page.data-management"
        ) {
            SippedSettingsSection(
                title: "iCloud Sync",
                subtitle: "Review this device’s sync availability and adoption state"
            ) {
                SippedSettingsContentCard {
                    cloudSyncSettingsContent
                }
            }

            SippedSettingsSectionDivider()

            SippedSettingsSection(
                title: "Backup & Restore",
                subtitle: "Create, save, preview and restore portable Sipped backups"
            ) {
                SippedSettingsContentCard {
                    backupSettingsContent
                }
            }

            if exportError != nil {
                SippedSettingsSectionDivider()

                SippedSettingsSection(
                    title: "Issue",
                    subtitle: "The most recent backup action needs attention"
                ) {
                    SippedSettingsContentCard {
                        exportErrorSettingsContent
                    }
                }
            }

            SippedSettingsSectionDivider()

            SippedSettingsSection(
                title: "Data Safety",
                subtitle: "Export first and review irreversible collection actions carefully"
            ) {
                // The red disclosure remains a deliberate semantic exception inside the shared
                // direct hierarchy because its only operation permanently deletes stored data.
                dangerZoneCard
            }
        }
    }

    private var backupSettingsContent: some View {
        // Backup and restore controls retain their original state and actions while the destination
        // now owns the shared heading and card shell around them.
        VStack(alignment: .leading, spacing: 12) {
            Text("Create a complete, one-brand or preferences-only backup and restore it into Sipped. Data currently available on this device.")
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

            Text("Preview every Sipped backup before merging or replacing its scope. Exact sync-ID matches never create blind duplicates.")
                .font(.subheadline)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                SippedHaptics.selection()
                showingBackupPicker = true
            } label: {
                SettingsActionLabel(
                    title: "Restore Backup",
                    subtitle: "Select a Sipped v13, v14, v15 or v16 ZIP backup from Files.",
                    systemImage: "square.and.arrow.down"
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("backup.restore.open-picker")
        }
    }

    private var cloudSyncSettingsContent: some View {
        // The adoption controller remains the sole source of sync state; only its visual container
        // has moved into the shared Settings section contract.
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if cloudAdoptionController.isPerformingCloudAction {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: cloudSyncStatusSymbol)
                        .foregroundStyle(cloudSyncStatusColour)
                }
                Text(cloudAdoptionController.statusTitle)
                    .font(.headline)
            }

            Text(cloudAdoptionController.statusDetail)
                .font(.subheadline)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            if shouldShowCloudSyncActivity {
                cloudSyncActivityStatus
            }

            cloudSyncActions

            Text("iCloud synchronises your current private collection; it is not a point-in-time backup. Manual ZIP Backup & Restore remains available on this page, regardless of sync state.")
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.icloud-sync")
    }

    private var shouldShowCloudSyncActivity: Bool {
        // Keep a previous successful timestamp visible after a pause or sign-out, while an active
        // cloud replica with no evidence yet gets an explicit honest "not recorded" state.
        cloudAdoptionController.lastSuccessfulCloudTransferAt != nil
            || cloudAdoptionController.state == .available
            || cloudAdoptionController.state == .additionalLocalData
    }

    private var cloudSyncActivityStatus: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Last successful iCloud transfer", systemImage: "arrow.triangle.2.circlepath.icloud")
                .font(.subheadline.weight(.semibold))

            Text(cloudSyncActivityValue)
                .font(.subheadline)
                .foregroundStyle(SippedThemeColor.secondaryText)

            Text("Based on this device's latest completed iCloud import or upload; it does not confirm that every device is up to date.")
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("settings.icloud-sync.last-activity")
    }

    private var cloudSyncActivityValue: String {
        guard let activityAt = cloudAdoptionController.lastSuccessfulCloudTransferAt else {
            // "Not recorded" also covers cached-replica verification, which is safe to use but is
            // not proof that a managed transfer completed during this installation's observation.
            return "Not recorded on this device yet"
        }
        return activityAt.formatted(date: .abbreviated, time: .shortened)
    }

    @ViewBuilder
    private var cloudSyncActions: some View {
        switch cloudAdoptionController.state {
        case .localOnly, .awaitingAuthority:
            Button {
                cloudAdoptionController.requestAuthorityConfirmation()
                showingCloudAuthorityConfirmation = true
            } label: {
                SettingsActionLabel(
                    title: "Set Up iCloud Sync",
                    subtitle: "Confirm this device before the one-time initial upload.",
                    systemImage: "icloud.and.arrow.up"
                )
            }
            .buttonStyle(.plain)
            .disabled(cloudAdoptionController.isPerformingAction)
            .accessibilityIdentifier("settings.icloud-sync.start")
        case .paused:
            Button {
                cloudAdoptionController.resume()
            } label: {
                SettingsActionLabel(
                    title: "Resume Sync Setup",
                    subtitle: "Recheck the account and continue from the saved checkpoint.",
                    systemImage: "arrow.clockwise.icloud"
                )
            }
            .buttonStyle(.plain)
            .disabled(cloudAdoptionController.isPerformingAction)

            Button {
                showingCloudLocalRestoreConfirmation = true
            } label: {
                SettingsActionLabel(
                    title: "Use Previous Local Copy",
                    subtitle: "Return to the preserved local V4 store without deleting cloud data.",
                    systemImage: "internaldrive"
                )
            }
            .buttonStyle(.plain)
            .disabled(cloudAdoptionController.isPerformingAction)
        case .additionalLocalData:
            Button {
                cloudAdoptionController.prepareAdditionalLocalDataReview()
                showingAdditionalLocalDataReview =
                    cloudAdoptionController.additionalLocalDataReview != nil
            } label: {
                SettingsActionLabel(
                    title: "Review Local Data",
                    subtitle: "Nothing uploads until you explicitly confirm this separate copy.",
                    systemImage: "doc.text.magnifyingglass"
                )
            }
            .buttonStyle(.plain)
            .disabled(cloudAdoptionController.isPerformingAction)
            .accessibilityIdentifier("settings.icloud-sync.review-local")
        case .available:
            Button {
                // Immediate haptic feedback confirms the row accepted the tap before CloudKit
                // returns; the controller then owns the longer-lived progress and result state.
                SippedHaptics.selection()
                Task {
                    await cloudAdoptionController.refreshAccount(source: .userInitiated)
                }
            } label: {
                SettingsActionLabel(
                    title: cloudAdoptionController.isRefreshingAccount
                        ? "Checking iCloud Account"
                        : "Check iCloud Account",
                    subtitle: cloudAdoptionController.isRefreshingAccount
                        ? "Contacting iCloud to verify the current account."
                        : "Refresh availability without forcing a sync or claiming completion.",
                    systemImage: "person.crop.circle.badge.checkmark"
                )
            }
            .buttonStyle(.plain)
            .disabled(cloudAdoptionController.isRefreshingAccount)
            .accessibilityIdentifier("settings.icloud-sync.check-account")
            .accessibilityValue(cloudAccountCheckAccessibilityValue)
            .accessibilityHint(
                "Checks whether Sipped can access the current iCloud account without forcing synchronisation."
            )
        default:
            Button("Cancel Setup") {
                cloudAdoptionController.cancel()
            }
            .buttonStyle(.bordered)
            .disabled(!cloudAdoptionController.isPerformingAction)
        }

        if let backupURL = cloudAdoptionController.safetyBackupURL {
            ShareLink(item: backupURL) {
                Label("Save Verified Safety Backup", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.bordered)
        }
    }

    private var cloudSyncStatusSymbol: String {
        if cloudAdoptionController.managedExportFailureMessage != nil {
            return "exclamationmark.icloud.fill"
        }
        return switch cloudAdoptionController.state {
        case .available: "checkmark.icloud.fill"
        case .paused: "exclamationmark.icloud.fill"
        case .additionalLocalData: "person.crop.circle.badge.exclamationmark"
        case .localOnly, .awaitingAuthority: "internaldrive.fill"
        default: "icloud.fill"
        }
    }

    private var cloudAccountCheckAccessibilityValue: String {
        if cloudAdoptionController.isRefreshingAccount {
            return "Checking"
        }
        guard let result = cloudAdoptionController.lastAccountCheck else {
            return "Not checked yet"
        }
        let outcome = switch result.snapshot {
        case .available: "Available"
        case .noAccount: "Signed out"
        case .restricted: "Restricted"
        case .temporarilyUnavailable: "Temporarily unavailable"
        case .couldNotDetermine: "Could not determine"
        }
        // VoiceOver receives the same paired result and completion evidence as the visible status.
        return "\(outcome), last checked at \(result.completedAt.formatted(date: .omitted, time: .shortened))"
    }

    private var cloudSyncStatusColour: SippedThemeColor {
        if cloudAdoptionController.managedExportFailureMessage != nil {
            return SippedThemeColor.dangerText
        }
        return switch cloudAdoptionController.state {
        case .available: SippedThemeColor.accent
        case .paused, .additionalLocalData: SippedThemeColor.dangerText
        default: SippedThemeColor.secondaryText
        }
    }

    private var exportErrorSettingsContent: some View {
        // The caller presents this view only while an error exists, avoiding a competing optional
        // card path while keeping the detailed export message unchanged.
        Text(exportError ?? "The backup action could not be completed.")
            .foregroundStyle(SippedThemeColor.dangerText)
            .font(.footnote)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var achievementNotificationSettings: some View {
        SippedSettingsDisclosureSection(
            title: "Achievement Notifications",
            subtitle: "Choose which achievement unlocks can reach the system",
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
        SippedSettingsDisclosureSection(
            title: "Notification Debug",
            subtitle: "Send representative notification payloads while testing",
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
                    .foregroundStyle(SippedThemeColor.dangerText)
                SippedSettingsActionButton(
                    title: "Open System Settings",
                    systemImage: "gearshape.fill",
                    kind: .primary
                ) {
                    // The platform URL and permission flow remain owned by the existing helper;
                    // this is the section's primary recovery action rather than a destructive one.
                    openNotificationSystemSettings()
                }
                .accessibilityHint("Opens the system settings where Sipped notification permission can be changed.")
            }
        case .authorised, .provisional, .ephemeral:
            Label("System notifications are allowed.", systemImage: "checkmark.circle.fill")
                .font(.footnote)
                .foregroundStyle(SippedThemeColor.accentText)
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
                .foregroundStyle(SippedThemeColor.accentText)

            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(SippedPrimaryContentLayout.cardPadding)
        .sippedPrimaryCardStyle()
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
        .id(SettingsScrollTarget.exportSuccess)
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
                        .foregroundStyle(SippedThemeColor.dangerText)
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

                SippedSettingsActionButton(
                    title: "Delete Entire Collection",
                    subtitle: collectionDeleteSummary,
                    systemImage: "trash.fill",
                    kind: .destructive
                ) {
                    // This irreversible collection action receives the red destructive hierarchy
                    // before the existing two-stage confirmation flow.
                    SippedHaptics.notification(.warning)
                    showingCollectionDeleteWarning = true
                }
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

    private func exportCollectionBeforeDeletion() {
        generateExport(selection: .completeApp, showFileExporterAfterGeneration: true)
    }

    private func deleteEntireCollection() {
        do {
            let cansToDelete = try modelContext.fetch(FetchDescriptor<Can>())
            let tagsToDelete = try modelContext.fetch(FetchDescriptor<Tag>())
            try ExpeditionStore.invalidateAssociations(
                targeting: cansToDelete,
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
                try CanPhotoGalleryStore.removeGallery(for: can.syncID, in: modelContext)
                try CanVoiceNoteStore.removeRows(for: can.syncID, in: modelContext)
                modelContext.delete(can)
            }
            for tag in tagsToDelete {
                modelContext.delete(tag)
            }
            try modelContext.saveWithRollback()
            exportURL = nil
            exportDocument = nil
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
            photoAttachments: photoAttachments,
            voiceNoteAttachments: voiceNoteAttachments,
            smartShelfMutations: smartShelfMutations,
            expeditionPacks: expeditionPacks,
            expeditionAssociations: expeditionAssociations,
            drinkFamilies: drinkFamilies,
            packagingVariants: packagingVariants,
            packagingVariantLinks: packagingVariantLinks,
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

    private func handleBackupSelection(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            startBackupAnalysis(at: url, usesSecurityScope: true)
        case .failure(let error):
            backupRestoreMessage = .failure(error.localizedDescription)
        }
    }

    private func startBackupAnalysis(
        at url: URL,
        usesSecurityScope: Bool,
        removesFileWhenFinished: Bool = false
    ) {
        backupAnalysisTask?.cancel()
        let operationID = UUID()
        backupRestoreProgressRelay.begin(operationID, progress: .snapshotting)

        backupAnalysisTask = Task {
            let accessGranted = usesSecurityScope
                ? url.startAccessingSecurityScopedResource()
                : false
            defer {
                if accessGranted { url.stopAccessingSecurityScopedResource() }
                if removesFileWhenFinished { try? FileManager.default.removeItem(at: url) }
            }

            do {
                let session = try await BackupRestoreAnalysisSession.capture(
                    existingCans: cans,
                    existingPhotoAttachments: photoAttachments,
                    existingVoiceNoteAttachments: voiceNoteAttachments,
                    existingExpeditionPacks: expeditionPacks,
                    existingExpeditionAssociations: expeditionAssociations,
                    existingTags: tags,
                    existingDrinkFamilies: drinkFamilies,
                    existingPackagingVariants: packagingVariants,
                    existingPackagingVariantLinks: packagingVariantLinks
                )
                try Task.checkCancellation()
                backupRestoreProgressRelay.update(
                    .analysis(BackupRestoreAnalysisProgress(
                        phase: .readingArchive,
                        completed: 0,
                        total: 1
                    )),
                    for: operationID
                )

                // The detached handle is cancelled explicitly because unstructured tasks do not
                // automatically inherit cancellation from the Settings operation task.
                let progressRelay = backupRestoreProgressRelay
                let worker = Task.detached(priority: .userInitiated) {
                    try BackupRestorer.prepareAnalysis(
                        at: url,
                        input: session.input,
                        progress: { progress in
                            progressRelay.reportAnalysis(
                                progress,
                                operationID: operationID
                            )
                        }
                    )
                }
                let prepared = try await withTaskCancellationHandler(
                    operation: { try await worker.value },
                    onCancel: { worker.cancel() }
                )
                try Task.checkCancellation()

                let analysis = try await session.materializeResponsively(
                    prepared,
                    currentCans: cans,
                    currentPhotoAttachments: photoAttachments,
                    currentVoiceNoteAttachments: voiceNoteAttachments,
                    currentExpeditionPacks: expeditionPacks,
                    currentExpeditionAssociations: expeditionAssociations,
                    currentTags: tags,
                    currentDrinkFamilies: drinkFamilies,
                    currentPackagingVariants: packagingVariants,
                    currentPackagingVariantLinks: packagingVariantLinks
                )
                guard backupRestoreProgressRelay.isCurrent(operationID) else { return }
                backupRestoreProgressRelay.finish(operationID)
                backupAnalysisTask = nil
                // Every archive receives a complete preview, including conflict-free restores.
                // Nothing mutates until the user confirms this sheet.
                pendingBackupRestore = analysis
            } catch is CancellationError {
                let isCurrent = backupRestoreProgressRelay.isCurrent(operationID)
                backupRestoreProgressRelay.finish(operationID)
                if isCurrent { backupAnalysisTask = nil }
            } catch {
                guard backupRestoreProgressRelay.isCurrent(operationID) else { return }
                backupRestoreProgressRelay.finish(operationID)
                backupAnalysisTask = nil
                backupRestoreMessage = .failure(error.localizedDescription)
            }
        }
    }

    private func cancelBackupRestoreOperation() {
        guard backupRestoreProgressRelay.progress?.isCancellable == true else { return }
        backupAnalysisTask?.cancel()
        backupRestoreTask?.cancel()
    }

    #if DEBUG
    private func prepareUITestBackupRestorePreviewIfRequested() {
        let environment = ProcessInfo.processInfo.environment
        guard environment["SIPPED_UI_TESTING"] == "1",
              environment["SIPPED_TEST_BACKUP_RESTORE_PREVIEW"] == "1",
              !hasPreparedUITestBackupRestorePreview else { return }
        hasPreparedUITestBackupRestorePreview = true

        do {
            // The one-shot fixture uses the current ZIP envelope and explicit scope, while an
            // empty payload guarantees that UI automation cannot add or replace a user record.
            let fixture = CollectionExport(
                version: CollectionExporter.currentVersion,
                exportDate: .now,
                cans: [],
                backupScope: BackupExportScope(kind: .completeApp),
                packagingVariants: .empty,
                smartShelves: []
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let zipData = try StoredZipArchive.makeData(
                entries: [("collection.json", try encoder.encode(fixture))]
            )
            let fixtureURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("sipped-ui-test-backup.zip")
            try zipData.write(to: fixtureURL, options: .atomic)
            // UI automation uses the same asynchronous path as a real Files selection; the
            // generated fixture is removed as soon as analysis releases it.
            startBackupAnalysis(
                at: fixtureURL,
                usesSecurityScope: false,
                removesFileWhenFinished: true
            )
        } catch {
            backupRestoreMessage = .failure(error.localizedDescription)
        }
    }
    #endif

    private func startBackupRestore(
        _ analysis: BackupRestoreAnalysis,
        replacingIDs: Set<UUID>,
        replacingExpeditionPackIDs: Set<UUID>,
        replacingPackagingConflictIDs: Set<String>,
        restoresPersonalisation: Bool,
        mode: BackupRestoreMode
    ) {
        guard backupRestoreProgressRelay.progress == nil else { return }
        let operationID = UUID()
        backupRestoreProgressRelay.begin(operationID, progress: .preparingRestore)
        backupRestoreTask = Task {
            await completeBackupRestore(
                analysis,
                replacingIDs: replacingIDs,
                replacingExpeditionPackIDs: replacingExpeditionPackIDs,
                replacingPackagingConflictIDs: replacingPackagingConflictIDs,
                restoresPersonalisation: restoresPersonalisation,
                mode: mode,
                operationID: operationID
            )
        }
    }

    private func completeBackupRestore(
        _ analysis: BackupRestoreAnalysis,
        replacingIDs: Set<UUID>,
        replacingExpeditionPackIDs: Set<UUID>,
        replacingPackagingConflictIDs: Set<String>,
        restoresPersonalisation: Bool,
        mode: BackupRestoreMode,
        operationID: UUID
    ) async {
        let previousPreferences = brandPreferencesController.document
        let previousLayout = fridgeLayoutController.document
        let previousSettings = BackupAppSettings.snapshot()
        let history = AchievementNotificationHistory()
        let previousHistory = history.backupDocument
        var appliedPreferences: BrandPreferencesDocument?
        var appliedLayout: FridgeLayoutDocument?
        var appliedSettings = false
        var appliedPortablePreferences = false
        var appliedHistory = false
        var recoveryCheckpoint: SippedBackupRecoveryCheckpoint.Result?
        var storeChangeMonitor: BackupRestoreStoreChangeMonitor?
        let checkpointService = SippedBackupRecoveryCheckpoint()
        var previousPortablePreferences: [PortableAppPreferenceSeed]?

        do {
            if restoresPersonalisation,
               analysis.export.personalisation?.portableAppPreferences != nil {
                // A partial defaults write is recoverable only when the exact prior allow-list
                // was captured successfully. Fail before any restore mutation if it is unreadable.
                previousPortablePreferences = try PortableAppPreferences.snapshot(
                    defaults: SippedProcessDefaults.current
                )
            }
            try Task.checkCancellation()
            try await analysis.validateCurrentStoreResponsively(
                cans: cans,
                photoAttachments: photoAttachments,
                voiceNoteAttachments: voiceNoteAttachments,
                expeditionPacks: expeditionPacks,
                expeditionAssociations: expeditionAssociations,
                tags: tags,
                drinkFamilies: drinkFamilies,
                packagingVariants: packagingVariants,
                packagingVariantLinks: packagingVariantLinks
            )
            guard !modelContext.hasChanges else {
                throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
            }
            if mode == .replace {
                backupRestoreProgressRelay.update(.creatingRecovery, for: operationID)
                // Destructive replacement is authorised only after the current device snapshot
                // has been written and read back as a durable local recovery ZIP.
                let snapshot = try await CollectionExporter.makeSnapshotResponsively(
                    from: cans,
                    tags: tags,
                    photoAttachments: photoAttachments,
                    voiceNoteAttachments: voiceNoteAttachments,
                    smartShelfMutations: smartShelfMutations,
                    expeditionPacks: expeditionPacks,
                    expeditionAssociations: expeditionAssociations,
                    drinkFamilies: drinkFamilies,
                    packagingVariants: packagingVariants,
                    packagingVariantLinks: packagingVariantLinks,
                    selection: .completeApp,
                    brandPreferences: previousPreferences,
                    fridgeLayout: previousLayout,
                    appSettings: nil,
                    achievementNotificationHistory: previousHistory
                )
                try Task.checkCancellation()
                // Snapshot capture yields, so revalidate before treating its values as a recovery
                // point for this preview's exact source state.
                try await analysis.validateCurrentStoreResponsively(
                    cans: cans,
                    photoAttachments: photoAttachments,
                    voiceNoteAttachments: voiceNoteAttachments,
                    expeditionPacks: expeditionPacks,
                    expeditionAssociations: expeditionAssociations,
                    tags: tags,
                    drinkFamilies: drinkFamilies,
                    packagingVariants: packagingVariants,
                    packagingVariantLinks: packagingVariantLinks
                )
                guard !modelContext.hasChanges else {
                    throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
                }
                let checkpointWorker = Task.detached(priority: .userInitiated) {
                    try checkpointService.create(snapshot: snapshot)
                }
                recoveryCheckpoint = try await withTaskCancellationHandler(
                    operation: { try await checkpointWorker.value },
                    onCancel: { checkpointWorker.cancel() }
                )
                try Task.checkCancellation()
                // A CloudKit or local save during ZIP creation invalidates both the preview and
                // the checkpoint assumptions. The catch path removes this unused checkpoint.
                try await analysis.validateCurrentStoreResponsively(
                    cans: cans,
                    photoAttachments: photoAttachments,
                    voiceNoteAttachments: voiceNoteAttachments,
                    expeditionPacks: expeditionPacks,
                    expeditionAssociations: expeditionAssociations,
                    tags: tags,
                    drinkFamilies: drinkFamilies,
                    packagingVariants: packagingVariants,
                    packagingVariantLinks: packagingVariantLinks
                )
                guard !modelContext.hasChanges else {
                    throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
                }
            }

            let changeMonitor = BackupRestoreStoreChangeMonitor()
            storeChangeMonitor = changeMonitor
            let commitPlan = try analysis.makeCommitPlan(
                replacingIDs: replacingIDs,
                replacingExpeditionPackIDs: replacingExpeditionPackIDs,
                replacingPackagingConflictIDs: replacingPackagingConflictIDs,
                mode: mode
            )
            // Reject undecodable or mismatched staged audio off MainActor before preference,
            // notification-history or collection mutations can begin.
            try await BackupRestorer.validateVoiceNotesInBackground(commitPlan)
            try Task.checkCancellation()
            guard !changeMonitor.hasObservedSave, !modelContext.hasChanges else {
                throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
            }

            // This MainActor transition is the exact cancellation boundary. The detached worker
            // below owns its context through the final atomic save and is never cancelled midway.
            backupRestoreProgressRelay.update(.applying, for: operationID)
            if restoresPersonalisation, let personalisation = analysis.export.personalisation {
                let mergedPreferences: BrandPreferencesDocument
                if mode == .replace,
                   analysis.scope.kind != .selectedBrand,
                   let imported = personalisation.brandPreferences {
                    // Whole-scope replacement swaps portable brand intent while preserving this
                    // device's navigation and startup document.
                    mergedPreferences = BrandPreferencesDocument(
                        portableDocument: imported.portableDocument,
                        deviceLocalDocument: previousPreferences.deviceLocalDocument
                    ).repaired()
                } else {
                    mergedPreferences = personalisation.mergingBrandPreferences(
                        into: previousPreferences
                    )
                }
                let mergedLayoutDraft: FridgeLayoutDocument
                if mode == .replace,
                   analysis.scope.kind != .selectedBrand,
                   let imported = personalisation.fridgeLayout {
                    mergedLayoutDraft = try imported.validated()
                } else {
                    mergedLayoutDraft = try personalisation.mergingFridgeLayout(
                        into: previousLayout
                    )
                }
                let mergedLayout = FridgeLayoutEditor().normalised(
                    preferences: mergedPreferences,
                    layout: mergedLayoutDraft
                )
                // Preflight both compare-and-swap stores before publishing either one. If a later
                // stage fails, the catch block restores these exact pre-restore documents.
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
                    // apply() verifies after writing. Mark compensation as required first so a
                    // failed read-back cannot leave partially restored defaults behind.
                    appliedSettings = true
                    try appSettings.apply()
                    dailyAppearanceController.reloadFromDefaults(
                        profile: DailyAppearanceAccessibilityProfile(
                            increasedContrast: effectiveColorSchemeContrast == .increased
                        )
                    )
                }
                appliedPortablePreferences = personalisation.portableAppPreferences != nil
                if mode == .replace,
                   analysis.scope.kind != .selectedBrand,
                   personalisation.portableAppPreferences != nil {
                    for key in PortableAppPreferenceKey.scalarKeys {
                        SippedProcessDefaults.current.removeObject(forKey: key)
                    }
                    SippedProcessDefaults.current.removeObject(
                        forKey: BrandDefaultsStore.storageKey
                    )
                }
                try personalisation.applyPortableAppPreferences(
                    to: SippedProcessDefaults.current
                )
            }
            if let restoredHistory = analysis.export.achievementNotificationHistory {
                // History publication also verifies after writing, so recovery must be armed
                // before the first UserDefaults mutation occurs.
                appliedHistory = true
                try history.mergeBackupDocument(restoredHistory)
            }

            let progressRelay = backupRestoreProgressRelay
            _ = try await BackupRestorer.commitInBackground(
                commitPlan,
                container: modelContext.container,
                progress: { completed, total in
                    progressRelay.reportCommit(
                        completed: completed,
                        total: total,
                        operationID: operationID
                    )
                },
                willSave: {
                    progressRelay.reportSaving(operationID: operationID)
                },
                shouldAbort: {
                    changeMonitor.hasObservedSave
                }
            )
            modelContext.processPendingChanges()
            settingsTaxonomyIndex.invalidateAfterExternalStoreCommit()
            achievementNotificationService.suppressNextTransitionForExternalDataChange()
            if let recoveryCheckpoint {
                // Reuse the existing export success card so the local checkpoint can be copied to
                // Files immediately; its durable Application Support copy remains untouched.
                exportURL = recoveryCheckpoint.backupURL
                exportFilename = recoveryCheckpoint.backupURL.lastPathComponent
                exportCreatedAt = recoveryCheckpoint.createdAt
            }
            let replacedConflictCount = mode == .replace
                ? analysis.duplicates.count + analysis.expeditionPackConflicts.count
                    + analysis.packagingConflicts.count
                : replacingIDs.count + replacingExpeditionPackIDs.count
                    + replacingPackagingConflictIDs.count
            let skippedConflictCount = mode == .replace
                ? 0
                : analysis.duplicates.count - replacingIDs.count
                    + analysis.expeditionPackConflicts.count
                    - replacingExpeditionPackIDs.count
                    + analysis.packagingConflicts.count
                    - replacingPackagingConflictIDs.count
            deferredBackupRestoreMessage = .success(
                added: analysis.newCans.count,
                replaced: replacedConflictCount,
                skipped: analysis.exactDuplicateCount
                    + analysis.exactExpeditionPackCount
                    + skippedConflictCount,
                recoveryFilename: recoveryCheckpoint?.backupURL.lastPathComponent
            )
            // Queue the result before dismissal so onDismiss can never observe an empty message
            // if SwiftUI releases the preview sheet immediately after this state transaction.
            backupRestoreProgressRelay.finish(operationID)
            backupRestoreTask = nil
            pendingBackupRestore = nil
        } catch is CancellationError {
            // Cancellation can only surface before the detached non-cancellable commit begins.
            if let recoveryCheckpoint {
                checkpointService.discard(recoveryCheckpoint)
            }
            backupRestoreProgressRelay.finish(operationID)
            backupRestoreTask = nil
        } catch {
            // The detached worker rolls back its private context on every failed save. Portable
            // settings live in separate stores and are compensated here in reverse.
            if let recoveryCheckpoint {
                checkpointService.discard(recoveryCheckpoint)
            }
            var recoveryFailures: [String] = []
            if appliedPortablePreferences, let previousPortablePreferences {
                do {
                    for key in PortableAppPreferenceKey.scalarKeys {
                        SippedProcessDefaults.current.removeObject(forKey: key)
                    }
                    SippedProcessDefaults.current.removeObject(
                        forKey: BrandDefaultsStore.storageKey
                    )
                    for preference in previousPortablePreferences {
                        try PortableAppPreferences.apply(
                            preference,
                            to: SippedProcessDefaults.current
                        )
                    }
                } catch {
                    recoveryFailures.append("portable preferences")
                }
            }
            if appliedHistory {
                do { try history.replaceWithBackupDocument(previousHistory) }
                catch { recoveryFailures.append("notification history") }
            }
            if appliedSettings {
                do {
                    try previousSettings.apply()
                    dailyAppearanceController.reloadFromDefaults(
                        profile: DailyAppearanceAccessibilityProfile(
                            increasedContrast: effectiveColorSchemeContrast == .increased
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
            backupRestoreProgressRelay.finish(operationID)
            backupRestoreTask = nil
            backupRestoreMessage = .failure(error.localizedDescription + recoveryDetail)
        }
        // Keep the notification observer alive through private preparation and final commit.
        _ = storeChangeMonitor
    }

    private func presentDeferredBackupRestoreMessage() {
        // This runs after SwiftUI has released the restore-preview presentation slot, avoiding
        // the lost success alert reported when the restore action dismissed its own sheet.
        guard let deferredBackupRestoreMessage else { return }
        self.deferredBackupRestoreMessage = nil
        backupRestoreMessage = deferredBackupRestoreMessage
    }

    private func restoreSummary(
        added: Int,
        replaced: Int,
        skipped: Int,
        recoveryFilename: String?
    ) -> String {
        let addedText = "Added \(added) new can\(added == 1 ? "" : "s")."
        var result = replaced > 0 || skipped > 0
            ? "\(addedText) Replaced \(replaced) duplicate\(replaced == 1 ? "" : "s") and skipped \(skipped)."
            : addedText
        if let recoveryFilename {
            result += " A verified local recovery backup was saved as \(recoveryFilename)."
        }
        return result
    }

    private var brandDataFootprints: [BrandID: BrandDataFootprint] {
        // Compute one lightweight index for the sheet instead of repeatedly filtering every model
        // for every brand row. Global special tags intentionally do not belong to any footprint.
        BrandDataFootprint.makeIndex(
            cans: cans,
            tags: tags,
            expeditionPacks: expeditionPacks,
            expeditionItems: expeditionItems,
            associations: expeditionAssociations,
            drinkFamilies: drinkFamilies,
            packagingVariants: packagingVariants,
            packagingVariantLinks: packagingVariantLinks
        )
    }

    private var backupBrandIDs: [BrandID] {
        var IDs = Set(brandPreferencesController.document.brands.map(\.id))
        IDs.formUnion(cans.map(\.resolvedBrandID))
        IDs.formUnion(tags.compactMap { $0.brandIDRaw.map(BrandID.init(rawValue:)) })
        IDs.formUnion(expeditionPacks.compactMap(\.resolvedBrandID))
        IDs.formUnion(expeditionAssociations.compactMap(\.resolvedBrandID))
        let savedOrder = Dictionary(
            uniqueKeysWithValues: brandPreferencesController.document.orderedBrands.enumerated().map {
                ($0.element.id, $0.offset)
            }
        )
        return IDs.sorted { lhs, rhs in
            let lhsOrder = savedOrder[lhs] ?? Int.max
            let rhsOrder = savedOrder[rhs] ?? Int.max
            return lhsOrder == rhsOrder ? lhs.rawValue < rhs.rawValue : lhsOrder < rhsOrder
        }
    }

    private var settingsTaxonomySyncRequest: SettingsTaxonomySyncRequest {
        // Counts and the store's save-notification generation are O(1); unrelated Settings redraws
        // no longer hash every Can and Tag merely to decide whether work may be required.
        settingsTaxonomyIndex.synchronizationRequest(
            canCount: cans.count,
            tagCount: tags.count
        )
    }

    private func refreshSettingsTaxonomyIndex(
        for request: SettingsTaxonomySyncRequest
    ) async {
        // The display-link probe changes this state only after the current presentation has committed
        // a material frame. Yielding keeps the wait cancellable without introducing a fixed delay.
        while !hasPresentedSettingsFrame {
            guard !Task.isCancelled else { return }
            await Task.yield()
        }
        guard !Task.isCancelled,
              settingsTaxonomyIndex.needsSynchronization(for: request) else { return }

        let photoRecordIDs: Set<PersistentIdentifier>
        do {
            let descriptor = FetchDescriptor<Can>(
                predicate: #Predicate<Can> { can in can.photoData != nil }
            )
            // Fetching identifiers evaluates photo presence in SQLite without materialising any
            // external-storage blob or making another all-record model pass.
            photoRecordIDs = Set(try modelContext.fetchIdentifiers(descriptor))
        } catch {
            // A failed SQLite predicate must not turn existing photos into missing data. This rare
            // fallback preserves correctness while limiting blob reads to the error path only.
            photoRecordIDs = Set(cans.filter { $0.photoData != nil }.map(\.persistentModelID))
            #if DEBUG
            print("Settings taxonomy photo-membership fetch failed: \(error.localizedDescription)")
            #endif
        }

        await settingsTaxonomyIndex.synchronize(
            cans: cans,
            tags: tags,
            photoRecordIDs: photoRecordIDs,
            request: request
        )
    }

}


#Preview {
    @Previewable @State var path: [AppRoute] = []
    SettingsView(
        notificationService: AchievementNotificationService(),
        settingsTaxonomyIndex: SettingsTaxonomyIndexStore(),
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
        .environmentObject(SippedCloudAdoptionController())
        .modelContainer(SippedStoreConfiguration.makePreviewContainer())
}
