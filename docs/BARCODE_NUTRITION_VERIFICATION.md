# Reviewed barcode nutrition: local verification

Verified locally on Kai's Mac on 5–6 October 2026 for [#301](https://github.com/gale-k/sipped/issues/301).
See [Reviewed barcode nutrition](BARCODE_NUTRITION.md) for the conversion and review contract.
No GitHub-hosted Actions were triggered or used as verification.

## Focused unit, persistence and Stats checks

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-301-1YMLYC/mac-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/sipped-301-1YMLYC/MacDerivedData \
  -enableCodeCoverage NO \
  -only-testing:SippedTests/BarcodeNutritionTests \
  -only-testing:SippedTests/BarcodeDrinkDraftTests \
  -only-testing:SippedTests/NutritionSafetyTests \
  -only-testing:SippedTests/OpenFoodFactsLookupTests \
  -only-testing:SippedTests/StatsAnalysisPipelineTests \
  -resultBundlePath /private/tmp/sipped-301-1YMLYC/mac-verified.xcresult test
```

Result: exit 0, **TEST SUCCEEDED**; 55 tests executed, 54 passed, one skipped, zero failures.
The skip is the existing opt-in Open Food Facts staging/network smoke test. Provider conversion
and decoding use deterministic offline fixtures here; a live provider reply is not claimed.

The 14 mapper tests cover explicit source/size selection, g/mg and ml/cl/dl/l conversion, missing
values versus zero, contradictory metadata, mass/serving ambiguity, multipacks, fractional
rounding, size revalidation, bounds and extreme arithmetic. Current V10 records are saved and
refetched before production Stats verifies 80 mg caffeine, 26 g sugar and inherited 1,500 mg
taurine. Another test checks that explicit zero wins over an Edition default in Stats.
Existing nutrition safety/restore, draft policy, lookup and Stats suites also passed.

The rounding regression uses an exact decimal half: `1.001 g × 1,000 × 500 / 200 = 2,502.5 mg`.
Checked decimal arithmetic produces the approved 2,503 mg rather than a binary arithmetic
artifact rounded down to 2,502 mg. The preview retains the original total before approval.

## iPhone 17 Pro Max simulator journeys

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-301-1YMLYC/ui-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-301-1YMLYC/UIDerivedData \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -only-testing:SippedUITests/BarcodeNutritionUITests \
  -only-testing:SippedUITests/BarcodeDrinkDraftUITests \
  -only-testing:SippedUITests/MultiBrandUserJourneysUITests/testNutritionBoundsBlockSaveAndPersistCorrectedValues \
  -resultBundlePath /private/tmp/sipped-301-1YMLYC/ui-resumed.xcresult test \
  > /private/tmp/sipped-301-1YMLYC/ui-resumed.log 2>&1
```

This completed run exited 65: eight of nine journeys passed. All five existing draft journeys,
the contextual nutrition edit, fractional/size-change Save journey and manual bounds/relaunch
test passed. The new competing-source test failed at accessibility XXXL because automation tapped
a partially exposed picker behind the navigation bar. The captured hierarchy placed the picker
at `y=-22.3...184.4` and the navigation bar at `y=92...146`; the nominal tap centre was obscured.
The test now brings the whole picker below the bar and waits for the actual menu choice.
No app-code change was required for this failure.

The corrected nutrition suite was rerun with:

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-301-1YMLYC/ui-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-301-1YMLYC/UIDerivedData \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -only-testing:SippedUITests/BarcodeNutritionUITests \
  -resultBundlePath /private/tmp/sipped-301-1YMLYC/ui-nutrition-final2.xcresult test \
  > /private/tmp/sipped-301-1YMLYC/ui-nutrition-final2.log 2>&1
```

The same rerun first attempted inside the filesystem sandbox could not reach CoreSimulator and
exited 70 before executing tests. The command above ran locally with CoreSimulator access; that
environment failure is not counted as a product test failure or a passing run.

The corrected source/large-text journey passed (244.522 s), as did the fractional/size-change
journey (131.516 s). This three-test command exited 65 because the contextual test encountered
the same obscured-tap problem at its scan button, before provider review: the captured button was
at `y=75.7...96` behind the editor bar at `y=82...136`. That test now moves the button below the
bar. Its final focused rerun used:

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-301-1YMLYC/ui-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-301-1YMLYC/UIDerivedData \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -only-testing:SippedUITests/BarcodeNutritionUITests/testContextualProviderChoicesKeepManualOverridesUnlessExplicitlyReplaced \
  -resultBundlePath /private/tmp/sipped-301-1YMLYC/ui-context-final.xcresult test \
  > /private/tmp/sipped-301-1YMLYC/ui-context-final.log 2>&1
```

Result: exit 0, **TEST SUCCEEDED**; the contextual journey passed (112.253 s), keeping the manual
123 mg caffeine entry and replacing only explicitly accepted sugar with 26 g. Across the completed
runs above, all nine selected UI journeys passed. This is aggregate focused evidence; neither of
the earlier combined commands is claimed to have passed. Product code stayed unchanged throughout
these UI automation corrections. The later requested button placement change is recorded below.

### Saved synthetic records and visual inspection

Read-only SQLite queries were limited to the named synthetic test stores. No phone database was
copied. Session `issue-301-1A606BBE-65B1-4F69-913F-1A5C775A6D44` saved `Provider suggestion` with
the explicitly confirmed 500 ml editor size, caffeine override 80 mg, sugar override 26 g and nil
taurine override. The person had explicitly chosen **Keep these checked per-can values** after
changing size from the reviewed 250 ml; the app did not silently rescale the accepted amounts.
Session `B8C66CB5-119C-4D3D-9C75-86F58141E41F` saved the manual limits 10,000 mg caffeine,
100,000 mg taurine and 1,000 g sugar, and the UI verified them in another app process.

Inspected final app screenshots show the original 26.25 g sugar alongside the proposed 26 g,
separate labelled caffeine/taurine/sugar summaries, inherited Edition taurine clearly distinguished
from provider amounts, and the changed-size warning with Save disabled. The selected theme is
retained through review/editor sheets. These observations do not claim a physical VoiceOver trial.
The final large-text screenshot also shows the explicit zero sugar choice, manufacturer source,
volume serving and separate default explanation wrapping at accessibility XXXL. The matching UI
journey checks zero caffeine, absent taurine and no taurine acceptance control.

## Physical iPhone build, install and launch

The deployment skill ran on 6 October with these overrides:

```sh
SIPPED_DERIVED_DATA=/private/tmp/sipped-301-1YMLYC/DeviceDerivedData \
SIPPED_COREDEVICE_ID=00008150-000642141420401C \
LLVM_PROFILE_FILE=/private/tmp/sipped-phone-301-PMuxw8/device-%p.profraw \
  /Users/kai/.codex/skills/deploy-sipped-to-iphone/scripts/deploy_sipped_to_iphone.sh
```

Its build/install/launch commands were:

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=iOS,id=00008150-000642141420401C' \
  -derivedDataPath /private/tmp/sipped-301-1YMLYC/DeviceDerivedData build
xcrun devicectl device install app --device 00008150-000642141420401C \
  /private/tmp/sipped-301-1YMLYC/DeviceDerivedData/Build/Products/Debug-iphoneos/Sipped.app
xcrun devicectl device process launch --device 00008150-000642141420401C Kai.Sipped
```

Build: **BUILD SUCCEEDED**. Install: **App installed**, bundle ID `Kai.Sipped`.
Launch: **Launched application with Kai.Sipped bundle identifier**. Each command succeeded.
This supersedes the unavailable-phone attempt on 5 October. It proves installation and launch
of the final app code; it does not claim a user-completed nutrition or VoiceOver trial on the phone.

## Requested editor button placement

Kai subsequently requested moving **Scan or enter a barcode** to the bottom of the editor.
The action now lives in a **Barcode** card after **Advanced Metadata**, above **Danger Zone**
for existing cans. Accepted source/nutrition summaries and size warnings remain near the top;
forms without any reviewed information no longer show an empty suggestions card there.
The lookup action, editor draft state and acceptance/Save policy are unchanged.

The three affected existing UI journeys were run locally with:

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-barcode-footer-z3S0Ka/ui-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-barcode-footer-z3S0Ka/UIDerivedData \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -only-testing:SippedUITests/BarcodeDrinkDraftUITests/testContextualScanCancelAndConflictChoicesPreserveExistingEdits \
  -only-testing:SippedUITests/BarcodeDrinkDraftUITests/testSingleCanSuggestionAndExplicitReplacementInNewEditor \
  -only-testing:SippedUITests/BarcodeNutritionUITests/testContextualProviderChoicesKeepManualOverridesUnlessExplicitlyReplaced \
  -resultBundlePath /private/tmp/sipped-barcode-footer-z3S0Ka/ui-footer.xcresult test \
  > /private/tmp/sipped-barcode-footer-z3S0Ka/ui-footer.log 2>&1
```

Result: exit 0, **TEST SUCCEEDED**; three tests passed, zero failures. The existing-can
journey kept edited names, notes and existing codes across cancellation and review; the
new-can journey applied an explicitly selected replacement through the bottom action.
The contextual nutrition journey retained manual 123 mg caffeine and applied only the
accepted 26 g sugar.

The inspected existing-can screenshot shows the complete Barcode action and caption below
Advanced Metadata and above Delete Can. The new-can screenshot shows the Barcode card header
below expanded metadata; its button is below that screenshot's crop, with successful tapping
verified by the test. An inspected screenshot after acceptance shows source and nutrition
summaries still near the top, with the selected theme retained.

The updated phone build was deployed with:

```sh
SIPPED_DERIVED_DATA=/private/tmp/sipped-barcode-footer-z3S0Ka/DeviceDerivedData \
SIPPED_COREDEVICE_ID=00008150-000642141420401C \
LLVM_PROFILE_FILE=/private/tmp/sipped-barcode-footer-z3S0Ka/device-%p.profraw \
  /Users/kai/.codex/skills/deploy-sipped-to-iphone/scripts/deploy_sipped_to_iphone.sh \
  > /private/tmp/sipped-barcode-footer-z3S0Ka/phone.log 2>&1
```

Result: exit 0, **BUILD SUCCEEDED**, **App installed** (`Kai.Sipped`) and
**Launched application with Kai.Sipped bundle identifier**. This installed the requested
button placement on the physical iPhone after the earlier nutrition deployment.

## Barcode flow theme follow-up

Kai requested checking every barcode-flow screen for system black/white surfaces. A local
iPhone 17 Pro Max simulator walkthrough in Berry light reproduced opaque white input, saved
match and provider-result rows on the themed backdrop. Draft review, nutrition, Add Brand and
can editor cards already followed the selected palette. Every exported screenshot used for
these observations was opened and visually inspected.

The lookup now uses `SippedThemeColor.elevatedCard` on every input, result, association and
recovery section, semantic primary text and explicit themed input prompts. Action buttons and
provider links explicitly retain the readable accent colour. The scanner uses the inherited
semantic text colour alongside its existing themed backdrop/tint, with a contrasting `onAccent`
label for its filled confirmation button.
No lookup, camera permission, field acceptance, conversion or persistence behaviour changed.

Temporary `BarcodeThemeAuditUITests` navigation captured the production screens using only
isolated stores and injected camera/provider values. The initial walkthrough used:

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-barcode-theme-h1aPgU/ui-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-barcode-theme-h1aPgU/UIDerivedData \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -only-testing:SippedUITests/BarcodeThemeAuditUITests/testGlobalBerryLightFlow \
  -resultBundlePath /private/tmp/sipped-barcode-theme-h1aPgU/before.xcresult test \
  > /private/tmp/sipped-barcode-theme-h1aPgU/before.log 2>&1
```

Result: exit 0, **TEST SUCCEEDED**; one journey passed, zero failures. This captured the
pre-fix appearance; it is not claimed as evidence that the white rows were already correct.

The first corrected three-journey run exited 0 with **TEST SUCCEEDED**, zero failures, using
`after.xcresult` and `after.log` in the same temporary directory. Screenshot inspection caught
an inherited body-text style overriding the filled scanner button's contrasting label. Explicit
action/link colours and the filled button's `onAccent` label corrected that visual regression.
The final flow was exercised again with:

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-barcode-theme-h1aPgU/ui-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-barcode-theme-h1aPgU/UIDerivedData \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -only-testing:SippedUITests/BarcodeThemeAuditUITests \
  -resultBundlePath /private/tmp/sipped-barcode-theme-h1aPgU/final.xcresult test \
  > /private/tmp/sipped-barcode-theme-h1aPgU/final.log 2>&1
```

Result: exit 0, **TEST SUCCEEDED**; three journeys passed, zero failures, in 186.167 seconds.
All 21 final screenshots were opened and inspected. Berry light covered input, camera states,
saved matches, provider results, draft review, nested Add Brand, nutrition selection and editor
summaries. Grape dark covered camera-denied, invalid-input and offline recovery, association,
and the existing-can editor. A separate Grape brand theme with global Classic covered the
contextual lookup, provider result, draft review, nutrition selection and applied editor summaries.
These states retained their selected card, text and action colours; the filled scanner button
again had its contrasting white label. No remaining theme gaps were found in the inspected states.

One Berry editor capture occurred during sheet presentation and was not used to assess the
settled layout. Stable editor captures and the contextual brand journey independently verified
its themed cards and nutrition summaries. This was a representative light, dark and brand-specific
theme audit, rather than an exhaustive rendering check of every available palette.

The physical deployment used:

```sh
SIPPED_DERIVED_DATA=/private/tmp/sipped-barcode-theme-h1aPgU/DeviceDerivedData \
SIPPED_COREDEVICE_ID=00008150-000642141420401C \
LLVM_PROFILE_FILE=/private/tmp/sipped-barcode-theme-h1aPgU/device-%p.profraw \
  /Users/kai/.codex/skills/deploy-sipped-to-iphone/scripts/deploy_sipped_to_iphone.sh \
  > /private/tmp/sipped-barcode-theme-h1aPgU/phone-final.log 2>&1
```

The initial theme deployment (`phone.log`) exited 0 with **BUILD SUCCEEDED**, **App installed**
(`Kai.Sipped`), then **Launched application with Kai.Sipped bundle identifier** on 6 October.
The final contrast correction used the command above and separately succeeded at build, install
and launch with the same explicit confirmations and exit 0. Simulator camera callbacks verify
screen rendering and handoff; they do not claim real camera-frame capture or a physical VoiceOver
trial. The temporary navigation test is removed after the audit rather than retained as a
permanent test for this styling change; these commands record the performed runs.

## Regression boundaries

The checked mapper introduces no persistent schema changes. Accepted values use existing optional
integer overrides, normal Save validation, rollback, defaults and Stats resolution. Contextual
review assigns only explicitly accepted nutrients. Provider updates do not automatically replace
personal values; size changes require fresh approval or explicit per-can confirmation.
Source/calculation provenance is temporary presentation state; reopening a saved can shows an
ordinary personal override. Persistent provenance and an unknown-despite-default state belong
to the later backup/schema work in #302.

## Final review and cleanup

The final implementation and documentation diff was reviewed; `git diff --check` reported no
whitespace errors, including separate checks of the new files. The unrelated `default.profraw`
remained unchanged (SHA-256 `f769ce7ed25b319f9c0463a7739b045d8d83c96226278feb5022632718168f5b`).

Task-owned DerivedData, logs, result bundles, profiles, provider reference copies and exported
screenshots were removed after recording these results. Initial implementation cleanup removed
23 named isolated simulator fixture sessions and their 23 matching test preference files.
The button placement follow-up removed its three additional isolated sessions and three matching
preference files. The theme audit removed its seven additional isolated sessions and seven
matching preference files, preserving all 1,354 older fixture IDs. These cleanups preserved
ordinary app data. The temporary theme navigation test was removed after recording its results.
The deployment-only, button placement and theme verification directories were removed after use.
The commands above record the actual paths used; use fresh result-bundle paths when reproducing.
Changes remain uncommitted on `issue-301-reviewed-barcode-nutrition` pending Git delivery.
