# Barcode persistence: local verification

Local verification on Kai's Mac on 7 October 2026 for
[#302](https://github.com/gale-k/sipped/issues/302), branch `issue-302-barcode-persistence`,
starting from `98e8677de860293c6355861bd4211085470b9a82`.
See [the persistence contract](BARCODE_PERSISTENCE.md).
No GitHub-hosted Actions were triggered or used.

## Unit, persistent-store and production ZIP checks

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-302-jIBKBY/mac-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/sipped-302-jIBKBY/MacDerivedData \
  -enableCodeCoverage NO \
  -only-testing:SippedTests/BarcodePersistenceTests \
  -only-testing:SippedTests/SavedBarcodeLookupTests \
  -only-testing:SippedTests/SippedCanEditConflictTests \
  -only-testing:SippedTests/CloudKitAwareBackupTests \
  -only-testing:SippedTests/BackupV13Tests \
  -only-testing:SippedTests/MultiBrandBackupContractTests \
  -only-testing:SippedTests/SippedV4ReconcilerTests \
  -only-testing:SippedTests/SippedCloudAdoptionControllerTests \
  -only-testing:SippedTests/SippedCloudAdoptionSafetyTests \
  -only-testing:SippedTests/BarcodeNutritionTests \
  -only-testing:SippedTests/NutritionSafetyTests \
  -only-testing:SippedTests/OpenFoodFactsLookupTests \
  -resultBundlePath /private/tmp/sipped-302-jIBKBY/mac-detail-final.xcresult test \
  > /private/tmp/sipped-302-jIBKBY/mac-detail-final.log 2>&1
```

Result: exit 0, **TEST SUCCEEDED**, 183 executed: 182 passed, one skipped, zero failures.
The skip is the existing optional live Open Food Facts staging smoke test. Offline decoder,
request, cancellation, session and bounded-cache cases ran.

The eight new tests use the current production local configuration, fresh model contexts,
durable store reopening, real ZIP writer/analyser/restorer, every supported archive version
(synthetic v13–v19 fixtures), canonical lookup after restore, idempotent import, original legacy
strings and nil/empty/zero semantics. Two independent records with matching names, codes and
backup IDs remain separate; only imported representations of the same sync identity reconcile.
The managed adoption content-capture/copy path preserves accepted fields and independent identities.
Concurrent barcode/size/nutrition overlap requires review, while unrelated imported changes survive.

The initial `mac-initial.xcresult` run exited 65 because the hosted app sandbox rejected direct
fixture creation under `/private/tmp`. New fixture stores and the existing eight-digit reopen test
now use the test host's writable temporary directory and remove their own store families.
Build products, profiles and results were kept under the isolated task root above during verification.

The next `mac-final.xcresult` run had one fixture assertion failure: a synthetic Drank record had
not run the normal editor's status-default normalisation before export, so repeated-import analysis
correctly classified that restored/defaulted record as a conflict. Both physical records and
barcode/nutrition values survived. The fixture now normalises status before export, matching actual
Save. The corrected `mac-verified.xcresult`, intermediate `mac-complete.xcresult` and
`mac-delivery.xcresult`, and final command above all passed with the same 183-test result.

## Actual simulator Save, conflicts and process relaunch

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-302-jIBKBY/ui-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-302-jIBKBY/UIDerivedData \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -only-testing:SippedUITests/BarcodePersistenceUITests \
  -only-testing:SippedUITests/BarcodeNutritionUITests/testAcceptedProviderValuesSurviveSaveProcessRelaunchAndExactLookup \
  -only-testing:SippedUITests/SavedBarcodeLookupUITests/testSharedBackupIDAssociationCancelSaveRelaunchOpenAndAddAnother \
  -only-testing:SippedUITests/BarcodeDrinkDraftUITests/testReviewedMultipackCancelFailedSaveRetryAndRepeatedSave \
  -resultBundlePath /private/tmp/sipped-302-jIBKBY/ui-verified.xcresult test \
  > /private/tmp/sipped-302-jIBKBY/ui-verified.log 2>&1
```

Result: exit 0, **TEST SUCCEEDED**, seven journeys passed, zero failures, on the local
iPhone 17 Pro Max simulator running iOS 26.5. At this run, `BarcodePersistenceUITests` contained
the four association journeys; the additional detail-hosted editor check was added afterward.

The provider journey approves explicit zero caffeine/sugar and 250 ml, saves, terminates the
process, relaunches the same durable isolated store, identifies the exact saved owner and reopens
its editor. The values remain 0/0/250, with no retained draft source attribution.
New and existing Save-failure journeys exercise the real rollback boundaries. Shared backup-ID
association changes only the selected physical can, survives relaunch and supports Open/Add another.
Synthetic imported barcode edits display the ordinary conflict sheet and retain remote notes
when Keep Mine is chosen. Imported deletion requires explicit discard or new-identity recreation.

The initial `ui-initial.xcresult` run had five passes and two deletion failures. Crash reports
showed SwiftUI reconstructing `CanFormView` and reading `manuallyStoredBarcodes` from an invalidated
deleted model while constructing its edit session. Live-model guards now skip persisted getters,
and State retains the original edit session, legacy validation baselines and detached draft.
The seven-journey rerun above verifies both deleted-record actions after process relaunch.

## Detail-hosted editor and conflict action contrast

The first additional `ui-detail.xcresult` attempt timed out on the startup readiness marker
before navigation or Save. Its hierarchy still showed the loading overlay; it did not exercise
the deletion case. The focused retry also checked the filled conflict buttons after applying
the selected theme's existing `onAccent` foreground.

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-302-jIBKBY/ui-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-302-jIBKBY/UIDerivedData \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -only-testing:SippedUITests/BarcodePersistenceUITests/testExistingDetailEditorBarcodeDraftSurvivesImportedDeletion \
  -only-testing:SippedUITests/BarcodePersistenceUITests/testDeletedAssociationRequiresExplicitRecreateWithNewIdentity \
  -only-testing:SippedUITests/BarcodePersistenceUITests/testOverlappingImportedBarcodeUsesReviewAndPreservesRemoteNotes \
  -resultBundlePath /private/tmp/sipped-302-jIBKBY/ui-detail-reviewed.xcresult test \
  > /private/tmp/sipped-302-jIBKBY/ui-detail-reviewed.log 2>&1
```

Result: exit 65, two passed, one failed. Recreation and overlap passed; both action screenshots
were inspected and show readable dark foregrounds on the selected theme's bright green fill.
The detail test inserted text at the wrong cursor position, concatenating old and new barcode
digits, so ordinary validation correctly disabled Save. That test now uses the actual child
barcode lookup/review/apply flow instead of editing the legacy text array by cursor position.

The corrected real child flow in `ui-contextual-final.xcresult` exposed a product failure:
the Fridge detail destination became unavailable after deletion and destroyed its child editor
before conflict review. Fridge now hosts that editor in its existing stable form presentation.

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-302-jIBKBY/ui-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-302-jIBKBY/UIDerivedData \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -only-testing:SippedUITests/BarcodePersistenceUITests/testExistingDetailEditorBarcodeDraftSurvivesImportedDeletion \
  -resultBundlePath /private/tmp/sipped-302-jIBKBY/ui-contextual-hosted.xcresult test \
  > /private/tmp/sipped-302-jIBKBY/ui-contextual-hosted.log 2>&1
```

Result: exit 0, **TEST SUCCEEDED**, one passed, zero failures (55.228 seconds).
The detail-opened editor retained its reviewed barcode draft and reached deletion review;
discard followed by process relaunch left the owner deleted.

## Detail presentation regression checks

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-302-jIBKBY/ui-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-302-jIBKBY/UIDerivedData \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testSavedCoreEditImmediatelyReplacesThePublishedDetailSnapshot \
  -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testDeletingCanFromDetailReturnsToCollectionWithoutCrash \
  -only-testing:SippedUITests/BarcodeNutritionUITests/testAcceptedProviderValuesSurviveSaveProcessRelaunchAndExactLookup \
  -resultBundlePath /private/tmp/sipped-302-jIBKBY/ui-regression.xcresult test \
  > /private/tmp/sipped-302-jIBKBY/ui-regression.log 2>&1
```

Result: exit 65, two passed, one failed. Provider values after process relaunch and ordinary
detail Save passed. Local detail Delete crashed while reading the deleted record's `photoData`.
The stable presentation had bypassed the existing model-free deletion preparation handoff.
It now forwards that handoff to detail before invalidation, preserving rollback error handling
and the captured value route used to return to the collection.

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-302-jIBKBY/ui-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-302-jIBKBY/UIDerivedData \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testSavedCoreEditImmediatelyReplacesThePublishedDetailSnapshot \
  -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testDeletingCanFromDetailReturnsToCollectionWithoutCrash \
  -only-testing:SippedUITests/BarcodePersistenceUITests/testExistingDetailEditorBarcodeDraftSurvivesImportedDeletion \
  -resultBundlePath /private/tmp/sipped-302-jIBKBY/ui-detail-final.xcresult test \
  > /private/tmp/sipped-302-jIBKBY/ui-detail-final.log 2>&1
```

Result: exit 0, **TEST SUCCEEDED**, three passed, zero failures (101.208 seconds).
The actual child barcode draft/deletion journey passed again, and both ordinary detail
Save and local Delete passed with the restored handoff. Result-bundle summaries for this run
and `mac-detail-final.xcresult` confirm zero failures and no runtime warnings.

Across focused successful runs, ten distinct simulator journeys were exercised. This is an
aggregate of focused runs, not a claim that one combined ten-test suite or the full app suite ran.

## Final review and cleanup

The complete source/test/documentation diff was reviewed and `git diff --check` passed.
The existing untracked `default.profraw` retained SHA-256
`f769ce7ed25b319f9c0463a7739b045d8d83c96226278feb5022632718168f5b`.
The 26 isolated simulator fixture stores and matching preferences created for these runs were
removed; all 1,354 pre-existing fixture sessions were preserved. Unit fixtures remove their own
stores and archives. The isolated task directory (DerivedData, logs, results, exported diagnostics
and screenshots) was removed after recording these results. These commands are the historical
verification record; their deleted result paths are not retained artifacts.

Changes remain uncommitted on the implementation branch. No push, pull request, merge or issue
update was performed for #302.

## Physical device and real CloudKit evidence

At the initial implementation handoff, CoreDevice reported Kai's iPhone unavailable even after
unlocking, and Kai requested skipping deployment because a USB connection was not possible.
Kai subsequently requested deployment on 7 October 2026; CoreDevice then reported the paired
iPhone 17 Pro Max available. The current uncommitted implementation was built, installed and
launched using the deployment skill with a new isolated temporary directory:

```sh
SIPPED_DERIVED_DATA=/private/tmp/sipped-302-phone-QHM3XJ/DerivedData \
  SIPPED_COREDEVICE_ID=00008150-000642141420401C \
  LLVM_PROFILE_FILE=/private/tmp/sipped-302-phone-QHM3XJ/build-%p.profraw \
  /Users/kai/.codex/skills/deploy-sipped-to-iphone/scripts/deploy_sipped_to_iphone.sh \
  > /private/tmp/sipped-302-phone-QHM3XJ/deploy.log 2>&1
```

Result: exit 0. The script's local `xcodebuild` reported **BUILD SUCCEEDED**;
`devicectl device install app` reported `App installed`, bundle ID `Kai.Sipped` and the
on-device installation URL
`file:///private/var/containers/Bundle/Application/07A5D675-2E1B-402F-973E-50B385BCC0AF/Sipped.app/`;
`devicectl device process launch` reported `Launched application with Kai.Sipped bundle identifier.`
The temporary build directory and log were removed after recording this evidence.

Installation and launch do not establish physical Save/relaunch/lookup behaviour; that awaits
Kai's on-device trial. No personal collection database was exported or restored. There was no
second physical device available for a live CloudKit convergence trial.

All reconciliation, adoption-copy and imported-edit evidence here is local and simulated; it
does not prove actual two-device CloudKit transport, overlapping edits or remote deletion delivery.
The broader #145/#154/#171 operational matrices remain outside this barcode step.
