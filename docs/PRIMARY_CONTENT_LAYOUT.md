# Primary Content Layout

Sipped's card-oriented pages use one responsive width contract. The source of truth is
`SippedPrimaryContentLayout` in `Sipped/Theme/PrimaryContentLayout.swift`; feature views must not
copy its dimensions into local `.frame(maxWidth:)` or padding calls.

## Contract

- The outer content lane fills compact devices and stops growing at 680 points.
- The lane is centred in wider iPad and macOS windows.
- Primary page content uses 28-point horizontal insets inside that lane, leaving a maximum visible
  card width of 624 points.
- Page sections use the shared spacing and card-style tokens where applicable.
- The width cap is an outer-lane value. Do not substitute the 624-point inner content width in a
  view frame.

## Adding a page

Apply the full layout modifier to the content stack inside a `ScrollView`:

```swift
ScrollView {
  LazyVStack(spacing: SippedPrimaryContentLayout.sectionSpacing) {
    // Feature cards belong here.
  }
  .sippedPrimaryContentLayout()
}
```

Use `.sippedPrimaryContentWidth()` only when a container already owns the shared horizontal
padding, such as a grid whose inset must be applied separately. Use `.sippedPrimaryCardStyle()` for
ordinary primary cards rather than recreating the Settings card fill, border, or corner radius.

These modifiers keep iPhone layouts fluid while preserving identical content edges across iPad and
resizable macOS windows. Changing the shared width later therefore updates every participating
screen together.

Settings destinations add a shared hierarchy, picker and action layer on top of this geometry. See
[Settings presentation contract](SETTINGS_PRESENTATION_CONTRACT.md) before adding or changing a
Settings page.

## Exceptions

Dense editors and compact modal workspaces can use a different numeric width only when the shared
reading-page lane would harm their interaction. Add a nearby
`sipped-primary-layout-exception: reason` comment explaining that decision. The source audit in
`PrimaryContentLayoutTests` rejects page-sized numeric caps without this marker, so new screens
cannot silently introduce a competing width.

Exceptions should stay local to the editor or modal and must not be reused as alternate page-layout
tokens. When uncertain, start with `.sippedPrimaryContentLayout()` and validate the result on a
compact iPhone, a wide iPad, and a resized macOS window.
