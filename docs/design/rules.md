# Design rules

The house rules NotchFit and Notched Measure follow, numbered so a review cites one ("R3"). Colours, radii and type sizes come from the Rigging design library, Notched's identity (`docs/design/rigging/`, with the nine approved frames in `docs/design/frames/`). `vendor/Rigging` vendors the library's `RiggingNotched.swift` unedited, once, for both apps; `RiggingVendor.version` and `.sha256` record which. A colour, radius, or type size in an app is a library value, never a literal: tests fail a colour literal, amber, a shadow, a lit edge, a copy that differs from `docs/design/rigging/RiggingNotched.swift`, and a copy that changed without its version.

Change a value: take the library's new `RiggingNotched.swift` and `VERSION` into `docs/design/rigging/`, copy both into `vendor/Rigging`, and update `RiggingVendor` (version and SHA-256) in the same commit.

What the library lacks, all in `vendor/Rigging/Sources/Rigging/NotchedDesign.swift`:

- `Size.glyph` (7): a checkmark inside a stage dot is an icon, not text. The other `Size` values mirror library `Typography` sizes (caption 11, secondary 12, body 13, heading 15, title 20); a test checks each against the vendored file.
- `NotchCard.referenceNotchRadius` (8.5) and `NotchCard.padding` (16): the library's reference notch radius and the cards' padding, for R8, until a display's profile supplies its own radius.

| # | Rule |
|---|---|
| R1 | Full black (`#000000`) is only a card attached to the notch (`hudFill`), the measurement stage, and a screen preview (`stageNotch`), where black is the thing shown. Everything else is the library's softer surfaces. A card attached to the notch has an even one-point ring (`hudEdge`) and no shadow. No lit edge, no hard drop edge, no one-sided bar. |
| R2 | No card in a card. A card holds rows, chips, and keycaps; a surface inside it is a fill (`hudFillButton`, `hudTag`), never a second card with its own border. |
| R3 | Chips are centred: label centred in its capsule, capsules centred as a row. |
| R4 | Keycaps are uniform: one radius (`Radius.code`), one size (`Size.caption`), one fill (`hudFillButton`), whatever the key. |
| R5 | A state colour always sits beside its word. Colour alone never says done, current, failed, or saved. |
| R6 | A selected row has a thin accent rule (`hudBtnAccent`), not a filled block. |
| R7 | One accent: the library's violet (`hudBtnAccent`, `accentFill`). `hudTagAccent` fills a notice or tag, `hudTagAccentText` is its text. No amber. |
| R8 | A card at the notch rounds from the notch: its radius is the notch's own radius plus the card's padding (`NotchCard.radius`). A card away from the notch (the toast) uses `Radius.window`; controls and notices share `Radius.chip` (10), keycaps `Radius.code` (6), a preview `Radius.row` (8). |
| R9 | Type sizes come from `Size`, which mirrors the library's `Typography`; a new size is a library size, or a named exception above. |
