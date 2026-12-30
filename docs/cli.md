# Command line

For anyone with `notched` installed ([Install](install.md)) who wants the one command for a job. Start with `notched doctor`; the `Advanced` commands below are for designing with an outline, measuring one, and maintaining the catalogue. Every command takes `--json` except `mcp`, and none needs Screen Recording permission. `notched help` followed by a command shows its options; [`agents.md`](agents.md) has the JSON documents, [Exit statuses](#exit-statuses) the one table of exit statuses, and [`recipes.md`](recipes.md) answers longer questions.

Profile-based recipes below use the synthetic test profile in `vectors/`, which describes no real display, so they run on any Mac from the repository root.

## Everyday

| Command | Does | Recipe |
|---|---|---|
| `identify` | Lists each display, the rectangle macOS reports, and any published profile (macOS) | `notched identify` |
| `doctor` | Names this Mac's profile, what it is good for, and the next step, and on this Mac the display outline macOS reports (corners, notch, and its offset from the auxiliary areas); exits 4 (no profile) unless the display has no cut-out (stated by the catalogue, or only reported by macOS) | `notched doctor` |
| `report` | Prints what macOS reports about the built-in display as a record, the outline macOS reports included (macOS) | `notched report --out record.json` |
| `compare` | Sets a profile's box against the rectangle macOS reports, edge by edge | `notched compare PROFILE` |
| `show` | Summarises a profile: key, status, errors, shape | `notched show vectors/profile-synthetic-seed.json` |
| `validate` | Checks profiles, records (reported-geometry and visual-check), and catalogues against the schemas and the digest; `--profiles DIR` also checks a visual-check record against its profile, found by id and digest, or else by id alone (`profile-mismatch` when only an earlier digest is found, `profile-not-found` when no profile has the id) | `notched validate vectors/profile-synthetic-seed.json` |
| `contribute` | Validates a profile, then opens the "Submit a profile" form with its digest and validation filled in, and the display when this Mac is the profile's; posts nothing | `notched contribute vectors/profile-synthetic-seed.json --no-open` |
| `export` | Writes the outline as SVG, SVG path data, or points, or a coverage raster | `notched export vectors/profile-synthetic-seed.json --format svg-path --offset 8` |

`PROFILE` is a profile id that `identify` lists, or a file path, on `compare`, `show`, `export`, `design`, and `validate-shape`; a seed's id works too, read from the seeds folder unless `--no-seeds` is given (`--seeds DIR` reads `DIR` instead; both together exit 2); leave it out for this Mac's best profile, which the command names on standard error ([details](agents.md#profile-id-or-file-path)).

## Advanced: design

| Command | Does | Recipe |
|---|---|---|
| `design` | Segments, offsets by two methods, a ring, a smooth union, clearance, and fits | `notched design vectors/profile-synthetic-seed.json --offsets 4,8` |
| `transform` | Moves points between panel-px, framebuffer-px, display-pt, and global-pt | `notched transform --from panel-px --to display-pt --geometry 3024x1964,3024x1964,1512x982 1512,64` |
| `validate-shape` | Compares a drawn shape, or a picture of it (macOS), with a profile's outline | `notched validate-shape vectors/profile-synthetic-seed.json --image vectors/shape-outline-synthetic.png --ink 000000` |

`design --blend PX` sets the smooth union's blend radius (8 px when omitted).

## Advanced: measuring and maintenance

| Command | Does | Recipe |
|---|---|---|
| `fit` | Opens Notched.app at the notch fit; exits 3 when no Notched.app is found, and names the command that builds it (macOS) | `notched fit` ([Build Notched](checking.md#build-notched)) |
| `target` | Draws the frames a camera session photographs | Takes a session file: [`contributing-profiles.md`](contributing-profiles.md) |
| `reduce` | Reduces observer trial logs or a camera session to a profile | Takes a session's logs: [`measuring.md`](measuring.md) |
| `models` | Which catalogued Mac models have profiles and records | `notched models --markdown` |
| `release-assets` | Writes, or checks, the release files of every published profile | `notched release-assets --out assets` |
| `compare-profiles` | Measures how far two profiles of one display are apart, where, and by how much each figure differs; says `agrees` at 1.5 px or less | `notched compare-profiles NEW.json` ([Reviewing profiles](reviewing-profiles.md)) |
| `receive` | Takes the profile out of a submitted form's text, checks it, compares it with the published one in use, and with `--into DIR` writes it and the `preferred.json` entry | `scripts/receive-profile.sh N` ([Reviewing profiles](reviewing-profiles.md)) |
| `mcp` | Runs the MCP server over standard input and output; `--root DIR` limits the files a client may name | `notched mcp` ([MCP server](mcp.md)) |

## Exit statuses

One table, for every command. `--json` failures print `{"ok": false, "error": CODE, "message": TEXT}`.

| Status | Means | `error` | Commands |
|---|---|---|---|
| 0 | ok | none | all; `doctor` and `identify` also for a display with no cut-out |
| 1 | failed: an unreadable or invalid file, a profile id or file not found or invalid, no display | `file`, `profile`, `display` | all |
| 2 | usage: a command line the parser or the command refuses | `usage` | all |
| 3 | `validate-shape`: the shape is outside the tolerance, a result, not a failure: `ok` is `true` and `within` is `false`. `fit`: no Notched.app is found, a failure: `ok` is `false` and there is no `error` | none | `validate-shape`, `fit` |
| 4 | no profile for the built-in display (`doctor`, `identify`: a display that has a cut-out) | `no-profile` | `doctor`, `identify`, `show`, `compare`, and `export`, `design`, `validate-shape` when given no PROFILE and the built-in display has none |

Exit 4 is one answer with one set of JSON keys, `ok` false, `error` `no-profile` and `message`, for example `{"ok": false, "error": "no-profile", "message": "no profile published for Mac15,13"}` from `doctor` and `identify`; the text of `message` varies by command: `show`, `compare`, `export`, `design` and `validate-shape` say `no profile for the built-in display (Mac15,13) among the published profiles or in the profile directories`. `show`, `compare`, `export`, `design` and `validate-shape` print only that, when given no profile and the built-in display has none (they do not check for a cut-out: a built-in display with no profile is exit 4, whether or not it has one). `doctor` and `identify` print their report as well, with those three keys in it, so the report is never lost. `reduce --json` carries `error` and `message` when it fails, as every failure does; a successful camera-session `reduce --json` also has an `error` key, the profile's error figures, so read `ok` first, never the presence of `error`.

## Sample output

`notched doctor` on a MacBook Air 15-inch (M3), which has no published profile (exit status 4):

```
This Mac: Mac15,13, panel 2880×1864, macOS 26.5.2 (25F84)
Profile: none published for Mac15,13
Good for: The outline falls back to the rectangle macOS reports, which has square corners and is not the real shape; nothing here is measured.
Next: Fit it by hand: notched fit
```

On a Mac whose catalogued sources state a hole (`Mac17,10` to `Mac17,13`) while macOS reports a rectangle and no profile matches, `doctor` and `identify` keep the rectangle and do not call it a notch: the kind is unknown (`cutout.kind` is `"unknown"` in `--json`, `unknown` stays `false` because a source states a cut-out, trust stays `systemReported`), and one line names the sources and says a hole fit is the next step (`Next: A source describes a hole (sixcolors-review) and a hole fit is the next step: notched fit`). `--json` adds `statedKind` (`hole`) to `cutout`, whose `sources` then name the sources that state it, only when this applies. The exit status stays 4. A Mac whose source states a notch, or one with a matching profile, reads as before, and the outline `ScreenShape` gives is unchanged.

On the Mac itself (not with `--record`), `doctor` adds the display outline macOS reports, between the first and the profile line, and `--json` adds an `outline` key after `safeAreaTop`:

```
Outline: reported by macOS (bezelPath, build 26C62, scale 1.000), largest fit deviation 0.13 px
Screen corners: top left superellipse R 71.2 n 4.0; top right superellipse R 71.2 n 4.0; bottom left square; bottom right square
Notch: x 1327.0...1697.0 px, depth 64.0 px; left shoulder superellipse R 16.7 n 3.7; right shoulder superellipse R 16.7 n 3.7; left lower notch superellipse R 23.6 n 2.4; right lower notch superellipse R 23.5 n 2.4
Notch vs macOS areas: left 0.0 px, right 0.0 px
```

The outline is `reported`: it never changes the profile's status or the exit status. The fits printed here are the ones NotchFit stores in a seed it saves from the outline, under `fits` of the `macos-bezel-path` measurement ([definition](definition.md#panel)). When it cannot be read, one `Outline: not read (reason)` line stands in.

`notched transform --from panel-px --to display-pt --geometry 3024x1964,3024x1964,1512x982 1512,64`:

```
756.000,32.000
```

`notched validate-shape vectors/profile-synthetic-seed.json --image vectors/shape-outline-synthetic.png --ink 000000`:

```
within: largest distance 0.464 px from synthetic-seed (tolerance 0.500)
  bottom 0.000 px
  corner-left 0.464 px
  corner-right 0.464 px
  side-left 0.354 px
  side-right 0.354 px
traced 864 vertices; 1 ink area, largest traced
note: the profile's status is seed: this compares against an outline that is not authoritative
```

`notched release-assets --out assets`, then `--check assets`:

```
Mac17,2-3024x1964-hand-fit-2026-11-07: 4 files
ok: assets holds a complete, unchanged release set
```
