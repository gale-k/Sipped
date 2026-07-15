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
                    // Theme scopes observe only enablement and theme choices, avoiding repaint work
                    // when the broader preferences document records navigation or fridge edits.
                    .environment(
                        \.brandThemePreferencesProjection,
                        brandPreferencesController.themeProjection
                    )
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
