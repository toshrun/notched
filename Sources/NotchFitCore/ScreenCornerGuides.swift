// What the Screen corners stage draws on the glass to show a person which corner is being fitted: a slack grey patch
// under the curve and a large arrow pointing at it.
import Foundation
import NotchedCore

/// The grey patch and the arrow of the active screen corner, in panel px.
public struct ScreenCornerGuides: Equatable, Sendable {
  /// The slack grey square at the panel's corner that holds the curve and the arrow.
  public var patch: PixelRect
  /// Where the arrow starts, away from the corner.
  public var tail: Point<PanelPixels>
  /// Where the arrow ends, just off the curve's diagonal point.
  public var tip: Point<PanelPixels>

  /// The patch's side in px, at least; a corner of radius R takes 2 R when that is more.
  public static let patchSide = 300
  /// How far the tip stands off the curve's diagonal point, in px, toward the middle of the screen.
  public static let tipGap = 24.0
  /// The arrow's length in px.
  public static let arrowLength = 160.0
}

extension FitSession {
  /// The guides of the active corner: set only in the Screen corners stage of a notch fit, and not for a square corner.
  public var screenCornerGuides: ScreenCornerGuides? {
    guard kind == .notch, stage == .screenCorners else { return nil }
    let id = activeScreenCorner
    guard let shape = screenCornerShape(id), let diagonal = screenCornerDiagonalPoint(id) else { return nil }
    let width = fit.panelWidth
    let height = fit.panelHeight
    let side = min(max(ScreenCornerGuides.patchSide, Int((2 * shape.radius).rounded(.up))), width, height)
    let patch = PixelRect(
      x: id.isRight ? width - side : 0, y: id.isBottom ? height - side : 0, width: side, height: side)
    // the unit vector from the panel's corner toward the middle of the screen
    let step = 0.5.squareRoot()
    let dx = id.isRight ? -step : step
    let dy = id.isBottom ? -step : step
    let tip = Point<PanelPixels>(
      x: diagonal.x + dx * ScreenCornerGuides.tipGap, y: diagonal.y + dy * ScreenCornerGuides.tipGap)
    let tail = Point<PanelPixels>(
      x: tip.x + dx * ScreenCornerGuides.arrowLength, y: tip.y + dy * ScreenCornerGuides.arrowLength)
    return ScreenCornerGuides(patch: patch, tail: tail, tip: tip)
  }

  /// "Bottom right, 2 of 3": the active corner's place among the rounded corners in tracing order. Empty outside the
  /// Screen corners stage of a notch fit.
  public var screenCornerTitle: String {
    guard kind == .notch, stage == .screenCorners else { return "" }
    let rounded = ScreenCornerID.allCases.filter { screenCorner($0).isRounded }
    guard let index = rounded.firstIndex(of: activeScreenCorner) else { return "" }
    let name = activeScreenCorner.name
    return "\(name.prefix(1).uppercased())\(name.dropFirst()), \(index + 1) of \(rounded.count)"
  }
}
