import Foundation

// NavigationStack can publish related scope and path changes in adjacent callbacks. This small
// process-local coordinator keeps only the final persistence action, reducing redundant file writes
// without delaying navigation itself.
@MainActor
final class NavigationSnapshotDebouncer {
    private var pendingTask: Task<Void, Never>?
    private var generation = UUID()

    func schedule(
        delay: Duration = .milliseconds(50),
        action: @escaping @MainActor @Sendable () -> Void
    ) {
        pendingTask?.cancel()
        let scheduledGeneration = UUID()
        generation = scheduledGeneration
        pendingTask = Task { @MainActor in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            action()
            // The action can synchronously publish another route change. Only clear the handle if
            // this is still the newest generation; otherwise `cancel()` must retain the replacement.
            if generation == scheduledGeneration {
                pendingTask = nil
            }
        }
    }

    func cancel() {
        pendingTask?.cancel()
        pendingTask = nil
        generation = UUID()
    }
}
