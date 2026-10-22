# Apple Health caffeine logging

Issue [#316](https://github.com/gale-k/sipped/issues/316) adds opt-in caffeine logging on iPhone.
Logging represents one full drink per physical **Drank** record. Individual and Mass Edit exports
require a review; optional automatic logging applies only to newly saved Drank cans. Partial servings
and repeated servings remain outside this scope.

## User flow

1. Enable **Settings → Apple Health → Caffeine logging**, or enable it from
   a saved Drank drink's **Log caffeine to Apple Health** review. The system asks for Dietary
   Caffeine write access only. Finishing that prompt does not itself mean access was granted.
2. Review **total mg consumed**, its source, and the consumption **date and time**. Confirm the
   labelled switch, then save. A stored Sipped date is only a starting suggestion; its hidden time,
   `dateAdded`, current time and import time are never treated as prior confirmation.
3. Review an existing entry to correct its amount/time, check this phone's linked sample, or remove
   it. **Reviewed on this iPhone** in Settings retains these controls after the drink is deleted.

### Several cans from Mass Edit

Select the saved cans, open **Mass Edit → Log caffeine to Apple Health**, and review each included
Drank can's total mg and date/time. You can exclude individual cans. Enter unknown amounts, then
confirm the included amounts/times and export. Bought/Wishlist records cannot be included.
The batch uses currently saved values; staged Mass Edit collection changes should be applied first.
Amounts and times edited in the Health review affect only the exported snapshot, not collection fields.

Each can receives its own result, so one failure does not hide other successes. Repeated requests and
duplicate selected identities do not add servings. Existing Health entries and local reviewed records
(including removed, missing and zero entries) are kept. Pending operations require the existing
**Review Health entry → Retry confirmed operation** flow; a new batch never replaces their payload.

### Automatically log newly saved cans

Enable **Settings → Apple Health → Automatically log new Drank cans** after enabling Caffeine logging.
This setting is off by default and local to this iPhone. Enabling it does not export existing drinks.
The new-can form shows an Apple Health card with the resolved amount/source and consumption date/time.
Enter a personal amount if needed, adjust the time, or turn off **Log this can to Apple Health** for
that can. Saving a new Drank can authorizes logging these displayed values only after collection
persistence succeeds. Unknown caffeine or a missing/future consumption time skips Health, with an
explanation in the form, while ordinary collection logging remains available.

Cancelled/failed saves, edits, recreated deleted drafts, Bought/Wishlist records, imports, restoration
and iCloud updates never invoke this automatic path. A Health failure cannot undo the saved can;
the form confirms that the can saved and directs you to review/retry its Health entry. Disabling
Caffeine logging also turns off the automatic setting; re-enabling Health requires opting in again.

Personal, edition, exact-size verified catalogue and legacy Monster-default values are considered in
that order. The review labels inherited estimates and accepts them only after confirmation. Other
brands never inherit Monster's fallback. Invalid stored values stay unavailable rather than falling
through to a different source. Unknown values require input. Edition totals are already per drink;
they are not multiplied by volume. Explicit **0 mg** creates no sample. In an individually confirmed
correction it removes the existing linked sample; batches retain existing entries. These input bounds
are data-validation limits, not consumption advice.

The ordinary date editor keeps its date-only semantics; the optional automatic Health card exposes
the precise consumption time before Save. Cancelled forms, Bought/Wishlist records, launch,
navigation, default changes, imports, iCloud updates and enablement write nothing.
Health errors leave ordinary Sipped collection data usable and independently saved.

Settings, entry management and review sheets use Sipped's shared themed page, cards, text fields
and actions. Their surfaces follow the selected theme and appearance, including large Dynamic Type.

## Corrections, deletion and permissions

- One reviewed correction replaces this drink's linked Health sample; it does not add another serving.
  The exported snapshot stays fixed when Sipped nutrition defaults or unrelated fields change.
- Deleting a drink, deleting a brand, replacing a collection during restore, or changing Drank status
  **keeps** Health history. Single and bulk editors expose a management action and explain the policy;
  deletion confirmations also explain retention. Remove the Health entry separately before or after
  the collection change. Settings retains the journal entry even when its drink is absent.
- Removing an entry asks for **Remove Health Entry** or **Keep Entry**. Failures remain pending and
  retryable; Sipped never claims that a denied or failed removal succeeded.
- Disabling prevents new Health mutations and keeps existing samples. An operation already accepted
  by Health may finish before disabling becomes available. Re-enable to manage entries in Sipped,
  or remove entries directly in Apple's Health app.
- Deleting a sample in Health never triggers automatic recreation. **Check linked entry** is read
  only. A fresh, confirmed individual export is required to recreate it. The last receipt alone is not proof of
  the current state of Health; the UI says when it was last reviewed and offers a live check.

Only the iOS app has the HealthKit entitlement. Availability is restricted to supported iPhones.
Ordinary logging remains available on iPad, macOS and visionOS. There is no background delivery,
Health dashboard, unrelated nutrient export or medical advice.

## Identity, recovery and multiple devices

The sync identifier is `gale-k.sipped.caffeine.v1.<Can.syncID>`. This is a distinct consumption
namespace derived from the immutable physical-record identity. It never uses the non-unique legacy
`backupID`, product identity, name, barcode or store-local SwiftData identifier. Current backups and
iCloud preserve `syncID`, so the same physical record targets the same sample on another iPhone.
Old imports lacking sync identity are separate records; check existing Health history before exporting
them. The feature does not guess whether two independently created records represent one consumption.

HealthKit access is isolated behind `CaffeineHealthClient`. Queries and deletion predicates include
both the app's own source and the exact sync identifier. Sipped requests no broad read permission;
HealthKit permits a source to retrieve its own samples. Another app's caffeine is never managed.

Before each intentional export, Sipped queries that identity and atomically records the exact
reviewed operation before saving. Manual exports/corrections choose a version greater than the
observed Health/local version (also using current wall-clock microseconds). Fresh batch/automatic
exports reserve version 1: because HealthKit replaces only with a strictly greater version, an
existing sample arriving during save is retained, including equal-version concurrent creations.
The actual retained snapshot is reconciled into the receipt. `HKMetadataKeySyncIdentifier` and `HKMetadataKeySyncVersion`
provide HealthKit's replacement/deduplication contract. Retries reuse the recorded payload and version.
If Health saved but the app stopped before recording success, retry first recognises the existing
sample. If a different device's higher version already won, the receipt shows that actual snapshot.
Only confirmed save/removal plus a matching verification query advances the local receipt.
Removal operations also receive a durable version and record a separate deletion cutoff: the version
of the actual sample observed before journalling. They delete only linked samples at or below that cutoff.
A stale zero/removal retry therefore preserves a newer correction and asks for review. Equal-version
conflicts retain the actual existing sample and require another intentional correction.

The journal is `Application Support/AppleHealthCaffeine/journal-v1.json`, excluded from device backup,
atomically written and protected with complete file protection on iOS. It is outside SwiftData,
CloudKit, Sipped ZIP backups and portable preferences. No database migration or backup-format bump is
needed. Corrupt/unreadable recovery history blocks mutations rather than being overwritten. Enablement
and automatic logging use device-local preferences outside the portable allowlist; authorization
always comes from Health.

On a new/restored device, a local saved flag is never imported. An explicit check/export queries that
device's Health store. With Apple's Health sync enabled for the same account, matching identifiers
converge under HealthKit's sync-version rules. Concurrent corrections use the greater version; Sipped
does not promise global ordering across offline devices or independent Health accounts. A concurrent
remote save can arrive after a removal; inspect Health after devices reconnect and explicitly remove
again if necessary. There is no automatic retry, re-export or cross-device deletion scheduler.

## Verification

`CaffeineHealthTests` uses a fake Health store and volatile defaults to cover source precedence,
missing/zero/unsafe values, eligibility, confirmation, timestamp/time-zone preservation, identity,
denied/revoked permission, double taps, interrupted saves, receipt failures, retry after relaunch,
corrections across devices, explicit removal, Health-side deletion, batch partial failures, duplicate
selections, existing-entry retention and the separate automatic opt-in. The file-journal test uses
and removes its own temporary directory.

UI tests use the app's isolated test mode and a file-backed fake. They must never request permission
or write synthetic caffeine into a real Health store. Simulator screenshots and mocked results are
UI/logic evidence only. UI journeys also exercise Mass Edit review/repeated export and automatic
logging through cancellation, failed collection Save and successful retry, using the themed screens.

Physical acceptance still requires an intentional test on the iPhone in Apple's Health app:

1. Deny Caffeine write access; check that no success is reported and the Sipped drink stays saved.
2. Grant access, review a real consumed drink (for example 160 mg at 14:30), and save. Inspect
   Health → Caffeine → Show All Data for the exact amount/time, Sipped source and one sample.
3. Reopen/retry and confirm there is still one sample. Correct the amount/time; check replacement.
4. Keep an entry while changing status/deleting its drink, then remove it from Sipped Settings.
   Revoke access and verify that failed removal reports an error and remains retryable.
5. Delete a sample in Health and relaunch Sipped; verify no automatic recreation. Restore a current
   backup or sync to another iPhone and check sample count after Health sync completes.

No real Health-store or live two-iPhone verification is implied by a build, installation or launch.

## Apple references

- [Dietary Caffeine](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/dietarycaffeine)
- [Authorization and app-owned sample access](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data)
- [Sync identifiers and versioned replacement](https://developer.apple.com/documentation/healthkit/hkmetadatakeysyncidentifier)
- [Deleting app-owned samples](https://developer.apple.com/documentation/healthkit/hkhealthstore/deleteobjects(of:predicate:withcompletion:))
