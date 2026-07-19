# Optional Can Features

Each tracking record stores two independent packaging switches:

- **Can Story** (`hasStory`) says that the physical can includes a printed story. Existing records
  default to on so their previous story and Missing Data behaviour are preserved. Turning it off
  preserves any story text, hides the story card, and removes the record from missing-story checks.
- **Can Texture** (`hasTexture`) is a Boolean describing whether the physical can has a textured
  finish. Existing records default to off. Enabled records show a Can texture marker in Can Info.

Both switches are edited in the can add/edit form. They are persisted in SwiftData schema V3 and
included in current ZIP backups. Older version 13 backups remain compatible and receive the same
Story-on and Texture-off defaults when their optional keys are absent.

V3 is an additive lightweight migration from V2. V1 and V2 model declarations remain frozen so an
existing store can be identified and migrated without changing either historical schema checksum.
