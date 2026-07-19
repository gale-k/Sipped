# Collection Import archive

The previous Collection Import implementation is intentionally excluded from the active app. Its
complete UI, parser, conflict handling, tests, documentation, and history are preserved on the
remote branch `archive/import-collection` at pre-removal commit
`c3763d2531c80ba21751e5c729f31cd73cf0a74c`.

## Active restore boundary

Sipped now restores only ZIP backups whose root `collection.json` is version 13 and contains an
explicit valid backup scope. Raw JSON, versions 1–12, and scope-less archives fail before any model
or preference mutation. Catalogue packs and expedition packs remain separate supported formats.

Removing the old feature did not migrate or delete SwiftData records. Drinks, tags, ratings, logs,
images, favourites, shelves, contexts, and expedition relationships that already exist remain
ordinary Sipped data regardless of how they were originally created.

## Revisiting the archived implementation

Fetch the branch and inspect it directly:

```text
git fetch origin archive/import-collection
git switch --detach origin/archive/import-collection
```

Create a new normally named development branch before changing it. Do not delete or force-update
`archive/import-collection`, and do not copy the archived importer wholesale into the active branch.
Any future redesign must re-evaluate file provenance, supported versions, identity rules, backup
separation, migrations, and current persistence tests before reintroducing user-facing behaviour.
