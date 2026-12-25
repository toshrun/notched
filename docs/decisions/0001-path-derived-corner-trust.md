# 0001. Corners read from the display outline are `reported`

Status: accepted (issue #109).

## Context

macOS 26.5 hands every `NSScreen` a private `bezelPath`: the display's outline, panel corners and notch together, as
straight runs joined by curves. NotchFit and `notched doctor` fit that path, so the lower notch corners, the shoulders,
and the panel's four outer corners start from numbers instead of a guessed box. The question is what the profile says
about those numbers.

The path is not an instrument reading. It comes from a private selector that may go away, it is normalised by a scale
read from its own bounds (1.001428 with a 0.0761 pt inset on a Mac17,2's macOS 26.5.1 build 25F80, within 0.0005 between
the axes; 1.0 with no inset on build 26C62 of macOS 27.3), and on the first build its notch sides lay 1.5 pt to the left
of the auxiliary areas macOS reports (663.5 against 665, 848.5 against 850), where on 26C62 they agree (663.5 and
848.5). Nothing in it is checked against the glass.

## Decision

- The numbers are **`reported`**: what macOS says, no more. They never raise a profile's status.
- A new measurement method, **`macos-bezel-path`**, records where they came from. It needs `osBuild` (kern.osversion)
  and `scale` (the normalising factor, three decimals), and is valid only in schema 0.6.
- `macos-bezel-path` is not a reduction method, so it carries no sigma and no error figures, and a profile whose only
  measurement it is stays `reported`.
- The piece fits and their largest deviations **are stored** in the profile (owner's ruling on #109, 2026-12-21; the
  first build kept them in `notched doctor` and in memory only). They sit in one place: an object `fits` on the
  `macos-bezel-path` measurement, required for that method and refused on any other, with one entry for each of the
  eight pieces (`topLeft`, `topRight`, `bottomLeft`, `bottomRight`, `leftShoulder`, `rightShoulder`,
  `leftLowerNotchCorner`, `rightLowerNotchCorner`). An entry has the curve (`square`, `circular`, `superellipse`), the
  radius and exponent with a corner's bounds, and `deviation` in panel pixels. Schema 0.6 is unreleased, so it is
  edited in place; there is no schema 0.7. The values are `reported` like the rest of the measurement, and enter no
  derived geometry. A seed reopened in NotchFit keeps them: they describe the path, not the hand fit.
  Alternatives refused: fields on `panel.corners` (they would not cover the notch's pieces, and a corner there is a
  hand-fit value with no error of its own), and a new top-level block (the fit belongs to the reading that made it, so
  it lives beside `osBuild` and `scale`).
- The four screen corners' fits are stored in `fits` (`topLeft` to `bottomRight`) as what the path said. They are not
  yet `panel.corners`, the hand-fit values a consumer draws: they stay `ScreenCornerStart` in memory until #110 gives
  the Screen corners stage and decides that.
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
- Corners and shoulders from the path are superellipses where the fit gains at least 0.01 px over a circle. Their radius,
  exponent and deviation are stored in `fits`; the hand fit's own shoulder exponent is in the contour only.
- `fits` is checked by the schema in a document and by `bezel-path-fits-missing`, `fits-need-bezel-path` and
  `bezel-path-fit-invalid` in memory: a deviation below 0 or not finite, a radius not above 0, an exponent outside
  2 < n <= 8, a square piece with a radius.
- If Apple removes `bezelPath` or changes its form, the reader names the failure and NotchFit and `doctor` fall back to
  the reported rectangle. Nothing else depends on the path.
- The notch sides and the auxiliary areas disagreed by about 1.5 pt on a Mac17,2's build 25F80 and agree on 26C62.
  `notched doctor` prints the offset; a measured profile settles which is right when they differ.
