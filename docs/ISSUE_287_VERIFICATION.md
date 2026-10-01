# Issue #287 local verification

Verified on Kai's Mac on 1 October 2026 from `/Users/kai/Documents/Apps/Sipped`.
Implementation builds and tests used isolated DerivedData under `/private/tmp/SippedIssue287.DbizvR`.
The subsequent pre-commit recheck used `/private/tmp/SippedGitCleanup.GQrQVX`, as recorded below.
No GitHub Actions runs were triggered or used. Task-created temporary build, result, screenshot,
and simulator-fixture files are removed after verification; the commands and results below remain.

## Final results

| Check | Result |
| --- | --- |
| Complete Sipped unit suite, iPhone 17 Pro Max Simulator / iOS 26.5 | **862 tests passed, zero failures; TEST SUCCEEDED** |
| Focused simulator UI journeys | **3 tests passed, zero failures; TEST SUCCEEDED** |
| Physical iPhone Debug build | **BUILD SUCCEEDED** |
| Physical iPhone installation | **App installed**, bundle ID `Kai.Sipped` |
| Physical iPhone launch | **Launched successfully** after unlock during the pre-commit recheck |
| Backup JSON schema syntax and local references | All four schemas parse; every local `$ref` resolves |
| Final diff whitespace check | `git diff --check` passed |

The full unit suite includes all seven `NutritionSafetyTests`: input boundaries, checked aggregate
overflow, persisted extremes through actual Stats/brand/achievement consumers, unsafe Edition
defaults, normal zero/missing/default semantics, failed-analysis/restore data and preference
preservation, and real ZIP round trips for every readable version (v13–v18). It also includes the
existing backup, notification, migration, Stats, brand, and performance coverage. No test source
was excluded from compilation.

The UI journeys exercise nutrition validation and persistence across relaunch, brand-scoped
Edition defaults, and Stats filtering/time ranges. Exported screenshots of the valid nutrition
form and bounded Stats scope were inspected. These are simulator results; installation and launch
are separate physical-device checks, not an assertion of manual visual review on the phone.

## Exact final build and test commands

Commands are line-wrapped for readability. Temporary log redirections used the same task directory.

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath '/private/tmp/SippedIssue287.DbizvR/DerivedData' \
  -resultBundlePath '/private/tmp/SippedIssue287.DbizvR/FullUnit.xcresult' \
  SWIFT_EMIT_LOC_STRINGS=NO test \
  > '/private/tmp/SippedIssue287.DbizvR/full-unit.log' 2>&1
```

Result: exit 0; 862 tests, zero failures; `TEST SUCCEEDED`.

```sh
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath '/private/tmp/SippedIssue287.DbizvR/DerivedData' \
  -resultBundlePath '/private/tmp/SippedIssue287.DbizvR/UI.xcresult' \
  -parallel-testing-enabled NO \
  -only-testing:SippedUITests/MultiBrandUserJourneysUITests/testNutritionBoundsBlockSaveAndPersistCorrectedValues \
  -only-testing:SippedUITests/MultiBrandUserJourneysUITests/testDefaultsRequireABrandAndScopeOverallAndEditionControls \
  -only-testing:SippedUITests/MultiBrandUserJourneysUITests/testStatsFiltersAndRangeKeepTheirMeaning \
  SWIFT_EMIT_LOC_STRINGS=NO test \
  > '/private/tmp/SippedIssue287.DbizvR/ui.log' 2>&1
```

Result: exit 0; three tests, zero failures; `TEST SUCCEEDED`.

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=iOS,id=00008150-000642141420401C' \
  -derivedDataPath '/private/tmp/SippedIssue287.DbizvR/DeviceDerivedData' \
  SWIFT_EMIT_LOC_STRINGS=NO build \
  > '/private/tmp/SippedIssue287.DbizvR/device-build.log' 2>&1

xcrun devicectl device install app --device 00008150-000642141420401C \
  '/private/tmp/SippedIssue287.DbizvR/DeviceDerivedData/Build/Products/Debug-iphoneos/Sipped.app'

xcrun devicectl device process launch --device 00008150-000642141420401C Kai.Sipped
```

Build and install exited 0. Installation returned an on-device URL under
`/private/var/containers/Bundle/Application/F9527CC1-70CD-43D0-AC02-4F03969406E1/Sipped.app/`.
The initial launch and a retry of the same command exited 1 with CoreDevice error 10002 and an
explicit `Locked` reason. A later pre-commit retry after unlock verified launch, as recorded below.

## Baseline blocker and intermediate checks

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath '/private/tmp/SippedIssue287.DbizvR/DerivedData' \
  -resultBundlePath '/private/tmp/SippedIssue287.DbizvR/Baseline.xcresult' \
  SWIFT_EMIT_LOC_STRINGS=NO build-for-testing \
  > '/private/tmp/SippedIssue287.DbizvR/baseline.log' 2>&1
```

Result: exit 65, `TEST BUILD FAILED`. Reproduced the reported pre-existing error:
`actor 'MockAchievementNotificationCentre' cannot conform to global-actor-isolated protocol
'AchievementNotificationCentreClient'`. The mock was changed to a MainActor class matching the
production protocol; production notification behavior was untouched.

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath '/private/tmp/SippedIssue287.DbizvR/DerivedData' \
  SWIFT_EMIT_LOC_STRINGS=NO build-for-testing \
  > '/private/tmp/SippedIssue287.DbizvR/test-build.log' 2>&1
```

Result: exit 0; `TEST BUILD SUCCEEDED`.

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath '/private/tmp/SippedIssue287.DbizvR/DerivedData' \
  -resultBundlePath '/private/tmp/SippedIssue287.DbizvR/Focused.xcresult' \
  -only-testing:SippedTests/NutritionSafetyTests \
  -only-testing:SippedTests/BackupRestoreValidationTests \
  -only-testing:SippedTests/BrandStatisticsTests \
  -only-testing:SippedTests/StatsAnalysisPipelineTests \
  -only-testing:SippedTests/AchievementMetadataTests \
  -only-testing:SippedTests/AchievementNotificationIntegrationTests \
  SWIFT_EMIT_LOC_STRINGS=NO test \
  > '/private/tmp/SippedIssue287.DbizvR/focused.log' 2>&1
```

Result: exit 65; new test fixtures initially used incorrect initializer labels/order and an
unnamespaced V4 preference type. Those test-only compilation errors were corrected.

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath '/private/tmp/SippedIssue287.DbizvR/DerivedData' \
  -resultBundlePath '/private/tmp/SippedIssue287.DbizvR/Focused2.xcresult' \
  -only-testing:SippedTests/NutritionSafetyTests \
  -only-testing:SippedTests/BackupRestoreValidationTests \
  -only-testing:SippedTests/BrandStatisticsTests \
  -only-testing:SippedTests/StatsAnalysisPipelineTests \
  -only-testing:SippedTests/AchievementMetadataTests \
  -only-testing:SippedTests/AchievementNotificationIntegrationTests \
  SWIFT_EMIT_LOC_STRINGS=NO test \
  > '/private/tmp/SippedIssue287.DbizvR/focused2.log' 2>&1
```

Result: exit 65; 64 tests ran, with four assertions failing in one new Edition-default fixture
that omitted the Monster brand identity. The fixture was corrected. The subsequent complete
862-test run passed, including the same focused suites.

## Static checks and screenshot inspection

```sh
git diff --check

xcrun xcresulttool export attachments \
  --path '/private/tmp/SippedIssue287.DbizvR/UI.xcresult' \
  --output-path '/private/tmp/SippedIssue287.DbizvR/UIAttachments' --filter '*.png'

python3 - <<'PY'
import json
from pathlib import Path
schema_dir = Path('docs/schemas')
# Resolve every local backup schema reference without fetching external schemas.
for source in schema_dir.glob('backup-v*.schema.json'):
    schema = json.loads(source.read_text())
    def check(value):
        if isinstance(value, dict):
            if '$ref' in value:
                file_name, _, pointer = value['$ref'].partition('#')
                referenced = json.loads((schema_dir / file_name).read_text()) if file_name else schema
                for part in pointer.lstrip('/').split('/') if pointer else []:
                    referenced = referenced[part.replace('~1', '/').replace('~0', '~')]
            for child in value.values():
                check(child)
        elif isinstance(value, list):
            for child in value:
                check(child)
    check(schema)
print('All four backup schemas parse and every local $ref resolves.')
PY
```

All checks succeeded. Screenshot export initially required unsandboxed local tool access; retry
exported three PNGs successfully. Two were viewed for the form and scoped Stats result.

## Regression review

Reviewed the issue's working-tree diff and affected callers. Nutrition resolution order and
Monster-only fallback, explicit zero, unknown-brand missing data, Drank-only totals, filtering,
cache rebinding, achievement threshold dates, preflight-before-preference ordering, synchronous
replacement and background-commit ordering, and v13–v18 compatibility were traced and covered by
the passing suites. No additional confirmed regressions were found.

At the end of implementation, the unrelated existing `Sipped/Localizable.xcstrings` edit and
`default.profraw` remained untouched.

## Cleanup

Removed `/private/tmp/SippedIssue287.DbizvR` after installation, including all isolated build
products, logs, result bundles, and exported screenshots. Confirmed the directory is absent.
Removed only the three newly created UUID directories under the simulator app's
`tmp/Sipped-UI-Tests`; older fixtures and normal simulator data were preserved. Archive fixtures
are removed by each unit test's cleanup. The simulator test app had already terminated.

## Pre-commit recheck during Git cleanup

Repeated the complete unit suite and the three focused UI journeys locally before preparing
commits. No implementation or string-catalogue content changed during this recheck.

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath '/private/tmp/SippedGitCleanup.GQrQVX/DerivedData' \
  -resultBundlePath '/private/tmp/SippedGitCleanup.GQrQVX/FullUnit.xcresult' \
  SWIFT_EMIT_LOC_STRINGS=NO test \
  > '/private/tmp/SippedGitCleanup.GQrQVX/full-unit.log' 2>&1

xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath '/private/tmp/SippedGitCleanup.GQrQVX/DerivedData' \
  -resultBundlePath '/private/tmp/SippedGitCleanup.GQrQVX/UI.xcresult' \
  -parallel-testing-enabled NO \
  -only-testing:SippedUITests/MultiBrandUserJourneysUITests/testNutritionBoundsBlockSaveAndPersistCorrectedValues \
  -only-testing:SippedUITests/MultiBrandUserJourneysUITests/testDefaultsRequireABrandAndScopeOverallAndEditionControls \
  -only-testing:SippedUITests/MultiBrandUserJourneysUITests/testStatsFiltersAndRangeKeepTheirMeaning \
  SWIFT_EMIT_LOC_STRINGS=NO test \
  > '/private/tmp/SippedGitCleanup.GQrQVX/ui.log' 2>&1

xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=iOS,id=00008150-000642141420401C' \
  -derivedDataPath '/private/tmp/SippedGitCleanup.GQrQVX/DeviceDerivedData' \
  SWIFT_EMIT_LOC_STRINGS=NO build \
  > '/private/tmp/SippedGitCleanup.GQrQVX/device-build.log' 2>&1

xcrun devicectl device install app --device 00008150-000642141420401C \
  '/private/tmp/SippedGitCleanup.GQrQVX/DeviceDerivedData/Build/Products/Debug-iphoneos/Sipped.app'

xcrun devicectl device process launch --device 00008150-000642141420401C Kai.Sipped
```

Both test commands exited 0 with `TEST SUCCEEDED`: 862 unit tests and three UI tests, zero
failures. The physical build exited 0 with `BUILD SUCCEEDED`; installation exited 0 with
`App installed` for `Kai.Sipped`. The first launch exited 1 with CoreDevice error 10002 and an
explicit `Locked` reason. After Kai unlocked the phone, the same launch command exited 0 with
`Launched application with Kai.Sipped bundle identifier.` The required physical launch succeeded
before committing. File hashes confirmed that all implementation, test and string-catalogue
content still matched the versions verified by the passing local suites; only this report was
updated to record launch completion.

All backup schemas parsed and their local references resolved. The string catalogue parsed and
contained the existing photo viewer's `Photo unavailable` fallback. `git diff --check` passed.

Removed `/private/tmp/SippedGitCleanup.GQrQVX`, including DerivedData, result bundles, logs and
verification manifests. Removed only the three new simulator fixture directories identified by
their names and creation times after the simulator moved its data container; all 1,188 older
fixture directories were preserved. The simulator test app had already terminated.
