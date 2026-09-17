# Alternate App Icons

Sipped ships nine original icons built from its own can-and-glass-fridge silhouette:

| Stable ID | Display name | iOS alternate asset |
|---|---|---|
| `default` | Default | Primary `AppIcon` (no alternate name) |
| `classic-green` | Classic Green | `AppIconClassicGreen` |
| `cobalt-blue` | Cobalt Blue | `AppIconCobaltBlue` |
| `violet` | Violet | `AppIconViolet` |
| `berry-pink` | Berry Pink | `AppIconBerryPink` |
| `citrus-orange` | Citrus Orange | `AppIconCitrusOrange` |
| `cherry-red` | Cherry Red | `AppIconCherryRed` |
| `monochrome` | Monochrome | `AppIconMonochrome` |
| `glass-fridge` | Glass Fridge | `AppIconGlassFridge` |

The icons contain no Monster Energy or Red Bull logos, product artwork, marketing copy or other
third-party brand material. Their geometry comes from Sipped's existing original icon. The
checked-in `scripts/generate_alternate_icons.swift` tool deterministically shifts only the cool
colour family, preserving the white can, warm face details, silhouette and depth. Generated PNGs
are checked into the asset catalogue so normal builds never run the generator.

## Local identity and persistence

`AppIconID` preserves unknown raw values, while `AppIconCatalogue` defines the nine choices known
to this release. Selection uses the dedicated `selectedSippedAppIconID` UserDefaults key. This key
is intentionally independent from brand preferences, fridge layout, themes, migrations and ZIP
backups: icon choice is per device, not portable collection data.

The controller keeps the previous published and saved choice while an operation is pending. It
updates both only after the platform adapter succeeds. Failures remain visible in Settings and do
not create a false selected state. Concurrent taps are ignored until the active request finishes.

## Clear and tinted artwork

Every iOS icon set uses a shared dedicated grayscale image for its tinted slot, allowing iOS to
render distinct Clear Light and Clear Dark backgrounds without the ordinary artwork's bright
fridge panel. Default/dark colour images and Settings/macOS previews keep their existing artwork.
Run `swift scripts/generate_alternate_icons.swift --mono-only` to refresh only the mono copies.
See [Clear app icon artwork](CLEAR_APP_ICON_INVESTIGATION.md) for the source, authoring contract,
local verification and remaining visual acceptance checks.

## Platform behaviour

### iOS and iPadOS

The asset compiler receives the eight explicit alternate app-icon names and generates the
`CFBundleAlternateIcons` entries. Sipped checks `UIApplication.shared.supportsAlternateIcons`,
awaits `setAlternateIconName(_:completionHandler:)`, and saves only after a nil completion error.
At launch the operating system's current alternate name is authoritative, allowing Settings to
recover if reinstalling the app restored the primary icon.

### macOS

AppKit's `applicationIconImage` changes only the running app's temporary Dock tile. Sipped loads the
normal preview image set for the selected definition and reapplies it once per process launch;
Default assigns `nil` to restore the bundle icon. This does not alter Finder's application bundle.

### visionOS

The catalogue and Settings screen continue to compile, but application is unavailable and the
controls are disabled. Dedicated alternate-icon support is not a release gate for this epic.

## Accessibility and UI

Every icon card keeps its textual name, exposes Selected or Not selected to assistive technology,
uses a checkmark as well as colour, and supplies an action hint. Nine choices form a fixed 3x3 grid;
its flexible columns and wrapping labels support narrow iPhones and Dynamic Type. Pending and error
states are announced as text. The picker is a dedicated view inserted through the Settings screen's
shallow type-erased appearance-section boundary.

## Verification contract

Release verification checks that:

- the catalogue contains nine ordered unique IDs and eight unique alternate names;
- every normal preview asset loads from the compiled bundle;
- the built iOS Info.plist contains all eight compiler-generated alternate entries;
- success, failure, pending, concurrent, launch-reconciliation and unavailable-platform states are
  covered by unit tests;
- each iOS icon and the return to Default is exercised on Simulator and a physical iPhone;
- macOS reapplies a saved non-default Dock image after terminate and relaunch.

Final iOS, physical-device and macOS evidence is recorded in
[Multi-brand Verification](MULTI_BRAND_VERIFICATION.md). The per-device icon selection remains
excluded from every portable backup regardless of the verification result.
