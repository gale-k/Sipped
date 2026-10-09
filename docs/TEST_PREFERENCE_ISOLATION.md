# Unit-test preference isolation

## Cause and investigation

On 2026-10-09, a read-only inventory of `~/Library/Preferences` found **408** files matching
`AppIconSelectionTests.<UUID>.plist`. Every matching file was a valid empty dictionary, 42 bytes.
Across the UUID-named unit-test domains listed below, there were **3,474** files, all empty.
The inventory also recorded the legacy fixed-name achievement-history domain and six separate
Debug UI-test session domains, bringing the comparison set to 3,481 files.

Before this fix, `AppIconSelectionTests.withDefaults` and `withAsyncDefaults` each constructed:

```swift
// The suite name is a persistent preference domain, despite being generated only for a test.
let suiteName = "AppIconSelectionTests.\(UUID().uuidString)"
let defaults = UserDefaults(suiteName: suiteName)!
defer { defaults.removePersistentDomain(forName: suiteName) }
```

Test setup and `AppIconSelectionController.select` wrote the icon preference through these
instances. Seven of the ten macOS icon tests used these helpers. A unique persistent domain was
created on every invocation. Teardown ran, but clearing the domain's keys left an empty plist.
[Apple documents domain removal as removing keys and values](https://developer.apple.com/documentation/foundation/userdefaults/removepersistentdomain(forname:));
it does not promise deletion of the underlying file.

The same pattern existed in achievement history, brand defaults, CloudKit-aware backups,
context tag catalogues, daily appearance, backup contracts, portable preferences, cloud adoption,
migration, saved Smart Shelves and Wishlist preference tests. Most had `defer` cleanup;
Wishlist used `addTeardownBlock`; cloud adoption and migration used fixture cleanup methods.
Achievement history cleared its fixed domain in setup but had no teardown. The Smart Shelf
fixture created a random suite without teardown, although that test only read its preferences.
Removing stored keys was therefore insufficient to prevent accumulating files.

## Fix and correctness boundaries

`SippedTests/InMemoryUserDefaults.swift` is compiled only into the test target. Each fixture has
unique volatile domains for values and registered fallbacks. `object(forKey:)` reads those domains
exclusively, while inherited Foundation typed getters still provide ordinary value conversions.
All primitive, property-list and URL setters, plus key removal, route to volatile storage.
Read-modify-write operations are locked. Releasing a fixture removes its volatile domains only.
Persistent-domain mutations fail explicitly to prevent accidental disk writes from this fixture.

The affected tests now use this fixture. Source/destination stores remain independent, and
controllers that simulate a reload reuse the same fixture as before. Migration databases,
recovery archives, adoption ledgers and managed preference stores remain file-backed where the
existing tests require them. Existing assertions were preserved.

Production app preference code was not changed. Test-value lookup never falls back to
`UserDefaults.standard`, the app's persistent domain, or global preferences. Regression coverage
checks that setting the actual icon key leaves the standard domain unchanged, that fixtures and
registration fallbacks are independent, that typed conversions work through a `UserDefaults`
dependency, and that releasing a fixture leaves no recoverable disk values or preference file.

This fixture deliberately does not test preference persistence across processes. Debug UI tests
retain their existing `Kai.Sipped.UITests.<session>` suites because real app relaunches must recover
those settings. Any future test specifically requiring disk-backed preferences should use a
separate, explicitly owned integration fixture rather than this helper.

## Existing files eligible for removal

Once XCTest and test-host processes have stopped, the following legacy **unit-test** domains are
disposable. Match the complete domain prefix and a canonical UUID suffix, rather than using a
broad wildcard for app preferences:

| Legacy domain prefix | UUID separator or suffix |
| --- | --- |
| `AppIconSelectionTests` | `.<UUID>` |
| `BrandDefaultsTests.source`, `BrandDefaultsTests.destination` | `.<UUID>` |
| `CloudKitAwareBackupTests` | `.<UUID>` |
| `ContextTagCatalogueTests`, `ContextTagCatalogueBackupTests` | `-<UUID>` |
| `DailyAppearanceTests` | `-<UUID>` |
| `MultiBrandBackupContractTests`, `MultiBrandBackupFridgeStyleTests`, `MultiBrandBackupHistoryTests` | `-<UUID>` |
| `SippedCloudAdoptionControllerTests`, `SippedCloudAdoptionSafetyTests` | `-<UUID>` |
| `SippedMigrationTests`, `SippedPortablePreferencesTests` | `-<UUID>` |
| `WishlistFeaturePreferenceTests` | `.<test name>[.source or .destination].<UUID>` |
| `smart-shelf` | `-<UUID>` |

The legacy `AchievementNotificationHistoryTests.plist` is also test-only; its expected keys begin
with `test.history.`. No production controller uses these domain names. None of these old files
were deleted or changed during this task. This recommendation does not include the production
`Kai.Sipped` domain, app-group domains, global preferences or unrelated plists.

## Audio cache screenshot

The numbered `.ogg` files in `~/Library/Caches` have no evidenced connection to these test
preferences. The live top-level cache directory contained 221 `.ogg` files (59,524,093 bytes);
three filename-matching samples were Ogg/Vorbis stereo audio. Their headers identify the Vorbis
encoder, not the owning app. A project search found no `.ogg` writer or reference. Sipped records
AAC `.m4a` voice notes under its temporary `SippedVoiceNotes` directory; its thumbnail cache is
under `DrinkThumbnails`. The owning app of the `.ogg` files remains unknown, so the test-artifact
removal recommendation does not apply to them. No existing cache files were changed or deleted.

## Local verification

All builds and tests below run on Kai's Mac. No GitHub Actions were used. Generated build products,
logs, probes and result bundles are task-owned under
`/private/tmp/SippedPreferenceInvestigation-20261009` and are removed after recording results.
`default.profraw` and unrelated barcode work were preserved.

### Affected macOS unit and integration tests

```sh
LLVM_PROFILE_FILE='/private/tmp/SippedPreferenceInvestigation-20261009/profiles/%p.profraw' \
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/SippedPreferenceInvestigation-20261009/mac-derived \
  -resultBundlePath /private/tmp/SippedPreferenceInvestigation-20261009/affected-tests.xcresult \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -only-testing:SippedTests/InMemoryUserDefaultsTests \
  -only-testing:SippedTests/AppIconSelectionTests \
  -only-testing:SippedTests/AchievementNotificationHistoryTests \
  -only-testing:SippedTests/BrandDefaultsTests \
  -only-testing:SippedTests/CloudKitAwareBackupTests \
  -only-testing:SippedTests/ContextTagCatalogueTests \
  -only-testing:SippedTests/DailyAppearanceTests \
  -only-testing:SippedTests/MultiBrandBackupContractTests \
  -only-testing:SippedTests/PortablePreferencesTests \
  -only-testing:SippedTests/SippedCloudAdoptionControllerTests \
  -only-testing:SippedTests/SippedCloudAdoptionSafetyTests \
  -only-testing:SippedTests/SippedMigrationTests \
  -only-testing:SippedTests/SmartShelfTests \
  -only-testing:SippedTests/WishlistFeaturePreferenceTests \
  CODE_SIGNING_ALLOWED=NO test \
  > /private/tmp/SippedPreferenceInvestigation-20261009/affected-tests.log 2>&1
```

**TEST SUCCEEDED**, exit 0: 166 tests, 0 failures, 11.725 seconds of test execution.
Before/after comparison: 3,481 recorded preference files unchanged; 0 new, 0 removed, 0 changed.
No `SippedTests.InMemory.*.plist` files were present.

### Repeated icon and fixture tests

```sh
LLVM_PROFILE_FILE='/private/tmp/SippedPreferenceInvestigation-20261009/profiles/%p.profraw' \
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/SippedPreferenceInvestigation-20261009/mac-derived \
  -resultBundlePath /private/tmp/SippedPreferenceInvestigation-20261009/repeated-icon-tests.xcresult \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -only-testing:SippedTests/InMemoryUserDefaultsTests \
  -only-testing:SippedTests/AppIconSelectionTests \
  -test-iterations 10 -test-repetition-relaunch-enabled YES \
  CODE_SIGNING_ALLOWED=NO test-without-building \
  > /private/tmp/SippedPreferenceInvestigation-20261009/repeated-icon-tests.log 2>&1
```

**TEST EXECUTE SUCCEEDED**, exit 0: 13 tests per iteration, 10 iterations with process relaunch,
130 test executions, 0 failures. After completion, the entire 3,481-file preference comparison set
was still byte-for-byte unchanged; 408 original icon plists remained, and no in-memory fixture
plists existed.

### iPhone 17 Pro Max simulator

```sh
LLVM_PROFILE_FILE='/private/tmp/SippedPreferenceInvestigation-20261009/profiles/%p.profraw' \
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/SippedPreferenceInvestigation-20261009/simulator-derived \
  -resultBundlePath /private/tmp/SippedPreferenceInvestigation-20261009/simulator-fixture-tests.xcresult \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -only-testing:SippedTests/InMemoryUserDefaultsTests \
  -only-testing:SippedTests/AppIconSelectionTests test \
  > /private/tmp/SippedPreferenceInvestigation-20261009/simulator-fixture-tests.log 2>&1
```

**TEST SUCCEEDED**, exit 0: 12 tests, 0 failures, 0.011 seconds of test execution.
This includes all nine iOS icon tests and all three preference-fixture regression tests.

### Physical iPhone build, installation and launch

The first device-specific build command was:

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=iOS,id=00008150-000642141420401C' \
  -derivedDataPath /private/tmp/SippedPreferenceInvestigation-20261009/device-derived build \
  > /private/tmp/SippedPreferenceInvestigation-20261009/device-build.log 2>&1
```

It exited 70 before building because the physical iPhone was unavailable and Xcode could not
resolve that destination. A local build for the generic iOS destination was then started:

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'generic/platform=iOS' \
  -derivedDataPath /private/tmp/SippedPreferenceInvestigation-20261009/device-derived build \
  > /private/tmp/SippedPreferenceInvestigation-20261009/device-build-generic.log 2>&1
```

**BUILD SUCCEEDED**, exit 0 for the generic iOS destination. The physical iPhone remained
unavailable. Installation and launch were **not performed**: Kai explicitly asked to continue
without them because the phone could not be unlocked for a while. Build success is separate
from install or launch proof.

### Final checks and cleanup

`git diff --check` passed. SHA-256 checks confirmed the pre-existing barcode source, UI tests,
documentation, untracked tests and `default.profraw` were unchanged. A final delayed preference
inventory after all tests and builds again showed no new, removed or changed files in the
3,481-file comparison set, and no `SippedTests.InMemory.*.plist` files.

The task-owned `/private/tmp/SippedPreferenceInvestigation-20261009` directory and the exact
temporary error result bundle created by the unavailable-device build were removed. Existing
preference files, cache files and other pre-existing files outside the repository were untouched.
