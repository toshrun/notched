# Check a profile on this Mac

For someone who has just installed Notched and wants to know how far to trust its outline on their own Mac. The page walks from a one-time signing certificate to a dotted outline and a ring drawn over the notch, and says what each misfit means. It also covers a Mac that has no profile yet, and a Mac that has no notch.

The commands assume `notched` is installed ([Install](install.md)) and are run from the repository root.

## One-time setup

Notched, the one app, is signed with a stable certificate. It needs no permission: it draws on the screen and reads display facts, and never captures the screen. The build scripts refuse to sign ad hoc, because an ad-hoc signature changes with every build and macOS keys an app's settings to its signature.

Run `security find-identity -v -p codesigning` first. The build scripts sign with whichever identity `NOTCHED_SIGN_IDENTITY` names, so any listed code-signing identity works, and the name is the quoted text on its line, in full (for an Apple Development certificate, `Apple Development: Name (ID)`). Use one that stays the same between builds and is not tied to other work: an identity a team rotates or revokes breaks the app's remembered settings. If the listing holds only identities made for something else, or none, create a self-signed one, once. It is listed by the same command once created; if the line is missing, check that it was made in the login keychain and that the command is run again in a new shell (the time a new certificate takes to appear has not been measured):

1. Open Keychain Access, then Keychain Access > Certificate Assistant > Create a Certificate.
2. Name it `Notched Development`, choose Identity Type "Self-Signed Root" and Certificate Type "Code Signing", and create it.
3. Check that it is listed:

   ```sh
   security find-identity -v -p codesigning
   ```

   The listing has a numbered line with the certificate's hash and `"Notched Development"` in quotes, and ends with the number of valid identities found.

To remove the certificate and its key later, once Notched is built no more:

```sh
security delete-identity -c "Notched Development"
```

Apps already built stay signed, and the next build needs a certificate again.

### Build Notched

Build Notched with the certificate's name:

```sh
(cd apps/NotchedApp && NOTCHED_SIGN_IDENTITY="Notched Development" sh scripts/build-app.sh)
```

```
built build/Notched.app
```

The script refuses to run without `NOTCHED_SIGN_IDENTITY`. It builds one app, `apps/NotchedApp/build/Notched.app`, which opens from the Dock on a home screen with four steps: the notch outline and the screen corners of the fit, Measure, and Results. Open it at the home screen, or at the fit:

```sh
open apps/NotchedApp/build/Notched.app
notched fit
```

`notched fit` finds the app by its bundle id, `com.iamramtin.notched`, which macOS knows once the app is in `/Applications` or has been opened, and brings it to the front: Notched starts the notch fit from its home screen, unless a step is running or the home screen names something to fix first. With no such app, it names the build command and exits 3.

### Measure

Notched Measure is an optional step of the home screen, in the same app: press Measure (key 3). It has no app of its own to build. See [measuring.md](measuring.md#the-measure-step).

### Results

Results (key 4) lists what the other steps saved for this Mac's built-in display, each file with one line on what it is good for:

| File | Good for |
|---|---|
| Seed | Answers for this Mac before a published hand fit, and the start of a Measure session |
| Hole fit | Starts a Measure session on a display with a hole, and never stands as the outline |
| Measured profile | What Measure exported, which goes to review with `notched contribute` |
| Visual check | Records how the outline sat on this screen, and never changes the profile it checks |

The seed and the hole fit are the files in the seeds folder named for this display. A measured profile is a valid profile of this display above `seed` in `~/Library/Application Support/Notched/measured`, beside the seeds folder: save Measure's export there, and not in the seeds folder, where every `notched` command skips it and names it in a warning. A profile there that is no more than a seed, or is another display's, is not listed. A visual check is a record in `~/Library/Application Support/Notched/checks`. A file that cannot be read is a row of its own, with the reason, and the row says whether Start over removes it: it does for a seed, hole fit or visual check, and keeps a measured profile. With no file saved, the screen says so.

Reveal in Finder (key R) selects the files. Start over (key S) asks once, on the same card, and lists the files it removes: this display's seed and hole file, the `.previous` copies kept beside them, the probe's answers, and its visual checks. It keeps profiles published with Notched, a measured profile, and Measure's session logs, which are the evidence a profile stands on. Esc keeps everything; Return removes the listed files and returns to the home screen, read again. Where no file could be removed, the card stays and names the file and why.

## Display conditions

All three apply to the fit and to the Measure step, in System Settings > Displays:

- **Default display size.** Choose the default resolution, so that one screen pixel sits on one panel pixel. NotchFit refuses a scaled size, because a one-pixel dot would land across two panel pixels and no edge could be judged to the pixel.
- **True Tone off.** True Tone shifts the screen's colours with the room's light, which changes the colour of the dots and of the grey between them.
- **Automatic brightness off.** A brightness that changes during a check changes how visible the housing's edge is.

## This machine

```sh
notched identify
```

```
Built-in Retina Display (1, main): Mac15,13, panel 2880×1864, vendor 1552, product 41045, mode 2880×1864, reported rectangle 156.0×28.0 pt at (642.0, 0.0)
```

Under the display line, each published profile for the Mac is listed with its status, most trusted first. The example Mac, a Mac15,13, has none. On a Mac17,2, the 14-inch MacBook Pro (M5), the published seed is listed as `  profile Mac17,2-3024x1964-hand-fit-2026-11-07: seed (not authoritative)`. `notched report` prints what macOS reports in full, and [Check a Mac](check-a-mac.md#this-mac) describes the fields.

## This notch against its profile

```sh
notched compare Mac17,2-3024x1964-hand-fit-2026-11-07
```

On a Mac17,2 the command reads the Mac's own record and the profile, and prints the difference for each edge: `left`, `top`, `right`, `bottom`, `width`, and `height`. Each is the profile's edge minus the record's, in panel pixels, with x to the right and y down. A positive `right` means the profile reaches further right than the rectangle macOS reports, and a positive `bottom` means it reaches lower. [Recipes](recipes.md#how-does-a-profile-compare-with-what-macos-reports) shows the full output.

On a Mac of another panel the command refuses and exits 2. On the example Mac, a Mac15,13, the profile of the Mac17,2 is refused with:

```
notched: profile Mac17,2-3024x1964-hand-fit-2026-11-07 is for Mac17,2, panel 3024×1964; this display is Mac15,13, panel 2880×1864
```

A difference is expected and is not a fault. The command compares two different things: a rectangle macOS reports in points, and an outline fitted to the housing's real corners, so the two need not agree. The top edge, the bottom edge, and the height can match, because the hand fit starts at the depth macOS reports; the sides and the shape differ, because the rectangle has square corners and a notch's are rounded. Which edges differ, and by how much, depends on the Mac and the profile. The command prints figures, never a verdict, and exits 0 whatever they are, so a script reads the numbers and decides. A profile is a claim about the display, and its `status` says how far to trust it.

## See the outline

Both checks draw on the screen, and neither changes a profile. NotchFit draws a one-pixel dotted outline just outside a fitted edge, so a dot that is hidden is behind the housing. NotchHalo draws a ring 6 to 14 px outside an outline, so the gap between the ring and the housing is 6 px where the outline matches the housing.

Notched stays open at its home screen after a step, and `open` passes arguments only to an app it starts, so quit Notched (⌘Q) first. Then open a separate Notched, built above, with seeds going to a temporary folder, and press 1 on its home screen, or its Fit outline button, to run Notch outline:

```sh
SEEDS=$(mktemp -d)
open -n apps/NotchedApp/build/Notched.app --args --seeds "$SEEDS"
```

The fit starts at the rectangle macOS reports. Press ← until the dots touch the housing, then judge the fit. Every stage and the review screen carry two buttons at the bottom right of the card, Start over (R) and Home (Esc). Esc, or Home, opens a card, "Leave without saving?", with Start over (R), Keep fitting (Return), and Home (Esc): a second Esc leaves the fit for the home screen with nothing saved, R discards the fit in memory and returns to the first stage of a notch fit, and Return closes the card; the other keys wait. ⌘Q and the app menu's Quit quit Notched in every stage, with nothing saved. A seed or hole file already saved is never lost or replaced by leaving, quitting or starting over, and starting over keeps the handle and asks nothing again. Then draw the ring from the saved seed with `--allow-seed`; without it a published seed still draws the ring:

```sh
swift run -c release --package-path Examples NotchHalo --profiles "$SEEDS" --allow-seed
```

```
seed · hand fit
```

A click or Esc quits. A seed in the real folder, `~/Library/Application Support/Notched/seeds`, is read too, and the newest of equally trusted seeds wins, so it can be the one drawn instead of the one in `$SEEDS`.

![Simulated: the lower left corner of NotchFit's dotted outline at 8 times its size against a fixed black housing. One pixel too big leaves grey between the dots and the housing, snug has the dots touching it, and one pixel too small hides the dots along the side while the bottom row, at the same depth, still shows.](images/notchfit-dots.png)

The picture is simulated, not a photograph. A good fit shows dots touching the housing all the way round, no dot vanishing, and an even gap between the ring and the housing.

| Seen | Means |
| --- | --- |
| A dot is hidden | The outline is too small there |
| Grey shows between the dots and the housing | The outline is too big there |
| The ring's gap is wider on one side | The outline is too big on that side |
| The ring's gap is narrower on one side | The outline is too small on that side |

Both ring pictures are simulated from the synthetic test profile, captioned `seed · hand fit` as this page's command prints, and no measurement stands behind them.

![Simulated: NotchHalo's ring round the lower part of a black housing with an even 6 px gap on every side, under the caption seed · hand fit](images/halo-even.png)

![Simulated: NotchHalo's ring round the same housing's lower part, drawn from an outline moved 4 px to the left, with a wider gap on the left and a narrower one on the right, under the caption seed · hand fit](images/halo-uneven.png)

## What these checks cannot show

The screen's corners are not part of a profile, so neither check says anything about them. A visual check is not a measurement: it never changes a profile's status, and a seed stays a seed however well the dots sit. [Measuring](measuring.md) covers what raises a status.

## On a Mac with no profile yet

Notched fits a notch macOS reports, and a hole where a person or a source says so; for a Mac that reports none, [On a Mac with no notch](#on-a-mac-with-no-notch) gives what each tool says there and its exit status.

NotchFit makes the first seed. Unlike the check above, this walkthrough saves into the real seeds folder, `~/Library/Application Support/Notched/seeds`, so that the seed is kept. Quit the temporary Notched opened with `--seeds` above (⌘Q) first: `notched fit` brings a running Notched to the front, and that one saves into the temporary folder. Then open Notched at the fit, without `--seeds`:

```sh
notched fit
```

Notched asks once for a handle, which it remembers in its preferences, the domain `com.iamramtin.notched` (the Measure step shares it; a handle, glass and other settings that Notched Measure saved under `com.iamramtin.notched.measure` before it became a step are copied over the first time Measure opens, never over a value already there); a handle remembered by the earlier NotchFit build, under `com.iamramtin.notched.fit`, is not read, so it is asked for once more. With Notched quit (⌘Q), `open apps/NotchedApp/build/Notched.app --args --handle NAME` sets it without asking. To see or forget the remembered handle: `defaults read com.iamramtin.notched handle`, then `defaults delete com.iamramtin.notched handle`. Fit in five stages ([Measuring](measuring.md#the-seed) names them all, including the optional Detail opened from Review):

1. **Box.** Goal: every yellow mark visible and touching the black notch. A mark disappears: widen (→). A gap between mark and black: narrow (←). A mark under the notch disappears: deeper (↓). A gap under the black: shallower (↑). Then Return.
2. **Corners.** Goal: every yellow mark visible and touching the black round each lower corner. A mark disappears in the corner: smaller radius (← or ↑). A gap between mark and black in the corner: larger radius (→ or ↓). Then Return.
3. **Shoulders.** Goal: every yellow mark visible and touching the black where the notch meets the top edge. A mark disappears near the top: larger radius (→). A gap between mark and black near the top: smaller radius (←). Then Return.
4. **Screen corners.** For each pair of the panel's outer corners, top then bottom, the left and right corner fitted as one mirrored pair: Goal: round each pair of screen corners to the bezel. → until both yellow lines follow the bezel all the way round; a line vanishes: ← back. Return: next pair. A press moves both corners 4 px of radius, 1 px with Shift. Each pair's chip says where it stands: fitting, not set yet, `set · R 71` (the radius), or left unmeasured; a pair shown as square is skipped. A pair never moved from the typical shape (no outline from macOS) asks "Leave these corners unmeasured?" on Return: U or Return leaves them, any other key keeps fitting. U, then U again, leaves a pair unmeasured on any pair. The corners are saved with the seed at Review, both corners of a pair with the same curve and radius. Both yellow lines are also drawn on the panel's own corners, each on a slack grey patch with a large yellow arrow pointing at its corner; the HUD names the pair (such as "Top corners, 1 of 2") above a crop of the panel at its left corner at 8 times its size. The crop is a drawing of the line being fitted, not a view of the panel: yellow is the pixels the line lights, grey the side the line takes as glass, and black the side it takes as bezel. For a radius under about 107 px it is the 100 × 34 px at the panel's corner itself, which holds the line's whole run along the top or bottom edge (for a radius under 100 px) and its first 34 rows along the side; a larger radius moves it along the diagonal. It looks right at every radius, so it cannot show a misfit: software cannot see the bezel. Judge the fit on the panel's own corners, inside the grey patches the arrows point at: both yellow lines should follow the bezel all the way round, on the last lit pixels, with no grey beyond them and no part of them cut off.
5. **Review.** Goal: the values match the fit you saw; then save. Read the values, the file, and `seed`, then Return to save. Corners left unmeasured read "not measured" under Screen corners; Backspace goes back to set them. A seed saved with a pair's two sides apart says it opened both at their mean. The optional "Squarer corners (optional)" control, D, opens Detail; Return never does.

   ![Simulated: NotchFit's review card on a Mac17,2 test display, listing centre, width, depth, corners, shoulders, the file it saves to in the default seeds folder, and the status seed. With `--seeds`, the card names that folder instead](images/notchfit-review.png)

The seed goes to `<model>-<width>x<height>.json` in the seeds folder. A seed already there is kept as `<model>-<width>x<height>.previous.json`, and NotchFit asks before replacing it. To undo, delete the new file, and move `.previous.json` back to its name if a seed was replaced. For a Mac15,13:

```sh
rm ~/Library/Application\ Support/Notched/seeds/Mac15,13-2880x1864.json
```

NotchHalo reads that folder by default, so `swift run -c release --package-path Examples NotchHalo --allow-seed` draws the ring from the new seed. Check the file with `notched validate` and `notched show`, then repeat the checks above. The published seed for a Mac17,2 reads like this:

```sh
notched show Sources/NotchedProfiles/Profiles/Mac17,2-3024x1964-hand-fit-2026-11-07.json
```

```
Mac17,2-3024x1964-hand-fit-2026-11-07  sha256:918ee227f52b712b134eaf2068759fe2e27347c20a4c086152ee7c104ec67813
status: seed (not authoritative: never presented as the real outline)
key: Mac17,2, panel 3024×1964, vendor 1552, product 41052
contour: 4414 vertices, area 23448.993 px²
error (95th percentile): straight not measured, corner not measured, coverage RMS not measured
parallax: not measured
alignment: none
Instrument verification: none
measurements: hand-fit 0.1.0 2026-11-07 by iamramtin
```

A hand fit has no measured error, and its status stays `seed`. [Measuring](measuring.md#the-seed) describes the stages and the saved file in full.

## On a Mac with no notch

When macOS reports no notch on the built-in display:

| Tool | What it says | Exit status |
| --- | --- | --- |
| `notched identify` | The display's line without a reported rectangle, and under it `no cut-out (measured); nothing to profile` when the catalogue states the model has none, or `cut-out unknown (macOS reports none; no catalogue statement); nothing to profile` when it states nothing (on a Mac17,10 to Mac17,13, a line that it needs a profile; see below) | 0 |
| `notched report` | `reported rectangle: none reported` | 0 |
| `notched doctor` | `Profile: none needed: no cut-out`, or `Profile: none needed: cut-out unknown` | 0 (4 on a Mac17,10 to Mac17,13; see below) |
| Notched | A card titled "No notch on this display": macOS reports no safe area at the top of the built-in display, so there is no edge to fit. Its Fit hole button (key 1) runs the hole fit, for a Mac whose screen has a hole; Return, Esc or the x at the top right quits, and from a step they go home. On a Mac17,10 to Mac17,13 the card is titled "A hole, and no rectangle reported", Fit hole is the filled button there (plain on every other no-notch card), and only here does Return press it | 0 |
| NotchHalo | `NotchHalo: no built-in display with a notch is active` | 1 |

With the lid closed, `notched report` and `notched doctor` print `notched: no built-in display is active` and exit 1, `notched identify` lists only the external displays and exits 0 (or prints `notched: no active displays` and exits 1 when none is active), Notched stays open on the home screen with a card titled "No built-in display", where Esc or the x at the top right quits with status 0 and opening the lid shows the steps, and NotchHalo prints the same line as with no notch and exits 1.

With no notch and no profile, no profile is missing: there is no cut-out to profile. `notched doctor` exits 0, where a notched Mac with no profile exits 4. Notched looks at the display before it asks for a handle, so it asks nothing and saves no seed. NotchHalo exits 1 whether or not a profile or seed exists, because it needs a notch macOS reports before it uses any profile. The exception is a Mac17,10 to Mac17,13, for which the catalogue states a hole: when macOS reports none there, `notched identify` says `no cut-out reported by macOS, but the catalogue states one for Mac17,10; needs a profile. Make one: docs/check-a-mac.md` (for a Mac17,10) and `notched doctor` exits 4, while Notched offers the hole fit on its card, and never a notch fit, as there is no rectangle to start one from. The hole fit starts from a 40 px circle centred near the top, saves only to the `.hole.json` file, and is not verified on real hardware.
