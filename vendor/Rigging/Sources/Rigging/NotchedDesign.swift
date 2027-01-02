// What the apps add to RiggingNotched.swift (vendored unedited, see docs/design/rules.md): the library's version, the
// values the library lacks, and the rounding of a card at the notch.
import AppKit
import CoreGraphics
import SwiftUI

public enum RiggingVendor {
  /// The vendored library as one pair: the version in `vendor/Rigging/VERSION`, a colon, and the SHA-256 of the
  /// vendored `RiggingNotched.swift`. A test fails when either differs from this line.
  public static let pin = "68:ddb42a007b758b8b8cff9b4c30808eab60c9c70a507a275ed01b915aac53c4d7"
}

/// Type sizes in points. Each is the size of a library `Typography` style or, where the library has none, named in
/// docs/design/rules.md. A test compares the mirrored sizes with the vendored file.
public enum Size {
  /// RiggingNotched.Typography.caption and .label: a keycap, a chip, a step, a tag, a notice.
  public static let caption = 11.0
  /// RiggingNotched.Typography.secondary: secondary text and rows.
  public static let secondary = 12.0
  /// RiggingNotched.Typography.body and .section: a button and a card's body.
  public static let body = 13.0
  /// RiggingNotched.Typography.heading: a title and a target.
  public static let heading = 15.0
  /// RiggingNotched.Typography.title: the value in the HUD.
  public static let title = 20.0
  /// Not in the library: the value a fit step sets, 32 pt bold, read at a glance. The library's largest size is 20.
  /// Proposed for the library.
  public static let value = 32.0
  /// Not in the library: an instruction on the measurement stage, read from about 50 cm in a dark room.
  public static let stageText = 22.0
  /// Not in the library: the question line near the stage's bottom edge.
  public static let stageHint = 17.0
}

/// Colours the library lacks, each named in docs/design/rules.md.
public enum NotchedColour {
  /// Not in the library: the fit line, yellow #ffe500, everything a person fits by eye: the dots, the target marks,
  /// the screen corner lines and their arrows, the lines of a step card's preview, the dots in the hole's preview, and
  /// the notch's part colour. 5.8:1 on the slack grey, where the library's violet is 3.4:1.
  public static let fitLine = Color(.sRGB, red: 0xff / 255.0, green: 0xe5 / 255.0, blue: 0x00 / 255.0, opacity: 1)
  /// Not in the library: the fit line's yellow at 15%, the fill of a chip that says a value is a hand fit, under the
  /// fit line's own yellow, as review.svg draws it. Proposed for the library.
  public static let fitLineTint = Color(
    .sRGB, red: 0xff / 255.0, green: 0xe5 / 255.0, blue: 0x00 / 255.0, opacity: 0.15)
  /// Not in the library: the fit's slack, neutral grey #55555c, the panel inside the outline the housing may not hide,
  /// bright enough that a one-pixel gap shows between the dots and the black housing. Also the patch under the screen
  /// corner being fitted, so the fit line and the bezel's edge read against it whatever the wallpaper, and the glass in
  /// a step card's preview.
  public static let slack = Color(.sRGB, red: 0x55 / 255.0, green: 0x55 / 255.0, blue: 0x5c / 255.0, opacity: 1)
  /// Not in the library: the rim of a keycap on the accent, inside a primary button. The library gives no rim for a
  /// keycap on the accent; this is its keycap line in the accent's ink, the light palette's `lineKeycap` (that ink at
  /// 35%), as the dark palette's `lineKeycap` is the HUD's text at 35%.
  public static let lineKeycapOnAccent = RiggingNotched.Light.lineKeycap
  /// Not in the library: the Measure window, neutral dark grey #1c1c1f, as the drawings in docs/design/screens/ fill
  /// it. The library's `surfaceContent` is violet-tinted (#1d1738). Proposed for the library.
  public static let window = Color(.sRGB, red: 0x1c / 255.0, green: 0x1c / 255.0, blue: 0x1f / 255.0, opacity: 1)
  /// Not in the library: the fill of the Measure window's tab bar and session list, neutral grey #26262a, one step
  /// lighter than `window`. Proposed for the library.
  public static let rowFill = Color(.sRGB, red: 0x26 / 255.0, green: 0x26 / 255.0, blue: 0x2a / 255.0, opacity: 1)
}

/// Radii the library lacks, each named in docs/design/rules.md.
public enum NotchedRadius {
  /// Not in the library: a pane on the window, the tab bar and the session list, 16 pt as the drawings round them.
  /// The library's radii are window 26, card 12, chip 10, row 8 and code 6. Proposed for the library.
  public static let pane = 16.0
}

/// Spaces the library lacks, each named in docs/design/rules.md.
public enum NotchedSpace {
  /// Not in the library: the gap between the keycaps of a label of several keys, such as "← →", 3 pt as frames 02
  /// and 03 draw it. The library's scale starts at 4 (`Space.s1`).
  public static let keycapGap = 3.0
}

/// Corner rounding of a card attached to the notch (R8): the notch's own radius plus the card's padding.
public enum NotchCard {
  /// The reference Mac's notch radius, for a card when the notch's own radius is unknown (docs/design/rules.md R8).
  public static let referenceNotchRadius = 8.5
  /// The padding inside every card, at the notch or away from it: the library's `Space.gapPane` (20), as the drawings in
  /// docs/design/screens/ pad a card.
  public static let padding = Double(RiggingNotched.Space.gapPane)

  public static func radius(notch: Double = referenceNotchRadius, padding: Double = padding) -> Double {
    notch + padding
  }
}

/// A library colour as a CGColor, for layers.
public enum RiggingCG {
  public static func cg(_ color: Color) -> CGColor { NSColor(color).cgColor }
}
