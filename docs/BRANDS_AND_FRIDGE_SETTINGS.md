# Brands & Fridge Settings

Sipped stores brand enablement and fridge presentation as local, versioned documents. These
preferences are deliberately separate from the immutable `BrandRegistry` and the SwiftData
collection, so changing a setting cannot delete a drink, tag, expedition, or association.

## Shipped behaviour

- **Monster Energy** starts enabled and visible in the fridge.
- **Red Bull** starts disabled and hidden. It cannot be enabled until its bundled catalogue and
  onboarding flow ship; the readiness gate prevents a half-configured brand from becoming active.
- Each supported brand has independent tracking, fridge visibility, logical order, and preferred
  theme values.
- Brand changes are staged in the sheet. **Done** performs one verified atomic write; **Cancel**,
  swipe-to-dismiss, and interrupted editing leave the persisted document unchanged.
- Disabling a brand also hides it, but never removes its saved data. If Sipped finds collection,
  tag, expedition, or drink-link data for that brand, it shows a preservation warning first.
- Hiding an enabled brand retains its logical position. Reordering works through drag controls,
  visible move buttons, keyboard interaction, and named VoiceOver actions.
- Unknown or retired brand IDs, theme IDs, and positions are retained. Their unsupported controls
  remain unavailable rather than guessing a replacement brand.

The brand detail screen reports registry readiness, catalogue availability, available capabilities,
saved-data counts, and the staged per-brand theme choice. Applying that theme to brand-scoped views
belongs to the later brand-aware theme resolver; this screen only owns the preference.

## Local document contracts

`brand-preferences-v1.json` lives in `Application Support/Sipped/Preferences` and contains:

- `formatVersion`;
- stable raw brand identifiers;
- enabled and fridge-visible flags;
- contiguous logical order;
- an optional stable theme raw ID; and
- an optional last-opened brand raw ID.

`fridge-layout-v1.json` uses a separate versioned contract. Each placement stores a brand ID,
logical shelf, logical slot, and optional positive span. It never stores pixels or device widths,
allowing one saved arrangement to collapse to one column for compact accessibility layouts or
expand on iPad and macOS without rewriting user intent. Interactive placement editing ships with
the fridge editor.

Both stores encode sorted JSON, validate an in-memory round trip, then write and decode a
same-directory staging file before one atomic publish. Unsupported future versions, corrupt files,
failed verification, or stale edits from another window never overwrite the previously loaded
preferences. One app-level controller serves every window, while exact source-byte comparison adds
a second optimistic-concurrency guard before saving.

## Repair and compatibility rules

On load, Sipped removes empty identifiers, keeps the first deterministic occurrence of duplicate
IDs, adds missing registry brands with safe defaults, enforces disabled-implies-hidden, repairs
order into a contiguous sequence, and clears a last-opened value only when its brand entry does not
exist. Repair does not rewrite the file until the user explicitly chooses **Done**.

Brand preferences are device-local, consistent with the existing app architecture. They introduce
no account, server, CloudKit, analytics, or location dependency. Portable preference export is part
of backup v13 completion rather than this settings surface.
