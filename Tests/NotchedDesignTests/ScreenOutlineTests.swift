import Foundation
import NotchedCore
import NotchedDesign
import NotchedTestSupport
import Testing

/// The display outline: normalised to the frame, split by geometry, each piece fitted, from the Pro's path (synthesized
/// from issue #109's table; see BezelPathFixture.swift).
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
    // a move, the closing line's two others, and a close, with a line between neighbouring pieces
    #expect(BezelPathFixture.elements.count == 49)
    let points = BezelPathFixture.elements.flatMap { e -> [BezelPoint] in
      switch e {
      case .move(let p), .line(let p): [p]
      case .curve(_, _, let p): [p]
      case .close: []
      }
    }
    #expect(abs(points.map(\.x).min()! - 0.0761) < 1e-4)
    #expect(abs(points.map(\.x).max()! - 1514.2343) < 2e-3)
    #expect(abs(points.map(\.y).max()! - 981.9239) < 1e-4)
    #expect(abs(points.map(\.y).min()! - -1.4784) < 2e-3)
  }

  @Test func normalisationTakesScaleAndOffsetFromTheBounds() throws {
    let n = try BezelNormalisation(
      bounds: (0.0761, -1.4784, 1514.2343, 981.9239), frame: (1512, 982))
    #expect(abs(n.scaleX - 1.001428) < 1e-5 && abs(n.scaleY - 1.001428) < 1e-5)
    let topLeft = n.apply(BezelPoint(x: 0.0761, y: 981.9239))
    let bottomRight = n.apply(BezelPoint(x: 1514.2343, y: -1.4784))
    #expect(abs(topLeft.x) < 1e-9 && abs(topLeft.y) < 1e-9)
    #expect(abs(bottomRight.x - 1512) < 1e-9 && abs(bottomRight.y - 982) < 1e-9)
    // raw, the right edge is 2.2 pt, 4.5 px, off: the outline read from the path has it on the panel's edge
    let o = try Self.outline()
    #expect(abs(o.topRight.vertex.x - 3024) < 0.05 && abs(o.bottomRight.vertex.x - 3024) < 0.05)
    #expect(abs(o.bottomRight.vertex.y - 1964) < 0.05)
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
    #expect(o.source.osBuild == "25F80")
    #expect(abs(o.source.scale - 1.001428) < 1e-4)
    #expect(o.source.panelScale == 2)
    #expect(o.pieces.map(\.name) == OutlinePieceName.allCases.sorted { order($0) < order($1) })
  }

  private func order(_ n: OutlinePieceName) -> Int {
    [
      .topLeft: 0, .topRight: 1, .bottomLeft: 2, .bottomRight: 3, .leftShoulder: 4, .rightShoulder: 5,
      .leftLowerCorner: 6, .rightLowerCorner: 7,
    ][n]!
  }

  @Test func theNotchIsWhereTheTableSaysInPanelPixels() throws {
    let o = try Self.outline()
    // 663.50 to 848.50 pt, depth 32.04 pt, at 2x
    #expect(abs(o.notchLeft - 1327.0) < 0.01)
    #expect(abs(o.notchRight - 1697.0) < 0.01)
    #expect(abs(o.notchDepth - 64.08) < 0.01)
    #expect(abs(o.notchWidth - 370.0) < 0.02)
    // the auxiliary areas put the sides at 665 and 850 pt: the path is 1.5 pt left of them
    let aux = Rect<PanelPixels>(x: 1330, y: 0, width: 370, height: 64.08)
    let offset = o.notchOffset(from: aux)
    #expect(abs(offset.left - -3.0) < 0.02 && abs(offset.right - -3.0) < 0.02)
  }

  @Test func eachPieceIsNamedByWhereItLies() throws {
    let o = try Self.outline()
    #expect(o.topLeft.vertex.x < 0.5 && o.topLeft.vertex.y < 0.5)
    #expect(abs(o.topRight.vertex.x - 3024) < 0.5 && o.topRight.vertex.y < 0.5)
    #expect(abs(o.leftShoulder.vertex.x - 1327) < 0.05 && abs(o.leftShoulder.vertex.y) < 0.05)
    #expect(abs(o.rightShoulder.vertex.x - 1697) < 0.05 && abs(o.rightShoulder.vertex.y) < 0.05)
    #expect(abs(o.leftLowerCorner.vertex.x - 1327) < 0.05 && abs(o.leftLowerCorner.vertex.y - 64.08) < 0.05)
    #expect(abs(o.rightLowerCorner.vertex.x - 1697) < 0.05 && abs(o.rightLowerCorner.vertex.y - 64.08) < 0.05)
    #expect(o.bottomLeft.shape == .square && o.bottomRight.shape == .square)
    #expect(o.bottomLeft.extent == 0 && o.bottomLeft.maxDeviation == 0)
    #expect(abs(o.bottomRight.vertex.x - 3024) < 0.5 && abs(o.bottomRight.vertex.y - 1964) < 0.5)
  }

  /// Where the path starts, and which way it runs, change no piece: the split reads geometry, not element order.
  @Test func theSplitDoesNotDependOnWhereThePathStarts() throws {
    let reference = try Self.outline()
    let e = BezelPathFixture.elements
    // rewrite the closed path to start at the end of each of its straight runs in turn
    for start in 1..<(e.count - 1) {
      guard case .line = e[start] else { continue }
      let rotated = Self.rotated(e, startingAfterElement: start)
      let o = try Self.read(rotated).get()
      #expect(o.pieces.map(\.name) == reference.pieces.map(\.name), "start \(start)")
      for (a, b) in zip(o.pieces, reference.pieces) {
        #expect(abs(a.shape.radius - b.shape.radius) < 0.01, "start \(start): \(a.name)")
        #expect(abs(a.maxDeviation - b.maxDeviation) < 0.005, "start \(start): \(a.name)")
        #expect(abs(a.vertex.x - b.vertex.x) < 0.001 && abs(a.vertex.y - b.vertex.y) < 0.001)
      }
    }
  }

  /// The closed path re-written to begin at the end of element `index`.
  static func rotated(_ e: [BezelPathElement], startingAfterElement index: Int) -> [BezelPathElement] {
    var end: [BezelPoint] = []
    var current = BezelPoint(x: 0, y: 0)
    var segments: [(BezelPathElement, BezelPoint)] = []  // each drawing element and the point it starts at
    for el in e {
      switch el {
      case .move(let p): current = p
      case .line(let p):
        segments.append((el, current))
        current = p
      case .curve(_, _, let p):
        segments.append((el, current))
        current = p
      case .close: break
      }
      end.append(current)
    }
    guard case .move(let first) = e[0] else { return e }
    // the closing edge: the explicit close draws a straight run back to the start
    segments.append((.line(first), current))
    // segment k ends where element k+1 ended; find the segment that element `index` is
    let drawingBefore = e[..<index].filter { if case .move = $0 { false } else { true } }.count
    let at = drawingBefore
    let ordered = Array(segments[(at + 1)...] + segments[...at])
    guard let begin = ordered.first?.1 else { return e }
    var out: [BezelPathElement] = [.move(begin)]
    for (el, _) in ordered { out.append(el) }
    out.append(.close)
    return out
  }

  @Test func theLastPieceIsMissingWhenACornerIsCutOffWithAStraightLine() throws {
    // the top right corner's four cubics are replaced by a chamfer from its two ends: no curve, and no vertex at
    // the panel corner
    var e = BezelPathFixture.elements
    let curves = e.indices.filter { if case .curve = e[$0] { true } else { false } }
    let topRight = Array(curves.suffix(8))
    guard case .curve(_, _, let end) = e[topRight.last!] else {
      Issue.record("the top right corner does not end in a curve")
      return
    }
    e.removeSubrange(topRight.first!...topRight.last!)
    e.insert(.line(end), at: topRight.first!)
    #expect(Self.read(e) == .failure(.missingPiece("top right corner")))
  }

  @Test func aNotchPieceMissingIsNamed() throws {
    // the left shoulder's two cubics become a straight line
    var e = BezelPathFixture.elements
    let curves = e.indices.filter { if case .curve = e[$0] { true } else { false } }
    let shoulder = Array(curves[8..<14])
    guard case .curve(_, _, let end) = e[shoulder.last!] else {
      Issue.record("the left shoulder does not end in a curve")
      return
    }
    e.removeSubrange(shoulder.first!...shoulder.last!)
    e.insert(.line(end), at: shoulder.first!)
    #expect(Self.read(e) == .failure(.missingPiece("left shoulder")))
  }

  @Test func aPathThatIsNotOneClosedOutlineIsRefused() {
    let e = BezelPathFixture.elements
    #expect(Self.read(Array(e.dropLast())) == .failure(.notClosed))  // never closed
    #expect(Self.read([.move(BezelPoint(x: 0, y: 0)), .close]) == .failure(.notClosed))
    #expect(Self.read([]) == .failure(.notClosed))
    #expect(Self.read(e + [.move(BezelPoint(x: 1, y: 1)), .close]) == .failure(.notClosed))
    // AppKit leaves a move to the start after a close: that is not a second subpath
    #expect(throws: Never.self) { _ = try Self.read(e + [.move(BezelPoint(x: 0.0761, y: 944.8711))]).get() }
    #expect(Self.read(e + [.move(BezelPoint(x: 1, y: 1)), .line(BezelPoint(x: 5, y: 5))]) == .failure(.notClosed))
  }

  // MARK: fits

  @Test func eachPieceFitsAsTheTableSaysWithin005() throws {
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
      #expect(abs(piece.extent - row.extent) < 0.1, "\(piece.name) extent \(piece.extent)")
      // the circle column: R and the deviation within the looser tolerance the fixture's header states
      #expect(abs(piece.circleRadius - row.circleRadius) < 0.5, "\(piece.name) circle \(piece.circleRadius)")
      #expect(abs(piece.circleDeviation - row.circleDeviation) < 0.3, "\(piece.name) circle dev")
      #expect(piece.circleDeviation > 2 * piece.maxDeviation, "\(piece.name): the exponent must buy something")
    }
  }

  @Test func theTwoSidesOfTheNotchFitAlike() throws {
    let o = try Self.outline()
    #expect(abs(o.leftLowerCorner.shape.radius - o.rightLowerCorner.shape.radius) < 0.02)
    #expect(abs(o.leftShoulder.shape.radius - o.rightShoulder.shape.radius) < 0.02)
    #expect(abs(o.topLeft.shape.radius - o.topRight.shape.radius) < 0.02)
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
}
