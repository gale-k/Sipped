import SwiftUI
import SwiftData

struct RootView: View {
    var body: some View {
        TabView {
            CollectionView()
                .tabItem {
                    Label("Collection", systemImage: "square.grid.2x2.fill")
                }

            StatsView()
                .tabItem {
                    Label("Stats", systemImage: "chart.bar.xaxis")
                }

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape.fill")
                }
        }
        .tint(.monsterGreen)
    }
}

#Preview {
    RootView()
        .modelContainer(for: [Can.self, Tag.self], inMemory: true)
}
