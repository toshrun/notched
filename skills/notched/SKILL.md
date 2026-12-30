---
name: notched
description: Reads a Mac display's notch, hole, and screen-corner outline with its trust label, through Swift, the notched command line, or the notched-mcp server. Use when code draws against, hides behind, or avoids the notch, or needs the real cut-out shape or the safe area under it.
---

# Notched

Notched gives the outline of a display's cut-out (notch or hole) and its screen corners, with a `status` that says how far to trust it. The skill is checked against the command line and the MCP server by a test, so every name below exists.

## When to use

- Drawing, masking, or placing content around a notch or hole, or along a rounded screen corner.
- Needing the cut-out shape as a path, points, or covered-pixel fractions, not the rectangle macOS reports.
- Checking whether a drawn shape follows the outline.
- Not for the safe area alone: `safeAreaInsets` and the reported rectangle say where macOS keeps content out, never where the glass ends.

## Get an outline

Start with the one command that says what applies to this Mac: `notched doctor --json` (MCP tool `doctor`). It names the profile, its `status`, what that status is good for, and the one next step.

### Swift

`import Notched`, then `ScreenShape(for:)` or `ScreenShape.builtIn` gives the cut-out in points with a `trust` on every value:

- `systemReported`: the rectangle macOS reports; never the real outline.
- `seed`: a starting point, not a measurement.
- `measured(errorPixels:)`: a measured profile; `errorPixels` is its largest 95% contour error in panel pixels.

 `docs/screen-shape.md` and `docs/swift.md` have the calls. The `Operations` functions in `NotchedTools` are what the command line and the server call.

### Command line

Add `--json` for a document a program reads. `doctor`, `show`, `transform`, `validate-shape`, `report`, and `models` print the same JSON as the MCP tool of the same operation. Exceptions: `identify --json` with no profile for a cut-out also has `ok: false` and exits 4, where `list_displays` has `ok: true`; `export --format svg`, `coverage-png`, and `rows` have no tool; `export --format coverage` is indented where `get_coverage` is compact.

- `notched doctor --json`: which profile applies, its status, the next step.
- `notched identify --json`: active displays and their matching profiles (macOS).
- `notched show PROFILE --json`: a profile's status, error figures, shape.
- `notched export PROFILE --format svg-path --json`: the outline as an SVG path; `--format points`, `--format svg`, `--format coverage`, `--format coverage-png`, `--format rows` give other forms; `--offset=PX` grows it.
- `notched transform --from SPACE --to SPACE --json X,Y`: moves points between panel, framebuffer, and point spaces.
- `notched validate-shape PROFILE --path D --json`: how far a drawn shape departs from the outline.
- `notched report --json`: what macOS reports, the outline macOS reports included, never the real outline (macOS).
- `notched models --json`: which Mac models have profiles; documentary only.

Other commands: `notched compare` sets a profile against a record, `notched validate` checks profile files, `notched contribute` opens the form that sends a profile, `notched design` is design work on the contour, `notched fit`, `notched target`, and `notched reduce` are for measuring, `notched release-assets` writes release files, `notched compare-profiles` measures two profiles of one display against each other, `notched receive` checks a submitted profile for a maintainer, `notched mcp` starts the server. `--profiles DIR` adds a folder of profiles; `--no-seeds` leaves seeds out.

### MCP

Run `notched mcp` or `notched-mcp`; `--profiles DIR` adds profiles and `--root DIR` limits the paths a tool may read. Tools:

- `doctor`: start here.
- `list_displays`: active displays and their profiles (macOS).
- `get_profile`: status, error figures, shape.
- `get_coverage`: covered fraction of each pixel for a mode.
- `export_path`: the outline as `svg`, `svg-path`, or `points`.
- `transform`: points between coordinate spaces.
- `validate_shape`: a drawn shape against the outline.
- `get_reported_geometry`: what macOS reports (macOS).
- `models`: catalogued models and their best profile.

`docs/agents.md` has the arguments and result shapes.

## Trust labels

Every result that comes from a profile carries `status` and `authoritative`.

- `reported`: only what macOS reports, a rectangle; never the real outline. `authoritative` is false.
- `seed`: a starting point (probe, hand fit, imported mask). `authoritative` is false.
- `measured`: reduced from a measurement, with error figures. `authoritative` is true.
- `corroborated`: measured and confirmed by a second session. `authoritative` is true.
- `validated`: corroborated, and the method's error confirmed against an artefact of known shape. `authoritative` is true.

`trust` on `report` and `get_reported_geometry` is `systemReported`; on `transform` it is `computed`, arithmetic on the geometry given.

## Never present a seed as measured

- Say "seed" or "not measured" wherever a `seed` or `reported` outline appears, and carry the `status` with the geometry.
- Present an outline as the real one only when `authoritative` is true.
- When `doctor` says `seed`, say so and give its `next` step (`docs/measuring.md`); do not round it up.

## Install

Claude Code reads a skill from `~/.claude/skills/notched/SKILL.md`: from a clone, `mkdir -p ~/.claude/skills && ln -s "$PWD/skills/notched" ~/.claude/skills/notched`. For another agent, give it this file. The `notched` command must be on the `PATH` (`docs/install.md`).
