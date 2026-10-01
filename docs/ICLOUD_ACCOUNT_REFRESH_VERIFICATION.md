# iCloud account refresh ordering verification

Issue: [#288](https://github.com/gale-k/sipped/issues/288). Verified locally on Kai's Mac on
1 October 2026, starting from `7d5b120`. See [Account ownership](ICLOUD_SYNC_ADOPTION.md#account-ownership)
for the final freshness and historical-check contracts.

## Final focused XCTest run

Run from `/Users/kai/Documents/Apps/Sipped`:

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' -derivedDataPath /private/tmp/SippedIssue288Tests -resultBundlePath /private/tmp/SippedIssue288Final.xcresult -only-testing:SippedTests/SippedCloudAccountMonitorTests -only-testing:SippedTests/SippedCloudAdoptionControllerTests -only-testing:SippedTests/SippedCloudAdoptionSafetyTests -only-testing:SippedTests/SippedV4ReconcilerTests test > /private/tmp/SippedIssue288Final.log 2>&1
```

Result: `TEST SUCCEEDED`, exit 0; 79 tests, 0 failures on the iPhone 17 Pro Max simulator:

| Suite | Tests |
| --- | ---: |
| `SippedCloudAccountMonitorTests` | 11 |
| `SippedCloudAdoptionControllerTests` | 33 |
| `SippedCloudAdoptionSafetyTests` | 18 |
| `SippedV4ReconcilerTests` | 17 |

Controlled continuations and private notification centres cover manual/lifecycle overlap with
`CKAccountChanged` in both completion orders, sign-out, restriction, different available-account
fingerprints, cancellation of request owners and store waiters, repeated supersession, current
store selection, lease claiming, manual history and existing manual-request coalescing. The
existing suites also cover offline cached replicas, real local rollback stores, hydration,
managed reconciliation, safety backups and unchanged account binding at copy boundaries.

## Earlier focused runs

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' -derivedDataPath /private/tmp/SippedIssue288Tests -resultBundlePath /private/tmp/SippedIssue288Tests.xcresult -only-testing:SippedTests/SippedCloudAccountMonitorTests -only-testing:SippedTests/SippedCloudAdoptionControllerTests test > /private/tmp/SippedIssue288Tests.log 2>&1
```

Result: `TEST FAILED`, exit 65; 39 tests, 9 failures, including 2 unexpected timeouts. The seven
monitor tests passed. New controller fixtures had an `.available` status but still selected
`.localV4`, so they did not mount the intended cloud replica. The fixtures were corrected by
giving store selection its own explicit argument; existing fixtures retain their local default.

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' -derivedDataPath /private/tmp/SippedIssue288Tests -resultBundlePath /private/tmp/SippedIssue288TestsFixed.xcresult -only-testing:SippedTests/SippedCloudAccountMonitorTests -only-testing:SippedTests/SippedCloudAdoptionControllerTests test > /private/tmp/SippedIssue288TestsFixed.log 2>&1
```

Result after fixture correction: `TEST SUCCEEDED`, exit 0; 39 tests, 0 failures. The final run
above then added cancellation/further-supersession coverage and included safety/reconciliation.

## macOS build

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'platform=macOS' -derivedDataPath /private/tmp/SippedIssue288Mac CODE_SIGNING_ALLOWED=NO build > /private/tmp/SippedIssue288Mac.log 2>&1
```

Result: `BUILD SUCCEEDED`, exit 0. This confirms compilation of the shared implementation;
the macOS app was not launched for runtime verification.

## Physical iPhone build, install and launch

```sh
SIPPED_DERIVED_DATA=/private/tmp/SippedIssue288Device SIPPED_COREDEVICE_ID=00008150-000642141420401C /Users/kai/.codex/skills/deploy-sipped-to-iphone/scripts/deploy_sipped_to_iphone.sh > /private/tmp/SippedIssue288Device.log 2>&1
```

The script executed these separate operations:

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'platform=iOS,id=00008150-000642141420401C' -derivedDataPath /private/tmp/SippedIssue288Device build
xcrun devicectl device install app --device 00008150-000642141420401C /private/tmp/SippedIssue288Device/Build/Products/Debug-iphoneos/Sipped.app
xcrun devicectl device process launch --device 00008150-000642141420401C Kai.Sipped
```

Result: script exit 0; `BUILD SUCCEEDED`, `App installed` with `bundleID: Kai.Sipped` and an
on-device installation URL, then `Launched application with Kai.Sipped bundle identifier` on
Kai's physical iPhone 17 Pro Max.

## Scope and cleanup

`git diff --check` passed. The final diff and every account refresh consumer were reviewed.
All verification ran locally with isolated DerivedData under `/private/tmp`; no GitHub Actions
were triggered or used. Task-created build directories, logs and result bundles were removed
after recording these results. The pre-existing `default.profraw` and three local commits were
preserved. No commit, push or issue mutation was performed.

The focused suites passed; the full unit suite and UI suite were not run. The deterministic
tests use local-only stores and synthetic providers, with no real CloudKit account switch.
Installing and launching on the phone does not complete the account-change, cross-device or
resilience matrix tracked by [#171](https://github.com/gale-k/sipped/issues/171).
