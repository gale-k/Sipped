import SwiftUI
import SwiftData

struct RootView: View {
    @AppStorage(SippedAppearanceMode.storageKey) private var appearanceModeRaw: String = SippedAppearanceMode.system.rawValue
    // Listen to the app theme here so the entire tab hierarchy redraws immediately when the palette changes.
    @AppStorage(SippedAppTheme.storageKey) private var appThemeRaw: String = SippedAppTheme.classic.rawValue
    @State private var selectedTab: Int = 0
    @State private var collectionPath: [Can] = []
    @State private var logPath: [Can] = []
    @State private var randomPath: [Can] = []
    @State private var statsPath: [Can] = []

    private var appearanceMode: SippedAppearanceMode {
        SippedAppearanceMode(rawValue: appearanceModeRaw) ?? .system
    }

    var body: some View {
        let _ = appThemeRaw

        TabView(selection: Binding(
            get: { selectedTab },
            set: { newTab in
                switch newTab {
                case 0: collectionPath = []
                case 1: logPath = []
                case 2: randomPath = []
                case 3: statsPath = []
                default: break
                }
                selectedTab = newTab
            }
        )) {
            CollectionView(navigationPath: $collectionPath)
                .tabItem { Label("Collection", systemImage: "square.grid.2x2.fill") }
                .tag(0)

            DrinkLogView(navigationPath: $logPath)
                .tabItem { Label("Log", systemImage: "calendar.badge.clock") }
                .tag(1)

            RandomDrinkView(navigationPath: $randomPath)
                .tabItem { Label("Random", systemImage: "shuffle") }
                .tag(2)

            StatsView(navigationPath: $statsPath)
                .tabItem { Label("Stats", systemImage: "chart.bar.xaxis") }
                .tag(3)

            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                .tag(4)
        }
        .tint(.monsterGreen)
        // The user-selected app appearance overrides the OS only when Light or Dark is chosen.
        .preferredColorScheme(appearanceMode.colorScheme)
    }
}

#Preview {
    RootView()
        .modelContainer(for: [Can.self, Tag.self], inMemory: true)
}
