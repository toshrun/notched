# Design rules

The house rules NotchFit and Notched Measure follow, numbered so a review cites one ("R3"). Colours, radii and type sizes come from the Rigging design library, Notched's identity (`docs/design/rigging/`, with the nine approved frames in `docs/design/frames/`). `vendor/Rigging` vendors the library's `RiggingNotched.swift` unedited, once, for both apps; `RiggingVendor.pin` records which: the version and the file's SHA-256 as one literal. A colour, radius, or type size in an app is a library value, never a literal: tests fail a colour literal, a system colour (`.primary`, `Color.black`), a radius literal, a type size literal, a system text style (`.font(.caption)`), amber, a shadow, a lit edge, a copy that differs from `docs/design/rigging/RiggingNotched.swift`, and a copy that changed without its version. A test draws a card at the notch and reads its pixels: `#000000` inside, a ring of one width and colour on all four sides, nothing outside it, and a toast that is not black. The same test reads the rim of a keycap, of an unselected chip, and of every preview's well: one point, one colour, on all four sides.

Change a value: take the library's new `RiggingNotched.swift` and `VERSION` into `docs/design/rigging/`, copy both into `vendor/Rigging`, and update `RiggingVendor.pin` (the version, a colon, the SHA-256) in the same commit.

What the library lacks, all in `vendor/Rigging/Sources/Rigging/NotchedDesign.swift`:

- `Size.glyph` (7): a checkmark inside a stage dot is an icon, not text. The other `Size` values mirror library `Typography` sizes (caption 11, secondary 12, body 13, heading 15, title 20); a test checks each against the vendored file.
- `Size.stageText` (22) and `Size.stageHint` (17): the instruction and the question line on Notched Measure's measurement stage, read from about 50 cm in a dark room. The library's largest sizes are 20 and 15.
- `NotchCard.referenceNotchRadius` (8.5): the library's reference notch radius, for R8, until a display's profile supplies its own. `NotchCard.padding` is the library's `Space.s4` (16), and a card at the notch takes its padding and its rounding from that one value.

One exception, outside the library by design:

- The greys on Notched Measure's measurement stage (`space.grey` in `PanelWindow.swift`: the background, the ring, the text, and the progress bar) are measurement values, set in the display's own colour space for what the eye must and must not see during a trial. They are not design colours and do not come from the library.

| # | Rule |
|---|---|
| R1 | Full black (`#000000`) is only a card attached to the notch (`hudFill`), the measurement stage, and a screen preview (`stageNotch`), where black is the thing shown. The apron NotchFit draws round the notch (`FitColour.apron`) is that same `stageNotch`: it extends the notch on the screen being fitted. Everything else is the library's softer surfaces: Notched Measure's window is the library's window colour, and dark with its title bar, sheets and menus whatever the system's appearance. A card attached to the notch has an even one-point ring (`hudEdge`) and no shadow. No lit edge, no hard drop edge, no one-sided bar. |
| R2 | No card in a card. A card holds rows, chips, and keycaps; a surface inside it is a fill (`hudFillButton`, `hudTag`, `hudKey`), never a second card. A rim inside a card is even, one point on all four sides, and only where a fill alone would not show its edge: a preview's well, black on the black card (`hudEdge`), an unselected chip (`hudEdge`), and a keycap (`lineKeycap`). |
| R3 | Chips are centred: label centred in its capsule, capsules centred as a row. |
| R4 | Keycaps are uniform: one radius (`Radius.code`), one size (`Size.caption`), one fill (`hudKey`), one even one-point rim (`lineKeycap`), whatever the key. |
| R5 | A state colour always sits beside its word. Colour alone never says done, current, failed, or saved. |
| R6 | A selected row or chip has the library's selected fill (`hudFillSelected`) over all of it: a faint fill, never an accent bar along one edge and never a block that outranks its card. A chip that only names a choice (Width, Circular) is filled with the accent when selected, as the frames draw it. |
| R7 | One accent: the library's violet (`hudBtnAccent`, `accentFill`, and `stageOutline` for a line on the stage or an outline). `hudTagAccent` fills a notice or tag, `hudTagAccentText` is its text. State colours are the library's: failed `stateFailed`, capped `stateDecision`, passed `hudStatePassed`, a vernier bar `stateRunning`. No amber: the library's warm yellow (`stateYou`) reads as amber and is not used. |
| R8 | A card at the notch rounds from the notch: its radius is the notch's own radius plus the card's padding (`NotchCard.radius`), and `fitCard` applies that same padding. A card away from the notch (the toast) uses `Radius.window`. Buttons, chips, and tags are capsules, fully round at any height (library `RULES.md` section 4). A notice and a corner's chip, which hold more than one line, use `Radius.chip` (10); keycaps `Radius.code` (6), a preview `Radius.row` (8). |
| R9 | Type sizes come from `Size`, which mirrors the library's `Typography`, or from a `Typography` style itself (`caption`, `section` in Notched Measure); a new size is a library size, or a named exception above. No system text style. |
