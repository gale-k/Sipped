# Sipped

Sipped includes Context Insights on the Stats page, summarising the moods, occasions, ratings, and same-log pairings behind consumed drinks. See [Context Insights](docs/CONTEXT_INSIGHTS.md) for calculation and backup details.

A personal energy drink tracker for iOS, iPadOS, and macOS. Sipped preserves the full Monster
Energy collection and supports a user-managed Red Bull collection through staged setup, with
stable brand identity, safe data migration, and local brand/fridge preferences.

The post-verification runtime refactor isolates broad SwiftData observation from the five-tab shell,
moves photo and thumbnail bitmap work off the main actor, and shortens artificial launch waits
without changing features or storage semantics. See
[Multi-brand Runtime Refactor](docs/MULTI_BRAND_RUNTIME_REFACTOR.md) for its boundaries, exclusions
and before/after evidence.

## Features

### Brands & Fridge
- Enable supported brands independently without creating or deleting collection records
- Choose fridge visibility, logical order, and a preferred theme for each brand
- Stage every edit until **Done**, with preservation warnings before disabling data-bearing brands
- Keep unknown or temporarily unavailable brand preferences intact across app versions
- Open the glass-front **Home** fridge to see enabled, visible brands in saved order
- Switch to an equivalent textual brand list and use quick actions for Log, Random, or Edit Fridge
- Switch brands from Home, Log, Random, or Stats with a compact searchable control; hidden enabled
  brands remain available and **All Enabled Brands** is an explicit scope rather than a fake brand
- Preserve an independent typed navigation history for each tab and choose **Always Fridge**,
  **Last Brand**, or **Last Destination** startup behaviour
- Open versioned `sipped://v1` routes and exact achievement notifications through one cold-launch
  safe queue, with explicit recovery for disabled, unknown, missing or ambiguous destinations
- Reorder fridge bays by drag, buttons, keyboard or VoiceOver actions, with Done/Cancel staging
- Hide and re-add enabled brands without disabling them, and restore a collision-free default layout

Monster Energy is enabled by default. Red Bull can be enabled through a staged onboarding flow;
its collection starts empty and contains only records the user creates. Enabling it never adds
default or placeholder drinks. See [Brands & Fridge Settings](docs/BRANDS_AND_FRIDGE_SETTINGS.md),
[Red Bull Collection](docs/RED_BULL_COLLECTION.md), and
[Red Bull Onboarding](docs/RED_BULL_ONBOARDING.md) for the local contracts, sources and
data-preservation guarantees. See [Fridge Home](docs/FRIDGE_HOME.md) for rendering, navigation,
accessibility and performance boundaries, and [Fridge Editing](docs/FRIDGE_EDITING.md) for layout
persistence, staged commits and recovery behaviour. See
[Brand-aware Navigation](docs/BRAND_NAVIGATION.md) for stable routes, scope switching, startup
validation and fallback rules, and [Brand-aware Routing](docs/BRAND_ROUTING.md) for URLs,
notifications, consume-once delivery and recovery states.

Sipped also retains a generic definition format for explicitly imported data and future optional
catalogues. It does not make either currently supported brand catalogue-backed. See
[Catalogue Pack Format](docs/CATALOGUE_PACK_FORMAT.md) for identity, validation and user-state
separation.

### Collection
- Track cans across three statuses: **Drank**, **Bought**, and **Wishlist**
- Search, filter, and sort by status, buy-again decision, edition, flavour, rating, date, and favourites
- Bulk select and mass-edit multiple cans at once
- Build a personal Red Bull collection by adding only the drinks you encounter
- Use the same searchable **Collection** and Pokédex-style **Shelf** layouts for every supported brand
- Open **All Enabled Brands** to combine fridge-hidden enabled brands while keeping duplicate names distinct
- See finite tracked and Drank counts for user-managed brands without an invented catalogue denominator

See [Brand-scoped Collections](docs/BRAND_COLLECTIONS.md) for record identity, completion,
filtering and route behaviour.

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

See [Daily Random Appearance](docs/DAILY_RANDOM_APPEARANCE.md) for lifecycle, accessibility,
persistence, backup and manual-preference guarantees.

### Settings organisation
- Manage brand-scoped Edition and Flavour tags, global Special tags, and reusable Context presets
  from the dedicated **Tags** section
- Keep add/edit drink forms selection-only for moods and occasions so global context vocabulary is
  changed exclusively in Settings
- Open **Defaults** for the existing Overall and Edition controls without changing their persisted
  values or per-drink → edition → overall fallback order

See [Tags and Defaults settings](docs/SETTINGS_TAGS_AND_DEFAULTS.md) for identity, historical-value,
backup, and fallback guarantees.

### Search
- Search within Monster Energy, Red Bull, or **All Enabled Brands** without merging equal names
- Match names, aliases, local notes/stories, tags, sizes and verified/manual barcodes on device
- Rank exact barcodes, canonical names and aliases above conservative prefix or text matches
- Keep hidden enabled brands searchable while excluding disabled brands from ordinary results
- Show every branded owner of a conflicting barcode and never guess a destination
- Reuse the existing Collection/Shelf layouts and stable typed drink routes for every result

Search indexes are versioned, cancellable, partitioned by brand and memory-only so private text is
not persisted to a second cache. See [Brand-aware Search](docs/BRAND_SEARCH.md) for ranking,
normalisation, privacy, filter reconciliation and performance guarantees.

### Logging
Per-can fields include:
- Overall star rating + four vibe ratings: **Taste**, **Can Design**, **Chaos Level**, **Emotional Attachment**
- Buy-again decision (Yes / No / Unsure)
- Photo, notes, standard or custom can size, custom price, caffeine, taurine, sugar, and drink temperature
- Date added, bought, and drank
- Edition, flavour, and special tags; optional occasion and mood context

Logging is brand-scoped across History, Ratings, Wishlist, Bought, Favourites and Recent views.
Combined rows identify their brand textually, monthly reports consume the same exact scope, and
successful user changes enter a local versioned activity ledger only after persistence succeeds.
Adding a drink creates one explicitly branded record on Save; cancellation creates nothing.
See [Brand-scoped Personal Tracking](docs/BRAND_TRACKING.md) for identity, safe totals, activity,
tag taxonomy and import-conflict rules.

### Stats
- Switch between a selected brand, **All Enabled Brands**, and an explicit historical
  **All Brands Including Disabled** scope
- Summary cards: counts by status, unique tags, total caffeine/taurine/sugar and brand comparisons
- Preserve equal drink names as separate brand records and identify combined results with text
- Show tracked and Drank totals for user-managed brands without an invented completion percentage
- Rating histograms, flavour breakdowns, and rating-per-flavour charts
- Drinking calendar, growth timeline, monthly reports, and a Year in Review
- Edition completion tracking
- Head-to-head drink comparison
- **Silly Stats** page with vibe rating charts, scatter plots, and silly awards

See [Brand-scoped Statistics](docs/BRAND_STATISTICS.md) for scope, record, cache, time-range,
completion and disabled-brand rules.

### Achievements
- Lifetime-global badges for ratings, habits, nutrition, stories and tracking behaviour
- Independently unlockable collection and tag milestones for each supported brand
- Monster-specific edition achievements where only legacy Monster semantics are proven
- Exact brand-scoped notification identities, with disable/re-enable and import suppression safety

See [Brand-scoped Achievements](docs/BRAND_ACHIEVEMENTS.md) for definition scopes, identity,
migration, notification and disabled-brand rules.

### Import / Export
- Export a complete app, one brand, or preferences-only ZIP backup
- Preview every import; exact matches skip automatically and changed stable IDs can be skipped or replaced
- Import summary shows added / replaced / skipped counts
- Preserve images, expeditions, themes, fridge preferences and scoped notification history while leaving local-only records untouched
- Keep disabled and unknown-brand data stored without silently enabling it
- Backup v13 preserves stable brand/catalogue identity, aliases, manual barcodes, scoped tags, and expedition brand metadata while remaining compatible with structurally proven v1-v12 files
- Per-device app icons, system permissions and recent activity are intentionally excluded

See [Multi-brand backups](docs/MULTI_BRAND_BACKUPS.md) for scope, privacy, conflict and compatibility details.

Sipped protects the original local collection with a verified v12 safety archive before its
versioned multi-brand schema migration. See [Multi-brand data migration](docs/MULTI_BRAND_MIGRATION.md)
for the evidence rules, interruption recovery, backup boundary, and device safety procedure.

### Expedition Packs
- Import offline country, region, seasonal, limited-edition, discontinued, or custom JSON checklists
- Compare every item with the global collection as **Found**, **Wishlisted**, or **Missing**
- Manage automatic and manual `globalDrinkKey` links without creating duplicate drinks
- Activate one pack per brand to show independent progress on each brand's Collection screen
- Optionally choose a recognised imported country or region as your **Home Base** for local, regional, or away expedition wording

New expedition JSON uses `schemaVersion: 2`, an explicit stable `brandID`, an ISO-8601
`YYYY-MM-DD` update date, and the following shape:

```json
{
  "schemaVersion": 2,
  "brandID": "monster-energy",
  "packID": "monster-energy:uk-core-range",
  "packType": "country",
  "title": "United Kingdom Core Range",
  "countryOrRegion": "United Kingdom",
  "lastUpdated": "2026-07-10",
  "sourceNotes": "Checked against current shop listings.",
  "items": [
    {
      "itemID": "ultra-white",
      "globalDrinkKey": "monster-energy:ultra-white",
      "canonicalName": "Ultra White",
      "brand": "Monster Energy",
      "aliases": ["Monster Ultra White"],
      "availability": "Current",
      "rarity": "Common",
      "priority": 5,
      "bestStores": ["Tesco"],
      "notes": ""
    }
  ]
}
```

`countryOrRegion` is required for `country` and `region` packs and optional for `seasonal`, `limitedEdition`, `discontinued`, and `custom` packs.

Version 1 packs remain importable only when every structured key proves legacy Monster identity;
display names never infer a brand. Pack selectors, links, activation and backup restoration are
brand-exclusive. See [Brand-scoped Expeditions](docs/BRAND_EXPEDITIONS.md) for the complete identity
and compatibility contract.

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
global theme; concrete brand screens may use a supported brand preference in **Per Brand** mode,
with deterministic fallbacks for missing, unknown, disabled, or unavailable choices. See
[Brand-aware theme architecture](docs/THEME_ARCHITECTURE.md) for the resolution contract and
[Accessible Base Themes](docs/BASE_THEMES.md) for the wardrobe and accessibility matrix. See
[Alternate App Icons](docs/ALTERNATE_APP_ICONS.md) for icon identity, platform behaviour and
asset-generation contracts.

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
