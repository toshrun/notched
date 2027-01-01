// Exact nearest-segment search over one open polyline, for the model fit's cost (decisions 224.2 and 224.6).
import NotchedCore

/// The segments of one open polyline under three levels of boxes, with a coarse grid over the lowest level. Each box
/// of the lowest level bounds a run of `segmentsPerRun` consecutive segments; each box above bounds `boxesPerBox`
/// consecutive boxes below it. The grid lists in each cell the runs whose box comes within `reach` of it.
///
/// A query returns the least `segmentDistance2` over all segments, the same value a scan of every segment gives, so a
/// sum of these distances is the one `Boundary.nearest` gives bit for bit. Building it is linear in the segments,
/// which makes it cheaper than `Boundary` for a polyline queried once per point of a contour and then dropped.
struct PolylineIndex: Sendable {
  static let segmentsPerRun = 8
  static let boxesPerBox = 8
  /// How far each box reaches past its segments, px. A box is skipped only when the squared gap to it exceeds the
  /// best squared distance found, and this margin is far larger than any rounding in that gap or in
  /// `segmentDistance2`, so no skipped segment can be nearer.
  static let margin = 1e-6
  /// The side of a grid cell, px.
  static let cell = 4.0
  /// How far past its box a run is listed in the grid's cells, px.
  static let reach = 1.0

  /// The polyline's vertices; segment `s` joins vertex `s` to vertex `s + 1`.
  private let xs: [Double]
  private let ys: [Double]
  /// Each level's boxes, lowest first, four numbers each: least x, greatest x, least y, greatest y.
  private let runs: [Double]
  private let groups: [Double]
  private let tops: [Double]
  private let grid: Grid?

  /// The number of segments.
  var count: Int { max(0, xs.count - 1) }

  init<S>(_ polyline: [Point<S>]) {
    let xs = polyline.map(\.x)
    let ys = polyline.map(\.y)
    let n = max(0, polyline.count - 1)
    var runs: [Double] = []
    runs.reserveCapacity(4 * ((n + Self.segmentsPerRun - 1) / Self.segmentsPerRun))
    var s = 0
    while s < n {
      let end = min(n, s + Self.segmentsPerRun)
      var box = (xs[s], xs[s], ys[s], ys[s])
      for v in (s + 1)...end {
        box = (min(box.0, xs[v]), max(box.1, xs[v]), min(box.2, ys[v]), max(box.3, ys[v]))
      }
      Self.append(box, widenedBy: Self.margin, to: &runs)
      s = end
    }
    self.xs = xs
    self.ys = ys
    self.runs = runs
    groups = Self.enclosing(runs)
    tops = Self.enclosing(groups)
    grid = Grid(runs: runs, enclosedBy: Self.enclosing(tops, all: true))
  }

  private static func append(
    _ box: (Double, Double, Double, Double), widenedBy margin: Double = 0, to boxes: inout [Double]
  ) {
    boxes.append(box.0 - margin)
    boxes.append(box.1 + margin)
    boxes.append(box.2 - margin)
    boxes.append(box.3 + margin)
  }

  /// One box per `boxesPerBox` consecutive boxes of `boxes`, bounding them, or one box bounding them `all`.
  private static func enclosing(_ boxes: [Double], all: Bool = false) -> [Double] {
    let m = boxes.count / 4
    let size = all ? max(1, m) : boxesPerBox
    var out: [Double] = []
    out.reserveCapacity(4 * ((m + size - 1) / size))
    var i = 0
    while i < m {
      let end = min(m, i + size)
      var box = (boxes[4 * i], boxes[4 * i + 1], boxes[4 * i + 2], boxes[4 * i + 3])
      for j in (i + 1)..<end {
        box = (
          min(box.0, boxes[4 * j]), max(box.1, boxes[4 * j + 1]), min(box.2, boxes[4 * j + 2]),
          max(box.3, boxes[4 * j + 3])
        )
      }
      append(box, to: &out)
      i = end
    }
    return out
  }

  /// Square cells of side `cell` over the runs' boxes widened by `reach`, each listing the runs whose widened box
  /// meets it.
  ///
  /// A segment nearer a query than `reach` lies in a run whose box, widened by `reach`, holds the query, so that run
  /// is listed in the query's cell. Rounding cannot break this: the boxes are already `margin` wider than their
  /// segments, and each index below is the same monotone expression of a coordinate for queries and boxes alike.
  private struct Grid: Sendable {
    let x: Double
    let y: Double
    let columns: Int
    let rows: Int
    /// The runs of cell i = row × columns + column are `runs[start[i]..<start[i + 1]]`.
    let start: [Int]
    let runs: [Int]

    /// The grid over `boxes`, four numbers each, which `bounds` encloses; nil with no box, or when it would have far
    /// more cells than boxes, as a polyline of a few long segments has.
    init?(runs boxes: [Double], enclosedBy bounds: [Double]) {
      let count = boxes.count / 4
      guard count > 0 else { return nil }
      let reach = PolylineIndex.reach
      x = bounds[0] - reach
      y = bounds[2] - reach
      let width = Self.index(bounds[1] + reach, from: x) + 1
      let height = Self.index(bounds[3] + reach, from: y) + 1
      guard width * height <= Double(64 * count + 4096) else { return nil }
      let (originX, originY, stride) = (x, y, Int(width))
      columns = stride
      rows = Int(height)
      let cells = stride * rows
      /// The columns and rows of the cells box `b` meets, widened by `reach`.
      func span(_ b: Int) -> (ClosedRange<Int>, ClosedRange<Int>) {
        (
          Int(
            Self.index(boxes[4 * b] - reach, from: originX))...Int(Self.index(boxes[4 * b + 1] + reach, from: originX)),
          Int(
            Self.index(boxes[4 * b + 2] - reach, from: originY))...Int(
              Self.index(boxes[4 * b + 3] + reach, from: originY))
        )
      }
      var start = [Int](repeating: 0, count: cells + 1)
      for b in 0..<count {
        let (cs, rs) = span(b)
        for row in rs {
          for column in cs { start[row * stride + column + 1] += 1 }
        }
      }
      for i in 0..<cells { start[i + 1] += start[i] }
      var next = start
      var runs = [Int](repeating: 0, count: start[cells])
      for b in 0..<count {
        let (cs, rs) = span(b)
        for row in rs {
          for column in cs {
            runs[next[row * stride + column]] = b
            next[row * stride + column] += 1
          }
        }
      }
      self.start = start
      self.runs = runs
    }

    /// The column (or row) of coordinate `v` in a grid starting at `origin`, as a whole number.
    @inline(__always) static func index(_ v: Double, from origin: Double) -> Double {
      ((v - origin) / PolylineIndex.cell).rounded(.down)
    }

    /// The runs listed in the cell holding (x, y), or nil outside the grid.
    @inline(__always) func cell(_ px: Double, _ py: Double) -> Range<Int>? {
      let column = Self.index(px, from: x)
      let row = Self.index(py, from: y)
      guard column >= 0, column < Double(columns), row >= 0, row < Double(rows) else { return nil }
      let i = Int(row) * columns + Int(column)
      return start[i]..<start[i + 1]
    }
  }

  /// The least squared distance from (x, y) to any segment, or infinity with no segment.
  ///
  /// The search starts from segment `hint`, clamped to the segments, and leaves in it the nearest segment found.
  /// Passing back the previous answer for the next of a run of nearby queries makes the search faster; the distance
  /// returned does not depend on it.
  ///
  /// When the segment it starts from is within `reach`, only the runs listed in the query's cell can hold a nearer
  /// one; otherwise the search descends the boxes. Either way a run is searched only when its box is no farther than
  /// the best so far.
  func nearestDistance2(_ x: Double, _ y: Double, hint: inout Int) -> Double {
    var segments = 0
    return nearestDistance2(x, y, hint: &hint, segments: &segments)
  }

  /// `nearestDistance2(_:_:hint:)`, adding to `segments` the number of segment distances it computes.
  func nearestDistance2(_ x: Double, _ y: Double, hint: inout Int, segments: inout Int) -> Double {
    let n = count
    guard n > 0 else { return .infinity }
    let segmentsPerRun = Self.segmentsPerRun
    let boxesPerBox = Self.boxesPerBox
    var bestSegment = min(max(hint, 0), n - 1)
    var computed = 0
    let best2 = xs.withUnsafeBufferPointer { xs in
      ys.withUnsafeBufferPointer { ys in
        runs.withUnsafeBufferPointer { runs in
          let h = bestSegment
          var best2 = segmentDistance2(x, y, xs[h], ys[h], xs[h + 1], ys[h + 1]).0
          computed += 1
          /// Whether every point of box `i` of `boxes` is farther than the best so far.
          @inline(__always) func beyond(_ boxes: UnsafeBufferPointer<Double>, _ i: Int) -> Bool {
            let gx = x < boxes[4 * i] ? boxes[4 * i] - x : (x > boxes[4 * i + 1] ? x - boxes[4 * i + 1] : 0)
            let gy = y < boxes[4 * i + 2] ? boxes[4 * i + 2] - y : (y > boxes[4 * i + 3] ? y - boxes[4 * i + 3] : 0)
            return gx * gx + gy * gy > best2
          }
          /// Every segment of run `r`, unless its box is farther than the best so far.
          @inline(__always) func search(run r: Int) {
            guard !beyond(runs, r) else { return }
            let first = r * segmentsPerRun
            let end = min(n, (r + 1) * segmentsPerRun)
            computed += end - first
            for s in first..<end {
              let d2 = segmentDistance2(x, y, xs[s], ys[s], xs[s + 1], ys[s + 1]).0
              if d2 < best2 {
                best2 = d2
                bestSegment = s
              }
            }
          }
          if best2 <= Self.reach * Self.reach, let grid, let listed = grid.cell(x, y) {
            for j in listed { search(run: grid.runs[j]) }
            return best2
          }
          groups.withUnsafeBufferPointer { groups in
            tops.withUnsafeBufferPointer { tops in
              let runCount = runs.count / 4
              let groupCount = groups.count / 4
              for t in 0..<(tops.count / 4) where !beyond(tops, t) {
                for g in (t * boxesPerBox)..<min(groupCount, (t + 1) * boxesPerBox) where !beyond(groups, g) {
                  for r in (g * boxesPerBox)..<min(runCount, (g + 1) * boxesPerBox) { search(run: r) }
                }
              }
            }
          }
          return best2
        }
      }
    }
    hint = bestSegment
    segments += computed
    return best2
  }
}
