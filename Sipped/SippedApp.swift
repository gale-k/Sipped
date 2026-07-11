import SwiftUI
import SwiftData
#if os(iOS)
import UIKit
#endif

@main
struct SippedApp: App {
    init() {
        AchievementNotificationDelegate.install()
        #if os(iOS)
        configureNavigationBarTitleAppearance()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            LaunchLoadingView()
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
