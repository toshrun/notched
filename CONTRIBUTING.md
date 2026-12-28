# Contributing

For contributors who build, test, release, or check Notched on hardware. Profiles and reported records are data, not code: [`docs/contributing-profiles.md`](docs/contributing-profiles.md) covers making and submitting them, and [`docs/reviewing-profiles.md`](docs/reviewing-profiles.md) what a reviewer checks.

Notched is a Swift package, with Notched Measure and the Notched app (its NotchFit module included) as packages of their own in `apps/Measure` and `apps/NotchedApp`. It builds with Swift 6.0 or later (Xcode 16 or its Command Line Tools on macOS); the portable modules and the command line also build on Linux. The samples in `Examples` are a package of their own too. Format with `swift format format -i -r Sources Tests Examples`; `swift format lint --strict -r Sources Tests apps Examples` must print nothing.

## Tests

Continuous integration (`.github/workflows/ci.yml`) runs on pull requests and on pushes to `main`. Its jobs: `lint` (the format lint above and `sh -n` on every shell script, in the `swift:6.0.3` container), `linux` (the test suite in a release build, in the same container, then the release files written and checked), `macos` (the test suite, the examples, both apps, then the release files written and checked), `macos-floor` (the package, its tests, the examples and the Notched app built, not run, with Xcode 16.0 on the `macos-15` image: Swift 6.0 and the macOS 13 deployment target, the stated floor), `commits` (pull requests only: checks the sha256 of go-template's `scripts/check-commits.sh`, `scripts/check-attribution.sh` and `scripts/git-hooks/commit-msg`, copies kept in this repository byte for byte as pinned in `ci.yml`, then checks every commit message and the added lines for attribution; a change to a copy moves its sha256 in `ci.yml` in the same pull request), and `assets-compare` (the Linux and macOS release files must be byte for byte the same). Release builds run the synthetic measurement tests about 100 times faster than debug builds. To run the macOS job's steps locally, on macOS:

```sh
swift test -c release
swift test --package-path Examples -c release
sh scripts/measure-check.sh
(cd apps/NotchedApp && swift build && swift test)
swift run -c release notched release-assets --out release-assets
swift run -c release notched release-assets --check release-assets
(cd release-assets && shasum -a 256 -c SHA256SUMS)
```

Notched Measure needs Xcode, not only the Command Line Tools: its SwiftUI macros plugin ships in Xcode. `sh scripts/measure-check.sh` builds and tests it when the active developer directory has the plugin and otherwise prints one `measure: skipped` line and exits 0; it prints `measure: built and tested` when it runs.

To run the `linux` job's steps, run the same `swift test -c release` and the three release-assets lines (with `sha256sum -c`) in the `swift:6.0.3` container, for example:

```sh
docker run --rm -v "$PWD":/src:ro swift:6.0.3 bash -c 'cp -r /src /tmp/a && cd /tmp/a && rm -rf .build && swift test -c release && swift run -c release notched release-assets --out release-assets && swift run -c release notched release-assets --check release-assets && (cd release-assets && sha256sum -c SHA256SUMS)'
```

The blocks leave out the artifact uploads, the check that the tests left the `Notched` and `Notched Measure` folders absent, and the `lint` and `assets-compare` jobs.

After changing a file under `Sources/NotchedProfiles/Profiles` or `Catalogue`, run `sh scripts/embed-profiles.sh`: the library carries a compiled-in copy, and `EmbeddedDataTests` fail when it differs from the files. Every test passes on both. The `Examples` tests run `mask-png` on a generated image and render NotchHalo's view offscreen; with `NOTCHED_SNAPSHOTS=DIR` set they save those images in `DIR` to look at. The NotchFit module's tests render its HUD, Review card, and toast the same way, saving them with `NOTCHFIT_SNAPSHOTS=DIR`. The shared design library is vendored in `vendor/Rigging` (see `docs/design/rules.md`). The README and design guide's Swift programs are type-checked against the built modules, and every command in `docs/recipes.md` is run and its output compared with the page. Four tests are skipped unless `NOTCHED_ROW_MASK` is set (see the hardware checks). `NOTCHED_ROW_MASK` replaces the variable of the earlier name, which is no longer read: with only the earlier variable set, the four tests skip without a message. The typed-space tests run `swiftc -typecheck` against the modules the build just made, so they need `swiftc` on the path.

`.gitattributes` merges `CHANGELOG.md` by keeping both sides' lines, so two pull requests adding a line under Unreleased do not conflict. After a merge, read the Unreleased section for a line kept twice or a heading repeated.

## Documentation pictures

`Tests/Support/BezelPathFixture.swift` is Apple's real display outline the outline tests read: the element dump of `NSScreen.bezelPath` from a Mac17,2 (macOS 27.3, build 26C62), transcribed as it was printed. Its `corner`, `lowerCorner` and `shoulder` rows are this repository's fit of that path. Nothing writes the file; a path from another Mac or build is added beside it, not over it.

`sh scripts/docs-images.sh` (macOS only) regenerates every picture under `docs/images/`; `sh scripts/docs-images.sh DIR` writes them to `DIR` instead. The NotchFit and NotchHalo screens are rendered offscreen from their views by tests that write only when `NOTCHED_DOC_IMAGES` names a folder, so nothing is shown on screen and no Screen Recording is needed. The other pictures are `notched` output, cropped or reduced with `sips`. Two runs on one Mac and macOS build give byte-identical files; another macOS build can rasterise text differently. Keep each picture under 1 MB, and give it alt text that says what it shows.

## Dependencies

Notched has one remote dependency, swift-argument-parser, pinned in four `Package.resolved` files: the root package, `Examples`, `apps/Measure` and `apps/NotchedApp`. Dependabot updates only the GitHub Actions; it does not update the Swift packages, because its updater runs on Linux, where the three packages that use `NotchedMac` cannot resolve. To move the pin, on macOS, update all four in one commit and run the macOS job's steps above:

```sh
swift package update
swift package update --package-path Examples
swift package update --package-path apps/Measure
swift package update --package-path apps/NotchedApp
```

## Releasing

A release is a tag named like the version (`0.4.0`, no `v`). `.github/workflows/release.yml` runs when one is pushed.

1. Set `Notched.version` in `Sources/NotchedCore/Notched.swift` and `CFBundleShortVersionString` in `apps/Measure/Resources/Info.plist` and `apps/NotchedApp/Resources/Info.plist` to the same version, add the version's section to `CHANGELOG.md`, commit, and land the commit on `main` through a pull request. Wait for the `ci` run on `main` to pass.
2. Fetch, then check the committed script and the version committed on `origin/main`, not working-copy edits; exit 0 is required:

   ```sh
   git fetch origin && git show origin/main:scripts/check-release-version.sh | sh -s -- 0.4.0 origin/main
   ```

3. Tag the commit `origin/main` points at and push the tag: `git tag 0.4.0 origin/main && git push origin 0.4.0`.
4. The workflow checks the tag against `Notched.version` and both `CFBundleShortVersionString` values, runs `swift test -c release` and writes and checks the release files on Linux (`swift:6.0.3`) and on macOS (the default Xcode of the `macos-26` runner image), compares them byte for byte, and attaches `notched-0.4.0-macos-arm64.tar.gz` and `SHA256SUMS` to a draft release. It never publishes. Review the draft, then publish it.

The archive is for macOS on Apple silicon (arm64), the architecture of the `macos-26` runner that builds it; an Intel Mac builds from a checkout. It holds `notched` and `notched-mcp` (both built on that runner and not notarised), `Notched_NotchedProfiles.bundle` (the published profiles; the binaries read them from their own folder, so the three stay together), and `release-assets/` (the JSON, SVG outline, coverage PNG, and digests file of every published profile, with its own `SHA256SUMS`). The archive is packed in a fixed file order with zeroed times and owners, so the same files give the same archive bytes; the built binary itself is not checked for reproducibility. Profile ids contain commas (`Mac17,2-...`), which GitHub may rewrite in an asset name, so the profile files ship inside the archive; the workflow fails if the two uploaded names differ from `notched-0.4.0-macos-arm64.tar.gz` and `SHA256SUMS`.

To check a download:

```sh
shasum -a 256 -c SHA256SUMS
tar xzf notched-0.4.0-macos-arm64.tar.gz
(cd notched-0.4.0/release-assets && shasum -a 256 -c SHA256SUMS)
```

Both workflows have run on GitHub, and `release.yml` published 0.4.0. The macOS jobs use the `macos-26` image's default Xcode, read from the image's list of installed versions and not checked on a runner. The `macos-floor` job builds with Xcode 16.0 (Swift 6.0) for macOS 13; it builds and does not run the tests, and Notched Measure (macOS 15) is left out. Xcode 16.0's path is from the `macos-15` image's list of installed versions.

## Signing the apps

`apps/Measure/scripts/build-app.sh` and `apps/NotchedApp/scripts/build-app.sh` sign each app with a stable identity from `NOTCHED_SIGN_IDENTITY` and the Hardened Runtime, and never ad hoc. The identity is a certificate made once; [`docs/checking.md`](docs/checking.md#one-time-setup) walks through making and checking it. Both apps need no permissions, and neither captures the screen. Build and open each from its folder:

[`docs/checking.md`](docs/checking.md#build-notched) owns the build commands for both apps ([Notched Measure](docs/checking.md#build-notched-measure)).

Each script refuses to run without `NOTCHED_SIGN_IDENTITY`. Notched writes one file under `~/Library/Application Support/Notched/seeds`, and asks once for a handle, which it remembers; `--handle NAME` sets it without asking. `--seeds DIR` reads and writes seeds in `DIR` instead, for trying it out: `open apps/NotchedApp/build/Notched.app --args --seeds "$(mktemp -d)"`.

## Checks on hardware

The checks below need a Mac with a notch.

### Command line and reduction

| Check | Command | Expected |
| --- | --- | --- |
| Display identification needs no permission | Revoke Screen Recording for the terminal, then `notched identify --json` | Exit 0; the built-in display with `modelIdentifier`, the native panel size, `"native": true` at the default mode, and a `reportedNotch` with `y` 0 |
| Report needs no permission | Revoke Screen Recording for the terminal, then `notched report --json` | Exit 0; a record under `record`, with no serial number, host name, user name, or path |
| Report in two modes | `notched report --json`, then choose another size in System Settings > Displays and run it again | Exit 0 both times; the same `key`, a different `id`, and `"native": false` in the second `mode` |
| Identification in a scaled mode | Choose another size in System Settings > Displays, then `notched identify --json` | The same `key`; `mode` shows the new framebuffer size and `"native": false` |
| External display | Connect one, then `notched identify` | A second entry with `modelIdentifier` `external` and no `reportedNotch` |
| 16-bit TIFF from a camera | Convert a RAW photo to 16-bit TIFF, reduce a session with it | The photo is read, or refused with a `file` error naming the problem |
| JPEG refused | List a camera JPEG in a session's `photos`, then `notched reduce` | Exit 1, error `file`, message naming tone curves |
| A shape on screen follows the outline | Run NotchHalo (`Examples`), then `screencapture -x capture.png` and `notched validate-shape PROFILE --image capture.png --ink HEX` with the halo's colour (a P3 display writes P3 captures; the colour is converted to sRGB first) | `maxDeviation` is the halo's outer offset from the outline, within 0.5 px (exit 3 is expected; add `--tolerance` at the offset to see exit 0); `traced.sourceColorSpace` names the capture's colour space |
| Row-mask checks | `NOTCHED_ROW_MASK=<path to a row-mask file> swift test -c release --filter savedM` | The four mask tests run and pass on the Mac the mask was made for |

### Measure app

Build it signed (see [Signing the apps](#signing-the-apps)), then on the built-in display at its default size:

| Check | How | Expected |
| --- | --- | --- |
| The app needs no permission | Open it with Screen Recording revoked | The Display section shows the model, panel, mode, reported notch, and colour profile, with no prompt |
| A scaled mode is refused | Choose another size in System Settings > Displays | Without Check again, the Display section explains why; Run probe and Start a session are disabled |
| Probe | Run probe; read the explanation, press →; find the practice dot, press →; answer each question | The asked pixel blinks at the notch, at the top of the screen, with a steady violet line beside it, away from the notch; a seed is saved; the Measure tab names it |
| Probe not finished | Press Return before the last question | Nothing is saved; the screen says Return saves once the last question is answered |
| Probe refused | Answer N to every question, then Return at the end | The finished screen and the message say only 0 of N edges were placed; no seed is saved; `<display>.probe.json` holds the answers |
| Seed checked | Import a row-mask file with one row's edge moved 10 px | Refused, naming the row and side |
| Session introduction | Start a session | A short start screen, then "Close one eye", then the ring, one screen each, Return to go on; before the first picture of each kind, a card describes it and its keys |
| Reflection alignment works on this display | At the ring, close one eye and find its reflection | The open eye's reflection can be placed inside the ring; Return starts the block |
| The question during trials | During any trial; then press a key that does not answer it | One line near the bottom edge asks this trial's question and names its keys; the wrong key brightens it and names the right keys |
| Rendered edges move smoothly in 1/16 px steps | During vernier trials, watch the lower edge across several trials | It appears at many positions, with no visible jumps of a whole pixel or more between neighbouring trials |
| Grey matching trials | During matching trials | Two small dots on an even grey background; nothing else lit |
| Pause and resume | P during a trial, then Return | The answers so far are kept; "Close one eye" and the ring return before trials resume |
| Mode change during a trial | During a trial, choose another size in System Settings > Displays, press ← → Space Return, then choose the default size again and press Return | At once PAUSED: THE DISPLAY MODE CHANGED names the new and the old mode and the picture not answered, and says to choose the default size in System Settings > Displays; no key answers; once back, the card offers Return: carry on, then "Close one eye", the ring, and the same picture; the log holds no answer for it until it is answered |
| Scale change during a trial | As above, with a size that keeps the panel's pixels but changes the points, if the Mac offers one | PAUSED: THE DISPLAY MODE CHANGED names the new and the old size in points; the rest as above |
| Colour profile change during a trial | During a trial, choose another colour profile in System Settings > Displays, then the first again and Return | PAUSED: THE COLOUR PROFILE CHANGED names the new and the old profile; the rest as above |
| External display connected or removed | During a trial, connect an external display, make it main, then disconnect it | No card; the picture stays on the built-in display and the next answer is recorded |
| Lid closed and opened | During a session with an external display connected, close the lid, then open it | PAUSED: NO BUILT-IN DISPLAY at once; after opening, the card waits with Return: carry on, and nothing else is drawn until Return |
| Change during the probe or a camera target | Change the mode while the probe asks a question, then while a camera target shows; set it back and press Return | The card shows at once and only Esc works; once back, Return asks the same question again, or draws the same frame |
| Change between blocks | Finish a block, change the mode, then set it back | First Probe a file and Run probe are dimmed with "Finish or stop the session to run a probe." under them; after the change, Continue is dimmed with the change and "Choose the default size in System Settings > Displays to carry on." under it, the Display section's problem line gives the probe's reason, and once back Continue is enabled again |
| The Display section refreshes by itself | With no runner up, change the mode, then set it back | The Display section shows the new mode and the problem line, then the default mode, with no Check again |
| Answer not saved | During a session, `chmod a-w` the session's log in `~/Library/Application Support/Notched Measure/sessions`, answer a trial, then `chmod u+w` it and press Return | After the answer, ANSWER NOT SAVED names the log, the reason, and the answers already in it, with Return: try again and Q: stop here; Esc does nothing; after Return the trials carry on, and the log holds every answer once |
| Live estimate | Finish a block | The contour, interval bars, and the reported rectangle appear; Continue starts the next block's alignment |
| Report and export | Finish the session | The report shows the status, width, centre, and checks, with segment bounds and calibration under Details; Export profile writes a profile that `notched validate` accepts, and under the buttons the `notched contribute` command for it sits on its own line, the path in single quotes, with a Copy chip inside its right end while the pointer is over it, and under that a faint line names the folder it went to ("in", then the folder in italics) |
| Session length and comfort | A full session, V0 trials included | About 90 minutes in eight blocks; blocks short enough to keep attention; note anything uncomfortable |
| Stripe layout | Photograph a white area of the panel through a macro lens or a magnifier, or ask the manufacturer | Vertical stripes, red, green, blue from left to right, each lit over most of its width; record any difference, since sessions assume this layout; write it in a panel description with the photo's digest, or the observer profile stays `seed` |
| Subpixel cuts light single colours | During a calibration trial, look at the virtual housing's edge through a magnifier | Across the stripes, whole stripes are dark on the housing's side and fully lit on the other; no stripe is dimmed |

### NotchFit in the Notched app

Build Notched signed (see [Signing the apps](#signing-the-apps)), open it, and press 1 on its home screen, or its Fit outline button, to run Notch outline, then on the built-in display at its default size, with True Tone off:

| Check | How | Expected |
| --- | --- | --- |
| The app needs no permission | Open it with Screen Recording revoked | The outline opens over the notch with no prompt, after a handle is asked once |
| Placement | Open it | A black apron round the notch, mid grey inside the outline, violet dots, a violet mark on each side, and a black HUD with an even ring 10 pt under the apron |
| The start is 1 px out | Read the HUD | Width 370 px, edges 1327 and 1697 on a 3024 px panel; the dots stand 1 px off the housing on both sides, with grey between |
| Snug | Press ← once | Width 368 px; the dots touch the housing on both sides and no grey shows; one more ← hides them |
| Depth | ↓ and ↑ | The dots on the bottom edge touch the housing at the same depth; the HUD's depth is the reported 64 px when snug |
| Corners | Return, then → or ↑ ↓ | The dots follow the housing round each corner; too small leaves grey behind them, too large hides them; E makes the radii independent |
| Shoulders | Without an outline start: Return, then → from 0 px | 0 px is the minimum and the HUD says so; the outline gains grey wedges under the top edge as the radius grows |
| Screen corners | Return from Shoulders | The HUD names the top left corner as fitting ("Top left, 1 of 4"), with a small map of the screen at the right end of that row marking the corner, and shows a 100 × 34 px crop of the panel at that corner at 8 times its size, a drawing of the line being fitted (violet the pixels it lights, grey the side it takes as glass, black the side it takes as bezel), with the caption "8× magnified · 1 px a square" alone right under it; the goal line reads "Goal: round each screen corner to the bezel. → until the violet line follows the bezel all the way round; the line vanishes: ← back. Return: next corner."; the four chips read fitting and not set yet, then `set · R 71` once set, or square for a corner macOS reports square; with no outline, Return on a corner never nudged asks "Leave this corner unmeasured?" (U or Return leaves it, another key keeps fitting); → and ← nudge a corner: with no outline, R changes by 1 px a press (0.5 px with Shift); with an outline, the curve moves 1 px along the diagonal (0.5 px with Shift); U then U leaves a corner unmeasured and its chip reads left unmeasured; the Review lists the four corners under Screen corners, reads "not measured" for an unmeasured one, and says Backspace goes back to set it. The active corner's curve is drawn on the panel's own corner on a flat grey patch with a large arrow pointing at it, where the fit is judged (the crop looks right at every nudge), and the corners confirmed are saved with the fit, as `panel.corners`, when Review saves (run alone from the home screen, the stage saves nothing) |
| Pointer | Hold the button near a side, the bottom, a lower corner, then beside the top of a side, in each stage | Only the current stage's value moves, snapped to a pixel, and while the sides are mirrored both follow; hovering changes nothing |
| Sides apart | S in Box, Tab, then the arrows and a drag on each side; save and open it again | Only the focused side moves and the HUD names it; the reopened fit shows both sides as saved, and Backspace in Box returns each edge to where the fit started |
| Blink | B | The dots blink, 0.4 s on and 0.4 s off |
| Detail | Without an outline start: in the review, "Squarer corners (optional)", D, then → | The corners grow squarer in 0.1 steps; the dots stay a continuous line round the curve and meet the side without a one-pixel jog; Return goes back to the review; Return in the review saves and never opens Detail |
| Outline start (macOS 26.5 and later, no seed) | Open it with no seed; Return through the stages | Shoulders start about 14 px, not 0; there is no Detail stage, so no "Squarer corners (optional)" control in the review and D does nothing; Return saves |
| The saved file, outline start | `notched validate "<seed file>"` | `valid, status seed`, schema 0.6; measurements `hand-fit` and `macos-bezel-path`, every vertex sigma null |
| Review and save | Return to Review, then Return | The values, the file, and "seed" are listed; Return saves, and the toast shows at the bottom right |
| Nothing cut off | Look at the HUD and the Review in every stage, with a question showing (esc, or a second save) | The last row of keys is whole; where the card is taller than the window, it scrolls |
| A second save keeps the first | Run it again and save | The first Return in Review asks for a second; afterwards `<model>-<width>x<height>.previous.json` holds the earlier seed |
| The saved file | Without an outline start: `notched validate "<seed file>"` | `valid, status seed`; schema 0.3, method `hand-fit`, every vertex sigma null |
| A session starts from it | Open Notched Measure | Its Seed section names the hand fit, and a session can start |
| A scaled mode is refused | Choose another size in System Settings > Displays | A card offers Displays settings, and nothing is fitted |
| External display | Make an external display main | The outline and HUD open on the built-in display only |
| Full screen | Run it with an app in full screen | The outline stays over the notch, the pointer is hidden, and a drag shows it |

### Edge check

Build Notched signed (see [Signing the apps](#signing-the-apps)), then on the built-in display at its default size, with True Tone off, on a Mac17,2 (a published profile) and on a Mac15,13 (none). [`docs/check-a-profile.md`](docs/check-a-profile.md) describes the screen.

| Check | How | Expected |
| --- | --- | --- |
| The home screen offers it | Open Notched | An Edge check row with the day of the last record, or "not done yet"; Check edge (3) left of Fit corners, Fit outline still the filled button |
| The command opens it | `notched check` on a Mac17,2, with Notched running and not running | Notched comes forward and shows the check on the built-in display; the screen names the profile's id, status, and digest |
| One-pixel line round the screen | Mac17,2, crisp style | A one-pixel line on the last visible pixels of the panel's edges, corners, and cut-out; the corners the profile does not measure are dashed and named |
| Glow is not judged | `notched check --style glow` | A soft edge; no segment can be marked; Return closes and nothing is saved |
| A scaled mode | Choose another size in System Settings > Displays, then `notched check` | A card names the mode and offers Displays settings; nothing is drawn or saved |
| A mode change during the check | Start the check, then choose another size | The check stops and home returns; no record is written |
| Marking and the record | Mark every segment fits, or does not fit with a misfit, then save | `<profile-id>.<date>.<handle>.check.json` in the `checks` folder; `notched validate` accepts the record (`valid visual check`); the profile's status is unchanged; home shows the day |
| Esc | Mark two segments, press Esc, then Esc again | The first Esc asks; the second closes with nothing saved |
| No profile | `notched check` on a Mac15,13 | A card says no profile is for this display; nothing is drawn or saved |

### Design geometry

| Check | How | Expected |
| --- | --- | --- |
| Preview of a seed | Save a seed with the Measure app's probe, then `notched design "<seed file>" --offsets=-4,4,8,16,32 --ring 2,6 --disc X,Y,10 --fit --svg preview.svg`, with X the notch's centre and Y a few px below it | Offsets follow the outline; the two methods agree within 0.05 px; the status line says seed, not authoritative |
| Adapters on screen | Draw a `DesignShape` in a SwiftUI view and a `CAShapeLayer(path:)` in an AppKit view over the notch's frame | Both shapes line up with the preview; the AppKit one is not upside down |

### MCP server and clients

| Check | How | Expected |
| --- | --- | --- |
| The MCP server needs no permission | Revoke Screen Recording for the terminal and the MCP client, then call `list_displays` | The built-in display with its reported notch, and no prompt |
| Claude Code | Add the server as `docs/agents.md` shows, then ask for the built-in display's profile and an export at 4 px | The client lists the nine tools, calls `get_profile` and `export_path`, and reports the status with each result |
| Codex | Add the server to `~/.codex/config.toml` as `docs/agents.md` shows, then ask the same | As for Claude Code |

UNVERIFIED: any reduction of real photographs or of a real observer's judgements. The synthetic tests check the algorithms against their own forward models only.
