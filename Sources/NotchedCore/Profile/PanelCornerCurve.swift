// The curve of a panel corner as vertices in panel pixels: shared by every outline of the visible area, so the shape
// macOS-facing code draws and the edge line judged on the panel bend through the same points.
import Foundation

/// The most a corner arc's vertices are apart, in panel pixels.
private let maximumCornerSpacing = 0.25

extension PanelCorner {
  /// The unit quarter curve `c^n + s^n = 1` (n = 2 for a circular corner) as `(c, s)` pairs, from `(1, 0)` to
  /// `(0, 1)`, with vertices at most `maximumCornerSpacing` panel pixels apart once scaled by the radius. Empty for a
  /// square corner, which has no curve.
  package func quarterCurve() -> [(c: Double, s: Double)] {
    let exponent: Double
    switch curve {
    case .circular: exponent = 2
    case .superellipse(let n): exponent = n
    case .square: return []
    }
    let power = 2 / exponent
    func sample(_ count: Int) -> [(c: Double, s: Double)] {
      (0...count).map { i in
        let t = Double.pi / 2 * Double(i) / Double(count)
        return (c: i == count ? 0 : pow(cos(t), power), s: i == 0 ? 0 : pow(sin(t), power))
      }
    }
    let reach = max(radius, verticalRadius)
    var count = max(8, Int((Double.pi / 2 * reach / maximumCornerSpacing).rounded(.up)))
    var points = sample(count)
    // the parameter is not arc length for a superellipse: refine until every gap fits
    while count < 1 << 16 {
      let widest = zip(points, points.dropFirst()).map { a, b in hypot(a.c - b.c, a.s - b.s) }.max() ?? 0
      if widest * reach <= maximumCornerSpacing { break }
      count *= 2
      points = sample(count)
    }
    return points
  }
}

/// The vertices of `corner` at `origin` (the panel's own corner), bending towards `dx` and `dy` (each 1 or -1, the
/// inward directions), in increasing or decreasing parameter order: increasing runs from the side edge to the top or
/// bottom edge. A square corner, and a nil one that nobody measured, is `origin` alone.
package func cornerPoints(
  _ corner: PanelCorner?, at origin: Point<PanelPixels>, dx: Double, dy: Double, increasing: Bool
) -> [Point<PanelPixels>] {
  guard let corner, corner.curve != .square else { return [origin] }
  let r = corner.radius
  let ry = corner.verticalRadius
  let curve = increasing ? corner.quarterCurve() : corner.quarterCurve().reversed()
  return curve.map { u in Point(x: origin.x + dx * r * (1 - u.c), y: origin.y + dy * ry * (1 - u.s)) }
}
