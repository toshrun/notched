import Foundation
import NotchedCore
import Testing

@testable import NotchedDesign

private let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()

/// A fixed pseudo-random sequence: SplitMix64.
private struct SplitMix: RandomNumberGenerator {
  var state: UInt64
  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}

/// The least `segmentDistance2` over every segment of `polyline`, scanned in order.
private func bruteDistance2(_ polyline: [Point<PanelPixels>], _ x: Double, _ y: Double) -> Double {
  var best = Double.infinity
  for s in 0..<(polyline.count - 1) {
    let a = polyline[s]
    let b = polyline[s + 1]
    best = min(best, segmentDistance2(x, y, a.x, a.y, b.x, b.y).0)
  }
  return best
}

/// `PolylineIndex` gives the model fit's cost the same squared distances as the `Boundary` it replaced there, bit for
/// bit, whatever hint it is given (decisions 224.1 and 224.2).
@Suite struct PolylineIndexTests {
  /// For every query and every hint: the index's squared distance is the brute-force one, its root is
  /// `Boundary.nearest`'s distance, and the hint comes back as a segment at that distance.
  private func expectExact(
    _ polyline: [Point<PanelPixels>], queries: [(Double, Double)], hints: [Int], _ label: String,
    sourceLocation: SourceLocation = #_sourceLocation
  ) {
    let index = PolylineIndex(polyline)
    let boundary = Boundary(loops: [polyline], closed: false, cell: 2)
    #expect(index.count == polyline.count - 1, sourceLocation: sourceLocation)
    var misses = 0
    for (x, y) in queries {
      let brute = bruteDistance2(polyline, x, y)
      let old = boundary.nearest(x, y).distance
      for start in hints {
        var hint = start
        let d2 = index.nearestDistance2(x, y, hint: &hint)
        var ok = d2.bitPattern == brute.bitPattern && d2.squareRoot().bitPattern == old.bitPattern
        ok = ok && hint >= 0 && hint < index.count
        if ok {
          let a = polyline[hint]
          let b = polyline[hint + 1]
          ok = segmentDistance2(x, y, a.x, a.y, b.x, b.y).0.bitPattern == d2.bitPattern
        }
        if !ok {
          misses += 1
          if misses <= 5 {
            Issue.record(
              "\(label): at (\(x), \(y)) from hint \(start): \(d2) (segment \(hint)), brute force \(brute), Boundary \(old)",
              sourceLocation: sourceLocation)
          }
        }
      }
    }
    #expect(misses == 0, "\(label): \(misses) queries differ", sourceLocation: sourceLocation)
  }

  /// Queries on every vertex, on points along every segment, scattered near the polyline, and far from it.
  private func queries(around polyline: [Point<PanelPixels>], _ rng: inout SplitMix) -> [(Double, Double)] {
    var out: [(Double, Double)] = []
    let xs = polyline.map(\.x)
    let ys = polyline.map(\.y)
    let (x0, x1, y0, y1) = (xs.min()!, xs.max()!, ys.min()!, ys.max()!)
    let spread = max(x1 - x0, y1 - y0, 1)
    for (s, p) in polyline.enumerated() {
      out.append((p.x, p.y))
      guard s + 1 < polyline.count else { continue }
      let q = polyline[s + 1]
      let t = Double.random(in: 0...1, using: &rng)
      out.append((p.x + t * (q.x - p.x), p.y + t * (q.y - p.y)))
      out.append((p.x + Double.random(in: -3...3, using: &rng), p.y + Double.random(in: -3...3, using: &rng)))
    }
    for _ in 0..<200 {
      out.append(
        (
          Double.random(in: (x0 - spread)...(x1 + spread), using: &rng),
          Double.random(in: (y0 - spread)...(y1 + spread), using: &rng)
        ))
    }
    out += [(x0 - 1e6, y0), (x1 + 1e6, y1 + 1e6), ((x0 + x1) / 2, y1 + 50 * spread)]
    return out
  }

  /// Hints before the first segment, at both ends, past the last, and at random.
  private func hints(_ count: Int, _ rng: inout SplitMix) -> [Int] {
    [-1, 0, count - 1, count, count + 7, Int.min, Int.max, Int.random(in: 0..<count, using: &rng)]
  }

  /// The open outline of the synthetic seed's two-radius model, and of models around it, queried at the seed's
  /// contour points as the fit queries it.
  @Test func theSeedsModelOutlinesMatchBruteForceAndBoundary() throws {
    let seed = try loadProfile(atPath: packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json").path)
    let contour = try NotchContour(profile: seed)
    let fitted = try contour.fitModel(.twoRadius).model
    var rng = SplitMix(state: 224)
    var models = [fitted]
    for _ in 0..<6 {
      var m = fitted
      m.left += Double.random(in: -2...2, using: &rng)
      m.right += Double.random(in: -2...2, using: &rng)
      m.depth += Double.random(in: -2...2, using: &rng)
      m.cornerRadius += Double.random(in: -4...4, using: &rng)
      m.shoulderRadius = Double.random(in: 0...12, using: &rng)
      models.append(m)
    }
    for (k, m) in models.enumerated() {
      let open = try splitAtTopEdge(m.outline).open
      #expect(open.count > 100)
      let data = contour.curve.map { ($0.x, $0.y) }
      expectExact(open, queries: data + queries(around: open, &rng), hints: hints(open.count - 1, &rng), "model \(k)")
    }
  }

  /// Random polylines of 1 to 300 segments, some of zero length, at several scales.
  @Test func randomPolylinesMatchBruteForceAndBoundary() {
    var rng = SplitMix(state: 0x224)
    for k in 0..<40 {
      let scale = [1.0, 30, 300][k % 3]
      let count = [2, 3, 9, 65, 66, 301][k % 6]
      var polyline: [Point<PanelPixels>] = []
      var p = Point<PanelPixels>(
        x: Double.random(in: 0...scale, using: &rng), y: Double.random(in: 0...scale, using: &rng))
      for _ in 0..<count {
        polyline.append(p)
        // about one segment in five has zero length
        if Int.random(in: 0..<5, using: &rng) != 0 {
          p = Point(
            x: p.x + Double.random(in: -scale...scale, using: &rng) / 10,
            y: p.y + Double.random(in: -scale...scale, using: &rng) / 10)
        }
      }
      expectExact(
        polyline, queries: queries(around: polyline, &rng), hints: hints(polyline.count - 1, &rng), "polyline \(k)")
    }
  }

  /// A segment whose closest point, rounded, lies past the extreme of its own vertices: from (-1, 0) to
  /// (-1e-17, 0), `-1 + (-1e-17 - -1)` rounds to 0. From (0.5e-17, 0) it is 0.5e-17 away, nearer than its vertices'
  /// box at 1.5e-17 and than the zero-length segment at (1.5e-17, 0) the search starts from. Without the boxes'
  /// margin its run would be skipped.
  @Test func aClosestPointRoundedPastItsBoxIsStillFound() {
    var polyline: [Point<PanelPixels>] = [Point(x: -1, y: 0)]
    // a run of 8 segments that ends going up, far from the query
    for y in [0.0, 10, 11, 12, 13, 14, 15, 16] { polyline.append(Point(x: -1e-17, y: y)) }
    // the next run comes down to a zero-length segment at (1.5e-17, 0)
    polyline += [Point(x: 1.5e-17, y: 16), Point(x: 1.5e-17, y: 0), Point(x: 1.5e-17, y: 0)]
    let zeroLength = polyline.count - 2
    var hint = zeroLength
    let d2 = PolylineIndex(polyline).nearestDistance2(0.5e-17, 0, hint: &hint)
    #expect(d2 == bruteDistance2(polyline, 0.5e-17, 0))
    #expect(d2 < 1e-34 && hint == 0)
    expectExact(polyline, queries: [(0.5e-17, 0)], hints: [zeroLength, -1, 0, 100], "rounded past its box")
  }

  /// A run in the grid's row below the query's cell, 0.3 px away, is searched: the grid lists each run in every cell
  /// within `reach` of its box. The grid starts 1 px above the lowest vertex, at y = -1, so its rows meet at y = 3;
  /// the line at y = 2.9 is listed in the row above only by its reach. The search starts 0.8 px away, at y = 4.
  @Test func aRunWithinReachOfTheQuerysCellIsSearched() {
    var polyline: [Point<PanelPixels>] = [Point(x: -20, y: 0), Point(x: -20, y: 4)]
    polyline += (0...8).map { Point(x: Double($0), y: 4) }
    polyline += [Point(x: 8, y: 20), Point(x: -20, y: 20), Point(x: -20, y: 2.9)]
    polyline += (0...8).map { Point(x: Double($0), y: 2.9) }
    let start = 6  // from (4, 4) to (5, 4)
    var hint = start
    let d2 = PolylineIndex(polyline).nearestDistance2(4, 3.2, hint: &hint)
    #expect(abs(d2 - 0.09) < 1e-12, "\(d2)")
    #expect(polyline[hint].y == 2.9)
    expectExact(polyline, queries: [(4, 3.2), (4.5, 3.1), (1, 3.5)], hints: [start, -1, 0, 100], "the row below")
  }

  /// A polyline of a few long segments gets no grid, so every query goes down its boxes.
  @Test func aPolylineTooWideForTheGridMatchesBruteForceAndBoundary() {
    var rng = SplitMix(state: 0x2240)
    let polyline = (0..<12).map { k in
      Point<PanelPixels>(x: Double(k) * 20_000 + Double.random(in: 0...5, using: &rng), y: k % 2 == 0 ? 0 : 7)
    }
    var queries: [(Double, Double)] = []
    for _ in 0..<300 {
      let x = Double.random(in: -10...230_000, using: &rng)
      queries.append((x, Double.random(in: -2...9, using: &rng)))
    }
    expectExact(polyline, queries: queries, hints: hints(polyline.count - 1, &rng), "wide polyline")
  }

  /// A polyline of fewer than two points has no segment: infinitely far, the hint untouched.
  @Test func noSegmentIsInfinitelyFar() {
    for polyline in [[], [Point<PanelPixels>(x: 3, y: 4)]] {
      var hint = 5
      let index = PolylineIndex(polyline)
      #expect(index.count == 0)
      #expect(index.nearestDistance2(0, 0, hint: &hint) == .infinity)
      #expect(hint == 5)
    }
  }
}
