# iOS Home Screen widgets

Sipped provides three configurable iOS and iPadOS Home Screen widgets. Each instance can use the
explicit **All Enabled** scope or one enabled user-created brand. The brand option is persisted by
its stable `BrandID`; names are display metadata and are never used to infer identity.

## Widget catalogue

| Widget | Families | Content | Tap destination |
| --- | --- | --- | --- |
| **Quick Log** | Small, medium | Configured scope and an affordance for logging | Existing new-drink form |
| **Total Logged** | Small, medium | All-time logged count; medium also shows this month and the most recent drink | Matching Timeline scope |
| **Sipped Overview** | Medium, large | Tracked, logged, favourites, average rating, this month, and recent activity | Matching Stats scope |

Quick Log is intentionally not a one-tap mutation. Tapping it opens `CanFormView`; cancelling
creates nothing, and the ordinary Save action remains the only point at which a drink is inserted.
A brand-scoped widget fixes that form to its configured stable brand. **All Enabled** chooses the
first eligible brand in saved logical order and exposes the existing in-form brand picker.

## Statistics semantics

Widget metrics follow the same rules as Sipped Stats:

- **Tracked** and **Favourites** include every record in the configured enabled scope.
- **Logged**, **This month**, recent activity, and average rating include records whose status is
  `CanStatus.drank`.
- Average rating excludes unrated values (`rating <= 0`).
- **This month** uses the user's current calendar and half-open month boundaries.
- **All Enabled** excludes disabled brands. A valid snapshot with no records displays a confirmed
  zero; missing or untrusted data never masquerades as zero.

## Data and process boundary

The widget extension does not open Sipped's SwiftData or CloudKit store. The main app projects only
the required scalar values into the versioned `SippedWidgetSnapshot` JSON document in the
`group.Kai.Sipped` App Group container. Photos, notes, tags, CloudKit credentials, and persistent
store files are not copied.

The app writes `sipped-widget-snapshot-v1.json` atomically after:

- a successful authoritative `ModelContext.saveWithRollback()` transaction;
- a successful managed CloudKit import;
- a brand, scope, or theme preference change; or
- foreground activation, which also refreshes the snapshot age.

A fresh `ModelContext` refetches the committed store before projection. Failed or rolled-back form
edits therefore cannot enter the widget snapshot. WidgetKit timelines reload only after the atomic
write completes and also reevaluate hourly for month rollover and staleness.

## Safe states

The shared resolver treats the following states explicitly:

- **No enabled brands** — guides the user to add or enable a brand.
- **Configured brand unavailable** — preserves the widget configuration but asks for another
  enabled brand after deletion or disablement.
- **Snapshot missing, corrupt, or from a newer unsupported version** — asks the user to open Sipped
  to set up or refresh; it does not show invented totals.
- **Snapshot older than seven days** — labels the data stale and asks for a refresh.
- **Month rollover** — retains proven all-time values but resets the new current-month count to zero
  until the app writes a current snapshot.

The views use system widget backgrounds, dynamic type, VoiceOver labels and hints, the resolved
Sipped accent, and WidgetKit accent groups so full-colour, tinted, and accented appearances remain
legible.

## Deep-link contract

Widgets use the existing `sipped://v1` codec and consume-once `AppRouteInbox` pipeline:

- `sipped://v1/global/new-drink`
- `sipped://v1/brand/<brand-id>/new-drink`
- existing global/brand `log` routes for Timeline
- existing global/brand `stats` routes for Stats

`new-drink` decodes to an `AppPresentation.newDrink` event over an empty Home route. The central
validator rechecks brand existence and enablement when the app receives the URL, so a stale widget
cannot bypass current preferences. The presentation is deliberately excluded from saved navigation
snapshots.

App Shortcuts reuse this same new-drink presentation and `NewDrinkBrandPolicy`, adding optional
brand selection alongside Scan a Barcode and Open Smart Shelf. Their intent code and disposable
entity projection live only in the main app; the widget extension's read-only snapshot and store
boundary are unchanged. See [App Shortcuts](APP_SHORTCUTS.md).

## Provisioning and verification

The iOS app and `SippedWidgets` extension both require the `group.Kai.Sipped` App Group. The iOS app
uses `SippediOS.entitlements`; macOS and visionOS retain their existing entitlement files and store
layouts. Automatic signing must register the App Group for both bundle identifiers before physical
device installation.

Verify changes locally with isolated DerivedData:

1. Run the Sipped unit tests on macOS.
2. Build the combined app and widget extension for generic iOS and macOS.
3. Install and launch on an iPhone 17 Pro Max simulator, add each supported family, and check empty,
   populated, disabled-brand, light/dark, tinted, accented, and large-text states.
4. Install and launch the signed app on a physical iPhone, add each widget, and confirm its tap route
   while offline as well as after editing a drink.

Never trigger GitHub-hosted Actions for this verification.
