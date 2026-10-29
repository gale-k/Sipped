# Drink deletion transactions

[Issue #322](https://github.com/gale-k/sipped/issues/322) makes individual deletion,
Mass Edit deletion and Settings' entire-collection deletion use `CanDeletionStore`.

## Atomicity and recovery

Each request creates a private `ModelContext` with autosave disabled. It resolves the
latest committed records, invalidates expedition associations, unassigns packaging
links, removes photo and voice-note attachments, and deletes the selected drinks in
one save. Entire-collection deletion also removes tags; individual and bulk deletion
retain the shared tag definitions.

Any fetch, attachment, cancellation or save error rolls back that complete private
transaction. The observed context, original media and relationships remain intact.
A later unrelated save cannot accidentally commit part of the failed deletion, and
the user can retry the same selection.

If the observed context already has unsaved changes, deletion fails before mutation
with an instruction to save or cancel those changes. It neither commits nor rolls
back work belonging to another editor.

## Identity and retained data

- Selection uses immutable `Can.syncID`, never the legacy `backupID`. Duplicate
  requested IDs are collapsed; ambiguous stored sync IDs fail before mutation.
- Records deleted by another context are no-ops. A local deletion of a remotely
  edited record uses its latest committed values, including newly saved attachments.
- Packaging assignments become inactive mutation tombstones. Families and variant
  definitions remain available.
- Expedition associations retain their descriptive history and become unresolved
  when their physical record is deleted.
- Portable preferences, Smart Shelf definitions and Apple Health history retain
  their existing behavior. This change adds no schema or backup-format revision.

## Success effects and UI

Thumbnail invalidation occurs only after the save succeeds. The operation returns
value snapshots for the records actually deleted; individual and Mass Edit callers
record activity after success. The entire-collection action retains its existing
activity behavior. Widget/store-change notification follows the successful
`saveWithRollback()` boundary.

The clean observed context is refreshed after commit. Refresh is best effort and
cannot turn a committed deletion into a false failure or encourage a duplicate
retry. Existing callers dismiss or reset export state only after success. A failed
detail deletion restores the surviving detail screen and displays the error.

Data Management owns both entire-collection confirmation dialogs. Attaching them
to the hidden Settings root prevented them from appearing after navigation to that
page. Backup First retains the system file exporter; cancelling its save panel does
not advance to deletion. The shared error card describes data actions, including
deletion failures, rather than incorrectly describing every failure as a backup.

## Verification

`CanDeletionStoreTests` exercises persisted V10 graphs with three drinks, photos,
voice notes, tags, packaging links and expedition associations. Gallery, voice-note,
save and cancellation failures run across individual, bulk and entire-collection
selections. The assertions compare persisted identity, content, relationships and
media before and after failure, after a later unrelated save and after reopening
the store, followed by successful retries. Additional cases cover current committed
values, remotely deleted records, ambiguous identity and unrelated pending edits.

`CanDetailPhotoNavigationUITests.testFailedDeletionKeepsPhotoAcrossRelaunchAndAllowsRetry`
uses a DEBUG-only, isolated UI-test launch to throw after actual deletion mutations
have been staged. It checks the failure alert, reopens the same store, opens the
preserved photo and retries successfully. The injection requires `SIPPED_UI_TESTING`,
a named test session and `SIPPED_TEST_CAN_DELETE_FAILURE=once`; its consumed marker
is stored in that session's defaults. Ordinary app launches do not activate it.

The bulk and entire-collection UI tests exercise the same one-shot failure through
their existing confirmation flows. They verify retained selection/counts after the
error and live collection/Settings refresh after a successful retry.

## Local verification record — 26 October 2026

All commands ran on the local Mac, with isolated DerivedData and profiles. No
GitHub Actions were triggered. Physical iPhone installation and launch were waived
for this run because the phone could not connect on the university network.

The macOS Debug app build succeeded:

```sh
mkdir -p /private/tmp/SippedIssue322-20261026/profiles
LLVM_PROFILE_FILE='/private/tmp/SippedIssue322-20261026/profiles/%p.profraw' \
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/SippedIssue322-20261026/mac-derived \
  CODE_SIGNING_ALLOWED=NO build
```

The focused suite passed all 15 tests. Its initial run exposed a test-fixture
preference with a random sync ID; the fixture was corrected to use the production
deterministic identity before this successful run:

```sh
LLVM_PROFILE_FILE='/private/tmp/SippedIssue322-20261026/profiles/%p.profraw' \
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/SippedIssue322-20261026/mac-derived \
  -resultBundlePath /private/tmp/SippedIssue322-20261026/deletion-tests-fixed.xcresult \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -only-testing:SippedTests/CanDeletionStoreTests CODE_SIGNING_ALLOWED=NO test
```

The full macOS suite then passed 1,088 tests with one intentional opt-in live-provider
skip and zero failures:

```sh
LLVM_PROFILE_FILE='/private/tmp/SippedIssue322-20261026/profiles/%p.profraw' \
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/SippedIssue322-20261026/mac-derived \
  -resultBundlePath /private/tmp/SippedIssue322-20261026/full-tests.xcresult \
  -enableCodeCoverage NO -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO test
```

After the Settings dialog and error-heading corrections, the focused macOS suite
passed all 15 tests again using the focused command above with
`-resultBundlePath /private/tmp/SippedIssue322-20261026/final-mac-tests.xcresult`.

The final iPhone 17 Pro Max / iOS 26.5 UI run below passed normal detail deletion,
failed detail deletion with photo reopening and retry, entire-collection failure
and retry, and Backup First save-panel dismissal. Its bulk test initially opened
the toolbar before collection loading settled; an explicit loaded-record/menu wait
was added and that test was rerun separately.

```sh
LLVM_PROFILE_FILE='/private/tmp/SippedIssue322-20261026/profiles/%p.profraw' \
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/SippedIssue322-20261026/simulator-derived \
  -resultBundlePath /private/tmp/SippedIssue322-20261026/final-deletion-ui.xcresult \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testFailedDeletionKeepsPhotoAcrossRelaunchAndAllowsRetry \
  -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testDeletingCanFromDetailReturnsToCollectionWithoutCrash \
  -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testBulkDeletionFailureKeepsSelectionAndAllowsRetry \
  -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testEntireCollectionDeletionFailureKeepsRecordsAndAllowsRetry \
  -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testCollectionDeletionBackupFirstCanBeCancelledWithoutDeleting test
```

The focused bulk rerun passed:

```sh
LLVM_PROFILE_FILE='/private/tmp/SippedIssue322-20261026/profiles/%p.profraw' \
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/SippedIssue322-20261026/simulator-derived \
  -resultBundlePath /private/tmp/SippedIssue322-20261026/final-bulk-ui.xcresult \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testBulkDeletionFailureKeepsSelectionAndAllowsRetry test
```

Earlier verification also encountered a simulator `Busy` preflight failure and
test-selector/confirmation-animation timing failures. These were distinguished
from the reproduced Settings presentation defect; boot completion and explicit UI
waits resolved the test setup issues. No live CloudKit or physical-device claim is
made by these local-store/simulator checks.

Screenshots were inspected for the detail failure alert and surviving photo, bulk
selection and refreshed collection, Settings' error/count and successful zero
count, and the Backup First save panel. The final review found no remaining
confirmed regression. The pre-existing `default.profraw` was preserved unchanged.
Task-specific DerivedData, result bundles, logs, screenshots, profiles, temporary
backup exports and isolated simulator test stores/defaults were removed after
inspection; the simulator was returned to its original shutdown state.
