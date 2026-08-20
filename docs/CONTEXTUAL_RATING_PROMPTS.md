# Contextual rating prompts

The Ratings card in the new and edit can forms includes an optional **Help me rate this**
disclosure. It shows one short question for the currently focused rating category without opening a
modal or changing the existing half-star scale. People who do not need help see only the collapsed
action, so the ordinary logging path remains compact.

## Prompt behaviour

- Main Rating, Taste, Can Design, Chaos Level and Emotional Attachment each have a bundled set of
  stable prompt IDs and British-English source copy.
- The first prompt is deterministic. **Another prompt** moves to the next question only when it is
  deliberately activated, and each category remembers its position for the lifetime of that form.
- Interacting with a rating row focuses its category. The category menu also permits choosing a
  context before changing a star value, including with keyboard or assistive technology.
- Existing non-zero values can show a short, category-specific descriptive anchor while help is
  expanded. The exact star value remains authoritative. Unset and unknown custom categories have no
  anchor.
- A future custom category uses generic questions containing its supplied name verbatim. Prompt
  selection never normalises, classifies or infers meaning from that text.

## Data and privacy boundary

`RatingPromptSession` is transient `CanFormView` presentation state. It is intentionally absent from
the Can model, edit values, edit patches, activity events, SwiftData, CloudKit, backups, imports,
statistics and achievements. Expanding, hiding, focusing or advancing help therefore cannot make a
form dirty, mutate a rating, create a record or survive Cancel. Prompt content is bundled and works
offline; it does not inspect notes, photos, brands or other saved content and makes no health claim.

## Accessibility and layout

The disclosure, category menu and next-question action use native controls with explicit labels,
hints and stable automation identifiers. A changed question is announced without programmatically
moving VoiceOver focus. Dynamic Type reflows the category header vertically at accessibility sizes,
and all prompt text wraps inside the existing responsive card. Reduce Motion replaces the optional
fade with an immediate state change. The same native controls support keyboard activation on macOS.

## Localisation and testing

Every category label, question, anchor, control label, hint and announcement format is represented
in `Sipped/Localizable.xcstrings`. Unit tests pin stable IDs, deterministic cycling, custom Unicode
handling, anchor isolation, prohibited wording and catalogue coverage. The focused UI journey checks
collapsed-by-default behaviour, redraw stability, explicit advancement, unchanged rating values,
Cancel isolation, compact layout, accessibility XXXL layout and targeted accessibility audit
results.
