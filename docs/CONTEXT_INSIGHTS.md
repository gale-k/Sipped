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

Backup format version 12 stores `moodTags` and `occasionTags` arrays. Older singular `moodTag` and `occasionTag` values are retained as migration fallbacks, so version 11 and earlier backups continue to import. Values are stored as strings so historical retired or renamed presets remain visible.
