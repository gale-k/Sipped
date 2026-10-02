# Voice-note validation verification — issue #290

Verified locally on Kai's Mac on 2 October 2026 with Xcode 27.0 (27A266a).
Implementation branch: `issue-290-voice-note-validation`, based on `f04d539`.
All DerivedData and result bundles were isolated under `/private/tmp`; no GitHub Actions were run.

## Behavior covered

- The original 12-byte header-only recording, streamless containers, truncated AAC and misleading
  or non-finite duration metadata are rejected.
- Full-stream decoding uses bounded PCM buffers. Fifty-millisecond, ordinary short and five-minute
  recordings decode and round-trip through v18; real overlong audio cannot hide behind short metadata.
- New recorder output uses measured duration. Compatible archived metadata retains its original
  value within 250 ms; near-limit metadata is capped at 300,000 ms on save/export.
- Rejected replacements preserve playable local audio, revisions and collection data. Failed
  analysis, synchronous restore, detached preference preflight and direct background commit preserve
  target collection rows and portable brand preferences.
- Missing staged assets fail closed. Exact imports, removal tombstones, edit conflicts, adoption,
  V8-to-V9 migration and every supported v13–v17 no-voice-intent replacement retain their behavior.
- A main-actor heartbeat remains available during recording preparation, and cancellation does
  not publish a prepared recording. Save remains disabled during recording and finalization.

## Local commands and results

Commands were run from `/Users/kai/Documents/Apps/Sipped`. The simulator was the iPhone 17 Pro Max
running iOS 26.5 (`B3216E36-F8E3-4BFC-8A4B-E1D203C683B9`).

### Initial focused run and decoder correction

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' -derivedDataPath /private/tmp/SippedIssue290Simulator -resultBundlePath /private/tmp/SippedIssue290Focused.xcresult -only-testing:SippedTests/CanVoiceNoteTests -only-testing:SippedTests/BackupRestoreValidationTests -only-testing:SippedTests/BackupRestoreResponsivenessTests -only-testing:SippedTests/JSONFormatDocumentationTests test > /private/tmp/SippedIssue290Focused.log 2>&1
```

Result: `TEST FAILED`, 48 tests, 10 failures. Genuine AAC reached its final frame successfully,
then an extra EOF read threw a nil-error wrapper. The decoder was corrected to request only the
remaining frames and reject premature zero-frame reads.

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' -derivedDataPath /private/tmp/SippedIssue290Simulator -resultBundlePath /private/tmp/SippedIssue290Focused2.xcresult -only-testing:SippedTests/CanVoiceNoteTests -only-testing:SippedTests/BackupRestoreValidationTests -only-testing:SippedTests/BackupRestoreResponsivenessTests -only-testing:SippedTests/JSONFormatDocumentationTests test > /private/tmp/SippedIssue290Focused2.log 2>&1
```

Result: `TEST SUCCEEDED`, 48 tests, zero failures.

### Full unit suite

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' -derivedDataPath /private/tmp/SippedIssue290Simulator -resultBundlePath /private/tmp/SippedIssue290Full.xcresult test > /private/tmp/SippedIssue290Full.log 2>&1
```

Result: `TEST SUCCEEDED`, 889 tests, zero failures. This included all 18 voice-note tests and the
existing backup, persistence, cloud-adoption, notification, performance and documentation suites.

### Final focused suite

The final small correction rejects positive duration metadata that would round to a forbidden zero
milliseconds. The pending-validation status was also added to the localization catalog.

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' -derivedDataPath /private/tmp/SippedIssue290Simulator -resultBundlePath /private/tmp/SippedIssue290Final.xcresult -only-testing:SippedTests/CanVoiceNoteTests -only-testing:SippedTests/BackupRestoreValidationTests -only-testing:SippedTests/BackupRestoreResponsivenessTests -only-testing:SippedTests/JSONFormatDocumentationTests test > /private/tmp/SippedIssue290Final.log 2>&1
```

Result: `TEST SUCCEEDED`, 50 tests, zero failures after that correction.

### Simulator UI

```sh
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' -derivedDataPath /private/tmp/SippedIssue290Simulator -resultBundlePath /private/tmp/SippedIssue290UI.xcresult -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testPrivateVoiceNotePlaysPausesRestartsAndExposesScrubber -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testPrivateVoiceNoteKeepsRecordingAfterAudioSessionSetup test > /private/tmp/SippedIssue290UI.log 2>&1
```

Result: `TEST SUCCEEDED`, two tests, zero failures. Playback, pause, restart, scrubbing, recording
session lifetime and disabling Save during recording passed. Simulator microphone input is not
physical microphone evidence.

### Signed iPhone and physical UI test builds

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'generic/platform=iOS' -derivedDataPath /private/tmp/SippedIssue290Device build > /private/tmp/SippedIssue290DeviceBuild.log 2>&1
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug -destination 'generic/platform=iOS' -derivedDataPath /private/tmp/SippedIssue290Device build-for-testing > /private/tmp/SippedIssue290DeviceUIBuild.log 2>&1
```

Results: `BUILD SUCCEEDED` and `TEST BUILD SUCCEEDED`. The physical UI branch compiles a journey
that records real microphone audio, plays and saves it, then replaces, saves and reopens it.
Compilation does not prove that journey ran.

### Physical test attempt

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'platform=iOS,id=00008150-000642141420401C' -derivedDataPath /private/tmp/SippedIssue290Device -resultBundlePath /private/tmp/SippedIssue290DeviceTests.xcresult -only-testing:SippedTests/CanVoiceNoteTests -only-testing:SippedTests/SippedAppLaunchIsolationTests test > /private/tmp/SippedIssue290DeviceTests.log 2>&1
```

Result: no physical tests ran. Xcode exited 70 after timing out because Kai's iPhone needed to be
unlocked to enable development services. Test stores are isolated from the live collection.

### Separate build, install and launch attempts

```sh
SIPPED_DERIVED_DATA=/private/tmp/SippedIssue290Device SIPPED_XCODE_DESTINATION='generic/platform=iOS' /Users/kai/.codex/skills/deploy-sipped-to-iphone/scripts/deploy_sipped_to_iphone.sh > /private/tmp/SippedIssue290Deploy.log 2>&1
SIPPED_DERIVED_DATA=/private/tmp/SippedIssue290Device SIPPED_XCODE_DESTINATION='generic/platform=iOS' /Users/kai/.codex/skills/deploy-sipped-to-iphone/scripts/deploy_sipped_to_iphone.sh > /private/tmp/SippedIssue290FinalDeploy.log 2>&1
```

Builds succeeded. Installation was blocked by CoreDevice error 12040/10003: the developer disk
image could not be mounted because the device was locked. No `App installed` confirmation was
returned and launch was not reached. Physical recording, playback, replacement and restore remain
unverified until the phone is unlocked and these checks are rerun.

## Final review and cleanup

`git diff --check` passed. Production recording, backup analysis, preference preflight and commit
decoding run on detached workers; the synchronous internal compatibility restore validates before
mutation and has no production UI callers. The schema and supported backup versions are unchanged.
Task-created probe files, logs, result bundles and DerivedData are removed after recording results.
The pre-existing untracked `default.profraw` is preserved. Changes remain uncommitted.
