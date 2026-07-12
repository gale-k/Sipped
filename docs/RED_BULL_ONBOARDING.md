# Red Bull Onboarding

Red Bull is the first additional selectable Sipped brand. Its onboarding is a short, capability-
aware flow shared by brand-management entry points. Existing Monster Energy users are never shown
this flow during migration or ordinary launch.

## Staged flow

The six textual steps are Welcome, Catalogue, Fridge, Theme, UK checklist and Review. Until the user
chooses **Done**, all choices exist only in the ephemeral onboarding model. Cancel, swipe dismissal,
navigation away or process interruption writes no preference, layout, expedition or Can data.

Onboarding validates the complete 25-product catalogue before setup can continue. A missing or
invalid catalogue is fatal and leaves Red Bull disabled. The Sipped-owned UK checklist is explicitly
optional; a missing checklist is explained and does not block catalogue onboarding.

The default choices are:

- enable Red Bull only after final validation;
- use the first available logical fridge slot, or enable it hidden if all onboarding slots are full;
- use the global app theme;
- do not install the optional UK checklist; and
- do not enable notifications.

Users can instead keep Red Bull hidden, use the registry-recommended theme, choose another
compatible current base theme, or install the checklist. An unavailable saved theme falls back to
the global theme visually but its opaque raw ID remains preserved unless the user explicitly
chooses a replacement.

## Completion and interruption safety

Completion validates every input again. If selected, the checklist is installed idempotently with
explicit red-bull identity. A same-ID user/imported pack without app-owned Red Bull provenance is
preserved and reported as a conflict. The logical fridge placement is written next. Brand
preferences publish last, making enablement the final boundary.

The bundled checklist uses a reserved deterministic instance ID as durable provenance. Refreshing
it updates matching items in place, preserves their storage IDs and the original installation
timestamp, and removes only stale items owned by that proven bundled instance.

This order means an interruption can leave only dormant Red Bull checklist or placement data while
the brand remains disabled. Retrying reuses valid app-owned data. If preference publication fails,
Sipped attempts to roll the provisional layout back; an orphan placement is inert while disabled.
Exact source-byte and in-memory source checks reject stale edits from another window.

Catalogue onboarding never receives a Can object or ModelContext collection mutation. Enabling,
disabling and re-enabling therefore cannot fabricate activity, replay achievements or deliver
notifications for existing records.

A backup import carrying explicit red-bull identity is saved without silently enabling the brand.
After import, Sipped offers **Set Up Red Bull** or **Keep Stored & Hidden**. Legacy display text,
unknown brands and brandless backups never trigger this offer.

## Disable and re-enable

Disabling remains separate from deletion. It hides Red Bull and excludes it from normal enabled
scope while preserving collection/history records, images, ratings, notes, theme choice, logical
position, catalogue facts, checklist progress and historical notifications.

Re-enabling uses the same onboarding flow. It restores a compatible saved theme and reuses a
non-conflicting saved fridge position. If the fridge is full, Red Bull is enabled but hidden.
The optional bundled checklist updates one proven app-owned pack rather than creating duplicates.

## Accessibility

Every step exposes its title and “Step n of 6” progress text. Brand and theme names are textual;
selection never relies on colour or logos. The scrollable layout supports compact iPhone widths,
Dynamic Type, VoiceOver, macOS keyboard navigation and reduced motion. Saving disables dismissal
until the enablement-last transaction reaches a safe result.
