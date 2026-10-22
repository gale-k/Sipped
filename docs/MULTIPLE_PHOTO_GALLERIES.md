# Multiple Photo Galleries

Issue [#229](https://github.com/gale-k/Sipped/issues/229) adds an ordered gallery of up to eight
photos to each physical drink record.

## User contract

- The form stages all additions, removals, primary changes and reordering until **Save**.
- One non-empty gallery has exactly one primary photo. Removing the primary promotes the first
  remaining photo; removing the final photo leaves the drink without artwork.
- **Move Earlier** and **Move Later** provide the accessible alternative to drag reordering.
- The detail header, lists, widgets and share surfaces continue to use only the primary photo.
- The full-screen detail viewer swipes in saved order, reports “Photo n of m”, retains pinch,
  double-tap and accessibility zoom, and loads only the selected photo plus one neighbour per side.

## Persistence and CloudKit

V8 adds `PhotoAttachment` as a separate CloudKit-compatible SwiftData model. Each record stores a
stable `syncID`, scalar `ownerCanSyncID`, external-storage bytes, `revision`, contiguous `order`,
explicit `isPrimary`, timestamps and an integer mutation revision. It has no relationship, unique
constraint or required field without a default.

`Can.photoData` and `Can.photoRevision` remain a mirrored primary-photo cache for established
single-image consumers and mixed-version compatibility. They are not a second gallery authority.
An idempotent post-migration adoption creates one deterministic attachment for a legacy photo and
copies its bytes without recompression. The same adoption runs after managed imports so older app
versions can still contribute a photo safely.
Already-adopted owners are excluded using attachment metadata before reading legacy photo bytes,
so repeated launch/import adoption does not reload their external photo payloads.

Independent attachment identities allow concurrent additions to coexist. A mutation to the same
attachment, order or primary selection carries that attachment's revision and mutation metadata;
the edit and backup comparison paths treat the complete ordered gallery as part of equality rather
than collapsing it into the Can's backup identity.

If independent additions would exceed eight photos after merging, Save reports a capacity conflict
and keeps the current persisted gallery unchanged. It never truncates the merged result silently;
the editor must be reopened to review the latest gallery before choosing which photos to retain.

## Backup v17

Backup v17 adds `photos` to each Can. Every entry contains its sync and mutation metadata, order,
primary flag and a safe `images/photo-…` ZIP path. Restore validates the eight-photo limit, unique
identities, contiguous order, exactly one primary for non-empty galleries, safe paths and complete
bytes before changing the destination store.

Versions 13–16 remain readable. Their `photoFilename` or `photoBase64` becomes one deterministic
primary attachment byte-for-byte. A v17 restore recreates all attachment records and refreshes the
legacy primary cache in the same transaction.

The machine-readable current contract is
[backup-v17.schema.json](schemas/backup-v17.schema.json), with an illustrative
[gallery manifest](examples/backup-v17-with-photo-gallery.json). CloudKit Production promotion and
cross-device hydration remain subject to the existing release-verification gates.

## Lazy detail and viewer loading

Detail entry reads ordered gallery identity/revision metadata without attachment payloads. Opening
the viewer reuses the primary header preview immediately. A worker-owned SwiftData context loads
only the selected attachment's committed bytes, rejecting changed revisions or missing owners.
The selected page receives a bounded 4096-pixel image before up to two adjacent 720-pixel previews
are warmed. Other pages retain no full-resolution bitmap, and route cancellation stops subsequent
reads and image work. Missing assets show an unavailable state; legacy primary-only records keep
the established fallback. Form editing and backup continue to read complete gallery values.

The pager and every page keep the same viewport dimensions while loading indicators, previews,
full-resolution images and unavailable labels replace one another. Each page clips its own content;
zoom and pan transform the image inside that fixed container. Loading a previously unseen image
therefore cannot resize the page and leave its neighbour visible after a swipe settles. The viewport
updates with supported window or orientation changes without changing the selected photo identity.
See [Gallery alignment verification](PHOTO_GALLERY_ALIGNMENT_VERIFICATION.md) for issue #315's
pixel regression, matched first/return captures and local verification boundaries.
