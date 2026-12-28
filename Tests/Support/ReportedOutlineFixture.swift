// A stand-in for the outline macOS reports, as a reported-geometry record keeps it: synthetic fits of the eight pieces
// of a 3024 × 1964 panel with a notch, square bottom corners as macOS reports a MacBook's. Describes no real display.
import NotchedCore

public enum ReportedOutlineFixture {
  /// Superellipse top corners, square bottom corners, superellipse shoulders and lower notch corners.
  public static let fits = BezelPathFits(
    topLeft: BezelPieceFit(curve: .superellipse(exponent: 4.03), radius: 71.21, deviation: 0.13),
    topRight: BezelPieceFit(curve: .superellipse(exponent: 4.03), radius: 71.21, deviation: 0.12),
    bottomLeft: BezelPieceFit(curve: .square, radius: 0, deviation: 0),
    bottomRight: BezelPieceFit(curve: .square, radius: 0, deviation: 0),
    leftShoulder: BezelPieceFit(curve: .superellipse(exponent: 3.71), radius: 16.7, deviation: 0.04),
    rightShoulder: BezelPieceFit(curve: .superellipse(exponent: 3.71), radius: 16.7, deviation: 0.04),
    leftLowerNotchCorner: BezelPieceFit(curve: .circular, radius: 23.55, deviation: 0.18),
    rightLowerNotchCorner: BezelPieceFit(curve: .circular, radius: 23.55, deviation: 0.17))

  /// The outline read, at scale 1.
  public static let read = ReportedOutline.read(scale: 1, fits: fits)
}
