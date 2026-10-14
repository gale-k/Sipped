# Open Food Facts product lookup

Implemented for [#299](https://github.com/gale-k/sipped/issues/299), step 5 of the
[barcode workflow](BARCODE_SCANNING.md). From Fridge → Barcode, find saved drinks first.
When the selected scope has no saved match, **Look up online** requests a product suggestion.
No request occurs at launch, during camera capture, on a local match, or merely from typing/opening
a drink editor. The editor's contextual barcode lookup can also request online suggestions explicitly
after a local miss.

## Suggestions and recovery

The result displays optional product name, provider brand text, the printed package quantity,
and the normalized **whole product** amount/unit. A whole product can be a multipack; it is
never automatically treated as one can. Missing fields stay missing. Provider brands do not
select, enable or create a Sipped brand. Data may be incomplete, wrong or for another market.

The v3.6 nutrition input sets retain source, preparation state, basis (`100ml`, `100g`, `serving`,
etc.), serving quantity/unit, and available caffeine/taurine/sugars values, units and modifiers.
Values remain raw suggestions; zero is distinct from missing. Negative or non-finite quantities
are omitted. Aggregated/computed nutrition is not substituted for missing input sets. No unit
conversion, per-can totals, rounding, default filling or inferred serving size happens here.
Field review/form application is implemented in [Reviewed barcode drafts](BARCODE_DRINK_DRAFTS.md) (#300).
The subsequent [nutrition review](BARCODE_NUTRITION.md) converts only supported, explicitly selected
input sets for a confirmed single-can size. The lookup itself never converts or applies values.

| Outcome | Meaning and recovery |
| --- | --- |
| Found | Matching product identity verified; display optional suggestions and attribution. |
| Not found | HTTP 404 with matching code, `status: failure`, `result.id: product_not_found`, no product. Manual entry remains available. |
| Offline | Connectivity unavailable/interrupted; saved lookup, association and manual entry remain usable. |
| Timeout | Request exceeded its bound. The message asks the person to check their internet connection and retry, or continue manually; it does not identify the cause as definitely offline or provider failure. |
| Rate limited | HTTP 429 or local request budget reached; show wait time, preserve manual entry. |
| Service unavailable | HTTP 5xx or another transport failure; retry explicitly, never treat as absence. |
| Invalid response | Invalid identity, malformed/oversized/incompatible JSON, unexpected HTTP status, or incompatible supported schema. No product is accepted. |

Cancel online lookup, editing/submitting input, changing scope or local records, opening the
camera, choosing association, and dismissing the sheet invalidate the presentation request.
Cancellation is separate from every product outcome. An old response cannot overwrite the
current scan or reopen a dismissed flow. **Continue manually** still stages only the validated
barcode through the existing editor, and its ordinary Save is the only model write path.

## API, transport and bounded memory

The production client uses `GET https://world.openfoodfacts.org/api/v3.6/product/{code}.json`
with exactly these requested fields:

```
code,product_name,brands,quantity,product_quantity,product_quantity_unit,nutrition,schema_version
```

Both envelope and product codes must agree with Sipped's canonical GTIN-14 identity. Returned
eight-digit provider codes are interpreted as EAN-8; confirmed UPC-E requests first expand to
UPC-A. Non-zero GTIN-14 packaging indicators are retained. Provider normalization cannot grant
a different code local identity. Unlabelled eight-digit inputs cannot start this lookup.

Supported success results are `success`/`success_with_warnings`, `result.id: product_found`,
with no errors. A present schema version must be 1004 (v3.6). Unknown additive fields/nutrients
are ignored; incompatible supported field types fail closed. `product_quantity` supports both
the documented numeric string and the number observed in staging. It is not a can-size promise.

`OpenFoodFactsURLSessionTransport` uses an ephemeral cookie/credential/cache-free session per
request, `Accept: application/json`, and `User-Agent: Sipped/1.0 (+https://github.com/gale-k)`.
Request timeout is 12 seconds; total resource timeout is 20 seconds. Responses are limited to
128 KiB while streaming, even without Content-Length. All early exits invalidate the session
and cancel unread bytes. Redirects are rejected, including redirects to other product databases.
There are no automatic retries, uploads, remote images, background refreshes or contributions.

`OpenFoodFactsRepository` coalesces simultaneous equivalent GTIN requests. Cancelling one waiter
does not cancel other waiters; cancelling the last waiter cancels transport and invalidates that
job's token. Late cancelled results cannot populate the cache or complete a replacement job.
The process-wide memory cache contains at most 32 entries; oldest insertion is evicted at capacity.
Found suggestions expire after 10 minutes; verified not-found expires after 60 seconds. Neither is
authoritative. Offline, timeout, service and invalid-response failures are never cached as absence.

The current documented product-read limit is 15 requests/minute/IP. The repository permits at
most 15 new transport starts per rolling minute (coalesced/cached requests do not spend a start).
HTTP 429 sets a shared cooldown from Retry-After seconds or an HTTP date; missing/invalid headers
use 60 seconds. The UI reports the remaining cooldown on explicit retry. Other clients sharing
an IP can still cause a provider limit. No request waits in an automatic retry queue.

## Privacy and attribution

Only the public barcode and necessary request metadata leave the device. Saved records, chosen
scope/brand, notes, photos, drinking history and collection identifiers never enter a request.
Raw provider suggestions have no SwiftData context and are not persisted, exported, backed up or synced.
Explicitly accepted name/barcode, confirmed single-can size and individually accepted converted
nutrition amounts become ordinary editable fields and can persist through the editor's normal Save.
Those fields participate in normal backup/restore and sync; raw responses and source attribution
remain transient. See [reviewed nutrition](BARCODE_NUTRITION.md) and
[persistence boundaries](BARCODE_PERSISTENCE.md), including the unverified live-sync boundary.
The bounded cache is memory only and the transport has no disk cache. The provider still sees
normal connection metadata, including the client's IP address.

Every displayed result/recovery includes **Data from Open Food Facts · ODbL**, linking to the
provider's data/licence page; found results also link to the verified product's source page.
The database is under ODbL and individual contents under the Database Contents License. Images
are CC BY-SA and may include other rights, but this feature does not request, display, cache,
export or import remote images. Attribution is shown during lookup/review; the current saved drink
and backup schema do not retain a durable provider/provenance record. Ordinary backup support is
not a public provider-catalogue redistribution feature or a claim that such redistribution has been
assessed against the provider's licence obligations.

Primary references were checked during implementation on 4 October 2026. The API introduction
(v3.6, custom User-Agent and 15 product reads/minute/IP) and data/image licence page were rechecked
on 14 October for the documentation review; the remaining schema references retain their original
implementation-check date.

- [API introduction, versions, staging, User-Agent and rate limits](https://openfoodfacts.github.io/openfoodfacts-server/api/)
- [v3 OpenAPI](https://openfoodfacts.github.io/openfoodfacts-server/api/ref-v3/) and [source schemas](https://github.com/openfoodfacts/openfoodfacts-server/tree/main/docs/api/ref/schemas)
- [Schema/version change log](https://openfoodfacts.github.io/openfoodfacts-server/api/ref-api-and-product-schema-change-log/)
- [Provider barcode normalization](https://openfoodfacts.github.io/openfoodfacts-server/api/ref-barcode-normalization/)
- [Data/image licences](https://openfoodfacts.github.io/openfoodfacts-server/api/tutorials/license-be-on-the-legal-side/)

Verification evidence and exact local commands: [lookup verification](OPEN_FOOD_FACTS_LOOKUP_VERIFICATION.md).
For the later timeout phone check and final integrated local/device results, see
[barcode reliability verification](BARCODE_RELIABILITY_VERIFICATION.md).
