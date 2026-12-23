// What the apps add to RiggingNotched.swift (vendored unedited, see docs/design/rules.md): the library's version, the
// values the library lacks, and the rounding of a card at the notch.
import AppKit
import CoreGraphics
import SwiftUI

public enum RiggingVendor {
  /// The library version the vendored file was generated from: the contents of `vendor/Rigging/VERSION`.
  public static let version = 68
  /// SHA-256 of the vendored `RiggingNotched.swift`. A test fails when the file changes without this and `version`.
  public static let sha256 = "ddb42a007b758b8b8cff9b4c30808eab60c9c70a507a275ed01b915aac53c4d7"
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
  /// Not in the library: a checkmark inside a stage dot is an icon, not text.
  public static let glyph = 7.0
  /// Not in the library: an instruction on the measurement stage, read from about 50 cm in a dark room.
  public static let stageText = 22.0
  /// Not in the library: the question line near the stage's bottom edge.
  public static let stageHint = 17.0
}

/// Corner rounding of a card attached to the notch (R99): the notch's own radius plus the card's padding.
public enum NotchCard {
  /// The reference Mac's notch radius, until a display's profile gives its own.
  public static let referenceNotchRadius = 8.5
  /// The padding inside the HUD, the Review card and the edge cards: the library's `Space.s4`.
  public static let padding = Double(RiggingNotched.Space.s4)

  public static func radius(notch: Double = referenceNotchRadius, padding: Double = padding) -> Double {
    notch + padding
  }
}

/// A library colour as a CGColor, for layers.
public enum RiggingCG {
  public static func cg(_ color: Color) -> CGColor { NSColor(color).cgColor }
}
