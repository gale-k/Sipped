# Saved Smart Shelves verification

Local verification for issue #291 on 2026-10-02, on branch
`issue-291-saved-smart-shelves`. All commands ran on Kai's Mac. No GitHub Actions were triggered.
Task build products, result bundles and screenshots used `/private/tmp/sipped-issue291` and are
removed after recording the results below.

## Unit and integration tests

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-issue291/simulator \
  -resultBundlePath /private/tmp/sipped-issue291/full-unit-tests-final.xcresult \
  -only-testing:SippedTests test
```

**TEST SUCCEEDED: 914 tests, 0 failures, 54.424 seconds of test execution.** Includes 23
`SmartShelfTests` and the managed-adoption/account-transition regression tests. Final changes after
this run were sheet layout, backup-preview copy/fixture, and UI test selectors; the final UI runs
below exercise those changes.

Coverage includes every filter scalar, scope, query and ordering; stable reference rename/deletion;
zero-match preservation; disabled Wishlist and unavailable features; inclusive Before date;
independent same-name definitions; deterministic edit/delete conflicts; stale edits and save failure;
non-destructive reorder/rename/delete; future criteria; V9-to-V10 file-backed migration and relaunch;
managed adoption; backup merge/replacement/legacy absence; selected-brand scope; original-store
reimport; and conflicting event rejection before destructive replacement.

The 5,000-record synthetic fixture measured 0.209698167 seconds for a cold ordinary collection
request and 1.405169417 seconds for six saved-view requests with mixed queries. The shared per-brand
overlay build count remained one. These are simulator fixture measurements, not physical-phone or
real-library performance claims.

## iPhone and iPad UI

```sh
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-issue291/simulator \
  -resultBundlePath /private/tmp/sipped-issue291/iphone-ui-complete.xcresult \
  -collect-test-diagnostics never \
  -only-testing:SippedUITests/SmartShelfUITests \
  -only-testing:SippedUITests/MultiBrandUserJourneysUITests/testThemeIconAndBackupRestorePreviewSurfacesUseProductionState test

xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=E784A570-27B7-4794-BCCA-1AA15CF5CA2D' \
  -derivedDataPath /private/tmp/sipped-issue291/simulator \
  -resultBundlePath /private/tmp/sipped-issue291/ipad-ui-final2.xcresult \
  -collect-test-diagnostics never \
  -only-testing:SippedUITests/SmartShelfUITests/testRenameReorderDeleteCancelAndRelaunch \
  -only-testing:SippedUITests/SmartShelfUITests/testWishlistDisabledAndAccessibilitySizeRetainSavedRestriction test
```

The iPad Pro 11-inch (M5) run **passed 2/2 tests**. The native system More menu moves the regular
shelf controls into a submenu and strips toolbar identifiers; tests follow the actual menu labels.
Screenshots were inspected for the library, unavailable-shelf banner and repair sheet at
accessibility XXXL. Repair scope choices wrap and the full form scrolls.

The combined iPhone 17 Pro Max run **passed 5/5 tests**, with 0 failures in 284.787 seconds.
The journeys cover empty results, staged filter edits, update,
save-as-new, revert, detail return, clear, library search, rename/reorder/delete/cancel, relaunch,
and disabled Wishlist without losing the saved restriction. The existing backup preview journey
checks compatibility with the new required v19 shelf payload.

Screenshot inspection found the repair confirmation title crowded the navigation title on iPhone.
The title now says **Review Shelf** and the visible button says **Apply**, with **Apply Variation**
retained as its accessibility label.
The accessibility journey also verifies that confirmation is disabled before consent and scrolls to
its removal-consent control. The final focused reruns use these commands:

```sh
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-issue291/simulator \
  -resultBundlePath /private/tmp/sipped-issue291/iphone-title-final.xcresult \
  -collect-test-diagnostics never \
  -only-testing:SippedUITests/SmartShelfUITests/testWishlistDisabledAndAccessibilitySizeRetainSavedRestriction test

xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=E784A570-27B7-4794-BCCA-1AA15CF5CA2D' \
  -derivedDataPath /private/tmp/sipped-issue291/simulator \
  -resultBundlePath /private/tmp/sipped-issue291/ipad-repair-final.xcresult \
  -collect-test-diagnostics never \
  -only-testing:SippedUITests/SmartShelfUITests/testWishlistDisabledAndAccessibilitySizeRetainSavedRestriction test
```

The final iPhone title/consent run **passed 1/1 test**; its screenshot confirms the full Review Shelf
title is visible at accessibility XXXL. The iPad focused repair run **passed 1/1 test**, including
the reachable removal-consent control (before the final shorter title).

## macOS

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/sipped-issue291/macos build
```

**BUILD SUCCEEDED**, including the final desktop sheet sizing and grouped name/repair forms.
An isolated manual fixture confirmed Return-to-save before the final sheet adjustment. That
inspection found the desktop library's flexible list could collapse; explicit minimum sheet sizes
now reserve its content area. Final desktop visual re-verification remains unconfirmed.

The focused desktop regression test was attempted with:

```sh
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=macOS' -sdk macosx SUPPORTED_PLATFORMS=macosx \
  EXCLUDED_SOURCE_FILE_NAMES=RatingPredictionUITests.swift \
  -derivedDataPath /private/tmp/sipped-issue291/macos \
  -resultBundlePath /private/tmp/sipped-issue291/macos-ui2.xcresult \
  -collect-test-diagnostics never \
  -only-testing:SippedUITests/SmartShelfMacUITests test
```

The test target compiled, but the runner failed before executing tests: **Timed out while enabling
automation mode**. The exclusion applies only to this command: an unrelated existing rating UI test
uses iOS-only accessibility audit types and otherwise prevents the Mac test target from compiling.
The focused desktop test is retained for a Mac with working UI automation. This is not a passing UI
result.

## Physical iPhone

```sh
SIPPED_DERIVED_DATA=/private/tmp/sipped-issue291/device \
  /Users/kai/.codex/skills/deploy-sipped-to-iphone/scripts/deploy_sipped_to_iphone.sh
```

The script executed these separate build, install and launch steps:

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=iOS,id=00008150-000642141420401C' \
  -derivedDataPath /private/tmp/sipped-issue291/device build
xcrun devicectl device install app --device 677D40C7-FEA8-5CBA-BEAE-6CAD6B090C3B \
  /private/tmp/sipped-issue291/device/Build/Products/Debug-iphoneos/Sipped.app
xcrun devicectl device process launch --device 677D40C7-FEA8-5CBA-BEAE-6CAD6B090C3B Kai.Sipped
```

**BUILD SUCCEEDED**, **App installed** (`bundleID: Kai.Sipped`, on-device installation URL), and
**Launched application with Kai.Sipped bundle identifier** were each confirmed. This establishes
installation and launch, not a completed manual phone walkthrough.

A repeat deployment after the final **Apply / Review Shelf** wording change failed during destination
selection because the phone disconnected. `devicectl list devices` confirmed it was unavailable.
The final device build succeeded independently of the connection:

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'generic/platform=iOS' \
  -derivedDataPath /private/tmp/sipped-issue291/device build
```

### Completed deployment on 2026-10-03

The iPhone reconnected and the complete current checkout, including the final repair-sheet wording
and accessibility identifiers, was built, installed and launched successfully with:

```sh
SIPPED_DERIVED_DATA=/private/tmp/sipped-issue291-deploy-20261003/DerivedData \
  LLVM_PROFILE_FILE=/private/tmp/sipped-issue291-deploy-20261003/profile-%p.profraw \
  /Users/kai/.codex/skills/deploy-sipped-to-iphone/scripts/deploy_sipped_to_iphone.sh
```

The run separately confirmed **BUILD SUCCEEDED**, **App installed** with `bundleID: Kai.Sipped`
and an on-device installation URL, and **Launched application with Kai.Sipped bundle identifier**.
The earlier pending installation is resolved. Temporary build products and logs were removed after
recording these results. No implementation changes or commits were made during this deployment.

## Regression review and boundaries

Reviewed the collection cache/cancellation path, live reference resolution, existing navigation and
selection, all backup entry points and transactional preflight, additive schema factories, managed
copy/hash verification, account rollback, and durable interrupted-import approval. A reviewed
shelves-only import cannot gain permission to copy overlapping drinks after an interrupted retry.
Legacy backup absence never deletes shelves; shelf deletion never deletes collection content.

Live two-device CloudKit transport and Production schema rollout were not exercised. No remote
CloudKit schema deployment, commit, push or issue-state change was performed. The existing
untracked `default.profraw` is preserved.

## Selected-theme follow-up — 2026-10-03

Smart Shelf library, save/rename and repair sheets now use the shared theme background, card,
text and tint colours. The active-shelf banner uses semantic theme text and warning colours.
No saved-recipe or collection behaviour changed.

Two local UI runs used temporary launch overrides in the existing `SmartShelfUITests.launch`
helper, plus screenshot attachments for save and rename. The first prepended
`["-sippedAppTheme", "berry", "-sippedAppearanceMode", "light"]` to launch arguments. The second
set `SIPPED_TEST_THEME_TRANSITIONS=1` and prepended `["-sippedAppearanceMode", "dark"]`, using the
existing Aurora/Grape per-brand fixture. These temporary test edits were restored after QA.

```sh
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-smart-shelf-theme/simulator \
  -resultBundlePath /private/tmp/sipped-smart-shelf-theme/berry-light.xcresult \
  -collect-test-diagnostics never \
  -only-testing:SippedUITests/SmartShelfUITests/testRenameReorderDeleteCancelAndRelaunch test

xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-smart-shelf-theme/simulator \
  -resultBundlePath /private/tmp/sipped-smart-shelf-theme/brand-dark.xcresult \
  -collect-test-diagnostics never \
  -only-testing:SippedUITests/SmartShelfUITests/testRenameReorderDeleteCancelAndRelaunch \
  -only-testing:SippedUITests/SmartShelfUITests/testWishlistDisabledAndAccessibilitySizeRetainSavedRestriction test

xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/sipped-smart-shelf-theme/macos build

SIPPED_DERIVED_DATA=/private/tmp/sipped-smart-shelf-theme/device \
  LLVM_PROFILE_FILE=/private/tmp/sipped-smart-shelf-theme/profile-%p.profraw \
  /Users/kai/.codex/skills/deploy-sipped-to-iphone/scripts/deploy_sipped_to_iphone.sh
```

Both UI runs reported **TEST SUCCEEDED**: one test in 65.988 seconds and two tests in 114.867
seconds, with no failures. Inspected screenshots show Berry Pop's light palette on the library,
save form and nested rename sheet, and the per-brand Grape dark palette on the library, rename,
repair form and active banner. The repair sheet was also inspected at accessibility XXXL,
including its selected scope and scrollable restriction-removal consent. The final banner text
adjustment was included in the second UI run and both platform builds.

The macOS build reported **BUILD SUCCEEDED**. Physical deployment separately confirmed
**BUILD SUCCEEDED**, **App installed** (`Kai.Sipped`) and **Launched application with Kai.Sipped
bundle identifier**. This confirms installation and launch, not a manual walkthrough of the
phone's personal collection. No GitHub Actions were used. Temporary QA/build files were removed
and the existing `default.profraw` was preserved.
