# Context Insights

Context Insights summarises the moods and occasions saved on individual drank records. One drank `Can` is one consumption log in the current data model.

## Calculations

- Repeated copies of a context value on one log count once.
- Mood percentages use logs containing at least one mood as the denominator. Occasion percentages use logs containing at least one occasion.
- Pairings are every mood-and-occasion combination recorded on the same log.
- Ratings exclude unrated logs. A pairing needs at least three rated logs before it can be named highest rated.
- Usage ties use alphabetical order. Rating ties use usage count and then alphabetical order.

The Stats status, edition, special, and flavour filters are applied before context calculations. Bought and Wishlist filters therefore show no matching consumed context.

## Storage and backups

Current v13 backups store `moodTags` and `occasionTags` arrays. The singular `moodTag` and
`occasionTag` fields remain decodable inside v13 records so values preserved by an earlier app can
migrate into those arrays. Active restore accepts only explicitly scoped v13 ZIP backups; it does
not import backup versions 1–12. Values remain strings so retired or renamed presets continue to
appear on historical records.
