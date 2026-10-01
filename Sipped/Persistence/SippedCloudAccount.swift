import CloudKit
import Combine
import CryptoKit
import Foundation

// Account status and the one-way fingerprint are intentionally separated from CloudKit user data.
// The fingerprint is device-local evidence used only to prevent one account's replica being seeded
// into a different account; the underlying CloudKit record name is never persisted or displayed.
nonisolated enum SippedCloudAccountSnapshot: Equatable, Sendable {
  case available(fingerprint: String)
  case noAccount
  case restricted
  case temporarilyUnavailable
  case couldNotDetermine

  var isAvailable: Bool {
    if case .available = self { return true }
    return false
  }

  var fingerprint: String? {
    guard case .available(let fingerprint) = self else { return nil }
    return fingerprint
  }
}

// A manual Settings check is historical evidence, so its result and completion time must remain
// one value even if CKAccountChanged later publishes a different live account snapshot.
nonisolated struct SippedCloudAccountCheckResult: Equatable, Sendable {
  let snapshot: SippedCloudAccountSnapshot
  let completedAt: Date
}

// A request's historical evidence is separate from its authority over live account state. The
// monitor checks the opaque identity again before a caller uses this result for current decisions.
nonisolated struct SippedCloudAccountRefreshResult: Sendable {
  let check: SippedCloudAccountCheckResult
  fileprivate let requestID: UUID
}

// Settings performs quiet lifecycle refreshes as well as explicit checks. Only a user-initiated
// request should publish the historical result shown beside the button.
nonisolated enum SippedCloudAccountRefreshSource: Equatable, Sendable {
  case automatic
  case userInitiated
}

nonisolated protocol SippedCloudAccountProviding: Sendable {
  func snapshot() async -> SippedCloudAccountSnapshot
}

// Production account checks use Apple's account APIs only. This type does not fetch application
// records and therefore cannot read, create or mutate the user's Sipped CloudKit content.
nonisolated struct SippedCloudAccountProvider: SippedCloudAccountProviding {
  let containerIdentifier: String

  init(containerIdentifier: String = SippedCloudContainer.identifier) {
    self.containerIdentifier = containerIdentifier
  }

  func snapshot() async -> SippedCloudAccountSnapshot {
    let container = CKContainer(identifier: containerIdentifier)
    do {
      switch try await container.accountStatus() {
      case .available:
        let recordID = try await container.userRecordID()
        return .available(
          fingerprint: Self.fingerprint(
            containerIdentifier: containerIdentifier,
            recordName: recordID.recordName
          ))
      case .noAccount:
        return .noAccount
      case .restricted:
        return .restricted
      case .temporarilyUnavailable:
        return .temporarilyUnavailable
      case .couldNotDetermine:
        return .couldNotDetermine
      @unknown default:
        return .couldNotDetermine
      }
    } catch let error as CKError {
      // Account checks can fail while offline even though the last local replica remains readable.
      // Keep that state distinct from a confirmed sign-out or restriction.
      switch error.code {
      case .notAuthenticated:
        return .noAccount
      case .accountTemporarilyUnavailable, .networkFailure, .networkUnavailable,
        .requestRateLimited, .serviceUnavailable, .zoneBusy:
        return .temporarilyUnavailable
      default:
        return .couldNotDetermine
      }
    } catch {
      return .couldNotDetermine
    }
  }

  private static func fingerprint(
    containerIdentifier: String,
    recordName: String
  ) -> String {
    let material = Data(
      "sipped-cloud-account-v1|\(containerIdentifier)|\(recordName)".utf8
    )
    return SHA256.hash(data: material)
      .map { String(format: "%02x", $0) }
      .joined()
  }
}

// The monitor centralises CKAccountChanged handling. Requests can overlap, but only the newest
// started, non-cancelled request may publish; an obsolete response remains historical evidence.
@MainActor
final class SippedCloudAccountMonitor: ObservableObject {
  @Published private(set) var snapshot: SippedCloudAccountSnapshot = .couldNotDetermine

  private let provider: any SippedCloudAccountProviding
  private let notificationCenter: NotificationCenter
  private var accountChangedObserver: NSObjectProtocol?
  private var latestRequest: RefreshRequest?
  private var publishedRequestID: UUID?

  // Retaining the provider task lets adoption await an already-started account-change request
  // instead of using the preceding snapshot or creating another competing account query.
  private struct RefreshRequest {
    let id: UUID
    let task: Task<SippedCloudAccountCheckResult?, Never>
  }

  init(
    provider: any SippedCloudAccountProviding = SippedCloudAccountProvider(),
    notificationCenter: NotificationCenter = .default,
    observesAccountChanges: Bool = true
  ) {
    self.provider = provider
    self.notificationCenter = notificationCenter
    if observesAccountChanges {
      accountChangedObserver = notificationCenter.addObserver(
        forName: .CKAccountChanged,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        Task { @MainActor [weak self] in
          await self?.refresh()
        }
      }
    }
  }

  deinit {
    if let accountChangedObserver {
      notificationCenter.removeObserver(accountChangedObserver)
    }
  }

  @discardableResult
  func refresh() async -> SippedCloudAccountRefreshResult? {
    guard !Task.isCancelled else { return nil }
    let provider = provider
    let task = Task {
      let snapshot = await provider.snapshot()
      // Providers may finish despite cancellation. Their response must not become live state or
      // a completed manual check after the requesting task was cancelled.
      guard !Task.isCancelled else { return SippedCloudAccountCheckResult?.none }
      return SippedCloudAccountCheckResult(snapshot: snapshot, completedAt: .now)
    }
    let request = RefreshRequest(id: UUID(), task: task)
    latestRequest = request
    return await withTaskCancellationHandler {
      await finish(request)
    } onCancel: {
      // This caller owns only its provider task; cancelling it never cancels a newer request.
      task.cancel()
    }
  }

  func isCurrent(_ result: SippedCloudAccountRefreshResult) -> Bool {
    latestRequest?.id == result.requestID && publishedRequestID == result.requestID
  }

  func refreshCurrentSnapshot() async throws -> SippedCloudAccountSnapshot {
    var result = await refresh()
    while true {
      try Task.checkCancellation()
      if let result, isCurrent(result) { return result.check.snapshot }
      guard let request = latestRequest else { throw CancellationError() }
      // Follow any superseding request, including one that starts while this await is suspended.
      // Waiting never gives this caller ownership of that other request's cancellation.
      result = await finish(request)
      if result == nil, latestRequest?.id == request.id {
        try Task.checkCancellation()
        // A different caller cancelled the latest query. Obtain fresh evidence rather than
        // reviving an older response or treating that cancellation as this adoption's cancellation.
        result = await refresh()
      }
    }
  }

  private func finish(_ request: RefreshRequest) async -> SippedCloudAccountRefreshResult? {
    guard let check = await request.task.value,
      !Task.isCancelled, !request.task.isCancelled
    else { return nil }
    let result = SippedCloudAccountRefreshResult(check: check, requestID: request.id)
    if latestRequest?.id == request.id, publishedRequestID != request.id {
      // Check authority after suspension, and publish once even when adoption also awaited this
      // task. Older completions can return their raw history but cannot replace the live snapshot.
      publishedRequestID = request.id
      snapshot = check.snapshot
    }
    return result
  }
}
