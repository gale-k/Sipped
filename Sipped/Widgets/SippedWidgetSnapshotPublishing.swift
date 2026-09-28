#if os(iOS)
import Foundation
import SwiftData
import SwiftUI
import WidgetKit

// Only successful authoritative commits post this signal. The snapshot observer then refetches a
// fresh context, preventing failed or still-unsaved form edits from leaking into Home Screen data.
extension Notification.Name {
  nonisolated static let sippedAuthoritativeStoreDidChange = Notification.Name(
    "Kai.Sipped.authoritative-store-did-change"
  )
}

nonisolated enum SippedAuthoritativeStoreChange {
  static func report() {
    // Background restore contexts can commit off MainActor. Delivering from a main-actor task keeps
    // SwiftUI's onReceive callback on its owning executor without delaying or weakening the save.
    Task { @MainActor in
      NotificationCenter.default.post(name: .sippedAuthoritativeStoreDidChange, object: nil)
    }
  }
}

// One actor serialises atomic writes and timeline invalidations when save, preference, theme,
// CloudKit, and foreground events arrive close together.
private actor SippedWidgetSnapshotPublicationActor {
  static let shared = SippedWidgetSnapshotPublicationActor()

  func publish(_ snapshot: SippedWidgetSnapshot) {
    do {
      if try SippedWidgetSnapshotStore.appGroupStore().write(snapshot) {
        WidgetCenter.shared.reloadAllTimelines()
      }
    } catch {
      // Widgets are optional. A missing entitlement/container must never make an app save fail or
      // alter the user's collection; the next lifecycle or authoritative commit retries safely.
    }
  }
}

// RootView mounts this zero-sized observer once per scene. It reacts only to explicit committed
// state and small preference inputs, avoiding a broad @Query that would invalidate the tab shell.
struct SippedWidgetSnapshotObserver: View {
  @Environment(\.modelContext) private var modelContext
  @Environment(\.scenePhase) private var scenePhase
  @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
  @EnvironmentObject private var dailyAppearanceController: DailyAppearanceController
  @EnvironmentObject private var cloudAdoptionController: SippedCloudAdoptionController
  @AppStorage(SippedThemeMode.storageKey) private var themeModeRaw =
    SippedThemeMode.constant.rawValue
  @AppStorage(SippedAppTheme.storageKey) private var globalThemeRaw =
    SippedAppTheme.classic.rawValue

  var body: some View {
    Color.clear
      .frame(width: 0, height: 0)
      .accessibilityHidden(true)
      .task { publishCommittedSnapshot() }
      .onReceive(
        NotificationCenter.default.publisher(for: .sippedAuthoritativeStoreDidChange)
      ) { _ in
        publishCommittedSnapshot()
      }
      // Navigation fields change on every push but never participate in widget content.
      // Observing only brands avoids a full committed-store fetch during collection entry.
      .onChange(of: brandPreferencesController.document.brands) { _, _ in
        publishCommittedSnapshot()
      }
      .onChange(of: themeModeRaw) { _, _ in publishCommittedSnapshot() }
      .onChange(of: globalThemeRaw) { _, _ in publishCommittedSnapshot() }
      .onChange(of: dailyAppearanceController.environmentValue) { _, _ in
        publishCommittedSnapshot()
      }
      .onChange(of: cloudAdoptionController.managedImportRevision) { _, _ in
        publishCommittedSnapshot()
      }
      .onChange(of: scenePhase) { _, phase in
        if phase == .active { publishCommittedSnapshot() }
      }
  }

  @MainActor
  private func publishCommittedSnapshot() {
    guard !SippedTestHostIsolation.isActive else { return }
    do {
      // A new context reads the last successful transaction rather than any pending edits held by
      // a form's environment context at the instant the notification was delivered.
      let committedContext = ModelContext(modelContext.container)
      committedContext.autosaveEnabled = false
      let records = try committedContext.fetch(FetchDescriptor<Can>()).map(
        SippedWidgetRecordProjection.init(can:)
      )
      let dailyAppearance = dailyAppearanceController.environmentValue
      let effectiveGlobalThemeRaw = dailyAppearance.effectiveThemeRaw(manual: globalThemeRaw)
      let effectiveMode: SippedThemeMode = dailyAppearance.isEnabled
        ? .constant
        : (SippedThemeMode(rawValue: themeModeRaw) ?? .constant)
      let snapshot = SippedWidgetSnapshotBuilder.make(
        records: records,
        preferences: brandPreferencesController.document,
        themeMode: effectiveMode,
        globalThemeID: ThemeID(rawValue: effectiveGlobalThemeRaw),
        now: .now,
        calendar: .autoupdatingCurrent
      )
      Task { await SippedWidgetSnapshotPublicationActor.shared.publish(snapshot) }
    } catch {
      // A transient read failure preserves the last complete snapshot. The widget labels it stale
      // after the documented age limit rather than replacing confirmed data with invented zeros.
    }
  }
}
#endif
