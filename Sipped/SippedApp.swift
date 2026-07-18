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

    init() {
        let brandController = SippedTestHostIsolation.isActive
            ? BrandPreferencesController(document: .defaultDocument())
            : BrandPreferencesController()
        _brandPreferencesController = StateObject(wrappedValue: brandController)
        let defaultLayout = FridgeLayoutDocument.defaultDocument(
            preferences: brandController.document
        )
        _fridgeLayoutController = StateObject(
            wrappedValue: SippedTestHostIsolation.isActive
                ? FridgeLayoutController(document: defaultLayout)
                : FridgeLayoutController(defaultDocument: defaultLayout)
        )
        // App icons are a per-device process concern, so their controller lives beside (rather
        // than inside) portable brand and fridge preference documents.
        _appIconController = StateObject(wrappedValue: AppIconSelectionController())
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
                LaunchLoadingView()
                    .environmentObject(brandPreferencesController)
                    .environmentObject(fridgeLayoutController)
                    .environmentObject(appIconController)
                    // Theme scopes observe only enablement and theme choices, avoiding repaint work
                    // when the broader preferences document records navigation or fridge edits.
                    .environment(
                        \.brandThemePreferencesProjection,
                        brandPreferencesController.themeProjection
                    )
                    .task {
                        // Restoration is best-effort and never delays persistence migration or
                        // turns a temporary macOS Dock-image problem into a launch failure.
                        #if DEBUG
                        enqueueRouteUITestOverrideIfRequested()
                        #endif
                        await appIconController.restoreAtLaunch()
                        #if DEBUG
                        await applyAppIconUITestOverrideIfRequested()
                        #endif
                    }
            }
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
