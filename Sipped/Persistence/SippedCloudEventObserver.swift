import CoreData
import Foundation

nonisolated enum SippedCloudManagedEventType: String, Codable, Equatable, Sendable {
  case setup
  case `import`
  case export
}

nonisolated struct SippedCloudManagedEventEvidence: Codable, Equatable, Sendable {
  let type: SippedCloudManagedEventType
  let startedAt: Date
  let endedAt: Date
  let succeeded: Bool
  let errorDescription: String?
}

@MainActor
protocol SippedCloudEventObserving: AnyObject {
  func events(since date: Date) async throws -> [SippedCloudManagedEventEvidence]
  func waitForSuccessfulEvent(
    type: SippedCloudManagedEventType,
    after date: Date,
    timeout: Duration
  ) async throws -> SippedCloudManagedEventEvidence
  func setCompletionHandler(
    _ handler: @escaping @MainActor @Sendable (SippedCloudManagedEventEvidence) -> Void
  )
}

extension SippedCloudEventObserving {
  // Test doubles that only support adoption waits need not implement ongoing event delivery.
  func setCompletionHandler(
    _ handler: @escaping @MainActor @Sendable (SippedCloudManagedEventEvidence) -> Void
  ) {}
}

// Core Data keeps event history inside its persistent coordinator, which SwiftData does not expose.
// This small device-local journal therefore records only managed-event evidence, never user data.
// Durable timestamps allow a terminated seed or hydration to reuse the event that already finished.
nonisolated struct SippedCloudEventJournalStore: Sendable {
  private struct Document: Codable {
    static let currentFormatVersion = 1

    let formatVersion: Int
    var events: [SippedCloudManagedEventEvidence]
  }

  private static let filename = "managed-cloud-events-v1.json"
  private static let retainedEventLimit = 256
  let directoryURL: URL

  init(directoryURL: URL? = nil) throws {
    self.directoryURL =
      try directoryURL ?? SippedCloudAdoptionLedgerStore.defaultDirectoryURL()
  }

  var journalURL: URL {
    directoryURL.appendingPathComponent(Self.filename)
  }

  func read() throws -> [SippedCloudManagedEventEvidence] {
    guard FileManager.default.fileExists(atPath: journalURL.path) else { return [] }
    let document = try Self.decoder().decode(
      Document.self,
      from: Data(contentsOf: journalURL)
    )
    guard document.formatVersion == Document.currentFormatVersion else {
      throw SippedCloudEventJournalError.unsupportedContract
    }
    return document.events.sorted(by: Self.eventPrecedes)
  }

  func append(_ evidence: SippedCloudManagedEventEvidence) throws {
    var events = try read()
    if !events.contains(evidence) {
      events.append(evidence)
    }
    events.sort(by: Self.eventPrecedes)
    if events.count > Self.retainedEventLimit {
      events.removeFirst(events.count - Self.retainedEventLimit)
    }
    let document = Document(
      formatVersion: Document.currentFormatVersion,
      events: events
    )
    try FileManager.default.createDirectory(
      at: directoryURL,
      withIntermediateDirectories: true
    )
    let data = try Self.encoder().encode(document)
    try data.write(to: journalURL, options: .atomic)
    // Compare the published encoding so an append succeeds only after the complete, precisely
    // timestamped journal can be decoded and reproduced.
    guard
      let published = try? Data(contentsOf: journalURL),
      let decoded = try? Self.decoder().decode(Document.self, from: published),
      decoded.formatVersion == Document.currentFormatVersion,
      try Self.encoder().encode(decoded) == data
    else {
      throw SippedCloudEventJournalError.writeVerificationFailed
    }
  }

  private static func eventPrecedes(
    _ lhs: SippedCloudManagedEventEvidence,
    _ rhs: SippedCloudManagedEventEvidence
  ) -> Bool {
    if lhs.startedAt != rhs.startedAt { return lhs.startedAt < rhs.startedAt }
    if lhs.endedAt != rhs.endedAt { return lhs.endedAt < rhs.endedAt }
    return lhs.type.rawValue < rhs.type.rawValue
  }

  private static func encoder() -> JSONEncoder {
    SippedCloudOperationalJSON.makeEncoder()
  }

  private static func decoder() -> JSONDecoder {
    SippedCloudOperationalJSON.makeDecoder()
  }
}

// Managed SwiftData remains responsible for every user-data import and export. This observer turns
// Core Data's documented event notification into durable, device-local evidence without claiming
// that iCloud has a global "fully synced" state.
@MainActor
final class SippedCloudEventObserver: SippedCloudEventObserving, @unchecked Sendable {
  private let notificationCenter: NotificationCenter
  private let journalStore: SippedCloudEventJournalStore?
  private var eventObserver: NSObjectProtocol?
  private var recordedEvents: [SippedCloudManagedEventEvidence] = []
  private var journalFailureDescription: String?
  private var completionHandler:
    (@MainActor @Sendable (SippedCloudManagedEventEvidence) -> Void)?

  init(
    notificationCenter: NotificationCenter = .default,
    journalStore: SippedCloudEventJournalStore? = nil
  ) {
    self.notificationCenter = notificationCenter
    if let journalStore {
      self.journalStore = journalStore
    } else {
      do {
        self.journalStore = try SippedCloudEventJournalStore()
      } catch {
        self.journalStore = nil
        journalFailureDescription = error.localizedDescription
      }
    }
    eventObserver = notificationCenter.addObserver(
      forName: NSPersistentCloudKitContainer.eventChangedNotification,
      object: nil,
      queue: .main
    ) { [weak self] notification in
      guard
        let event = notification.userInfo?[
          NSPersistentCloudKitContainer.eventNotificationUserInfoKey
        ] as? NSPersistentCloudKitContainer.Event,
        let evidence = Self.evidence(from: event)
      else { return }
      // The observer is registered on the main queue, so record synchronously before returning
      // from the callback. This minimises the only unavoidable process-termination window.
      MainActor.assumeIsolated { [weak self] in
        self?.record(evidence)
      }
    }
  }

  deinit {
    if let eventObserver {
      notificationCenter.removeObserver(eventObserver)
    }
  }

  func events(since date: Date) async throws -> [SippedCloudManagedEventEvidence] {
    if let journalFailureDescription {
      throw SippedCloudManagedEventError.evidenceUnavailable(
        journalFailureDescription
      )
    }
    var events = recordedEvents
    if let journalStore {
      do {
        for event in try journalStore.read() where !events.contains(event) {
          events.append(event)
        }
      } catch {
        throw SippedCloudManagedEventError.evidenceUnavailable(
          error.localizedDescription
        )
      }
    }
    // An operation that started before this store checkpoint cannot prove the new transaction,
    // even when its callback happened to finish afterwards.
    return events.filter { $0.startedAt >= date }.sorted {
      $0.endedAt < $1.endedAt
    }
  }

  func waitForSuccessfulEvent(
    type: SippedCloudManagedEventType,
    after date: Date,
    timeout: Duration
  ) async throws -> SippedCloudManagedEventEvidence {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while clock.now < deadline {
      try Task.checkCancellation()
      let matching = try await events(since: date).filter { $0.type == type }
      if let latest = matching.last, !latest.succeeded {
        throw SippedCloudManagedEventError.failed(
          type: type,
          detail: latest.errorDescription
            ?? "CloudKit did not provide an error description."
        )
      }
      if let latest = matching.last, latest.succeeded {
        return latest
      }
      try await Task.sleep(for: .milliseconds(100))
    }
    throw SippedCloudManagedEventError.timedOut(type: type)
  }

  func setCompletionHandler(
    _ handler: @escaping @MainActor @Sendable (SippedCloudManagedEventEvidence) -> Void
  ) {
    completionHandler = handler
  }

  // Internal visibility lets local-only tests drive the exact durable completion seam without
  // constructing Apple's opaque NSPersistentCloudKitContainer.Event type.
  func record(_ evidence: SippedCloudManagedEventEvidence) {
    defer {
      // Delivery follows durable recording when possible. The controller still receives the
      // evidence if journalling fails so it can surface that failure without leaving imported
      // records unreconciled in memory.
      completionHandler?(evidence)
    }
    if !recordedEvents.contains(evidence) {
      recordedEvents.append(evidence)
    }
    guard let journalStore else {
      journalFailureDescription =
        journalFailureDescription
        ?? "The managed CloudKit event journal is unavailable."
      return
    }
    do {
      try journalStore.append(evidence)
    } catch {
      journalFailureDescription = error.localizedDescription
    }
  }

  nonisolated private static func evidence(
    from event: NSPersistentCloudKitContainer.Event
  ) -> SippedCloudManagedEventEvidence? {
    guard let endedAt = event.endDate else { return nil }
    let type: SippedCloudManagedEventType
    switch event.type {
    case .setup:
      type = .setup
    case .import:
      type = .import
    case .export:
      type = .export
    @unknown default:
      return nil
    }
    return SippedCloudManagedEventEvidence(
      type: type,
      startedAt: event.startDate,
      endedAt: endedAt,
      succeeded: event.succeeded,
      errorDescription: event.error?.localizedDescription
    )
  }
}

nonisolated enum SippedCloudManagedEventError: LocalizedError, Equatable {
  case failed(type: SippedCloudManagedEventType, detail: String)
  case timedOut(type: SippedCloudManagedEventType)
  case evidenceUnavailable(String)

  var errorDescription: String? {
    switch self {
    case .failed(let type, let detail):
      "The managed iCloud \(type.rawValue) failed. \(detail)"
    case .timedOut(let type):
      "Sipped is still waiting for the managed iCloud \(type.rawValue). You can resume later."
    case .evidenceUnavailable(let detail):
      "Sipped could not preserve managed iCloud event evidence. \(detail)"
    }
  }
}

nonisolated enum SippedCloudEventJournalError: LocalizedError, Equatable {
  case unsupportedContract
  case writeVerificationFailed

  var errorDescription: String? {
    switch self {
    case .unsupportedContract:
      "The managed CloudKit event journal uses an unsupported format."
    case .writeVerificationFailed:
      "The managed CloudKit event journal could not be read back after writing."
    }
  }
}
