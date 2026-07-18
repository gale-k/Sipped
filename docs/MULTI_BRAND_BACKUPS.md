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
creation date, included brands, records, exact matches, conflicts, expeditions and optional
personalisation. Disabled and unknown brands remain stored without being silently enabled; unknown
brands are also kept hidden until a future build supports them.

Import is always additive:

1. A stable ID with equivalent user data and image content is skipped automatically.
2. A stable ID in the same brand with changed data is a conflict. The user can Skip or Replace that
   complete record; Skip is the default.
3. A stable ID belonging to another brand fails closed before mutation.
4. Local-only records are never deleted. Whole-app replacement is deliberately unavailable.
5. Personalisation is opt-in for collection backups. A preferences-only backup necessarily imports
   its settings.

Tags reuse the stable `(kind, brand, normalised name)` identity. Expedition packs and associations
restore through their existing stable identities. One active pack remains independent for each
brand.

## Compatibility and identity

Early collection-only v13 archives decode as `legacy-collection` and retain additive behaviour.
Versions 1–12 are assigned to Monster only after the decoded file also proves the historical Sipped
top-level structure and required per-version identity fields. An explicit unknown raw brand value is
preserved unchanged. Display names, pack titles and marketing names never establish brand identity.

The automatic pre-migration v12 safety archive remains frozen and independent from user-created v13
backups.

## Failure safety

ZIP size, entry count, CRC values, duplicate paths and image attachment paths are validated before
model mutation. All model changes save together; an error rolls back the model context. Portable
preference files use their existing verified compare-and-swap writes and exact pre-import documents
are restored if a later stage fails. Achievement-notification history merges exact scoped identities
and the successful import is rebaselined without replaying notifications.

## Verification contract

Automated coverage includes complete two-brand, selected-brand and preferences-only projections;
images, tags, expeditions and history; disabled/unknown brands; exact-match and changed-ID conflict
classification; app-icon exclusion; malformed/newer archives; and v1–v13 compatibility. Release QA
also round-trips archives between iOS and macOS and verifies the import preview at accessibility text
sizes.
