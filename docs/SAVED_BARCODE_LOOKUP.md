# Saved barcode lookup

Implemented for [issue #297](https://github.com/gale-k/sipped/issues/297), step 3 of the
[barcode workflow](BARCODE_SCANNING.md). Choose **Barcode** after **Log** on the Fridge to enter a
printed code without camera permission, or choose **Scan with camera** on supported iPhones.
See [Native barcode capture](BARCODE_CAMERA.md) for permission, capture review and recovery.

## Identification and scope

The initial scope is **All enabled brands**. The visible scope picker can narrow it; **Search all
enabled brands** deliberately broadens it. Enabled brands hidden from the Fridge participate,
while disabled and unresolved brands do not. Looking up a code does not change the Fridge scope,
navigation path, Collection filters, Smart Shelf, statuses, dates, favourites or record count.

`SavedBarcodeLookupRepository` uses the existing lightweight Collection overlay and strict
`BrandSearchIndexRepository` barcode comparison. Only saved physical records with an exact valid
GTIN match qualify. Unsaved catalogue rows, names, aliases, notes, partial/invalid codes and literal
legacy fallback do not identify a product. Status/rating/shelf filters are not inputs. Available
catalogue barcodes supplement the manual strings of their exact saved catalogue owners.
The identification projection clears Collection's optional cached photo-presence flag, keeping
warmed/fresh identity checks consistent without reading media or changing the Collection cache.

Enter 12/13/14 digits using automatic format, or explicitly choose EAN-8/UPC-E for eight digits.
An unlabelled existing eight-digit value cannot establish a known-format identity. Every matching
can remains a separate row, showing brand, size, packaging label, visible status and date. Preserved
Wishlist records stay discoverable when Wishlist UI is disabled, with its label omitted. Nothing
opens automatically, even for one match.

## Explicit actions

- **Open saved drink** checks the selected physical record again, dismisses the lookup sheet,
  then uses the normal typed Fridge route and exact record selection hint.
- **Add another** checks the source and eligible brand, then opens the normal new form with
  detached name, size, supported catalogue facts and the reviewed code. It copies no identities,
  ratings, statuses, dates, favourites, paid price, private notes/media, context or packaging links.
  The new form's normal defaults remain visible and editable. Cancel inserts nothing; Save owns
  creation of a new physical record.
- A scoped miss offers **Associate with an existing drink**. Search/select a physical record and
  choose **Review association** to open its normal editor. Selection search uses visible names,
  brands, sizes and packaging labels; it never becomes product-identification evidence. A visible
  barcode draft card shows the selected code. Prior barcode strings remain unchanged;
  only the staged field receives the new code. Cancel creates no association. Ordinary Save and
  edit-conflict/rollback handling remain the only persistence path.
- **Continue manually** opens the normal eligible-brand new form. A valid code is staged; invalid
  input is discarded. An empty/disabled-only brand set offers **Manage Brands** without inventing
  a brand. A code retained through that explicit detour exists only in the current live session.
- **Look up online** explicitly requests a detached Open Food Facts product suggestion after a
  local miss. The barcode-only disclosure appears before the action. Local identification makes
  no HTTP request; suggestions never update a saved drink or populate the normal manual form
  automatically. **Review suggested drink** applies only the person's explicitly accepted fields.
  See [Open Food Facts lookup](OPEN_FOOD_FACTS_LOOKUP.md) for response states, cache, privacy,
  attribution and version assumptions. [Reviewed drink drafts](BARCODE_DRINK_DRAFTS.md) also cover
  contextual scanning from the mounted drink editor.
  A confirmed UPC-E expands to UPC-A for the provider request, avoiding confusion with EAN-8.

## Associations and stale data

The append policy skips a code already represented by the same validated GTIN. Because existing
manual strings have no symbology field, a reviewed eight-digit association stages both the printed
digits and its validated full GTIN. This preserves an explicit known identity after save/relaunch
without guessing or rewriting legacy codes. Both values are visible in the ordinary manual field.
No migration, automatic merge, removal of another owner's association or durable session is added.

Selections capture display values, revision and exact store-local/sync/durable identity. Actions
re-fetch current data before confirmation and again after sheet dismissal. An edited/deleted
record, newly disabled brand, changed catalogue facts or duplicate identity produces recovery,
not a guessed destination. Shared legacy backup IDs do not block an explicitly selected can:
its exact physical ID and unique sync ID must identify the same current row, whose brand and
backup ID must still match. Portable routes remain ambiguous without an in-session selection hint.
Missing physical/sync identity and duplicate sync owners remain blocked. No existing IDs are rewritten.

An association editor rechecks physical identity and enabled brand on every Save/conflict retry.
Concurrent ordinary field edits still use the existing three-way conflict review. An invalid
destination cannot resurrect a deleted target. New barcode drafts also revalidate their brand
before Save. Replaced/cancelled requests cannot publish late results or queue another sheet.
Root retains the temporary code and scope while Manage Brands unmounts the Fridge, then consumes
that handoff when the person returns to Fridge. Cancel clears it. Relaunch/restoration do not retain
this pending work. Stale-action recovery also retains the explicitly selected lookup scope.

## Verification boundaries

Focused unit tests cover offline in-memory projections, cross-brand/hidden/disabled scope,
multiple physical owners, canonical-only matching, catalogue-only exclusions, packaging and
eight-digit formats, read-only model contexts, legacy append/cancel, durable store reopen,
duplicate/stale identities, new-form product context and cancellation. Simulator journeys exercise
actual editor cancellation/Save/relaunch, Add another, explicit scope expansion, normal detail
routing, brand-management recovery, invalid input and accessibility text size. Physical build/install/launch are separate
checks. These checks do not claim native camera reliability or integrated provider behaviour.
Exact local commands and results are recorded in [Saved barcode lookup verification](SAVED_BARCODE_LOOKUP_VERIFICATION.md).
The later [integrated verification summary](BARCODE_SCANNING.md#verification-evidence-and-remaining-limits)
adds provider/review checks and the small user-reported physical camera sample, with their limits.
