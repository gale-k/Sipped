#if DEBUG || SIPPED_PERFORMANCE_VALIDATION
import Foundation

// An isolated UI-test launch can inject value deliveries through the real parser and inbox.
// Production builds never accept this URL host; the session match confines it to synthetic data.
@MainActor enum SippedShortcutUITestTransport {
  private struct Delivery: Decodable {
    enum Source: String, Decodable { case url, shortcut }
    let id: UUID
    let url: URL
    let source: Source?
  }

  static func enqueueLaunchOverrides() {
    guard ProcessInfo.processInfo.environment["SIPPED_UI_TESTING"] == "1",
          let raw = ProcessInfo.processInfo.environment["SIPPED_TEST_SHORTCUT_REQUESTS"],
          let data = raw.data(using: .utf8) else { return }
    enqueue(data)
  }

  static func receive(_ url: URL) -> Bool {
    guard ProcessInfo.processInfo.environment["SIPPED_UI_TESTING"] == "1",
          url.scheme == "sipped", url.host == "shortcut-test",
          let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
          let session = components.queryItems?.first(where: { $0.name == "session" })?.value,
          session == SippedProcessDefaults.uiTestSessionID,
          let payload = components.queryItems?.first(where: { $0.name == "payload" })?.value,
          let data = Data(base64Encoded: payload) else { return false }
    enqueue(data)
    return true
  }

  private static func enqueue(_ data: Data) {
    guard let deliveries = try? JSONDecoder().decode([Delivery].self, from: data) else { return }
    for delivery in deliveries {
      // Mixed-source fixtures enter the same parser and queue as a real launch URL and intent.
      if delivery.source == .url {
        AppRouteInbox.shared.receive(delivery.url)
      } else if let request = try? AppRouteURLCodec.request(from: delivery.url) {
        AppRouteInbox.shared.enqueueShortcut(request, invocationID: delivery.id)
      }
    }
  }
}
#endif
