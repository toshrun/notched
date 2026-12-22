# Rigging

## Experience (owner principle, 2026-12-17)

Source: `~/code/skills/skills/product/product-lab/references/experience.md` (Rex Terminal as a reference for how powerful software should feel). Library-level rules; each product lab applies them per product and the audit fails on a miss.

| Rule | What a frame set must show |
|---|---|
| E1 Onboarding | a first-run flow, frame by frame, from install to the first useful result; no more steps than needed; nothing asked that a default could supply |
| E2 One interaction model | one way to approve, one way to open, one way to copy per kind of thing; the same action never done two ways |
| E3 Progressive disclosure | a default view, and a visible path (disclosure, menu or command) to every advanced capability; advanced controls stay out of the default view |
| E4 Defaults table | every setting with its default and why; no setting without a default; no question that the defaults answer |
| E5 Step counts | the steps of each core task, before and after; a longer task needs a stated reason; no confirmation that guards nothing |
| E6 Full state set | hover, press, focus, disabled, loading, success and failure on every control (library.html draws them); motion timings; no wait without feedback |
| E7 Extension points | where new capability lands (a command, a menu, a plugin point) without a new screen or setting |
| E8 No internals | plain words in the primary UI; internal ids, flags and file paths only in hover, details or the ledger |

## State badge (R12, owner 2026-12-17)

- A state glyph never floats bare: it sits in its badge (row lead and inline) or becomes a dot (dense lists).
- `glyph(state, 'lead')` 20px for a row lead; `glyph(state)` 16px inline, also inside chips and nodes; `glyph(state, 'dot')` 8px, no glyph.
- The badge is a filled circle: a tonal tint of the state hue, the glyph in the hue (`--tint-<state>`, `--on-tint-<state>`); inside a tinted host (chip, node) the circle takes `--badge-host-<state>`. Neutral states use the selected surface. Both pairs pass AA.
- Terminal and NO_COLOR output keeps the bare glyph character; no circle.
- geocheck fails a state glyph outside a badge and a glyph off the circle's centre (proved on `proof/badge-rule/bare.html`).

## Tonal and filled buttons (R10, owner 2026-12-17)

- Filled (`.btn.primary`, accent fill): the one primary action per region. Go (`.btn.go`, solid green): the single positive action of a screen (merge).
- Tonal (`.btn.tonal`, optional `.passed .running .you .failed .decision .accent`): a tinted fill of the state or role hue with the label in that hue; for a secondary positive or state-specific action ("Relaunch Now" beside a green notice, "Try again" beside a red one). Never two filled buttons in a region; any number of tonal ones.
- Go is a filled style (D2, R47): one filled primary per region. The one primary merge is `.btn.primary.go` (filled); a merge beside another filled primary is tonal go (`.btn.tonal.go`: passed tint, label in its own hue). `shell.js` `askRow` applies this; no page demotes a button itself.
- Round icon button (`.btn.icon.round`): close and dismiss only.
- Notice (`.notice`): status glyph and coloured title on one row, actions right-aligned, a hairline, then one plain reassurance line answering the worry before it is asked.
## A button's run: busy, passed, failed (R56, S1-25, S1-26)

One model for every product; library.html section "A button's run" draws it.
- **Idle to busy:** the same button keeps its own style (filled, go, default or tonal) and gains `.is-busy`: a spinner takes the place of its glyph, the label turns to the -ing form ("Saving", "Merging", "Exporting"), clicks are ignored. Never swap a busy filled button for a tonal one, and never colour it by state.
- **Passed:** the button is replaced in place by a tonal passed button (`.btn.tonal.passed`): the passed glyph and a past-tense label ("Saved", "Merged", "Exported").
- **Failed:** replaced in place by a tonal failed button (`.btn.tonal.failed`): the failed glyph and "Try again", which re-runs the action. The reason goes in a banner, notice or field message, not in a status line beside the button.
- **Instant actions** (no busy phase) go from idle straight to passed or failed. A glyph plus a mono status line beside an unchanged button is not an outcome form.
- Product code sets the classes; no page draws its own busy or outcome style (checked by `tools/lint_private_css.py`).
- A button marked `primary go` keeps green hover (brighter) and pressed (darker) states; the accent hover and pressed fills belong to primary without go (R56, S1-24).

- Every state is drawn on library.html (default, hover, press, focus, disabled); tonal label pairs are AA-checked by `tools/build_palettes.py` (chip pairs) and `tools/build_identity.py` (accent tonal pair).


crew's design library: the rules, tokens and components shared by the Mac app (SwiftUI), the lab pages (HTML) and the CLI (terminal). The name is the ship's rigging: the lines that let a small crew work a large vessel.

## 0. Sources and outputs

| What | File | Edit? |
|---|---|---|
| Colour, per palette | `lab/palettes/palettes.json` | yes: the only colour source |
| Derivation (tints, text levels, glass, depth) | `tools/build_palettes.py` `derive()` | yes, with an AA run |
| Scales (space, radius, type, motion), components | `tools/build_rigging.py` | yes |
| DTCG tokens | `lab/rigging/rigging.tokens.json` | generated |
| CSS | `lab/rigging/rigging.css` (all palettes), `lab/system/tokens.css` (lab pages) | generated |
| SwiftUI | `lab/rigging/Rigging.swift` | generated |
| Terminal | `lab/rigging/rigging_term.go`, `lab/rigging/term.json` | generated |
| Component CSS (reference build) | `lab/system/crew.css` | yes; `var()` only |
| Terminal rules | `lab/cli/CLI-STYLE.md` | yes |

Build: `python3 tools/build_palettes.py && python3 tools/build_css.py && python3 tools/build_rigging.py`. Each step exits 1 on a failed contrast pair or a missing role. Checks: `tools/lint_literals.py` (no literal colour, nothing under 11px), `tools/geocheck.sh` (geometry, centring, spacing, clipping, crushed text, overlap), `page_check.py` (static audit).

## 1. Principles

1. **CLI first.** Every action in the app is a crew verb; the button names its command, and the CLI prints the same words.
2. **One colour, one meaning.** A state colour appears only beside its glyph or word. Colour never decorates.
3. **Only the owner's asks are loud.** Yellow marks what needs the owner; everything else is quiet.
4. **Dense, never cramped.** Rows over cards; no empty columns; no text crushed into narrow columns.
5. **Depth, not borders.** A soft drop separates layers; hairlines separate rows. Never a lit edge (R84).
6. **What Apple would do**, when in doubt.

## 2. Colour

### 2.1 Palettes

| id | Surfaces | States | Status |
|---|---|---|---|
| `midnight-vivid` (default) | Midnight blue-black | Monokai Pro family: lime passed, cyan running, warm yellow you, pink-red failed, lavender decision | round 4; owner to confirm |
| `midnight` | Midnight | saturated Tailwind-family | locked surfaces (L9) |
| `graphite` | Apple greys | Apple system colours | alternative |

### 2.2 Roles (every palette defines all of them)

| Group | Tokens | Use |
|---|---|---|
| Surfaces | `desk`, `surface-chrome`, `surface-content`, `surface-popover`, `surface-raised` (.05), `surface-selected` (.10), `surface-hover` (.07), `surface-tile` (.09) | desk behind the window; chrome for toolbars; content for the main sheet; raised for panels and rows; selected for one selection per region |
| Glass | `glass-window` (chrome .78), `glass-panel` (content .66), `glass-chrome` (.72), `glass-edge` | the window sheet and inset panes; blur 30, saturate 160% |
| Depth | `shadow-card`, `shadow-popover`, `shadow-lift` | drop under cards, panels, groups; lift for dragged rows. No lit edge on any side and no hard edge line: `edge-hi` and white are never drawn as an inset edge, and a drop shadow always has blur (no solid `0 Npx 0` line under keycaps, toggles or bars; R86) (owner, 20 Dec: "this highlighted edge drop shadow thing is BANNED form all designs, NEVER do this") |
| Text | `text-primary`, `text-strong` (.86), `text-secondary` (.72), `text-tertiary` (.62), `text-faint` (.55), `text-onAccent` | primary for titles and values; secondary for descriptions; tertiary for labels; faint for keys, ages, separators' words |
| Lines | `line-separator` (.10), `line-window`, `line-outline`, `line-keycap` | separators inset to the text; outline chips |
| State | `state-{passed,running,you,failed,decision}`, `tint-*`, `tint-*-line`, `on-tint-*` | state text, chip fill, chip edge, chip label |
| Identity | `id-{a,b,c}`, `id-*-tile` | repository monogram tiles, option only; ≥30° OKLCH hue from every state |

### 2.3 State meanings

| State | Glyph | App | CLI | Never |
|---|---|---|---|---|
| passed | ✓ tick | gate ticks, passed chips | `✓` lime | for "done" steps (done is a neutral dot) |
| running | ◐ half circle | the running stop, its incoming line, running chips | `◐` cyan | for links or selection |
| you (needs the owner) | ! | asks, counts, the one primary button, the waiting stop; also the one warning mark (a standing risk the owner should know, such as a repository that merges without a review gate), in the app and the CLI | `!` yellow bold | for decoration |
| failed | × cross | failed gates, the fix loop, failed chips | `×` pink-red bold | for destructive buttons |
| decision | ◆ diamond | held decisions | `◆` lavender | — |
| pending | ○ open circle | future steps | `○` faint | — |
| done | • dot | finished steps | `•` secondary | the passed tick |
| off | – dash | paused, excluded, not recorded | `–` faint | for queued or waiting (those stay ○), for a pin (the lock), for a refused rule (×) or for a warning (!) |

Rule: hue distance between any two states ≥40° OKLCH (Vivid 40°; the Midnight alternative sits at 39° and is not the default); every text pair ≥4.5:1 (build fails otherwise).

## 3. Space

Scale 4 · 8 · 12 · 16 · 24 · 32 (`s1`–`s6`). Named gaps: inside a block 8, a stack of like things 12, between blocks 16, between sections 24, page padding 24, pane padding 20, between inset panes 8. Inside controls only: 2 (segment track), 6 (icon to label), 1 (split button). geocheck enforces the scale with these named exceptions.

## 4. Shape

Radii: window 26, card/panel 12, row/stat 8, code/small tile 6, chip/button pill (half the height). Inner radius = outer − padding (concentric). Corners continuous (`superellipse(1.4)`; SwiftUI `.continuous`). Shape language bouba (L11).

## 5. Type

| Style | Spec | Use |
|---|---|---|
| title | 20/26 700 | page title, one per screen |
| heading | 15/20 700 | pane headers |
| section | 13/18 600 | section headers, row titles |
| body | 13/18 400 | everything readable |
| secondary | 12/16 400 | descriptions, meta lines |
| caption | 11/14 400 | footnotes |
| label | 11/14 600 +0.04em caps | group headers (REPOS, TOSH, UP NEXT) |
| mono | 12/16 | commands, code, output |
| mono-small | 11/14 | chips, keys, ages, times, command lines under asks |
| mono-strong | 14/20 600 | metadata values |
| count | 11/18 600 mono | the count |

Nothing under 11px. Chip and badge labels start with a capital or a digit (S16).

## 6. Motion

fade 120ms (hover, selection), lift 160ms (drag, chevron), sheet 240ms (popover in). Nothing moves under reduced motion. No looping animation except the running glyph's slow pulse, if any, and never on more than one element.

## 7. Components

Each lists anatomy, tokens, states, rules. "Owner state" = the owner must act.

### 7.1 Window and panes
- Anatomy: glass window (`glass-window`), toolbar (transparent: lights, segmented control centred, "Read at hh:mm" trailing), body of inset panes with 8px gaps: sidebar 240, content (solid `surface-content`, radius 12, `shadow-card`), pane 380.
- States: pane folds away under 1200px (badge carries the count); sidebar hides under 900px.
- Rule: content is the only solid sheet; the panes float on glass.

### 7.2 Segmented control (views)
- Anatomy: track `seg-track` radius 16, buttons 28 high, selected = `surface-selected` + `glass-edge` top light + `shadow-card`.
- States: rest, hover (`surface-hover`), selected, focused (ring), with badge (yellow count after the word).
- Rule: one selection; never a white fill.

### 7.3 Tree sidebar
- Anatomy: label REPOS; "All repos" row; per repo: chevron, monogram tile 20, name (ellipsis), count; meta line indented 40 with state dot; when selected and open, children (glyph + text, 24 high) under a hairline guide.
- States: rest, hover, selected (open), paused (meta "Paused · version %"), owner state (meta yellow), running (blue dot), idle, offline machine (meta "Air offline · last seen hh:mm", faint).
- Rules: one line per repo plus its meta; no chips on the name line; counts only when > 0; identity tints off by default.

### 7.4 Count
- Anatomy: mono 11/600, 18 high, min 20 wide, pill.
- Variants: ask (yellow tint, `on-tint-you`), quiet (`surface-tile`, `text-secondary`).
- Rule: a count beside asks is always the ask variant, and always equals `crew inbox` for that scope.

### 7.5 Button
- Variants: primary (`you-fill`, `text-onAccent`; at most one per region), go (`go-fill`, `text-onAccent`: the positive action, merge only; **provisional, owner checklist answer 2, to be confirmed on the decisions page**; contrast 11.55:1, AA; "waits on you" is never this colour: it stays the yellow needs-you badge or count), secondary (`btn-secondary`), plain, icon (28 square), split (pause + menu).
- States: rest, hover, pressed, focused, disabled (faint, no shadow), busy (label kept, a running glyph replaces the icon).
- Rule: a verb only; a hand-off names where it goes ("Merge in Terminal").

### 7.6 Chip
- Variants: state (tint fill + glyph + word), outline (policy: "Owner merges", "Hold label design", "Paused"), neutral (host).
- Rule: 20 high, mono 11/600, capitalised; a state chip always carries its glyph.

### 7.7 Ask row
- Anatomy: numbered tile 32 (pane 28) with the per-repo inbox number in yellow; title 13/600; detail line (what it frees, failed chip when failed); the command its button runs (mono-small, faint, wraps at spaces, never truncated: S14, S27); age; button.
- States: primary (first ask, yellow button), secondary, selected (Inbox list), failed (chip), stale (entry no longer in `crew inbox`: row fades and drops on next read), busy (command running).
- In a pane or menu: only the primary (or go) keeps its button, stacked under the text.
- Grid (owner, 2026-12-17): one strict grid per list, index | body | time | button. The list (`.askset`) owns the columns, every card and the batch header take them as a subgrid, so every button in a list is as wide as the longest label in it (geocheck 4n) and time and button share one vertical centre and one baseline (4o). Body: title, subtitle, command and note at one rhythm (`s1` between lines, no extra gap between command and note). The batch header ("Approve 1 and 3") uses the same grid and button column. In a narrow list (pane, menu, the Inbox column) time and button sit on one row under the body, aligned to the body column, in every card.
- Merge note: one line, "crew merge fails today (G43) · this button uses gh"; ledger ids sit in its hover title and the claims ledger, not the visible text.
- A wrapped command keeps `$` in a fixed gutter and every line at one left edge, breaking only at spaces (geocheck 4p).
- A merged state shows a green check (`state-passed`), never the neutral done dot.
- Batch row: "Approve 2 and 4 · crew do --repo tosh 2 4", only when ≥2 entries are OWNER: comments.

### 7.8 Inbox detail
- Anatomy: kind line (repo · kind · entry n), title 20, metadata tiles (4), Gates panel (merge entries), Command panel (verbatim), why, dock with alternates and the primary.
- Rule: sticks to the top; nothing is pushed to the bottom across a void.

### 7.9 Metadata tile (stat)
- Anatomy: label 12 tertiary, value mono-strong, optional state glyph; `surface-raised`, radius 8, padding 12, no lit edge.
- Rule: 2 to 4 in a row; values are facts from crew (counts, ids, commits, policies).

### 7.10 Gate row
- Anatomy: bot tile 28, name ("Test gate", "Review gate"), context line (what ran: `GATE_CMD`, review step), result glyph + commit.
- States: pending, running, passed, failed (with the finding count), skipped (role off, dashed).
- Rule: never `crew/test` or `crew/review` in the UI.

### 7.11 Grouped list and rows
- Anatomy: group (`surface-raised`, radius 12, `shadow-card`), rows with straight separators inset to the text.
- Reorderable: grip trailing; the dragged row lifts (`shadow-lift`, scale 1.01) into the gap where it lands.
- States: rest, hover, selected, dragging, disabled grip (until `crew queue move`, #343).

### 7.12 Steps list
- Anatomy: glyph, step, note, time; gate steps carry the bot mark.
- States per step: done, running, pending, passed (gate), failed (gate), waiting on owner, skipped (role off).

### 7.13 Map
- Anatomy: role lanes; stops (pills) left to right; gates (diamonds) with bot-marked labels; connectors with one 8px elbow; the fix loop in the failed colour under the lanes with one label; metadata tiles under the map.
- States: calm, running, failed with loop, waiting on owner (badge on the stop), owner-merge waiting at Merge, paused, offline, two items, role off (dashed).
- Rules: Map layout rule in SYSTEM.md.

### 7.14 Popover, menu, banner
- Popover: `surface-popover`, radius 12, `shadow-popover`, opens under its trigger, never covers the content it explains (geocheck).
- Menu rows: 8px radius inside the 12px menu (L4); shortcuts in keycaps; no ⌘P.
- Banner: machine or network trouble, one sentence plus the command that checks it.

### 7.15 Empty and edge states
- Nothing needs the owner: a short card plus Up next (never an empty column).
- No repos (first run): numbered runbook commands, `crew doctor`, copy a seed conf, `crew doctor --repo`, `crew status`; no add-repo verb exists.
- Machine offline: faint meta, last seen time, banner on Now.
- Stale read: "Read at hh:mm" turns tertiary after 2m and yellow-free; reading again is ⌘R.
- Long titles: one line with ellipsis in rows; full in the detail.

### 7.16 State components (S28)
Drawn first on the states page, now in crew.css.
- Command rows (`.cmdrow`): a label in secondary 12/16 beside a `copyCmd`; never truncated.
- Scope line (`.scope`, `scopeLine`, optional third argument of `copyCmd`): a `!` in the you colour and one 11/16 secondary sentence directly under a command that selects items it does not name (start without numbers, `--until-empty`, `batch new` without `--pick`, filter-only start). Says what the command will touch in plain words. In a `.cmdrow` it spans the command and note columns. Mandatory: `tools/cmdcheck.py` fails a broad command without it.
- Pips (`.pips`): attempts used of a cap, 8px dots; filled is used, open is left; mono count after them ("1 of 2").
- Box (`.box`, `.cols`, `.cols3`): a raised panel (surface-raised, card radius, edge highlight, card shadow) for one block of state detail; heading 13/600 with faint meta on the right.
- Sheet and toast (`.sheet`, `.toast`): one modal sheet per action (steer, take over, pause) with a field, option rows and a footer; after the action a toast names the result and offers Undo for the undo window.
- Entry numbers: per repository, under the repository's header, in the plain number tile; commands read `crew do --repo <repo> N`. A `repo/N` form is never drawn: `<repo>/<issue>` already names an issue (`crew steer crew/364`), so the same shape cannot name an entry. Prose says "tosh entry 2".
- Hero and numbered steps (`.hero`, `.steps-n`): first run only; each step a copy command.
- Fill (`.fill`): short facts (merged today, running elsewhere) under Needs you when the pane would otherwise stand empty.
- Bar rows (`.fbar`): counts by cause; bar width is the share, the count stays as text in mono.
- Stale (`.stale`): the last read dimmed, with its time, when GitHub or a machine cannot be reached.

### 7.17 Queue pieces (S29)
Drawn on the states page (frames 44 to 54) and kept in crew.css. The Queue is one lane per repository, because each repository runs its own loop; order, ends and pieces live inside a lane, and a piece never spans repositories. A piece is a set of queue items that move together or not at all. A free item draws nothing extra: the merge mark sits on the lane header, and a row is marked only where it differs from its lane.
- Merge mark (`.mm`): once, on the lane header (`CREW · ! you merge`, `SCAFFOLD · ✓ auto`). Unattended repositories: the passed tick and "auto". Owner-merge repositories: the you-colour `!` and "you merge". The mark states the repository's MERGE_POLICY and nothing else. A row carries a mark only where its outcome differs from its lane: a hold label (PR opened, not merged; C11), a hand-check item, a Mac-session item, or a piece line that stops. Never the mark on every row: five yellow `!` in an owner lane read as five asks. `crew queue --json` keeps `merge` per item. "Who merges" (pane) repeats the lane mark, never the done dot, and lists only the selected repository in a single-repository view.
- Lane header (`.qlane`, sticky at the top of the scrolling content): the repository, the merge mark, its machine and run kind, and the lane's own end, derived from its last row ("done about 18:10 if the asks clear by 16:00"). An end that waits on the owner reads "after your merge" under the time; ends are never added across lanes.
- No rail (owner, 2026-12-20). A piece stands `--s2` apart from the rows around it. A chain's tie (`.ptie`, `icon.link`, 14px, `text-tertiary`) sits on the separator above each dependent member, centred over the number column, and the separator starts just past it, so the glyph joins the two rows; its tooltip names the dependency. A group draws no tie: its members run in any order.
- Piece head (`.phead`, `.ptile`): a chain and a group each have a head row: the name tile (a group's name, or "Chain") with the kind as its tooltip ("Group · merges together, any order inside"; "crew#9933 depends on crew#9931 · runs right after it"; owner, 2026-12-20) and the piece's one grip at the right. Members carry no grip, so the piece is what moves. A locked piece (a member pinned or running) shows the lock in the head.
- Hover and drag: hovering or dragging any member highlights the whole piece.
- Link glyph (`.lk`, `icon.link`): 12px, `text-tertiary`, before the ref of a dependent outside a chain, with `Depends: #N` after it; inside a chain the tie replaces it and `Depends: #N` stays. A same-repository wait outside any piece keeps its outline "Waits on" chip and no glyph. A cross-repository wait is a ghost chip (`.chip.ghost`, faint, pending glyph, "not enforced") and a faint line, never the outline chip.
- Lock (`icon.lock`): replaces the grip on a pinned or running free item, and marks a pin in lists. A pin is a lock on one item, not a piece (no rail).
- Piece line (`.pline`): one line under the last member, aligned with the title column, as a state chip with its glyph. "Runs unattended · N items · about X" is the passed chip, no action. A group adds "Merges together · N of M ready" (neutral chip, pending glyph; G31). "Runs in order in one attended run · #9933 builds before #9931 merges" is the needs-you chip with the Proposed · G35 chip beside it: an attended chain only orders its members, so the dependent builds before the merge (a risk). "Stops at <ref>" is the same chip, kept for a place where it is true.
- Drag (`.piece.lifted`, `.dropline`, `.noslot`, `.eta`): every member lifts together (popover surface, lift shadow, no scale), a quiet rule at `line-outline`, labelled "Drops here" (`.dropline`), marks the landing (owner, 2026-12-17: an unlabelled white line read as noise), hatched slots (`.noslot`) mark drops that would be refused, and the end column shows each new estimate with the old one under it. The banner uses the neutral move icon, not the running glyph, and names the item that pays and the lane's end.
- Legend: one row in the Queue frame explains the merge mark, the piece grip and the lock; it never runs past its pane (geocheck 4g).
- Disabled grip: until a queue-move verb exists every grip is `.grip.off` (opacity .35, no hover, `aria-disabled`); a pin is always the lock. Screens 3 and 8, states 13 to 15 and 44 to 54 and the library use this one component and carry the Proposed · G9b chip.
- Refusal: a banner with the failed cross, one sentence of reason, the fix as a `copyCmd` tagged Proposed in a command row. A refusal changes nothing and the row snaps back. A cycle has no fixing command, so none is offered. Refused rules in lists use ×, never the dash.
- Suggestion (`.sugg`): an outline block with Accept and Dismiss, never a tie. File overlap only suggests.
- GitHub write preview (`.diff`): a sheet shows the body lines to be added (green rows, `Depends:` first in the body), the command it runs, and Apply. Apply queues the edit in the proposed outbox (chip "Proposed · outbox", G33); the owner approves before crew writes.
- Proposed order: every queue-pieces frame carries "Proposed · G9b"; the drawn order is not what the loop runs today (pick.go: priority label, then number), and Q3 (where the rank lives) stays open.
- Colour: the passed and needs-you chips and the merge mark glyphs are the only colour on a row or piece. The rail, tile, link and lock stay neutral.
- Never: a rail on a free item, a grip on a piece member, an unattended chip without all seven conditions (QUEUE-GROUPS 3), a pin dragged, a silent move across a piece, a piece across lanes.

## 8. Terminal

Rules in `lab/cli/CLI-STYLE.md`; colours from `term.json`. In short: the same glyphs and meanings; colour only on state glyphs and the owner's asks; plain output under `NO_COLOR` or no TTY (and `TERM=dumb`, proposed: today only `CREW_ASCII=1` picks ASCII, C232); `--json` for scripts; every failure ends with the one command that fixes it.

### Colour depths (R94)

- **R94.** "add this depth then to the rigging, the CLI needs to be fun, well desgined, and super easy and intuitve to use" (owner, 20 Dec, on 16-colour terminals). `Mode` returns 0, 16, 256 or 24, and `term.json` carries each role's `ansi16` (an index from 0 to 15, or null for the terminal's own text colour) and `dim16`. One table serves every product: passed 10, running 14, needs-action 11, failed 13.
- The index is chosen by meaning, never by nearest hue. A failure is never red (1 or 9). A role with no colour that reads at 4.5:1 (decision, recording) keeps its mark and word in the text colour. Quiet roles use the dim attribute, because bright black is invisible in some themes.
- Checked by `tools/check_term.py` for core and every identity: the JSON, and the generated Go run against each `TERM`, `COLORTERM` and `NO_COLOR` case. Ease and delight in a terminal are CLI-STYLE T29 to T31.

### ASCII marks (R21)

- `term.json` carries an `ascii` mark per role beside the Unicode `glyph` (also `ASCII` in `rigging_term.go`). A product CLI prints the ASCII mark when its ASCII switch is set (for example `NOTCHED_ASCII=1`) or `TERM=dumb`. ASCII output contains no byte above 0x7E; the build fails on an ASCII mark outside 0x20 to 0x7E.
- Terminal frames draw the ASCII variant with `.term.ascii`: a mark with an ASCII form is `<span class="mk"><span class="u">✓</span><span class="a">+</span></span>`, and the modifier shows the `.a` form.

| Role | Unicode | ASCII |
|---|---|---|
| passed | ✓ | `+` |
| running | ◐ | `~` |
| needs-action (you) | ! | `!` |
| failed | × | `x` |
| decision | ◆ | `*` |
| pending | ○ | `o` |
| done | • | `.` |
| off | – | `-` |

- Also: command prompt `$`, rule `-`. An identity's extra state (Mimeo recording) shares the decision mark `*`. Roles without a glyph have no mark.

## Overlay parts and identity geometry (R65 to R77, L5)

- Geometry of the overlay parts is a token, never a literal in a page: `--face-d`, `--face-gap`, `--notch-w`, `--notch-h`, `--notch-r`, `--notch-flare`, `--wing`, `--surface-cap`, `--ledge-step`, `--ledge-inset`, `--mb-h`, `--mb-eye-d`, `--mb-eye-gap`, `--pill-w`, `--pill-h`, `--island-w`, `--island-h`, `--corner-exp`, `--r-code`, `--hud-keyline-fill`. Core holds a generic default; an identity overrides in `identity.json` tokens.
- A frozen value (an identity's `frozen` block) is referenced from its token as `frozen(key.path)` (`frozen(card.ledge.extent)px`); the build resolves it and fails on a missing path. A frozen value is never copied into a token.
- Corner exponent: `--corner-exp` is the exponent n of |x|^n + |y|^n = 1. `--corner` is `superellipse(log(n, 2))`, because CSS `superellipse(k)` means exponent 2^k. WebKit draws no `corner-shape`: `rectPath()` in `shell.js` and `rounded_rect_path()` in `tools/rigparts.py` draw the exact curve as SVG path data (16 straight segments per corner, chord error 0.03px at radius 26 and exponent 4). Edges and notch arcs are exact.
- A key-line surface (`.hud.keyline`, `.nsurf.keyline`, `.ledges.keyline`) has no shadow and a one pixel `--hud-edge` hairline on `--hud-keyline-fill`.
- A face is `eyes(face, opts)` (`.eyes`), never an inline SVG of a page. A hairline button is `.btn.hairline`; a deny answer that is not the default is `.btn.hairline.failed`. A split button is `.split`: the outer ends take the capsule radius, the inner edges are square.
- Narrow pane: a button on the first ask and on a Merge only (default). `.pane.no-btn` removes every pane button; each row keeps its copy command. Open: which of the two the products adopt (crew FRAME-RULES, R17-04).
- Copy command: hover (`--surface-selected`) and pressed (a share of the text colour over it) differ from rest in every identity.
- Renders that contain a spinner or other animation use `#freeze` so the frame does not depend on the moment of capture. `tools/render.sh` and the labs' render scripts add `freeze` to the hash for a page that holds a spinner (R81), so two renders of one page are byte-identical.
- A card hung from the notch is tosh's AttachedShape (R78), drawn by `notchSurface`, `notchBand` and `notchCut` in `shell.js` and `AttachedGeo` in `tools/rigparts.py` (the two are proved equal): a flat top on the screen line, concave shoulders of `--notch-flare`, straight sides, superellipse bottom corners that reach `min(--r-window, --surface-cap of the shorter side)`, the notch with `--notch-r` corners at `--notch-exp`. There is no neck, no tab and no band narrower than the body; a page never draws these outlines by hand: `tools/lint_outlines.py` fails a layer path without `data-outline` and any path that differs from the helper's.
- Card type scale (G12): `.hud.cardtype` reads `--card-title`, `--card-text`, `--card-context`, `--card-control` and `--card-text-bold`. The core values are the `.hud` scale; an identity sets its own in `identity.json` tokens. A page does not set card fonts.
- Sentence case (D13, G13): a table header or group heading is `.tbl.sentence > .th` or `.gh.sentence`. A page or area marked `data-case="sentence"` forces no capitals (geocheck 4r).
- A button of a native window takes the platform accent: `.btn.sys` (`--sys-accent`, `--sys-accent-text`, the CSS system colours AccentColor and AccentColorText), not the product accent.
- `.wingband` has the notch gap as its own column (R80): `--wing-l` and `--wing-r` are the wings' own widths, never the wing plus the notch. geocheck 4r fails a collapsed wing.

## Generic components from the Notched lab (R17 to R27)

Window `.win.fit`, input `.input`, select `.select`, close icon `icon.close`, terminal `.term.ascii`, run surface `.stage.run`, display band `.band`, estimate charts `.chart .prev .shape-prev`, stats columns `.stats.c1 .c2 .c3 .c4 .kv`, banners `.banner.passed .failed`, code tile `.tile-n.ident`. Each is drawn in every state it has, in all identities and both themes, on `core/library.html`; the entries in `CHANGES.md` give the markup. Colour of a line drawn on the dark stage: `--stage-outline` (identity supplied, light in both themes).

## 9. Checks (deterministic)

| Check | Fails on |
|---|---|
| build_palettes | a text pair under 4.5:1 |
| build_rigging | a terminal role without a colour |
| check_term | at 16 colours: a missing field, a shared or red state colour, under 4.5:1 at xterm's defaults, a colour with no glyph; Go and `term.json` disagreeing; a wrong depth or escape |
| lint_literals | a colour literal outside tokens; type under 11px |
| geocheck | voids over 160px below the last content of a content area, pane or the sidebar (4c); badge and pane counts equal the sidebar counts (4d); commands never truncated with an ellipsis (4e); every button, chip and command box inside its card or row (4f); off-scale spacing; clipped, escaping or crushed text; off-centre labels (line box and cap band); lowercase chip labels; rows off a shared centre; content below the fold; popovers over content; map overlaps and connector faults |
| page_check | the product-lab static standard |

## Time units and typefaces (owner, 2026-12-17)
- Durations and ages use single-letter units with no space: 2h, 40m, 12s, 3h12m. Never "2 h", "40 min", "1 hour", and never both forms on one page. Pixel, point and millisecond units take no space either: 0.31px, 12px, 28pt, 240ms (R57, S1-29).
- Times, durations, counts and ids render in the mono metadata face (`--mono`); commands render in the code face; prose stays sans.
- Checked by `tools/lint_units.py` (digit, space, unit fails, including px, pt and ms; spelled units fail; mixed forms on one page fail) and geocheck rule 4q (a lone time, count or id outside the mono face).

## References are links (R85, owner 2026-12-20)
Every issue and pull request reference (`repo#N`, `owner/repo#N`, a bare `#N`) is a link to it, wherever it is drawn: titles, asks, lists, logs and notes, so a click or ctrl-click opens it (owner: "always make things like this, ticket issues, prs, etc hyperlinks"). The text keeps its colour; hover underlines it. A bare `#N` takes the repository named last before it in the same text, else its ask's or frame's repository. Text in a command, button or code stays plain, because a command is copied whole. The identity sets the address (`RIG.refUrl`); `shell.js` draws the links and geocheck 4n fails a reference left as plain text.

## Asks without a leading tile (owner 2026-12-20)
A row in an ask list that has no number tile (the batch row, "Approve 1 and 3") starts its body at the inset, with no empty column. An ask's note (`.scope`) is one line beside its glyph, ellipsised, with the full note as its tooltip.

## Black at the notch, nowhere else (R88, owner 2026-12-20)

- **R88.** "black ALWAYS for notched surfaces that resemble the hardware, strong pure black is banned only for everything else" (owner, 20 Dec 10:34). A notch surface is the notch and every panel attached to it or extending from it, in every product: `--stage-notch` and `--hud-fill`, both themes, are `#000000`. Everywhere else uses the palette's softer blacks and dark greys (owner, 11:26: "hard pure black for nothced surfaces, and softer black, dark greys elsewhere"); icon tiles and logo marks are not notch surfaces and use soft black (owner, 11:32: "accept soft black, pure black applies only to notched surfaces"); an opaque pure black there fails, and translucent black in a shadow or scrim is not pure black. Each product keeps its own palette inside and around the black surface (L-NOTCH a). Replaces the earlier blanket "Never #000000". Check: `tools/lint_black.py`, run by `build_all.py`, fails in both directions.

## Design tools are replaceable views (R89, owner 2026-12-20)

- **R89.** "I'd want the ability to leave, migrate back to Claude Design or other tools like Paper, Figma, etc, and never make my product architecture entirely dependent on its proprietary account service" (owner, 20 Dec 10:58). The repository is the source of truth; every design tool (Gui, Claude Design, Paper, Figma, the Rigging site) is a view over it. Tokens ship in an open format, `dist/<product>.<theme>.tokens.json` in the W3C Design Tokens Community Group format, generated by `tools/build_dtcg.py` from the same sources as the CSS, Swift and Go outputs. No token, component, rule or decision may live only inside a tool or an account; a tool's own files are exports, never the record. Check: `build_dtcg.py --check` fails when `dist/` is stale.

## Line icons, one in-house set (R90, owner 2026-12-20)

- **R90.** "I hate the new icons, here's what I want, icons that look like this, and have animated motions for selected ones. I already locked this in." (owner, 20 Dec 11:30, pointing at `labs/tosh-2026-12-17/research/references/icons`). Every icon in every product comes from one in-house set, the locked pack `labs/tosh-2026-12-17/lab/kit/icons.py` (style only from those references; no third-party set is copied), plus the icons Rigging adds in the same style (`core/icons_extra.py`). Line icons by default: viewBox 24, stroke 2, round caps and joins, rounded corners, centred on (12, 12). A closed icon (an outline enclosing 100 or more square units) has a filled twin with the same silhouette, shown when the icon is selected or active (`.is-on`, or inside `[aria-pressed="true"]`); inner marks are knockouts. The change plays a short motion (outline out, twin in, `--icon-state`), the trash lid lifts and the copy sheets merge into a check (`.go`), all from `lab/kit/icon-motion.css` as the `icon-*` tokens in `tokens.v2.json` parts; under Reduce Motion every change is instant. Markup draws `<span class="ic ic-<name>"></span>` (`core/icons.css`, masks painted in the text colour); `shell.js` draws the same bodies inline for `glyph()` and `icon.*`; frames and decks draw the same outlines. A keycap shows its symbol as an icon centred in the cap; a word key (esc, Space) stays a word. A symbol character used as an icon (⌘ ⌥ ⇧ ⌃ ⏎ ↩ ⎋ ⌫ ⇥ arrows ✓ ✕ ×) fails; terminal output marks (R21) and a multiplication sign between numbers are text. Icons never draw under `--icon-min` (16px; owner, 20 Dec 11:04: "icon too small"). Generated by `tools/build_icons.py` (`core/icons.json` is an output); check: `tools/lint_icons.py`, run by `build_all.py`, fails on a raw key or mark glyph in markup, an icon not from the set, a closed icon without a filled twin, and an icon stroke other than 2 at 24.

- **R90, status badges.** "use the icon system we declared, icon's are not usually isolated and bare bones (not in a chip/circle)" (owner, 20 Dec 13:47); "the icons are still quite not there, I have attached references, but make them fit with our rigging theme" (14:15); "why is this the icon for All Repos? Looks like pause/stop" (14:19). A status icon is a badge: a solid shape in its state colour (`--state-<state>`) with the glyph knocked out in soft black (`--icon-chip-ink`; white fails 4.5:1 on the pastel states), about half the badge high, round caps, the dot as wide as the stroke; a circle by default, a rounded diamond for a decision; waiting states (queued, idle, off) are an outline ring in `--state-idle`. A neutral icon inside a row or control is contained by it and stays a line icon, its filled twin when selected; a lone neutral icon sits in the icon chip. An icon never borrows a media-control shape for another meaning: all repositories is the stacked-layers `repos` icon. A count chip is a circle when its number is short, the number centred both ways.

## Glass on and around the black (R91, owner 2026-12-20)

- **R91.** "keep the current version as an archive/alternative, but the direction should follow the lab designs" (owner, 20 Dec, on the library's At the notch card); glass as the default for every card attached to the notch approved by the owner, 20 Dec 11:55: "agree, go ahead". The card attached to the notch keeps its pure black sheet (R88); the parts on it and the windows around it are the settled lab glass (`labs/tosh-2026-12-17/lab/kit/glass-kit.css`, `kit/tosh-glass.css`, Pastel values from `kit/glass-themes.css`): a white fill of `--gl-fill`, a soft sheen over the top half, one even 1px rim of `--gl-rim` on all four sides, pill buttons of `--gl-btn-h`, the kit's card type. Tokens: the `glass` block of `tokens.v2.json`, cited there. `notchSurface()` and the HUD card draw `.hud.glass` by default;  The glass rules live in `materials/glass/material.css` (Rigging Glass, R92). Glass never takes a lit top edge or an edge bar (R84, R86). Checks: `tools/lint_black.py`, `tools/lint_no_edge_stripe.py`, `tools/lint_literals.py`.

## Two libraries, one core: Rigging Glass and Rigging Flat (R92, owner 2026-12-20)

- **R92.** "agree, go ahead" (owner, 20 Dec 11:55, to two libraries named Rigging Flat and Rigging Glass, with the repository as the record). Both libraries share the core (`core/tokens.v2.json`, `core/components.css`, `core/shell.js`, `core/icons.css`) and every identity; only the material differs, and neither overwrites the other. The material is chosen by `data-material` on the root: `glass` (the default) or `flat`.
  - **Rigging Glass**: `materials/glass/material.css`, the lab glass kit (`labs/tosh-2026-12-17/lab/kit/glass-kit.css`, `kit/tosh-glass.css`) for every component the library shows: the card at the notch (R91), buttons, segmented controls, chips and tags, keycaps, cards, rows, fields, menus, toasts, sheets, notices, and toggles. Values are the `--gl-*` tokens of the `glass` block, each cited to the kit. Dark only (L-LIGHT b): in the light theme the Flat surfaces stay, and the card at the notch stays glass because its sheet is black.
  - **Rigging Flat**: `materials/flat/material.css`, the library as built before the glass lab; the core's solid surfaces, and a card marked `.glass` draws as the solid card.
  - The site (`site/`) switches between them with Glass | Flat beside the product and theme switches (`m=` in the address), names the active library, restyles its own chrome in glass under Rigging Glass, and lists on Foundations and each product page which tokens differ between the two.
  - An app icon tile or a logo mark is soft black, `--tile-black` (#16161A; owner, 20 Dec 11:32: "accept soft black, pure black applies only to notched surfaces"); a notch drawn inside the art stays #000000 (R88).
  - Checks: `tools/lint_black.py` (a tile or logo on pure black or a notch token fails, `--tile-black` must not be pure black), `tools/lint_literals.py` and `tools/lint_no_edge_stripe.py` over `materials/`, the site test under both materials.

## Current decisions only (R93, owner 2026-12-20)

- **R93.** "Libraries like https://claude.ai/artifact/9u7gDaNL2s4HEdv5NhbpEw should only have current approved decisions, no references to to rejected designs and decisions, those can go on the archive branch in https://github.com/toshrun/lab" (owner, 20 Dec 12:48). The library, its site, decks and frames show only what is approved now; rejected or superseded options and their backups live on the archive branch (`rigging/decisions/REJECTED-AND-SUPERSEDED.md` and `rigging/reference/`). Check: `tools/lint_current_only.py` fails on archive markers (archived, rejected, superseded, backup, not taken) in the site.

- **R95.** "remove the triangular warning, keep the round one you designed, in fact remove the warning icon completely from the needs you component, just keep the text, but use a proper typeface to make it clear,, maybe italics, or monospace, or something to show it's a note" (owner, 20 Dec 14:31). A note under a step or an ask (a caveat, a limit, a reason) is text only: italic (`--note-style`) in `--text-secondary`, never an icon or badge. There is no warning badge.

- **R96.** "there cannot be more than one tosh eyes, so when in pill form, it should expand into pallette form, this is a hard rule that can only be broken for the subtosh widget idea exploration, until then, tosh is one creature, it cannot be in two places at once" (owner, 20 Dec 16:23). tosh's eyes appear once on screen: the band, the pill, a card, the palette or the shelf carries them, and a surface grows out of the one before it instead of appearing beside it. The menu bar item is exempt: "menu item is exempted from this hard rule" (owner, 20 Dec 16:34). Not machine-checked yet; checked by eye on every tosh frame.

- **R97.** "the right wing itmes, status, etc need to have the same right end margin as the tosh eyes do on the left, bring balance to all tosh designs" (owner, 20 Dec 16:14). Whatever sits at the right end of a tosh surface (a wing reading, a status, a count, the thinking dots) keeps the same inset from that end as the eyes keep from the left end: half the pill minus the eyes' half span (15.6 pt in the band and pill).

- **R98.** "remove unnecessary ellipses in buttons with full text" (owner, 20 Dec 16:28). A button's label is the whole action, with no trailing ellipsis, even where the action opens a further step. Menu items keep macOS's ellipsis. `final.py` fails a frame whose button carries one.

- **R99.** "The rounding must always be adapted from the measured rounding of the Notch present on the hardware in question (using Notched or other means), and even without that, the rounding should still be consistent across different form factors and components and visually balanced to the eye" (owner, 20 Dec 16:34). Every notch-attached sheet in every product rounds from the notch: its corner is `--r-sheet` = `--notch-r` + `--sheet-pad`, where `--notch-r` is the measured radius for the Mac model (Notched's profile; the token holds the reference Mac's 8.5 until a profile exists). A container right inside the sheet at inset i rounds at `--r-sheet` minus i, so every curve shares one centre; the band, being the notch made wider, rounds at `--notch-r` itself; capsules (buttons, chips, the pill) stay fully round. `tools/lint_radius.py` checks the tokens and the notch HUD; `final.py` rounds inner containers this way and fails a frame that does not.

