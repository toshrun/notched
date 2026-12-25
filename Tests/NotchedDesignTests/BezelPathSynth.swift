// Test-only outlines with chosen pieces: a display outline of a Mac17,2's size drawn from circles or superellipses of a
// chosen radius and exponent, as cubic Béziers through exact points with exact tangents, in AppKit's coordinates
// (points, y up, no scale or inset). For the branches that Mac's real path (BezelPathFixture) does not reach, such as a
// circular piece or a squarer one. It is not a fixture of Apple's path.
import Foundation
import NotchedDesign

struct SynthParams {
  var radius: Double
  var exponent: Double
  var amplitude: Double
}

let synthPanelWidth = 3024.0
let synthPanelHeight = 1964.0
let synthNotchLeft = 1327.0
let synthNotchRight = 1697.0
let synthNotchDepth = 64.0

/// One piece in panel px: its sharp corner, the direction of the run it starts on, and the direction of the run it ends on.
struct SynthPlace {
  var vertex: (Double, Double)
  var first: (Double, Double)
  var second: (Double, Double)
  var cubics: Int
}

let synthPlaces: [(OutlinePieceName, SynthPlace)] = [
  (.topLeft, SynthPlace(vertex: (0, 0), first: (0, 1), second: (1, 0), cubics: 8)),
  (.leftShoulder, SynthPlace(vertex: (synthNotchLeft, 0), first: (-1, 0), second: (0, 1), cubics: 6)),
  (.leftLowerCorner, SynthPlace(vertex: (synthNotchLeft, synthNotchDepth), first: (0, -1), second: (1, 0), cubics: 6)),
  (
    .rightLowerCorner,
    SynthPlace(vertex: (synthNotchRight, synthNotchDepth), first: (-1, 0), second: (0, -1), cubics: 6)
  ),
  (.rightShoulder, SynthPlace(vertex: (synthNotchRight, 0), first: (0, 1), second: (1, 0), cubics: 6)),
  (.topRight, SynthPlace(vertex: (synthPanelWidth, 0), first: (-1, 0), second: (0, 1), cubics: 8)),
]

/// The superellipse arc in local coordinates (u along the first run, v along the second) at t in 0...pi/2.
func synthBase(_ p: SynthParams, _ t: Double) -> (Double, Double) {
  (p.radius * (1 - pow(sin(t), 2 / p.exponent)), p.radius * (1 - pow(cos(t), 2 / p.exponent)))
}

/// The arc with its residual: the superellipse moved along its normal, towards the arc's centre, by amplitude *
/// sin(4t) sin(2t)^2: odd about the arc's middle, so a superellipse refits it with a small residual and the same R and
/// n to second order, and flat enough at both ends that the arc never crosses the runs.
func synthArc(_ p: SynthParams, _ t: Double) -> (Double, Double) {
  let h = 1e-6
  let a = synthBase(p, max(1e-9, t - h))
  let b = synthBase(p, min(Double.pi / 2 - 1e-9, t + h))
  let l = hypot(b.0 - a.0, b.1 - a.1)
  var normal = (-(b.1 - a.1) / l, (b.0 - a.0) / l)
  let c = synthBase(p, t)
  if normal.0 * (p.radius - c.0) + normal.1 * (p.radius - c.1) < 0 { normal = (-normal.0, -normal.1) }
  let d = p.amplitude * sin(4 * t) * pow(sin(2 * t), 2)
  return (c.0 + d * normal.0, c.1 + d * normal.1)
}

/// The cubics of one piece in panel px, each as (control1, control2, end), starting from the first run's end. The
/// knots lie at equal arc length, and each cubic's handles are a third of its arc length along the exact tangents.
func synthCubics(_ place: SynthPlace, _ p: SynthParams, extent: Double) -> (
  start: (Double, Double), curves: [((Double, Double), (Double, Double), (Double, Double))]
) {
  func toPanel(_ l: (Double, Double)) -> (Double, Double) {
    (
      place.vertex.0 + l.0 * place.first.0 + l.1 * place.second.0,
      place.vertex.1 + l.0 * place.first.1 + l.1 * place.second.1
    )
  }
  // the piece densely, from its end on the first run to its end on the second
  var dense: [(Double, Double)] = []
  let steps = 40_000
  for k in 0...steps {
    let t = Double(k) / Double(steps) * (Double.pi / 2)
    let q = synthArc(p, min(max(t, 1e-9), Double.pi / 2 - 1e-9))
    if q.0 <= extent + 1e-12 && q.1 <= extent + 1e-12 { dense.append(q) }
  }
  if extent > p.radius { dense = [(extent, 0)] + dense + [(0, extent)] }
  var length = [0.0]
  for i in 1..<dense.count {
    length.append(length[i - 1] + hypot(dense[i].0 - dense[i - 1].0, dense[i].1 - dense[i - 1].1))
  }
  let total = length.last!
  let m = place.cubics
  var indices: [Int] = [0]
  for k in 1..<m {
    let target = total * Double(k) / Double(m)
    indices.append(length.firstIndex { $0 >= target }!)
  }
  indices.append(dense.count - 1)
  func tangent(_ i: Int) -> (Double, Double) {
    let a = dense[max(0, i - 3)]
    let b = dense[min(dense.count - 1, i + 3)]
    let l = hypot(b.0 - a.0, b.1 - a.1)
    return ((b.0 - a.0) / l, (b.1 - a.1) / l)
  }
  var out: [((Double, Double), (Double, Double), (Double, Double))] = []
  for k in 0..<m {
    let ia = indices[k]
    let ib = indices[k + 1]
    let a = dense[ia]
    let b = dense[ib]
    let arcLength = length[ib] - length[ia]
    let ta = k == 0 && extent > p.radius ? (-1.0, 0.0) : tangent(ia)
    let tb = k == m - 1 && extent > p.radius ? (0.0, 1.0) : tangent(ib)
    // handles a third of the arc long, but short enough that no control point lies behind a run
    func reach(_ origin: (Double, Double), _ direction: (Double, Double)) -> Double {
      var h = arcLength / 3
      if direction.0 < 0 { h = min(h, 0.9 * origin.0 / -direction.0) }
      if direction.1 < 0 { h = min(h, 0.9 * origin.1 / -direction.1) }
      return max(h, 0)
    }
    let h1 = reach(a, ta)
    let h2 = reach(b, (-tb.0, -tb.1))
    let c1 = (a.0 + ta.0 * h1, a.1 + ta.1 * h1)
    let c2 = (b.0 - tb.0 * h2, b.1 - tb.1 * h2)
    out.append((toPanel(c1), toPanel(c2), toPanel(b)))
  }
  return (toPanel(dense[0]), out)
}

/// The parameters and extent of the piece called `name`.
func synthSpec(
  _ name: OutlinePieceName, corner: SynthParams, lower: SynthParams, shoulder: SynthParams,
  extents: (Double, Double, Double)
) -> (SynthParams, Double) {
  switch name {
  case .topLeft, .topRight: (corner, extents.0)
  case .leftLowerCorner, .rightLowerCorner: (lower, extents.1)
  default: (shoulder, extents.2)
  }
}

/// The path's elements in AppKit's coordinates.
func synthElements(corner: SynthParams, lower: SynthParams, shoulder: SynthParams, extents: (Double, Double, Double))
  -> [BezelPathElement]
{
  func raw(_ p: (Double, Double)) -> BezelPoint {
    func r(_ v: Double) -> Double { (v * 10_000).rounded() / 10_000 }
    return BezelPoint(x: r(p.0 / 2), y: r(982 - p.1 / 2))
  }
  func chain(_ name: OutlinePieceName) -> (
    start: (Double, Double), curves: [((Double, Double), (Double, Double), (Double, Double))]
  ) {
    let (params, extent) = synthSpec(name, corner: corner, lower: lower, shoulder: shoulder, extents: extents)
    return synthCubics(synthPlaces.first { $0.0 == name }!.1, params, extent: extent)
  }
  var out: [BezelPathElement] = [.move(raw(chain(.topLeft).start))]
  out += chain(.topLeft).curves.map { .curve(control1: raw($0.0), control2: raw($0.1), end: raw($0.2)) }
  for name in [OutlinePieceName.leftShoulder, .leftLowerCorner, .rightLowerCorner, .rightShoulder, .topRight] {
    let c = chain(name)
    out.append(.line(raw(c.start)))
    out += c.curves.map { .curve(control1: raw($0.0), control2: raw($0.1), end: raw($0.2)) }
  }
  out.append(.line(raw((synthPanelWidth, synthPanelHeight))))
  out.append(.line(raw((0, synthPanelHeight))))
  out.append(.close)
  return out
}
