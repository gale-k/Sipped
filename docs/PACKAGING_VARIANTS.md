# Packaging variants

Packaging variants let several physical `Can` records describe different packages of one drink.
The drink family owns their shared name, aliases, overall rating, taste rating and flavour tags,
while each package keeps its own presentation, context and tracking history. A collector can keep,
for example, a launch can, a later logo refresh, and a market-specific redesign together without
re-entering or gradually diverging the underlying taste information.

## Terminology and identity

The V5 persistence graph introduced three additive entities; V6 extends the family with the shared
drink profile:

- `DrinkFamily` identifies the underlying drink within one stable brand.
- `PackagingVariant` describes one package in that family.
- `PackagingVariantLink` assigns one physical `Can.syncID` to at most one variant.

Family identity never comes from a visible name, alias, barcode, photo, tag, note, date, or package
label. There are exactly two identity sources:

- a catalogue-backed family uses an injective length-prefixed tuple of the exact `brandIDRaw` and
  exact `catalogueDrinkIDRaw`; and
- a user-created family uses a UUID generated and shown in the explicit linking preview.

Variant and link records have their own immutable UUID `syncID`. Labels are editable presentation
metadata, not identity. Equal labels therefore remain distinct variants, while equal stable IDs are
reconciled deterministically.

## Shared drink and physical-package boundary

`DrinkFamily` is authoritative for the underlying drink's:

- name and aliases;
- overall and taste ratings; and
- flavour tags.

Saving any linked record updates those family values and projects them to every linked `Can`, so
all existing detail, collection, search, statistics and export paths observe the same drink. An
older family without a shared profile is seeded once from its earliest linked record, using
`dateAdded` and then `syncID` as a deterministic tie-break. The explicit family name remains the
canonical shared name.

Can Story remains package-specific by default. Its editor offers **Share across packaging
variants** for a resolved family; enabling it stores one family story, updates every linked package
and makes later assignments inherit it. Disabling sharing preserves the last copied story on every
package so subsequent edits can diverge without erasing text.

The story editor checks the current saved text and sharing choice before committing. Concurrent
changes require [explicit story review](ICLOUD_SYNC_RECONCILIATION.md#can-story-editor-conflicts),
and the family plus all package copies commit together. A changed packaging family cannot silently
redirect an open story draft to a different family.

Each linked `Can` remains a separate physical package and may differ in:

- photo, texture and temperature;
- edition and special tags;
- can-design, chaos and emotional-attachment ratings;
- notes, occasion and mood context;
- barcode, nutrition, size and price facts for that package; and
- status, dates, buy-again decision, favourite state and shelves.

Physical `syncID` and `backupID` values never merge. Collection, consumption, achievement and
statistics counts therefore remain per tracked record even though the family profile is shared.

Unassigned is a first-class valid state labelled **Not specified**. Packaging totals are shown
separately from tracked and Drank totals.

## Editing and linking

The edit-drink form offers active variants only from the Can's exact brand and family. It also
offers **Not specified** and stages a newly created family or variant until the whole Can form is
saved. Cancelling the form cannot leave an orphan definition. New-drink forms omit packaging, and
an unlinked detail page does not show packaging information; linking starts from Edit or the
explicit family-management workflow.

A drink detail page shows a compact Packaging section and opens the family page. That page keeps
physical records as separate cards and presents variants as a photo-first horizontal timeline with
a text fallback. From there a collector can create or edit metadata, reorder variants, archive a
variant, move records, or unlink them.

The explicit link workflow is same-brand only. A user-created family lists unassigned
non-catalogue records; an exact catalogue family lists only unassigned records with that same
brand-local catalogue key. The person selects the records and enters a family/variant label, and
the sheet displays the proposed stable family and variant IDs before Save. The anchor record seeds
new-family aliases, ratings and flavours; the entered family name becomes the shared drink name.
Linking into an existing family applies its existing shared profile to the newly linked record.
Creating a new user
family requires at least two selected records; adding another variant to an existing family
requires at least one. Sipped does not offer automatic suggestions based on names, barcodes or
images.

Every metadata editor carries its base revision. Non-overlapping local and remote field changes
merge field by field. If both sides change the same field differently, Save stops and identifies
the conflicting field rather than silently choosing one value.

## Archive and deletion rules

Archiving hides a variant from new assignment pickers but keeps its existing physical records,
detail metadata, search terms and timeline position. It can be restored later.

While editing a linked physical record, Can Design, Chaos Level and Emotional Attachment overlay
the corresponding sibling-package scores translucently inside the existing stars. The current
package remains the only solid, editable score, and archived siblings remain visible as historical
references.

Deletion is conservative:

- ordinary deletion stops while a variant has live physical records, explains why, and offers an
  explicit **Unlink records and delete** confirmation;
- unlink-and-delete tombstones only the scalar assignments and the variant definition in one save,
  preserving every physical Can and its package-specific tracking history;
- a linked family cannot be deleted;
- deleting an unlinked family tombstones its remaining unlinked variants; and
- CloudKit reconciliation may restore a still-referenced deleted family as archived, but a deleted
  packaging variant tombstone wins over a delayed live assignment and deactivates that stale link.

## Collection and search

Collection and Shelf cards show the variant label as secondary metadata. The shared filter supports
**Any**, **Has variant**, **Not specified**, and an exact variant picker when the visible records
belong to one family. Combined-brand results continue to show their brand text; equal family names
or labels never merge across brands.

The in-memory search index includes the public variant label with ordinary detail terms and the
optional distinguishing note with other private terms. Search remains partitioned by brand,
versioned, cancellable and non-persistent. A result still routes to the exact physical Can rather
than to a merged family record.

## V5, V6, V7 and CloudKit behaviour

`SippedSchemaV5` reuses the unchanged V4 entity types and adds the three scalar-linked packaging
entities through a lightweight migration. The existing `SippedCloudV4` and local V4 store URLs are
opened in place, so the migration does not select an empty database. Existing Cans migrate with no
invented families, variants or links.

`SippedSchemaV6` retains those exact variant and link shapes and adds only defaulted/optional
shared-profile fields to `DrinkFamily`. The lightweight V5-to-V6 migration is necessary because an
earlier packaging build may already have opened the physical store; changing V5 in place would make
that store unreadable. Existing family, variant, link and Can stable identities remain unchanged.

`SippedSchemaV7` adds the optional shared-story authority to `DrinkFamily`. A nil value keeps
stories package-specific; a non-nil value, including an intentionally empty story, means sharing is
enabled. V7 retains the frozen family and variant `isDeleted` fields because CloudKit-backed stores
cannot rename properties in place, then adds separate `isTombstoned` attributes for durable deletion
intent. The lightweight V6-to-V7 migration preserves all existing package-specific stories, starts
their families with sharing disabled and ensures a saved delete cannot reappear as an archived
variant.

All required fields have defaults and none has a Core Data uniqueness constraint, keeping the
schema compatible with SwiftData's private CloudKit store. Logical uniqueness is enforced by the
store layer and deterministic reconciliation.

The existing verified initial-adoption snapshot has an additive packaging companion. If variants
were created while Sipped used its local store, enabling iCloud preflights and copies the resolved
family/variant/link graph insert-only and includes its canonical hash in source-change and cloud
verification. The historical v13 adoption archive remains frozen to its older contract; the
preserved local V7 store and ordinary v16 backups are the packaging recovery sources.

CloudKit can hydrate the link before its family or variant definition. The scalar assignment is
retained and rendered as **Downloading variant metadata…** until the matching rows arrive. A missing
definition does not turn the Can into **Not specified**. Reconciliation then validates exact
Can/family/variant brand ownership, family membership, duplicate IDs and the one-live-link-per-Can
rule. Cross-brand data remains unresolved and is never guessed into another family.

Duplicate cleanup marks losing definitions as tombstones without advancing their mutation clock
or changing tie-break fields. The chosen winner therefore remains authoritative on repeated passes;
an explicit user deletion still records a newer mutation. Exact physical ties remain preserved.

Bulk flavour-tag additions update the family's shared profile in the same save as the selected
drinks. Linked siblings receive that additive profile, foreign-brand scoped tags are excluded,
and a failure rolls back both shared and package-specific edits. Brand moves preserve the complete
user-created packaging graph; see [User-created brands](USER_CREATED_BRANDS.md) for preflight,
catalogue identity, deletion, and recovery rules.

## Backup v16

Current ZIP exports write `collection.json` version 16. The `packagingVariants` payload contains
complete active/archived family and variant definitions plus resolved live links, including their
stable IDs, timestamps and revisions. Export fails closed if a partially hydrated or malformed
packaging graph cannot satisfy the same structural validation required by restore; it never writes
a ZIP which only appears recoverable.

- Complete-app backups include all non-deleted definitions and links for included Cans.
- Selected-brand backups include only the same-brand graph referenced by Cans in that archive.
- Preferences-only backups carry an empty packaging graph.
- V13, v14 and v15 remain readable and contain no packaging intent; newly restored physical
  records are unassigned. Replace mode also clears assignments in the replaced legacy scope.

Restore validation rejects duplicate family, variant, link or live Can-assignment IDs; missing
families, variants or physical Cans; catalogue-family identity mismatches; unresolved/deleted
links; and every cross-brand or cross-family edge before a model mutation begins. Changed family
metadata, including the shared drink profile and optional shared story, variant metadata, and Can assignments appear as
independent **Skip** or **Replace** conflicts in the restore preview. Replace mode remains protected
by the verified local recovery ZIP and its destructive confirmation. Early v16 archives without
shared-profile/story keys remain readable; absent profile values are deterministically seeded and
absent story-sharing values leave every existing package story independent.

The machine-readable contract and a production-restorer example are
[backup-v16.schema.json](schemas/backup-v16.schema.json) and
[backup-v16-with-packaging-variants.json](examples/backup-v16-with-packaging-variants.json).

## Verification boundary

Focused tests cover V4-to-V5, V5-to-V7 and V6-to-V7 migration, CloudKit-safe schema constraints, explicit identity,
assignment and deletion rules, partial hydration, metadata conflicts, collection filters, search,
v16 round-trip, v15 compatibility and malformed backup graphs. Release verification must also run
the complete local macOS suite, generic iOS build, populated iPhone 17 Pro Max Simulator journey,
and separate signed build/install/launch proof on a physical iPhone.
