# Reviewed barcode drafts: local verification

Verified on Kai’s Mac on 5 October 2026 for [#300](https://github.com/gale-k/sipped/issues/300).
See [Reviewed barcode drink drafts](BARCODE_DRINK_DRAFTS.md) for behaviour and scope.
All builds and tests ran locally; no GitHub-hosted Actions were triggered or used as evidence.

## Focused unit and persistence checks

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-300-oDdcGFcC/unit-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/sipped-300-oDdcGFcC/MacDerivedData \
  -resultBundlePath /private/tmp/sipped-300-oDdcGFcC/UnitSizePreservation.xcresult \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -disableAutomaticPackageResolution -skipPackageUpdates \
  SWIFT_EMIT_LOC_STRINGS=NO CODE_SIGNING_ALLOWED=NO \
  -only-testing:SippedTests/BarcodeDrinkDraftTests \
  -only-testing:SippedTests/SavedBarcodeLookupTests \
  -only-testing:SippedTests/OpenFoodFactsLookupTests \
  -only-testing:SippedTests/SippedCanEditConflictTests \
  -only-testing:SippedTests/SippedWidgetSnapshotTests test \
  > /private/tmp/sipped-300-oDdcGFcC/unit-size-preservation.log 2>&1
```

Result: exit 0, **TEST SUCCEEDED**; 58 tests selected, 57 passed, one skipped, no failures.
The skipped test is the existing opt-in live Open Food Facts staging smoke test; provider
verification here uses deterministic offline fixtures. Coverage includes the six new draft-policy
tests, saved-record identity/association, provider parsing and cancellation, existing edit-conflict
transactions and widget brand selection.

## iPhone 17 Pro Max simulator journeys

The first combined run used this exact command:

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-300-oDdcGFcC/ui-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-300-oDdcGFcC/SimulatorDerivedData \
  -resultBundlePath /private/tmp/sipped-300-oDdcGFcC/UI.xcresult \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -disableAutomaticPackageResolution -skipPackageUpdates SWIFT_EMIT_LOC_STRINGS=NO \
  -only-testing:SippedUITests/BarcodeDrinkDraftUITests \
  -only-testing:SippedUITests/SavedBarcodeLookupUITests \
  -only-testing:SippedUITests/BarcodeScannerUITests test \
  > /private/tmp/sipped-300-oDdcGFcC/ui.log 2>&1
```

All 14 existing regression journeys passed: nine saved-lookup tests and five scanner tests.
The combined command itself exited 65 because three newly written draft tests initially had
automation failures. Those were corrected: nested navigation-bar Cancel selection, tapping the
actual UISwitch, checking effective preset size and scrolling lazily exposed large-text rows.

The subsequent new-suite run used the same flags, retained only
`-only-testing:SippedUITests/BarcodeDrinkDraftUITests`, changed the result bundle to `UI2.xcresult`
and the log to `ui2.log`. Four of five journeys passed: Add another, dirty-editor cancel/keep,
multipack cancel/failed Save/retry/repeated Save, and single-can explicit replacement/new-brand
creation. Its remaining accessibility-XXXL scroll failure was fixed and rerun separately:

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-300-oDdcGFcC/ui-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-300-oDdcGFcC/SimulatorDerivedData \
  -resultBundlePath /private/tmp/sipped-300-oDdcGFcC/UILargeText3.xcresult \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -disableAutomaticPackageResolution -skipPackageUpdates SWIFT_EMIT_LOC_STRINGS=NO \
  -only-testing:SippedUITests/BarcodeDrinkDraftUITests/testPartialSuggestionBrandCreationPreservesReviewAtLargeText \
  test > /private/tmp/sipped-300-oDdcGFcC/ui-large-text3.log 2>&1
```

Result: exit 0, **TEST SUCCEEDED**, one journey passed. During the focused reruns, a real input-focus
problem was also fixed: returning from Add Brand must not reopen the suspended size keyboard or
jump back to that field. The final large-text journey confirms preserved name/size, explicit brand
creation, return to the normal editor and one saved match.

The final review retained confirmed initial sizes as explicit overrides, including preset values,
so a later brand change cannot silently replace them with another brand’s default. The affected
single-can and multipack journeys were rerun with:

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-300-oDdcGFcC/ui-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-300-oDdcGFcC/SimulatorDerivedData \
  -resultBundlePath /private/tmp/sipped-300-oDdcGFcC/UISizePreservation.xcresult \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -disableAutomaticPackageResolution -skipPackageUpdates SWIFT_EMIT_LOC_STRINGS=NO \
  -only-testing:SippedUITests/BarcodeDrinkDraftUITests/testSingleCanSuggestionAndExplicitReplacementInNewEditor \
  -only-testing:SippedUITests/BarcodeDrinkDraftUITests/testReviewedMultipackCancelFailedSaveRetryAndRepeatedSave \
  test > /private/tmp/sipped-300-oDdcGFcC/ui-size-preservation.log 2>&1
```

Result: exit 0, **TEST SUCCEEDED**, both journeys passed (84.106 s and 137.681 s). The single-can test
checks that the confirmed 250 ml value remains an explicit size override after creating/selecting
a new brand. Across completed focused runs, all five new and 14 existing UI journeys passed;
this is aggregate evidence from the runs above, not a claim that the initial combined command passed.

### Saved fixture and visual evidence

Read-only SQLite queries were restricted to synthetic simulator test stores; no phone data was
copied. Add another produced six physical records from five fixture records. The new can had fresh
sync and backup IDs, empty notes, zero rating, no favourite, no photo or paid price and fresh ordinary
dates, while the original owner retained its personal history.

The final multipack session `issue-300-C29E6084-6447-4EF0-AF7B-BDC87FE7105C` had six total records
and exactly one `Provider suggestion` owner after failed Save/retry/repeated tapping. It retained
the explicit 250 ml override, empty notes, zero rating, no favourite and nil custom nutrition.

The final partial-result session `issue-300-40E8452F-18E1-4F39-BC4F-FE616C985290` contained exactly
one can named `My labelled drink`, with a confirmed 330 ml override and the explicitly created brand
ID `4bd5f11e-ac22-4d55-8e18-2ffa6f02b4d9`. Its notes were empty, rating zero, favourite false and all
custom caffeine/taurine/sugar fields nil. The UI also verified no owner after cancellation and one
saved match after failed Save, retry and repeated tapping. The failure injection is restricted to
an explicitly isolated Debug UI-test session and occurs inside the existing rollback transaction;
it does not simulate an actual full disk.

Inspected simulator screenshots showed selected-theme treatment, provider/package attribution,
confirmed single-can sizes, retained old manual codes, new-brand return and wrapped review rows at
accessibility XXXL. This is visual and accessibility-query evidence, not a physical VoiceOver trial
or a real camera/light/glare trial of this new review flow.

## Signed iPhone build and attempted deployment

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-300-oDdcGFcC/device-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'generic/platform=iOS' \
  -derivedDataPath /private/tmp/sipped-300-oDdcGFcC/DeviceDerivedData \
  -disableAutomaticPackageResolution -skipPackageUpdates SWIFT_EMIT_LOC_STRINGS=NO \
  build > /private/tmp/sipped-300-oDdcGFcC/device-size-preservation.log 2>&1

xcrun devicectl device install app --device 00008150-000642141420401C \
  /private/tmp/sipped-300-oDdcGFcC/DeviceDerivedData/Build/Products/Debug-iphoneos/Sipped.app \
  --timeout 15
```

Build: exit 0, **BUILD SUCCEEDED**, signed for `Kai.Sipped`.
Install: exit 1, CoreDevice error **4016**; the device could not provide loaded CoreDevice services,
a power assertion and trusted remote connectivity. Launch was not attempted after the failed
install. Physical installation and launch remain unverified.

## Regression boundaries and cleanup

The diff keeps ordinary/widget callers’ default initial values nil and brand-creation permission
false. Add another remains fixed to its chosen brand, copies factual context only and allocates
fresh physical identities through normal Save. Existing edit revision checks, packaging/tag
selection and attachment transactions remain in the ordinary editor. Contextual review assigns
only accepted fields, waits for nested dismissal and appends rather than replaces manual codes.
Raw nutrition, persistent provenance, backup/sync schema and automatic packaging/taxonomy matching
remain outside this issue.

`git diff --check` passed. The unrelated `default.profraw` stayed unchanged (SHA-256
`f769ce7ed25b319f9c0463a7739b045d8d83c96226278feb5022632718168f5b`).
The commands above record the actual temporary paths used. Task-owned DerivedData, logs, results
and exported attachments were removed after recording the results, along with 15 named isolated
simulator fixture sessions and their 15 matching preference files.
Use fresh result-bundle paths when reproducing these commands.

## Pre-commit delivery recheck

Before the requested commit/push/PR/merge, the unchanged implementation was verified again using
fresh isolated DerivedData. Kai explicitly waived the physical iPhone installation requirement
for this delivery; no further phone deployment was attempted.

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-300-delivery-p7eiaH7g/unit-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/sipped-300-delivery-p7eiaH7g/MacDerivedData \
  -resultBundlePath /private/tmp/sipped-300-delivery-p7eiaH7g/Unit.xcresult \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -disableAutomaticPackageResolution -skipPackageUpdates \
  SWIFT_EMIT_LOC_STRINGS=NO CODE_SIGNING_ALLOWED=NO \
  -only-testing:SippedTests/BarcodeDrinkDraftTests \
  -only-testing:SippedTests/SavedBarcodeLookupTests \
  -only-testing:SippedTests/OpenFoodFactsLookupTests \
  -only-testing:SippedTests/SippedCanEditConflictTests \
  -only-testing:SippedTests/SippedWidgetSnapshotTests test \
  > /private/tmp/sipped-300-delivery-p7eiaH7g/unit.log 2>&1

env LLVM_PROFILE_FILE=/private/tmp/sipped-300-delivery-p7eiaH7g/ui-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-300-delivery-p7eiaH7g/SimulatorDerivedData \
  -resultBundlePath /private/tmp/sipped-300-delivery-p7eiaH7g/UI.xcresult \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -disableAutomaticPackageResolution -skipPackageUpdates SWIFT_EMIT_LOC_STRINGS=NO \
  -only-testing:SippedUITests/BarcodeDrinkDraftUITests test \
  > /private/tmp/sipped-300-delivery-p7eiaH7g/ui.log 2>&1
```

Unit result: exit 0, **TEST SUCCEEDED**; 57 passed, one opt-in network test skipped, no failures.
UI result: exit 0, **TEST SUCCEEDED**; all five draft journeys passed in one completed run
(530.960 s), including the accessibility-XXXL and confirmed-preset preservation cases.
