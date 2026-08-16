import SwiftData

extension ModelContext {
    /// Saves the current transaction and restores every pending mutation when persistence fails.
    ///
    /// SwiftData models are reference-backed, so leaving a failed edit in the context can allow a
    /// later autosave or unrelated action to persist work the user was told had failed.
    // Callers may own a ModelContext on a dedicated restore executor. The context never crosses
    // that boundary, so this helper must preserve the caller's isolation instead of forcing MainActor.
    nonisolated func saveWithRollback() throws {
        do {
            try save()
            #if os(iOS)
            // Widget refresh begins only after SwiftData confirms the transaction. The observer
            // refetches a new context, so no caller's pending models cross into the shared file.
            SippedAuthoritativeStoreChange.report()
            #endif
        } catch {
            rollback()
            throw error
        }
    }
}
