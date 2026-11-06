import SwiftUI

// Visible shelf surfaces refresh their value clock at calendar boundaries and after suspension.
// The cancellable sleep avoids polling; date-window cache keys suppress redundant calculations.
private struct SmartShelfDateClock: ViewModifier {
  @Environment(\.scenePhase) private var scenePhase
  @Binding var dates: SmartShelfDateContext

  func body(content: Content) -> some View {
    content
      .task(id: scenePhase) {
        guard scenePhase == .active else { return }
        while !Task.isCancelled {
          dates = .init()
          guard let next = dates.calendar.date(byAdding: .day, value: 1,
            to: dates.calendar.startOfDay(for: dates.now)) else { return }
          do { try await Task.sleep(for: .seconds(max(next.timeIntervalSinceNow, 1))) }
          catch { return }
        }
      }
      .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in dates = .init() }
      .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in dates = .init() }
      .onReceive(NotificationCenter.default.publisher(for: NSLocale.currentLocaleDidChangeNotification)) { _ in dates = .init() }
      #if os(iOS)
      .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in dates = .init() }
      #else
      .onReceive(NotificationCenter.default.publisher(for: .init("NSSystemClockDidChangeNotification"))) { _ in dates = .init() }
      #endif
  }
}

extension View {
  func smartShelfDateClock(_ dates: Binding<SmartShelfDateContext>) -> some View {
    modifier(SmartShelfDateClock(dates: dates))
  }
}
