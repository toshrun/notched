# Measuring a cut-out

For someone who will run a Notched Measure session (the Measure step of the Notched app) or read a profile that one made. Notched Measure measures the cut-out of a Mac's built-in display (a notch, or a hole from a hole seed) with no camera session: the observer judges stimuli on the panel itself, and the app reduces those judgements to a profile with stated bounds. Reaching `measured` needs one close-up photo of the panel's subpixels (a phone through a magnifier or macro lens), whose digest the profile records; without it the session exports `seed` and names the cap ([Subpixel layout](#subpixel-layout)). A notch session is about 2,975 judgements and about 90 minutes; the trial counts of a hole's plans are under [A hole](#a-hole), with no duration.

The camera methods, which draw a target for photographs instead of asking an observer, are described under [Camera methods](contributing-profiles.md#camera-methods).

What a profile made this way says, and does not say, is set out under [Claims](#claims).

## The Measure step

Measure is an optional step of the Notched app: nothing else needs it, and a seed from the fit is enough for a first outline. Its row on the home screen reads "optional" until a session is run, then "done" with the day of the newest session. Press Measure, or key 3, to open its window: the Measure, Report and Inspector tabs this page describes. The method and the file formats are the same as they were when Notched Measure was an app of its own; the folder the app keeps its sessions, panel descriptions and camera targets in is still `Notched Measure`, so a session saved by the old app opens, and shows in the Report tab, as it did.

Leaving is always allowed. Close the window (its red button or ⌘W) and the home screen comes back, read again. A probe, a camera target or a session on the panel is put away with it, and nothing is reduced. Each answer is on disk the moment it is given, so a session left in the middle keeps every answer: the home screen then reads "in progress", says how many answers are saved, and its button reads Continue measuring. That button opens the window and carries the session on from its log, on the same display, with alignment asked for again; the answers already given are never asked twice, and the log gains only the new lines. A session that stopped on Q, or a log with a line a crash cut short, is carried on the same way; a log that no longer replays, or one of another display, is refused with the reason. With a session in progress, Start a session in the Measure tab begins a new one beside it.

## Before a session

- **Room.** Dark, with no lamp reflected in the screen.
- **Display.** The [display conditions](checking.md#display-conditions) of the checks, and brightness fixed for the session.
- **Posture.** About 50 cm from the screen, one eye open, the other closed or covered, the same eye for the whole session.
- **Glass.** The app asks once whether the display has glossy or nano-texture glass. Reflection alignment needs glossy glass.

Build and open Notched ([Build Notched](checking.md#build-notched) has the commands, after the one-time certificate), press Measure on its home screen, enter a handle, and choose the glass.

## The seed

A session starts from a seed: a contour of a notch on the panel's top edge, or of a hole (see [A hole](#a-hole); a display with no cut-out cannot seed one; see Shapes each tool handles in [the definition](definition.md)), within about a pixel of the edge everywhere. The probe makes one: it lights one pixel at a time at the notch's edge and asks whether any of it shows (Y or → for yes, N or ← for no or not sure, U to undo). The pixel blinks, 0.4 s lit and 0.4 s dark, so a single pixel is easy to find, and a steady violet line 8 px away, on the side away from the notch, points to it; the line is drawn outside the stimulus, so it adds no light to it. An explanation screen and a practice dot well clear of the notch come first (← on the practice dot shows a hint). It takes a few hundred questions; Return saves once the last one is answered. A row-mask file can start the probe instead of the reported rectangle, or serve as the seed directly. It is JSON: `version`, `model`, `panelWidth`, `panelHeight`, `source`, `updated`, an optional `confidence`, and `rows`, one per panel row from the top edge, each `[left, right]` in panel pixels or `[left, right, row coverage]` for a partly covered row. Probe a file and Import seed ask for its path, typed or pasted with `~` allowed and the last one offered again, or Choose in Finder, which shows hidden folders such as `~/.config`.

An edge is placed where the answers change from hidden to visible. When every answer in an edge's window is the same, the window is extended on that side, twice as wide each time, up to 128 px from the start value and never past the panel, so a start well off the edge costs a few more questions rather than the edge. Only when every answer is still the same does the edge keep its start value. No seed is saved when more than a quarter of the edges kept their start value, when a row's edge stands more than 2 px out from both neighbours in the same direction, among rows the probe placed (a wrong answer, since a cut-out's edges change steadily from row to row; a step to a row the probe didn't ask about is the start's error and is allowed), or when the session's sample plan can't place its points on the contour. The finished probe's screen says which, before Return. Each probe's answers are kept beside the seeds as `<display>.probe.json`, whether or not a seed is saved.

NotchFit makes a seed faster than the probe, by eye. It draws a one-pixel dotted outline over the notch, every panel pixel just outside the fitted edge, and a person sets it against the housing in three steps, each on one card 600 pt wide: Notch, Screen corners (the panel's four outer corners, fitted as two mirrored pairs), and Save. A dot that vanishes is behind the housing. Each step opens filled in, so the usual path is Return, Return, Return: Notch, the top corners, then Save, which writes the file, on a Mac whose bottom screen corners macOS reports square; a panel rounded at all four corners, or one with no outline from macOS, takes a fourth press for the bottom pair. The fit starts from the saved fit for the display; else from the most trusted published profile for it, never a hole profile; else, on macOS 26.5 and later, from the outline macOS reports (`NSScreen.bezelPath`, private): the notch's width and depth, its lower corners, and its shoulders as whole pixels, each a circle or a superellipse in tenths; else from the rectangle macOS reports, with the lower corners, shoulders and corner shape of the published profile of the nearest panel size (the smallest difference in width plus height, the most trusted of equally near ones), or with none when no such profile reads. Whenever no seed exists the outline is still read, for the screen corners. Save's Details say where the fit started: "Started from the saved fit.", "Started from the published profile <id>.", "Started from the outline macOS reports." or "Started from the box macOS reports." A fit started from the outline saves a second measurement, `macos-bezel-path`, in schema 0.6 ([Decision 0001](decisions/0001-path-derived-corner-trust.md)); a reopened outline seed keeps its corner and shoulder exponents. Values taken from a published profile are saved as the hand fit's seed, as a box start's are. A hole has its own stages, Place and Size, then Review ([A hole](#a-hole)). Left and right are one number: the sides stay mirrored about the panel's centre line, so each value applies to both, and no key sets them apart. A start whose sides differ, such as a seed saved apart, opens mirrored at the mean of the two sides, each value rounded to a whole px; Save's Details say "Left and right differed: both opened at their mean.", and nothing on disk changes until Save. Notch opens on the width. Its other parts, Lower corners, Shoulders and Corner shape, each already set, are reached in turn with A (adjust), which comes back to the width after the last; Return on any part goes on to Screen corners, so a person who skips a part keeps its value. A fit that started from the display outline has no Corner shape part, since the outline already states the squareness. Backspace (Back) goes to the part before; on the width it opens the card Esc opens. From Screen corners it goes back to the width, and from Save to the last rounded pair, else the width. On every card the filled button is Return's, last at the bottom right, and a click on a button does what its key does. Under the value the card names the keys that move it; More, a chevron and the word, lists the other keys, and Tab opens and closes it, or Details on Save; each new card opens with it closed. Shift makes the Notch's steps larger, 4 px a press in place of 1 (0.5 in place of 0.1 for the corner shape), and the screen corners' steps smaller. Every card has an x at its top right, which does what Esc does. Esc, or the x, opens a card, "Leave without saving?", with Start over (R), Keep fitting (Return), and Home (Esc): a second Esc leaves the fit for the home screen with nothing saved, R discards the fit in memory and returns to the width, and Return closes the card; the other keys wait. ⌘Q and the app menu's Quit quit Notched on every card, with nothing saved. Screen corners run alone from the home screen needs a seed saved for the display, as the corners are saved into it: with none, its row says "Fit the notch outline first" and Fit corners is dimmed. Its Review lists the corners, says where they save, and has Save corners (Return) and Home (Esc): Esc asks first, as the corners would be lost, and a seed already there is copied to its previous file first, after a second Return. Saving changes only the seed's corners: the notch, its status and every measurement it had stay as they were, and one hand-fit measurement of version `0.4.0` dates the corners, so the notch's own date does not move. The home screen's Screen corners row says how many corners the seed states ("4 of 4 set", "2 of 4 set" or "none set") and the day they were saved, and opening the step shows them as saved; opening it writes nothing until Return saves. A whole fit's Save card lists the two pairs, and the saved card counts them. Run alone, its step row reads Screen corners and Save, its first pair has no Back button, Backspace stops at the first rounded pair and never reaches the Notch step, and R begins the run again at that pair, still saving only the corners. On a screen whose every corner macOS reports square, the home screen shows the reason, "Every screen corner is square: nothing to fit.", in the Screen corners row, and dims its Fit corners button, whose key 2 does nothing. A seed or hole file already saved is never lost or replaced by leaving, quitting or starting over, and starting over keeps the handle and asks nothing again. The seed is written to the same file the probe writes, `seeds/<model>-<width>x<height>.json`. A seed already there is copied to `<model>-<width>x<height>.previous.json` first, one generation deep; the probe and a mask import keep the same copy. NotchFit starts from that file when it exists. A seed it saved with the sides apart is read back with both sides as saved, each with its own edge, lower corner, and shoulder, and the shared depth and squareness: the contour is read back only when the fit it gives draws the same vertices, to the thousandth of a pixel. The fit then opens mirrored at the mean of the two sides, as above. When a seed saved with the sides apart cannot be read back that way, the fit starts from its contour, mirrored, and Save's Details say "The saved fit has its sides apart and could not be read: this start is mirrored."; a seed whose contour gives no fit at all leaves the start to the published profile, the outline or the box, and Details say "The saved fit could not be read." Either way Save's one Return replaces the seed. A seed it saved with the sides mirrored reopens with its saved values too, read back the same way. Any other seed, or one whose contour no fit draws, starts from its two-radius model fitted to the contour, with circular corners and the sides mirrored. A hand fit is recorded as method `hand-fit`, with no sigma on any vertex and no error figures, and a session starts from it like any other seed. Build and open it as [Signing the app](../CONTRIBUTING.md#signing-the-app) describes.

H, on the width's card (under More as "hole"), switches to a hole: a circle or a stadium set by the edges of its box in two stages, Place and Size, where a square box is a circle, a longer one a stadium, and E keeps the box a circle. Switching keeps both fits. A hole fit is written at schema 0.4 with `cutout` hole and attachment interior, as method `hand-fit` version 0.2.0 (a notch whose sides differ records 0.2.0 as well; mirrored sides record 0.1.0). It is saved to `seeds/<model>-<width>x<height>.hole.json`, with one previous generation as `<model>-<width>x<height>.hole.previous.json`, and never to the display's seed file: a measurement session starts from the notch seed or from a hole seed, which Notched Measure's Seed picker offers; see [A hole](#a-hole). The notch fit runs only on a built-in display that reports a notch. Where macOS reports none, the home screen's card offers the hole fit alone (Fit hole), from a 40 px circle centred near the top; H does nothing there, and what is saved is still the hole file. The hole box is limited to the part of the window's picture band, 600 pt wide and 100 pt tall at the panel's top edge, that leaves room for its apron. Hole fits are tested on synthetic shapes only; no display with a hole was available, so hole support is not checked against real hardware.

Each card of the Notch step names the part the keys move, its value, and under it each key with what it does, as the drawings in `docs/design/screens/` word them. A dot that disappears is behind the housing, so the fit is too small there; a gap between dot and black is the fit too large:

- **Notch width.** The card reads "Notch width" and the width, such as 370px: → "wider" where a dot disappears at a side, ← "narrower" at a gap. ↓ or ↑ turns the card to "Notch depth": ↓ "deeper" where a dot under the notch disappears, ↑ "shallower" at a gap under the black; → or ← turns it back. More adds H "hole".
- **Lower corners.** "Lower corners", such as 24px, in cyan: → "larger" at a gap in the corner, ← "smaller" where a dot disappears in it. E, under More as "circular or elliptical", sets the width and height apart, such as 24 × 30px: → "wider", ← "narrower", ↓ "taller", ↑ "shorter".
- **Shoulders.** "Shoulders", such as 17px, in pink: → "larger" where a dot disappears near the top edge, ← "smaller" at a gap there. 0 px is the least, a side that runs straight to the top edge.
- **Corner shape.** "Corner shape", such as 2.0, in the lower corners' cyan: → "squarer" where a dot disappears at the corner's diagonal, ← "rounder" at a gap there.

Each part's buttons are Back (⌫) and Next (⏎). Its More lists, after the part's own keys, ⇧ "larger steps", A with the part it opens ("adjust lower corners" on the width, then "adjust shoulders", "adjust corner shape", and "adjust notch width" from the last part), B "blink" and R "start over".

A hole's stage opens with a goal sentence on its card, and a line for each misfit saying which key fixes it:

- **Place** (a hole). Goal: every yellow mark visible and touching the black hole. Marks disappear on one side and a gap opens on the other: move towards the side that disappears (← → ↑ ↓). Marks disappear all round or a gap all round: go to Size (⏎).
- **Size** (a hole). Goal: every yellow mark visible and touching the black hole, all round. A mark disappears: widen (→) or heighten (↓). A gap between mark and black: narrow (←) or shorten (↑).

Screen corners fits the panel's four corners as two mirrored pairs: Top corners, then Bottom corners. The left and right corner of a pair are one fit: a key moves both, both lines are drawn on the screen at once, and both are saved with the same curve and radius, so the two can never differ. A pair macOS reports square on both sides is skipped and shown as square, so a Mac with square bottom corners has one pair. A pair starts from the two sides macOS reports: the mean of their radii, rounded to a whole px (half a px rounds up), held between 1 px and half the panel's shorter side, and the mean of their exponents (a circle counts as 2), rounded to a tenth; a mean of 2.0 or less is a circle. If only one side is reported round, both start from it, and both are saved round. When macOS reports no outline, or a seed is saved, the app starts from a typical shape, a superellipse of exponent 4 and radius 70 px, for every pair without a saved one. The card reads the pair's name, "Top corners" or "Bottom corners", and its radius, such as R 76px, beside a fixed drawing of the pair's left corner (the right one is its mirror), in violet: → "until the whole line shows", ← "if there is a gap". → makes the radius larger, which moves the line off the corner into the glass, so a line the bezel cuts off shows whole; ← moves it back towards the corner, closing a gap between the line and the bezel. A press moves the pair 4 px of radius, 1 px with Shift (More: ⇧ "smaller steps"), stopping at 1 px and at half the panel's shorter side, so every whole radius can be reached from any start. Its buttons are Back (⌫) and Next (⏎). Return confirms the pair and moves on to the next rounded pair, then to Save. U, under More as "leave out", leaves both corners of the pair out at once, and Backspace returns to it. Return on a pair nobody moved from the typical shape (no outline from macOS) leaves it out as well, without a question, so a guess is never saved as fitted; a pair from the outline or a saved fit is confirmed by Return. A typical shape that looks right is kept by a 1 px move (Shift and an arrow) before Return. The Save card has a row for each pair: its radius, "Square", or "Not measured" for one left out, which Backspace goes back to. Saving writes the corners as `panel.corners` in schema 0.7, four corners as before, with no `technology`: both corners of a confirmed pair are written with its curve and radius, a pair macOS reports square on both sides is `square`, and a pair left unmeasured, or never reached, is left out; a fit that confirmed none writes the same bytes as before. A hole file states them the same way. Reopening the seed puts each pair back as saved, already fitted: a pair whose two sides the seed states alike starts on that shape, one left out on both sides reads "Not measured", and a seed with no corners starts them as before (the seed's presence means macOS's outline is not read). A seed saved before the corners were paired may state the two sides apart, such as R 72.413 · n 4.035 and R 70.188 · n 4 from 0.5.0: the pair opens at the start rule applied to them, R 71 · n 4, and Save's Details say so: "Top corners saved as R 72.413 · n 4.035 and R 70.188 · n 4: both open at R 71 · n 4. The seed changes only when saved." A side left out or square beside a round one opens from the round side. Opening, leaving and starting over write nothing; the seed changes only when Return saves. Start over brings the saved corners back as they opened. Only the seed's corners count; the hole file's are read only when no seed file exists. The values stay a seed's, hand-fit with no error figure. The yellow lines are drawn at their own size on the panel's corners by a click-through window over the whole screen, so a cut-off line is judged against the glass; the card's drawing is the same for every radius and never shows the fit. The same window fills the area round each corner of the active pair (a square of 300 px at least, 2 R when that is more) with the slack's dark grey, so the line and the bezel's edge read against it whatever the wallpaper, and draws a large yellow arrow in each that points at its corner. The fit is judged there: both lines follow the bezel all the way round, on the last lit pixels, with no grey beyond them and no part of them cut off. Every pair draws its first view at once, from the outline macOS reports or from the typical shape. The notch's dots are hidden in this step.

Save lists the values, and it is the only step that writes. Its card is titled "Review", with the chip "Hand fit", the notch's outline at its left, and a row for each value: "Notch" (width × depth), "Lower corners", "Shoulders", "Top corners" and "Bottom corners". Its buttons are Start over (R), Back (⌫), and Save (⏎), which writes the seed and shows the saved card at the bottom right. With a seed already saved, the note "Replaces the saved fit." shows and the button is Replace (⏎): that one Return replaces the seed and keeps the old file as the previous one, so three presses of Return from a saved fit still reach a saved file. Details, opened with Tab, hold the file's path and a Finder button (F), which shows the saved file, or the seeds folder when there is none, and writes nothing; then where the fit started, the corner shape, what macOS reports, a pair's saved-apart line, "The saved fit is kept as the previous file." when a seed is replaced, and what the file is, such as "seed · method hand-fit, schema 0.3 · no measured error · not shown as the outline."

NotchFit states two figures, both tested. Resolution: every value is a whole panel pixel, so one pixel too far in hides a row or column of dots and one pixel too far out leaves a row or column of slack, on the changed edge only. Outline accuracy, for a hole: the written contour lies within 0.002 px of the circle or stadium the box describes. No outline accuracy is stated for a notch.

![NotchFit's HUD card in the Screen corners stage on a panel macOS reports rounded at all four corners, fitting the bottom pair 4 px from the outline: the goal, the pair's name "Bottom corners, 2 of 2" with a small map of the screen at the right end of its row marking both bottom corners, the magnified crop of the bottom left corner with its caption "8× magnified · 1 px a square" under it, the two pairs as chips each with its state (set · R 68, fitting), the keys, and the Start over and Home buttons](images/notchfit-screen-corners.png)

![NotchFit's HUD card in the Screen corners stage with no outline from macOS, on the top corners at R 70 px, asking "Leave these corners unmeasured?" after Return on a pair that was never moved; the question is below the two pairs' chips and the keys, above the Start over and Home buttons](images/notchfit-screen-corners-ask.png)

![NotchFit's HUD card in the Corners stage, with the lower corner radii and the keys that change them](images/notchfit-corners.png)

![NotchFit's HUD card in the Detail stage, with the corner squareness and its keys](images/notchfit-detail.png)

![Simulated: NotchFit's review card on a Mac17,2 test display, listing centre, width, depth, corners, shoulders, the file it saves to, and the status seed, with the optional "Squarer corners (optional)" control apart from the keys that go back, cancel, and save](images/notchfit-review.png)

![Simulated: NotchFit's review card with the top corners set from macOS and the bottom corners left unmeasured, listed as not measured, and the line saying Backspace goes back to set them](images/notchfit-review-unmeasured.png)

A seed is never presented as the outline. If the seed is too far from the edge somewhere, the session reports those points as out of range and leaves them out; plan the next session from the result.

## A session

The session runs in eight blocks of about 11 minutes, each covering one region of the notch. Each screen carries only the step at hand. Before each block:

1. A screen asks to close one eye and keep it closed. Press Return.
2. The screen goes dark and shows a ring where the block's points are. Move the head until the open eye's reflection sits inside the ring, so the line of sight is square to the glass there.
3. Press Return.

With nano-texture glass there is no reflection; place the head at a fixed, measured position instead, and the app widens every interval by the parallax that position could carry.

The first time each kind of picture comes up, a card describes it and its keys; Return shows it. Each trial shows one stimulus until it is answered, with its question on one line near the bottom edge, far from the notch. A key that does not answer the picture brightens that line and names the keys that do:

| Stimulus | Question | Keys |
| --- | --- | --- |
| Two vertical edges, one below the other | Is the lower edge left or right of the edge above it? | ← → |
| Two horizontal edges, one beside the notch | Is the edge beside the notch above or below the notch's bottom edge? | ↑ ↓ |
| Two dots on grey | Is the outer dot or the inner dot brighter? | ↑ outer, ↓ inner |

Space means "can't tell". It is recorded, kept out of the fit, and counted towards the block's lapse rate, so use it rather than guessing. P or Esc pauses at any time; resuming asks for alignment again. A change of the built-in display's mode, scale or colour profile, or a closed lid, pauses at once and names the change; once the display is back as it was, Return asks for alignment again and repeats the picture that was up. Every answer is saved as it is given.

Between blocks the app shows the current estimate: the contour, each point's 95% interval, and the rectangle macOS reports. Rest the eyes before continuing.

Some trials are calibration: the same tasks against a virtual housing drawn away from the notch, whose edge the app knows. The app draws it by switching individual subpixel colours off, so its edge cuts the panel's red, green, and blue stripes the way the real housing does. Each vernier point has its own calibration point with the same gap between the two edges, since judgements across a wider gap are less precise. They measure the observer's own bias and precision on this screen that day, and the reduction removes the bias.

Where the edges are compared differs by place. On the sides, the second edge is drawn below the notch. On the bottom, it is drawn beside the notch, so vernier points stay within 40 px of a corner, and the bottom's middle is measured by the brightness task alone.

The stripe layout the app assumes is RGB stripes with a black matrix around each. The session's log records it. A format 1 log, which records no layout, reduces as an evenly lit pixel; a later log without a layout is refused. A reduction under a corrected layout is not built: a log is reduced under the layout it recorded.

## A hole

A hole is a closed contour, a circle or a stadium, inside the panel or, as an island-style stadium, on its top edge. NotchFit saves a hole fit as `seeds/<model>-<width>x<height>.hole.json`, a file of its own: it is never the display's notch seed. Notched Measure shows a Seed picker, Notch or Hole, only when that file holds a valid hole seed, and every launch starts on Notch. NotchFit places holes inside the panel only: its box keeps one pixel clear of every edge, and a hole seed on the top edge is not loaded. The app's probe is a notch's unless it is launched with the environment variable `NOTCHED_MEASURE_PROBE_KIND=hole`; then it probes every row and saves a hole on the top edge to the hole file, and the Seed picker offers it once saved. The window has no control for this. "Probe a file" takes the same kind, so with the variable set it saves a hole seed too. The app cannot tell whether a display has a hole; choosing Hole on a notched Mac measures a hole that is not there.

A hole display that reports no notch cannot be fitted or measured yet. NotchFit refuses a built-in display unless macOS reports a notch on it, so no hole seed is written there, and the app's probe starts from the reported rectangle, so it needs one. `Notch` returns nil for a display that reports no notch, so `Notch.builtIn()` gives no outline on it. Whether macOS reports a notch on the catalogued hole displays (the rows whose expected kind is `hole`) has not been checked.

The sample plan treats a contour that meets no part of the panel's top edge as a hole's, and one that meets it as a hole's too when the seed's kind is `hole` (see [A hole on the top edge](#a-hole-on-the-top-edge)):

- Points lie round the whole contour, within 0.05 px of it at 1/16 px, in classes named by the way each point's outward normal faces: `hole-top`, `hole-right`, `hole-bottom` and `hole-left` on straight edges, `hole-arc-top` and so on on arcs. A corner or shoulder run, or a contour that is one run all the way round, counts as an arc.
- Matching places a point every `sqrt(0.4 / curvature)` px, at least 3.5 and at most 15, so that linear interpolation between neighbours stays within about 0.05 px of the arc; at most 64 points, past which every spacing stretches. A circle of radius 12 has 22 points, one of radius 20 has 36, and one of radius 60, which meets the limit, has 64.
- Vernier is placed only where it holds: on a straight stretch within 1 degree of a panel axis, its points within 0.1 px of its chord and at least 10 px long. A vertical stretch takes four vernier points compared with a boundary drawn beyond the hole's nearer end, above or below it; a horizontal one takes two points within 40 px of each end, compared with a boundary drawn beside the hole. Every vernier point has a matching twin at the same place and its own calibration point. A circle has no such stretch, and a tilted stadium none either.
- Calibration is placed about the panel's centre, or a quarter of the panel's height below or above it, whichever keeps every calibration stimulus on the panel and 32 px from the hole's bounding box; a plan with no such place is refused by name.
- A contour within 16 px of a panel border, narrower than 12 px either way, or running counter-clockwise is refused by name.

Notched Measure passes the seed's kind with the contour, and the plan refuses by name a notch seed whose contour does not meet the top edge and a hole seed that touches the top edge at one point instead of running along it. A hole's report and live estimate draw no reported notch rectangle and state no centring on the panel.

The reduction rebuilds the contour as a closed one, with no top run and no end: the start is smoothed by a moving average that wraps, the offsets by a periodic smoothing spline, and the bound of a vertex is taken from the points beside it round the contour, the last and the first being neighbours. The profile states `cutout` kind `hole` with attachment `interior`, schema 0.4 (`top-edge` for a hole on the top edge). The `monotonic` and `reported-rectangle` checks, which state properties of a notch, are not made. Width and centre come from vertical vernier pairs, when there are any, each side's points taken in order of height and paired in that order, so a pair lies at one height.

Simulated sessions, three of each shape (observer as under [Expected precision](#expected-precision), eye over the hole at 50 cm; a circle of radius 20 and a stadium 136 px long (100 px of it straight) and 36 px wide, each started 1 to 2 px off):

| Shape and class | Vertices | Within 1.96 sigma of the truth | 95th percentile of the error, px |
| --- | --- | --- | --- |
| Circle, arcs | 1,794 | 1.000 | 0.50 |
| Stadium, straight | 2,991 | 0.997 | 0.20 |
| Stadium, arcs | 1,692 | 1.000 | 0.32 |

A circle or stadium fitted to the measured contour with `fitHole` lands up to 0.072 px (stadium) and 0.25 to 0.32 px (circle) from the true centre; the circle's radius is 0.12 to 0.17 px off, the stadium's half length up to 0.112 px and radius up to 0.073 px. The circle's figures are larger because about a third of its points lie beyond the matching bar's range from the start, and are left out. With the truth's own offsets as estimates and no observer, the contour lies within 0.009 px of a circle and 0.053 px of a stadium at a point sigma of 0.005 px, and within 0.08 and 0.213 px at 0.05 px; the stadium's larger figures are at the joins of its straights and arcs.

The plan made from the start contour of the simulated circle (a radius of 19 px) has 35 measured and 3 calibration points, 1,435 trials; the one made from the simulated stadium's start (half length 51 px, radius 17.2 px) has 60 and 11, 2,870 trials, at 35 trials per measured point and 70 per calibration point. No hole session has been timed, so no duration is stated; the 2,975 trials and 90 minutes are a notch's.

A circle has no edge with both vernier and matching points, so `task-agreement` has no pair to test and fails by name; a circle's profile is `measured` at most, never `corroborated`. Two simulated stadium sessions on two dates pass `task-agreement` and the vernier-precision check (σ₀ 0.158 and 0.041 px, limit 0.30) and still reduce to `measured`. In these seeded sessions the fatigue check fails in the first session, a block's lapse rate being 0.106 against a limit of 0.1, so the profile cannot be `corroborated`; the figure belongs to these sessions, not to stadiums in general. Simulated logs are held at `seed` like every simulated log.

## A hole on the top edge

An island-style cut-out is a stadium whose top side lies on the panel's top edge: kind `hole`, attachment `top-edge`. It is neither a notch (no straight sides, and its edges widen and then narrow going down) nor an interior hole (it has a run along the edge that no observer can measure). The tools take it as follows, all on simulated answers and sessions, none on a display with such a cut-out.

- **Probe.** `Probe` works on it as on a notch, but `defaultProbeRows(mask, kind: .hole)` probes every row, since no row between the spot checks is straight, and `seedProblems(kind: .hole)` checks the result with the hole plan, not the notch's, which has no sides to hang from. Starting from the reported rectangle, every edge of a simulated stadium (half lengths 30 to 50 px, radii 18 and 22 px) is within the half pixel, and the bottom edge is set to the middle of the first row that shows, as for a notch. The rows at the ends of the stadium, 14 px from the rectangle, take up to 10 questions, the others six or fewer. A last row that is only partly covered shows whole whatever its edges, so its left and right edges stay at their start value and are listed as not placed. `seedProfile(from:cutout:)` states the kind for the seed. The app's probe passes the kind on when launched with `NOTCHED_MEASURE_PROBE_KIND=hole`, tested on a simulated stadium through the app's own probe and seed path, not on a display.
- **Sample plan.** With seed kind `hole`, a contour that runs along the top edge is planned as a hole whose run along the edge is left out: the points lie on the rest of the contour, a reference spot that would fall off the panel is set 10 px to the side, the other three borders keep their 16 px margin, and the bottom straight takes vernier points near its ends. The synthetic island's plan has 46 measured and 7 calibration points, 2,100 trials.
- **Reduction.** The contour is rebuilt as a notch's is, the run along the edge kept at y = 0 with no uncertainty, and the profile states attachment `top-edge`. The `monotonic` and `reported-rectangle` checks are not made. Width and centre are not stated, having no vertical pair.

No display with a hole was available, so hole measurement is not checked against real hardware.

## Subpixel layout

An observer profile stays `seed` unless a panel description states the panel's subpixel layout and says that a photo verified it, and the layout it names is `rgb-stripe` or `bgr-stripe` and is the one every log assumed. Without that, the reduction reports the status the evidence supports and holds the profile at `seed`, naming the reason:

| Reason | Holds the profile at `seed` when |
| --- | --- |
| `subpixel-layout-unverified` | there is no panel description, or its layout has no photo verification |
| `subpixel-layout-mismatch` | the photo-verified layout name differs from the layout a log assumed (`rgb-stripe` for RGB stripes, `bgr-stripe` for BGR), or is any other name, `uniform` included; a format 1 log names no layout and is always capped |
| `simulated-observer` | a log's header says the answers came from a simulated observer |

The reasons are independent; the status is the lowest of the caps. A profile above `seed` by an observer method that lacks a photo-verified `rgb-stripe` or `bgr-stripe` layout fails `notched validate` with `observer-layout-unverified`, so `export` and the MCP tools refuse it. Camera methods average the stripes in the photograph and never use the stripe model, so the rule does not apply to them.

The rule applies to every profile file, not only to a fresh reduction: a local measured or corroborated observer profile without a photo-verified `rgb-stripe` or `bgr-stripe` layout does not validate. Notch's extra profiles, the bundled lookup and the tools' profile listing skip it without a message, so none finds it; `notched coverage --profiles` refuses the folder with a `profile` error naming the file. Reduce its logs again with `--panel`, or in Notched Measure with a panel description, to get a profile that validates.

The reason for a cap is an analysis of the reduction's one-dimensional light model, not a measurement on any panel. With BGR stripes shown and RGB stripes assumed, a side edge's estimate moves by about 0.24 px; the test `wrongStripeOrderBiasMatchesTheAnalysis` bounds it between 0.23 and 0.26 px. The 95th-percentile error of simulated sessions is 0.43 px on the sides and corners and 0.23 px at the bottom's middle (see [Expected precision](#expected-precision)), so the BGR error is 56% of the side bound. It is systematic: the stripe phase is constant along a side, so more points do not average it away. Calibration (V0 and M0) judges total light, which a channel switched off removes wherever its stripe sits, so it cannot see the error. The bottom edge crosses every stripe alike, so the stripe order does not matter there; the same test checks that. Other layouts (an evenly lit pixel, OLED-like, PenTile, diamond, and any other name) are not modelled, so no figure is stated for them and they are always capped.

After verification the stripe order is known. The apertures (0.8 of a stripe's width, 0.9 of the pixel's height) are still assumed, and no figure is stated for an error from them.

To verify the layout:

1. Photograph a white area of the panel through a macro lens or a magnifier, so the stripes and their order show.
2. Compute the photo's digest: `shasum -a 256 photo.heic`, and write it after `sha256:`.
3. Write the panel description, the `panel` block of a profile. The digest in this example is that of the text `synthetic photo`, not of a photo:

   ```json
   {
     "technology": "lcd",
     "subpixelLayout": {
       "name": "rgb-stripe",
       "verification": "photo",
       "photoDigest": "sha256:98dd5a38c3b23df2e3f064b4235b963575a16671c1ee3c9b9903381f4b5e4000"
     }
   }
   ```

   `technology` is `lcd`, `mini-led-lcd`, or `oled`. `verification` is `none` or `photo`; `photoDigest` goes with `photo` only. A file with another key, a layout name outside lowercase letters, digits, and hyphens (1 to 64 characters), or a digest that is not `sha256:` and 64 lowercase hex digits, is refused with a `file` error.
4. Give it to the reduction: `notched reduce session.jsonl --panel panel.json --out profile.json --json`, or in Notched Measure, Report tab, Panel description.

The photo is never read by the tool and never stored in the repository. The digest proves that a photo existed when the file was written, not what it shows, so a reviewer may ask for the photo, as for the trial logs. The panel description goes into the profile (schema 0.4), and its block (technology, layout name, verification, photo digest) is a parameter of the evidence digest: the same logs reduced under another layout name, with a verification of `none` instead of a photo, with another photo, or with no panel description give different ids. A reduction without `--panel` keeps the evidence digest and id it always had.

## The report

The Report tab reduces one session, or sessions from different days together. It opens with what a person acts on:

- the status: `measured` from one session; `corroborated` from sessions on two or more days whose two tasks agree on the straight edges, by an observer whose calibration allows it; and, when caps hold it at `seed`, how many;
- the width and the centre to 0.1 px, separately: a sideways head offset moves both sides of the notch the same way, so width is more reliable than position;
- a plain sentence for each cap (see Subpixel layout) and each failed check, and one line counting the checks that passed.

Details, closed at first and left as it was last time, holds every line with its full numbers: each cap's reason and detail, the panel line, which names the saved layout and the start of its photo digest, or says none is stated, the width and centre to 0.001 px, each segment's 95% bound for each task, the calibration results, and every check with its limits and whether it passed.

Panel description in the Report tab stores a panel description file for the display and reduces the sessions of the current report again with it; every later reduction of that display's sessions uses it.

Export the profile, saving it in `~/Library/Application Support/Notched/measured` (the Results screen lists it there; in the seeds folder every `notched` command would skip it with a warning), and the trial logs as its evidence. The logs are text and hold no personal data beyond the handle. To use the profile, pass its folder with `--profiles` or its file as `profile` ([`agents.md`](agents.md)); to publish it, see [`contributing-profiles.md`](contributing-profiles.md).

The seeds are in `~/Library/Application Support/Notched/seeds` (the folder was `Notched Measure/seeds` up to 0.4 and moves on first use): the seed as `<model>-<width>x<height>.json`, a hole fit beside it as `<model>-<width>x<height>.hole.json`, and a probe's answers as `<model>-<width>x<height>.probe.json`, which the tools passing over seeds leave out without a word. The app keeps its other files in `~/Library/Application Support/Notched Measure`: each session's trial log as `sessions/<date>-<n>.jsonl`, and a panel description as `panels/<model>-<width>x<height>.json`. `notched reduce` reduces those logs too, so a profile can be made again from them without the app:

```sh
notched reduce ~/Library/Application\ Support/Notched\ Measure/sessions/2026-11-03-1.jsonl --out profile.json --json
```

`--panel panel.json` adds a panel description. With `--json` the summary lists `statusCaps`, each with `reason`, `status`, and `detail`, empty when nothing caps the status; the text report prints one `status capped at seed: <reason>: <detail>` line per cap. `--panel` applies to observer trial logs only.

| Check | Fails when | Effect |
| --- | --- | --- |
| `matching-bias` | Calibration shows matching off by more than 0.1 in visible fraction | No profile: dimming or the transfer curve needs fixing before corner data counts |
| `matching-transfer` | Matching against known fractions is not linear | No profile |
| `simple-curve` | The contour crosses itself | No profile |
| `vernier-precision` | The calibration spread for edges with no gap between them, fitted across the calibration points' gaps, is above 0.3 px | The profile cannot help corroborate; practise and repeat |
| `fatigue` | A block's lapse rate above 0.1; blocks above 0.15 are left out | The profile cannot help corroborate |
| `task-agreement` | Vernier and matching disagree on the straight edges (χ², p < 0.05) | No corroboration |
| `range` | A point's edge lies beyond its stimulus | The point is left out |
| `monotonic`, `reported-rectangle` | The insets shrink going down by more than the rows' own uncertainty, which on a corner or shoulder is its vertex sigma, 5 times wider there; the sides or bottom are more than 1 pt from the reported rectangle (shoulders left out) | Reported for review |

## Expected precision

These figures are from simulated sessions, not from any observer or panel. The simulation assumes an observer whose vernier spread is 0.15 px for edges with no gap and grows by 1% of the gap beyond, as published vernier thresholds do (Westheimer and McKee 1977; Whitaker and colleagues 2002; Levi and Klein 1992). It also assumes the stripe layout above, an edge 0.5 mm above the pixels, and reflection alignment within 5 mm. A real observer's calibration measures their own figures.

| Quantity | 95th percentile of the error, px (12 sessions) |
| --- | --- |
| Width | 0.33 |
| Centre | 0.21 |
| Sides (vernier) | 0.43 |
| Bottom near the corners (vernier) | 0.31 |
| Bottom's middle (matching) | 0.23 |
| Corners and shoulders (matching) | 0.43 |

Over 50 simulated sessions, every task and segment's reported 95% intervals held the true edge for at least 93% of in-range points (94% measured on macOS, the margin covering floating-point differences on other platforms); points whose edge lies beyond their stimulus are left out. The tests hold each figure here at most 0.01 px above the value stated.

The contour's vertices are held to their bounds as well, apart from the points. A vertex is inside its bound when its distance from the true outline is at most 1.96 times its sigma. In the same 50 sessions (probe start), the shares by segment kind were: bottom 0.993 of 82950 vertices, corner 1.000 of 15200, shoulder 1.000 of 3720, side 0.999 of 19450. From a rough hand-fit start, with circular corners where the truth's right corner is squarer and up to 2.2 px off, 8 sessions gave bottom 0.983 of 13264, corner 0.970 of 2200, shoulder 1.000 of 578, side 1.000 of 3064. The tests require at least 95% for each kind in both. Within a session the vertices of a corner are strongly correlated, so these shares rest on 8 to 50 corners, not on the vertex counts. The error figures (`contourMax95Straight`, `contourMax95Corner`) are computed over these vertices; the same sessions held at least 95% of vertices within their kind's figure.

For a camera reduction, simulated stations with three photos whose positions scatter 0.1 px held their truth in 96.4% of 21 109 cases (the test requires 94.5% to 97.5%, so neither too narrow nor needlessly wide). Four rendered sessions of three photos from different poses gave straight vertices 0.976 of 4583 and corner vertices 0.975 of 803 inside their bounds; the test requires 94%. The simulation has no focus error, no blur-model error and no parallax from the photo position, which a bound from the photos' spread does not include.

## Claims

A profile measured this way states "Instrument verification: none (observer method)". It claims:

- the outline at normal incidence, with each segment's 95% bound from the session's own statistics and the observer's calibration;
- the width apart from the position, the width being the more reliable.

It cannot claim:

- that the outline matches the housing in millimetres, or any accuracy traceable to an instrument;
- anything about viewing from a normal head position: the outline is defined square to the glass, and at other angles the edge appears moved by the unmeasured parallax.
