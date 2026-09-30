# Brand & Fridge Settings

Sipped stores brand enablement and fridge layout as local, versioned documents, while visual style
and List/Fridge display use stable app-preference keys. These preferences include each user-created
brand's identity and presentation metadata while remaining separate from the SwiftData collection.
Changing an ordinary setting therefore cannot delete a drink, tag, expedition, or association.

## Shipped behaviour

- Settings exposes one **Brand & Fridge** destination with **Brands**, **Startup**, **Fridge
  Style**, and **Fridge Organisation** groups. The main Settings page contains no direct
  management controls.
- The destination uses the same direct title/subtitle hierarchy, responsive lane and card geometry
  as every other Settings page. It does not use a separate grouped `List`; the staged **Manage
  Brands** child editor retains its denser list presentation.
- A new installation starts with no predefined brands and offers **Add Brand** on the dedicated
  **Manage Brands** child page.
- **Manage Brands** is a navigation destination beneath Brand & Fridge rather than an inline
  disclosure. Each brand’s theme, texture, story, tracking and fridge controls still expand
  inside that manager.
- Every shared destination surface, nested management card, Add/Edit form section and move-data row uses the
  active theme’s semantic card colours rather than an opaque system-white background.
- Any number of local brands can be created; only a trimmed, non-empty name is required.
- Each brand has independent tracking, fridge visibility, presentation, and preferred theme
  values. Fridge order remains owned by the dynamic **Customise … Layout** action.
- Brand changes stay in one local draft. **Save Changes** performs one verified atomic write;
  **Cancel Changes** discards that draft and leaves the persisted document unchanged. The focused
  Add/Edit form can still be dismissed without changing the manager’s draft.
- Disabling a brand also hides it, but never removes its saved data. If Sipped finds collection,
  tag, expedition, or drink-link data for that brand, it shows a preservation warning first.
- Hiding an enabled brand retains its saved fridge placement. Manage Brands does not duplicate
  ordering controls from the dedicated style-aware editor.
- Imported and user-created brand IDs, future theme IDs, and positions remain round-trippable.
- Deletion always asks first. A data-bearing brand can move all associated records to another
  brand, delete those records explicitly, or cancel.
- One Fridge Style picker presents the mutually exclusive choices in this order: **List**,
  **Legacy**, **Stylised Brands**, and **Mini Fridge**. Underneath, the three visual choices keep
  using `fridgeHomeStyle`, while List keeps using the established `fridgeHomePresentation`
  preference. Reordering and renaming the options does not rewrite or default either saved value.
- The customisation action and editor resolve from the selected option: Legacy shows its two-bay
  shelf positions, while Stylised Brands, Mini Fridge and List show their matching one-dimensional
  order. Appearance and the Fridge tab no longer contain fridge configuration controls or reset
  those preferences.
- Every fridge layout editor uses compact brand rows with native three-line drag handles and an
  inline Hide control. VoiceOver move actions remain available, including Legacy shelf directions.
  Large text places Hide below the label.
  Reordering, hiding, adding and restoring the default layout remain staged until **Done**;
  **Cancel** leaves the saved layout and visibility unchanged.

The **Brand Settings** disclosure on the Manage Brands page contains the staged per-brand theme,
texture and story choices. In **Per Brand** mode that theme is resolved within concrete brand
screens; **Use global app theme** inherits the global palette. Startup is outside Manage Brands
and saves immediately through the separate device-local preference document.

## Local document contracts

`portable-brand-preferences-v1.json` lives in `Application Support/Sipped/Preferences` and contains:

- `formatVersion`;
- stable raw brand identifiers;
- editable display name, colour, symbol, emoji, description, and fridge appearance metadata;
- enabled and fridge-visible flags;
- contiguous logical order;
- optional stable theme, can-design and secondary-colour raw IDs; and
- Story, Texture and user-managed display metadata.

`device-local-preferences-v1.json` separately contains last-opened brand, startup mode and typed
navigation restoration. Existing `brand-preferences-v1.json` files are decoded once and split
without reset; the exact source file is retained as migration and downgrade evidence. Split files
are authoritative after successful migration, so the old source cannot overwrite later changes.

`fridge-layout-v1.json` uses a separate versioned contract. Each placement stores a brand ID,
logical shelf, logical slot, and optional positive span. It never stores pixels or device widths,
allowing one saved arrangement to collapse to one column for compact accessibility layouts or
expand on iPad and macOS without rewriting user intent. Interactive placement editing ships with
the fridge editor. The visual style and List/Fridge choice remain scalar app preferences rather
than being duplicated in either JSON document.

All stores encode sorted JSON, validate an in-memory round trip, then write and decode a
same-directory staging file before one atomic publish. Unsupported future versions, corrupt files,
failed verification, or stale edits from another window never overwrite the previously loaded
preferences. One app-level controller serves every window, while exact source-byte comparison adds
a second optimistic-concurrency guard before saving. Portable and device-local bytes are written
only when their own projection changes.

## Repair and compatibility rules

On load, Sipped removes empty identifiers, keeps the first deterministic occurrence of duplicate
IDs, migrates legacy registry presentation into the matching saved entries, enforces disabled-implies-hidden, repairs
order into a contiguous sequence, and clears a last-opened value only when its brand entry does not
exist. Repair does not rewrite the file until the user explicitly chooses **Save Changes**.

The V4 representation uses one portable record per brand and excludes the device-local document.
CloudKit remains disabled until the dedicated configuration and adoption issues are complete. See
[Portable and device-local preference storage](ICLOUD_SYNC_PREFERENCE_STORAGE.md).
