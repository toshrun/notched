# Approved screens

Every screen of the Notched app, drawn on 31 December 2026, as SVG and PNG at twice its size. They replace the layouts of `docs/design/frames/`. Copies only: do not edit or redraw one here. A newer drawing replaces the file, with the same name, in a pull request of its own.

What a screen does stays as it is unless this page or the issue that builds it says otherwise. Names, dates and numbers in a drawing are examples. Where a drawing or this page differs from `docs/design/rules.md` or `docs/design/frames/`, the drawing and this page win, and the pull request that builds the screen changes the rule and its test.

## How it works

- Notched fills in what it knows, and asks for a yes. The fit starts from the saved fit, else a published profile, else the box that macOS reports.
- The fit has three steps: Notch, Screen corners, Save. On the usual path each is one press of Return.
- Width, lower corners, shoulders and the corner's shape belong to the Notch step. Adjust moves through them, and their values can be left as they are.
- Left and right are one number, always. Nothing sets them apart.
- "Does the yellow line follow the notch?" is asked with the line round the real notch at the top of the screen and the card under it. A small picture never stands in for it.

## Words

- A screen shows what is so and what to do. Anything else is behind Details or More, or left out.
- A title, at most one short line, and the buttons. A label is the shortest clear word: Finder, Settings, Save, Open, Details, More.
- No file name or path outside Details. Hand fit, not Seed. Edge check, not Visual check.
- A number is written with its unit, no space: 370px, R 76px.

## Buttons and keys

One violet button on a card, at the right end of the row, and it is Return's. Every other button is plain. The x at the top right closes a card, so no card shows an esc keycap; the key still works.

A letter has one meaning on every screen:

| Key | Means |
|---|---|
| Return | the violet button |
| Backspace | Back |
| R | Start over, or Fit again |
| A | Adjust |
| F | Finder |
| C | Check again |
| L | Export logs |
| M | Measure again |
| S | Remove, on the card that asks. In an edge check, Step |
| N | Doesn't fit |
| Space | Skip |
| G, H, D | Gap, Hidden, Doubled, in an edge check |
| Q | stop here, on the measurement stage |
| 1 to 5 | on the home screen's Details: Notch, Screen corners, Edge check, Measure, Results |

A button that is Return's shows the Return keycap, not its letter.

## Colour

A colour names a part or a state, and its word is always beside it.

| Colour | Value | Means |
|---|---|---|
| yellow | `#ffe500` | the notch, its box, the fitted line, a hand fit |
| cyan | `#78dce8` | the lower corners, the display |
| pink | `#e98bda` | the shoulders, the glass |
| violet | `#b5a6f2` | the screen corners, the observer, an edge check, and as a fill the one main button |
| green | `#a9dc76` | done, ready, published, fits |
| red | `#ff6188` | failed, or a removal |
| grey | | optional, or a plain fact |

The grey under the line is `#55555c` in the app, so that a gap of one pixel shows against the black. The drawings show it darker; the value here is the one to build.

A screen uses these colours and the library's, and no others.

## Parts

Each is drawn in one place in the app, and every screen uses that one.

- Card: 600pt wide. Window: Measure 640pt, Report and Inspector 760pt. The measurement stage is black.
- Keycap: 24 × 20pt whatever its key, wider only for a word. Its mark is drawn, never a font's own arrow.
- Chip: 22pt high, icon 12pt, one or two words. A tick is done, a ring optional, a cross failed.
- Button: 32pt high, 14pt at the word's side, 8pt at the keycap's side.
- Icon tile: 28 × 28pt, corner 8.
- Details and More: a chevron and the word, closed at first.
- Icon: one style everywhere, round ends, lines 1.5pt thick, with 2pt of room inside its tile. The same meaning has the same icon: a tick for done, a cross for failed.
- Text beside a chip is centred on the chip. A card is as high as what it holds, with no empty band.
- A chip and the title beside it never say the same thing.
- No text under 11pt.

## Screens

| Where | Drawings |
|---|---|
| Home | `home`, `home-details`, `home-seed`, `home-corners-two`, `home-published`, `home-profile`, `home-neither`, `home-results-files`, `home-measure-in-progress`, `home-screen-corners-unavailable` |
| Home, when it cannot fit | `home-no-notch`, `home-hole-stated`, `home-no-built-in-display`, `home-scaled` |
| Fit, Notch | `notchfit-box`, `notchfit-corners`, `notchfit-shoulders`, `notchfit-detail` |
| Fit, Screen corners | `screen-corners`, `screen-corners-bottom`, `screen-corners-alone-review`, `notchfit-saved-corners` |
| Fit, Save | `review`, `notchfit-toast`, `saved-matches`, `saved-differs`, `notchfit-quit-card` |
| Fit, a camera hole | `notchfit-hole-place`, `notchfit-hole-size`, `notchfit-hole-review` |
| Fit, stopped | `notchfit-edge-lid-closed`, `notchfit-edge-none-reported`, `notchfit-edge-scaled-display-mode`, `paused`, `paused-lid` |
| A published outline | `see-it` |
| Edge check | `notchfit-edge-check-question`, `notchfit-edge-check-what`, `notchfit-edge-check-summary` |
| Results | `results`, `results-none`, `results-one`, `results-every`, `results-many`, `results-long-name`, `results-notice`, `results-unreadable`, `results-asking` |
| Measure | `measure`, `measure-details`, `display-row-states`, `measure-measure`, `measure-more`, `measure-between-blocks`, `measure-probe-between-blocks`, `measure-display-changed`, `measure-display-back`, `measure-display-profile` |
| Measure, the stage | `measure-stage`, `measure-display-gone`, `paused-display-back` |
| Report | `report`, `report-details`, `report-failed`, `report-reducing`, `report-empty` |
| Inspector | `inspector`, `inspector-empty` |
