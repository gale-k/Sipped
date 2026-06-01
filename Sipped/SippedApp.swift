import SwiftUI
import SwiftData

@main
struct SippedApp: App {
    var sharedModelContainer: ModelContainer = {
        let schema = Schema([Can.self, Tag.self])

        // Attempt CloudKit-backed sync. Falls back to local if iCloud entitlements
        // are not yet configured — add the iCloud capability in Xcode (Target →
        // Signing & Capabilities → + iCloud → enable CloudKit, container: iCloud.Kai.Sipped)
        // to activate sync across iPhone and Mac.
        let cloudConfig = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .private("iCloud.Kai.Sipped")
        )
        if let container = try? ModelContainer(for: schema, configurations: [cloudConfig]) {
            return container
        }

        // Local fallback when CloudKit is unavailable.
        let localConfig = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [localConfig])
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(sharedModelContainer)
    }
}

