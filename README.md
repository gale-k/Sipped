# Sipped

Sipped includes Context Insights on the Stats page, summarising the moods, occasions, ratings, and same-log pairings behind consumed drinks. See [Context Insights](docs/CONTEXT_INSIGHTS.md) for calculation and backup details.

A personal energy drink tracker for iOS, iPadOS, and macOS. Sipped is brand-neutral: new users
create their own local brands, while existing installations keep every migrated brand and drink
under the same stable identifiers.

On iPhone and iPad, configurable **Quick Log**, **Total Logged**, and **Sipped Overview** Home
Screen widgets provide scoped logging and Stats access without opening or migrating the app's data
store from the extension. See [iOS Home Screen widgets](docs/IOS_WIDGETS.md) for configuration,
metric, App Group, routing, stale-data, accessibility, and verification contracts.

Card-oriented screens share one responsive 680-point content lane across iPhone, iPad, and macOS.
See [Primary Content Layout](docs/PRIMARY_CONTENT_LAYOUT.md) before adding or resizing a page.

Transition changes are protected by an opt-in frame-based regression harness that distinguishes
app action dispatch, committed material frames, system motion completion, semantic readiness,
async work, decoration and display-link stalls across representative tabs, pushes, pops, sheets and
the photo viewer. See the [Transition Performance Harness](docs/TRANSITION_PERFORMANCE_HARNESS.md)
for the fixture, phase schema, robust distribution gates, CI job and artefact lifecycle.
The [Realistic Performance Validation](docs/REALISTIC_PERFORMANCE_VALIDATION.md) extends those
boundaries to seeded 1/100/1,000/5,000-record datasets, optimised Release builds, compact and
accessibility configurations, image memory, backup restore and Expedition scaling.

The post-verification runtime refactor isolates broad SwiftData observation from the three-tab shell,
moves photo and thumbnail bitmap work off the main actor, and shortens artificial launch waits
without changing features or storage semantics. See
[Multi-brand Runtime Refactor](docs/MULTI_BRAND_RUNTIME_REFACTOR.md) for its boundaries, exclusions
and before/after evidence.

Sipped now has an explicit existing-user iCloud adoption workflow for iPhone and macOS. It preserves
the V3 source and a verified current v13 ZIP, builds and verifies a separate local V4 copy, asks
which device may perform the one initial private-cloud seed, and holds a second device’s independent
local data for resumable review. A complete cached replica remains readable offline, while a
confirmed sign-out or account change restores the preserved local content and portable settings.
An offline first launch retries private-cloud discovery when connectivity returns, and any local
edits made meanwhile receive a fresh verified v13 archive before cloud cutover. Managed
setup/import/export evidence is journalled locally so an interrupted adoption can resume its exact
checkpoint without guessing.
Successful managed imports now run deterministic V4 reconciliation, and can forms detect revisions
that changed while editing. Non-overlapping fields merge automatically; overlapping fields offer a
review with **Keep Mine** or **Use Remote**. Remote deletion wins, with an explicit option to
recreate the draft under a new sync identity. See
[iCloud remote-change reconciliation and edit conflicts](docs/ICLOUD_SYNC_RECONCILIATION.md).
CloudKit is synchronisation rather than backup. The private Development schema has been inspected
and its schema-only export retained in the repository. Production promotion and internal TestFlight
verification are tracked in [#154](https://github.com/gale-k/Sipped/issues/154) and remain explicitly
approval-gated operations. Offline, account-change, quota/storage, reinstall and cross-device
backup/restore evidence is tracked separately in
[#171](https://github.com/gale-k/Sipped/issues/171); public release remains gated by #171 while it is
open. See
[Existing-user iCloud adoption and rollback](docs/ICLOUD_SYNC_ADOPTION.md),
[Portable and device-local preference storage](docs/ICLOUD_SYNC_PREFERENCE_STORAGE.md) and the
[iCloud sync data contract](docs/ICLOUD_SYNC_DATA_CONTRACT.md), plus
[iCloud sync release verification](docs/ICLOUD_SYNC_RELEASE_VERIFICATION.md).

Manual ZIP backup remains available with iCloud Sync. Version 19 round-trips Saved Smart Shelves, immutable sync
identities, packaging-variant graphs, ordered photo galleries and private voice notes, exports only portable preferences, previews merge or scope replacement, and requires a
verified local recovery ZIP plus a second confirmation before destructive replacement. See
[iCloud-aware backup, import and restore](docs/ICLOUD_SYNC_BACKUP_RESTORE.md).
Consumed drink logs can also carry one [private voice note](docs/PRIVATE_VOICE_NOTES.md) with
five-minute recording, playback, scrubbing, conflict-safe sync and v18 backup support.

The iPhone/macOS target now declares the shared `iCloud.Kai.Sipped` capability and a separately
named private SwiftData configuration. The live runtime reaches additive V10 only after a non-destructive,
hash-verified V3-to-V4 copy; tests, previews, fixtures, migrations, recovery and visionOS remain
explicitly local. V5 adds drink-family, packaging-variant and assignment entities without changing
physical records; V6 adds the family's shared taste profile, and V7 adds opt-in shared Can Stories
plus durable family/variant deletion tombstones. V8 adds independently syncable ordered photo
attachments while retaining the established primary-photo cache. V9 adds one externally stored,
tombstone-capable private voice-note attachment per physical drink. V10 adds independently
synchronised Smart Shelf mutation records.
iPad also selects an explicit local store. See
[iCloud and CloudKit setup](docs/ICLOUD_SYNC_SETUP.md).

## Features

### Apple Health caffeine

- Opt in on iPhone, then review a saved Drank drink's total caffeine, source and consumption date/time.
- Select several cans in **Mass Edit → Log caffeine to Apple Health**, review each amount/time, and export together.
- Optionally enable **Automatically log new Drank cans** in Apple Health Settings; the new-can form shows the amount/time and a per-can opt-out before Save.
- Correct its existing Health entry, retry an interrupted operation, or explicitly remove the entry.
- Keep normal logging independent of Health permissions; enabling the feature never exports history.
- Manage reviewed entries from Settings even after their Sipped drink is deleted.

See [Apple Health caffeine logging](docs/APPLE_HEALTH_CAFFEINE.md) for permissions, estimate and zero
semantics, identity, recovery, restore/multiple-device behaviour, and the physical verification checklist.

### Brand & Fridge
- Open one dedicated **Brand & Fridge** Settings page for brand management, one fridge
  presentation choice and fridge organisation
- Create any number of brands with a required Unicode name and optional colour, symbol, emoji,
  description, enabled state, and default fridge appearance
- Rename, enable, disable, and restyle brands without changing their stable identifiers
- Delete an empty brand, move all associated records to another brand, or explicitly confirm
  deletion of the brand and its associated data; Sipped never silently deletes drink records
- Choose fridge visibility and a preferred theme for each brand
- Open **Manage Brands** as a dedicated child page, while each brand’s settings still expand
  within its themed card using the selected light or dark Sipped palette
- Choose **Always Fridge**, **Last Brand**, or **Last Destination** from a separate top-level
  **Startup** group that keeps the existing saved launch preference
- Stage every brand edit until **Save Changes**, with preservation warnings before disabling
  data-bearing brands and **Cancel Changes** available inline
- Keep unknown or temporarily unavailable brand preferences intact across app versions
- Open the glass-front **Fridge** to see enabled, visible brands in saved order
- Choose exactly one of **List**, **Legacy**, **Stylised Brands**, or **Mini Fridge** in Brand &
  Fridge; List replaces the visual fridge rather than combining with one of its styles
- The display styles provide lit glass cabinets, upright cans, wire shelves, colour fallback and
  intentional empty spaces
- Use **Stylised Brands** for one cabinet per brand, or **Mini Fridge** for one shared cabinet whose
  shelf stock is based on how many drinks have been finished from each visible brand
- Use the three root tabs—**Fridge**, **Stats**, and **Settings**—while opening Log and Random as
  complete Fridge-owned flows from their labelled quick actions
- Switch brands from Fridge, Log, Random, or Stats with a compact searchable control; hidden enabled
  brands remain available and **All Enabled Brands** is an explicit scope rather than a fake brand
- Preserve an independent typed navigation history for each root or presented surface and choose **Always Fridge**,
  **Last Brand**, or **Last Destination** startup behaviour
- Open versioned `sipped://v1` routes and exact achievement notifications through one cold-launch
  safe queue, with explicit recovery for disabled, unknown, missing or ambiguous destinations
- Customise the selected List, Legacy, Stylised Brands or Mini Fridge layout with matching controls,
  drag, keyboard and VoiceOver actions, plus Done/Cancel staging
- Hide and re-add enabled brands without disabling them, and restore a collision-free default layout

New installations contain no predefined real-world brands. **Add Brand** lives on the Manage Brands
page under Brand & Fridge, and the empty fridge guides people there without exposing a second
management control. Existing
two-brand preference files are upgraded in place by copying their display metadata into ordinary
editable brand records. See
[User-created brands](docs/USER_CREATED_BRANDS.md) and
[Brand & Fridge Settings](docs/BRANDS_AND_FRIDGE_SETTINGS.md) for identity, migration, deletion,
backup, and data-preservation guarantees. See [Fridge Home](docs/FRIDGE_HOME.md) for rendering, navigation,
accessibility and performance boundaries, and [Fridge Editing](docs/FRIDGE_EDITING.md) for layout
persistence, staged commits and recovery behaviour. See
[Brand-aware Navigation](docs/BRAND_NAVIGATION.md) for stable routes, scope switching, startup
validation and fallback rules, and [Brand-aware Routing](docs/BRAND_ROUTING.md) for URLs,
notifications, consume-once delivery and recovery states.
The [Simplified Main Tabs](docs/SIMPLIFIED_MAIN_TABS.md) note documents the three-tab shell,
Fridge-owned feature sheets, and compatibility behaviour for old state and deep links.

### iOS Home Screen widgets

- Configure each widget for explicit **All Enabled** scope or one stable enabled brand identity.
- Open the existing new-drink form from **Quick Log**, with no record created until Save.
- Show confirmed all-time/current-month totals in **Total Logged** and headline Stats metrics in
  **Sipped Overview**, with distinct zero, missing, stale, and unavailable-brand states.
- Share only an atomic versioned scalar snapshot through `group.Kai.Sipped`; the extension never
  opens the SwiftData/CloudKit store or depends on a network request.
- Follow Sipped theme accents, Dynamic Type, VoiceOver, and system full-colour, tinted, and accented
  widget rendering.

See [iOS Home Screen widgets](docs/IOS_WIDGETS.md) for the complete data and route contract.

### Collection
- Save named **Smart Shelves** with reusable search, filters, ordering and brand scope; reopen,
  update, revert, rename and organise them without changing any drinks. Definitions use private
  managed storage and v19 backups. See [Saved Smart Shelves](docs/SAVED_SMART_SHELVES.md).
- Choose **Today**, **This month** or **Last 30 days** for a shelf that follows the local calendar,
  and pin up to six shelves to every Fridge presentation with independent ordering. See
  [Rolling dates and Fridge pins](docs/ROLLING_PINNED_SMART_SHELVES.md).
- Use **Scan a Barcode**, **Log a Drink** and **Open Smart Shelf** from Shortcuts, including the
  Action button on supported iPhones. Actions open the existing review and Save workflows. See
  [App Shortcuts](docs/APP_SHORTCUTS.md).
- Track cans across three statuses: **Drank**, **Bought**, and **Wishlist**
- Hide wishlist-specific controls, filters, labels, summaries, statistics, achievements and
  expedition states from **Settings → Appearance** without deleting or rewriting wishlist records
- Search, filter, and sort by status, buy-again decision, edition, flavour, rating, date, and favourites
- Bulk select and mass-edit multiple cans at once
- Create any personal brand, including a familiar real-world name, without generating drinks or expeditions
- Use the same searchable **Collection** and Pokédex-style **Shelf** layouts for every saved brand
- Open every tracked drink in one full detail layout with photos, ratings and personal data
- Group explicitly selected same-brand physical records into stable drink families and label,
  order, archive, move or safely delete their packaging variants while sharing the underlying
  name, aliases, overall/taste ratings and flavour tags across every linked package, with an
  optional shared Can Story that can be switched back to package-specific copies without data loss
- Show variant labels on Collection/Shelf cards, filter by presence or exact variant, and keep
  **Not specified** as a valid state with packaging totals separate from tracked/Drank totals
- Open **All Enabled Brands** to combine fridge-hidden enabled brands while keeping duplicate names distinct
- See tracked and Drank record totals for every brand

See [Brand-scoped Collections](docs/BRAND_COLLECTIONS.md) for record identity, filtering and route
behaviour, and [Optional Wishlist Features](docs/OPTIONAL_WISHLIST_FEATURES.md) for the shared
visibility policy and data-preservation contract. See [Packaging variants](docs/PACKAGING_VARIANTS.md)
for stable family identity, linking, archive/deletion, CloudKit and backup rules.

### Appearance
- Open a dedicated Appearance page from Settings for theme, app appearance, can-header, collection,
  image-tint and app-icon controls
- Reset individual appearance groups without disturbing unrelated preferences, or confirm one full
  appearance reset
- Optionally choose **Random Appearance Each Day** for one compatible daily theme, can-header and
  Collection layout bundle
- Shuffle the current day on demand while retaining every manual choice underneath for instant
  restoration when daily mode is disabled
- Reuse the same bundle throughout a local calendar day and safely regenerate retired saved options
- Choose one of twelve reusable can designs independently for every brand, pair it with adaptive
  monochrome or the active theme accent, and preview the same Red Bull-sized artwork used throughout
  every visual fridge layout; favourited fridge cans use a filled heart instead of their status badge

See [Daily Random Appearance](docs/DAILY_RANDOM_APPEARANCE.md) for lifecycle, accessibility,
persistence, backup and manual-preference guarantees, and [Display Fridges](docs/DISPLAY_FRIDGE.md)
for the optional per-brand and shared stocked-cabinet presentations. See
[Reusable Can Designs](docs/CAN_DESIGNS.md) for preset identity, migration, rendering, and backup
guarantees.

### Settings organisation
- Manage brand-scoped Edition and Flavour tags, global Special tags, and reusable Context presets
  from the dedicated **Tags** section
- Keep add/edit drink forms selection-only for moods and occasions so global context vocabulary is
  changed exclusively in Settings
- Open **Defaults**, choose a brand explicitly, then edit that brand's starter price and size or
  its own Edition nutrition and completion totals

See [Tags and Defaults settings](docs/SETTINGS_TAGS_AND_DEFAULTS.md) for identity, historical-value,
backup, and fallback guarantees.

### Search
- Search within any saved brand or **All Enabled Brands** without merging equal names
- Match names, aliases, local notes/stories, packaging labels/notes, tags, sizes and
  verified/manual barcodes on device
- Rank exact barcodes, canonical names and aliases above conservative prefix or text matches
- Match validated UPC-A, EAN-13 and zero-padded GTIN-14 representations while preserving
  packaging identifiers and keeping unlabelled eight-digit codes exact-only
- Keep hidden enabled brands searchable while excluding disabled brands from ordinary results
- Show every branded owner of a conflicting barcode and never guess a destination
- Reuse the existing Collection/Shelf layouts and stable typed drink routes for every result

Search indexes are versioned, cancellable, partitioned by brand and memory-only so private text is
not persisted to a second cache. See [Brand-aware Search](docs/BRAND_SEARCH.md) for ranking,
normalisation, privacy, filter reconciliation and performance guarantees.

### Barcode scanning

The [Barcode scanning workflow](docs/BARCODE_SCANNING.md) supports saved-drink lookup,
reviewed new-drink drafts and barcode attachment. Fridge’s **Barcode** action supports offline exact
saved-drink lookup, explicit match selection, **Add another**, and associations reviewed in the normal
editor. Supported iPhones can **Scan with camera**, review the captured digits, and pass them to
that same lookup. See [Saved barcode lookup](docs/SAVED_BARCODE_LOOKUP.md) and
[Native barcode capture](docs/BARCODE_CAMERA.md). After a local miss, **Look up online** explicitly
requests detached [Open Food Facts suggestions](docs/OPEN_FOOD_FACTS_LOOKUP.md), with attribution
and separate offline/service recovery. **Review suggested drink** prepares an editable draft after
you choose a saved brand and confirm any single-can size. **Scan or enter a barcode** in the drink
editor reviews selected facts while retaining your other edits. See [Reviewed barcode drafts](docs/BARCODE_DRINK_DRAFTS.md);
[Reviewed barcode nutrition](docs/BARCODE_NUTRITION.md) converts explicit units and serving volumes
for a confirmed single-can size, displays proposed rounding, and keeps provider information separate
from Edition defaults and missing values. Each amount requires acceptance before ordinary Save.
Accepted facts reuse existing storage and backup fields; see
[Barcode persistence, sync and backup](docs/BARCODE_PERSISTENCE.md) for identity, restore and
concurrent-edit behavior.

The [verification summary](docs/BARCODE_SCANNING.md#verification-evidence-and-remaining-limits)
distinguishes local automated checks, physical build/install/launch, and the small real-can trial.
Spoken VoiceOver, two barcodes together and live two-device iCloud convergence remain unverified.

### Logging
Per-can fields include:
- Overall star rating + four vibe ratings: **Taste**, **Can Design**, **Chaos Level**, **Emotional Attachment**
- Optionally expand **Help me rate this** for deterministic, category-aware questions that never
  change the selected star values or become part of the saved record
- Buy-again decision (Yes / No / Unsure)
- Photo, notes, per-can printed-story choice, standard or custom can size, custom price, caffeine,
  taurine, sugar, and drink temperature
- Date added, bought, and drank
- Edition, flavour, and special tags; optional occasion and mood context

Logging is brand-scoped across History, Ratings, Wishlist, Bought, Favourites and Recent views.
Combined rows identify their brand textually, monthly reports consume the same exact scope, and
successful user changes enter a local versioned activity ledger only after persistence succeeds.
Adding a drink creates one explicitly branded record on Save; cancellation creates nothing.
See [Brand-scoped Personal Tracking](docs/BRAND_TRACKING.md) for identity, safe totals, activity,
tag taxonomy and restore-conflict rules. See
[Contextual rating prompts](docs/CONTEXTUAL_RATING_PROMPTS.md) for prompt selection, accessibility,
localisation and persistence boundaries.

### Stats
- Switch between a selected brand, **All Enabled Brands**, and an explicit historical
  **All Brands Including Disabled** scope
- Summary cards: counts by status, unique tags, total caffeine/taurine/sugar and brand comparisons
- Preserve equal drink names as separate brand records and identify combined results with text
- Show tracked and Drank totals for every brand
- Rating histograms, flavour breakdowns, and rating-per-flavour charts
- Drinking calendar, growth timeline, monthly reports, and a Year in Review
- Edition completion tracking
- Head-to-head drink comparison
- Reorder or hide the four Stats insight groups from **Settings → Stats Layout**, with a one-tap
  reset to the default presentation
- A private, on-device **Taste DNA** child page with explainable higher/lower associations across
  brands, tags, serving metadata and saved context
- A private **Rating Calibration** child page describing distribution, typical range, rated
  coverage, equal-count scoring shifts, scale precision, and separate Buy Again/Favourite patterns
- A private **Taste Evolution** timeline that separates rating shifts from changes in what was
  logged, with adaptive periods, cached date ranges and exact-record comparisons
- **Silly Stats** page with vibe rating charts, scatter plots, and silly awards

See [Brand-scoped Statistics](docs/BRAND_STATISTICS.md) for scope, record, cache, time-range and
disabled-brand rules, [Taste DNA](docs/TASTE_DNA.md) for eligibility, evidence and provenance, and
[Rating Calibration](docs/RATING_CALIBRATION.md) for distribution, cohort, intent, privacy and
verification contracts, and [Taste Evolution](docs/TASTE_EVOLUTION.md) for date, period,
composition-change, privacy and performance contracts.

Unrated Wishlist records, catalogue drinks and active Expedition items can show a private
**Predicted for you** estimate once the user has enough matching rated history. Predictions are
half-star, bounded and visibly separate from saved ratings, with a confidence range, reasons and
links to the exact contributing drinks. See [Personal rating predictions](docs/RATING_PREDICTIONS.md)
for eligibility, validation, privacy and performance contracts.

### Achievements
- Lifetime-global badges for ratings, habits, nutrition, stories and tracking behaviour
- Independently unlockable collection and tag milestones for each saved user-created brand
- Monster-specific edition achievements where only legacy Monster semantics are proven
- Exact brand-scoped notification identities, with disable/re-enable and restore suppression safety

See [Brand-scoped Achievements](docs/BRAND_ACHIEVEMENTS.md) for definition scopes, identity,
migration, notification and disabled-brand rules.

### Backup & Restore
- Export a complete app, one brand, or preferences-only ZIP backup
- Preview every restore; exact matches skip automatically and changed stable IDs can be skipped or replaced
- Restore summary shows added / replaced / skipped counts
- Preserve images, expeditions, themes, fridge preferences and scoped notification history while leaving local-only records untouched
- Keep disabled and unknown-brand data stored without silently enabling it
- Restore explicitly scoped Sipped v16 ZIP backups, while retained v13–v15 archives remain readable;
  v13 remains merge-only, and raw JSON and versions 1–12 are intentionally unsupported
- Backup v16 preserves immutable sync identity and mutation metadata as well as stable brand,
  imported-definition and packaging-family identity, aliases, manual barcodes, scoped tags,
  expedition metadata, variant definitions and exact physical-record assignments
- Per-device app icons, system permissions and recent activity are intentionally excluded

See [JSON formats](docs/JSON_FORMATS.md) for the complete format inventory and
[Multi-brand backups](docs/MULTI_BRAND_BACKUPS.md) for the ZIP, scope, field, conflict, and
restore contracts. The retired Collection Import implementation is preserved on
`archive/import-collection`; see [Collection Import archive](docs/COLLECTION_IMPORT_ARCHIVE.md).

Sipped protects the original local collection with a verified v12 safety archive before its
versioned multi-brand schema migration. See [Multi-brand data migration](docs/MULTI_BRAND_MIGRATION.md)
for the evidence rules, interruption recovery, backup boundary, and device safety procedure.

### Expedition Packs
- Import offline country, region, seasonal, limited-edition, discontinued, or custom JSON checklists
- Compare every item with the global collection as **Found**, **Wishlisted**, or **Missing**
- Manage automatic and manual `globalDrinkKey` links without creating duplicate drinks
- Activate one pack per brand to show independent progress on each brand's Collection screen
- Optionally choose a recognised imported country or region as your **Home Base** for local, regional, or away expedition wording

New expedition JSON uses `schemaVersion: 2`, an explicit stable `brandID`, and a strict
`YYYY-MM-DD` update date. Version 1 remains importable only when structured keys prove legacy
Monster identity; display names never infer a brand. See the authoritative
[Expedition Pack Format](docs/EXPEDITION_PACK_FORMAT.md) for every field, validation rule, schema,
examples, and v1 compatibility, and [Brand-scoped Expeditions](docs/BRAND_EXPEDITIONS.md) for app
behaviour.

Home Base is stored locally and defaults to **Not Set**. It never uses device location or rewrites collection and expedition data. See [Home Base Expeditions](docs/HOME_BASE_EXPEDITIONS.md) for identity, compatibility, and matching details.

### Other
- Random drink picker
- Similar drink recommendations based on shared tags
- Shareable drink summary cards
- Customisable edition nutrition values and completion totals
- Ten accessible base themes with stable global/per-brand modes, live semantic previews, appearance
  modes, image tinting, and grid or shelf collection layouts
- Nine Sipped-owned app icons in a balanced 3x3 picker, saved per device with confirmed iOS Home Screen changes and
  launch-restored temporary Dock images on macOS

Theme IDs remain compatible with existing installs. Global and all-enabled screens always use the
global theme; concrete brand screens may use that saved brand's preference in **Per Brand** mode,
with deterministic fallbacks for missing, unknown, disabled, or unavailable choices. See
[Brand-aware theme architecture](docs/THEME_ARCHITECTURE.md) for the resolution contract and
[Accessible Base Themes](docs/BASE_THEMES.md) for the wardrobe and accessibility matrix. See
[Alternate App Icons](docs/ALTERNATE_APP_ICONS.md) for icon identity, platform behaviour and
asset-generation contracts.

Can photos use one bounded ImageIO import contract on iPhone and Mac, support up to eight ordered
external-storage attachments per drink for private CloudKit synchronisation, and generate every thumbnail locally. Delayed
assets render non-blocking placeholders with retry, while quota or network export failures retain
the local photo. See [Multiple Photo Galleries](docs/MULTIPLE_PHOTO_GALLERIES.md) and the
[iCloud Photo Asset Contract](docs/ICLOUD_SYNC_PHOTO_ASSETS.md).

See [Data Semantics](docs/DATA_SEMANTICS.md) for the default-value hierarchy and Stats inclusion rules.

## Tech Stack

- **SwiftUI** + **SwiftData** for UI and persistence
- **Swift Charts** for all data visualisations
- Configured build targets: **iOS/iPadOS 26.5+**, **macOS 26.4+**, and **visionOS 26.5+** (when the matching Xcode platform is installed)

## Multi-brand Release Evidence

Issue #54 owns the final migration, regression, platform, accessibility and physical-device gates.
See [Multi-brand Verification](docs/MULTI_BRAND_VERIFICATION.md) for the evidence matrix and
[Multi-brand Performance Evidence](docs/MULTI_BRAND_PERFORMANCE_BASELINE.md) for Release timing and
threshold results. Uninstrumented ETTrace/memory checks are recorded as explicit limitations and
are never presented as measured passes.
