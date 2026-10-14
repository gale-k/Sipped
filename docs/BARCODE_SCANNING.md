# Barcode scanning workflow

This guide describes [the barcode feature](https://github.com/gale-k/sipped/issues/2) implemented
through [#303 / PR #313](https://github.com/gale-k/sipped/pull/313), reviewed against main revision
`78f98e447dc32a6351df43bdeea25fc8888c47a0` on 14 October 2026 for
[#304](https://github.com/gale-k/sipped/issues/304). The original workflow was defined in
[#295](https://github.com/gale-k/sipped/issues/295).

Fridge **Barcode** finds saved drinks offline from typed or camera-captured digits. A local miss
can request an optional Open Food Facts suggestion; selected fields become an editable draft.
**Scan or enter a barcode** at the bottom of the drink editor reviews a code or product fields
without losing existing edits. Only the normal editor's **Save** writes drink data.

Detailed guides cover [saved lookup](SAVED_BARCODE_LOOKUP.md), [native capture](BARCODE_CAMERA.md),
[provider requests](OPEN_FOOD_FACTS_LOOKUP.md), [reviewed drafts](BARCODE_DRINK_DRAFTS.md),
[nutrition](BARCODE_NUTRITION.md), and [persistence/backup](BARCODE_PERSISTENCE.md).
Ordinary text search has a separate [Brand-aware Search](BRAND_SEARCH.md) guide.
See [verification evidence and remaining limits](#verification-evidence-and-remaining-limits)
before interpreting automated checks or the small physical trial as wider reliability evidence.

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

The dedicated lookup's **Automatic** format accepts 12, 13 or 14 digits. For eight digits, explicitly
choose the printed **EAN-8** or **UPC-E** format. The exact-only unlabelled eight-digit behaviour
above belongs to ordinary text search; it does not confirm a format in the dedicated lookup.

The search API's optional `barcodeSymbology` provides strict known-format queries for dedicated
barcode lookup: invalid input returns no barcode match, and names/aliases/notes cannot substitute for
barcode identity. An unlabelled saved eight-digit value is not treated as a confirmed match for a
known-format scanner query; a reviewed association can retain its explicitly chosen identity.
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
| **Review barcode only** → **Apply** | Stage the validated code in the already-open add/edit form. | Only that form's draft changes; an existing record changes only after **Save** succeeds. |
| **Review suggested drink** → **Prepare** | Review a provider suggestion and open the normal new-drink form. | Only explicitly accepted fields enter the draft; **Save** creates the drink. |

A Fridge local miss also offers **Associate with an existing drink**. This selects the editor in
which to attach the code; it is not a shortcut around that editor's review and Save.

Recognition, validation, local search, online lookup and cancellation must never insert a model,
save an association, merge a family, enable a brand or mark a drink as Drank. Local lookup works
without a network connection. Online lookup is an explicit action after a local miss. **Add Brand**
is a separate save: a brand deliberately created during review remains in Settings even if the
drink draft is later cancelled.

## Entry points and scope

| Entry | Initial lookup scope | Destination and cancellation |
| --- | --- | --- |
| Fridge **Barcode** quick action | **All enabled brands**, shown in the lookup and results. The person can explicitly narrow it to an enabled brand. | Open a selected saved record, prepare a new form or associate through a selected existing editor. Cancel returns to the same Fridge navigation state. |
| **Scan or enter a barcode** in the bottom Barcode card of an add/edit form | The form's captured brand, shown by name. **Search all enabled brands** is an explicit expansion. | Return a reviewed code or product-field selection to this same draft. Cancel returns to the unchanged draft. |

The Fridge action sits after **Log**, before Timeline and Random, including when the actions
reflow vertically. The editor's Barcode card follows Advanced Metadata and precedes Danger Zone
when that section is present. The existing manual-barcode field remains available.

**Scan with camera** opens a child capture sheet with **Enter digits manually** and **Cancel**,
both returning to the lookup. The lookup shows the scope; the camera child does not select one.
Fridge lookup offers **Continue manually**; contextual lookup offers **Review barcode only** once
the code is valid, or **Cancel** to return to the mounted editor. Manual input needs no camera permission.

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

1. Choose **Barcode**, then **Scan with camera** or enter the printed digits and choose
   **Find saved drinks**. Preserve leading zeroes and select the printed format for eight digits.
2. The camera freezes the first valid candidate. Check its digits/format, then choose **Use barcode**
   to search locally in the displayed lookup scope, or **Scan again**. Even one saved match requires
   a choice; recognition never opens a record automatically.
3. For several matches, show every matching physical record with its brand, name, size, available
   packaging label, visible status and useful date details. Keep equal names and repeated cans
   separate. Do not infer which physical can is in the person's hand from ranking or recency.
4. Select a record, then choose **Open saved drink** or **Add another**. Revalidate that exact
   record and its brand before acting. A deleted, disabled or ambiguous destination returns to
   recoverable results rather than opening a different record.
5. **Open saved drink** dismisses the scanner, then uses the existing Fridge route. **Add another**
   dismisses it, then opens a new draft for review. **Cancel** at any earlier point returns to
   Fridge without changing drinks or the previous navigation scope/path.

A shared legacy `backupID` alone does not block an explicitly selected can. Its physical store ID
and unique sync ID must identify the same current row, with unchanged brand and backup ID. This
selection hint allows the exact can to open without rewriting any identity. A missing physical/sync
identity, duplicate sync owner or stale selection instead offers recovery. Portable routes without
that hint remain ambiguous; a barcode or matching name cannot establish physical-record identity.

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
   unreadable response is a lookup failure. Negative/non-finite optional quantities are omitted;
   incompatible field types or schema fail the response. Never substitute a similarly named product.
3. Choose **Review suggested drink**. Select an enabled saved brand explicitly, review the name,
   and enter/confirm a **single-can** size if accepting size or nutrition. A provider's whole-product
   quantity may describe a multipack and never supplies the can size automatically. Select a supported
   nutrition source/basis and accept each amount separately. **Prepare** opens the ordinary editor
   with detached values. An **Add another** draft must not copy
   the source can's identities, Drank/Bought dates, ratings, buy-again choice, price paid, favourites,
   private notes, voice note, personal photos or context. Packaging/family, Edition and flavour-tag
   choices remain explicit; identical codes or similar names do not establish them.
4. Show the normal form with editable fields and a visible destination brand and status. Preserve
   the normal new-form defaults for personal fields instead of copying the old log. The current
   form defaults to Drank with a date: the review must make this visible, and scanning itself never
   changes those values or commits them. Unsupported or missing provider nutrition remains an
   unavailable suggestion; never invent zero. Preserve an explicit provider zero. Any existing
   Edition fallback remains separately labelled as a default, not provider-verified information.
   [Nutrition review](BARCODE_NUTRITION.md) explains unit conversion, rounding, explicit acceptance
   and the existing storage distinction between missing, defaults and zero.
5. **Save** runs the existing form validation and persistence path. Cancel discards the entire new
   draft, including its staged barcode. **Continue manually** uses the same form, retaining a
   validated code only as a staged field. An invalid code is not carried into the draft.

### Attach a barcode in an existing add/edit form

1. Capture the live form session and its current draft; open its contextual scanner or manual
   entry without constructing a second editor or changing the existing edit-conflict baseline.
2. Validate and check local matches. Keep the existing form as the destination even if a match is
   found elsewhere. **Review barcode only** reviews the code without product fields. A known
   cross-record/cross-brand conflict stays explicit; attachment never merges or removes owners.
3. Choose **Apply** in **Review drink** to stage the reviewed values. The append policy silently
   skips a code already represented by the same validated GTIN; it does not add a duplicate or show
   a separate “Already added” banner. Existing legacy strings remain untouched.
4. **Review product details** on a saved match or **Review suggested drink** on a provider result
   opens the field review. A differing non-empty current name is kept by default; contextual size
   acceptance starts off, and each nutrition amount requires acceptance. Only selected fields change.
   Barcode-only review changes no name, size, nutrition, brand, status, dates or personal data.
5. Cancel the scanner or product review to restore the draft as it was before that operation,
   including unsaved text, photos and other work. A previously accepted attachment remains an
   ordinary unsaved form edit. Cancel the parent form to discard all its staged changes. Only the
   parent form's **Save** can persist an attachment or accepted product fields.

## States and recovery actions

These are user-visible states rather than Swift type names. **Cancel** leaves the current child
without applying its values. **Continue manually** opens the usual new form from Fridge; contextual
lookup instead offers **Review barcode only** for valid input. Neither creates a record by itself.

| State | What the person sees | Next action and recovery |
| --- | --- | --- |
| Camera access not yet decided | System permission request after **Scan with camera**, if hardware is supported. | Allow camera access or use **Enter digits manually** / **Cancel** to return to lookup. |
| Permission denied or restricted | Camera unavailable, with the reason where known. | **Open Settings** when permitted, or return to manual input. Returning from Settings requires **Resume scanning** or retry to recheck permission and availability. |
| Unsupported device/platform or unavailable camera | Manual lookup, or a textual unavailable state rather than an empty preview. | Enter digits manually or Cancel; retry only where the camera can become available. |
| Scanning; no code yet | Instructions to frame one barcode and a visible manual alternative. | Keep scanning or return to manual input. The scope remains in the parent lookup; camera delay does not mean the product is absent. |
| Several codes in view | The adapter requests one recognized item and freezes the first valid candidate for review. | Check digits before **Use barcode**; **Scan again** and frame one code if needed. No lookup happens before confirmation. Real two-code optical behaviour remains untested. |
| Manual entry | Editable digits, **Printed format** and **Find saved drinks**. | Validate on submit; paste, correct, or use camera when available. Fridge can continue manually; an editor can review a valid barcode only. |
| Invalid or unsupported code | Specific validation feedback beside the original input. | Correct or rescan. Fridge can continue manually without the invalid code; contextual barcode-only review stays disabled. No local lookup, network request or attachment occurs for invalid input. |
| Local lookup running | Progress with the current code and scope. | Cancel or use the available manual path; a scope/input change invalidates old results. A local read failure offers retry and manual recovery, never a false no-match result. |
| One local match | The identified record and explicit action choices. | Fridge: **Open saved drink** or **Add another**. Editor: **Review product details** or **Review barcode only**. No online lookup action is shown for a saved match, regardless of connectivity. |
| Several local matches | All physical candidates with textual distinctions and any barcode-conflict explanation. | Explicitly select before a record-specific action. Never default to the first row. Rescan, edit digits or use the manual path. |
| No local match | **No saved match in [scope]**, with the code still visible. | Search all enabled brands when narrowed; Associate with an existing drink from Fridge, Look up online, Continue manually, rescan or edit code. An editor can Review barcode only without any provider result. |
| Association target selection | Existing physical records in the displayed scope, with textual search and identifying details. | Explicitly choose and confirm a target to review its editor. Cancel returns to the scoped miss; an empty picker offers scope expansion where applicable or manual creation. |
| Online lookup running | Provider name and progress. | Cancel online lookup returns to local results. Fridge can Continue manually; an editor can Review barcode only. Cancel the whole flow returns to the origin. Late responses are ignored. |
| Product found | Editable/reviewable suggestions, provider attribution and missing fields. | Accept selected details to prepare/update the draft; attach only in an editor, edit the code, Continue manually or Cancel. No save occurs here. |
| Product not found | Provider has no product for this code, distinct from a connection error. | Continue manually, attach only in an editor, correct/rescan the code, retry deliberately or Cancel. |
| Offline | Local results remain usable; online lookup needs a connection. | Continue manually, attach only in an editor, retry when connected, edit/rescan or Cancel. No automatic persistence or endless retry. |
| Timeout | **Online lookup timed out. Check your internet connection and try again, or continue manually.** | Retry deliberately or take the manual path. A timeout does not establish whether connectivity or the provider caused the delay. |
| Service failure, throttling or malformed response | A recoverable lookup error; no claim that the product is absent. | Respect retry limits/delays; offer retry when appropriate, Continue manually, editor barcode review, code correction/rescan or Cancel. |
| Record or destination brand changed | Explain deletion, disabled brand or unresolved identity. | Refresh local results; explicitly select a valid record/eligible brand, enter manually or cancel. Manage Brands is a separate action, never an automatic enable. |
| Prepared draft | Editable product fields plus the normal brand, status and personal fields. | Save through the parent form, adjust manually, scan again or cancel the form. A save failure preserves the draft; edit conflicts use existing review/recreate handling. |
| Cancelled/dismissed | Original Fridge or parent form restored. | Stop recognition and cancel pending work. No late result may reopen a sheet, change a draft or write data. Start a new session only by another user action. |

## Navigation, lifetime and data ownership

| Owner | Current responsibility |
| --- | --- |
| [FridgeHomeView](../Sipped/Views/FridgeHomeView.swift), `quickActionButtons` and `canLogRequest` | Own the Fridge scan session alongside the current Log entry. Hand prepared values to a new form, or a selected association target to its editor, after scanner dismissal. Keep those targets distinct and do not open competing sheets in the same transition. |
| [RootView](../Sipped/Views/RootView.swift), root feature/new-drink presentation | Coordinate with startup cover and existing presented flows. Preserve widget/deep-link brand restrictions and pending routing. Scanner state is transient and is never restored as a startup destination. |
| [NewDrinkPresentation](../Sipped/Models/NewDrinkPresentation.swift) | Carry detached reviewed values and captured brand IDs using the existing eligibility/order policy. No placeholder `Can` transports suggestions. |
| [SavedBarcodeLookupView](../Sipped/Views/SavedBarcodeLookupView.swift) and [SavedBarcodeLookup](../Sipped/Models/SavedBarcodeLookup.swift) | Own submitted code/scope, detached matching results, explicit selection and identity revalidation. Contextual results return to the mounted editor. |
| [BarcodeCaptureSession](../Sipped/Models/BarcodeCaptureSession.swift) and [BarcodeScannerView / BarcodeScannerSession](../Sipped/Views/BarcodeScannerView.swift) | Own capture permission/availability, one accepted candidate, synchronous camera stop, and explicit resume/retry. |
| [OpenFoodFactsLookupSession](../Sipped/Models/OpenFoodFactsLookupSession.swift) | Own transient provider presentation requests and invalidate stale completions independently of cached suggestions. |
| [BarcodeDraftReviewView](../Sipped/Views/BarcodeDraftReviewView.swift) | Review brand/name/single-can size and nutrition; return accepted values through **Prepare** or **Apply**, without saving a drink. |
| [CanFormView](../Sipped/Views/CanFormView.swift), staged values, `makeEditValues`, `save`, `cancelForm` | Keep the form as draft owner and sole drink-save authority. Scanner child presentation returns values only. Retain untouched legacy arrays and the existing conflict, remote-delete and rollback paths. |
| [BrandSearch](../Sipped/Models/BrandSearch.swift) and [BrandTracking](../Sipped/Models/BrandTracking.swift) | Share validated/equivalent barcode matching and exact physical-record resolution. Barcode, product and durable-route identity remain separate. Do not use general text relevance as proof of an exact barcode match. |
| [AppNavigation](../Sipped/Models/AppNavigation.swift) | Open a chosen saved record through a validated brand-qualified route plus the exact physical selection hint. Revalidate after scanner dismissal; offer recovery when identity no longer resolves. |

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

## Platform and accessibility

- Native capture uses VisionKit on supported iOS devices, excluding Mac Catalyst, with runtime
  support, availability and permission checks. macOS, Mac Catalyst, simulators and unsupported
  hardware retain manual entry. Simulator capture fixtures test state transitions, not optics.
- Actions, scope, brand, conflicts and recovery have visible text. Captured/result digits remain
  readable/selectable; the typed field has a stable **Printed barcode** accessibility label.
  **Prepare** and **Apply** expose the fuller labels **Prepare draft** and **Apply choices**.
- The lookup, capture recovery, review and editor use the selected app theme. Local UI journeys
  and screenshots cover keyboard entry and selected large-text layouts, including wrapping full
  digits and the **Review drink** title. Those checks are not an exhaustive theme/platform matrix.
- Spoken VoiceOver labels, reading order, announcements and focus return have not been tested
  on the phone. Keep these explicit verification tasks; source labels and simulator assertions
  do not establish screen-reader usability. Manual entry remains reachable without aiming a camera.

## Acceptance walkthroughs

These are deterministic contract walkthroughs, **not evidence of a running scanner**. Use synthetic
records in an isolated fixture; do not query a real provider for these examples. `012345678905`,
`0012345678905` and `00012345678905` represent equivalent UPC-A/EAN-13/GTIN-14 test forms covered
by the parser/matching tests. `5901234123457` is a valid-format unowned test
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
| Shared legacy backup ID | Give distinct records the same backup ID but unique sync/store IDs. Explicit selection opens/copies only the chosen current physical record without rewriting identities. |
| Ambiguous or stale identity | Duplicate a sync ID, delete a selected record, or disable its brand before handoff. Do not open a guessed replacement. Explain the problem and offer refresh/collection/manual recovery. |
| Unknown, provider found | Enter the unowned code → local miss → Look up online with a stubbed product → review → new draft. No model/association exists until Save. Provider brand text and missing nutrition cannot become invented verified facts. |
| Unknown, provider unavailable | Repeat with stubbed not-found, offline, timeout, throttling and malformed results. Each follows its distinct recovery row; manual creation/attachment and cancellation remain possible with zero writes before Save. |
| Known drink without a saved code | From a scoped miss choose Associate with an existing drink → explicitly select a code-less record → confirm → review its editor with the staged code. Save attaches to only that physical record; cancellation creates no association or additional record. |
| Invalid code | Submit the invalid-check-digit code or an unsupported payload → validation message. Local search and provider are never called, no barcode is attached, and correction/manual creation remain available. |
| Existing draft | Type unsaved notes and change a photo → scan → cancel child. All prior edits remain. Repeat → Review barcode only → Apply → only staged codes change; repeat an equivalent code → no duplicate added. Cancel the parent → persisted data remains unchanged. |
| Cross-brand attachment | A editor finds B owner after expansion → show conflict → Review barcode only or Review product details → Apply selected values. Keep A's identity/brand and all unapproved fields; do not modify B or merge their records. |
| Late and repeated results | Cancel/change scope while a stubbed lookup waits; release the result afterwards. It cannot mutate/reopen anything. Repeated camera events during review produce one candidate flow and at most one deliberate lookup. |
| Camera and accessibility recovery | Deny permission, simulate unavailable hardware, and enter manually on a non-camera platform. Reach the same lookup/draft flow; check readable scope/errors, keyboard entry, large text and child-view theme. Spoken VoiceOver/focus return require a separate physical trial and remain unverified. |
| No eligible brands | Empty/disabled-only preferences → scan or enter → choose new draft → Add a brand first. No placeholder record/brand is inserted. Cancel is harmless; an explicitly saved brand enables a revalidated manual/reviewed draft. |
| Save conflict or failure | Apply a reviewed code in an edit draft, then simulate a remote edit/delete or failed save. Use the existing conflict/rollback flow; preserve the draft and never resurrect a deleted identity implicitly. |

The original #295 acceptance criteria map to the user journeys (both uses), explicit actions,
entry/scope and duplicate rules, recovery states, persistence/lifetime boundaries, and ownership
table. The evidence below records implementation checks separately from these expected outcomes.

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

## Verification evidence and remaining limits

Implementation steps #295–#303 are closed; #304 consolidates documentation and delivery evidence.
The app source below was delivered in [PR #313](https://github.com/gale-k/sipped/pull/313), merge
`78f98e4` (tree equivalent to tested commit `9eae09e`). Exact commands, suites, success markers,
device details and cleanup evidence are in the
[14 October delivery verification](BARCODE_RELIABILITY_VERIFICATION.md#14-october-delivery-verification).
Earlier step-specific verification files retain their original dates and limitations.
The [#304 documentation review](BARCODE_RELIABILITY_VERIFICATION.md#14-october-documentation-review-304)
records the documentation checks and repeated successful build/install/launch of the unchanged app.

| Evidence | Recorded outcome | Boundary |
| --- | --- | --- |
| 14 October, local macOS tests, Xcode 27.0 (27A266a) | 19 focused suites: 266 executed, 265 passed, one optional live-provider smoke skipped, zero failures; `TEST SUCCEEDED`. | Fixture/parser/persistence coverage; the skipped live request is not a pass. |
| 14 October, local iOS resource tests | Four camera-session tests passed; `TEST SUCCEEDED`. | Camera ownership/lifetime with controlled inputs, not optical recognition. |
| 14 October, iPhone 17 Pro Max simulator, iOS 26.5 | Ten selected UI journeys passed in one run; `TEST SUCCEEDED`, with screenshots inspected. | Earlier 35 distinct UI journeys passed across runs/retests, not one all-35 green run. Injected capture does not prove camera accuracy. |
| 14 October, physical iPhone 17 Pro Max (`iPhone18,2`), iOS 27.0.1 (24A446) | App 1.0 (2): local `BUILD SUCCEEDED`, separate install succeeded, separate launch succeeded. | Deployment proof for the final app source; no new optical trial on that date. |
| 12 October, user-reported camera sample on the phone | Three cans, three attempts each: nine captures, no reported failures, roughly three seconds per capture; occasional repositioning to remove glare. Captured digits reported correct. | Per-can digits/formats/sizes, label condition, counts by lighting condition and individual timings were not recorded. This is a small qualitative sample. |
| 12–13 October, user-reported flow checks | Saved matching/repeat scans, cancel, background/resume, permission/manual entry, large text, provider result review and save/cancel/relaunch reported working. Updated timeout guidance and **Continue manually** confirmed on 13 October. | Provider completeness and whole-flow timing were not measured per product. The camera privacy indicator reportedly remained for about one second after cancel. |

Still unverified: two barcodes together in a real camera view; spoken VoiceOver and focus order;
broader format/package/lighting coverage; individual provider/whole-flow timings; and live two-device
CloudKit convergence. Local persistence, backup/restore and remote-edit fixtures run without live
CloudKit and cannot establish convergence. See [persistence boundaries](BARCODE_PERSISTENCE.md)
and the [full trial record](BARCODE_RELIABILITY_VERIFICATION.md) before planning additional trials.

Two recovery details from the phone checks matter when repeating them:

- Removing one digit is not necessarily invalid: `5060335635174` is valid EAN-13 and
  `506033563517` is a different valid UPC-A. Use `123` for an incomplete-code case or
  `5060335635175` for a bad checksum. Neither should start lookup.
- A saved match has no **Look up online** button even with a connection. To test online failure,
  use a valid code with **No saved match**, then request online lookup. A timeout can occur without
  a specific offline error; its guidance offers retry or **Continue manually** without guessing the cause.

All verification stays local on the Mac, with isolated DerivedData and profiling output under
`/private/tmp`. Before any later app delivery, record the exact relevant commands/results and
separate physical build, install and launch evidence. Stage intended paths only, preserve unrelated
work such as `default.profraw`, and remove task-owned temporary artifacts after recording results.
