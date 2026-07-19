import SwiftUI
import SwiftData
#if os(iOS)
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

    init() {
        let brandController: BrandPreferencesController
        #if DEBUG
        if SippedTestHostIsolation.isActive {
            brandController = BrandPreferencesController(document: .defaultDocument())
        } else if SippedUITestConfiguration.isActive {
            brandController = SippedUITestConfiguration.makeBrandPreferencesController()
        } else {
            brandController = BrandPreferencesController()
        }
        #else
        // Release builds never contain XCTest fixture-file hooks. The hosted-test guard remains
        // valid in every configuration so a Release test host still cannot open personal data.
        brandController = SippedTestHostIsolation.isActive
            ? BrandPreferencesController(document: .defaultDocument())
            : BrandPreferencesController()
        #endif
        _brandPreferencesController = StateObject(wrappedValue: brandController)
        let defaultLayout = FridgeLayoutDocument.defaultDocument(
            preferences: brandController.document
        )
        let fridgeController: FridgeLayoutController
        #if DEBUG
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
        #if DEBUG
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
        #if DEBUG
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
                #if DEBUG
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
        LaunchLoadingView()
            .environmentObject(brandPreferencesController)
            .environmentObject(fridgeLayoutController)
            .environmentObject(appIconController)
            .environmentObject(dailyAppearanceController)
            .environment(\.dailyAppearance, dailyAppearanceController.environmentValue)
            // Theme scopes observe only enablement and theme choices, avoiding repaint work when
            // the broader preferences document records navigation or fridge edits.
            .environment(
                \.brandThemePreferencesProjection,
                brandPreferencesController.themeProjection
            )
            .task {
                // Restoration is best-effort and never delays persistence migration or turns a
                // temporary macOS Dock-image problem into a launch failure.
                #if DEBUG
                enqueueRouteUITestOverrideIfRequested()
                #endif
                await appIconController.restoreAtLaunch()
                #if DEBUG
                await applyAppIconUITestOverrideIfRequested()
                #endif
            }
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

    #if DEBUG
    @MainActor
    private func enqueueRouteUITestOverrideIfRequested() {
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

        // The explicit test-only launch hook drives the production async adapter. It never exists
        // in Release builds and lets UI automation verify system success before state persistence.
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
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        if environment["SIPPED_UI_TESTING"] == "1" {
            return UserDefaults(suiteName: "Kai.Sipped.UITests.\(uiTestSessionID)") ?? .standard
        }
        #endif
        return .standard
    }

    #if DEBUG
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

#if DEBUG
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
            if ProcessInfo.processInfo.environment["SIPPED_TEST_BRAND_FIXTURE"] == "supported-defaults" {
                // Visual journeys can request the historical supported-brand document without
                // touching personal preferences or weakening neutral production first launch.
                return BrandPreferencesController(
                    document: .defaultDocument(),
                    store: store
                )
            }
            return BrandPreferencesController(
                document: try store.load(),
                store: store
            )
        } catch {
            // A visible load error is preferable to falling through to the developer's live file.
            return BrandPreferencesController(document: .defaultDocument())
        }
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
