# iCloud-aware backup, import and restore

Sipped backup version 19 is a manual, point-in-time ZIP snapshot of **data currently available on
this device**. It is available whether iCloud Sync is off, being set up, active, paused or
unavailable. CloudKit synchronisation is not a backup and Sipped does not delay an export until
CloudKit appears idle.

Accepted barcode and product facts reuse the existing can payload. Original manual-code strings,
nil/empty arrays and optional size/nutrition overrides retain their existing backup semantics.
Lookup requests, provider cache and unsaved suggestions are excluded; see
[barcode persistence](BARCODE_PERSISTENCE.md) for round-trip and identity verification boundaries.

The adoption workflow's verified v13 safety backup remains local and frozen. Existing v14–v18 backups
remain readable, and normal v19 backups do not modify, replace or prune the preserved V3 store or
that safety archive.

## What version 19 includes

- Every can's immutable V4 `syncID`, legacy `backupID`, creation/update times, revision and photo
  revision. `backupID` is never the sole cross-device identity.
- Every tag, expedition pack, expedition item and drink association's stable V4 identity and
  mutation clock. Associations target `targetCanSyncID`; the legacy backup-ID target remains only
  for v13 compatibility.
- Expedition pack, item and association `brandIDRaw` values identify the local owner, while exact
  `globalDrinkKey` prefixes retain portable source provenance. The v15 archive adds no JSON fields;
  v16 retains that owner/source meaning, and older builds reject its version instead of applying
  the v13/v14 owner-equals-source rule.
- Stable drink-family, packaging-variant and per-Can assignment records, including editable
  metadata, archive state, ordering, timestamps and revisions. Selected-brand exports contain only
  the referenced same-brand graph; preferences-only exports contain an empty graph.
- Up to eight ordered photo attachments per Can with stable identity, primary selection and
  mutation metadata. Versions 13–16 single photos restore as one byte-identical primary.
- At most one private AAC/M4A voice note per Can, including its duration, revision, mutation clock
  and removal tombstone. Audio is stored under a content-addressed `audio/` ZIP path.
- Saved Smart Shelf definitions and deletion markers with stable UUIDs and versioned private recipes.
  Merge and scope replacement both union shelf events; missing shelf definitions never imply deletion.
  Selected-brand exports include only that brand’s wholly single-brand shelves; complete and
  preferences-only exports include every shelf. See [Saved Smart Shelves](SAVED_SMART_SHELVES.md).
- Portable brand preferences, fridge layout and the allow-listed portable app-preference records,
  including their deterministic IDs.

The archive does not contain an iCloud account identifier or fingerprint, CloudKit credentials,
managed-sync events, seed leases, adoption checkpoints, notification permission/history,
navigation, startup destination, app-icon selection, caches or temporary UI state.

## Import modes

Every import is previewed before mutation. If iCloud Sync is active, the preview warns that restored
uploads and deletions can propagate to other devices.

### Merge

Merge is the default. V19 matches cans by immutable `syncID`, keeps local-only records and adds
records absent from this device. Changed matching records remain explicit preview conflicts and are
skipped or replaced according to the person's choice. Re-importing the same archive is idempotent.
V14 remains readable through its original stable-ID path. V13 remains readable through its legacy,
merge-only path; a duplicate `backupID` is never guessed when it could identify more than one local
record.

Changed tag definitions also appear as conflicts. **Skip** keeps the current tag name and overrides,
including on incoming drinks linked to that tag. **Replace** applies the backed-up definition.
If a selected-brand backup refers to a tag that now belongs to a different brand, both restore modes
stop before changing the collection.

Family metadata, variant metadata and physical-record assignments are matched independently by
stable identity. Changed values appear as explicit **Skip** or **Replace** conflicts. V13–v15 carry
no packaging graph, so newly restored physical records remain unassigned; a legacy scope
replacement also clears assignments in that replaced scope rather than inventing metadata.

V19 structural validation runs before model mutation. Duplicate stable IDs, malformed photo order
or primary state, unsafe or missing photo/audio attachments, undecodable AAC streams, voice-note
durations that exceed five minutes or disagree with decoded media beyond the 250 ms tolerance,
more than one live packaging link
for a Can, missing definitions or physical records, unresolved/deleted links, catalogue identity
mismatches and cross-brand/cross-family ownership all fail closed.
Voice-note validation runs on workers during analysis, before imported preferences/history are
published, and before the commit context is created. Metadata-only removal tombstones bypass
audio decoding; versions 13–17 retain their existing lack of voice-note intent.

### Replace backup scope

Replace is available for v14 and newer backups and requires a second destructive confirmation.
Before any preference or SwiftData mutation, Sipped writes and read-back verifies a complete local
v19 recovery ZIP under Application Support. If checkpoint creation fails, the restore stops without
changing data.

Replace reuses incoming sync IDs and deletes local records in the selected archive scope that are
absent from the ZIP. A complete-app replacement covers all synchronised collection records; a
selected-brand replacement covers that brand while leaving other brands intact. Preferences-only
archives do not delete collection data. These writes occur through the mounted managed SwiftData
store: Sipped does not attempt to pause CloudKit, so uploads and deletions may propagate.

If a cloud record is newer than the snapshot, merge keeps it unless the person explicitly selects
that conflict for replacement. Whole-scope replace intentionally makes this device match the
reviewed snapshot; a later managed import is reconciled by the normal stable-ID rules. A remote
deletion that arrives during an active edit remains governed by the edit-conflict policy, not by a
backup-specific hidden merge.

## Recovery and partial data

Before Replace, Sipped opens the saved recovery ZIP with the normal restore reader. If a photo,
voice note or other record cannot be restored, Replace stops and reports the reason. After a
successful replacement you can copy the ZIP to Files or reopen it later from **Settings → Data
Management → Recovery backups**. Choose a dated copy to verify its checksum and preview the restore.

Exports and imports are offline operations and never require CloudKit account access. Missing photo
assets or relationships can remain absent while CloudKit hydration is delayed; the export wording
therefore never claims to represent the globally complete private database. Importing on two local
test containers verifies stable-ID reuse, duplicate prevention and scoped deletion without using a
production CloudKit environment. A v17 export does fail before writing if the locally available
packaging graph is structurally incomplete, because emitting an unrestorable recovery archive
would be less safe than asking the person to retry after hydration.

No production CloudKit schema is deployed or promoted by this backup feature.
