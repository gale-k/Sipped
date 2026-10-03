# Achievement notification isolation verification

Verified locally on Kai's Mac on 1 October 2026 for [issue #289](https://github.com/gale-k/sipped/issues/289), starting from `7a64188c06609ec51297200fb1d94b94d93b227f`.

## Isolation contract

`AchievementNotificationCentreClient` and its convenience scheduling overload are explicitly
`nonisolated` and retain the protocol's `Sendable` requirement. The mock is an independent actor
again, rather than the main-actor class introduced by the earlier compilation workaround.

The production client's type and all three asynchronous methods explicitly use `@MainActor`.
Method annotations matter: the compiler can infer a witness's isolation from the nonisolated
protocol requirement before propagating the enclosing type's actor isolation. Keeping these
annotations on the methods protects production achievement metadata access.

The actor mock obtains the computed achievement identity with `await MainActor.run`, then
records the identity and request identifier consecutively on its own actor. The new concurrent
test calls the existential client's convenience overload through a nonisolated helper and a
task group, and checks all 20 requests after the group completes.

Production permission handling, category filtering, notification content, stable request IDs,
test request prefixes, payload parsing, and routing logic are unchanged. Project concurrency
settings are unchanged; no test files were excluded and no concurrency diagnostics were suppressed.

## Toolchain

Commands: `xcodebuild -version` and `xcrun swift --version`.

- Xcode 27.0, build `27A266a`.
- Apple Swift 6.4, `swiftlang-6.4.0.34.1`.
- Existing project settings: Swift language mode 5.0 and default actor isolation `MainActor`.
- Simulator: iPhone 17 Pro Max, iOS 26.5.

## Final local commands and results

Run from `/Users/kai/Documents/Apps/Sipped`. Every DerivedData directory and explicitly requested
test-result bundle was inside `/private/tmp/SippedIssue289`; no GitHub Actions were triggered or used.

```sh
mkdir -p /private/tmp/SippedIssue289/profiles

# Run the complete unit target with profiling output outside the checkout.
LLVM_PROFILE_FILE='/private/tmp/SippedIssue289/profiles/%p.profraw' xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath /private/tmp/SippedIssue289/MacDerivedData -resultBundlePath /private/tmp/SippedIssue289/VerifiedMacUnitTests.xcresult -enableCodeCoverage NO SWIFT_EMIT_LOC_STRINGS=NO test > /private/tmp/SippedIssue289/VerifiedMacUnitTests.log 2>&1

# Verify the macOS app build independently of the test action.
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath /private/tmp/SippedIssue289/MacDerivedData SWIFT_EMIT_LOC_STRINGS=NO build > /private/tmp/SippedIssue289/VerifiedMacBuild.log 2>&1

# Build the iPhone 17 Pro Max simulator app.
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' -derivedDataPath /private/tmp/SippedIssue289/SimulatorDerivedData SWIFT_EMIT_LOC_STRINGS=NO build > /private/tmp/SippedIssue289/VerifiedSimulatorBuild.log 2>&1

# Build the signed physical-iPhone app.
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'platform=iOS,id=00008150-000642141420401C' -derivedDataPath /private/tmp/SippedIssue289/DeviceDerivedData SWIFT_EMIT_LOC_STRINGS=NO build > /private/tmp/SippedIssue289/VerifiedDeviceBuild.log 2>&1

# Install and launch are separate device operations.
xcrun devicectl device install app --device 00008150-000642141420401C /private/tmp/SippedIssue289/DeviceDerivedData/Build/Products/Debug-iphoneos/Sipped.app
xcrun devicectl device process launch --device 00008150-000642141420401C Kai.Sipped

# Review the focused final changes.
git diff --check
git status --short --branch
```

| Check | Final result |
| --- | --- |
| Complete macOS unit suite | Exit 0, `TEST SUCCEEDED`; 882 tests, 0 failures, 59.506 seconds |
| Notification integration tests within that suite | 9 tests, 0 failures, including concurrent scheduling |
| macOS Debug app build | Exit 0, `BUILD SUCCEEDED` |
| iOS Simulator Debug app build | Exit 0, `BUILD SUCCEEDED` |
| Physical iPhone Debug app build | Exit 0, `BUILD SUCCEEDED` |
| Physical iPhone installation | Exit 0, `App installed`, bundle ID `Kai.Sipped` and on-device installation URL |
| Physical iPhone launch | Exit 0, `Launched application with Kai.Sipped bundle identifier.` |
| Final whitespace check | `git diff --check`, exit 0 |

Final logs contain no actor-isolation or concurrency warnings. The integration tests cover
independent normal/silly category preferences, permission request coalescing, denied permission,
scheduling failures, unique debug IDs, stable brand IDs, malformed payload rejection, and legacy
notification routing. Device verification establishes build, installation and launch; it did not
send a real notification or change permission settings.

## Development checks and cleanup

Two earlier complete macOS unit runs also passed all 882 tests. Intermediate builds exposed
metadata isolation warnings, which prompted the explicit production method annotations; those
warnings are absent in the final runs. One macOS build invocation was rejected with exit 64
because `-enableCodeCoverage NO` is supported only by test actions. The corrected build command
above succeeded. The first physical launch was blocked by the locked phone; the identical command
succeeded after Kai unlocked it.

Task-created DerivedData, logs, profiling output, test results, and the rejected build's automatic
error result bundle were removed after recording this evidence. The pre-existing untracked
`default.profraw` was preserved. The focused changes remain uncommitted on
`issue-289-notification-isolation`.
