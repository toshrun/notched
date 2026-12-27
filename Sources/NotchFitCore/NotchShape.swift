// NotchShape: the hand-fit outline as a function of five numbers, mirrored about a centre line. The contour, the
// pixel test, and the apron all come from it, so they cannot disagree.
import Foundation
import NotchedCore

/// A rectangle hanging from the panel's top edge. Its lower corners are quarter ellipses of radii `cornerX` and
/// `cornerY`; each upper corner flares outward into the top edge along a concave quarter circle of radius `shoulder`,
/// tangent to the top edge and to the side, or a concave quarter superellipse of the same radius when
/// `shoulderExponent` is not 2.
///
/// The sides are mirrored about `centre` unless `init(centre:leftSide:rightSide:depth:exponent:)` made them differ.
/// `halfWidth`, `cornerX`, `cornerY`, and `shoulder` are both sides' values while mirrored and the right side's while
/// the sides differ; `leftSide` and `rightSide` always name each side's own.
public struct NotchShape: Equatable, Sendable {
  /// What one side of the notch owns: its edge, its lower corner, and its shoulder.
  public struct Side: Equatable, Sendable {
    /// From the centre line to the side, px; negative when the side lies past the centre line.
    public var halfWidth: Double
    public var cornerX: Double
    public var cornerY: Double
    public var shoulder: Double

    public init(halfWidth: Double, cornerX: Double = 0, cornerY: Double = 0, shoulder: Double = 0) {
      self.halfWidth = halfWidth
      self.cornerX = cornerX
      self.cornerY = cornerY
      self.shoulder = shoulder
    }
  }

  /// The centre line's x, panel px.
  public var centre: Double
  /// From the centre line to a side, px.
  public var halfWidth: Double
  public var depth: Double
  public var cornerX: Double
  public var cornerY: Double
  public var shoulder: Double
  /// The lower corners' squareness: 2 is a quarter ellipse, larger is squarer, as in NotchedDesign's superellipse.
  public var exponent: Double
  /// The shoulders' squareness, the same measure: 2 is the quarter circle every shoulder has been.
  public var shoulderExponent: Double
  /// The left side's own values when they differ from the right side's; nil while mirrored.
  public private(set) var apartLeft: Side?

  public init(
    centre: Double, halfWidth: Double, depth: Double, cornerX: Double = 0, cornerY: Double = 0, shoulder: Double = 0,
    exponent: Double = 2, shoulderExponent: Double = 2
  ) {
    self.centre = centre
    self.halfWidth = halfWidth
    self.depth = depth
    self.cornerX = cornerX
    self.cornerY = cornerY
    self.shoulder = shoulder
    self.exponent = exponent
    self.shoulderExponent = shoulderExponent
  }

  /// A notch whose sides differ. Two equal sides are the mirrored notch, and take its code path.
  public init(
    centre: Double, leftSide: Side, rightSide: Side, depth: Double, exponent: Double = 2, shoulderExponent: Double = 2
  ) {
    self.init(
      centre: centre, halfWidth: rightSide.halfWidth, depth: depth, cornerX: rightSide.cornerX,
      cornerY: rightSide.cornerY, shoulder: rightSide.shoulder, exponent: exponent,
      shoulderExponent: shoulderExponent)
    apartLeft = leftSide == rightSide ? nil : leftSide
  }

  /// Whether the left side's values are the right side's.
  public var isMirrored: Bool { apartLeft == nil }
  /// The right side's values.
  public var rightSide: Side { Side(halfWidth: halfWidth, cornerX: cornerX, cornerY: cornerY, shoulder: shoulder) }
  /// The left side's values.
  public var leftSide: Side { apartLeft ?? rightSide }

  /// The left side's x.
  public var left: Double { centre - leftSide.halfWidth }
  /// The right side's x.
  public var right: Double { centre + halfWidth }
  /// The distance between the sides.
  public var width: Double { isMirrored ? 2 * halfWidth : right - left }
  /// The x where the two halves meet: the middle of the flat bottom between the two lower corners. The centre line
  /// while mirrored.
  public var split: Double {
    isMirrored ? centre : left + leftSide.cornerX + (width - leftSide.cornerX - cornerX) / 2
  }

  /// The two halves of an apart notch, each a mirrored notch about `split`: the left side's values and the right's.
  func halves() -> (left: NotchShape, right: NotchShape) {
    let xs = split
    let l = leftSide
    func half(_ side: Side, edge: Double) -> NotchShape {
      NotchShape(
        centre: xs, halfWidth: abs(edge - xs), depth: depth, cornerX: side.cornerX, cornerY: side.cornerY,
        shoulder: side.shoulder, exponent: exponent, shoulderExponent: shoulderExponent)
    }
    return (half(l, edge: left), half(rightSide, edge: right))
  }

  /// The shape with every size grown by `distance` px (the corner radii too), and the shoulder replaced by `shoulder`.
  public func grown(by distance: Double, shoulder: Double) -> NotchShape {
    NotchShape(
      centre: centre, halfWidth: halfWidth + distance, depth: depth + distance, cornerX: cornerX + distance,
      cornerY: cornerY + distance, shoulder: shoulder, exponent: exponent, shoulderExponent: shoulderExponent)
  }

  /// The shape with every size grown by `distance` px and each side's shoulder grown by `shoulderGrowth`; the sides
  /// stay apart if they were.
  public func grown(by distance: Double, shoulderGrowth: Double) -> NotchShape {
    func grow(_ s: Side) -> Side {
      Side(
        halfWidth: s.halfWidth + distance, cornerX: s.cornerX + distance, cornerY: s.cornerY + distance,
        shoulder: s.shoulder + shoulderGrowth)
    }
    return NotchShape(
      centre: centre, leftSide: grow(leftSide), rightSide: grow(rightSide), depth: depth + distance,
      exponent: exponent, shoulderExponent: shoulderExponent)
  }

  /// Whether the point lies inside the cut-out. The sides, the bottom, and the top edge count as inside; the shoulder's
  /// arc is the boundary between them and the flare.
  public func contains(x: Double, y: Double) -> Bool {
    if !isMirrored {
      let h = halves()
      return x < split ? h.left.contains(x: x, y: y) : h.right.contains(x: x, y: y)
    }
    guard y >= 0, y <= depth else { return false }
    let dx = abs(x - centre)
    if dx > halfWidth {
      guard shoulder > 0, y < shoulder, dx <= halfWidth + shoulder else { return false }
      let ex = dx - (halfWidth + shoulder)
      let ey = y - shoulder
      if shoulderExponent == 2 { return ex * ex + ey * ey >= shoulder * shoulder }
      return pow(abs(ex), shoulderExponent) + pow(abs(ey), shoulderExponent) >= pow(shoulder, shoulderExponent)
    }
    if cornerX > 0, cornerY > 0, dx > halfWidth - cornerX, y > depth - cornerY {
      let ex = (dx - (halfWidth - cornerX)) / cornerX
      let ey = (y - (depth - cornerY)) / cornerY
      return pow(ex, exponent) + pow(ey, exponent) <= 1
    }
    return true
  }

  /// The pixel (`column`, `row`) is inside when its centre is.
  public func containsPixel(column: Int, row: Int) -> Bool { contains(x: Double(column) + 0.5, y: Double(row) + 0.5) }

  /// The right half of the outline, clockwise, from the centre line on the top edge to the centre line on the bottom.
  /// Consecutive points are at most `step` apart and no two coincide; the corners and the shoulder's ends are vertices.
  func rightHalf(step: Double) -> [Point<PanelPixels>] {
    var raw: [Point<PanelPixels>] = [
      Point(x: centre, y: 0), Point(x: right + shoulder, y: 0),
    ]
    func arc(cx: Double, cy: Double, rx: Double, ry: Double, exponent: Double, from a0: Double, to a1: Double) {
      let n = Self.arcSteps(rx: rx, ry: ry, from: a0, to: a1, step: step)
      for k in 0...n {
        raw.append(Self.arcPoint(cx: cx, cy: cy, rx: rx, ry: ry, exponent: exponent, from: a0, to: a1, k: k, of: n))
      }
    }
    if shoulder > 0 {
      let first = raw.count
      arc(
        cx: right + shoulder, cy: shoulder, rx: shoulder, ry: shoulder, exponent: shoulderExponent, from: -.pi / 2,
        to: -.pi)
      // A squarer shoulder hugs the top edge: points within the profile's 0.001 px resolution of it would round onto
      // the edge and read as overlapping it. The arc leaves the edge at a slope of at least 0.005 instead, which
      // moves it by less than 0.01 px.
      if shoulderExponent > 2 {
        for k in (first + 1)..<raw.count {
          raw[k] = Point(x: raw[k].x, y: max(raw[k].y, 0.005 * (right + shoulder - raw[k].x)))
        }
      }
    }
    if cornerX > 0, cornerY > 0 {
      let corner = lowerCornerArc(step: step)
      for k in 0...corner.steps { raw.append(corner.point(k)) }
    } else {
      raw.append(Point(x: right, y: depth))
    }
    raw.append(Point(x: centre, y: depth))
    return densified(deduplicated(raw), step: step)
  }

  /// How many steps `rightHalf(step:)` divides an arc of radii `rx` and `ry` from angle `a0` to `a1` into: enough that
  /// its points are about `step` apart, and at least one.
  static func arcSteps(rx: Double, ry: Double, from a0: Double, to a1: Double, step: Double) -> Int {
    let length = max(rx, ry) * abs(a1 - a0)
    return max(1, Int((length / step).rounded(.up)))
  }

  /// Point `k` of the `n` steps of a superellipse arc of squareness `exponent` about (`cx`, `cy`), from angle `a0` to
  /// `a1`: the point `rightHalf(step:)` draws there, bit for bit.
  static func arcPoint(
    cx: Double, cy: Double, rx: Double, ry: Double, exponent: Double, from a0: Double, to a1: Double, k: Int, of n: Int
  ) -> Point<PanelPixels> {
    let a = a0 + (a1 - a0) * Double(k) / Double(n)
    return Point(
      x: cx + rx * pow(abs(cos(a)), 2 / exponent) * (cos(a) < 0 ? -1 : 1),
      y: cy + ry * pow(abs(sin(a)), 2 / exponent) * (sin(a) < 0 ? -1 : 1))
  }

  /// The right lower corner's arc as `rightHalf(step:)` draws it: its step count, and point `k` of those steps.
  func lowerCornerArc(step: Double) -> (steps: Int, point: (Int) -> Point<PanelPixels>) {
    let (cx, cy, rx, ry, exponent) = (right - cornerX, depth - cornerY, cornerX, cornerY, exponent)
    let n = Self.arcSteps(rx: rx, ry: ry, from: 0, to: .pi / 2, step: step)
    return (
      n, { Self.arcPoint(cx: cx, cy: cy, rx: rx, ry: ry, exponent: exponent, from: 0, to: .pi / 2, k: $0, of: n) }
    )
  }

  /// The right half of the outline for ordering, 0.25 px apart.
  var rightHalfPath: [Point<PanelPixels>] { rightHalf(step: 0.25) }

  /// The whole outline: closed (the last point joins the first), clockwise as seen on the panel, starting where the
  /// left shoulder meets the top edge, mirrored exactly about the centre line, and at most `step` between neighbours.
  public func contour(step: Double = 0.2) -> [Point<PanelPixels>] {
    let rightHalf: [Point<PanelPixels>]
    let mirrored: [Point<PanelPixels>]
    if isMirrored {
      rightHalf = self.rightHalf(step: step)
      mirrored = rightHalf.dropFirst().dropLast().reversed().map { Point<PanelPixels>(x: 2 * centre - $0.x, y: $0.y) }
    } else {
      // each side's half about the split, the left one reflected: both halves share the split's two points
      let xs = split
      let h = halves()
      rightHalf = h.right.rightHalf(step: step)
      mirrored = h.left.rightHalf(step: step).dropFirst().dropLast().reversed().map {
        Point<PanelPixels>(x: 2 * xs - $0.x, y: $0.y)
      }
    }
    var ring = rightHalf + mirrored  // (centre, 0) ... (centre, depth) ... back towards (centre, 0)
    // start at the left end of the top edge, the first point of the left half
    let start = ring.indices.filter { ring[$0].y == 0 }.min { ring[$0].x < ring[$1].x }!
    ring = Array(ring[start...] + ring[..<start])
    return ring
  }

  /// The contour's polygon area, px².
  public var area: Double { abs(signedArea(contour())) }
}

private func deduplicated(_ pts: [Point<PanelPixels>]) -> [Point<PanelPixels>] {
  var out: [Point<PanelPixels>] = []
  for p in pts where out.last.map({ $0.distance(to: p) > 1e-6 }) ?? true { out.append(p) }
  return out
}

/// `pts` with extra points on any edge longer than `step`, so no two neighbours are further apart.
private func densified(_ pts: [Point<PanelPixels>], step: Double) -> [Point<PanelPixels>] {
  var out: [Point<PanelPixels>] = []
  for (i, a) in pts.enumerated() {
    out.append(a)
    guard i + 1 < pts.count else { break }
    let b = pts[i + 1]
    let n = Int((a.distance(to: b) / step).rounded(.up))
    if n > 1 {
      for k in 1..<n {
        let t = Double(k) / Double(n)
        out.append(Point(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
      }
    }
  }
  return out
}
