# Fridge Editing

Sipped's layout customisation sheet changes presentation only. It never creates, edits or deletes
drink, tag, achievement or expedition records. Brand identity continues to come from stable
`BrandID` values rather than display names.

## Staged interaction

Opening the editor copies `BrandPreferencesDocument` and `FridgeLayoutDocument` into a private
draft. Dragging, directional buttons, keyboard arrows, VoiceOver move actions, hiding, adding an
enabled hidden brand and restoring defaults modify only that draft. **Done** validates and commits
both documents; **Cancel**, swipe dismissal and interrupted presentation leave the saved documents
unchanged.

Hiding a brand only changes `isVisibleInFridge`. It remains enabled and its saved placement is
retained, so no collection data or brand setup is lost. The Add section lists enabled hidden brands.
Disabled supported brands must first be enabled through **Brand & Fridge**, where Sipped can show
the preservation warning or required onboarding.

## Logical placement

The editor resolves the same `fridgeHomePresentation` and `fridgeHomeStyle` values used by Home:

- **Legacy** presents a two-column bay grid with Left, Right, Up and Down movement;
- **Stylised Brands** presents the individual cabinet order with one-step Up and Down movement;
- **Mini Fridge** presents the top-to-bottom shelves in the shared fridge; and
- **List** presents the top-to-bottom semantic list order.

The Settings action, editor title, explanatory copy, position labels and move controls update as
soon as the selected style changes. This is a presentation projection over the existing shared
layout draft, not another saved layout or preference.

Version one stores `brandIDRaw`, zero-based `shelf`, zero-based `slot` and an optional logical span.
These are not screen coordinates. Persistence maintains one canonical two-slot logical shelf order.
Legacy edits that geometry directly; Stylised Brands, Mini Fridge and List project the same ordered
brand sequence into one column and move one item at a time. Accessibility sizes also collapse to
one column without changing the saved sequence.

The resolver is deterministic:

- positioned visible brands sort by shelf and slot;
- colliding placements fall back to durable brand order and then raw brand ID;
- unplaced visible brands follow positioned brands in the same deterministic order;
- normalisation gives every visible brand a unique logical position; and
- hidden, disabled and unknown-brand placements survive normalisation unchanged.

Restore Default Layout uses current logical brand order for visible enabled brands. It does not
change enablement, visibility, themes or any user tracking data.

## Atomic local persistence

Both local JSON controllers perform an exact-byte compare-and-swap preflight before either publish.
The layout is published first and preferences last. If the final preferences publish fails, Sipped
attempts to restore the original layout before reporting the error and keeping the editor open.
If that compensating write also fails, Sipped reports a transaction-recovery error, restores the
known-good layout on screen and blocks further layout writes until the live file is reloaded.
Another window or external file change produces a stale-write error rather than overwriting newer
state.

This is a presentation transaction, not a SwiftData migration. The two files remain local and are
written atomically through verified same-directory staging files.

## Accessibility and platform behaviour

Every card exposes its brand name, style-appropriate position, named move actions and a textual hide
action. Legacy provides four spatial actions; the ordered styles provide Up and Down. Drag and drop
is an additional pointer/touch path, not the only way to reorder. macOS cards accept the matching
arrow-key moves when focused. Accessibility Dynamic Type uses a single visual column while
preserving the same saved logical order and actions.

The drag payload uses Sipped's private exported type, so arbitrary text drags cannot be interpreted
as brand moves. All visible controls use text or system symbols; colour is never the only brand or
action identifier.

## Verification boundary

Issue #41 tests deterministic ordering and conflict repair, every move path, hidden-placement and
unknown-brand preservation, default restoration, staged persistence, stale-write detection and
rollback. Simulator checks cover compact, ordinary iPhone, iPad and accessibility layouts. The
physical iPhone is installed and launched once only after all other sub-issue gates pass.
