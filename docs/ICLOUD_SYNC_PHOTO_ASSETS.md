# iCloud Photo Asset Contract

Issue [#152](https://github.com/gale-k/Sipped/issues/152) makes can photos suitable for
managed SwiftData and CloudKit synchronisation. CloudKit remains the transport chosen by
SwiftData: Sipped does not create `CKAsset` values, write `CKRecord` objects or add a custom upload
service.

## Canonical synchronised gallery

V8 stores up to eight canonical images as independent external-storage `PhotoAttachment` records.
Their scalar owner, order, primary flag and mutation metadata are documented in
[Multiple Photo Galleries](MULTIPLE_PHOTO_GALLERIES.md). `SippedSchemaV4.Can.photoData` and
`photoRevision` remain a mirrored primary cache for established single-image consumers and mixed
app versions; gallery edits update that cache atomically.

New and replacement imports use one ImageIO implementation on iOS, macOS and visionOS:

| Property | Contract |
| --- | --- |
| Maximum longest dimension | 1,800 pixels |
| Preferred format | JPEG |
| Preferred compression quality | 0.86 |
| Minimum compression quality | 0.54 |
| Maximum encoded size | 8 MiB |
| Orientation | Applied to pixels; stored orientation is upright |

If compression alone cannot meet the byte ceiling, Sipped reduces both dimensions by 20% and
retries the documented quality range. An unreadable or still-oversized import fails before
changing the form's existing photo. A byte-for-byte canonical JPEG is returned unchanged so
relaunching cannot introduce generational recompression.

V3 and v13 safety material remains byte-preserving. Existing photos are never destructively
rewritten as part of the V3-to-V4 safety copy; the bounded contract applies when a user imports or
replaces a photo. The retained V3 store and verified safety ZIP therefore remain the recovery
source for historical originals.

## Device-local thumbnails

Thumbnails are derived and never enter SwiftData, CloudKit, portable preferences or manual
backup metadata. `ThumbnailCache` stores JPEG derivatives under the device's Caches directory and
keeps a bounded decoded-memory tier. Persisted cache JPEGs use quality 0.82.

Current requested dimensions are:

- 160 pixels for flavour-cloud artwork;
- 180 pixels for log and sip-animation artwork;
- 300 pixels for the random-drink result;
- 320 pixels for compact detail artwork;
- 360 pixels for collection and shelf thumbnails;
- 900 pixels for the unsaved form preview;
- 1,440 pixels for the detail hero; and
- a 4,096-pixel full-screen decode ceiling, which remains bounded by the canonical 1,800-pixel
  stored source.

Missing cache files regenerate asynchronously from `photoData`. Cache keys include the
store-local `PersistentIdentifier`, `photoRevision` and visual variant. Replacing or removing a
photo, deleting a can, deleting several selected cans, removing an entire brand, or wiping the
collection invalidates known memory entries immediately and derived disk files on a utility task.
Deleting the SwiftData can removes its externally stored canonical payload through the managed
store lifecycle.

## Hydration and retry states

Lists always render their normal can-design placeholder while a thumbnail is unavailable. The
editor shows a fixed-size loading placeholder while its preview decodes. Detail artwork:

1. renders metadata and navigation immediately;
2. delays its progress indicator for 140 milliseconds to avoid flashing on cache hits;
3. decodes and regenerates off the main actor;
4. rejects a late result after navigation or photo replacement; and
5. presents **Retry Photo** if the current bytes cannot be decoded.

When managed import evidence produces two temporary copies of the same `syncID`, reconciliation
can combine an available payload with a metadata-only copy only when both carry the same
`photoRevision`. Different revisions or different payloads remain separate, so a delayed older
asset cannot resurrect a photo after a newer removal.

## Offline, quota and failure behaviour

Photo selection commits to the local SwiftData replica first. A failed managed export does not
clear `photoData`, roll back `photoRevision`, delete a thumbnail or ask the user to remove the
photo. Settings instead reports:

> Saved on this device · Sync delayed

The detail explains that the photo and other edits remain on the device and that the managed
system will retry automatically. A later successful managed export clears this warning, but Sipped
does not claim that every other device has already observed the asset.

CloudKit account changes continue to use the adoption account fingerprint. Photo reconciliation
does not inspect or merge data from a different account.

## Verification boundary

Automated coverage includes large-image dimensions, the encoded-byte ceiling, orientation,
idempotent canonical encoding, invalid input, cache cleanup, retry after delayed hydration,
matching-revision partial assets, non-resurrection across revisions and failed-export retention.

No production CloudKit schema is deployed or promoted by this work. Production promotion and
internal TestFlight photo hydration are tracked in
[#154](https://github.com/gale-k/Sipped/issues/154). Quota-recovery and reinstall evidence remains a
public-release gate in [#171](https://github.com/gale-k/Sipped/issues/171).
