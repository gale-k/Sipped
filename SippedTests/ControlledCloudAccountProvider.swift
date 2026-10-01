import Foundation
@testable import Sipped

// Each delayed invocation has its own continuation, so tests can pin different account replies
// and choose their completion order without depending on wall-clock CloudKit timing.
actor ControlledCloudAccountProvider: SippedCloudAccountProviding {
  private let initialSnapshot: SippedCloudAccountSnapshot
  private var delaysRequests: Bool
  private var pending: [Int: CheckedContinuation<SippedCloudAccountSnapshot, Never>] = [:]
  private(set) var callCount = 0

  init(
    initialSnapshot: SippedCloudAccountSnapshot = .couldNotDetermine,
    delaysRequests: Bool = true
  ) {
    self.initialSnapshot = initialSnapshot
    self.delaysRequests = delaysRequests
  }

  func snapshot() async -> SippedCloudAccountSnapshot {
    callCount += 1
    let request = callCount
    guard delaysRequests else { return initialSnapshot }
    return await withCheckedContinuation { pending[request] = $0 }
  }

  func delayRequests() {
    delaysRequests = true
  }

  func resumeAutomaticReplies() {
    // Later adoption boundaries can use the stable initial account while the two pinned overlap
    // responses remain independently controlled by their original continuations.
    delaysRequests = false
  }

  func complete(_ request: Int, with snapshot: SippedCloudAccountSnapshot) throws {
    guard let continuation = pending.removeValue(forKey: request) else {
      throw ProviderError.missingRequest
    }
    continuation.resume(returning: snapshot)
  }

  func waitForRequest(_ request: Int) async throws {
    // Poll only for registration, never to choose response order. A deadline turns a missing
    // production query into a test failure instead of leaving a continuation suspended forever.
    let deadline = Date.now.addingTimeInterval(5)
    while callCount < request {
      guard Date.now < deadline else { throw ProviderError.timedOut }
      try await Task.sleep(for: .milliseconds(5))
    }
  }

  private enum ProviderError: Error {
    case missingRequest
    case timedOut
  }
}
