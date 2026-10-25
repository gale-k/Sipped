# iCloud remote-change reconciliation and edit conflicts

- Status: **implemented; production CloudKit schema remains unpromoted**
- GitHub issue: [#151](https://github.com/gale-k/Sipped/issues/151)
- Supported sync platforms: iPhone and native macOS
- Deliberately local-only: iPad, visionOS, tests, previews, fixtures, migration staging and recovery

## Managed synchronisation boundary

Sipped continues to use managed SwiftData with the private `iCloud.Kai.Sipped` database. It does not
read or write user `CKRecord` values and it does not introduce `CKSyncEngine`.

`SippedCloudEventObserver` records
`NSPersistentCloudKitContainer.eventChangedNotification` evidence in the existing device-local
journal. A successful managed **import** is the ongoing reconciliation trigger. Back-to-back import
events are coalesced, and every pass runs in its own `ModelContext`, so it cannot save or roll back a
form's pending value state.

Before a repair that may export managed writes, the adoption controller refreshes the current
iCloud account fingerprint and compares it with the fingerprint bound to the adoption ledger. A
different account immediately follows the existing quarantine and local-fallback path; records
from two accounts are never merged automatically.

A successful managed event is evidence that one framework operation ended. It is not labelled
**Fully synced**, and Sipped does not expose a global pending-record count or a manual **Sync now**
button.

## Initial and ongoing hydration

The immutable initial-seed hash remains the fastest proof for a later device. A structurally
complete but different hash can now be accepted only after a successful managed import:

1. run the same deterministic reconciliation used for ongoing imports;
2. capture and validate the complete V4 content and portable-preference graph; and
3. bind the cloud store only after the saved account fingerprint is revalidated.

This recognises legitimate edits made after the initial seed without a quiet-time heuristic.
Incomplete graphs continue waiting. A complete cached cloud graph is also reconciled before launch
projection, including changes imported while Sipped was not running.

`.hydrating` remains a strict no-op. `.completeGraph` is requested only for a complete cached graph
or after a successful managed import. Individual reconciliation rules still treat nil relationships
as potentially delayed: orphan expedition items, contradictory association targets, incomplete
portable documents and invalid layouts retain their evidence rather than being guessed or deleted.

## Deterministic record rules

All ordering is independent from SwiftData's device-local `PersistentIdentifier`.

### Cans

- `syncID` is the only update identity.
- `backupID` remains backup compatibility data and never collapses two cans.
- Two separately logged cans with different `syncID` values always remain separate.
- Causally ordered duplicate rows with one `syncID` select the highest revision, latest update,
  earliest creation, most complete payload and stable payload ordering.
- Associations targeting a removed physical duplicate are rewired before deletion.
- One hydrated payload and a metadata-only copy can merge only when their `photoRevision` matches.
  Different revisions or different payloads remain separate, preventing delayed bytes from
  resurrecting a newer removal. See
  [iCloud Photo Asset Contract](ICLOUD_SYNC_PHOTO_ASSETS.md).
- Physically indistinguishable top ties remain untouched when managed SwiftData provides no stable
  physical record identifier.

### Tags

Tags use canonical `(kind, brand scope, normalised name)` identity. The winning spelling and
metadata are selected deterministically by revision/update ordering, every can relationship role is
rewired, and only then are redundant tag rows removed. A newer intentional nil therefore remains
nil rather than being refilled from an older duplicate.

### Expeditions

- Duplicate packs and items use immutable `syncID` first.
- Hydrated pack-scoped items may also reconcile by `(pack syncID, itemID)` when their drink target
  agrees.
- Orphans and unresolved parent/target states remain separate.
- Active selection is repaired per normalised brand using latest `importedAt`, then smallest
  `syncID`.
- When several physically indistinguishable copies tie for first place, every active candidate for
  that brand is deactivated. This is the only fetch-order-independent way to restore the at-most-one-active
  invariant without deleting evidence.

Associations with competing scalar/relationship targets stay unresolved and visible to existing
repair UI. Portable preferences and complete validated fridge layouts use the same deterministic
winner ordering. Re-running a pass without new input produces zero changes.

## Can editor conflicts

`CanFormView` captures the can's immutable `syncID`, `revision` and every form-owned field when the
editor opens. On Save it fetches the latest row by `syncID` and performs a field-level three-way
merge:

- a field changed only locally keeps the draft;
- a field changed only remotely keeps the remote value;
- the same final value on both devices is accepted without a conflict;
- different local and remote edits to the same field open **Review Changes**.

The form also derives an explicit patch by comparing its detached opening snapshot with the draft.
Only locally changed fields whose resolved value differs from the current local replica are assigned
to the SwiftData model. Mutation revision and update time are added once for that patch. This is
important when another device's edit has reached CloudKit but has not yet imported locally: a
notes-only save does not place the form's stale name, photo, tags or other properties into SwiftData
persistent history, so managed CloudKit can preserve those independently changed values.

Status normalisation runs only when status or one of its invariant inputs changes. It is not allowed
to turn an unrelated notes, rating or tag edit into additional date or buy-again mutations.

The review sheet lists the local and remote values for every overlapping field:

- **Keep Mine** applies the local conflicting fields while still preserving non-overlapping remote
  edits;
- **Use Remote** discards the active draft and keeps the current remote record; and
- **Back** returns to the editor without deciding.

The form re-fetches before applying **Keep Mine**, so another import that arrives while the review
sheet is open is included in the final merge. Favourite, shelf and other fields owned by different
editors are not part of the form snapshot and are never overwritten by a can-form save.

## Can Story editor conflicts

The separate story editor captures the opening text and packaging-sharing choice as detached
values. An untouched draft stays unchanged even if a newer story arrives. Save reads the current
record by `syncID` in a fresh context; it compares actual story/sharing values because story edits
do not advance the Can form's revision. Unrelated changes to notes, ratings or other fields remain
outside the story write.

Different saved values open **Review Story Changes**, showing **Mine** and **Latest Saved**:

- **Keep Mine** replaces only the exact saved version that was reviewed. Another change while the
  review is open requires another review.
- **Use Latest** discards the draft without writing to the saved record.
- **Back** preserves the draft for further editing.

An equal concurrent value requires no write. A deleted Can is not recreated, and a changed brand
or packaging family blocks the save until the editor is reopened. Shared-story projections commit
together in a private context, so a failed save leaves the family and every package unchanged and
the draft available for retry. Unfinished changes in the observed context must be saved first.
These checks protect changes already saved in the local store; they do not claim to resolve an
edit that has not yet arrived from another device through CloudKit.

## Delete versus edit

Delete wins:

- a remote deletion discovered on Save never recreates the deleted `syncID`;
- the review sheet offers **Recreate as New Can**, which allocates a new `syncID` and `backupID`;
- **Discard Draft** accepts the deletion; and
- a local Delete fetches and deletes the latest row by `syncID`, so a simultaneous remote edit does
  not protect the record from an explicit deletion.

If a deleted row reappears while the review sheet is open, Sipped returns to normal revision
comparison instead of creating a duplicate.

## Failure behaviour

A failed managed import is reported as delayed/unavailable activity without deleting local data.
If deterministic repair throws, the managed local replica remains mounted and readable, the
preserved local V4 store and verified v13 safety backup remain untouched, and Settings reports that
the imported changes could not be reconciled safely. Sipped never responds by deleting CloudKit
records or overwriting the recovery copy.

## Verification

Local automated tests cover:

- non-overlapping, overlapping and equal concurrent can edits, including a delayed-import field
  patch regression from [#168](https://github.com/gale-k/Sipped/issues/168);
- remote deletion and explicit recreation policy;
- stable can identity versus shared `backupID`;
- deterministic tag, expedition, association and preference duplicates;
- active-pack tie repair;
- temporarily missing relationships and delayed photo state;
- managed-import journal-before-delivery ordering;
- evolved initial hydration after successful import;
- ongoing import-triggered reconciliation; and
- fixed-point idempotence on a second pass.

Development-schema inspection, photo hydration and bidirectional iPhone/macOS convergence are
recorded in [iCloud sync release verification](ICLOUD_SYNC_RELEASE_VERIFICATION.md). Production
promotion and internal TestFlight verification remain the scope of
[#154](https://github.com/gale-k/Sipped/issues/154). Offline, reinstall, account-change,
quota/storage and cross-device backup/restore evidence is deferred to
[#171](https://github.com/gale-k/Sipped/issues/171) and remains a public-release gate.
