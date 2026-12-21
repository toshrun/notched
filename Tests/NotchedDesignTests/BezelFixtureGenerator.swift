// Writes BezelPathFixture.swift: the display outline of a 14-inch MacBook Pro as `NSScreen.bezelPath` reports it, SYNTHESIZED
// from the table in issue #109, not Apple's path. `scripts/fixtures/synth-bezel-path.sh` runs it; it never runs in
// the test suite (it needs NOTCHED_BEZEL_FIXTURE, the file to write).
//
// The construction, in panel px (3024 x 1964, y down): two rounded top corners, the notch (a shoulder, a side and a
// lower corner each side) and square bottom corners. Each curved piece is a superellipse arc moved along its normal by
// a * sin(4t) sin(2t)^2, so a superellipse refits it with a small residual, drawn as cubic Béziers through exact points with
// exact tangents. The generator moves R, n and a until the pipeline's own fit of each piece gives the issue's R, n and
// largest deviation, then writes the path scaled 1.001428 from its top-left corner with a 0.0761 pt inset in AppKit's
// coordinates (y up, points), as the Pro's path comes.
import Foundation
import NotchedDesign
import Testing

private struct Target {
  public var radius: Double
  public var exponent: Double
  public var deviation: Double
  public var extent: Double
}

private let cornerTarget = Target(radius: 71.3, exponent: 4, deviation: 0.25, extent: 74.0)
private let lowerTarget = Target(radius: 29.5, exponent: 3, deviation: 0.11, extent: 28.9)
private let shoulderTarget = Target(radius: 14.0, exponent: 3, deviation: 0.06, extent: 13.6)

private func read(_ e: [BezelPathElement]) -> Result<ScreenOutline, OutlineFailure> {
  ScreenOutline.read(elements: e, frame: (1512, 982), panelScale: 2, osBuild: "25F80")
}

private func fitted(_ piece: OutlinePiece) -> (radius: Double, exponent: Double) {
  switch piece.shape {
  case .square: (0, 0)
  case .circular(let r): (r, 2)
  case .superellipse(let r, let n): (r, n)
  }
}

private func swiftLiteral(_ e: BezelPathElement) -> String {
  func p(_ b: BezelPoint) -> String { "BezelPoint(x: \(b.x), y: \(b.y))" }
  switch e {
  case .move(let a): return ".move(\(p(a)))"
  case .line(let a): return ".line(\(p(a)))"
  case .curve(let c1, let c2, let end): return ".curve(control1: \(p(c1)), control2: \(p(c2)), end: \(p(end)))"
  case .close: return ".close"
  }
}

@Suite struct BezelFixtureGenerator {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["NOTCHED_BEZEL_FIXTURE"] != nil))
  func writeFixture() throws {
    let path = try #require(ProcessInfo.processInfo.environment["NOTCHED_BEZEL_FIXTURE"])
    var corner = SynthParams(
      radius: cornerTarget.radius, exponent: cornerTarget.exponent, amplitude: 2 * cornerTarget.deviation)
    var lower = SynthParams(
      radius: lowerTarget.radius, exponent: lowerTarget.exponent, amplitude: 2 * lowerTarget.deviation)
    var shoulder = SynthParams(
      radius: shoulderTarget.radius, exponent: shoulderTarget.exponent, amplitude: 2 * shoulderTarget.deviation)
    let extents = (cornerTarget.extent, lowerTarget.extent, shoulderTarget.extent)
    let targets = [cornerTarget, lowerTarget, shoulderTarget]

    /// What the pipeline fits on each kind of piece: (R, n, deviation).
    func measure(_ c: SynthParams, _ l: SynthParams, _ s: SynthParams) -> [[Double]]? {
      guard case .success(let o) = read(synthElements(corner: c, lower: l, shoulder: s, extents: extents)) else {
        return nil
      }
      return [o.topLeft, o.leftLowerCorner, o.leftShoulder].map {
        let f = fitted($0)
        return [f.radius, f.exponent, $0.maxDeviation]
      }
    }
    func residual(_ m: [[Double]]) -> [[Double]] {
      zip(m, targets).map { [$0[0] - $1.radius, $0[1] - $1.exponent, $0[2] - $1.deviation] }
    }
    func vector(_ p: SynthParams) -> [Double] { [p.radius, p.exponent, p.amplitude] }
    func params(_ v: [Double]) -> SynthParams { SynthParams(radius: v[0], exponent: v[1], amplitude: v[2]) }

    var log = ""
    var converged = false
    var current = [corner, lower, shoulder]
    for iteration in 0..<25 {
      guard let m = measure(current[0], current[1], current[2]) else {
        Issue.record("the outline did not read at iteration \(iteration): \(current)")
        return
      }
      let f = residual(m)
      let size = f.map { $0.map(abs).max()! }
      log += "\(iteration): residual \(size.map { String(format: "%.4f", $0) }) \(current)\n"
      if size.allSatisfy({ $0 < 0.004 }) {
        converged = true
        break
      }
      // finite-difference Jacobian of (R, n, deviation) against (R0, n0, amplitude), the three pieces together
      var jacobian = [[[Double]]](repeating: [[0, 0, 0], [0, 0, 0], [0, 0, 0]], count: 3)
      let steps = [0.05, 0.02, 0.02]
      for k in 0..<3 {
        var bumped = current.map(vector)
        for piece in 0..<3 { bumped[piece][k] += steps[k] }
        guard let mb = measure(params(bumped[0]), params(bumped[1]), params(bumped[2])) else {
          print(log)
          Issue.record("a bumped outline did not read")
          return
        }
        let fb = residual(mb)
        for piece in 0..<3 {
          for row in 0..<3 { jacobian[piece][row][k] = (fb[piece][row] - f[piece][row]) / steps[k] }
        }
      }
      for piece in 0..<3 {
        guard let delta = solve(jacobian[piece], f[piece]) else {
          print(log)
          Issue.record("the Jacobian of piece \(piece) is singular: \(jacobian[piece])")
          return
        }
        var v = vector(current[piece])
        // a step is clipped, so a nearly singular Jacobian cannot throw the piece far from where it is
        let limits = [1.0, 0.1, 0.05]
        for k in 0..<3 { v[k] -= min(max(delta[k] * 0.7, -limits[k]), limits[k]) }
        v[2] = max(v[2], 0.001)
        current[piece] = params(v)
      }
    }
    print(log)
    #expect(converged, "the fit did not settle on the table's values")
    (corner, lower, shoulder) = (current[0], current[1], current[2])
    let e = synthElements(corner: corner, lower: lower, shoulder: shoulder, extents: extents)
    let outline = try read(e).get()
    var text = """
      // SYNTHESIZED from the table in issue #109, not Apple's path. The Pro's real path is 25 elements of this shape
      // (four cubics a screen corner, two a notch piece); the issue gives its fitted numbers, not its bytes, and this
      // one draws each piece with more cubics so that its fit is not moved by the cubics' own error. Generated by scripts/fixtures/synth-bezel-path.sh;
      // replace it with the element dump of corner-probe.swift on a Mac17,2 and the tests stay as they are.
      //
      // The superellipse columns are tuned to the table (R, n and the largest deviation within 0.004). The circle
      // columns are not tuned: the pipeline's circle fit on this path gives \(f1(outline.topLeft.circleRadius)) px with \(f2(outline.topLeft.circleDeviation)) for the screen corners
      // (table 40.6, 0.83), \(f1(outline.leftLowerCorner.circleRadius)) with \(f2(outline.leftLowerCorner.circleDeviation)) for the lower corners (21.4, 0.35), and \(f1(outline.leftShoulder.circleRadius)) with \(f2(outline.leftShoulder.circleDeviation)) for the shoulders (10.0,
      // 0.24). The tests hold the circle columns to a looser tolerance than the superellipse's.
      import NotchedDesign

      /// A 14-inch MacBook Pro's display outline as `NSScreen.bezelPath` reports it: 1512 x 982 pt at 2x (panel
      /// 3024 x 1964), the path scaled 1.001428 from its top-left corner with a 0.0761 pt inset, y up.
      public enum BezelPathFixture {
        public static let frame = (width: 1512.0, height: 982.0)
        public static let panelScale = 2.0
        public static let osBuild = "25F80"

        /// What the table in the issue gives for each piece, panel px.
        public struct Row: Sendable {
          public var radius: Double
          public var exponent: Double
          public var deviation: Double
          public var extent: Double
          public var circleRadius: Double
          public var circleDeviation: Double
        }
        public static let corner = Row(radius: 71.3, exponent: 4, deviation: 0.25, extent: 74.0, circleRadius: 40.6, circleDeviation: 0.83)
        public static let lowerCorner = Row(radius: 29.5, exponent: 3, deviation: 0.11, extent: 28.9, circleRadius: 21.4, circleDeviation: 0.35)
        public static let shoulder = Row(radius: 14.0, exponent: 3, deviation: 0.06, extent: 13.6, circleRadius: 10.0, circleDeviation: 0.24)

        public static let elements: [BezelPathElement] = [

      """
    for el in e { text += "    \(swiftLiteral(el)),\n" }
    text += "  ]\n}\n"
    try text.write(toFile: path, atomically: true, encoding: .utf8)
  }
}

private func f1(_ v: Double) -> String { String(format: "%.1f", v) }
private func f2(_ v: Double) -> String { String(format: "%.2f", v) }

/// `a x = b` for a 3 x 3 matrix, by elimination with pivoting; nil when singular.
private func solve(_ a: [[Double]], _ b: [Double]) -> [Double]? {
  var m = zip(a, b).map { $0 + [$1] }
  for c in 0..<3 {
    let pivot = (c..<3).max { abs(m[$0][c]) < abs(m[$1][c]) }!
    guard abs(m[pivot][c]) > 1e-12 else { return nil }
    m.swapAt(c, pivot)
    for r in 0..<3 where r != c {
      let factor = m[r][c] / m[c][c]
      for k in c..<4 { m[r][k] -= factor * m[c][k] }
    }
  }
  return (0..<3).map { m[$0][3] / m[$0][$0] }
}
