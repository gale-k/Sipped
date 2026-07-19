#if os(macOS)
import SwiftUI

// SwiftUI publishes this value from each WindowGroup so application commands can address the
// scene that owns keyboard focus instead of racing process-wide route consumers.
private struct SippedRouteConsumerFocusedValueKey: FocusedValueKey {
  typealias Value = UUID
}

extension FocusedValues {
  var sippedRouteConsumerID: UUID? {
    get { self[SippedRouteConsumerFocusedValueKey.self] }
    set { self[SippedRouteConsumerFocusedValueKey.self] = newValue }
  }
}

// This command set exists only in the macOS build. Settings remains an in-app destination, while
// the standard application-menu title and Command-, shortcut follow the focused window.
struct SippedMacOSAppCommands: Commands {
  @FocusedValue(\.sippedRouteConsumerID) private var focusedRouteConsumerID

  var body: some Commands {
    CommandGroup(replacing: .appSettings) {
      Button("Settings…") {
        AppRouteInbox.shared.enqueueAppCommand(
          AppNavigationRequest(selectedTab: .settings, scope: .allEnabled),
          targetConsumerID: focusedRouteConsumerID
        )
      }
      .keyboardShortcut(",", modifiers: .command)
    }
  }
}
#endif
