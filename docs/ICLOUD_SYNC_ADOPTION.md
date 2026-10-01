# Existing-user iCloud adoption and rollback

- Status: **implemented; production CloudKit schema remains unpromoted**
- GitHub issue: [#150](https://github.com/gale-k/Sipped/issues/150)
- Depends on: [#146](https://github.com/gale-k/Sipped/issues/146),
  [#147](https://github.com/gale-k/Sipped/issues/147),
  [#148](https://github.com/gale-k/Sipped/issues/148) and
  [#149](https://github.com/gale-k/Sipped/issues/149)
- Last reviewed: 28 July 2026

Sipped adopts managed SwiftData synchronisation through the private
`iCloud.Kai.Sipped` database. Adoption is a copy-and-verify workflow: it never reopens the
existing V3 store with CloudKit enabled, and CloudKit remains synchronisation rather than a
point-in-time backup.

## Store and recovery boundaries

The workflow keeps three store roles separate:

| Role | Configuration | Purpose |
| --- | --- | --- |
| Preserved V3 source | Frozen local V1–V3 migration plan, CloudKit `.none` | Immutable downgrade and recovery evidence |
| Local V4 application copy | `SippedLocalV4`, CloudKit `.none` | Verified staging, local-only use and rollback |
| Private cloud V4 copy | `SippedCloudV4`, explicit private database | Managed iPhone/macOS synchronisation after adoption |

Tests, previews, fixtures, migration staging and recovery stores always pass
`cloudKitDatabase: .none`. iPad and visionOS deliberately remain on the named local V4
configuration for this release.

Before the first V4 write, the coordinator:

1. completes and verifies the existing V1-to-V3 migration;
2. snapshots every V3 value and allocates durable V4 identities;
3. writes those identity assignments to the device-local adoption ledger;
4. creates a complete v13 ZIP, reparses it through the production backup analyser, compares every
   exported payload/relationship/personalisation field and deterministic photo member byte,
   publishes it by content hash and writes its manifest last;
5. closes V3 and records hashes for the main SQLite store and any data-bearing WAL;
6. copies into the separately named local V4 store; and
7. verifies counts plus independent identity, payload, relationship, photo and portable-preference
   hashes.

The preserved V3 files, the earlier verified migration safety archive and the current v13 ZIP are
not deleted after success. Manual ZIP Backup & Restore remains visible in Settings in every
synchronisation state.

## Durable adoption state

`Application Support/Sipped/CloudAdoption/icloud-adoption-v1.json` is written atomically and read
back before the next side effect. It contains only device-local operational evidence: store paths,
the random installation and operation IDs, V3 hashes, backup evidence, V4 identity assignments,
verification hashes, the one-way account fingerprint and seed checkpoints. It is neither exported
nor synchronised.

iOS may assign a new absolute sandbox-container path while preserving the complete Application
Support tree. A path mismatch is therefore recoverable only when all three configured store names
still form the same family under one new directory, the adoption and safety-backup directories
remain inside that tree, every old main/WAL/SHM path is absent, the local V4 store exists after a
completed conversion and the immutable preserved-V3 hashes still match. Sipped atomically rebases
the ledger and any legacy safety-backup path before opening a store. A copied ledger, surviving old
store family, renamed store or changed V3 source continues to fail closed.

Completed managed setup/import/export callbacks are separately retained in
`managed-cloud-events-v1.json`. The bounded journal contains event type, start/end timestamps,
success and any error description—never user records. Each operation publishes its ledger
checkpoint before opening or writing the managed store, so a terminated app can match a callback
that completed before the ledger itself advanced. A missing or unreadable journal is a safety
failure, not permission to guess that synchronisation completed.

The main checkpoints cover:

- local preparation, safety backup, local V4 copy and local verification;
- local-only and explicit authority confirmation;
- account checking, seed claim, seed write, cloud verification and managed export observation;
- initial hydration, separate-local-data review, availability, pause and local rollback.

An interrupted launch reopens the store selected by this ledger. It resumes the same operation ID,
identity assignments and managed-event checkpoints; it never mints a second set of cloud
identities or waits only for a second callback that an unchanged store may never emit. A user
cancellation cancels the running task, selects the verified local V4 copy and leaves any already
exported cloud records untouched.

Portable SwiftData records and their live JSON/UserDefaults projection use a compensating
transaction. Cloud cutover is published first and every cloud launch idempotently reapplies the
selected cloud projection. Local rollback keeps the ledger in `restoringPreviousLocal` until the
local projection has been reapplied, then publishes `localOnly`. Termination at either boundary
therefore retries a known projection instead of pairing one store with the other store's settings.

Immediately before the first lease request, Sipped freezes the exact verification hash and current
v13 evidence. A resumed lease reuses that local V4 snapshot without refreshing it from files or
defaults. If the source changed after the freeze, adoption pauses before another CloudKit write.
The check includes current portable JSON/UserDefaults values as well as SwiftData, and is repeated
after asynchronous account and managed-export waits.

## One initial seed

Managed SwiftData owns every user record. There is one documented raw CloudKit exception:
`SippedInitialSeedLeaseV1`, a content-free record at a fixed private-database record ID. Its fields
contain only a random operation ID, the source verification hash, state and timestamps. It exists
because managed SwiftData has no atomic API for choosing one initial seeder when two devices start
simultaneously.

Creating that record conditionally gives one device the seed lease. The winner copies the verified
local V4 value snapshot into the separately named managed store, checks the complete local replica,
observes a successful `NSPersistentCloudKitContainer` export event and then marks the lease
verified. A retry by the same operation is idempotent by immutable `syncID`; another operation can
only hydrate. A resumed verified lease uses its already-exported evidence and does not wait for an
export that an unchanged store would never emit.

Managed-event evidence must start after the relevant setup/export checkpoint. An older event that
merely finishes later cannot verify a newly written seed. The callback is written to the
device-local managed-event journal before the in-memory observer accepts it.

The successful managed-export callback is copied from the journal into the device ledger before
the lease advances from `seedWritten` to `verified`. If the app terminates between those
checkpoints, the same installation verifies the exact replica and reuses that durable evidence
rather than waiting for a second export.

Before either content or portable records are changed, the complete managed destination is
preflighted. Existing same-`syncID` rows must be exact copies from the same operation; retries skip
those rows rather than rewriting their mutation metadata. A conflicting or newer row pauses the
seed without overwriting it.

Sipped does not use raw `CKRecord` handling for application data and does not use `CKSyncEngine`.

An unverified lease can be resumed only by the same durable operation ID. Another installation
stays local rather than taking over a possibly partial seed. Safe stale-lease recovery after the
original device-local ledger has been erased (for example, reinstalling mid-seed) is deliberately
gated on the physical reinstall/multi-device work in
[#154](https://github.com/gale-k/Sipped/issues/154); issue #150 never risks a second seed to make
that case appear recovered.

## Account ownership

The account monitor uses `CKContainer.accountStatus`, `userRecordID` and `CKAccountChanged`.
Sipped hashes the CloudKit user record name with the container identifier and retains only that
one-way fingerprint in the local ledger. The record name, credentials and fingerprint are never
displayed, exported or synchronised.

Account refreshes use a newest-started-request contract. A `CKAccountChanged` query may overlap a
manual or lifecycle check, but only the newest non-cancelled request can publish live status.
An older completion cannot restore a signed-out account, replace a newer fingerprint, pause setup
or select a different store. Launch, discovery, reconciliation and lease/copy checks await the
newest query if it is still pending, reusing that request rather than treating supersession as
user cancellation. Deferred account-change delivery reads the current live snapshot when handled.

Overlapping Settings requests still coalesce. An explicit **Check iCloud Account** retains its own
result and completion time as historical evidence, even if a notification supersedes it; that
historical pair never authorises adoption or a store transition. Automatic checks do not create
manual history, and cancelled checks publish neither live state nor a completed manual result.
Cancelling one request does not cancel a newer notification query or make an older reply eligible
again. If a store check is waiting on another caller's cancelled query, it obtains fresh evidence.

The fingerprint is checked before the lease claim, every local-to-cloud copy and each remote seed
state advancement. An unavailable or indeterminate account pauses an in-progress adoption.
Changing to a different account cancels the running task, selects the local V4 copy and requests a
controlled store remount. Data from the former account is never offered as an automatic seed for
the new one. This release remains paused until the original account returns; it does not expose an
account-reset shortcut that could mistake account A's preserved copy for authority over account B.

`SippedCloudAccountMonitorTests` and `SippedCloudAdoptionControllerTests` exercise this ordering
with controlled provider continuations and private notification centres, including both completion
orders, different fingerprints, cancellation, manual history and store selection. These local
tests make no real CloudKit request or account switch. They do not complete the separate physical
account-change and resilience matrix in [#171](https://github.com/gale-k/sipped/issues/171).
Exact local commands and results for #288 are recorded in
[Account refresh ordering verification](ICLOUD_ACCOUNT_REFRESH_VERIFICATION.md).

## Initial hydration and a second local collection

A later device checks the verified private seed lease before considering its local V4 copy
authoritative. It opens the managed store, observes managed imports and accepts initial hydration
only when the complete counts and hashes equal the immutable seeded verification hash. It keeps
retrying while records or required relationships are incomplete. An initial empty fetch is never
treated as an empty private database.

A structurally valid but different cloud hash may be a legitimate edit after the seed or merely a
later import batch that has not arrived. After #151, Sipped accepts it only after a successful
managed import, deterministic reconciliation and complete V4 verification. It does not use a
quiet-time heuristic. See
[iCloud remote-change reconciliation and edit conflicts](ICLOUD_SYNC_RECONCILIATION.md).

If the first launch was offline, later online launches automatically retry that discovery before
offering an upload. Only an explicit choice to remain local suppresses those retries. Before any
cloud cutover, Sipped recaptures the current local SwiftData and portable-preference projection,
compares it with the verified baseline and creates a fresh complete v13 safety archive when local
edits appeared while discovery was unavailable.

If the device already contained local records or non-default portable choices, those records stay
in its isolated local V4 store while the private copy hydrates. Settings presents the same
explicit-cancel and explicit-confirm structure and metric tiles as the manual backup preview:

- a new approval can add content only when none of its immutable sync identities already exists in
  iCloud; a durable interrupted approval may resume exact rows it already wrote;
- matching `backupID` values are informational and never select an overwrite target;
- overlapping content identities stay in the preserved local copy;
- replacing portable preferences is a separate, initially disabled choice; and
- choosing to keep the iCloud copy performs no export.

A reviewed content import is insert-only and rechecks its complete local graph after the write.
Portable values refreshed before the first seed preserve unchanged mutation metadata; changed
values advance `revision` and `updatedAt` deterministically.

The user's reviewed source hash and portable-replacement choice are written to the device ledger
before the first managed write. If the app terminates after that transaction, a retry accepts only
exact same-`syncID` rows from the approved snapshot, inserts anything still absent and rejects every
differing overlap. Managed SwiftData continues exporting the approved write asynchronously; the
one-time remote seed lease remains the stricter export gate for initial adoption.

The local V4 store and verified v13 ZIP remain available even after that review is resolved.

## Failure behaviour

Migration, backup, count/hash, relationship, managed-event and account failures pause before
cutover. The app exposes Resume, Use Previous Local Copy and Save Verified Safety Backup. Rollback
selects the already verified local V4 copy after rechecking the preserved V3 evidence and restores
its portable JSON/UserDefaults projection before the durable `localOnly` transition completes; it
never deletes private CloudKit records.

A complete managed cloud replica remains readable when the saved account is merely offline or
temporarily indeterminate. A confirmed sign-out, restriction or different account immediately
quarantines a mounted cloud store, cancels in-flight hydration and restores local V4 so edits cannot
queue against another account. An incomplete cache never masquerades as a completed offline
restore.

If local SwiftData or portable values change after the initial source is frozen, every later
account/copy/export checkpoint rejects the stale seed and keeps the newer local V4 copy selected.
The controller never hides that edit by cutting over to the older cloud snapshot.

Canonical photos remain part of the exact seed verification and v13 safety ZIP. A failed managed
asset export therefore prevents adoption completion. Issue #152 adds shared ImageIO normalisation,
local-only thumbnails, partial-asset reconciliation, retry placeholders and delayed-sync messaging
without discarding the local payload. See
[iCloud Photo Asset Contract](ICLOUD_SYNC_PHOTO_ASSETS.md).

## Scope still gated

This implementation does not promote the Production schema. General cloud-aware backup, import and
restore semantics are complete in [#153](https://github.com/gale-k/Sipped/issues/153). Production
promotion and internal TestFlight verification are tracked in
[#154](https://github.com/gale-k/Sipped/issues/154), and require the additive schema review and
explicit approval documented in [iCloud and CloudKit setup](ICLOUD_SYNC_SETUP.md).

Offline, reinstall, account-change, quota/storage and cross-device backup/restore verification is
tracked separately in [#171](https://github.com/gale-k/Sipped/issues/171). Public release remains
blocked while that deferred matrix is open.

## Routine launch verification

Routine local and already-adopted cloud launches read and hash committed values in a fresh
background `ModelContext`. No main context or managed model crosses the worker boundary, and
pending main-context writes and cancellation are checked before publishing its immutable result.
Cloud launch captures each content/media domain once, independently checks the portable projection
against raw persisted portable records, and validates identities and relationships before hashing.
It does not reuse a proof across launches or trust media revision metadata as evidence of unchanged
bytes. Reconciliation that changes the graph triggers another capture.

Initial adoption, copying, interrupted recovery and account fallback retain their separate durable
read-back verification. Preserved-store evidence, account checks and incomplete-replica handling
remain in place. This reduces duplicate media work on normal launch without weakening those
transaction boundaries or changing the verification hash format.
