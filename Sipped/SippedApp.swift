import SwiftUI
import SwiftData
#if os(iOS)
import AVFoundation
import UIKit
#endif

@main
struct SippedApp: App {
    // App-level ownership gives every WindowGroup scene one process-wide preference controller.
    // Hosted unit tests receive an in-memory controller and never inspect the developer's files.
    @StateObject private var brandPreferencesController: BrandPreferencesController
    @StateObject private var fridgeLayoutController: FridgeLayoutController
    @StateObject private var appIconController: AppIconSelectionController
    @StateObject private var dailyAppearanceController: DailyAppearanceController
    // One process-wide controller serialises adoption, account checks and store cutover across
    // every WindowGroup scene. It remains inert in the hosted unit-test process.
    @StateObject private var cloudAdoptionController: SippedCloudAdoptionController

    init() {
        #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
        // A Settings visit during isolated UI automation must not ask the unsigned simulator
        // process to open the developer's real CloudKit account. Production uses the live provider.
        if SippedUITestConfiguration.isActive {
            _cloudAdoptionController = StateObject(wrappedValue: SippedCloudAdoptionController(
                accountMonitor: SippedCloudAccountMonitor(provider: SippedUITestCloudAccountProvider())
            ))
        } else {
            _cloudAdoptionController = StateObject(wrappedValue: SippedCloudAdoptionController())
        }
        #else
        _cloudAdoptionController = StateObject(
            wrappedValue: SippedCloudAdoptionController()
        )
        #endif
        #if DEBUG
        #if !os(visionOS)
        do {
            let didInitializeCloudSchema =
                try SippedCloudKitDevelopmentSchema.initializeIfRequested(
                    environment: ProcessInfo.processInfo.environment,
                    isTestHost: SippedTestHostIsolation.isActive,
                    isUITest: SippedUITestConfiguration.isActive
                )
            if didInitializeCloudSchema {
                // This message is the local completion signal; the developer must still inspect
                // every generated record type and field in CloudKit Console before promotion.
                print(
                    "Initialised the development schema for "
                        + SippedCloudContainer.identifier
                )
            }
        } catch {
            // The path is reachable only through an explicit developer launch environment value.
            // Failing closed avoids continuing as if the remote schema were ready for verification.
            fatalError("CloudKit development schema initialisation failed: \(error)")
        }
        #endif
        #endif
        #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
        // Apply an explicit UI-test preference before RootView constructs its AppStorage wrapper;
        // ordinary production launches and validation runs without the override retain the value.
        if SippedUITestConfiguration.isActive {
            SippedUITestConfiguration.applyWishlistFeatureOverrideIfRequested()
            SippedUITestConfiguration.applyThemeTransitionOverridesIfRequested()
        }
        #endif
        let brandController: BrandPreferencesController
        #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
        if SippedTestHostIsolation.isActive {
            brandController = BrandPreferencesController(document: .defaultDocument())
        } else if SippedUITestConfiguration.isActive {
            brandController = SippedUITestConfiguration.makeBrandPreferencesController()
        } else {
            brandController = BrandPreferencesController()
        }
        #else
        // Ordinary Release builds never contain fixture hooks. The hosted-test guard remains valid
        // in every configuration so a Release test host still cannot open personal data.
        brandController = SippedTestHostIsolation.isActive
            ? BrandPreferencesController(document: .defaultDocument())
            : BrandPreferencesController()
        #endif
        _brandPreferencesController = StateObject(wrappedValue: brandController)
        let defaultLayout = FridgeLayoutDocument.defaultDocument(
            preferences: brandController.document
        )
        let fridgeController: FridgeLayoutController
        #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
        if SippedTestHostIsolation.isActive {
            fridgeController = FridgeLayoutController(document: defaultLayout)
        } else if SippedUITestConfiguration.isActive {
            fridgeController = SippedUITestConfiguration.makeFridgeLayoutController(
                defaultDocument: defaultLayout
            )
        } else {
            fridgeController = FridgeLayoutController(defaultDocument: defaultLayout)
        }
        #else
        fridgeController = SippedTestHostIsolation.isActive
            ? FridgeLayoutController(document: defaultLayout)
            : FridgeLayoutController(defaultDocument: defaultLayout)
        #endif
        _fridgeLayoutController = StateObject(wrappedValue: fridgeController)
        // App icons are a per-device process concern, so their controller lives beside (rather
        // than inside) portable brand and fridge preference documents.
        #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
        let iconDefaults = SippedUITestConfiguration.isActive
            ? SippedUITestConfiguration.userDefaults
            : .standard
        _appIconController = StateObject(
            wrappedValue: AppIconSelectionController(defaults: iconDefaults)
        )
        #else
        _appIconController = StateObject(wrappedValue: AppIconSelectionController())
        #endif
        // Daily appearance follows the same isolated defaults contract as the other AppStorage
        // preferences so UI tests can never read or mutate the normal app domain.
        #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
        let dailyDefaults = SippedUITestConfiguration.isActive
            ? SippedUITestConfiguration.userDefaults
            : .standard
        _dailyAppearanceController = StateObject(
            wrappedValue: DailyAppearanceController(defaults: dailyDefaults)
        )
        #else
        _dailyAppearanceController = StateObject(wrappedValue: DailyAppearanceController())
        #endif
        if !SippedTestHostIsolation.isActive {
            // Hosted unit tests need only a process to load the test bundle. Avoid installing app
            // services that could read notifications or preferences from the developer's account.
            AchievementNotificationDelegate.install()
        }
        #if os(iOS)
        if !SippedTestHostIsolation.isActive {
            configureNavigationBarTitleAppearance()
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            if SippedTestHostIsolation.isActive {
                // The macOS unit-test bundle is app-hosted. A deliberately inert root prevents
                // XCTest from opening or migrating the real store before the first test begins.
                Color.clear
                    .accessibilityIdentifier("sipped-unit-test-host")
            } else {
                #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
                if SippedUITestConfiguration.isActive {
                    // SwiftUI's default store redirects every descendant @AppStorage property,
                    // including launch estimates and Settings drafts, into this test session.
                    launchRoot.defaultAppStorage(SippedProcessDefaults.current)
                } else {
                    launchRoot
                }
                #else
                launchRoot
                #endif
            }
        }
        #if os(macOS)
        .commands {
            // The macOS command reads the focused WindowGroup's route consumer at invocation time.
            SippedMacOSAppCommands()
        }
        #endif
    }

    private var launchRoot: some View {
        LaunchLoadingView(initialThemeResolution: initialLaunchThemeResolution)
            .environmentObject(brandPreferencesController)
            .environmentObject(fridgeLayoutController)
            .environmentObject(appIconController)
            .environmentObject(dailyAppearanceController)
            .environmentObject(cloudAdoptionController)
            .environment(\.dailyAppearance, dailyAppearanceController.environmentValue)
            // Theme scopes observe only enablement and theme choices, avoiding repaint work when
            // the broader preferences document records navigation or fridge edits.
            .environment(
                \.brandThemePreferencesProjection,
                brandPreferencesController.themeProjection
            )
            #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
            // All themed backgrounds consume one transient process policy. Normal DEBUG and every
            // Release launch retain production motion; isolated UI tests freeze unless opted in.
            .environment(
                \.sippedBackgroundMotionExecutionContext,
                SippedBackgroundMotionExecutionContext.resolve(
                    environment: ProcessInfo.processInfo.environment
                )
            )
            // UI audits inject accessibility values before the first SwiftUI view is built. This
            // avoids UIKit applying launch-default overrides midway through NavigationStack mount.
            .modifier(SippedUITestAccessibilityEnvironmentModifier())
            #endif
            .task {
                // Restoration is best-effort and never delays persistence migration or turns a
                // temporary macOS Dock-image problem into a launch failure.
                #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
                enqueueRouteUITestOverrideIfRequested()
                #endif
                await appIconController.restoreAtLaunch()
                #if DEBUG
                await applyAppIconUITestOverrideIfRequested()
                #endif
            }
    }

    private var initialLaunchThemeResolution: ThemeResolution {
        let preferences = brandPreferencesController.document
        let defaults = SippedProcessDefaults.current
        let dailyAppearance = dailyAppearanceController.environmentValue
        let storedModeRaw = defaults.string(forKey: SippedThemeMode.storageKey)
            ?? SippedThemeMode.constant.rawValue
        let storedGlobalThemeRaw = defaults.string(forKey: SippedAppTheme.storageKey)
            ?? SippedAppTheme.classic.rawValue
        // Resolve the same mode, global theme and saved active brand used by the live app before
        // SwiftUI can render its default Classic environment value for the first loading frame.
        let mode: SippedThemeMode = dailyAppearance.isEnabled
            ? .constant
            : (SippedThemeMode(rawValue: storedModeRaw) ?? .constant)
        let effectiveGlobalThemeRaw = dailyAppearance.effectiveThemeRaw(
            manual: storedGlobalThemeRaw
        )
        return SippedThemeResolver.resolve(
            mode: mode,
            globalThemeID: ThemeID(rawValue: effectiveGlobalThemeRaw),
            context: ThemePresentationContext.loading(preferences: preferences),
            preferences: preferences
        )
    }

    #if os(iOS)
    private func configureNavigationBarTitleAppearance() {
        // Keep compact navigation bars readable after moving main screens to inline titles.
        let titleAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 20, weight: .bold)
        ]
        UINavigationBar.appearance().titleTextAttributes = titleAttributes
        UINavigationBar.appearance().scrollEdgeAppearance?.titleTextAttributes = titleAttributes
        UINavigationBar.appearance().compactAppearance?.titleTextAttributes = titleAttributes
    }
    #endif

    #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
    @MainActor
    private func enqueueRouteUITestOverrideIfRequested() {
        SippedShortcutUITestTransport.enqueueLaunchOverrides()
        let environment = ProcessInfo.processInfo.environment
        guard environment["SIPPED_UI_TESTING"] == "1",
              let rawURL = environment["SIPPED_TEST_ROUTE_URL"],
              let url = URL(string: rawURL) else { return }
        // UI automation uses the production parser and process inbox while avoiding the system's
        // first-use "Open in Sipped?" confirmation, which is outside the app's test process.
        AppRouteInbox.shared.receive(url)
        print("Route UI test override enqueued: \(rawURL)")
    }

    @MainActor
    private func applyAppIconUITestOverrideIfRequested() async {
        let environment = ProcessInfo.processInfo.environment
        guard environment["SIPPED_UI_TESTING"] == "1" else { return }
        guard let rawID = environment["SIPPED_TEST_APP_ICON_ID"] else { return }
        guard let definition = AppIconCatalogue.definition(for: AppIconID(rawValue: rawID)) else {
            return
        }

        // The explicit test-only launch hook drives the production async adapter. Ordinary Release
        // builds omit it; the validation-only Release harness uses it to verify system success.
        print("AppIcon UI test override requested: \(definition.id.rawValue)")
        // A launch-environment hook has no user tap to guarantee an active scene. Give UIKit the
        // same settled foreground state that the real Settings button naturally has.
        try? await Task.sleep(for: .seconds(2))
        await appIconController.select(definition)
        let errorDescription = appIconController.errorMessage ?? "none"
        print("AppIcon UI test override result: \(appIconController.selectedIconID.rawValue), error: \(errorDescription)")
    }
    #endif
}

#if DEBUG || SIPPED_PERFORMANCE_VALIDATION
// This deterministic provider is used only with the existing isolated UI-test data/session gate.
nonisolated private struct SippedUITestCloudAccountProvider: SippedCloudAccountProviding {
    func snapshot() async -> SippedCloudAccountSnapshot { .noAccount }
}
#endif

#if DEBUG || SIPPED_PERFORMANCE_VALIDATION
private struct SippedUITestAccessibilityEnvironmentModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    func body(content: Content) -> some View {
        let environment = ProcessInfo.processInfo.environment
        content
            .environment(
                \.sippedAccessibilityOverride,
                SippedAccessibilityEnvironmentOverride(
                    increasedContrast: environment["SIPPED_TEST_INCREASED_CONTRAST"] == "1"
                        ? true : nil,
                    reduceMotion: environment["SIPPED_TEST_REDUCE_MOTION"] == "1"
                        ? true : nil,
                    reduceTransparency: environment["SIPPED_TEST_REDUCE_TRANSPARENCY"] == "1"
                        ? true : nil
                )
            )
            .overlay(alignment: .topLeading) {
                if SippedUITestConfiguration.isActive {
                    // The marker proves a simulator/device configuration reached SwiftUI's real
                    // system environment; setting a test-only app preference is not equivalent.
                    // Verbatim text also keeps the stable test value out of localisation.
                    Text(verbatim: reducesMotion ? "Reduce Motion active" : "Reduce Motion inactive")
                        .font(.system(size: 1))
                        .frame(width: 1, height: 1)
                        .opacity(0.01)
                        .accessibilityIdentifier("sipped.accessibility.reduce-motion")
                }
            }
    }
}
#endif

// This detector is kept independent from XCTest so production builds never link the test
// framework. UI tests launch a separate app process and do not carry these injected-host signals.
nonisolated enum SippedTestHostIsolation {
    static var isActive: Bool {
        shouldUseIsolatedHost(environment: ProcessInfo.processInfo.environment)
    }

    static func shouldUseIsolatedHost(environment: [String: String]) -> Bool {
        environment["XCTestConfigurationFilePath"] != nil
            || environment["XCTestSessionIdentifier"] != nil
            || environment["XCInjectBundleInto"] != nil
            || environment["DYLD_INSERT_LIBRARIES"]?.contains("XCTestBundleInject") == true
    }
}

// Centralising the process defaults dependency prevents UI automation from reading or mutating the
// normal app domain. Production and hosted unit-test behaviour remains exactly UserDefaults.standard.
nonisolated enum SippedProcessDefaults {
    static var current: UserDefaults {
        #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
        let environment = ProcessInfo.processInfo.environment
        if environment["SIPPED_UI_TESTING"] == "1" {
            return UserDefaults(suiteName: "Kai.Sipped.UITests.\(uiTestSessionID)") ?? .standard
        }
        #endif
        return .standard
    }

    #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
    static var uiTestSessionID: String {
        uiTestSessionID(environment: ProcessInfo.processInfo.environment)
    }

    static func uiTestSessionID(environment: [String: String]) -> String {
        let raw = environment["SIPPED_TEST_SESSION_ID"] ?? "default"
        // A bounded filesystem-safe ID lets XCTest select a reusable fixture without allowing a
        // launch argument to escape the dedicated temporary root or create unbounded path names.
        let safe = raw.unicodeScalars.map { scalar in
            CharacterSet.alphanumerics.contains(scalar) || scalar == "-" ? Character(scalar) : "-"
        }
        return String(safe.prefix(80))
    }
    #endif
}

#if DEBUG || SIPPED_PERFORMANCE_VALIDATION
// UI automation runs as a separate process, so XCTest's injected-host markers are deliberately
// absent. This explicit launch contract redirects every durable multi-brand test document and the
// SwiftData store into a named fixture directory without touching a normal simulator collection.
@MainActor
enum SippedUITestConfiguration {
    static var isActive: Bool {
        ProcessInfo.processInfo.environment["SIPPED_UI_TESTING"] == "1"
    }

    static var userDefaults: UserDefaults {
        SippedProcessDefaults.current
    }

    static func makeBrandPreferencesController() -> BrandPreferencesController {
        do {
            let directory = try preferencesDirectoryURL()
            let store = BrandPreferencesFileStore(directoryURL: directory)
            let fixture = ProcessInfo.processInfo.environment["SIPPED_TEST_BRAND_FIXTURE"]
            if fixture == "barcode-lookup-empty" {
                // Recovery journeys use a genuinely empty installation rather than enabling a
                // hidden default brand. The named UI-test store keeps it isolated and durable.
                return BrandPreferencesController(document: .newInstallDocument(), store: store)
            }
            if SippedRealisticPerformanceFixtureSpecification(
                fixtureIdentifier: fixture
            ) != nil {
                // Issue #198 owns a four-brand enabled/hidden/disabled matrix. Its document is
                // generated from the same seed as the SwiftData records below.
                return BrandPreferencesController(
                    document: SippedRealisticPerformanceFixture.brandPreferencesDocument(),
                    store: store
                )
            }
            if [
                "user-created-brands",
                "user-created-populated",
                "collection-brand-and-edit-fields",
                "barcode-lookup",
                "packaging-variants",
                "photo-navigation",
                "route-owner-navigation",
                "random-duplicate-identities",
                "random-string-occasions",
                "context-insights-navigation",
                "taste-dna",
                "rating-prediction",
                "silly-stats-multi-brand",
                "wishlist-hidden",
                "stats-performance-small",
                "stats-performance-medium",
                "stats-performance-large",
                "collection-performance-1",
                "collection-performance-100",
                "collection-performance-1000",
                "collection-performance-photo-heavy",
            ].contains(fixture) {
                // Visual journeys use ordinary saved brands with UUID-shaped identities. The
                // fixture exercises production user-brand behaviour without exposing legacy IDs.
                var document = userCreatedBrandFixture(
                    hidesSummitInFridge: fixture == "silly-stats-multi-brand" || fixture == "barcode-lookup",
                    includesDisabledStatsBrand: fixture == "silly-stats-multi-brand"
                        || fixture?.hasPrefix("stats-performance-") == true || fixture == "barcode-lookup"
                )
                if ProcessInfo.processInfo.environment["SIPPED_TEST_THEME_TRANSITIONS"] == "1" {
                    // The opt-in transition fixture gives global, Aurora and Summit deliberately
                    // distinct palettes. Ordinary UI journeys keep inherited production defaults.
                    document.setSelectedThemeRawID(
                        SippedAppTheme.grape.rawValue,
                        for: BrandID(rawValue: "11111111-1111-4111-8111-111111111111")
                    )
                    document.setSelectedThemeRawID(
                        SippedAppTheme.citrus.rawValue,
                        for: BrandID(rawValue: "22222222-2222-4222-8222-222222222222")
                    )
                }
                return BrandPreferencesController(
                    document: document,
                    store: store
                )
            }
            return BrandPreferencesController(
                document: try store.load(),
                store: store
            )
        } catch {
            // A visible load error is preferable to falling through to the developer's live file.
            return BrandPreferencesController(document: .newInstallDocument())
        }
    }

    private static func userCreatedBrandFixture(
        hidesSummitInFridge: Bool = false,
        includesDisabledStatsBrand: Bool = false
    ) -> BrandPreferencesDocument {
        var brands = [
            BrandPreference(
                brandIDRaw: "11111111-1111-4111-8111-111111111111",
                isEnabled: true,
                isVisibleInFridge: true,
                logicalOrder: 0,
                showsCanTexture: false,
                showsStories: true,
                displayName: "Aurora Energy",
                colourHex: "#5B6BE8",
                createdAt: Date(timeIntervalSince1970: 1_700_000_000),
                updatedAt: Date(timeIntervalSince1970: 1_700_000_000)
            ),
            BrandPreference(
                brandIDRaw: "22222222-2222-4222-8222-222222222222",
                isEnabled: true,
                isVisibleInFridge: !hidesSummitInFridge,
                logicalOrder: 1,
                showsCanTexture: false,
                // The second brand intentionally disables Stories so UI journeys can prove that
                // brand-scoped maintenance fields react to the selected brand.
                showsStories: false,
                displayName: "Summit Charge",
                colourHex: "#C75C2C",
                createdAt: Date(timeIntervalSince1970: 1_700_000_001),
                updatedAt: Date(timeIntervalSince1970: 1_700_000_001)
            ),
        ]
        if includesDisabledStatsBrand {
            // Stats' explicit historical scope must still route a disabled brand by durable
            // identity, while ordinary fixtures retain their original two enabled brands.
            brands.append(BrandPreference(
                brandIDRaw: "99999999-9999-4999-8999-999999999999",
                isEnabled: false,
                isVisibleInFridge: false,
                logicalOrder: 2,
                showsCanTexture: false,
                showsStories: false,
                displayName: "Dormant Charge",
                colourHex: "#607D8B",
                createdAt: Date(timeIntervalSince1970: 1_700_000_002),
                updatedAt: Date(timeIntervalSince1970: 1_700_000_002)
            ))
        }
        return BrandPreferencesDocument(brands: brands)
    }

    static func makeFridgeLayoutController(
        defaultDocument: FridgeLayoutDocument
    ) -> FridgeLayoutController {
        do {
            let store = FridgeLayoutFileStore(directoryURL: try preferencesDirectoryURL())
            return FridgeLayoutController(
                document: try store.load(defaultDocument: defaultDocument),
                store: store
            )
        } catch {
            return FridgeLayoutController(document: defaultDocument)
        }
    }

    static func migrationCoordinator() throws -> SippedMigrationCoordinator {
        let root = try rootDirectoryURL()
        let storeDirectory = root.appendingPathComponent("Store", isDirectory: true)
        let recoveryDirectory = root.appendingPathComponent("Recovery", isDirectory: true)
        let migrationDirectory = root.appendingPathComponent("Migration", isDirectory: true)
        for directory in [storeDirectory, recoveryDirectory, migrationDirectory] {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        return SippedMigrationCoordinator(
            storeURL: storeDirectory.appendingPathComponent("sipped-ui-test.store"),
            recoveryDirectoryURL: recoveryDirectory,
            migrationDirectoryURL: migrationDirectory,
            userDefaults: userDefaults
        )
    }

    static func cloudAdoptionConfiguration() throws -> SippedCloudAdoptionConfiguration {
        let root = try rootDirectoryURL()
        let storeDirectory = root.appendingPathComponent("Store", isDirectory: true)
        let adoptionDirectory = root.appendingPathComponent("CloudAdoption", isDirectory: true)
        let safetyDirectory = adoptionDirectory.appendingPathComponent(
            "SafetyBackups",
            isDirectory: true
        )
        for directory in [storeDirectory, adoptionDirectory, safetyDirectory] {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        return .localTesting(
            v3StoreURL: storeDirectory.appendingPathComponent("sipped-ui-test.store"),
            localV4StoreURL: storeDirectory.appendingPathComponent(
                "sipped-ui-test-v4.store"
            ),
            cloudV4StoreURL: storeDirectory.appendingPathComponent(
                "sipped-ui-test-cloud-v4.store"
            ),
            adoptionDirectoryURL: adoptionDirectory,
            safetyBackupDirectoryURL: safetyDirectory,
            legacyMigrationCoordinator: try migrationCoordinator()
        )
    }

    static func installPopulatedFixtureIfRequested(in container: ModelContainer) throws {
        let fixture = ProcessInfo.processInfo.environment["SIPPED_TEST_BRAND_FIXTURE"]
        let realisticSpecification = SippedRealisticPerformanceFixtureSpecification(
            fixtureIdentifier: fixture
        )
        guard realisticSpecification != nil || [
            "user-created-populated",
            "collection-brand-and-edit-fields",
            "barcode-lookup",
            "packaging-variants",
            "photo-navigation",
            "route-owner-navigation",
            "random-duplicate-identities",
            "random-string-occasions",
            "context-insights-navigation",
            "taste-dna",
            "rating-prediction",
            "silly-stats-multi-brand",
            "wishlist-hidden",
            "stats-performance-small",
            "stats-performance-medium",
            "stats-performance-large",
            "collection-performance-1",
            "collection-performance-100",
            "collection-performance-1000",
            "collection-performance-photo-heavy",
        ].contains(fixture)
        else { return }

        let context = container.mainContext
        guard try context.fetchCount(FetchDescriptor<Can>()) == 0 else { return }
        let auroraID = "11111111-1111-4111-8111-111111111111"

        if fixture == "collection-brand-and-edit-fields" {
            // Neither drink contains its brand name. Both use equal tag names on distinct tags,
            // and the imported-style price and temperature exercise untouched editor values.
            let drinks = [
                ("33333333-3333-4333-8333-333333333333", auroraID, "Lime Soda"),
                ("66666666-6666-4666-8666-666666666666", "22222222-2222-4222-8222-222222222222", "Cherry Fizz"),
            ]
            for (id, brandID, name) in drinks {
                let can = Can(backupID: UUID(uuidString: id)!, name: name, brandIDRaw: brandID,
                    status: .drank, customPrice: 2.4917,
                    flavourTags: [Tag(name: "Citrus", kind: .flavour, brandIDRaw: brandID)],
                    editionTags: [Tag(name: "Reserve", kind: .edition, brandIDRaw: brandID)])
                if brandID != auroraID { can.temperatureRaw = "Legacy chilled" }
                context.insert(can)
            }
            try context.saveWithRollback()
            return
        }

        if fixture == "barcode-lookup" {
            // Only the opt-in isolated UI-test store receives these synthetic owners. Shared
            // product codes deliberately span bought/drank records and a hidden enabled brand.
            let owners: [(String, String, String, String?, CanStatus)] = [
                ("33333333-3333-4333-8333-333333333333", auroraID, "Aurora Citrus", "012345678905", .bought),
                ("44444444-4444-4444-8444-444444444444", auroraID, "Aurora Citrus another can", "0012345678905", .drank),
                ("77777777-7777-4777-8777-777777777777", "22222222-2222-4222-8222-222222222222", "Summit Citrus", "00012345678905", .bought),
                ("88888888-8888-4888-8888-888888888888", auroraID, "Needs a code", nil, .bought),
                ("99999999-9999-4999-8999-999999999998", "99999999-9999-4999-8999-999999999999", "Disabled owner", "012345678905", .drank),
            ]
            for (id, brand, name, code, status) in owners {
                context.insert(Can(backupID: UUID(uuidString: id)!, name: name, brandIDRaw: brand,
                    manuallyStoredBarcodes: code.map { [$0] } ?? ["old-code", "0012345678904"],
                    status: status, notes: "Personal fixture note", rating: 4,
                    dateAdded: Date(timeIntervalSince1970: 1_700_000_100),
                    customSizeMilliliters: 500, isFavourite: true))
            }
            if ProcessInfo.processInfo.environment["SIPPED_TEST_BARCODE_DUPLICATE_BACKUP_ID"] == "1" {
                // Opt-in regression data reproduces a legacy shared backup ID without sharing
                // physical or sync identity. The existing isolated fixture survives relaunch.
                let targetID = UUID(uuidString: "88888888-8888-4888-8888-888888888888")!
                let target = try context.fetch(FetchDescriptor<Can>()).first { $0.backupID == targetID }!
                context.insert(Can(backupID: targetID, name: "Legacy sibling", brandIDRaw: auroraID,
                    status: .drank, dateAdded: Date(timeIntervalSince1970: 1_700_000_200)))
                let family = try PackagingVariantStore.createFamily(id: .user(UUID()),
                    brandID: BrandID(rawValue: auroraID), catalogueDrinkID: nil,
                    displayName: target.name, context: context)
                let variant = try PackagingVariantStore.createVariant(family: family,
                    values: PackagingVariantEditableValues(displayLabel: "Original packaging",
                        releaseYear: nil, periodLabel: nil, market: nil, note: nil),
                    logicalOrder: 0, context: context)
                try PackagingVariantStore.assign(can: target, to: variant, family: family,
                    links: [], context: context)
            }
            try context.saveWithRollback()
            return
        }

        if let realisticSpecification {
            #if os(iOS)
            let thumbnailPhotoData = photoFixtureData(
                size: CGSize(width: 180, height: 320),
                color: .systemTeal,
                stripeFraction: 0.24
            )
            let largePhotoData = photoFixtureData(
                size: CGSize(width: 1_440, height: 2_560),
                color: .systemIndigo,
                stripeFraction: 0.63
            )
            #else
            let thumbnailPhotoData: Data? = nil
            let largePhotoData: Data? = nil
            #endif
            SippedRealisticPerformanceFixture.install(
                specification: realisticSpecification,
                in: context,
                thumbnailPhotoData: thumbnailPhotoData,
                largePhotoData: largePhotoData
            )
            try context.saveWithRollback()
            return
        }

        if let recordCount = statsPerformanceRecordCount(fixture: fixture) {
            // Performance fixtures are pre-created before any measured transition. Fixed values and
            // the absence of photos isolate Stats queries, relationships, calendars and analytics.
            installStatsPerformanceFixture(in: context, recordCount: recordCount)
            try context.saveWithRollback()
            return
        }

        if let configuration = collectionPerformanceConfiguration(fixture: fixture) {
            // Collection fixtures keep every record in the tapped Aurora scope. Photo-heavy rows
            // share deterministic bytes but remain separate external-storage values in SwiftData.
            installCollectionPerformanceFixture(
                in: context,
                recordCount: configuration.recordCount,
                includesPhotos: configuration.includesPhotos
            )
            try context.saveWithRollback()
            return
        }

        #if os(iOS)
        if fixture == "packaging-variants" {
            installPackagingVariantsFixture(in: context, brandIDRaw: auroraID)
            try context.saveWithRollback()
            return
        }
        if fixture == "photo-navigation" {
            installPhotoNavigationFixture(in: context, brandIDRaw: auroraID)
            try context.saveWithRollback()
            return
        }
        if fixture == "route-owner-navigation" {
            installRouteOwnerNavigationFixture(in: context, brandIDRaw: auroraID)
            try context.saveWithRollback()
            return
        }
        if ["random-duplicate-identities", "random-string-occasions"].contains(fixture) {
            // Two legacy records share a backup ID and normalised name. Both qualify for Gaming,
            // allowing ordinary and weighted rerolls to exercise the same duplicate-ID collection.
            let backupID = UUID(uuidString: "64000000-0000-4000-8000-000000000001")!
            for (index, name) in ["Random Twin", "RANDOM TWIN"].enumerated() {
                // The string fixture mixes current/legacy casing and a custom context. One extra
                // tag has only one rated log, exercising the honest fallback explanation too.
                let occasions = fixture == "random-string-occasions"
                    ? (index == 0 ? ["Gaming", "Late shift", "First time"] : ["gaming", "Late shift"])
                    : [CanOccasion.gaming.rawValue]
                context.insert(Can(
                    backupID: backupID,
                    name: name,
                    brandIDRaw: auroraID,
                    rating: 4,
                    occasionTags: occasions
                ))
            }
            try context.saveWithRollback()
            return
        }
        if fixture == "context-insights-navigation" {
            installContextInsightsNavigationFixture(in: context, auroraIDRaw: auroraID)
            try context.saveWithRollback()
            return
        }
        if fixture == "taste-dna" {
            installTasteDNAFixture(in: context, brandIDRaw: auroraID)
            try context.saveWithRollback()
            return
        }
        if fixture == "rating-prediction" {
            installRatingPredictionFixture(in: context, brandIDRaw: auroraID)
            try context.saveWithRollback()
            return
        }
        #endif

        let can = Can(
            backupID: UUID(uuidString: "33333333-3333-4333-8333-333333333333")!,
            name: "Aurora Citrus",
            brandIDRaw: auroraID,
            status: .drank,
            rating: 4,
            tasteRating: fixture == "silly-stats-multi-brand" ? 4.5 : nil,
            canDesignRating: fixture == "silly-stats-multi-brand" ? 4 : nil,
            chaosRating: fixture == "silly-stats-multi-brand" ? 1.5 : nil,
            emotionalAttachmentRating: fixture == "silly-stats-multi-brand" ? 3.5 : nil,
            dateAdded: Date(timeIntervalSince1970: 1_700_000_100),
            dateDrank: Date(timeIntervalSince1970: 1_700_000_100),
            buyAgain: fixture == "silly-stats-multi-brand" ? .yes : nil
        )
        // The three tag kinds keep compact Stats filter geometry covered by the UI fixture, while
        // the rated flavour and edition also exercise the paired top-rating cards.
        let flavourTag = Tag(name: "Citrus", kind: .flavour, brandIDRaw: auroraID)
        let editionTag = Tag(name: "Reserve", kind: .edition, brandIDRaw: auroraID)
        let specialTag = Tag(name: "Limited", kind: .special, brandIDRaw: nil)
        can.flavourTags = [flavourTag]
        can.editionTags = [editionTag]
        can.specialTags = [specialTag]
        let item = ExpeditionItem(
            itemID: "aurora-citrus",
            storageID: UUID(uuidString: "44444444-4444-4444-8444-444444444444")!,
            globalDrinkKey: "\(auroraID):aurora-citrus",
            brandIDRaw: auroraID,
            canonicalName: "Aurora Citrus",
            brand: "Aurora Energy",
            aliases: [],
            availability: "Test fixture",
            rarity: "Common",
            priority: 1,
            bestStores: [],
            itemNotes: "Deterministic UI-test expedition item.",
            originalOrder: 0
        )
        let pack = ExpeditionPack(
            instanceID: UUID(uuidString: "55555555-5555-4555-8555-555555555555")!,
            packID: "aurora-test-expedition",
            brandIDRaw: auroraID,
            packType: .custom,
            title: "Aurora Test Expedition",
            countryOrRegion: nil,
            lastUpdated: Date(timeIntervalSince1970: 1_700_000_100),
            sourceNotes: "Privacy-safe deterministic UI fixture.",
            isActive: true,
            items: [item]
        )
        // The isolated store uses stable synthetic records so accessibility and navigation tests
        // exercise populated UI without importing private backups or bundled product catalogues.
        context.insert(can)
        if fixture == "silly-stats-multi-brand" {
            let summitID = "22222222-2222-4222-8222-222222222222"
            let dormantID = "99999999-9999-4999-8999-999999999999"
            // The enabled records keep separated plot positions and all Buy Again choices so the
            // scatter graph cannot make Yes/No records masquerade as the Unsure colour again.
            context.insert(Can(
                backupID: UUID(uuidString: "77777777-7777-4777-8777-777777777777")!,
                // Matching Aurora's display name proves combined Stats controls disambiguate
                // records with configured brand identity instead of user-facing drink text.
                name: "Aurora Citrus",
                brandIDRaw: summitID,
                status: .drank,
                rating: 3,
                tasteRating: 2,
                canDesignRating: 3,
                chaosRating: 5,
                emotionalAttachmentRating: 4,
                dateAdded: Date(timeIntervalSince1970: 1_700_000_200),
                dateDrank: Date(timeIntervalSince1970: 1_700_000_200),
                buyAgain: .no
            ))
            context.insert(Can(
                backupID: UUID(uuidString: "88888888-8888-4888-8888-888888888888")!,
                name: "Aurora Lime",
                brandIDRaw: auroraID,
                status: .drank,
                rating: 2.5,
                tasteRating: 3,
                canDesignRating: 2,
                chaosRating: 3,
                emotionalAttachmentRating: 2,
                dateAdded: Date(timeIntervalSince1970: 1_700_000_300),
                dateDrank: Date(timeIntervalSince1970: 1_700_000_300),
                buyAgain: .unsure
            ))
            context.insert(Can(
                backupID: UUID(uuidString: "99900000-0000-4000-8000-000000000001")!,
                name: "Aurora Citrus",
                brandIDRaw: dormantID,
                status: .drank,
                rating: 1.5,
                tasteRating: 1,
                canDesignRating: 2.5,
                chaosRating: 4,
                emotionalAttachmentRating: 1.5,
                dateAdded: Date(timeIntervalSince1970: 1_700_000_400),
                dateDrank: Date(timeIntervalSince1970: 1_700_000_400),
                buyAgain: .yes
            ))
        }
        if fixture == "wishlist-hidden" {
            // The second stable record proves disabled presentation is independent from stored
            // status data; it remains in the fixture for collection navigation and later relaunch.
            context.insert(Can(
                backupID: UUID(uuidString: "66666666-6666-4666-8666-666666666666")!,
                name: "Aurora Future",
                brandIDRaw: auroraID,
                status: .wishlist,
                dateAdded: Date(timeIntervalSince1970: 1_700_000_200)
            ))
        }
        context.insert(flavourTag)
        context.insert(editionTag)
        context.insert(specialTag)
        context.insert(pack)
        try context.saveWithRollback()
    }

    private static func installRatingPredictionFixture(
        in context: ModelContext,
        brandIDRaw: String
    ) {
        let citrus = Tag(name: "Citrus", kind: .flavour, brandIDRaw: brandIDRaw)
        let berry = Tag(name: "Berry", kind: .flavour, brandIDRaw: brandIDRaw)
        let ultra = Tag(name: "Ultra", kind: .edition, brandIDRaw: brandIDRaw)
        let original = Tag(name: "Original", kind: .edition, brandIDRaw: brandIDRaw)
        context.insert(citrus)
        context.insert(berry)
        context.insert(ultra)
        context.insert(original)

        for index in 0..<16 {
            let likesCitrus = index.isMultiple(of: 2)
            let can = Can(
                backupID: UUID(uuidString: String(
                    format: "64000000-0000-4000-8000-%012d",
                    index
                ))!,
                name: "Prediction History \(index)",
                brandIDRaw: brandIDRaw,
                status: .drank,
                rating: likesCitrus ? 4.5 : 1.5,
                dateAdded: Date(timeIntervalSince1970: 1_700_010_000 + Double(index)),
                dateDrank: Date(timeIntervalSince1970: 1_700_010_000 + Double(index)),
                customSizeMilliliters: likesCitrus ? 355 : 500
            )
            can.flavourTags = [likesCitrus ? citrus : berry]
            can.editionTags = [likesCitrus ? ultra : original]
            context.insert(can)
        }

        let candidate = Can(
            backupID: UUID(uuidString: "64000000-0000-4000-8000-000000000099")!,
            name: "Aurora Citrus Future",
            brandIDRaw: brandIDRaw,
            status: .wishlist,
            rating: 0,
            dateAdded: Date(timeIntervalSince1970: 1_700_020_000),
            customSizeMilliliters: 355
        )
        candidate.flavourTags = [citrus]
        candidate.editionTags = [ultra]
        context.insert(candidate)
    }

    #if os(iOS)
    private static func installTasteDNAFixture(
        in context: ModelContext,
        brandIDRaw: String
    ) {
        let berry = Tag(
            syncID: UUID(uuidString: "23200000-0000-4000-8000-000000000001")!,
            name: "Berry",
            kind: .flavour,
            brandIDRaw: brandIDRaw
        )
        let citrus = Tag(
            syncID: UUID(uuidString: "23200000-0000-4000-8000-000000000002")!,
            name: "Citrus",
            kind: .flavour,
            brandIDRaw: brandIDRaw
        )
        context.insert(berry)
        context.insert(citrus)

        for index in 0..<12 {
            let highGroup = index < 6
            let suffix = String(format: "%012d", index + 1)
            let can = Can(
                backupID: UUID(uuidString: "23200000-0000-4000-8001-\(suffix)")!,
                name: highGroup ? "Berry Signal \(index + 1)" : "Citrus Signal \(index + 1)",
                brandIDRaw: brandIDRaw,
                status: .drank,
                rating: highGroup ? 5 : 2,
                tasteRating: highGroup ? 4.5 : 2.5,
                canDesignRating: 3.5,
                chaosRating: highGroup ? 2 : 4,
                emotionalAttachmentRating: highGroup ? 4 : 2,
                dateAdded: Date(timeIntervalSince1970: 1_700_000_000 + Double(index * 86_400)),
                dateDrank: Date(timeIntervalSince1970: 1_700_000_000 + Double(index * 86_400)),
                customPrice: highGroup ? 2.75 : 1.25,
                customCaffeineMilligrams: highGroup ? 200 : 80,
                customTaurineMilligrams: highGroup ? 2_000 : 500,
                customSugarGrams: highGroup ? 0 : 35,
                customSizeMilliliters: highGroup ? 500 : 250,
                isFavourite: highGroup && index < 3,
                occasionTags: highGroup ? ["Gaming"] : ["Commute"],
                moodTags: highGroup ? ["Focused", "Focused"] : ["Tired"],
                temperature: highGroup ? .cold : .roomTemperature,
                buyAgain: highGroup ? .yes : .no
            )
            // Every association is explicit fixture data, so the journey can validate evidence
            // without relying on name inference or user defaults from another simulator test.
            can.flavourTags = [highGroup ? berry : citrus]
            context.insert(can)
        }
    }

    private static func installPackagingVariantsFixture(
        in context: ModelContext,
        brandIDRaw: String
    ) {
        let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)
        let familyID = DrinkFamilyID.user(
            UUID(uuidString: "23300000-0000-4000-8000-000000000001")!
        )
        let family = DrinkFamily(
            syncID: UUID(uuidString: "23300000-0000-4000-8000-000000000002")!,
            familyIDRaw: familyID.rawValue,
            brandIDRaw: brandIDRaw,
            displayName: "Aurora Citrus",
            createdAt: fixedDate,
            updatedAt: fixedDate,
            revision: 1
        )
        let variants = [
            PackagingVariant(
                syncID: UUID(uuidString: "23300000-0000-4000-8000-000000000011")!,
                familyIDRaw: familyID.rawValue,
                brandIDRaw: brandIDRaw,
                displayLabel: "2004 silver launch",
                releaseYear: 2004,
                market: "UK",
                distinguishingNote: "Polished silver rim",
                logicalOrder: 0,
                createdAt: fixedDate,
                updatedAt: fixedDate,
                revision: 1
            ),
            PackagingVariant(
                syncID: UUID(uuidString: "23300000-0000-4000-8000-000000000012")!,
                familyIDRaw: familyID.rawValue,
                brandIDRaw: brandIDRaw,
                displayLabel: "2012 black tab",
                releaseYear: 2012,
                market: "Europe",
                distinguishingNote: "Matte midnight rim",
                logicalOrder: 1,
                createdAt: fixedDate,
                updatedAt: fixedDate,
                revision: 1
            ),
            PackagingVariant(
                syncID: UUID(uuidString: "23300000-0000-4000-8000-000000000013")!,
                familyIDRaw: familyID.rawValue,
                brandIDRaw: brandIDRaw,
                displayLabel: "2024 anniversary",
                releaseYear: 2024,
                market: "UK",
                distinguishingNote: "Archived foil celebration can",
                logicalOrder: 2,
                isArchived: true,
                createdAt: fixedDate,
                updatedAt: fixedDate,
                revision: 1
            ),
        ]
        let photos = [
            photoFixtureData(
                size: CGSize(width: 720, height: 1_280),
                color: .systemTeal,
                stripeFraction: 0.22
            ),
            photoFixtureData(
                size: CGSize(width: 720, height: 1_280),
                color: .systemIndigo,
                stripeFraction: 0.51
            ),
            photoFixtureData(
                size: CGSize(width: 720, height: 1_280),
                color: .systemOrange,
                stripeFraction: 0.78
            ),
        ]
        let canIDs = [
            UUID(uuidString: "23300000-0000-4000-8000-000000000021")!,
            UUID(uuidString: "23300000-0000-4000-8000-000000000022")!,
            UUID(uuidString: "23300000-0000-4000-8000-000000000023")!,
        ]
        let canDesignRatings = [2.5, 3.5, 4.5]
        let chaosRatings = [1.0, 3.0, 5.0]
        let emotionalAttachmentRatings = [4.0, 2.5, 3.5]
        for index in variants.indices {
            let date = fixedDate.addingTimeInterval(Double(index * 86_400))
            let can = Can(
                syncID: canIDs[index],
                name: "Aurora Citrus",
                backupID: UUID(uuidString: String(
                    format: "23300000-0000-4000-8000-%012d",
                    31 + index
                ))!,
                createdAt: date,
                updatedAt: date,
                revision: 1,
                brandIDRaw: brandIDRaw,
                status: .drank,
                rating: Double(3 + index) / 1.0,
                canDesignRating: canDesignRatings[index],
                chaosRating: chaosRatings[index],
                emotionalAttachmentRating: emotionalAttachmentRatings[index],
                photoData: photos[index],
                dateAdded: date,
                dateDrank: date
            )
            context.insert(can)
            context.insert(PackagingVariantLink(
                syncID: UUID(uuidString: String(
                    format: "23300000-0000-4000-8000-%012d",
                    41 + index
                ))!,
                canSyncID: can.syncID,
                variantID: variants[index].syncID,
                familyIDRaw: familyID.rawValue,
                brandIDRaw: brandIDRaw,
                isLinked: true,
                requiresResolution: false,
                createdAt: date,
                updatedAt: date,
                revision: 1
            ))
        }

        // A fourth same-brand, non-catalogue record remains explicitly unassigned. It proves the
        // collection presence filter and link workflow without relying on a matching name or photo.
        context.insert(Can(
            syncID: UUID(uuidString: "23300000-0000-4000-8000-000000000024")!,
            name: "Aurora Citrus prototype",
            backupID: UUID(uuidString: "23300000-0000-4000-8000-000000000034")!,
            createdAt: fixedDate.addingTimeInterval(3 * 86_400),
            updatedAt: fixedDate.addingTimeInterval(3 * 86_400),
            revision: 1,
            brandIDRaw: brandIDRaw,
            status: .bought,
            dateAdded: fixedDate.addingTimeInterval(3 * 86_400)
        ))
        context.insert(family)
        variants.forEach(context.insert)
    }
    #endif

    private static func statsPerformanceRecordCount(fixture: String?) -> Int? {
        switch fixture {
        case "stats-performance-small": 30
        case "stats-performance-medium": 300
        case "stats-performance-large": 1_000
        default: nil
        }
    }

    private static func collectionPerformanceConfiguration(
        fixture: String?
    ) -> (recordCount: Int, includesPhotos: Bool)? {
        switch fixture {
        case "collection-performance-1": (1, false)
        case "collection-performance-100": (100, false)
        case "collection-performance-1000": (1_000, false)
        case "collection-performance-photo-heavy": (1_000, true)
        default: nil
        }
    }

    private static func installCollectionPerformanceFixture(
        in context: ModelContext,
        recordCount: Int,
        includesPhotos: Bool
    ) {
        let auroraID = "11111111-1111-4111-8111-111111111111"
        let flavours = (0..<8).map { index in
            Tag(
                syncID: statsPerformanceUUID(namespace: 0x1901, index: index),
                name: "Collection Flavour \(index + 1)",
                kind: .flavour,
                brandIDRaw: auroraID
            )
        }
        let editions = (0..<4).map { index in
            Tag(
                syncID: statsPerformanceUUID(namespace: 0x1902, index: index),
                name: "Collection Edition \(index + 1)",
                kind: .edition,
                brandIDRaw: auroraID
            )
        }
        let specials = (0..<4).map { index in
            Tag(
                syncID: statsPerformanceUUID(namespace: 0x1903, index: index),
                name: "Collection Special \(index + 1)",
                kind: .special,
                brandIDRaw: nil
            )
        }
        (flavours + editions + specials).forEach(context.insert)

        #if os(iOS)
        let sharedPhotoData = includesPhotos
            ? photoFixtureData(
                size: CGSize(width: 1_440, height: 2_560),
                color: .systemIndigo,
                stripeFraction: 0.37
            )
            : nil
        #else
        let sharedPhotoData: Data? = nil
        #endif

        for index in 0..<recordCount {
            let date = Date(timeIntervalSince1970: 1_700_000_000 + Double(index * 3_600))
            let status = CanStatus.allCases[index % CanStatus.allCases.count]
            let can = Can(
                syncID: statsPerformanceUUID(namespace: 0x1904, index: index),
                backupID: statsPerformanceUUID(namespace: 0x1905, index: index),
                revision: 1,
                name: "Collection Performance Drink \(String(format: "%04d", index + 1))",
                brandIDRaw: auroraID,
                catalogueDrinkIDRaw: "collection-performance-\(index + 1)",
                status: status,
                rating: status == .drank ? Double((index % 10) + 1) / 2 : 0,
                photoData: sharedPhotoData,
                dateAdded: date,
                dateBought: status == .wishlist ? nil : date,
                dateDrank: status == .drank ? date : nil,
                isFavourite: index.isMultiple(of: 7),
                occasionTags: index.isMultiple(of: 2) ? ["work"] : ["gaming"],
                moodTags: index.isMultiple(of: 3) ? ["focused"] : ["energised"],
                size: index.isMultiple(of: 2) ? .ml500 : .ml250,
                buyAgain: BuyAgain.allCases[index % BuyAgain.allCases.count]
            )
            // Relationship-rich metadata makes chunking representative of real filters and search
            // while the photo-heavy variant isolates the external-storage risk from random input.
            can.flavourTags = [flavours[index % flavours.count]]
            can.editionTags = [editions[index % editions.count]]
            can.specialTags = [specials[index % specials.count]]
            context.insert(can)
        }
    }

    private static func installStatsPerformanceFixture(
        in context: ModelContext,
        recordCount: Int
    ) {
        let auroraID = "11111111-1111-4111-8111-111111111111"
        let summitID = "22222222-2222-4222-8222-222222222222"
        let dormantID = "99999999-9999-4999-8999-999999999999"
        let enabledBoundary = recordCount * 4 / 5
        let auroraBoundary = recordCount * 2 / 5
        let calendar: Calendar = {
            var value = Calendar(identifier: .gregorian)
            value.timeZone = TimeZone(secondsFromGMT: 0)!
            return value
        }()
        let startDate = calendar.date(
            from: DateComponents(year: 2023, month: 1, day: 1, hour: 12)
        )!

        var flavourTagsByBrand: [String: [Tag]] = [:]
        var editionTagsByBrand: [String: [Tag]] = [:]
        for (brandOffset, brandID) in [auroraID, summitID, dormantID].enumerated() {
            let flavours = (0..<8).map { index in
                Tag(
                    syncID: statsPerformanceUUID(namespace: 0x1891 + brandOffset, index: index),
                    name: "Flavour \(index + 1)",
                    kind: .flavour,
                    brandIDRaw: brandID
                )
            }
            let editions = (0..<4).map { index in
                Tag(
                    syncID: statsPerformanceUUID(namespace: 0x1894 + brandOffset, index: index),
                    name: "Edition \(index + 1)",
                    kind: .edition,
                    brandIDRaw: brandID,
                    caffeineMilligrams: 80 + (index * 40),
                    taurineMilligrams: 500 + (index * 250),
                    sugarGrams: 10 + (index * 7),
                    completionTotal: max(recordCount / 10, 1)
                )
            }
            flavourTagsByBrand[brandID] = flavours
            editionTagsByBrand[brandID] = editions
            (flavours + editions).forEach(context.insert)
        }
        let specialTags = (0..<4).map { index in
            Tag(
                syncID: statsPerformanceUUID(namespace: 0x1897, index: index),
                name: "Special \(index + 1)",
                kind: .special,
                brandIDRaw: nil
            )
        }
        specialTags.forEach(context.insert)

        for index in 0..<recordCount {
            let brandID: String
            if index < auroraBoundary {
                brandID = auroraID
            } else if index < enabledBoundary {
                brandID = summitID
            } else {
                brandID = dormantID
            }
            let status = CanStatus.allCases[index % CanStatus.allCases.count]
            let loggedDate = calendar.date(
                byAdding: .day,
                value: (index * 17) % 1_095,
                to: startDate
            )!
            let flavours = flavourTagsByBrand[brandID]!
            let editions = editionTagsByBrand[brandID]!
            let can = Can(
                syncID: statsPerformanceUUID(namespace: 0x1898, index: index),
                backupID: statsPerformanceUUID(namespace: 0x1899, index: index),
                revision: 1,
                name: "Performance Drink \(String(format: "%04d", index + 1))",
                brandIDRaw: brandID,
                catalogueDrinkIDRaw: "performance-\(index + 1)",
                status: status,
                rating: status == .drank ? Double((index % 10) + 1) / 2 : 0,
                tasteRating: Double((index % 9) + 1) / 2,
                canDesignRating: Double(((index + 2) % 9) + 1) / 2,
                chaosRating: Double(((index + 4) % 9) + 1) / 2,
                emotionalAttachmentRating: Double(((index + 6) % 9) + 1) / 2,
                dateAdded: loggedDate.addingTimeInterval(-86_400),
                dateBought: status == .wishlist ? nil : loggedDate.addingTimeInterval(-3_600),
                dateDrank: status == .drank ? loggedDate : nil,
                customPrice: index.isMultiple(of: 3) ? nil : Double((index % 12) + 8) / 10,
                customCaffeineMilligrams: index.isMultiple(of: 5) ? 120 + (index % 80) : nil,
                customTaurineMilligrams: index.isMultiple(of: 7) ? 800 + (index % 400) : nil,
                customSugarGrams: index.isMultiple(of: 11) ? 18 + (index % 30) : nil,
                customSizeMilliliters: index.isMultiple(of: 13) ? 330 : nil,
                isFavourite: index.isMultiple(of: 9),
                occasionTags: index.isMultiple(of: 4) ? ["study", "gaming"] : ["work"],
                moodTags: index.isMultiple(of: 6) ? ["focused", "calm"] : ["energised"],
                size: index.isMultiple(of: 2) ? .ml500 : .ml250,
                buyAgain: BuyAgain.allCases[index % BuyAgain.allCases.count]
            )
            // Deterministic multi-tag relationships exercise the same filtering and bucket work as
            // a realistic collection while keeping fixture generation independent from catalogues.
            can.flavourTags = [
                flavours[index % flavours.count],
                flavours[(index + 3) % flavours.count],
            ]
            can.editionTags = [editions[index % editions.count]]
            can.specialTags = [specialTags[index % specialTags.count]]
            context.insert(can)
        }
    }

    private static func statsPerformanceUUID(namespace: Int, index: Int) -> UUID {
        // The namespace/index pair is rendered into a valid UUID rather than using randomness, so
        // source membership and duplicate-identity behaviour are identical on every clean fixture.
        UUID(uuidString: String(
            format: "%08X-1890-4000-8000-%012X",
            namespace,
            index
        ))!
    }

    static func applyWishlistFeatureOverrideIfRequested() {
        if ProcessInfo.processInfo.environment["SIPPED_TEST_REDUCE_BACKGROUND_MOTION"] == "1" {
            // Performance tests isolate tab/content work from the independently audited ambient
            // background animation while using the same default consumed by the production view.
            userDefaults.set(true, forKey: SippedBackgroundMotionPreference.storageKey)
        }
        if SippedRealisticPerformanceFixtureSpecification(
            fixtureIdentifier: ProcessInfo.processInfo.environment["SIPPED_TEST_BRAND_FIXTURE"]
        ) != nil {
            // The dense context catalogue is isolated in the test session's defaults and shares
            // deterministic names with the persisted can relationships.
            try? ContextTagCatalogueStore.save(
                SippedRealisticPerformanceFixture.contextCatalogueDocument(),
                defaults: userDefaults
            )
        }
        guard let rawValue = ProcessInfo.processInfo.environment[
            "SIPPED_TEST_WISHLIST_FEATURES"
        ] else { return }
        // Only explicit zero/one values are recognised so a malformed test cannot silently force a
        // production-incompatible default into its isolated preference suite.
        if rawValue == "0" {
            userDefaults.set(false, forKey: WishlistFeaturePreference.storageKey)
        } else if rawValue == "1" {
            userDefaults.set(true, forKey: WishlistFeaturePreference.storageKey)
        }
    }

    static func applyThemeTransitionOverridesIfRequested() {
        guard ProcessInfo.processInfo.environment["SIPPED_TEST_THEME_TRANSITIONS"] == "1" else {
            return
        }
        // This isolated launch-only contract guarantees three visibly different semantic
        // palettes without changing a person's preferences or enabling ambient forever motion.
        userDefaults.set(SippedThemeMode.perBrand.rawValue, forKey: SippedThemeMode.storageKey)
        userDefaults.set(SippedAppTheme.classic.rawValue, forKey: SippedAppTheme.storageKey)
        userDefaults.set(true, forKey: SippedBackgroundMotionPreference.storageKey)
    }

    #if os(iOS)
    private static func installPhotoNavigationFixture(
        in context: ModelContext,
        brandIDRaw: String
    ) {
        let portraitRed = photoFixtureData(
            size: CGSize(width: 420, height: 760),
            color: .systemRed,
            stripeFraction: 0.22
        )
        let landscapeBlue = photoFixtureData(
            size: CGSize(width: 760, height: 420),
            color: .systemBlue,
            stripeFraction: 0.46
        )
        let portraitGreen = photoFixtureData(
            size: CGSize(width: 420, height: 760),
            color: .systemGreen,
            stripeFraction: 0.70
        )
        let fixtures: [(name: String, id: String, photoData: Data?, rating: Double)] = [
            // Alpha's visible rating gives the transition harness a deterministic programmed
            // decoration whose actual terminal spring can be measured on every retained run.
            ("Alpha Portrait", "61000000-0000-4000-8000-000000000001", portraitRed, 4.5),
            ("Bravo Landscape", "61000000-0000-4000-8000-000000000002", landscapeBlue, 0),
            ("Charlie Portrait", "61000000-0000-4000-8000-000000000003", portraitGreen, 0),
            ("Delta No Photo", "61000000-0000-4000-8000-000000000004", nil, 0),
        ]

        for (offset, fixture) in fixtures.enumerated() {
            // Collection defaults to newest-drank first, while its pre-result fallback uses oldest
            // added first. Opposing the drink dates keeps both paths in Alpha-to-Delta order and
            // prevents test timing from silently reversing the Previous/Next boundaries.
            let can = Can(
                name: fixture.name,
                backupID: UUID(uuidString: fixture.id)!,
                brandIDRaw: brandIDRaw,
                status: .drank,
                rating: fixture.rating,
                photoData: fixture.photoData,
                dateAdded: Date(timeIntervalSince1970: 1_700_001_000 + Double(offset)),
                dateDrank: Date(timeIntervalSince1970: 1_700_001_000 - Double(offset))
            )
            context.insert(can)
            if offset == 0 {
                // Alpha exercises the v8 gallery while the remaining records retain the legacy
                // single-primary fixtures used by rapid cross-record navigation tests.
                let galleryData: [Data]
                switch ProcessInfo.processInfo.environment["SIPPED_TEST_PHOTO_GALLERY"] {
                case "eight":
                    // Exercise the capacity boundary without decoding large personal photos or
                    // changing the ordinary three-photo fixture used by existing journeys.
                    galleryData = (0..<8).map { [portraitRed, landscapeBlue, portraitGreen][$0 % 3] }
                case "unavailable":
                    // Undecodable persisted bytes take the real loader's unavailable path. The
                    // surrounding valid photos prove that this page keeps its place in the pager.
                    galleryData = [portraitRed, Data("unavailable-photo".utf8), portraitGreen]
                default:
                    galleryData = [portraitRed, landscapeBlue, portraitGreen]
                }
                try? CanPhotoGalleryStore.replaceGallery(
                    for: can,
                    with: galleryData.enumerated().map {
                        CanPhotoDraft(data: $0.element, isPrimary: $0.offset == 0)
                    },
                    in: context
                )
                if let audio = try? voiceNoteFixtureData() {
                    // A real five-second AAC container stays active through XCTest's post-tap idle
                    // wait, so automation can observe pause and scrubbing without microphone access.
                    context.insert(CanVoiceNoteAttachment(
                        syncID: CanVoiceNotePolicy.stableIdentity(canSyncID: can.syncID),
                        ownerCanSyncID: can.syncID,
                        audioData: audio,
                        durationMilliseconds: 5_000
                    ))
                }
            }
        }
    }

    private static func voiceNoteFixtureData() throws -> Data {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sipped-ui-voice-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        let sourceFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 44_100,
            channels: 1,
            interleaved: false
        )!
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 96_000,
        ]
        do {
            let file = try AVAudioFile(
                forWriting: url,
                settings: settings,
                commonFormat: .pcmFormatFloat32,
                interleaved: false
            )
            let buffer = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: 220_500)!
            buffer.frameLength = 220_500
            try file.write(from: buffer)
        }
        return try Data(contentsOf: url)
    }

    private static func installRouteOwnerNavigationFixture(
        in context: ModelContext,
        brandIDRaw: String
    ) {
        let duplicateBackupID = UUID(uuidString: "62000000-0000-4000-8000-000000000002")!
        let today = Calendar.current.startOfDay(for: .now).addingTimeInterval(12 * 60 * 60)
        let fixtures: [(name: String, backupID: UUID, offset: TimeInterval)] = [
            (
                "Route Alpha",
                UUID(uuidString: "62000000-0000-4000-8000-000000000001")!,
                0
            ),
            ("Route Duplicate One", duplicateBackupID, 60),
            ("Route Duplicate Two", duplicateBackupID, 120),
            (
                "Route Delta",
                UUID(uuidString: "62000000-0000-4000-8000-000000000004")!,
                180
            ),
        ]

        for fixture in fixtures {
            // Two store rows deliberately share one durable backup UUID. Direct UI taps must retain
            // PersistentIdentifier long enough for every typed-route owner to open the exact row.
            context.insert(Can(
                name: fixture.name,
                backupID: fixture.backupID,
                brandIDRaw: brandIDRaw,
                status: .drank,
                rating: 4,
                dateAdded: today.addingTimeInterval(fixture.offset),
                dateDrank: today.addingTimeInterval(fixture.offset)
            ))
        }
    }

    private static func installContextInsightsNavigationFixture(
        in context: ModelContext,
        auroraIDRaw: String
    ) {
        let summitIDRaw = "22222222-2222-4222-8222-222222222222"
        let sharedTag = Tag(name: "Shared Spark", kind: .special, brandIDRaw: nil)
        let fixtures: [(name: String, backupID: UUID, brandIDRaw: String, offset: TimeInterval)] = [
            (
                "Context Twin",
                UUID(uuidString: "63000000-0000-4000-8000-000000000001")!,
                auroraIDRaw,
                0
            ),
            (
                "Context Middle",
                UUID(uuidString: "63000000-0000-4000-8000-000000000002")!,
                auroraIDRaw,
                60
            ),
            (
                "Context Twin",
                UUID(uuidString: "63000000-0000-4000-8000-000000000003")!,
                summitIDRaw,
                120
            ),
        ]

        for fixture in fixtures {
            let can = Can(
                backupID: fixture.backupID,
                name: fixture.name,
                brandIDRaw: fixture.brandIDRaw,
                status: .drank,
                rating: 4,
                dateAdded: Date(timeIntervalSince1970: 1_700_003_000 + fixture.offset),
                dateDrank: Date(timeIntervalSince1970: 1_700_003_000 + fixture.offset),
                occasionTags: ["testing"],
                moodTags: ["focused"]
            )
            // One shared special tag guarantees every fixture detail exposes a deterministic
            // Similar Drinks action, while duplicate names across brands prove identity routing.
            can.specialTags = [sharedTag]
            context.insert(can)
        }
        context.insert(sharedTag)
    }

    private static func photoFixtureData(
        size: CGSize,
        color: UIColor,
        stripeFraction: CGFloat
    ) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.jpegData(withCompressionQuality: 0.9) { context in
            // Distinct solid colours and stripe positions make stale artwork obvious in captured UI
            // evidence while keeping this deterministic fixture small and free of personal photos.
            color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.white.withAlphaComponent(0.72).setFill()
            let stripeWidth = max(size.width * 0.12, 12)
            context.fill(
                CGRect(
                    x: (size.width - stripeWidth) * stripeFraction,
                    y: 0,
                    width: stripeWidth,
                    height: size.height
                )
            )
        }
    }
    #endif

    private static func preferencesDirectoryURL() throws -> URL {
        let directory = try rootDirectoryURL().appendingPathComponent(
            "Preferences",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        return directory
    }

    private static func rootDirectoryURL() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("Sipped-UI-Tests", isDirectory: true)
            .appendingPathComponent(SippedProcessDefaults.uiTestSessionID, isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        return directory
    }

}
#endif
