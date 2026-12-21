# 0001. Corners read from the display outline are `reported`

Status: accepted (issue #109).

## Context

macOS 26.5 hands every `NSScreen` a private `bezelPath`: the display's outline, panel corners and notch together, as
straight runs joined by curves. NotchFit and `notched doctor` fit that path, so the lower notch corners, the shoulders,
and the panel's four outer corners start from numbers instead of a guessed box. The question is what the profile says
about those numbers.

The path is not an instrument reading. It comes from a private selector that may go away, it is normalised by a scale
read from its own bounds (1.001428 on the Pro, within 0.0005 between the axes), and its notch sides lie 1.5 pt to
the left of the auxiliary areas macOS reports (663.5 against 665, 848.5 against 850 on the Pro). Nothing in it is checked against the glass.

## Decision

- The numbers are **`reported`**: what macOS says, no more. They never raise a profile's status.
- A new measurement method, **`macos-bezel-path`**, records where they came from. It needs `osBuild` (kern.osversion)
  and `scale` (the normalising factor, three decimals), and is valid only in schema 0.6.
- `macos-bezel-path` is not a reduction method, so it carries no sigma and no error figures, and a profile whose only
  measurement it is stays `reported`.
- The piece fits and their largest deviations are **not stored** in the profile. The profile gets provenance only (the
  `macos-bezel-path` measurement); the schema has no field for a fit or a deviation. `notched doctor` prints the
  deviations, and `ScreenOutline` holds them while the outline is in memory.
- The four screen corners are not stored either. They stay in memory as `ScreenCornerStart` until #110 gives them a
  stage and a place in the profile.
- A person who confirms the outline in NotchFit saves a **`seed`**: method `hand-fit` (the person's check) plus
  `macos-bezel-path` as a second measurement, in schema 0.6. The seed is still a starting point, not the real outline.

## Alternatives refused

- **`measured`.** Refused: no camera, no error, no sigma. `measured` would claim the path was checked against the
  housing.
- **A new level between `reported` and `seed`.** Refused: every consumer switches on the five levels, and the only
  difference from `reported` is the source, which the method already names.
- **`hand-fit` alone.** Refused: the numbers were not set by eye, and the method records the macOS build they came from,
  which is how a later reader finds a build that changed them.

## Consequences

- Schema 0.6 and `bezel-path-needs-schema-0.6`; schemas 0.5 and earlier refuse the method.
- `bezel-path-alone-is-reported`: a profile whose only measurement is `macos-bezel-path` with a status other than
  `reported` is refused.
- Corners and shoulders from the path are superellipses where the fit gains at least 0.01 px over a circle. The shoulder
  exponent is stored in the fit and the profile's contour only; the profile has no field for it.
- If Apple removes `bezelPath` or changes its form, the reader names the failure and NotchFit and `doctor` fall back to
  the reported rectangle. Nothing else depends on the path.
- The notch sides and the auxiliary areas disagree by about 1.5 pt on the Pro. `notched doctor` prints the offset; a
  measured profile settles which is right.
