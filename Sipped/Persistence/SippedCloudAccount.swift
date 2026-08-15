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

// The monitor centralises CKAccountChanged handling so Settings and adoption cannot race separate
// account reads. Every notification is followed by a fresh status/fingerprint check.
@MainActor
final class SippedCloudAccountMonitor: ObservableObject {
  @Published private(set) var snapshot: SippedCloudAccountSnapshot = .couldNotDetermine

  private let provider: any SippedCloudAccountProviding
  private let notificationCenter: NotificationCenter
  private var accountChangedObserver: NSObjectProtocol?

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
  func refresh() async -> SippedCloudAccountSnapshot {
    // Return the result from this exact provider call. Reading the mutable published property after
    // suspension could instead pick up a concurrently completed account-change refresh.
    let refreshedSnapshot = await provider.snapshot()
    snapshot = refreshedSnapshot
    return refreshedSnapshot
  }
}
