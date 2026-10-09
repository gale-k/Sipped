# Reviewed barcode drink drafts

Implemented for [#300](https://github.com/gale-k/sipped/issues/300), step 6 of the
[barcode workflow](BARCODE_SCANNING.md). Barcode suggestions are transient values, never placeholder
drinks. No drink, packaging relationship or tag is created until the ordinary drink editor saves.

## Prepare a new drink

1. Open Fridge → Barcode and scan or type the printed code. Saved matches remain local first.
2. After a local miss, explicitly choose **Look up online**, then **Review suggested drink**.
3. Choose an enabled saved brand by its stable identity. Provider brand text is shown only as
   context; it never selects, creates, merges, enables or renames a brand.
4. Edit the proposed name and choose **Use this name**. Missing names stay empty for manual entry.
5. Check the label for one can’s size. Enter whole millilitres and choose **Use this size**. A
   provider’s whole-product amount, including a multipack total, is never inferred as the can size.
   Leaving size off keeps the editor’s ordinary brand default; check that default before saving.
6. Optionally review [nutrition](BARCODE_NUTRITION.md): choose the matching source, inspect its
   per-can totals and select each amount explicitly. Missing values are not zero; rounding is shown.
7. Choose **Prepare** on **Review drink** (VoiceOver: **Prepare draft**). The normal editor shows
   accepted fields, source attribution, source page and ODbL link. Every field stays editable.
   Choose Edition, flavour and packaging yourself.
8. **Save** uses existing validation and the normal transaction. Cancel creates nothing. A failed
   Save keeps the editable draft and rolls back changes; successful Save locks repeated taps while
   the sheet dismisses, so one action creates one physical can.

If the brand is missing, **Add Brand** opens the established focused brand editor over the review.
Its explicit Save uses the verified preferences transaction and stable new brand ID. The review’s
edited name, size and barcode stay intact underneath. Cancelling brand creation preserves them too.
Fridge manual/reviewed new forms also expose **Add Brand** inside the normal editor after you have
started typing. Saving there retains the draft and selects the newly saved enabled stable brand.
Existing records, Add another’s fixed destination and scoped widget forms do not gain a brand-creation
or identity-change action. The existing brand-switch rules clear brand-owned tags and packaging
choices when you explicitly change destination; other staged fields stay intact.
Confirmed sizes are retained as explicit overrides, including values equal to a preset, so changing
the destination brand cannot silently replace a reviewed size with that brand’s default.

Saving the brand is an independent confirmed action: it remains in Settings even if the drink is
later cancelled. A disabled new brand cannot be used until explicitly enabled.

## Theme consistency

Lookup input, saved matches, association choices, provider results and recovery sections use the
active Sipped theme's card and text colours. Camera capture/recovery, draft review, nutrition
choices, nested Add Brand and the ordinary can editor inherit the presenting screen's resolved
theme. This preserves both global themes and brand themes when scanning from a brand editor.

## Scan while editing

**Scan or enter a barcode** is available in the **Barcode** card at the bottom of new and existing
forms, after **Advanced Metadata** and above **Danger Zone** when editing. Reviewed source facts,
nutrition summaries and size warnings remain in **Barcode suggestions** near the top.
It opens the same local-first lookup scoped to the editor’s brand. Expansion to all enabled brands
is explicit. A contextual result cannot move the record to the product owner’s brand or open/edit
that owner. Choose **Review product details**, **Review suggested drink**, or **Review barcode only**.

The review displays current name and size. A conflicting nonempty name defaults to Keep; replacing
name or size requires explicitly selecting that field. **Apply** (VoiceOver: **Apply choices**)
assigns only accepted facts into the mounted editor. Other text, notes, photos, ratings, dates,
staged tags and packaging choices
remain there. Cancel at either child sheet returns without applying suggestions. New online replies
cannot assign editor fields directly; cancellation/generation guards remain in the lookup session.

Applying a barcode appends to the staged manual-code list, retaining legacy entries and prior codes.
An equivalent GTIN is not appended again. Removing or changing old codes remains an explicit edit in
Advanced Metadata. Existing edit revision/conflict checks still run on Save, and a conflict review
can be cancelled without discarding this draft.

## Another physical can and nutrition

Fridge **Add another** retains only factual name, size, catalogue context and the reviewed barcode.
It creates fresh physical/sync/backup identities on Save. Ratings, personal notes, photos, voice notes,
price paid, dates, favourites, buy-again choice and drinking history are not copied from the match;
the editor uses its ordinary new-record defaults. No packaging variant, flavour or Edition is inferred.

Raw nutrition is never applied directly. [Reviewed nutrition](BARCODE_NUTRITION.md), implemented
for #301, requires explicit source/size selection and checked unit/basis conversion. Each accepted
amount becomes an ordinary per-can override; missing values preserve the existing default behaviour.
Attribution is visible while preparing/editing the draft; these steps add no persistent provider/
provenance schema, backup or sync fields.
The existing-field round trips and concurrent-delete rules are documented in
[barcode persistence](BARCODE_PERSISTENCE.md).

## Local verification

`BarcodeDrinkDraftTests` covers missing values, multipack totals, explicit name conflicts, confirmed
sizes, lossless legacy-code append and stable brand identity. `BarcodeDrinkDraftUITests` uses isolated
durable stores and synthetic provider replies for cancel, multipack correction, failed Save/retry,
repeated Save, partial and single-can results, brand creation before/after entering the editor,
large text, explicit field replacement, retained edits and Add another.
Existing lookup, provider/session, scanner, edit-conflict and widget tests protect other entry points.
Exact commands and observed results are recorded in [verification](BARCODE_DRINK_DRAFTS_VERIFICATION.md).
