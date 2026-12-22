// CornerFit: a fillet between two perpendicular straight runs, fitted as a circle or a superellipse.
//
// Local coordinates put the sharp corner at the origin and the two runs on the axes: the first run along +u (its
// piece end at (extentA, 0)), the second along +v (its piece end at (0, extentB)). A model is `R` and `n`: the quarter
// superellipse `|(R - u)/R|^n + |(R - v)/R|^n = 1`, tangent to both axes at distance R from the origin, with the axes
// themselves beyond the tangent points. n = 2 is the circle. The fit minimises the squared distance from the path to
// the model over the piece and one extent of each adjacent run, so a curve that bends away from a run is penalised
// where it should still lie on it.
import Foundation

enum CornerFit {
  struct Result {
    var extent: Double
    var shape: OutlineShape
    var maxDeviation: Double
    var circleRadius: Double
    var circleDeviation: Double
  }

  /// The exponent range a stored superellipse has (schema `panel.corners`): above 2, up to 8.
  static let exponentRange = 2.0...8.0

  /// A superellipse stored as a circle when it gains less than this over it, px.
  static let minimumGain = 0.01

  /// A superellipse stored as a circle when its exponent is under this.
  static let minimumExponent = 2.05

  /// - Parameter piece: the curve's points in local coordinates, from the end on the first run to the end on the
  ///   second.
  static func fit(piece: [(Double, Double)]) -> Result {
    guard let first = piece.first, let last = piece.last else {
      return Result(extent: 0, shape: .square, maxDeviation: 0, circleRadius: 0, circleDeviation: 0)
    }
    let extentA = max(first.0, 1)
    let extentB = max(last.1, 1)
    let extent = max(extentA, extentB)
    let curve = resampled(piece, spacing: 0.5)
    let coarse =
      curve + side(from: (extentA, 0), step: (1, 0), length: extentA, spacing: 1)
      + side(from: (0, extentB), step: (0, 1), length: extentB, spacing: 1)
    let dense =
      resampled(piece, spacing: 0.1)
      + side(from: (extentA, 0), step: (1, 0), length: extentA, spacing: 0.1)
      + side(from: (0, extentB), step: (0, 1), length: extentB, spacing: 0.1)

    func cost(_ r: Double, _ n: Double) -> Double {
      let m = model(radius: r, exponent: n, extent: extent, count: 160)
      var sum = 0.0
      for p in coarse {
        let d = distance(p, to: m)
        sum += d * d
      }
      return sum
    }

    // the circle: one radius, found by golden section
    var lo = 0.2 * extent
    var hi = 3 * extent
    let golden = (5.0.squareRoot() - 1) / 2
    var x1 = hi - golden * (hi - lo)
    var x2 = lo + golden * (hi - lo)
    var f1 = cost(x1, 2)
    var f2 = cost(x2, 2)
    for _ in 0..<60 {
      if f1 < f2 {
        hi = x2
        x2 = x1
        f2 = f1
        x1 = hi - golden * (hi - lo)
        f1 = cost(x1, 2)
      } else {
        lo = x1
        x1 = x2
        f1 = f2
        x2 = lo + golden * (hi - lo)
        f2 = cost(x2, 2)
      }
    }
    let circleRadius = (lo + hi) / 2
    let circleDeviation = deviation(dense, radius: circleRadius, exponent: 2, extent: extent)

    // the superellipse: radius and exponent by simplex search from a few starts
    func objective(_ v: [Double]) -> Double {
      cost(max(0.5, v[0]), min(max(v[1], exponentRange.lowerBound), exponentRange.upperBound))
    }
    var best: (v: [Double], f: Double)?
    for start in [[0.9 * extent, 3.0], [0.9 * extent, 4.5], [circleRadius, 2.5]] {
      var r = nelderMead(objective, start: start, steps: [0.1 * extent, 0.5])
      r = nelderMead(objective, start: r.v, steps: [0.02 * extent, 0.1])
      if best == nil || r.f < best!.f { best = r }
    }
    let radius = max(0.5, best!.v[0])
    let exponent = min(max(best!.v[1], exponentRange.lowerBound), exponentRange.upperBound)
    let superDeviation = deviation(dense, radius: radius, exponent: exponent, extent: extent)

    if circleDeviation - superDeviation < minimumGain || exponent < minimumExponent {
      return Result(
        extent: extent, shape: .circular(radius: circleRadius), maxDeviation: circleDeviation,
        circleRadius: circleRadius, circleDeviation: circleDeviation)
    }
    return Result(
      extent: extent, shape: .superellipse(radius: radius, exponent: exponent), maxDeviation: superDeviation,
      circleRadius: circleRadius, circleDeviation: circleDeviation)
  }

  /// The model as a polyline: the first run's tail, the arc, the second run's tail.
  static func model(radius r: Double, exponent n: Double, extent: Double, count: Int) -> [(Double, Double)] {
    let tail = r + 2 * extent
    var out: [(Double, Double)] = [(tail, 0)]
    for k in 0...count {
      let t = Double(k) / Double(count) * (.pi / 2)
      // t = 0 lies on the first run at u = R, t = pi/2 on the second at v = R
      out.append((r * (1 - pow(sin(t), 2 / n)), r * (1 - pow(cos(t), 2 / n))))
    }
    out.append((0, tail))
    return out
  }

  /// The largest distance from `samples` to the model, from a model drawn finely.
  private static func deviation(_ samples: [(Double, Double)], radius: Double, exponent: Double, extent: Double)
    -> Double
  {
    let m = model(radius: radius, exponent: exponent, extent: extent, count: 1500)
    return samples.map { distance($0, to: m) }.max() ?? 0
  }

  private static func distance(_ p: (Double, Double), to polyline: [(Double, Double)]) -> Double {
    var best = Double.infinity
    for i in 0..<(polyline.count - 1) {
      let a = polyline[i]
      let b = polyline[i + 1]
      let dx = b.0 - a.0
      let dy = b.1 - a.1
      let len2 = dx * dx + dy * dy
      let t = len2 > 0 ? max(0, min(1, ((p.0 - a.0) * dx + (p.1 - a.1) * dy) / len2)) : 0
      let ex = a.0 + t * dx - p.0
      let ey = a.1 + t * dy - p.1
      best = min(best, ex * ex + ey * ey)
    }
    return best.squareRoot()
  }

  /// `points` resampled at equal arc length, at most `spacing` apart, ends kept.
  private static func resampled(_ points: [(Double, Double)], spacing: Double) -> [(Double, Double)] {
    var lengths = [0.0]
    for i in 1..<max(points.count, 1) {
      lengths.append(lengths[i - 1] + hypot(points[i].0 - points[i - 1].0, points[i].1 - points[i - 1].1))
    }
    guard let total = lengths.last, total > 0 else { return points }
    let n = max(2, Int((total / spacing).rounded(.up)))
    var out: [(Double, Double)] = []
    var seg = 1
    for k in 0...n {
      let s = total * Double(k) / Double(n)
      while seg < lengths.count - 1, lengths[seg] < s { seg += 1 }
      let span = lengths[seg] - lengths[seg - 1]
      let t = span > 0 ? (s - lengths[seg - 1]) / span : 0
      out.append(
        (
          points[seg - 1].0 + (points[seg].0 - points[seg - 1].0) * t,
          points[seg - 1].1 + (points[seg].1 - points[seg - 1].1) * t
        ))
    }
    return out
  }

  /// Points along a run past the piece's end, `length` long.
  private static func side(from start: (Double, Double), step: (Double, Double), length: Double, spacing: Double)
    -> [(Double, Double)]
  {
    let n = max(1, Int((length / spacing).rounded(.up)))
    return (1...n).map { k in
      let d = length * Double(k) / Double(n)
      return (start.0 + step.0 * d, start.1 + step.1 * d)
    }
  }
}
