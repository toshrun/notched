import Foundation
import NotchedCore
import NotchedTestSupport
import Testing

@testable import NotchedDesign

/// The display outline: normalised to the frame, split by geometry, each piece fitted, from a Mac17,2's path (Apple's
/// element dump, see BezelPathFixture.swift).
@Suite struct ScreenOutlineTests {
  static let frame = BezelPathFixture.frame

  static func read(
    _ elements: [BezelPathElement] = BezelPathFixture.elements, frame: (width: Double, height: Double) = frame
  ) -> Result<ScreenOutline, OutlineFailure> {
    ScreenOutline.read(
      elements: elements, frame: frame, panelScale: BezelPathFixture.panelScale, osBuild: BezelPathFixture.osBuild)
  }

  static func outline() throws -> ScreenOutline { try read().get() }

  /// The elements' points, every control point and end.
  static func map(_ elements: [BezelPathElement], _ f: (BezelPoint) -> BezelPoint) -> [BezelPathElement] {
    elements.map {
      switch $0 {
      case .move(let p): .move(f(p))
      case .line(let p): .line(f(p))
      case .curve(let a, let b, let c): .curve(control1: f(a), control2: f(b), end: f(c))
      case .close: .close
      }
    }
  }

  // MARK: normalisation

  @Test func theFixtureHasTheProsShape() {
    // the dump's 25 elements: a move, 14 cubics, 8 lines, the close, and the move AppKit leaves after it
    let e = BezelPathFixture.elements
    #expect(e.count == 25)
    #expect(e.first == .move(BezelPoint(x: 0.0028, y: 944.9973)))
    #expect(e[e.count - 2] == .close && e.last == .move(BezelPoint(x: 0.0028, y: 944.9973)))
    #expect(e.filter { if case .curve = $0 { true } else { false } }.count == 14)
    #expect(e.filter { if case .line = $0 { true } else { false } }.count == 8)
    let points = e.flatMap { e -> [BezelPoint] in
      switch e {
      case .move(let p), .line(let p): [p]
      case .curve(_, _, let p): [p]
      case .close: []
      }
    }
    // already the frame: 0 to 1512 by 0 to 982, no inset (the cubics' controls overshoot by 0.07 pt, the path does not)
    #expect(abs(points.map(\.x).min()! - 0.0028) < 1e-4)
    #expect(abs(points.map(\.x).max()! - 1511.9971) < 1e-4)
    #expect(abs(points.map(\.y).max()! - 981.9972) < 1e-4)
    #expect(abs(points.map(\.y).min()! - 0) < 1e-4)
  }

  @Test func normalisationTakesScaleAndOffsetFromTheBounds() throws {
    // a Mac17,2's own bounds, as the probe printed them: the frame, scale 1, no inset
    let own = try BezelNormalisation(
      bounds: (9.15066514018757e-18, 1.1368683772161603e-13, 1512.0, 981.9999999999999), frame: (1512, 982))
    #expect(abs(own.scale - 1) < 1e-12)
    let corner = own.apply(BezelPoint(x: 1512, y: 0))
    #expect(abs(corner.x - 1512) < 1e-9 && abs(corner.y - 982) < 1e-9)
    // a path scaled and inset (the 26.5 build's: 1.001428 from the top-left, 0.0761 pt in) maps back to the frame
    let n = try BezelNormalisation(
      bounds: (0.0761, -1.4784, 1514.2343, 981.9239), frame: (1512, 982))
    #expect(abs(n.scaleX - 1.001428) < 1e-5 && abs(n.scaleY - 1.001428) < 1e-5)
    let topLeft = n.apply(BezelPoint(x: 0.0761, y: 981.9239))
    let bottomRight = n.apply(BezelPoint(x: 1514.2343, y: -1.4784))
    #expect(abs(topLeft.x) < 1e-9 && abs(topLeft.y) < 1e-9)
    #expect(abs(bottomRight.x - 1512) < 1e-9 && abs(bottomRight.y - 982) < 1e-9)
    // the real path read as it is: on the panel's edges
    let o = try Self.outline()
    #expect(abs(o.topRight.vertex.x - 3024) < 0.05 && abs(o.bottomRight.vertex.x - 3024) < 0.05)
    #expect(abs(o.bottomRight.vertex.y - 1964) < 0.05)
  }

  /// The real path scaled 1.001428 from its top-left corner with a 0.0761 pt inset, y up: the transform of a build
  /// whose path is not the frame. Read, it gives the same pieces and records the scale it undid.
  static func scaledPath(_ scale: Double = 1.001428, inset: Double = 0.0761) -> [BezelPathElement] {
    map(BezelPathFixture.elements) { BezelPoint(x: inset + scale * $0.x, y: 982 - inset - scale * (982 - $0.y)) }
  }

  @Test func aScaledAndInsetPathReadsAsTheFrameDoes() throws {
    let reference = try Self.outline()
    let scaled = try Self.read(Self.scaledPath()).get()
    #expect(abs(scaled.source.scale - 1.001428) < 1e-4 && abs(reference.source.scale - 1) < 1e-6)
    #expect(abs(scaled.topRight.vertex.x - 3024) < 0.05, "the right edge is not 4.5 px off")
    #expect(abs(scaled.notchLeft - reference.notchLeft) < 0.02 && abs(scaled.notchRight - reference.notchRight) < 0.02)
    for (a, b) in zip(scaled.pieces, reference.pieces) {
      #expect(a.name == b.name)
      #expect(abs(a.shape.radius - b.shape.radius) < 0.05, "\(a.name)")
      #expect(abs(a.maxDeviation - b.maxDeviation) < 0.05, "\(a.name)")
    }
  }

  @Test func unequalAxisScalesAreRefused() throws {
    // 0.0004 apart is accepted, 0.0006 is not
    _ = try BezelNormalisation(bounds: (0, 0, 1512 * 1.0010, 982 * 1.0014), frame: (1512, 982))
    #expect(throws: OutlineFailure.self) {
      _ = try BezelNormalisation(bounds: (0, 0, 1512 * 1.0010, 982 * 1.0016), frame: (1512, 982))
    }
    // a path stretched 0.2% down is refused with the scales named
    let stretched = Self.map(BezelPathFixture.elements) { BezelPoint(x: $0.x, y: $0.y * 1.002 - 1.0) }
    guard case .failure(.unequalScales(let x, let y)) = Self.read(stretched) else {
      Issue.record("a stretched path was read")
      return
    }
    #expect(abs(y - x) > 0.0005)
  }

  @Test func theFrameMustHaveArea() {
    #expect(Self.read(frame: (0, 982)) == .failure(.degenerateFrame))
  }

  // MARK: reading and splitting

  @Test func theOutlineReadsAndRecordsItsSource() throws {
    let o = try Self.outline()
    #expect(o.source.osBuild == "26C62")
    #expect(abs(o.source.scale - 1) < 1e-6)
    #expect(o.source.panelScale == 2)
    #expect(o.pieces.map(\.name) == OutlinePieceName.allCases.sorted { order($0) < order($1) })
  }

  private func order(_ n: OutlinePieceName) -> Int {
    [
      .topLeft: 0, .topRight: 1, .bottomLeft: 2, .bottomRight: 3, .leftShoulder: 4, .rightShoulder: 5,
      .leftLowerCorner: 6, .rightLowerCorner: 7,
    ][n]!
  }

  @Test func theNotchIsWhereThePathPutsItInPanelPixels() throws {
    let o = try Self.outline()
    // 663.50 to 848.50 pt, depth 32.0 pt, at 2x
    #expect(abs(o.notchLeft - 1327.0) < 0.01)
    #expect(abs(o.notchRight - 1697.0) < 0.01)
    #expect(abs(o.notchDepth - 64.0) < 0.01)
    #expect(abs(o.notchWidth - 370.0) < 0.02)
    // the auxiliary areas put the sides at 663.5 and 848.5 pt too: the path agrees with them
    let aux = Rect<PanelPixels>(x: 1327, y: 0, width: 370, height: 64)
    let offset = o.notchOffset(from: aux)
    #expect(abs(offset.left) < 0.02 && abs(offset.right) < 0.02)
    // and a rectangle 1 pt off is read as 2 px off, so the zero above is a measurement
    let shifted = o.notchOffset(from: Rect<PanelPixels>(x: 1329, y: 0, width: 370, height: 64))
    #expect(abs(shifted.left - -2) < 0.02 && abs(shifted.right - -2) < 0.02)
  }

  @Test func eachPieceIsNamedByWhereItLies() throws {
    let o = try Self.outline()
    #expect(o.topLeft.vertex.x < 0.5 && o.topLeft.vertex.y < 0.5)
    #expect(abs(o.topRight.vertex.x - 3024) < 0.5 && o.topRight.vertex.y < 0.5)
    #expect(abs(o.leftShoulder.vertex.x - 1327) < 0.05 && abs(o.leftShoulder.vertex.y) < 0.05)
    #expect(abs(o.rightShoulder.vertex.x - 1697) < 0.05 && abs(o.rightShoulder.vertex.y) < 0.05)
    #expect(abs(o.leftLowerCorner.vertex.x - 1327) < 0.05 && abs(o.leftLowerCorner.vertex.y - 64) < 0.05)
    #expect(abs(o.rightLowerCorner.vertex.x - 1697) < 0.05 && abs(o.rightLowerCorner.vertex.y - 64) < 0.05)
    #expect(o.bottomLeft.shape == .square && o.bottomRight.shape == .square)
    #expect(o.bottomLeft.extent == 0 && o.bottomLeft.maxDeviation == 0)
    #expect(abs(o.bottomRight.vertex.x - 3024) < 0.5 && abs(o.bottomRight.vertex.y - 1964) < 0.5)
  }

  /// Where the path starts, and which way it runs, change no piece: the split reads geometry, not element order.
  @Test func theSplitDoesNotDependOnWhereThePathStarts() throws {
    let reference = try Self.outline()
    let e = BezelPathFixture.elements
    var tried = 0
    // rewrite the closed path to start at the end of each of its straight runs in turn
    for start in 1..<(e.count - 2) {
      guard case .line = e[start] else { continue }
      tried += 1
      let rotated = Self.rotated(e, startingAfterElement: start)
      let o = try Self.read(rotated).get()
      #expect(o.pieces.map(\.name) == reference.pieces.map(\.name), "start \(start)")
      for (a, b) in zip(o.pieces, reference.pieces) {
        #expect(abs(a.shape.radius - b.shape.radius) < 0.01, "start \(start): \(a.name)")
        #expect(abs(a.maxDeviation - b.maxDeviation) < 0.005, "start \(start): \(a.name)")
        #expect(abs(a.vertex.x - b.vertex.x) < 0.001 && abs(a.vertex.y - b.vertex.y) < 0.001)
      }
    }
    #expect(tried == 8)
  }

  /// The closed path re-written to begin at the end of element `index`, without the move AppKit leaves after the close.
  static func rotated(_ e: [BezelPathElement], startingAfterElement index: Int) -> [BezelPathElement] {
    guard case .move(let first) = e[0], let close = e.firstIndex(of: .close) else { return e }
    var current = first
    var segments: [(BezelPathElement, BezelPoint)] = []  // each drawing element and the point it starts at
    for el in e[1..<close] {
      switch el {
      case .line(let p), .curve(_, _, let p):
        segments.append((el, current))
        current = p
      case .move, .close: break
      }
    }
    // an explicit close draws a straight run back to the start, unless the last line already got there
    if abs(current.x - first.x) > 1e-9 || abs(current.y - first.y) > 1e-9 {
      segments.append((.line(first), current))
    }
    // the segment that ends element `index` is the one at index - 1 (the move is not a segment)
    let at = index - 1
    let ordered = Array(segments[(at + 1)...] + segments[...at])
    guard let begin = ordered.first?.1 else { return e }
    return [.move(begin)] + ordered.map(\.0) + [.close]
  }

  /// The curves of the dump in order: the top left corner 0...3, the left shoulder 4, the left lower corner 5...6, the
  /// right lower corner 7...8, the right shoulder 9, the top right corner 10...13.
  static func curveIndices(_ e: [BezelPathElement]) -> [Int] {
    e.indices.filter { if case .curve = e[$0] { true } else { false } }
  }

  /// The curves `range` (by order among the curves) replaced by one straight line from where they began to where
  /// they ended.
  static func chamfered(_ range: ClosedRange<Int>) -> [BezelPathElement]? {
    var e = BezelPathFixture.elements
    let curves = curveIndices(e)
    guard case .curve(_, _, let end) = e[curves[range.upperBound]] else { return nil }
    e.removeSubrange(curves[range.lowerBound]...curves[range.upperBound])
    e.insert(.line(end), at: curves[range.lowerBound])
    return e
  }

  @Test func theLastPieceIsMissingWhenACornerIsCutOffWithAStraightLine() throws {
    // the top right corner's four cubics are replaced by a chamfer from its two ends: no curve, and no vertex at
    // the panel corner
    let e = try #require(Self.chamfered(10...13))
    #expect(Self.read(e) == .failure(.missingPiece("top right corner")))
  }

  @Test func aNotchPieceMissingIsNamed() throws {
    // the left shoulder's cubic becomes a straight line
    let e = try #require(Self.chamfered(4...4))
    #expect(Self.read(e) == .failure(.missingPiece("left shoulder")))
    // so does the right lower corner's pair
    let lower = try #require(Self.chamfered(7...8))
    #expect(Self.read(lower) == .failure(.missingPiece("right lower notch corner")))
  }

  @Test func aPathThatIsNotOneClosedOutlineIsRefused() {
    let e = BezelPathFixture.elements
    let start = BezelPoint(x: 0.0028, y: 944.9973)
    #expect(Self.read(Array(e.dropLast(2))) == .failure(.notClosed))  // never closed
    #expect(Self.read([.move(BezelPoint(x: 0, y: 0)), .close]) == .failure(.notClosed))
    #expect(Self.read([]) == .failure(.notClosed))
    #expect(Self.read(e + [.move(BezelPoint(x: 1, y: 1)), .close]) == .failure(.notClosed))
    // AppKit leaves a move to the start after a close, as the dump has it: that is not a second subpath, and the path
    // reads with it and without it
    #expect(e.last == .move(start))
    #expect(throws: Never.self) { _ = try Self.read(e).get() }
    #expect(throws: Never.self) { _ = try Self.read(Array(e.dropLast())).get() }
    #expect(Self.read(e + [.move(BezelPoint(x: 1, y: 1)), .line(BezelPoint(x: 5, y: 5))]) == .failure(.notClosed))
  }

  // MARK: fits

  /// Each piece of the real path, fitted by this repository's own code, as BezelPathFixture records it, within 0.05.
  @Test func eachPieceFitsAsTheFixtureRecordsWithin005() throws {
    let o = try Self.outline()
    let rows: [(OutlinePiece, BezelPathFixture.Row)] = [
      (o.topLeft, BezelPathFixture.corner), (o.topRight, BezelPathFixture.corner),
      (o.leftLowerCorner, BezelPathFixture.lowerCorner), (o.rightLowerCorner, BezelPathFixture.lowerCorner),
      (o.leftShoulder, BezelPathFixture.shoulder), (o.rightShoulder, BezelPathFixture.shoulder),
    ]
    for (piece, row) in rows {
      guard case .superellipse(let r, let n) = piece.shape else {
        Issue.record("\(piece.name): \(piece.shape)")
        continue
      }
      #expect(abs(r - row.radius) < 0.05, "\(piece.name) R \(r)")
      #expect(abs(n - row.exponent) < 0.05, "\(piece.name) n \(n)")
      #expect(abs(piece.maxDeviation - row.deviation) < 0.05, "\(piece.name) deviation \(piece.maxDeviation)")
      #expect(abs(piece.extent - row.extent) < 0.05, "\(piece.name) extent \(piece.extent)")
      #expect(abs(piece.circleRadius - row.circleRadius) < 0.05, "\(piece.name) circle \(piece.circleRadius)")
      #expect(abs(piece.circleDeviation - row.circleDeviation) < 0.05, "\(piece.name) circle dev")
      #expect(piece.circleDeviation > 2 * piece.maxDeviation, "\(piece.name): the exponent must buy something")
    }
  }

  /// The numbers above agree in order of magnitude with issue #109's table (screen corners n 4, R 71; lower corners
  /// n 3, R 29.5; shoulders n 3, R 14): that table came from build 25F80, this path from 26C62, so no tighter.
  @Test func theFitsAreOfTheIssuesOrderOfMagnitude() throws {
    let o = try Self.outline()
    func params(_ p: OutlinePiece) -> (r: Double, n: Double) {
      guard case .superellipse(let r, let n) = p.shape else { return (0, 0) }
      return (r, n)
    }
    for p in [o.topLeft, o.topRight] {
      #expect((60...80).contains(params(p).r) && (3.5...4.5).contains(params(p).n), "\(p.name)")
      #expect((70...78).contains(p.extent) && p.maxDeviation < 0.3 && (0.6...1.0).contains(p.circleDeviation))
    }
    for p in [o.leftLowerCorner, o.rightLowerCorner] {
      #expect((18...35).contains(params(p).r) && (2...4).contains(params(p).n), "\(p.name)")
      #expect((26...31).contains(p.extent) && p.maxDeviation < 0.15, "\(p.name)")
    }
    for p in [o.leftShoulder, o.rightShoulder] {
      #expect((10...20).contains(params(p).r) && (2...4.5).contains(params(p).n), "\(p.name)")
      #expect((12...15).contains(p.extent) && p.maxDeviation < 0.1, "\(p.name)")
    }
  }

  @Test func theTwoSidesOfTheNotchFitAlike() throws {
    let o = try Self.outline()
    #expect(abs(o.leftLowerCorner.shape.radius - o.rightLowerCorner.shape.radius) < 0.02)
    #expect(abs(o.leftShoulder.shape.radius - o.rightShoulder.shape.radius) < 0.02)
    // the dump rounds each point to 0.0001 and its top corners differ by 0.04 px in R: held to the 0.05 of the fits
    #expect(abs(o.topLeft.shape.radius - o.topRight.shape.radius) < 0.05)
  }

  /// A circle is stored as a circle, and a superellipse that gains under 0.01 px over it is not stored as one.
  @Test func aCircularPieceIsStoredCircular() throws {
    let circle = SynthParams(radius: 40, exponent: 2, amplitude: 0)
    let e = synthElements(
      corner: circle, lower: SynthParams(radius: 20, exponent: 2, amplitude: 0),
      shoulder: SynthParams(radius: 10, exponent: 2, amplitude: 0), extents: (38, 19, 9.5))
    let o = try Self.read(e).get()
    for piece in o.pieces where piece.shape != .square {
      guard case .circular(let r) = piece.shape else {
        Issue.record("\(piece.name): \(piece.shape)")
        continue
      }
      let drawn: Double =
        [.topLeft, .topRight].contains(piece.name)
        ? 40 : ([.leftShoulder, .rightShoulder].contains(piece.name) ? 10 : 20)
      #expect(abs(r - drawn) < 0.3, "\(piece.name): radius \(r), drawn \(drawn)")
      #expect(piece.maxDeviation < 0.05, "\(piece.name): \(piece.maxDeviation)")
    }
  }

  @Test func aSquarerPieceKeepsItsExponent() throws {
    let square = SynthParams(radius: 50, exponent: 5, amplitude: 0)
    let e = synthElements(
      corner: square, lower: SynthParams(radius: 25, exponent: 5, amplitude: 0),
      shoulder: SynthParams(radius: 12, exponent: 5, amplitude: 0), extents: (46, 23, 11))
    let o = try Self.read(e).get()
    guard case .superellipse(let r, let n) = o.topLeft.shape else {
      Issue.record("\(o.topLeft.shape)")
      return
    }
    #expect(n > 4.5 && n <= 8 && r > 40)
  }

  /// The sides count: with one extent of each adjacent run left out of the samples, a curve that leaves a run early
  /// fits as well as one that does not, and the fit moves.
  @Test func theFitIsHeldToTheAdjacentRuns() throws {
    let o = try Self.outline()
    guard case .superellipse(let r, _) = o.topLeft.shape else {
      Issue.record("\(o.topLeft.shape)")
      return
    }
    #expect(r < o.topLeft.extent, "the superellipse leaves the runs inside the piece's own extent")
  }

  // MARK: the notch contour

  /// The notch as the path draws it: every vertex off the top edge on Apple's path, clockwise, spaced as a profile's
  /// contour, and as deep and as wide as the pieces say.
  @Test func theNotchContourFollowsThePath() throws {
    let o = try Self.outline()
    let c = o.notchContour
    #expect(c.count > 1000)
    for p in c where p.y > 0.25 {
      let d = BezelPathFixture.distanceToPath(x: p.x / 2, y: p.y / 2)
      #expect(d < 0.01, "(\(p.x), \(p.y)) px is \(d) pt off the path")
    }
    let pairs = zip(c, c.dropFirst() + c.prefix(1))
    #expect(pairs.allSatisfy { a, b in hypot(b.x - a.x, b.y - a.y) <= 0.25 + 1e-9 })
    #expect(pairs.reduce(0.0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y } > 0, "clockwise in y down")
    #expect(abs((c.map(\.y).max() ?? 0) - o.notchDepth) < 0.01)
    #expect(c.allSatisfy { $0.y >= -1e-9 })
    // the top edge's run spans the notch and most of both shoulders, which stay within 0.25 px of the edge for a few
    // px inside their fitted extent
    let top = c.filter { $0.y == 0 }.map(\.x)
    let left = o.notchLeft - o.leftShoulder.extent
    let right = o.notchRight + o.rightShoulder.extent
    #expect((left...left + 8).contains(top.min() ?? 0))
    #expect((right - 8...right).contains(top.max() ?? 0))
  }

  /// An outline whose top edge has no opening has no notch to give.
  @Test func anOutlineWithoutANotchHasNoNotchContour() {
    let w = 3024.0
    let h = 1964.0
    func v(_ x: Double, _ y: Double) -> ScreenOutline.Vec { ScreenOutline.Vec(x: x, y: y) }
    let runs = [
      ScreenOutline.Run(isCurve: false, points: [v(0, 0), v(w, 0)]),
      ScreenOutline.Run(isCurve: false, points: [v(w, 0), v(w, h)]),
      ScreenOutline.Run(isCurve: false, points: [v(w, h), v(0, h)]),
      ScreenOutline.Run(isCurve: false, points: [v(0, h), v(0, 0)]),
    ]
    #expect(throws: OutlineFailure.missingPiece("notch")) { try ScreenOutline.notchContour(of: runs, panelWidth: w) }
  }
}
