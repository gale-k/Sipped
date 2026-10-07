# Barcode persistence, sync and backup

Implemented for [#302](https://github.com/gale-k/sipped/issues/302), step 8 of the
[barcode workflow](BARCODE_SCANNING.md). The accepted facts use existing fields and existing
transactions. There is no new SwiftData schema, CloudKit field, backup version or migration.

## What survives Save

| Value | Durable representation |
| --- | --- |
| Reviewed barcode | Existing optional `Can.manuallyStoredBarcodes` string array |
| Reviewed name | Existing `Can.name` |
| Confirmed single-can volume | Existing optional `customSizeMilliliters` override |
| Accepted per-can caffeine, taurine and sugar | Existing optional whole-number overrides |
| Physical can identity | Immutable `syncID`; local physical identity guards the active association |

Save remains the only drink mutation boundary. Preparing or accepting a suggestion changes detached
form values. Cancel does not insert a can or update stored fields. A failed Save rolls back its
whole transaction and retains the editable draft; repeated taps after success cannot create another
owner. Explicitly saved brand creation retains its separate existing transaction.

Original manual strings, including whitespace, invalid legacy entries and untyped eight-digit
codes, are retained without normalisation during lookup, export and restore. Canonical comparison
keys are derived in memory. Equivalent UPC-A/EAN-13/GTIN-14 values can find the same saved owner
without rewriting its strings. A newly reviewed eight-digit code retains its printed digits and
validated full GTIN so the confirmed format survives reopening; older ambiguous values are not
guessed. See [saved lookup](SAVED_BARCODE_LOOKUP.md).

Nil and an explicitly empty barcode array remain distinct. A missing nutrition override remains
nil and retains ordinary Edition/default resolution; an explicit zero remains zero and overrides
that default. Barcode review adds neither durable provenance nor a separate unknown-despite-default
state. On reopening, accepted amounts are ordinary personal overrides.

## Concurrent changes and deletion

Every association Save revalidates enabled brand, physical identity and unique sync identity.
An unrelated can with the same barcode, product name or legacy backup ID cannot become its target.
An ambiguous sync identity or replacement physical row requires recovery/reselection.

For a surviving record, the editor's existing three-way merge retains non-overlapping remote
changes. Overlapping barcodes, size or nutrition open **Review Changes**, with **Keep Mine** and
**Use Remote**. Keeping local fields still preserves unrelated remote notes and facts.

When both selected physical and sync identities have disappeared, the draft reaches the existing
deleted-record review. **Discard Draft** leaves the record deleted. **Recreate as New Can** explicitly
creates a new sync and backup identity, retaining the draft's checked facts. Save never silently
resurrects the deleted sync record. The editor also avoids reading invalidated SwiftData properties
when SwiftUI reconstructs it after deletion; detached draft and validation baselines remain intact.

Fridge owns its detail editor's presentation, so a deleted detail destination cannot dismiss an
unsaved barcode draft before review. Ordinary Save still refreshes the detail snapshot and gallery.
Local Delete retains the existing model-free preparation handoff before invalidating the record,
then removes its captured value route and returns to the collection. Other navigation owners keep
their existing editor presentation; this step does not claim a new app-wide routing contract.

## CloudKit and ZIP boundaries

The same accepted scalar/array fields already participate in managed adoption copies and sync
reconciliation. Reconciliation joins representations by sync identity. Distinct cans remain
independent even when barcode, name and backup ID all match.

Production ZIP export/import includes accepted facts in the existing can payload. Current v19
backups preserve sync identities; supported v14–v18 retain their established stable identity
contract. Supported v13 restores retain their legacy identity rules and create destination sync
identities; ambiguous reused legacy backup IDs are never guessed.

Camera state, frames, lookup tasks, request/session tokens, comparison indexes, unsaved suggestions,
source attribution and calculation/rounding context are transient. The Open Food Facts repository
has a bounded in-memory advisory cache (found results ten minutes, misses one minute, errors
uncached). None of these belong in SwiftData, CloudKit records or exported ZIP content.

## Verification boundaries

`BarcodePersistenceTests` covers fresh contexts and durable store reopening, current production ZIP
round trips, synthetic archives for every supported version (13–19), original strings, nil/empty/zero,
equivalent lookup, shared physical owners, repeated import, managed store copy and simulated
reconciliation/concurrent edits. Existing backup, adoption, nutrition, lookup and conflict suites
protect the shared paths.

`BarcodePersistenceUITests` exercises actual existing-editor Save rollback/cancel, overlapping
import review, deletion discard/recreation and process relaunch. A provider-nutrition UI journey
checks explicit zero and confirmed volume after Save, process termination and exact lookup.
New-save failure/retry and shared-backup-ID journeys protect those existing boundaries.
The Fridge detail journey reviews a barcode in the child lookup, applies it, receives a synthetic
deletion on Save and explicitly discards. Existing detail Save/Delete journeys check snapshot refresh
and safe return to the collection with photos present.

These isolated stores explicitly disable CloudKit. Passing local reconciliation or account
availability is not proof of real cross-device convergence. Real two-device overlapping-edit,
deletion, Save/relaunch and backup convergence trials remain separate device verification.
No destructive restore of a personal collection is needed for these checks.

Exact local commands, observed results and the physical-device exception are recorded in
[verification](BARCODE_PERSISTENCE_VERIFICATION.md).
