# App Shortcuts

Sipped exposes three foreground actions in Shortcuts, with phrases for Siri and system discovery.
They open existing workflows. Running or cancelling an action does not create a drink, change a
shelf, request Health access or export caffeine. The ordinary form's explicit **Save** remains the
creation boundary, including its existing automatic-Health opt-in rules.

## Actions

| Action | Parameters | Result |
| --- | --- | --- |
| Scan a Barcode | None | Opens barcode lookup and its foreground camera scanner; manual entry remains available. |
| Log a Drink | Optional Brand | Opens an editable new-drink form. Empty/All Enabled allows selection among eligible brands; a configured enabled brand fixes the initial scope. |
| Open Smart Shelf | Smart Shelf | Opens the latest saved definition by stable shelf ID, including its scope, search, filters and ordering. |

Open **Shortcuts → App Shortcuts → Sipped** to find the actions, or search for their names while
building a shortcut. A shelf selection shows its name, scope and short identity so equal names can
be distinguished. Renaming a brand or shelf does not change the configured identity.

On a supported iPhone, open **Settings → Action Button → Shortcut** and select the desired Sipped
action. To keep a particular brand or shelf configured, create a shortcut containing that Sipped
action and its selected parameter, then assign that shortcut to the Action button.

Example English Siri phrases include **“Scan a barcode with Sipped”**, **“Log a drink in Sipped”**
and **“Open a Smart Shelf in Sipped.”** The shelf action asks for a selection when one is needed;
ambiguous names return all matching identities for system disambiguation. Spotlight can discover
the actions; Sipped does not index drink notes, stories, photos, voice recordings or the entire
collection as searchable system content.

## Platforms and recovery

- **iPhone/iPad:** configured app targets require iOS/iPadOS 26.5+. Camera capture uses the existing
  VisionKit hardware, authorization and availability checks. Denied/restricted access, unsupported
  hardware and camera-start failures keep manual entry and recovery visible.
- **macOS:** the app target requires macOS 26.4+. The same actions open the app; Scan a Barcode
  opens manual barcode entry and explains that camera scanning is available on supported iPhone
  and iPad devices.
- **Action button:** hardware verification applies only to supported iPhones. It is separate from
  simulator routing and metadata verification.
- No watch app, Control Center controls or additional widget families are introduced.

An invocation waits while the selected scene is loading or already presenting a sheet/editor.
Finish or cancel that workflow to continue. Sipped preserves the unsaved screen rather than
replacing it with a shortcut destination. Distinct queued actions are handled in arrival order.

A disabled configured brand reaches the existing brand-recovery screen. A missing, deleted,
incompatible or not-yet-hydrated shelf keeps its original identity and reaches the existing shelf
review/waiting state. The destination revalidates current references; no cached name or missing
reference substitutes another shelf or a broader collection.

## Runtime and delivery contract

The three intent types and `SippedAppShortcuts` provider live in the **main app bundle**. They use
`supportedModes = .foreground(.immediate)` from the installed SDK, rather than the deprecated
`openAppWhenRun` property. `perform()` only creates a lightweight `AppNavigationRequest` and
enqueues it in the existing process-owned `AppRouteInbox`.

Each execution creates a fresh invocation UUID. Redelivering that UUID before or after
acknowledgement is ignored for the process lifetime; a new execution of the same configured
shortcut gets a new UUID. Opaque IDs are held in memory only. Requests are not persisted as
background jobs and do not survive process termination. The existing bounded inbox retains up to
32 unclaimed requests, dropping the oldest unclaimed item on overflow while preserving claims.

The first cold-launch shortcut resolves after startup restoration under the ordinary launch cover;
sheet bindings defer presentation until that cover has gone. Later invocations remain queued so
waiting for a sheet cannot prevent startup from completing.
The inbox chooses the most recently focused active scene and uses its existing opaque claim
tokens to reject stale acknowledgements after scene replacement, cancellation or focus transfer.
A scene-local native window probe checks child presentation controllers as well as root sheets;
Root's logical presentation state covers a sheet's mounting interval. The pending task checks
readiness without accessing persistence or starting a camera. No polling occurs without a queued
shortcut.

Scan routes to `AppPresentation.scanBarcode` over the empty All Enabled Home stack. Its URL form
is `sipped://v1/global/scan-barcode`. The existing Fridge lookup owns scan review, explicit online
lookup, staged draft creation and handoff after dismissal. Camera permission/capture are gated by
the foreground scene; backgrounding retains the scanner's existing explicit Resume behavior.

Log uses the same `AppPresentation.newDrink` and `NewDrinkBrandPolicy` as Quick Log widgets.
Open Smart Shelf reuses `AppRoute.smartShelf(UUID)` and the route introduced for Fridge pins.
Current preferences and definitions are resolved by those existing destinations at execution.

## Entity projection and privacy

Entity queries read a disposable app-private JSON projection at
`Application Support/Sipped/AppShortcuts/catalog-v1.json`. The app is its only writer. The file is
not a second database, is excluded from Sipped's portable backups, and cannot edit brands or shelves.

The schema contains a version/timestamp, brand ID/name/availability and shelf
ID/name/scope-name/availability. Recipes, queries, result lists, counts, store identifiers,
relationships, drink metadata and media are absent. Scope availability is advisory: the ordinary
shelf destination still owns complete criteria/tag/packaging validation.

The app projects a fresh committed context after successful saves, brand preference changes,
managed imports and foreground activation. Publication is serialized on MainActor and replaces
the complete file atomically. Unchanged metadata is refreshed at most hourly. A failed publication
preserves the previous file and retries on the next event.

Suggestions accept only a supported, structurally valid snapshot no older than 24 hours (with a
five-minute future-clock allowance), and include enabled brands/compatible scopes only. A stale,
missing, corrupt or future snapshot yields no shelf suggestions and only All Enabled for brands.
Previously configured IDs still resolve as explicit unavailable placeholders, preserving the
handoff for app-side recovery. Open Sipped to refresh discovery metadata. A stale display name
never controls execution.

The widget extension continues to read only its existing App Group snapshot. It does not import
these intents, open/migrate SwiftData/CloudKit, or acquire a new store or entitlement.

Titles, descriptions, entity prompts and recovery strings use localized resources. Siri phrases
use `AppShortcuts.xcstrings`; the current source localization is English, matching the app's existing
localization support.

## References and verification

- [Apple: App Intents foreground/background modes](https://developer.apple.com/documentation/appintents/appintent/supportedmodes)
- [Apple: Entity queries](https://developer.apple.com/documentation/appintents/entityquery)
- [Apple: App Shortcuts provider](https://developer.apple.com/documentation/appintents/appshortcutsprovider)
- [Apple: App Shortcuts system surfaces and phrases](https://developer.apple.com/videos/play/wwdc2025/244/)
- [Apple: Localizing App Shortcut phrases](https://developer.apple.com/forums/thread/803490)
- [Local implementation verification](APP_SHORTCUTS_VERIFICATION.md)

System metadata, Shortcuts discovery, app routing, spoken Siri/VoiceOver, Spotlight behavior and
physical Action-button presses are separate verification boundaries. See the local record for
exact commands, inspected screenshots, results and unverified surfaces.
