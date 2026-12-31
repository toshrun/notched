# Approved frames

`docs/design/screens/` replaces the layouts below. These stay for the rules that still cite them.

The nine approved frames of the redesign, as SVG and PNG. They show the finished look and layout, and `docs/design/rigging/` holds the values they are drawn with. Copies only: do not edit or redraw one here.

Frame 08 carries one correction made here: Export logs and Reduce selected end at the report's right edge, in line with Export profile, as the app draws them, and "Capped" has its space before "at". Its PNG is rendered from the SVG with `rsvg-convert -z 2`. A newer copy keeps this correction unless the source already has it.

| Frame | Shows |
|---|---|
| `notched-01-measure` | Notched Measure |
| `notched-02-fit-box` | Notch fit, Box |
| `notched-03-fit-corners` | Notch fit, Corners |
| `notched-04-fit-review` | Notch fit, Review |
| `notched-05-edge-scaled` | Notch fit, on a scaled display mode |
| `notched-06-edge-no-notch` | Notch fit, on a display with no notch |
| `notched-07-saved-toast` | The toast after a seed is saved |
| `notched-08-measure-report` | Notched Measure, Report |
| `notched-09-measure-inspector` | Notched Measure, Inspector |

Where a frame and shipped behaviour differ, behaviour wins, and the pull request says so.

`docs/design/rigging/` is Rigging, the shared design library, at version 68: its rules (`RULES.md`), the generated Notched colours and sizes (`RiggingNotched.swift`, `rigging.tokens.json`), and the icon set (`icons.json`).

| Copied from | At | Files |
|---|---|---|
| the design drafts | `6b72afe` | the frames |
| the Rigging library | tag `rigging-v68` (`5df5542`) | `docs/design/rigging/` |

A newer version replaces every file from the same source in one pull request, with this table.

`RULES.md` leaves out the library's notes on who decided a rule and when; a newer copy leaves them out too.
