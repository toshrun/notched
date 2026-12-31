// What the Screen corners stage draws on the glass to show a person which pair is being fitted: a slack grey patch
// under each corner's curve and a large arrow pointing at it.
import Foundation
import NotchedCore

/// The grey patch and the arrow of one corner of the active pair, in panel px.
public struct ScreenCornerGuides: Equatable, Sendable {
  /// The corner they show.
  public var id: ScreenCornerID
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
  /// The guides of both corners of the active pair, left then right: set only in the Screen corners stage of a notch
  /// fit, and empty for a square pair.
  public var screenCornerGuides: [ScreenCornerGuides] {
    guard kind == .notch, stage == .screenCorners else { return [] }
    return activeScreenCornerPair.corners.compactMap(screenCornerGuides)
  }

  /// The guides of the corner `id`, or nil for a square corner.
  private func screenCornerGuides(_ id: ScreenCornerID) -> ScreenCornerGuides? {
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
    return ScreenCornerGuides(id: id, patch: patch, tail: tail, tip: tip)
  }

  /// "Top corners, 1 of 2": the active pair's place among the rounded pairs, top then bottom. Empty outside the Screen
  /// corners stage of a notch fit.
  public var screenCornerTitle: String {
    guard kind == .notch, stage == .screenCorners else { return "" }
    let rounded = ScreenCornerPair.allCases.filter { screenCornerPair($0).isRounded }
    guard let index = rounded.firstIndex(of: activeScreenCornerPair) else { return "" }
    return "\(activeScreenCornerPair.name), \(index + 1) of \(rounded.count)"
  }
}
