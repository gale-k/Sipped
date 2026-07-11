# Home Base Expeditions

Home Base is an optional, local preference that changes expedition wording only. Sipped does not request location permission, infer a home from the device or collection, or synchronise this preference through iCloud.

## Stable identity and legacy packs

Countries use stable identifiers in the form `country:GB`, based on ISO region codes. Broader app-owned regions use identifiers such as `region:europe`. Display names and aliases are resolved centrally, so changing visible copy or a pack title does not change identity.

Schema-v1 expedition packs continue to use `countryOrRegion`. Recognised legacy values such as `United Kingdom`, `UK`, and `USA` resolve to stable identifiers at presentation time. The imported JSON, stored pack, ZIP backup, and export remain unchanged. Unknown values remain visible as pack metadata but cannot be selected as Home Base and use neutral wording.

The Settings picker offers recognised locations found in imported geographic packs. A previously selected valid location remains available if its source pack is removed. New and upgraded installations begin at **Not Set**.

## Matching rules

- An expedition and Home Base with the same stable identifier are an exact home match.
- A country in the selected home region is a home-region match.
- A regional expedition containing the selected home country is a home-region match.
- Two recognised locations without those relationships are away from home.
- Missing, unknown, retired, or malformed geography uses neutral wording.
- An unset or unsupported stored Home Base uses neutral wording.

Country-to-region membership is explicit and deterministic in the app catalogue. It is not inferred from translated text, pack order, device locale, GPS, IP address, or App Store region.

## Data integrity

Selecting, changing, or clearing Home Base only causes SwiftUI presentation to be recalculated. It does not modify drinks, statuses, dates, ratings, notes, acquisition countries, tags, global drink associations, expedition packs, item contents, or progress.

Availability and acquisition remain separate concepts. A foreign expedition never causes Sipped to claim that a drink was imported, bought abroad, or found on holiday unless the drink's own saved data supports that statement.
