// The one-pixel inset of a closed loop, for the edge line: the region's boundary moved 1 px into the region. Joins that
// open a gap get round arcs; joins that overlap are cut where the offset edges cross. No dependency beyond NotchedCore.
import Foundation
import NotchedCore

private typealias XY = Point<PanelPixels>

/// The loop moved `distance` px toward its right-hand side, the side with normal (-dy, dx): the inside of a loop
/// traced clockwise on the panel (y down), and the visible side of a hole traced counter-clockwise. Returns an empty
/// loop when the inset leaves no region (the loop's orientation turns over or its area vanishes).
///
/// Each vertex gives its two offset points. Where the offset edges open a gap (a turn away from the offset side) an
/// arc of `distance` radius, flattened to within `arcTolerance`, joins them. Where they overlap, the two points form a
/// short backwards loop; it is removed by cutting the curve at the first crossing of an edge with an edge at most
/// `window` edges on. A feature thinner than 2 × `distance` is cut the same way, so a staircase of steps under
/// `distance` insets to its envelope.
func insetLoop(
  _ loop: [Point<PanelPixels>], by distance: Double, arcTolerance: Double = 0.001, window: Int = 160
) -> [Point<PanelPixels>] {
  var pts: [XY] = []
  for p in loop where pts.last.map({ $0.distance(to: p) > 1e-12 }) ?? true { pts.append(p) }
  while pts.count > 1, pts[0].distance(to: pts[pts.count - 1]) <= 1e-12 { pts.removeLast() }
  let m = pts.count
  guard m >= 3, distance > 0 else { return [] }

  // unit tangent and normal of each edge i: pts[i] to pts[i + 1]
  var tangents: [(Double, Double)] = []
  for i in 0..<m {
    let v = pts[(i + 1) % m] - pts[i]
    let l = v.length
    tangents.append((v.dx / l, v.dy / l))
  }
  let step = 2 * acos(max(-1, 1 - arcTolerance / distance))

  var raw: [XY] = []
  for i in 0..<m {
    let t1 = tangents[(i + m - 1) % m]
    let t2 = tangents[i]
    let n1 = (-t1.1, t1.0)
    let n2 = (-t2.1, t2.0)
    let p = pts[i]
    raw.append(XY(x: p.x + distance * n1.0, y: p.y + distance * n1.1))
    let turn = t1.0 * t2.1 - t1.1 * t2.0
    if turn < 0 {
      // the offset edges part: an arc about the vertex, swept away from the offset side
      let angle = acos(max(-1, min(1, n1.0 * n2.0 + n1.1 * n2.1)))
      let pieces = Int((angle / step).rounded(.up))
      if pieces > 1 {
        for k in 1..<pieces {
          let a = -angle * Double(k) / Double(pieces)
          let c = cos(a)
          let s = sin(a)
          raw.append(
            XY(
              x: p.x + distance * (c * n1.0 - s * n1.1),
              y: p.y + distance * (s * n1.0 + c * n1.1)))
        }
      }
    }
    raw.append(XY(x: p.x + distance * n2.0, y: p.y + distance * n2.1))
  }

  // start in the middle of the longest edge, which no local loop can span, so the scan below never wraps
  var longest = 0
  var longestLength = -1.0
  for k in raw.indices {
    let l = raw[k].distance(to: raw[(k + 1) % raw.count])
    if l > longestLength {
      longestLength = l
      longest = k
    }
  }
  let a = raw[longest]
  let b = raw[(longest + 1) % raw.count]
  var curve = [XY(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)]
  for k in 1...raw.count { curve.append(raw[(longest + k) % raw.count]) }
  // curve ends at `a`; the closing edge runs from `a` to the midpoint

  // The scan below cuts the curve at its first crossing: the curve becomes curve[0...k], the crossing point, then
  // curve[(j + 1)...]. A corner curve of tens of thousands of vertices cuts at nearly every one, so the curve is held as
  // a done part (curve[0...k]) and a rest that is an optional cut point and a suffix of the uncut curve: a cut is then
  // O(1), not a copy of the whole curve.
  let uncut = curve
  var done = [uncut[0]]
  var head: XY?
  var from = 1
  var count: Int { done.count + (head == nil ? 0 : 1) + (uncut.count - from) }
  func at(_ i: Int) -> XY {
    if i < done.count { return done[i] }
    let r = i - done.count
    guard let head else { return uncut[from + r] }
    return r == 0 ? head : uncut[from + r - 1]
  }

  // Every edge the scan tests, j from k + 2 on, lies in the uncut suffix: edge j runs from uncut[offset + j] to the next
  // point, and the closing edge (j = n - 1) back to uncut[0], which is done[0]. The suffix is read as flat arrays, and
  // edges are skipped a block at a time by bounding box: two edges whose boxes are apart cannot cross, so skipping
  // them changes no result.
  let xs = uncut.map(\.x)
  let ys = uncut.map(\.y)
  let block = 16
  var boxes: [(minX: Double, maxX: Double, minY: Double, maxY: Double)] = []
  for b in stride(from: 0, to: uncut.count - 1, by: block) {
    let end = min(b + block, uncut.count - 1)
    boxes.append(
      (xs[b...end].min()!, xs[b...end].max()!, ys[b...end].min()!, ys[b...end].max()!))
  }
  let margin = 1e-6

  var cuts = 0
  let maxCuts = uncut.count
  while done.count - 1 < count - 2 {
    let k = done.count - 1
    let n = count
    let last = min(k + window, n - 1)
    var best: (t: Double, j: Int, at: XY)?
    let p0 = at(k)
    let p1 = at(k + 1)
    let minX = min(p0.x, p1.x) - margin
    let maxX = max(p0.x, p1.x) + margin
    let minY = min(p0.y, p1.y) - margin
    let maxY = max(p0.y, p1.y) + margin
    func test(_ j: Int, _ q0: XY, _ q1: XY) {
      guard max(q0.x, q1.x) >= minX, min(q0.x, q1.x) <= maxX, max(q0.y, q1.y) >= minY, min(q0.y, q1.y) <= maxY,
        let hit = crossing(p0, p1, q0, q1), best == nil || hit.t < best!.t
      else { return }
      best = (hit.t, j, hit.at)
    }
    let offset = from - done.count - (head == nil ? 0 : 1)
    // edges wholly in the suffix: j from k + 2 to the last before the closing edge
    let lastInner = last == n - 1 ? last - 1 : last
    var i = offset + k + 2
    let iEnd = offset + lastInner
    while i <= iEnd {
      if i % block == 0, i + block - 1 <= iEnd {
        let box = boxes[i / block]
        if box.maxX < minX || box.minX > maxX || box.maxY < minY || box.minY > maxY {
          i += block
          continue
        }
      }
      test(i - offset, XY(x: xs[i], y: ys[i]), XY(x: xs[i + 1], y: ys[i + 1]))
      i += 1
    }
    if last == n - 1, k != 0, n - 1 >= k + 2 {
      test(n - 1, XY(x: xs[offset + n - 1], y: ys[offset + n - 1]), uncut[0])
    }
    if let cut = best, cuts < maxCuts {
      cuts += 1
      // the rest becomes the crossing point, then curve[(cut.j + 1)...], which lies in the uncut suffix
      let r = cut.j + 1 - done.count
      from = head == nil ? from + r : from + r - 1
      head = cut.at
    } else if let first = head {
      done.append(first)
      head = nil
    } else {
      done.append(uncut[from])
      from += 1
    }
  }
  curve = done + (head.map { [$0] } ?? []) + uncut[from...]

  let before = signedArea(pts)
  let after = signedArea(curve)
  guard curve.count >= 3, abs(after) > 1e-9, (after > 0) == (before > 0) else { return [] }
  return curve
}

/// Where the open segments p0-p1 and q0-q1 cross strictly inside both, with the parameter along p0-p1.
private func crossing(_ p0: XY, _ p1: XY, _ q0: XY, _ q1: XY) -> (t: Double, at: XY)? {
  let rx = p1.x - p0.x
  let ry = p1.y - p0.y
  let sx = q1.x - q0.x
  let sy = q1.y - q0.y
  let den = rx * sy - ry * sx
  guard abs(den) > 1e-14 * (rx * rx + ry * ry).squareRoot() * (sx * sx + sy * sy).squareRoot() else { return nil }
  let qx = q0.x - p0.x
  let qy = q0.y - p0.y
  let t = (qx * sy - qy * sx) / den
  let u = (qx * ry - qy * rx) / den
  let eps = 1e-9
  guard t > eps, t < 1 - eps, u > eps, u < 1 - eps else { return nil }
  return (t, XY(x: p0.x + t * rx, y: p0.y + t * ry))
}
