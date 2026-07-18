# Multi-brand backups

Sipped backup version 13 is a merge-only, offline ZIP format. Its `collection.json` envelope carries
explicit scope metadata so the importer never guesses a brand or backup type from a filename,
display name, or catalogue copy. Images remain embedded under the `images/` directory.

## Export types

- **Complete App** includes every stored brand (including disabled and unknown brands), tracking
  records, images, scoped and referenced global tags, expeditions, one active expedition pack per
  brand, themes, fridge preferences, Home Base and achievement-notification history.
- **Selected Brand** includes that brand's records, images, flavour/edition tags, referenced global
  special tags, expeditions, active pack, associations, per-brand theme and brand-scoped
  achievement-notification history. Global app settings and global achievement identities are not
  attributed to one brand.
- **Preferences Only** includes brand enablement/visibility/order, themes, fridge layout, Home Base
  and portable app settings. It contains no collection records, images, expeditions or history.

The alternate app icon and system notification permission are per-device and are never exported.
Recent activity is also excluded: importing a historical record must not manufacture a new Log or
recent-activity event.

## Import preview and merge rules

Every supported backup shows a preview before anything changes. The preview identifies its type,
creation date, included brands, records, exact matches, changed-record conflicts, exact and changed
expedition packs, expeditions and optional personalisation. Disabled and unknown brands remain
stored without being silently enabled; unknown brands are also kept hidden until a future build
supports them.

Import is always additive:

1. A stable ID with equivalent user data and image content is skipped automatically.
2. A stable ID in the same brand with changed data is a conflict. The user can Skip or Replace that
   complete record; Skip is the default.
3. A stable ID belonging to another brand fails closed before mutation.
4. Local-only records are never deleted. Whole-app replacement is deliberately unavailable.
5. Personalisation is opt-in for collection backups. A preferences-only backup necessarily imports
   its settings.

Replacing a changed `Can` is explicitly complete-record replacement: the preview lists every changed
field category and shows the before/after records so a person does not mistake it for a partial merge.

Tags reuse the stable `(kind, brand, normalised name)` identity. Expedition packs and associations
restore through their existing stable identities:

1. An equivalent pack body with the same stable instance ID skips automatically.
2. A changed pack in the same brand is a separate conflict with its own Skip or Replace choice; Skip
   is the default.
3. A stable pack ID already owned by another brand fails closed. A duplicated or ambiguous local
   pack identity also requires recovery rather than an arbitrary choice.
4. Active-pack metadata for a skipped conflict is filtered out, so declining a pack replacement
   cannot silently activate that incoming pack.
5. Every valid imported active selection applies only to a pack with the same exact brand. Brands
   absent from the archive preserve their healthy local selections.

One active pack therefore remains independent for each brand throughout preview and restore.

## Compatibility and identity

Early collection-only v13 archives decode as `legacy-collection` and retain additive behaviour.
Versions 1–12 are assigned to Monster only after the decoded file also proves the historical Sipped
top-level structure and required per-version identity fields. An explicit unknown raw brand value is
preserved unchanged. Display names, pack titles and marketing names never establish brand identity.

The automatic pre-migration v12 safety archive remains frozen and independent from user-created v13
backups.

## Failure safety

ZIP size, entry count, CRC values, duplicate paths and image attachment paths are validated before
model mutation. Cans, images, tags and expedition payloads are written in deterministic order. All
model changes save together; an error rolls back the model context. Portable preference files use
verified compare-and-swap writes, and exact pre-import settings and notification-history documents
are restored and read back if a later stage fails. If compensation cannot be proven, the affected
controller enters an explicit recovery state and blocks further writes rather than publishing an
uncertain document. Achievement-notification history merges exact scoped identities and the
successful import is rebaselined without replaying notifications.

## Verification contract

Automated coverage includes complete two-brand, selected-brand and preferences-only projections;
images, tags, expeditions and history; disabled/unknown brands; exact-match and changed-ID conflict
classification; app-icon exclusion; malformed/newer archives; and v1–v13 compatibility. Release QA
also round-trips archives between iOS and macOS and verifies the import preview at accessibility text
sizes.

Final executed results and platform evidence are recorded in
[Multi-brand Verification](MULTI_BRAND_VERIFICATION.md). A contract listed here is not considered
release-verified while its matching report entry remains pending.
