# Brand-aware Routing

Issue #51 gives saved destinations, internal URLs and achievement notifications one authoritative
navigation contract. An `AppNavigationRequest` contains a stable `AppTab`, an explicit
`BrandScope` and a lightweight `[AppRoute]` path. It never contains a SwiftData model, display name
or synthetic “all brands” identifier.

## Versioned internal URLs

Sipped registers the `sipped` custom scheme and accepts version 1 routes under the `v1` host. Core
forms are:

| Destination | URL form |
| --- | --- |
| Fridge Home | `sipped://v1/global/home` |
| New drink / barcode scanner | `sipped://v1/global/new-drink`, `/scan-barcode` |
| Global Log, Random or Stats | `sipped://v1/global/log`, `/random`, `/stats` |
| Search all enabled collections | `sipped://v1/global/search` |
| Exact Smart Shelf | `sipped://v1/global/smart-shelf/<shelfUUID>` |
| Global Settings | `sipped://v1/global/settings` |
| Achievement overview | `sipped://v1/global/achievements` |
| Exact global achievement | `sipped://v1/global/achievement/<achievementID>` |
| Brands or notification settings | `sipped://v1/settings/brands`, `/notifications` |
| Brand collection | `sipped://v1/brand/<brandID>/collection` |
| Brand wishlist | `sipped://v1/brand/<brandID>/wishlist` |
| Exact tracked drink | `sipped://v1/brand/<brandID>/drink/<backupID>` |
| Exact catalogue definition | `sipped://v1/brand/<brandID>/catalogue/<drinkID>` |
| Brand Log, Random or Stats | `sipped://v1/brand/<brandID>/log`, `/random`, `/stats` |
| Brand achievements | `sipped://v1/brand/<brandID>/achievements` |
| Exact brand achievement | `sipped://v1/brand/<brandID>/achievement/<achievementID>` |
| Expeditions or exact pack | `sipped://v1/brand/<brandID>/expeditions`, `/expedition/<instanceID>` |
| Missing-data category | `sipped://v1/brand/<brandID>/missing-data/<categoryID>` |

Missing-data routes are also checked against the selected brand's live feature settings. In
particular, a `story` category is unavailable while that brand has Stories disabled.

The codec round-trips every supported canonical form. It rejects the wrong scheme or version,
queries, fragments, credentials, ports, missing or extra path components, encoded slash or
backslash separators, malformed UUIDs and unsupported destinations. Parsing preserves a
structurally valid unknown brand slug exactly; registry support is a later validation decision and
never causes Monster inference. When the remainder of a current-version brand route is unsupported,
the codec retains a strictly proven `/brand/<brandID>` prefix so recovery can still offer that
brand's collection. It does not recover brand context from malformed, encoded or older-version
paths.

`sipped://v1/global/search` opens the searchable all-enabled collection surface. Issue #52 preserves
that public route while its cancellable, versioned per-brand index returns exact stable drink routes;
equal names and conflicting barcodes never change destination identity.

The Smart Shelf route carries only the immutable shelf UUID, with neutral All Enabled routing
context. The destination resolves the current managed definition and its own saved scope, search,
filters and order. Missing or delayed definitions remain visibly unavailable and can hydrate in
place. Unsupported recipes and missing references use the existing shelf review flow, never an
unrestricted collection. Deletion tombstones remain authoritative. A new invocation reloads the
latest definition even if the same shelf route is already open; ordinary detail/back navigation
preserves an unsaved working variation. Fridge pins use this same route, which is reusable by
App Shortcuts without publishing collection content. See
[Rolling dates and Fridge pins](ROLLING_PINNED_SMART_SHELVES.md).

## Central validation and recovery

`AppRouteValidator` applies current registry, preference and data-store state after structural
parsing. It distinguishes:

- enabled brands, including enabled brands hidden from the fridge;
- disabled known brands;
- unknown brands;
- missing stable entity identity;
- ambiguous identity, including duplicate `(BrandID, backupID)` records;
- unsupported tab, scope, achievement definition or brand capability; and
- malformed or unsupported URL versions.

A disabled brand is not enabled merely by following a route. The recovery sheet preserves the
original request and offers **Enable and Open**, **Return to Home** and **Manage Brands**. Missing or
ambiguous brand entities offer the selected brand’s collection without choosing a same-named
record. Unknown identities remain textual and neutral. Hidden enabled brands open normally.

Saved **Last Destination** snapshots pass through the same validator. Startup uses the safe
fallback directly, while an active URL or notification presents the reason-specific recovery UI.
Only identities with exactly one matching record or expedition pack are accepted.

## Cold launch and consume-once delivery

`AppRouteInbox` is process-owned and exists above `LaunchLoadingView`. The app’s `.onOpenURL`
handler and the notification delegate can therefore enqueue while migration, store opening or
warm-up work is still running. URLs are targeted to the scene that received them; notification
responses target the currently focused active scene. A scene that becomes inactive releases its
claim, and unregistering a scene safely makes its unopened URL available to another scene.

`RootView` first restores ordinary startup state, then validates and acknowledges its own FIFO items
one at a time. Every delivery uses an opaque claim token, so an expired task cannot acknowledge a
newer retry of the same envelope. View reconstruction cannot erase an unacknowledged item, and a
slow or inactive scene never blocks an eligible request for another scene.

App Shortcuts enqueue the same value requests with a fresh invocation UUID. Duplicate deliveries
of that UUID are ignored for the process lifetime, while a new execution of the same configured
shortcut remains a new event. Shortcuts wait for existing scene-local sheets and defer modal
presentation until the launch cover ends, preserving unsaved editors and FIFO order. The scanner presentation
uses an empty All Enabled Home stack; Log shares the widget's validated new-drink presentation,
and shelves use the stable shelf route above. See [App Shortcuts](APP_SHORTCUTS.md) for the entity
projection, staleness, scene selection, camera gates and platform contract.

Applying a request changes only the selected tab’s router. The other four router paths remain
untouched, and a route to the already selected tab does not trigger the user-facing reselect/pop
behaviour. Rapid routes are processed deterministically in arrival order within their target scene.

## Achievement notifications

Current notification payloads contain route version, destination, scope, optional brand and exact
achievement definition identity. Structural payload decoding preserves an unknown brand; the
central validator decides whether its capability and definition scope are supported. Valid current
payloads open and focus the exact `AchievementInstanceID`. Legacy unscoped payloads open the
all-enabled achievement overview without inventing brand provenance.

The former transient `achievementNotificationTapped` process event is removed. The notification
delegate now writes directly to the same inbox used by URLs, so a cold response cannot arrive
before `RootView` subscribes.

## Verification hooks

Unit coverage exercises URL round trips and rejection, unknown raw identity, hidden and disabled
brands, missing and duplicate IDs, achievement scope validation, notification compatibility,
scene targeting, focus transfer, stale claims and consume-once application. Debug UI automation may
set `SIPPED_UI_TESTING=1` and
`SIPPED_TEST_ROUTE_URL=<url>`; the app still uses the production parser, validator and inbox while
avoiding the simulator’s system-owned first-use “Open in Sipped?” confirmation.

The iPhone 17 Pro Max simulator verifies cold global routes, exact UUID-backed user-brand focus and
the disabled-brand recovery presentation. The custom scheme remains internal; universal
links, widgets and App Intents are intentionally outside issue #51. The isolated UI-test target and
fixture-store matrix remain the explicit issue #54 release gate.
