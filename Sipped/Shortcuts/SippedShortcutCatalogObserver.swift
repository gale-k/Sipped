import AppIntents
import Combine
import SwiftData
import SwiftUI

// Publication is app-owned and reads committed rows in a fresh context. Entity queries themselves
// never mount a store. This small observer stays separate from the tab shell's render inputs.
struct SippedShortcutCatalogObserver: View {
  @Environment(\.modelContext) private var modelContext
  @Environment(\.scenePhase) private var scenePhase
  @EnvironmentObject private var preferences: BrandPreferencesController
  @EnvironmentObject private var cloudAdoption: SippedCloudAdoptionController

  var body: some View {
    Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
      .task { publish() }
      .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)
        .receive(on: DispatchQueue.main)) { _ in publish() }
      .onChange(of: preferences.document.brands) { _, _ in publish() }
      .onChange(of: cloudAdoption.managedImportRevision) { _, _ in publish() }
      .onChange(of: scenePhase) { _, phase in if phase == .active { publish() } }
  }

  private func publish() {
    guard let store = SippedShortcutCatalogStore.appStore() else { return }
    do {
      let committed = ModelContext(modelContext.container)
      committed.autosaveEnabled = false
      let snapshot = SippedShortcutCatalog.make(preferences: preferences.document,
        rows: try SmartShelfStore.rows(in: committed))
      if let previous = store.load(), previous.brands == snapshot.brands,
         previous.shelves == snapshot.shelves,
         snapshot.generatedAt.timeIntervalSince(previous.generatedAt) < 3_600 { return }
      // Atomic metadata writes are serialized on MainActor across scenes. A failed optional
      // publication preserves the old file, which expires rather than becoming authoritative.
      try store.write(snapshot)
      SippedAppShortcuts.updateAppShortcutParameters()
    } catch {
      // The next foreground, committed save or managed import retries without affecting the save.
    }
  }
}
