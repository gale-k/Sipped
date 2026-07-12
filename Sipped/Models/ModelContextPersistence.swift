import SwiftData

extension ModelContext {
    /// Saves the current transaction and restores every pending mutation when persistence fails.
    ///
    /// SwiftData models are reference-backed, so leaving a failed edit in the context can allow a
    /// later autosave or unrelated action to persist work the user was told had failed.
    func saveWithRollback() throws {
        do {
            try save()
        } catch {
            rollback()
            throw error
        }
    }
}
