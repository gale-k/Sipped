import Foundation
import SwiftData
import os

// Keep watching while restore prepares its private transaction. Only explicitly owned preference
// saves are exempt; another context's save must still invalidate the reviewed collection state.
@MainActor
final class BackupRestoreStoreChangeMonitor: @unchecked Sendable {
    private nonisolated struct State: Sendable {
        var hasObservedSave = false
        var ownedSaveCounts: [ObjectIdentifier: Int] = [:]
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let notificationCenter: NotificationCenter
    private var observer: NSObjectProtocol?

    init(notificationCenter: NotificationCenter = .default) {
        self.notificationCenter = notificationCenter
        observer = notificationCenter.addObserver(
            forName: ModelContext.didSave,
            object: nil,
            queue: nil
        ) { [weak self] notification in
            let contextID = (notification.object as? ModelContext).map(ObjectIdentifier.init)
            self?.state.withLock { state in
                if let contextID, state.ownedSaveCounts[contextID] != nil { return }
                // Unknown senders remain invalidating. Never infer ownership from timing or
                // silence every observer while the restore's preference context is saving.
                state.hasObservedSave = true
            }
        }
    }

    nonisolated var hasObservedSave: Bool {
        state.withLock { $0.hasObservedSave }
    }

    func saveOwnedChanges(
        in context: ModelContext,
        saveChanges: (ModelContext) throws -> Void = { try $0.saveWithRollback() }
    ) throws {
        let contextID = ObjectIdentifier(context)
        state.withLock { $0.ownedSaveCounts[contextID, default: 0] += 1 }
        defer {
            state.withLock { state in
                let remaining = state.ownedSaveCounts[contextID, default: 1] - 1
                state.ownedSaveCounts[contextID] = remaining > 0 ? remaining : nil
            }
        }
        // didSave is delivered synchronously on the saving queue. The exemption ends on return
        // or failure, and nested owned saves cannot prematurely remove an outer exemption.
        try saveChanges(context)
    }

    deinit {
        if let observer {
            notificationCenter.removeObserver(observer)
        }
    }
}
