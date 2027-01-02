# Contributing

For contributors who build, test, release, or check Notched on hardware. Profiles and reported records are data, not code: [`docs/contributing-profiles.md`](docs/contributing-profiles.md) covers making and submitting them, and [`docs/reviewing-profiles.md`](docs/reviewing-profiles.md) what a reviewer checks.

Notched is a Swift package, with the Notched app as a package of its own in `apps/NotchedApp`: its NotchFit module is the hand fit, and its NotchedMeasure module is Notched Measure, the observer's session, report and inspector, run as the home screen's third step, which is optional; Results is the fourth. The app needs macOS 15, for Measure. It builds with Swift 6.0 or later (Xcode 16 or its Command Line Tools on macOS); the portable modules and the command line also build on Linux. The samples in `Examples` are a package of their own too. Format with `swift format format -i -r Sources Tests Examples`; `swift format lint --strict -r Sources Tests apps Examples` must print nothing.

## Tests

Continuous integration (`.github/workflows/ci.yml`) runs on pull requests and on pushes to `main`. Its jobs: `lint` (the format lint above and `sh -n` on every shell script, in the `swift:6.0.3` container), `linux` (the test suite in a release build, in the same container, then the release files written and checked), `macos` (the test suite, the examples, the Notched app, then the release files written and checked), `macos-floor` (the package, its tests, the examples and the Notched app built, not run, with Xcode 16.0 on the `macos-15` image: Swift 6.0 and the macOS 13 deployment target of the libraries, the stated floor, and macOS 15 for the app), `commits` (pull requests only: checks the sha256 of go-template's `scripts/check-commits.sh`, `scripts/check-attribution.sh` and `scripts/git-hooks/commit-msg`, copies kept in this repository byte for byte as pinned in `ci.yml`, then checks every commit message and the added lines for attribution; a change to a copy moves its sha256 in `ci.yml` in the same pull request), and `assets-compare` (the Linux and macOS release files must be byte for byte the same). Release builds run the synthetic measurement tests about 100 times faster than debug builds. To run the macOS job's steps locally, on macOS:

```sh
swift test -c release
swift test --package-path Examples -c release
(cd apps/NotchedApp && swift build && swift test)
swift run -c release notched release-assets --out release-assets
swift run -c release notched release-assets --check release-assets
(cd release-assets && shasum -a 256 -c SHA256SUMS)
```

The Notched app needs Xcode, not only the Command Line Tools: Measure's SwiftUI macros plugin ships in Xcode. The app's tests include every Measure test, in the `NotchedMeasureTests` target.

To run the `linux` job's steps, run the same `swift test -c release` and the three release-assets lines (with `sha256sum -c`) in the `swift:6.0.3` container, for example:

```sh
docker run --rm -v "$PWD":/src:ro swift:6.0.3 bash -c 'cp -r /src /tmp/a && cd /tmp/a && rm -rf .build && swift test -c release && swift run -c release notched release-assets --out release-assets && swift run -c release notched release-assets --check release-assets && (cd release-assets && sha256sum -c SHA256SUMS)'
```

The blocks leave out the artifact uploads, the check that the tests left the `Notched` and `Notched Measure` folders absent (`Notched Measure` is where the app keeps its sessions and camera targets, as the app of that name did), and the `lint` and `assets-compare` jobs.

After changing a file under `Sources/NotchedProfiles/Profiles` or `Catalogue`, run `sh scripts/embed-profiles.sh`: the library carries a compiled-in copy, each file whole as base64, and `EmbeddedDataTests` fail when it differs from the files. A submitted profile or record is hostile input: a reviewer runs `notched validate` on it, with a `notched` from a release or built from `main`, before any build that includes it ([`docs/reviewing-profiles.md`](docs/reviewing-profiles.md)). Every test passes on both. The `Examples` tests run `mask-png` on a generated image and render NotchHalo's view offscreen; with `NOTCHED_SNAPSHOTS=DIR` set they save those images in `DIR` to look at. The NotchFit module's tests render its HUD, Review card, and toast the same way, saving them with `NOTCHFIT_SNAPSHOTS=DIR`. The shared design library is vendored in `vendor/Rigging` (see `docs/design/rules.md`). The README and design guide's Swift programs are type-checked against the built modules, and every command in `docs/recipes.md` is run and its output compared with the page. Four tests are skipped unless `NOTCHED_ROW_MASK` is set (see the hardware checks). `NOTCHED_ROW_MASK` replaces the variable of the earlier name, which is no longer read: with only the earlier variable set, the four tests skip without a message. The typed-space tests run `swiftc -typecheck` against the modules the build just made, so they need `swiftc` on the path.

`.gitattributes` merges `CHANGELOG.md` by keeping both sides' lines, so two pull requests adding a line under the newest section do not conflict. After a merge, read the newest section for a line kept twice or a heading repeated.

## Documentation pictures

`Tests/Support/BezelPathFixture.swift` is Apple's real display outline the outline tests read: the element dump of `NSScreen.bezelPath` from a Mac17,2 (macOS 27.3, build 26C62), transcribed as it was printed. Its `corner`, `lowerCorner` and `shoulder` rows are this repository's fit of that path. Nothing writes the file; a path from another Mac or build is added beside it, not over it.

`sh scripts/docs-images.sh` (macOS only) regenerates every picture under `docs/images/`; `sh scripts/docs-images.sh DIR` writes them to `DIR` instead. The NotchFit and NotchHalo screens are rendered offscreen from their views by tests that write only when `NOTCHED_DOC_IMAGES` names a folder, so nothing is shown on screen and no Screen Recording is needed. The other pictures are `notched` output, cropped or reduced with `sips`. Two runs on one Mac and macOS build give byte-identical files; another macOS build can rasterise text differently. Keep each picture under 1 MB, and give it alt text that says what it shows.

## Dependencies

Notched has one remote dependency, swift-argument-parser, pinned in three `Package.resolved` files: the root package, `Examples` and `apps/NotchedApp`. Dependabot updates only the GitHub Actions; it does not update the Swift packages, because its updater runs on Linux, where the three packages that use `NotchedMac` cannot resolve. To move the pin, on macOS, update all three in one commit and run the macOS job's steps above:

```sh
swift package update
swift package update --package-path Examples
swift package update --package-path apps/NotchedApp
```

## Releasing

A release is a tag named like the version (`0.5.0`, no `v`). `.github/workflows/release.yml` runs when one is pushed.

1. Set `Notched.version` in `Sources/NotchedCore/Notched.swift` and `CFBundleShortVersionString` in `apps/NotchedApp/Resources/Info.plist` to the same version, add the version's section to `CHANGELOG.md`, commit, and land the commit on `main` through a pull request. Wait for the `ci` run on `main` to pass.
2. Fetch, then check the committed script and the version committed on `origin/main`, not working-copy edits; exit 0 is required:

   ```sh
   git fetch origin && git show origin/main:scripts/check-release-version.sh | sh -s -- 0.5.0 origin/main
   ```

3. Tag the commit `origin/main` points at and push the tag: `git tag 0.5.0 origin/main && git push origin 0.5.0`.
4. The workflow checks the tag against `Notched.version` and both `CFBundleShortVersionString` values, runs `swift test -c release` and writes and checks the release files on Linux (`swift:6.0.3`) and on macOS (the default Xcode of the `macos-26` runner image), compares them byte for byte, and attaches `notched-0.5.0-macos-arm64.tar.gz` and `SHA256SUMS` to a draft release. It never publishes. Review the draft, then publish it.

The archive is for macOS on Apple silicon (arm64), the architecture of the `macos-26` runner that builds it; an Intel Mac builds from a checkout. It holds `notched` and `notched-mcp` (both built on that runner and not notarised), `Notched_NotchedProfiles.bundle` (the published profiles; the binaries read them from their own folder, so the three stay together), and `release-assets/` (the JSON, SVG outline, coverage PNG, and digests file of every published profile, with its own `SHA256SUMS`). The archive is packed in a fixed file order with zeroed times and owners, so the same files give the same archive bytes; the built binary itself is not checked for reproducibility. Profile ids contain commas (`Mac17,2-...`), which GitHub may rewrite in an asset name, so the profile files ship inside the archive; the workflow fails if the two uploaded names differ from `notched-0.5.0-macos-arm64.tar.gz` and `SHA256SUMS`.

To check a download:

```sh
shasum -a 256 -c SHA256SUMS
tar xzf notched-0.5.0-macos-arm64.tar.gz
(cd notched-0.5.0/release-assets && shasum -a 256 -c SHA256SUMS)
```

Both workflows have run on GitHub, and `release.yml` published 0.4.0. The macOS jobs use the `macos-26` image's default Xcode, read from the image's list of installed versions and not checked on a runner. The `macos-floor` job builds with Xcode 16.0 (Swift 6.0) for macOS 13; it builds and does not run the tests. The Notched app, which holds Measure, targets macOS 15 and is built there too. Xcode 16.0's path is from the `macos-15` image's list of installed versions.

## Signing the app

`apps/NotchedApp/scripts/build-app.sh` signs the app with a stable identity from `NOTCHED_SIGN_IDENTITY` and the Hardened Runtime, and never ad hoc. The identity is a certificate made once; [`docs/checking.md`](docs/checking.md#one-time-setup) walks through making and checking it. The app needs no permissions, and does not capture the screen. Build and open it from its folder:

[`docs/checking.md`](docs/checking.md#build-notched) owns the build command.

The script refuses to run without `NOTCHED_SIGN_IDENTITY`. Notched writes its seeds under `~/Library/Application Support/Notched/seeds`, and makes a handle once from the Mac's model identifier, which it remembers; `--handle NAME` sets it. `--seeds DIR` reads and writes seeds in `DIR` instead, for trying it out: `open apps/NotchedApp/build/Notched.app --args --seeds "$(mktemp -d)"`.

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

### Measure step

Build the app signed (see [Signing the app](#signing-the-app)), open it, and press Measure on the home screen (key 4), then on the built-in display at its default size:

| Check | How | Expected |
| --- | --- | --- |
| Opens ready | With a saved fit and no Measure settings (`defaults delete com.iamramtin.notched handle`), open Measure | Checking with a turning ring, then Display ready and Hand fit, "About 90 minutes, in a dark room." and Start with its Return keycap; Return starts the session, whose log names a handle such as `mac17-2-k4f7`; the window is 640pt wide and as high as the card, 760pt on Report |
| The app needs no permission | Open it with Screen Recording revoked | Details, then a click on Display, shows the model, panel, mode, reported notch, and colour profile, with no prompt |
| A scaled mode is refused | Choose another size in System Settings > Displays | Without Check again, the card shows Checking, then Wrong size beside the title, its red sentence and Check again on Return; under Details the Display row's Settings opens Displays; Run probe is dimmed |
| Fit notch | With no saved fit, open Measure and press Return | "Fit the notch first." with Start dimmed; Return opens the notch fit, and leaving it comes back to Measure |
| Details and More | Open Details, press Change on Glass and on Observer, type `not a handle` and Return, then More and Backspace | Glossy turns to Nano-texture; the handle field refuses with a red reason and keeps the handle; More shows Import seed, Probe a file, Run probe and Show target, and Backspace goes back |
| Probe | Run probe; read the explanation, press →; find the practice dot, press →; answer each question | The asked pixel blinks at the notch, at the top of the screen, with a steady violet line beside it, away from the notch; a seed is saved; the Measure tab names it |
| Probe not finished | Press Return before the last question | Nothing is saved; the screen says Return saves once the last question is answered |
| Probe refused | Answer N to every question, then Return at the end | The finished screen and the message say only 0 of N edges were placed; no seed is saved; `<display>.probe.json` holds the answers |
| Seed checked | Import a row-mask file with one row's edge moved 10 px | Refused, naming the row and side |
| Session introduction | Press Start | A short start screen, then "Close one eye", then the ring, one screen each, Return to go on; before the first picture of each kind, a card describes it and its keys |
| Reflection alignment works on this display | At the ring, close one eye and find its reflection | The open eye's reflection can be placed inside the ring; Return starts the block |
| No reflection | At the ring of a new session, press N | The fixed-position screen shows; the log states nano-texture glass and the fixed position throughout; Details says Nano-texture |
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
| Change between blocks | Finish a block, change the mode, then set it back | First "Continue with block 2." with the Between blocks tag, and Run probe dimmed under "Run probe is off until the session is finished."; after the change, Wrong size beside the title, its red sentence, Check again with its C keycap and Continue dimmed; once back, Display ready and Continue enabled again |
| The display checks itself | With no runner up, change the mode, then set it back | The chip says Checking, then Wrong size with its sentence, then Checking and Display ready, with no Check again |
| Answer not saved | During a session, `chmod a-w` the session's log in `~/Library/Application Support/Notched Measure/sessions`, answer a trial, then `chmod u+w` it and press Return | After the answer, ANSWER NOT SAVED names the log, the reason, and the answers already in it, with Return: try again and Q: stop here; Esc does nothing; after Return the trials carry on, and the log holds every answer once |
| Continue after quit | Start a session, answer into block 3, press P then Q, quit the app and open it again, and open a second copy with `open -n`; in each, open Measure, then press Continue in the first copy, then in the second | Both home rows read "in progress" with Continue measuring, and both Measure cards offer Start over and Continue, with "stopped in block 3 of 8, after N of M answers"; in the first, Continue shows PART 3 OF 8, "Close one eye" and the ring, and the next answer is the log's next line in the same file; the second says another copy of Notched is writing to the log, and no line is added by it |
| Live estimate | Finish a block | The contour, interval bars, and the reported rectangle appear; Continue starts the next block's alignment |
| Report and export | Finish the session | The report shows the status, width, centre, and checks, with segment bounds and calibration under Details; Export profile writes a profile that `notched validate` accepts, and under the buttons the `notched contribute` command for it sits on its own line, the path in single quotes, with a Copy chip inside its right end while the pointer is over it, and under that a faint line names the folder it went to ("in", then the folder in italics) |
| Session length and comfort | A full session, V0 trials included | About 90 minutes in eight blocks; blocks short enough to keep attention; note anything uncomfortable |
| Stripe layout | Look at a white area of the panel through a magnifier or a macro lens; nothing is saved | Vertical stripes, red, green, blue from left to right, each lit over most of its width; sessions assume this layout, and the stated error allows only for the other stripe order, so note in the pull request a panel that is not vertical stripes, such as an OLED panel's PenTile or diamond layout |
| Subpixel cuts light single colours | During a calibration trial, look at the virtual housing's edge through a magnifier | Across the stripes, whole stripes are dark on the housing's side and fully lit on the other; no stripe is dimmed |

### NotchFit in the Notched app

Build Notched signed (see [Signing the app](#signing-the-app)), open it, and press 1 on its home screen, or its Fit outline button, to run Notch outline, then on the built-in display at its default size, with True Tone off:

| Check | How | Expected |
| --- | --- | --- |
| The app needs no permission | Open it with Screen Recording revoked | The outline opens over the notch with no prompt, and no handle is asked |
| Placement | Open it | A black apron round the notch, slack grey inside the outline, yellow dots, a yellow mark on each side, and a black card 600 pt wide with an even ring 10 pt under the apron |
| The start | Open it with no seed | The card reads "Notch width" and the width in px; Save's Details name where it started: the published profile for this Mac by its id, else the outline macOS reports, else the box macOS reports |
| Snug | Press ← or → | The dots touch the housing on both sides and no grey shows; one more ← hides them |
| Depth | ↓ and ↑ | The card turns to "Notch depth", ↓ "deeper" and ↑ "shallower"; the dots on the bottom edge touch the housing at the same depth; → or ← turns it back to the width |
| Lower corners | A, then → and ← | The card reads "Lower corners" in cyan; the dots follow the housing round each corner; too small leaves grey behind them, too large hides them; E makes the width and height apart, with ↓ "taller" and ↑ "shorter" |
| Shoulders | A twice, then ← down to 0 px and → | The card reads "Shoulders" in pink and stops at 0px; the outline gains grey wedges under the top edge as the radius grows |
| Screen corners | Return from any part of Notch | The step row marks Screen corners current, and the card reads "Top corners" and the pair's radius ("R 76px") beside a drawing of the left corner, with → "until the whole line shows" and ← "if there is a gap"; → makes the radius larger and moves both lines on the screen off the corners into the glass, ← moves them back, 4 px of radius a press and 1 px with Shift, and the two lines stay mirror images; Return goes to "Bottom corners", or to Save where the bottom corners are square; with no outline, Return on a pair never moved leaves it out without a question; U leaves a pair out at once; Save reads "Not measured" for a pair left out, and Backspace goes back to it. Both curves of the active pair are drawn on the panel's own corners, each on a slack grey patch with a large yellow arrow pointing at it, where the fit is judged, and the pairs confirmed are saved with the fit, both corners alike, as `panel.corners`, when Save writes (run alone from the home screen, its Review saves only the corners into the seed that is there and leaves the notch as it was) |
| Pointer | Hold the button near a side, the bottom, a lower corner, then beside the top of a side, on each part | Only the current part's value moves, snapped to a pixel, and both sides follow; hovering changes nothing |
| A start apart | Open a seed saved with the sides apart by an earlier build | Both sides open at their mean, and Save's Details say "Left and right differed: both opened at their mean."; no key sets them apart, and the file changes only when Save writes |
| Blink | B | The dots blink, 0.4 s on and 0.4 s off |
| Finder | On Save, F, or the Finder button in Details | Finder shows the saved seed, or the seeds folder when none is saved; nothing is written |
| Corner shape | Without an outline start: A three times, then → | The card reads "Corner shape" in cyan; the corners grow squarer in 0.1 steps, 0.5 with Shift; the dots stay a continuous line round the curve and meet the side without a one-pixel jog; Return goes to Screen corners |
| Outline start (macOS 26.5 and later, no seed, none published) | Open it, then A until the width again; then Return on each card | Shoulders start about 14 px, not 0; A walks the width, lower corners and shoulders, with no Corner shape part; on a Mac with square bottom screen corners the third Return saves |
| The saved file, outline start | `notched validate "<seed file>"` | `valid, status seed`, schema 0.6; measurements `hand-fit` and `macos-bezel-path`, every vertex sigma null |
| Save | Return until Save, Tab, then Return | The card, titled "Review" with the chip "Hand fit", lists the values; Details show the file, a Finder button, and the status `seed`; Return saves, and the toast shows at the bottom right |
| Nothing cut off | Look at every card, with More or Details open, and at the card Esc opens | The buttons are whole; with More and Details closed every card fits a 1280 × 800 pt screen without scrolling |
| A second save keeps the first | Run it again and reach Save | The button reads Replace, above "Replaces the saved fit."; its one Return replaces the seed, and `<model>-<width>x<height>.previous.json` holds the earlier one |
| The saved file | Without an outline start: `notched validate "<seed file>"` | `valid, status seed`; schema 0.3, method `hand-fit`, every vertex sigma null |
| A session starts from it | Open the Measure step from the home screen | Its card shows the Hand fit chip, and Start works on Return |
| A scaled mode is refused | Choose another size in System Settings > Displays | A card offers Displays settings, its filled button, which Return presses, and nothing is fitted |
| Mode change during a fit | On each card, choose another size in System Settings > Displays, then the default size again | The fit hides and the scaled card says the fit is kept; at the default size the fit returns on the same card with the same values; nothing is saved |
| Lid closed during a fit | On each card, close the lid with an external display attached, then open it | The fit waits with nothing saved and crashes nowhere; opening the lid returns on the same card |
| External display during a fit | Plug in or unplug an external display mid-fit | The fit is not disturbed |
| External display | Make an external display main | The outline and card open on the built-in display only |
| Full screen | Run it with an app in full screen | The outline stays over the notch, the pointer is hidden, and a drag shows it |

### Design geometry

| Check | How | Expected |
| --- | --- | --- |
| Preview of a seed | Save a seed with the Measure step's probe, then `notched design "<seed file>" --offsets=-4,4,8,16,32 --ring 2,6 --disc X,Y,10 --fit --svg preview.svg`, with X the notch's centre and Y a few px below it | Offsets follow the outline; the two methods agree within 0.05 px; the status line says seed, not authoritative |
| Adapters on screen | Draw a `DesignShape` in a SwiftUI view and a `CAShapeLayer(path:)` in an AppKit view over the notch's frame | Both shapes line up with the preview; the AppKit one is not upside down |

### MCP server and clients

| Check | How | Expected |
| --- | --- | --- |
| The MCP server needs no permission | Revoke Screen Recording for the terminal and the MCP client, then call `list_displays` | The built-in display with its reported notch, and no prompt |
| Claude Code | Add the server as `docs/agents.md` shows, then ask for the built-in display's profile and an export at 4 px | The client lists the nine tools, calls `get_profile` and `export_path`, and reports the status with each result |
| Codex | Add the server to `~/.codex/config.toml` as `docs/agents.md` shows, then ask the same | As for Claude Code |

UNVERIFIED: any reduction of real photographs or of a real observer's judgements. The synthetic tests check the algorithms against their own forward models only.
