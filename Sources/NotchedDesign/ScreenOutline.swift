// ScreenOutline: the display outline macOS reports as `NSScreen.bezelPath`, normalised to the display's frame, split by
// geometry into the screen's corners and the notch's shoulders and lower corners, and each piece fitted as a circle or a
// superellipse. Portable: the element list comes from NotchedMac's reader, and everything here is arithmetic on it.
//
// What the path is: what macOS reports (Apple's mask artwork), not an observation of the glass. Nothing here raises a
// profile's trust; see docs/decisions/0001-path-derived-corner-trust.md.
import Foundation
import NotchedCore

/// A point of the raw path: points, origin bottom-left of the display, y up, as AppKit gives them.
public struct BezelPoint: Equatable, Sendable {
  public var x: Double
  public var y: Double
  public init(x: Double, y: Double) {
    self.x = x
    self.y = y
  }
}

/// One element of the raw path, as `NSBezierPath.element(at:associatedPoints:)` reports it.
public enum BezelPathElement: Equatable, Sendable {
  case move(BezelPoint)
  case line(BezelPoint)
  case curve(control1: BezelPoint, control2: BezelPoint, end: BezelPoint)
  case close
}

/// Why no outline could be read. Every case falls back to the start values NotchFit has always had.
public enum OutlineFailure: Error, Equatable, Sendable, CustomStringConvertible {
  /// The screen has no `bezelPath`: the selector is absent or answers nothing.
  case noPath
  /// `bezelPath` answers something that is not an `NSBezierPath`.
  case notBezierPath
  /// The path's bounds are not the frame scaled alike on both axes.
  case unequalScales(x: Double, y: Double)
  /// The path is not one closed subpath, or has too few elements to be an outline.
  case notClosed
  /// The frame has no area, or the path has none.
  case degenerateFrame
  /// A screen corner or a notch piece is not in the path (a corner may be square, but it must be there).
  case missingPiece(String)
  /// A curved piece is not a fillet between two straight, perpendicular runs.
  case irregularPiece(String)
  /// A curved piece is where no piece belongs, or a second piece lies where one does.
  case unrecognisedPiece(String)

  public var description: String {
    switch self {
    case .noPath: "the screen has no outline path"
    case .notBezierPath: "the outline path is not an NSBezierPath"
    case .unequalScales(let x, let y):
      "the path's bounds scale the frame by \(x) across and \(y) down, which differ by more than \(BezelNormalisation.scaleTolerance)"
    case .notClosed: "the path is not one closed outline"
    case .degenerateFrame: "the frame or the path has no area"
    case .missingPiece(let name): "the path has no \(name)"
    case .irregularPiece(let name): "the \(name) is not a curve between two straight, perpendicular runs"
    case .unrecognisedPiece(let name): "the path has a curve where no piece belongs: \(name)"
    }
  }
}

/// How the raw path maps to the display's frame: its bounds are the frame scaled alike on both axes about the top-left
/// corner, with a small inset. Scale and offset come from the path's own bounds, so the right edge is not 4.5 px off.
public struct BezelNormalisation: Equatable, Sendable {
  /// The largest difference between the two axes' scales accepted.
  public static let scaleTolerance = 0.0005

  /// The path's width over the frame's, and its height over the frame's.
  public let scaleX: Double
  public let scaleY: Double
  /// The raw x of the path's left edge, and the raw y of its top edge.
  public let originX: Double
  public let topY: Double

  /// The scale the two axes share: their mean.
  public var scale: Double { (scaleX + scaleY) / 2 }

  /// - Parameters:
  ///   - bounds: the raw path's bounds, y up.
  ///   - frame: the display's width and height, points.
  /// - Throws: `OutlineFailure.degenerateFrame` or `OutlineFailure.unequalScales`.
  public init(bounds: (minX: Double, minY: Double, maxX: Double, maxY: Double), frame: (width: Double, height: Double))
    throws
  {
    guard frame.width > 0, frame.height > 0, bounds.maxX > bounds.minX, bounds.maxY > bounds.minY else {
      throw OutlineFailure.degenerateFrame
    }
    scaleX = (bounds.maxX - bounds.minX) / frame.width
    scaleY = (bounds.maxY - bounds.minY) / frame.height
    guard abs(scaleX - scaleY) <= Self.scaleTolerance else {
      throw OutlineFailure.unequalScales(x: scaleX, y: scaleY)
    }
    originX = bounds.minX
    topY = bounds.maxY
  }

  /// A raw point in the display's points, origin top-left, y down.
  public func apply(_ p: BezelPoint) -> (x: Double, y: Double) {
    ((p.x - originX) / scaleX, (topY - p.y) / scaleY)
  }
}

/// A piece's curve.
public enum OutlineShape: Equatable, Sendable {
  /// A corner with no curve: two straight runs meet at a point.
  case square
  case circular(radius: Double)
  /// `|x/R|^n + |y/R|^n = 1` in a quarter, 2 < n <= 8, tangent to both runs.
  case superellipse(radius: Double, exponent: Double)

  /// The radius, 0 for a square corner.
  public var radius: Double {
    switch self {
    case .square: 0
    case .circular(let r), .superellipse(let r, _): r
    }
  }
}

/// Where a piece lies.
public enum OutlinePieceName: String, CaseIterable, Sendable {
  case topLeft = "top left corner"
  case topRight = "top right corner"
  case bottomLeft = "bottom left corner"
  case bottomRight = "bottom right corner"
  case leftShoulder = "left shoulder"
  case rightShoulder = "right shoulder"
  case leftLowerCorner = "left lower notch corner"
  case rightLowerCorner = "right lower notch corner"

  /// The piece's name in a JSON document.
  public var key: String {
    switch self {
    case .topLeft: "topLeft"
    case .topRight: "topRight"
    case .bottomLeft: "bottomLeft"
    case .bottomRight: "bottomRight"
    case .leftShoulder: "leftShoulder"
    case .rightShoulder: "rightShoulder"
    case .leftLowerCorner: "leftLowerNotchCorner"
    case .rightLowerCorner: "rightLowerNotchCorner"
    }
  }
}

/// One curved (or square) piece of the outline, fitted.
public struct OutlinePiece: Equatable, Sendable {
  public let name: OutlinePieceName
  /// Where the two straight runs meet, panel px: the sharp corner the piece rounds.
  public let vertex: Point<PanelPixels>
  /// The piece's reach along its longer run, px: 0 for a square corner.
  public let extent: Double
  /// The stored shape: a circle, or a superellipse when it gains at least 0.01 px over the circle.
  public let shape: OutlineShape
  /// The largest distance from the path to `shape`, sides included, px.
  public let maxDeviation: Double
  /// The best circle's radius and its largest deviation, px, so a reader can see what the exponent buys.
  public let circleRadius: Double
  public let circleDeviation: Double
}

extension OutlinePiece {
  /// The piece as a profile stores it: radius, exponent and deviation at 0.001 px, the radius at least 0.001 and a
  /// superellipse's exponent still above 2 after rounding, so a stored fit is one the schema accepts.
  var stored: BezelPieceFit {
    func thousandths(_ v: Double) -> Double { (v * 1000).rounded() / 1000 }
    let deviation = thousandths(maxDeviation)
    switch shape {
    case .square: return BezelPieceFit(curve: .square, radius: 0, deviation: deviation)
    case .circular(let r):
      return BezelPieceFit(curve: .circular, radius: max(0.001, thousandths(r)), deviation: deviation)
    case .superellipse(let r, let n):
      return BezelPieceFit(
        curve: .superellipse(exponent: min(8, max(2.001, thousandths(n)))), radius: max(0.001, thousandths(r)),
        deviation: deviation)
    }
  }
}

/// The display outline read from macOS: where it came from, and its pieces.
public struct ScreenOutline: Equatable, Sendable {
  /// What macOS reported it on, and how it was normalised.
  public struct Source: Equatable, Sendable {
    /// kern.osversion of the macOS it was read on.
    public let osBuild: String
    /// The factor that normalised the path to the display's frame.
    public let scale: Double
    /// The display's width and height, points.
    public let frame: (width: Double, height: Double)
    /// Panel px per point.
    public let panelScale: Double
    /// How each piece was fitted, as a profile stores it.
    public let fits: BezelPathFits

    public init(
      osBuild: String, scale: Double, frame: (width: Double, height: Double), panelScale: Double,
      fits: BezelPathFits
    ) {
      self.osBuild = osBuild
      self.scale = scale
      self.frame = frame
      self.panelScale = panelScale
      self.fits = fits
    }

    public static func == (a: Source, b: Source) -> Bool {
      a.osBuild == b.osBuild && a.scale == b.scale && a.frame.width == b.frame.width && a.frame.height == b.frame.height
        && a.panelScale == b.panelScale && a.fits == b.fits
    }
  }

  /// The method's name in a profile's measurements.
  public static let method = "macos-bezel-path"

  public let source: Source
  public let topLeft: OutlinePiece
  public let topRight: OutlinePiece
  public let bottomLeft: OutlinePiece
  public let bottomRight: OutlinePiece
  public let leftShoulder: OutlinePiece
  public let rightShoulder: OutlinePiece
  public let leftLowerCorner: OutlinePiece
  public let rightLowerCorner: OutlinePiece
  /// The notch's left side, right side and depth, panel px, from where the straight runs meet.
  public let notchLeft: Double
  public let notchRight: Double
  public let notchDepth: Double
  /// The notch as the path draws it, panel px: one clockwise loop (positive area in y down), closed along the top edge
  /// between the shoulders' ends, its vertices at most 0.25 px apart, as a profile's contour is.
  public let notchContour: [Point<PanelPixels>]

  /// The eight pieces, in a fixed order.
  public var pieces: [OutlinePiece] {
    [topLeft, topRight, bottomLeft, bottomRight, leftShoulder, rightShoulder, leftLowerCorner, rightLowerCorner]
  }

  /// The notch's width, panel px.
  public var notchWidth: Double { notchRight - notchLeft }

  /// How far each side of the notch lies from the sides `reported` gives (the rectangle macOS reports from the
  /// auxiliary areas): left and right, panel px, positive towards larger x.
  public func notchOffset(from reported: Rect<PanelPixels>) -> (left: Double, right: Double) {
    (notchLeft - reported.minX, notchRight - reported.maxX)
  }

  /// Reads an outline.
  ///
  /// - Parameters:
  ///   - elements: the raw path.
  ///   - frame: the display's size, points.
  ///   - panelScale: panel px per point.
  ///   - osBuild: kern.osversion.
  public static func read(
    elements: [BezelPathElement], frame: (width: Double, height: Double), panelScale: Double, osBuild: String
  ) -> Result<ScreenOutline, OutlineFailure> {
    do {
      return .success(try build(elements: elements, frame: frame, panelScale: panelScale, osBuild: osBuild))
    } catch let failure as OutlineFailure {
      return .failure(failure)
    } catch {
      return .failure(.notClosed)
    }
  }

  static func build(
    elements: [BezelPathElement], frame: (width: Double, height: Double), panelScale: Double, osBuild: String
  ) throws -> ScreenOutline {
    guard panelScale > 0, frame.width > 0, frame.height > 0 else { throw OutlineFailure.degenerateFrame }
    let raw = try flatten(elements)
    let rawPoints = raw.flatMap(\.points)
    guard let minX = rawPoints.map(\.x).min(), let maxX = rawPoints.map(\.x).max(),
      let minY = rawPoints.map(\.y).min(), let maxY = rawPoints.map(\.y).max()
    else { throw OutlineFailure.notClosed }
    let normalisation = try BezelNormalisation(
      bounds: (minX, minY, maxX, maxY), frame: (frame.width, frame.height))
    let panelWidth = frame.width * panelScale
    let panelHeight = frame.height * panelScale
    let runs = raw.map { run -> Run in
      Run(
        isCurve: run.isCurve,
        points: run.points.map {
          let p = normalisation.apply($0)
          return Vec(x: p.x * panelScale, y: p.y * panelScale)
        })
    }
    let found = try pieces(of: runs, panelWidth: panelWidth, panelHeight: panelHeight)
    func piece(_ name: OutlinePieceName) throws -> OutlinePiece {
      guard let p = found[name] else { throw OutlineFailure.missingPiece(name.rawValue) }
      return p
    }
    let lowerLeft = try piece(.leftLowerCorner)
    let lowerRight = try piece(.rightLowerCorner)
    let topLeft = try piece(.topLeft)
    let topRight = try piece(.topRight)
    let bottomLeft = try piece(.bottomLeft)
    let bottomRight = try piece(.bottomRight)
    let leftShoulder = try piece(.leftShoulder)
    let rightShoulder = try piece(.rightShoulder)
    let fits = BezelPathFits(
      topLeft: topLeft.stored, topRight: topRight.stored, bottomLeft: bottomLeft.stored,
      bottomRight: bottomRight.stored, leftShoulder: leftShoulder.stored, rightShoulder: rightShoulder.stored,
      leftLowerNotchCorner: lowerLeft.stored, rightLowerNotchCorner: lowerRight.stored)
    return ScreenOutline(
      source: Source(
        osBuild: osBuild, scale: normalisation.scale, frame: frame, panelScale: panelScale, fits: fits),
      topLeft: topLeft, topRight: topRight, bottomLeft: bottomLeft, bottomRight: bottomRight,
      leftShoulder: leftShoulder, rightShoulder: rightShoulder, leftLowerCorner: lowerLeft,
      rightLowerCorner: lowerRight, notchLeft: lowerLeft.vertex.x, notchRight: lowerRight.vertex.x,
      notchDepth: lowerLeft.vertex.y, notchContour: try notchContour(of: runs, panelWidth: panelWidth))
  }

  /// The most two contour vertices are apart, px, as a profile's contour allows.
  static let contourSpacing = 0.25

  /// How far below the bounds' top a point of the path may lie and still be on the top edge, px: Apple's top edge lies
  /// a few hundredths of a point under the highest point of its shoulders.
  static let topEdgeTolerance = 0.25

  /// The notch of the closed outline `runs`: the points between the top edge's two runs that lie off the top edge and
  /// away from the panel's sides, joined to the top edge's ends beside them (moved onto y = 0), clockwise, every edge cut to at most
  /// `contourSpacing` px.
  static func notchContour(of runs: [Run], panelWidth: Double) throws -> [Point<PanelPixels>] {
    var loop: [Vec] = []
    for point in runs.flatMap(\.points) where loop.last.map({ $0.distance(to: point) > 1e-9 }) ?? true {
      loop.append(point)
    }
    if let first = loop.first, let last = loop.last, loop.count > 1, first.distance(to: last) <= 1e-9 {
      loop.removeLast()
    }
    let n = loop.count
    func at(_ i: Int) -> Vec { loop[(i % n + n) % n] }
    func onTop(_ i: Int) -> Bool { abs(at(i).y) <= topEdgeTolerance }
    guard n >= 3, (0..<n).contains(where: onTop) else { throw OutlineFailure.missingPiece("notch") }
    // each cyclic run of points off the top edge: the notch is the one that keeps away from the panel's sides
    var notch: [Vec]?
    for start in 0..<n where !onTop(start) && onTop(start - 1) {
      var run: [Vec] = []
      var i = start
      while !onTop(i) {
        run.append(at(i))
        i += 1
      }
      guard run.allSatisfy({ $0.x > cornerTolerance && $0.x < panelWidth - cornerTolerance }) else { continue }
      guard notch == nil else { throw OutlineFailure.unrecognisedPiece("a second opening in the top edge") }
      // the two ends meet the top edge itself
      notch = [Vec(x: at(start - 1).x, y: 0)] + run + [Vec(x: at(i).x, y: 0)]
    }
    guard var notch else { throw OutlineFailure.missingPiece("notch") }
    // shoelace area in y down: positive when clockwise on screen
    let area = zip(notch, notch.dropFirst() + notch.prefix(1)).reduce(0.0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y }
    if area < 0 { notch.reverse() }
    var out: [Point<PanelPixels>] = []
    for (a, b) in zip(notch, notch.dropFirst() + notch.prefix(1)) {
      let pieces = max(1, Int((a.distance(to: b) / contourSpacing).rounded(.up)))
      for k in 0..<pieces {
        let t = Double(k) / Double(pieces)
        out.append(Point(x: a.x + t * (b.x - a.x), y: a.y + t * (b.y - a.y)))
      }
    }
    return out
  }

  // MARK: splitting

  struct Vec: Equatable {
    var x: Double
    var y: Double
    func distance(to o: Vec) -> Double { ((x - o.x) * (x - o.x) + (y - o.y) * (y - o.y)).squareRoot() }
  }

  /// A run of the outline: one straight element, or one flattened curve.
  struct Run {
    var isCurve: Bool
    var points: [Vec]
  }

  struct RawRun {
    var isCurve: Bool
    var points: [BezelPoint]
  }

  /// The path as runs, a curve flattened to within 0.02 of a point: one closed subpath, and the closing edge a line.
  static func flatten(_ elements: [BezelPathElement]) throws -> [RawRun] {
    guard elements.count >= 4, case .move(let start)? = elements.first, isFinite(elements) else {
      throw OutlineFailure.notClosed
    }
    var runs: [RawRun] = []
    var current = start
    var closed = false
    for element in elements.dropFirst() {
      if closed {
        // NSBezierPath leaves a move to the start after a closePath; anything that draws after it is a second subpath
        if case .move = element { continue }
        throw OutlineFailure.notClosed
      }
      switch element {
      case .move: throw OutlineFailure.notClosed
      case .line(let p):
        if abs(p.x - current.x) > 1e-9 || abs(p.y - current.y) > 1e-9 {
          runs.append(RawRun(isCurve: false, points: [current, p]))
        }
        current = p
      case .curve(let c1, let c2, let end):
        let length =
          hypot(c1.x - current.x, c1.y - current.y) + hypot(c2.x - c1.x, c2.y - c1.y)
          + hypot(end.x - c2.x, end.y - c2.y)
        // 0.25 pt chords keep the sagitta far under 0.02 on any radius a display corner has
        let n = max(8, Int((length / 0.25).rounded(.up)))
        var points = [current]
        for k in 1...n {
          let t = Double(k) / Double(n)
          let u = 1 - t
          points.append(
            BezelPoint(
              x: u * u * u * current.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * end.x,
              y: u * u * u * current.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * end.y))
        }
        runs.append(RawRun(isCurve: true, points: points))
        current = end
      case .close:
        if abs(start.x - current.x) > 1e-9 || abs(start.y - current.y) > 1e-9 {
          runs.append(RawRun(isCurve: false, points: [current, start]))
        }
        current = start
        closed = true
      }
    }
    guard closed, runs.count >= 4 else { throw OutlineFailure.notClosed }
    return runs
  }

  private static func isFinite(_ elements: [BezelPathElement]) -> Bool {
    func ok(_ p: BezelPoint) -> Bool { p.x.isFinite && p.y.isFinite }
    return elements.allSatisfy {
      switch $0 {
      case .move(let p), .line(let p): ok(p)
      case .curve(let a, let b, let c): ok(a) && ok(b) && ok(c)
      case .close: true
      }
    }
  }

  /// The tolerance for a vertex to lie on a panel corner or an edge, px.
  static let cornerTolerance = 1.5

  /// The pieces by where they lie. A maximal run of curves between two straight runs is one piece, whatever the
  /// elements' order or count; the path may start anywhere.
  static func pieces(of runs: [Run], panelWidth: Double, panelHeight: Double) throws -> [OutlinePieceName: OutlinePiece]
  {
    // rotate to start at a straight run, so no piece wraps round the start
    guard let firstLine = runs.firstIndex(where: { !$0.isCurve }) else { throw OutlineFailure.notClosed }
    let order = Array(runs[firstLine...] + runs[..<firstLine])
    var found: [OutlinePieceName: OutlinePiece] = [:]
    var lines: [Run] = []
    var i = 0
    // straight runs and the curve runs between them, in order
    var groups: [(before: Run, curves: [Run], after: Run)] = []
    while i < order.count {
      guard !order[i].isCurve else { throw OutlineFailure.notClosed }
      var j = i + 1
      var curves: [Run] = []
      while j < order.count, order[j].isCurve {
        curves.append(order[j])
        j += 1
      }
      lines.append(order[i])
      if !curves.isEmpty {
        let after = order[j % order.count]
        guard !after.isCurve else { throw OutlineFailure.notClosed }
        groups.append((order[i], curves, after))
      }
      i = j
    }
    let corners: [(OutlinePieceName, Vec)] = [
      (.topLeft, Vec(x: 0, y: 0)), (.topRight, Vec(x: panelWidth, y: 0)),
      (.bottomLeft, Vec(x: 0, y: panelHeight)), (.bottomRight, Vec(x: panelWidth, y: panelHeight)),
    ]
    for group in groups {
      let name = try label(group: group, corners: corners, panelWidth: panelWidth)
      guard found[name] == nil else { throw OutlineFailure.unrecognisedPiece("two pieces at the \(name.rawValue)") }
      found[name] = try fit(group: group, name: name)
    }
    // a screen corner with no curve is square when two straight runs meet at it
    let vertices = lines.flatMap(\.points)
    for (name, corner) in corners where found[name] == nil {
      if vertices.contains(where: { $0.distance(to: corner) <= cornerTolerance }) {
        found[name] = OutlinePiece(
          name: name, vertex: Point(x: corner.x, y: corner.y), extent: 0, shape: .square, maxDeviation: 0,
          circleRadius: 0, circleDeviation: 0)
      }
    }
    for name in OutlinePieceName.allCases where found[name] == nil { throw OutlineFailure.missingPiece(name.rawValue) }
    return found
  }

  /// A group's own geometry: the sharp corner its two straight runs make.
  private static func vertex(of group: (before: Run, curves: [Run], after: Run), name: String) throws -> (
    vertex: Vec, along: Vec, across: Vec, piece: [Vec]
  ) {
    let piece = group.curves.flatMap(\.points)
    guard let p0 = piece.first, let p1 = piece.last, let a0 = group.before.points.first,
      let b1 = group.after.points.last
    else { throw OutlineFailure.irregularPiece(name) }
    let d0 = Vec(x: p0.x - a0.x, y: p0.y - a0.y)
    let d1 = Vec(x: b1.x - p1.x, y: b1.y - p1.y)
    let l0 = (d0.x * d0.x + d0.y * d0.y).squareRoot()
    let l1 = (d1.x * d1.x + d1.y * d1.y).squareRoot()
    guard l0 > 0.5, l1 > 0.5 else { throw OutlineFailure.irregularPiece(name) }
    let u0 = Vec(x: d0.x / l0, y: d0.y / l0)
    let u1 = Vec(x: d1.x / l1, y: d1.y / l1)
    let cross = u0.x * u1.y - u0.y * u1.x
    guard abs(cross) > 0.98 else { throw OutlineFailure.irregularPiece(name) }
    // p0 + s u0 = p1 + t u1
    let s = ((p1.x - p0.x) * u1.y - (p1.y - p0.y) * u1.x) / cross
    let v = Vec(x: p0.x + s * u0.x, y: p0.y + s * u0.y)
    // axes from the vertex along each run, towards the piece
    let a = Vec(x: u0.x * (s > 0 ? -1 : 1), y: u0.y * (s > 0 ? -1 : 1))
    let ta = ((p1.x - v.x) * u1.x + (p1.y - v.y) * u1.y)
    let b = Vec(x: u1.x * (ta > 0 ? 1 : -1), y: u1.y * (ta > 0 ? 1 : -1))
    return (v, a, b, piece)
  }

  /// Which piece a group is, from where its sharp corner lies.
  private static func label(
    group: (before: Run, curves: [Run], after: Run), corners: [(OutlinePieceName, Vec)], panelWidth: Double
  ) throws -> OutlinePieceName {
    let g = try vertex(of: group, name: "curve near \(group.curves[0].points[0])")
    let v = g.vertex
    for (name, corner) in corners where v.distance(to: corner) <= cornerTolerance { return name }
    let isLeft = v.x < panelWidth / 2
    if abs(v.y) <= cornerTolerance { return isLeft ? .leftShoulder : .rightShoulder }
    if v.y > cornerTolerance, v.x > cornerTolerance, v.x < panelWidth - cornerTolerance {
      return isLeft ? .leftLowerCorner : .rightLowerCorner
    }
    throw OutlineFailure.unrecognisedPiece("vertex at (\(v.x), \(v.y)) px")
  }

  private static func fit(group: (before: Run, curves: [Run], after: Run), name: OutlinePieceName) throws
    -> OutlinePiece
  {
    let g = try vertex(of: group, name: name.rawValue)
    // local coordinates: u along the first run's direction from the vertex, v along the second's, both >= 0
    let dotAB = g.along.x * g.across.x + g.along.y * g.across.y
    guard abs(dotAB) < 0.2 else { throw OutlineFailure.irregularPiece(name.rawValue) }
    var bx = g.across.x - dotAB * g.along.x
    var by = g.across.y - dotAB * g.along.y
    let bl = (bx * bx + by * by).squareRoot()
    bx /= bl
    by /= bl
    let local = g.piece.map { p -> (Double, Double) in
      let dx = p.x - g.vertex.x
      let dy = p.y - g.vertex.y
      return (dx * g.along.x + dy * g.along.y, dx * bx + dy * by)
    }
    let result = CornerFit.fit(piece: local)
    return OutlinePiece(
      name: name, vertex: Point(x: g.vertex.x, y: g.vertex.y), extent: result.extent, shape: result.shape,
      maxDeviation: result.maxDeviation, circleRadius: result.circleRadius,
      circleDeviation: result.circleDeviation)
  }
}
