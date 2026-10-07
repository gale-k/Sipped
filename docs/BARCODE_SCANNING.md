# Barcode scanning workflow

This is the implementation contract for [issue #295](https://github.com/gale-k/sipped/issues/295),
step 1 of [the barcode feature](https://github.com/gale-k/sipped/issues/2), with the validation and
comparison foundation implemented in [issue #296](https://github.com/gale-k/sipped/issues/296).
The current app supports validated manual entry and equivalent-format local typed search. Step 3,
[issue #297](https://github.com/gale-k/sipped/issues/297), adds the Fridge **Barcode** manual lookup,
saved-record selection, **Add another**, and staged associations. Its shipped behaviour is described
in [Saved barcode lookup](SAVED_BARCODE_LOOKUP.md). Step 4 adds [native camera capture](BARCODE_CAMERA.md)
to this lookup. Step 5 adds explicit, detached [Open Food Facts product suggestions](OPEN_FOOD_FACTS_LOOKUP.md)
after a local miss. Applying reviewed suggestions and contextual form scanning remain planned
below. See also [Brand-aware Search](BRAND_SEARCH.md).

## Implemented validation and identity

`RetailBarcode` is a pure transient parser used by manual-entry validation, catalogue validation
and search comparison. It retains the original input and supplied symbology while deriving digits
and, when unambiguous, a 14-digit GTIN comparison key. It never rewrites persisted values.

| Format | Complete input | Comparison rule |
| --- | --- | --- |
| UPC-A | 12 ASCII digits with a valid check digit | Pad with two leading zeroes. |
| EAN-13 | 13 ASCII digits with a valid check digit | Pad with one leading zero. |
| GTIN-14 | 14 ASCII digits with a valid check digit | Retain every digit, including packaging indicators. |
| Known EAN-8 | 8 ASCII digits and explicit EAN-8 symbology | Validate its own checksum and pad with six zeroes. |
| Known UPC-E | 8 ASCII digits: number system, six payload digits and check digit | Require number system 0 or 1 and valid zero-suppression structure; expand to UPC-A, validate the expanded checksum, then pad to 14 digits. |
| Unlabelled eight-digit input | 8 digits passing at least one supported structural/checksum validation | Keep the format unknown and match only the displayed digits; never infer EAN-8 or expand to UPC-A. |

Leading/trailing whitespace and horizontal whitespace between digits are presentation only.
Interior line breaks, punctuation, Unicode numerals, URLs, all-zero placeholders and incomplete
codes are rejected for new input. UPC-E input must include its number system and check digit;
six/seven-digit strings are not completed by guessing. A valid checksum proves structure, not
product ownership, GS1 allocation or nutrition accuracy.

Comparison keys separate validated GTIN identity from literal legacy lookup. Ordinary typed search
continues to find unusual existing stored values exactly, including old bad check digits; it does
not grant those values padded aliases or strip their punctuation. For example, `0012345678904`
can find that exact saved legacy value but cannot match a zero-padded alternative. Bare eight-digit
values remain exact-only even when only one checksum passes. `01234565` is a deliberate ambiguity
case: explicit EAN-8 and UPC-E produce different GTINs, while unlabelled search shows every literal
owner without choosing a format.

The search API's optional `barcodeSymbology` provides strict known-format queries for later scanner
integration: invalid input returns no barcode match, and names/aliases/notes cannot substitute for
barcode identity. An unlabelled saved eight-digit value is not treated as a confirmed match for a
known-format scanner query; association/review in step 3 must resolve that uncertainty explicitly.
Catalogue validation requires a supported explicit symbology and checks duplicates across equivalent
UPC/EAN encodings. The memory-only search index is version 3 and includes symbology in invalidation.

Manual forms validate only new or changed rows. Adding a valid code preserves unchanged legacy rows
byte-for-byte; leaving the whole field untouched preserves nil versus an empty array, and clearing
an existing list remains explicit. No schema or backup migration is introduced. Lookup operates on
detached projections; focused tests verify it leaves the model context clean and that mixed valid,
ambiguous and malformed legacy strings still survive a real ZIP export/restore.

The UPC-A/EAN-13 relationship is documented in [Apple TN2325](https://developer.apple.com/library/archive/technotes/tn2325/_index.html).
Padding follows [GS1's GTIN representation guidance](https://support.gs1.org/support/solutions/articles/43000734355-what-is-the-required-format-of-gtin-in-gs1-edi-standards-).
Zero-suppression rules and reference cases are in [GS1 General Specifications 24.0, section 5.2.2.4](https://ref.gs1.org/standards/genspecs/24.0.0/);
the accepted 0/1 number-system convention is also explicit in [ZXing's UPC-E implementation](https://github.com/zxing/zxing/blob/master/core/src/main/java/com/google/zxing/oned/UPCEReader.java).

## Purpose and boundaries

The feature serves both finding a saved drink and preparing a new drink with less typing. One
barcode can describe a product shared by many physical cans, brands or packaging variants. It is
never a unique `Can`, a consumption event or permission to merge records.

| Explicit action | Result | Persistence boundary |
| --- | --- | --- |
| **Open saved drink** | Open the exact saved record the person selected. | Navigation only; no record, status, date or consumption change. |
| **Add another** | Prepare a new form using reviewed product details from the selected match. | A new physical record with new identities is created only after **Save** succeeds. |
| **Attach barcode** | Stage the validated code in the already-open add/edit form. | Only that form's draft changes; an existing record changes only after **Save** succeeds. |

A Fridge local miss also offers **Associate with an existing drink**. This selects the editor in
which to attach the code; it is not a shortcut around that editor's review and Save.

Recognition, validation, local search, online lookup and cancellation must never insert a model,
save an association, merge a family, enable a brand or mark a drink as Drank. Local lookup works
without a network connection. Online lookup is an explicit action after local results are shown.

## Entry points and scope

| Entry | Initial lookup scope | Destination and cancellation |
| --- | --- | --- |
| Fridge **Scan barcode** quick action | **All Enabled Brands**, shown as text in the scanner/results. The person can explicitly narrow it to an enabled brand. | Open a selected saved record, prepare a new form or attach through a selected existing editor. Cancel returns to the same Fridge navigation state. |
| **Scan barcode** beside the manual-barcode field in an add/edit form | The form's captured brand, shown by name. **Search all enabled brands** is an explicit expansion. | Return a reviewed code or product-field selection to this same draft. Cancel returns to the unchanged draft. |

Place the Fridge action after **Log**, retaining the relative order of Log, Timeline and Random.
Keep the same logical order when the quick actions reflow vertically. This adds no root tab and
does not reorder the Collection toolbar menu. The existing manual-barcode field remains available.
Each scanner surface also exposes **Enter barcode manually**, **Continue manually** and **Cancel**;
manual input must not require camera permission.

Scope describes where Sipped is looking, not where a new record will be saved:

- All-enabled lookup includes enabled brands hidden from the Fridge. Disabled brands are excluded;
  **Search all enabled brands** never enables them. Unresolved brand identities use existing
  navigation recovery instead of being guessed from a name. A lookup miss is always qualified by
  the displayed scope, rather than claiming the product is absent from all preserved data.
- Lookup considers every physical record in that scope, independently of Collection search text,
  status filters, sorting or a saved Smart Shelf. Those view settings are neither inherited nor
  changed. Use [Wishlist presentation rules](OPTIONAL_WISHLIST_FEATURES.md): preserved Wishlist
  records remain discoverable, but the disabled feature's labels and actions remain hidden.
- A single-brand miss offers **Search all enabled brands** before the person chooses whether to
  look online or continue manually. Expanding the lookup never changes an open form's brand.
- For **Add another**, the selected saved record supplies the initial eligible brand. For an
  unknown product entered from Fridge, use `NewDrinkBrandPolicy.request(forFridgeScope:preferences:)`
  to choose the initial brand and available picker choices. Show the destination brand for review.
  A provider's brand text is a suggestion; it cannot create or select a saved brand by itself.
- An editor retains its existing brand-selection permissions: edits and brand-locked entry points
  stay locked; a Fridge new-drink form retains its existing eligible-brand picker. A cross-brand
  barcode match is labelled and requires explicit attachment/field review, never a silent move.
- With no eligible brand, lookup may still run, but preparing a new form shows **Add a brand
  first**, **Manage Brands**, and **Cancel**. Brand creation remains its own explicit saved action.
  Keep a pending code only in the current live session; after brand management, revalidate the
  choices before resuming. Cancellation drops that pending work.
- If eligible brands exist but the desired brand is missing, offer the normal brand-creation flow
  or an explicit choice of another eligible brand. Preserve the pending product values and any
  existing draft through brand management; never interpret provider text as a saved brand ID.

## User journeys

### Find a saved drink from Fridge

1. Choose **Scan barcode**, then scan or enter the printed digits. Validate before searching;
   preserve leading zeroes and use the shared equivalence policy defined by step 2.
2. Pause recognition after accepting a candidate. Search locally in the displayed scope and show
   the result. Even one match requires a choice; scanning never opens it automatically.
3. For several matches, show every matching physical record with its brand, name, size, available
   packaging label, visible status and useful date details. Keep equal names and repeated cans
   separate. Do not infer which physical can is in the person's hand from ranking or recency.
4. Select a record, then choose **Open saved drink** or **Add another**. Revalidate that exact
   record and its brand before acting. A deleted, disabled or ambiguous destination returns to
   recoverable results rather than opening a different record.
5. **Open saved drink** dismisses the scanner, then uses the existing Fridge route. **Add another**
   dismisses it, then opens a new draft for review. **Cancel** at any earlier point returns to
   Fridge without changing drinks or the previous navigation scope/path.

An ambiguous legacy `backupID` must not become an invented unique route. Keep those candidates
visible with an explanation and offer the brand collection for explicit selection using its
existing record-identity handling. Opening or copying a candidate requires an exact, currently
resolved physical record. A barcode or a matching name cannot resolve that ambiguity.

### Prepare a new drink

1. Start from a saved match's **Add another**, or from a scoped local miss. A miss offers
   **Associate with an existing drink**, **Look up online**, **Continue manually**, rescan/manual-code
   entry and scope expansion when applicable. The lookup action explains that it sends the barcode
   to Open Food Facts. Association opens a textual picker of existing physical records within the
   displayed scope, with explicit all-enabled expansion. After exact selection and confirmation,
   dismiss the scanner and open that record's editor with a staged code for review. Cancel the
   picker to return to the scoped miss; cancel the resulting editor to return to Fridge without
   saving. This supports a known drink whose saved record has no barcode yet.
2. An online result is an untrusted product suggestion. Show its source, code, available product
   fields and missing information for review. A code that fails the shared equivalence check or an
   unreadable response is a lookup failure. Invalid optional fields remain unavailable while usable
   fields can still be reviewed. Never substitute a similarly named product.
3. Prepare detached form values from the reviewed result. Carry only approved product information,
   such as name, code, package size and supported nutrition. An **Add another** draft must not copy
   the source can's identities, Drank/Bought dates, ratings, buy-again choice, price paid, favourites,
   private notes, voice note, personal photos or context. Packaging/family, Edition and flavour-tag
   choices remain explicit; identical codes or similar names do not establish them.
4. Show the normal form with editable fields and a visible destination brand and status. Preserve
   the normal new-form defaults for personal fields instead of copying the old log. The current
   form defaults to Drank with a date: the review must make this visible, and scanning itself never
   changes those values or commits them. Unsupported or missing provider nutrition remains an
   unavailable suggestion; never invent zero. Preserve an explicit provider zero. Any existing
   Edition fallback remains separately labelled as a default, not provider-verified information.
   Step 7 owns this distinction and any further explicit-unknown storage decision with step 8.
5. **Save** runs the existing form validation and persistence path. Cancel discards the entire new
   draft, including its staged barcode. **Continue manually** uses the same form, retaining a
   validated code only as a staged field. An invalid code is not carried into the draft.

### Attach a barcode in an existing add/edit form

1. Capture the live form session and its current draft; open its contextual scanner or manual
   entry without constructing a second editor or changing the existing edit-conflict baseline.
2. Validate and check local matches. Keep the existing form as the destination even if a match is
   found elsewhere. Show matching owners as context, then offer **Attach barcode**. A known
   cross-record/cross-brand conflict stays explicit; attachment never merges or removes owners.
3. If the equivalent code is already in the draft, show **Already added** and return without adding
   a duplicate. Otherwise, **Attach barcode** appends the reviewed code to staged values only.
4. Optional product details, whether local or online, require a separate review before applying
   selected fields. Show differing current/suggested values; keep the person's existing values by
   default. Attachment alone changes no name, size, nutrition, brand, status, dates or personal data.
5. Cancel the scanner or product review to restore the draft as it was before that operation,
   including unsaved text, photos and other work. A previously accepted attachment remains an
   ordinary unsaved form edit. Cancel the parent form to discard all its staged changes. Only the
   parent form's **Save** can persist an attachment or accepted product fields.

## States and recovery actions

These are behavioural states, not a requirement to use these exact Swift type names. Every
nonterminal scanner/review state offers **Cancel**. **Continue manually** opens the usual new form
from Fridge or returns to the current form; it never creates a record by itself.

| State | What the person sees | Next action and recovery |
| --- | --- | --- |
| Camera access not yet decided | Explanation of scanning, with manual entry available. | Request permission only after an explicit camera action; allow scanning, or move to the denied state. Manual entry/Continue manually/Cancel remain available. |
| Permission denied or restricted | Camera unavailable, with the reason where known. | **Open Settings** when the system permits changing it; Enter barcode manually, Continue manually or Cancel. Returning from Settings rechecks availability. |
| Unsupported device/platform or unavailable camera | A textual explanation rather than an empty preview. | Enter barcode manually, Continue manually or Cancel; retry camera only when it can become available. |
| Scanning; no code yet | Instructions, current scope and a visible manual alternative. | Keep scanning, enter manually or continue manually. Do not claim a timed-out camera means the product does not exist. |
| Several codes in view | A deliberate candidate selection or instruction to frame one code. | Select one or rescan; never accept whichever callback happens to arrive first. |
| Manual entry | Editable digits and an explicit submit action. | Validate on submit; allow paste, correction, camera when available, or Continue manually. |
| Invalid or unsupported code | Specific validation feedback beside the original input. | Correct the code, rescan or Continue manually without carrying the invalid code. No local lookup, network request or attachment occurs. |
| Local lookup running | Progress with the current code and scope. | Cancel or Continue manually; a scope/input change cancels and replaces the request. A local read failure offers retry and manual recovery, never a false no-match result. |
| One local match | The identified record and explicit action choices. | Fridge: Open saved drink or Add another. Editor: Attach barcode or review suggested fields. Rescan/manual entry/Continue manually remain available. |
| Several local matches | All physical candidates with textual distinctions and any barcode-conflict explanation. | Explicitly select before a record-specific action. Never default to the first row. Rescan/manual entry/Continue manually remain available. |
| No local match | **No saved match in [scope]**, with the code still visible. | Search all enabled brands when narrowed; Associate with an existing drink from Fridge, Look up online, Continue manually, rescan or edit code. An editor can Attach barcode without any provider result. |
| Association target selection | Existing physical records in the displayed scope, with textual search and identifying details. | Explicitly choose and confirm a target to review its editor. Cancel returns to the scoped miss; an empty picker offers scope expansion where applicable or manual creation. |
| Online lookup running | Provider name and progress. | Cancel lookup returns to the previous local-result state; Continue manually is immediate. Cancel the whole flow returns to the origin. Late responses are ignored. |
| Product found | Editable/reviewable suggestions, provider attribution and missing fields. | Accept selected details to prepare/update the draft; attach only in an editor, edit the code, Continue manually or Cancel. No save occurs here. |
| Product not found | Provider has no product for this code, distinct from a connection error. | Continue manually, attach only in an editor, correct/rescan the code, retry deliberately or Cancel. |
| Offline | Local results remain usable; online lookup needs a connection. | Continue manually, attach only in an editor, retry when connected, edit/rescan or Cancel. No automatic persistence or endless retry. |
| Service failure, timeout, throttling or malformed response | A recoverable lookup error; no claim that the product is absent. | Respect retry limits/delays; offer retry when appropriate, Continue manually, editor attachment, code correction/rescan or Cancel. |
| Record or destination brand changed | Explain deletion, disabled brand or unresolved identity. | Refresh local results; explicitly select a valid record/eligible brand, enter manually or cancel. Manage Brands is a separate action, never an automatic enable. |
| Prepared draft | Editable product fields plus the normal brand, status and personal fields. | Save through the parent form, adjust manually, scan again or cancel the form. A save failure preserves the draft; edit conflicts use existing review/recreate handling. |
| Cancelled/dismissed | Original Fridge or parent form restored. | Stop recognition and cancel pending work. No late result may reopen a sheet, change a draft or write data. Start a new session only by another user action. |

## Navigation, lifetime and data ownership

| Existing owner | Contract for the later implementation |
| --- | --- |
| [FridgeHomeView](../Sipped/Views/FridgeHomeView.swift), `quickActionButtons` and `canLogRequest` | Own the Fridge scan session alongside the current Log entry. Hand prepared values to a new form, or a selected association target to its editor, after scanner dismissal. Keep those targets distinct and do not open competing sheets in the same transition. |
| [RootView](../Sipped/Views/RootView.swift), root feature/new-drink presentation | Coordinate with startup cover and existing presented flows. Preserve widget/deep-link brand restrictions and pending routing. Scanner state is transient and is never restored as a startup destination. |
| [NewDrinkPresentation](../Sipped/Models/NewDrinkPresentation.swift) | Reuse eligibility/order policy and captured brand IDs. Evolve the detached presentation payload where needed; do not insert a placeholder `Can` to transport suggestions. |
| [CanFormView](../Sipped/Views/CanFormView.swift), staged values, `makeEditValues`, `save`, `cancelForm` | Keep the form as draft owner and sole drink-save authority. Scanner child presentation returns values only. Retain untouched legacy arrays and the existing conflict, remote-delete and rollback paths. |
| [BrandSearch](../Sipped/Models/BrandSearch.swift) and [BrandTracking](../Sipped/Models/BrandTracking.swift) | Share validated/equivalent barcode matching and exact physical-record resolution. Barcode, product and durable-route identity remain separate. Do not use general text relevance as proof of an exact barcode match. |
| [AppNavigation](../Sipped/Models/AppNavigation.swift) | Open a chosen saved record through validated brand-qualified routes, with the existing collection handling for ambiguous legacy records. Revalidate after scanner dismissal before navigation. |

Keep one active recognition/lookup session per presenting surface. Each asynchronous result belongs
to a session, submitted code and scope; apply it only if all still match and the owning form still
exists. Changing code/scope, leaving the flow or replacing the draft invalidates old results. Pause
recognition while reviewing a candidate; repeated camera callbacks must not stack presentations or
network requests. Backgrounding stops camera work; resuming rechecks permission/availability and
must not replay an accepted result.

The parent retains its unsaved values while a scanner/review child is visible. Queue a Fridge
handoff until scanner dismissal completes; finish or explicitly cancel one child before opening a
conflict, packaging or other form sheet. System dismissal without a confirmed action follows the
same cancellation rules as the visible Cancel action. Dismissal after a confirmed Open/Add another/
association action completes exactly one queued handoff; cancellation clears it. Never reset the
parent draft just to refresh a sheet identity.

Lookup transports only the submitted product code and necessary provider request metadata. Private
notes, photos, recordings, history and brand preferences are not part of that request; camera frames
are not uploaded for product lookup. Keep suggestions and lookup state transient.
[Step 8's persistence contract](BARCODE_PERSISTENCE.md) reuses existing barcode, size and nutrition
fields without durable provenance or a schema change. A scanner does not bypass the existing save
transaction to remember a match.

## Platform and accessibility contract

- Use native camera scanning on supported iPhone/iPad configurations, with runtime support,
  availability and permission checks. Step 4 selects and verifies the concrete implementation.
  macOS, visionOS, simulators and unsupported devices retain manual entry and the same downstream
  validation, lookup, review and cancellation flow; camera availability is never assumed.
- Use visible text for actions, scope, brand, status where enabled, conflicts and error recovery.
  Barcode digits remain selectable/readable text. Colour, animation, haptics or camera outlines
  cannot be the only indication of success or failure.
- Preserve at least 44-point targets, Dynamic Type reflow, VoiceOver labels/hints, keyboard access,
  selected-theme treatment in child views, Reduce Motion and Reduce Transparency conventions.
  Avoid announcing every camera frame; announce a stable accepted result and meaningful errors.
- Restore focus to the entry action or manual-barcode field after cancellation. Keep manual entry
  reachable without aiming a camera. All result actions and recovery paths must be operable using
  VoiceOver and keyboard navigation.

## Acceptance walkthroughs

These are deterministic contract walkthroughs, **not evidence of a running scanner**. Use synthetic
records in an isolated fixture; do not query a real provider for these examples. `012345678905`,
`0012345678905` and `00012345678905` represent equivalent UPC-A/EAN-13/GTIN-14 test forms; step 2
must prove the exact validation/equivalence policy. `5901234123457` is a valid-format unowned test
code in this fixture; `0012345678904` has an invalid check digit.

Fixture: brand A is enabled/visible, B is enabled/hidden and C is disabled. R1 is an A record with
the UPC-A code. Where a row calls for duplicates, add a second physical A record R2 and a B record
R3 with equivalent formats, distinct identities and different visible details. C's R4 must remain
excluded. Each case starts with an independently reset store and navigation/draft snapshot.

| Case | Walkthrough and required result |
| --- | --- |
| Saved, single match | Fridge scan/entry → validate → All Enabled local lookup → R1 → Open saved drink. Only R1 opens; record count, status and all dates remain unchanged. Cancel at any pre-open stage restores the original Fridge scope/path. |
| Saved, another can | Select R1 → Add another → review brand/status/product fields → Save. Exactly one new record with fresh identities appears; R1 and its personal history stay unchanged. Cancel the draft creates nothing. |
| Several physical matches | Add R2/R3; submit any equivalent code → R1/R2/R3 remain distinct and R4 is absent. Require explicit selection; ranking, hidden Fridge visibility and equal names cannot choose a destination. |
| Narrow scope | Editor for A → lookup finds only A candidates; choose Search all enabled brands → include B. The displayed scope changes while the editor's destination brand and unsaved values stay fixed. |
| Ambiguous or stale identity | Duplicate an owner's durable backup ID, delete a selected record, or disable its brand before handoff. Do not open a guessed replacement. Explain the problem and offer refresh/collection/manual recovery. |
| Unknown, provider found | Enter the unowned code → local miss → Look up online with a stubbed product → review → new draft. No model/association exists until Save. Provider brand text and missing nutrition cannot become invented verified facts. |
| Unknown, provider unavailable | Repeat with stubbed not-found, offline, timeout, throttling and malformed results. Each follows its distinct recovery row; manual creation/attachment and cancellation remain possible with zero writes before Save. |
| Known drink without a saved code | From a scoped miss choose Associate with an existing drink → explicitly select a code-less record → confirm → review its editor with the staged code. Save attaches to only that physical record; cancellation creates no association or additional record. |
| Invalid code | Submit the invalid-check-digit code or an unsupported payload → validation message. Local search and provider are never called, no barcode is attached, and correction/manual creation remain available. |
| Existing draft | Type unsaved notes and change a photo → scan → cancel child. All prior edits remain. Repeat → Attach barcode → only staged codes change; repeat equivalent code → Already added. Cancel the parent → persisted data remains unchanged. |
| Cross-brand attachment | A editor finds B owner after expansion → show conflict → explicitly Attach barcode or review selected fields. Keep A's identity/brand and all unapproved fields; do not modify B or merge their records. |
| Late and repeated results | Cancel/change scope while a stubbed lookup waits; release the result afterwards. It cannot mutate/reopen anything. Repeated camera events during review produce one candidate flow and at most one deliberate lookup. |
| Camera and accessibility recovery | Deny permission, simulate unavailable hardware, and enter manually on a non-camera platform. Reach the same lookup/draft flow; verify readable scope/errors, keyboard/VoiceOver actions, large text, focus return and child-view theme. |
| No eligible brands | Empty/disabled-only preferences → scan or enter → choose new draft → Add a brand first. No placeholder record/brand is inserted. Cancel is harmless; an explicitly saved brand enables a revalidated manual/reviewed draft. |
| Save conflict or failure | Apply a reviewed code in an edit draft, then simulate a remote edit/delete or failed save. Use the existing conflict/rollback flow; preserve the draft and never resurrect a deleted identity implicitly. |

The six #295 acceptance criteria map to: user journeys (both uses); the action table (three distinct
intentions); entry/scope rules and duplicate walkthroughs (scope/selection); the state table
(recovery); persistence/lifetime rules and cancellation walkthroughs (no implicit writes); and this
shared document plus the ownership table (handoff to subsequent steps).

## Implementation ownership and verification limits

| Step | Implementation responsibility |
| --- | --- |
| [2 / #296](https://github.com/gale-k/sipped/issues/296) | Shared barcode validation, check digits and equivalent-format policy; lossless legacy handling. |
| [3 / #297](https://github.com/gale-k/sipped/issues/297) | Scoped local matching, explicit physical-record selection and reviewed association behaviour. |
| [4 / #298](https://github.com/gale-k/sipped/issues/298) | Native camera capture, capability/permission checks, interruption and repeated-result handling. |
| [5 / #299](https://github.com/gale-k/sipped/issues/299) | Provider client, attribution, cancellation and distinct not-found/offline/service-error results. |
| [6 / #300](https://github.com/gale-k/sipped/issues/300) | Detached editable suggestions, form attachment, field review and presentation handoffs. |
| [7 / #301](https://github.com/gale-k/sipped/issues/301) | Nutrition units, package size, validation and explicit unknown-versus-default behaviour. |
| [8 / #302](https://github.com/gale-k/sipped/issues/302) | Durable metadata, CloudKit, backup/restore and identity/data-preservation checks. |
| [9 / #303](https://github.com/gale-k/sipped/issues/303) | Automated state/fixture coverage plus camera reliability, accessibility and device verification. |
| [10 / #304](https://github.com/gale-k/sipped/issues/304) | Update this contract and user documentation to the shipped behaviour, final local verification and delivery. |

Step 1 is complete when these decisions cover its acceptance criteria and agree with the current
Fridge/form/navigation ownership. Existing search/navigation tests can substantiate those current
boundaries. Step 2 adds focused canonical matching, input validation and backup-preservation tests;
these do not prove scanner reliability, provider parsing or the later draft integration. Subsequent
steps must turn the remaining walkthroughs into appropriate unit, integration and UI
checks and record actual device evidence. Keep checks local on the Mac, use isolated DerivedData
and profiling output under `/private/tmp`, and distinguish build, install and launch results.
