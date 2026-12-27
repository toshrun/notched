// The Screen corners stage: the panel's four outer corners, each started from the outline macOS reports (or a typical
// shape) and nudged along its diagonal until the drawn line follows the glass.
import Foundation
import NotchedCore
import NotchedDesign

/// One of the panel's four outer corners, in tracing order.
public enum ScreenCornerID: CaseIterable, Hashable, Sendable {
  case topLeft, topRight, bottomRight, bottomLeft

  /// Such as "top left".
  public var name: String {
    switch self {
    case .topLeft: "top left"
    case .topRight: "top right"
    case .bottomRight: "bottom right"
    case .bottomLeft: "bottom left"
    }
  }

  public var isRight: Bool { self == .topRight || self == .bottomRight }
  public var isBottom: Bool { self == .bottomRight || self == .bottomLeft }
}

/// What a screen corner starts as.
public enum ScreenCornerOrigin: Equatable, Sendable {
  /// The corner macOS reports, in panel px.
  case reported(PanelCorner)
  /// A corner macOS reports as square: never fitted.
  case square

  /// The shape every corner starts from when macOS reports no outline: a superellipse of exponent 4, radius 70 px.
  public static let typical = ScreenCornerOrigin.reported(.superellipse(radius: 70, exponent: 4))

  /// The start a session uses on a panel: a reported radius of 0 or less is a square corner, and any other radius is
  /// held between 1 px and half the panel's shorter side, so the first → never moves a corner outward.
  func normalised(panelWidth: Int, panelHeight: Int) -> ScreenCornerOrigin {
    guard case .reported(let corner) = self else { return self }
    guard corner.radius > 0 else { return .square }
    let radius = min(max(corner.radius, 1), Double(min(panelWidth, panelHeight)) / 2)
    return .reported(PanelCorner(curve: corner.curve, radius: radius))
  }
}

extension ScreenCornerOrigin {
  /// The four screen corners of `outline`, each as macOS reports it: a square one is `square`, any other `reported`.
  public static func corners(of outline: ScreenOutline) -> [ScreenCornerID: ScreenCornerOrigin] {
    func origin(_ piece: OutlinePiece) -> ScreenCornerOrigin {
      switch piece.shape {
      case .square: .square
      case .circular(let radius): .reported(.circular(radius: radius))
      case .superellipse(let radius, let exponent): .reported(.superellipse(radius: radius, exponent: exponent))
      }
    }
    return [
      .topLeft: origin(outline.topLeft), .topRight: origin(outline.topRight),
      .bottomLeft: origin(outline.bottomLeft), .bottomRight: origin(outline.bottomRight),
    ]
  }
}

/// How a screen corner stands, as its chip says.
public enum ScreenCornerState: Equatable, Sendable {
  case fitting, next, waiting, fitted, fromMacOS, square, notMeasured

  public var text: String {
    switch self {
    case .fitting: "fitting"
    case .next: "next"
    case .waiting: "waiting"
    case .fitted: "fitted"
    case .fromMacOS: "from macOS"
    case .square: "square"
    case .notMeasured: "not measured"
    }
  }
}

/// What was decided about a screen corner.
public enum ScreenCornerDecision: Equatable, Sendable {
  case pending, confirmed, notMeasured
}

/// One screen corner in a session: where it started, how far it was nudged, and what was decided.
public struct ScreenCornerFit: Equatable, Sendable {
  public let id: ScreenCornerID
  public let start: ScreenCornerOrigin
  /// Px along the corner's diagonal, 0 at the start. Without a macOS outline it is the change of the radius itself.
  public internal(set) var nudge = 0.0
  public internal(set) var decision = ScreenCornerDecision.pending

  init(id: ScreenCornerID, start: ScreenCornerOrigin) {
    self.id = id
    self.start = start
  }

  var isRounded: Bool { start != .square }
}

/// The magnified view of the active corner: a fixed crop of the panel round the curve, for the app to draw 8 times.
public struct ScreenCornerInset: Equatable, Sendable {
  /// The crop's width in panel px: 400 pt at 8 times, with 1 panel px being 0.5 pt.
  public static let cropWidth = 100
  /// The crop's height in panel px: 136 pt at 8 times.
  public static let cropHeight = 34

  public var id: ScreenCornerID
  /// The corner's whole curve in panel px, 1 px apart.
  public var points: [Point<PanelPixels>]
  /// The part of the panel the picture shows, `cropWidth` x `cropHeight` px, inside the panel.
  public var crop: PixelRect
  /// Per px of the crop, row by row from its top left: whether the px lies on the glass.
  public var glass: [Bool]
  /// The curve's px, as the top left of each, that fall in the crop.
  public var dots: [Point<PanelPixels>]
  /// The panel's width in px: where the screen's right edge runs.
  public var panelWidth: Int
  /// The panel's height in px: where the screen's bottom edge runs.
  public var panelHeight: Int
}

/// One chip of the Screen corners strip.
public struct CornerChip: Equatable, Sendable {
  public var id: ScreenCornerID
  /// Such as "top left".
  public var name: String
  /// The words on the chip, such as "fitting" or "set · R 71".
  public var state: String
  /// The state the text names.
  public var status: ScreenCornerState
  public var selected: Bool
}

extension PanelCorner {
  /// The exponent of the curve: 2 for a circle. 2 for a square corner too, which no screen corner fit reaches: a square
  /// start is `ScreenCornerOrigin.square`.
  var exponent: Double {
    switch curve {
    case .circular, .square: 2
    case .superellipse(let n): n
    }
  }
}

/// Px along a corner's diagonal that one px of radius moves the curve's diagonal point.
private func diagonalPerRadius(exponent n: Double) -> Double { 2.0.squareRoot() * (1 - pow(2, -1 / n)) }

extension FitSession {
  /// Whether macOS reported an outline to start from.
  public var hasScreenOutline: Bool { screenOutline != nil }

  /// The half step of a screen corner's nudge with Shift; a whole px without.
  public static func screenCornerStep(shift: Bool) -> Double { shift ? 0.5 : 1 }

  func screenCorner(_ id: ScreenCornerID) -> ScreenCornerFit {
    screenCorners.first { $0.id == id } ?? ScreenCornerFit(id: id, start: .square)
  }

  /// The corner's radius with its nudge applied, before the clamp.
  private func unclampedRadius(_ c: ScreenCornerFit) -> Double? {
    guard case .reported(let corner) = c.start else { return nil }
    return screenOutline == nil
      ? corner.radius + c.nudge : corner.radius + c.nudge / diagonalPerRadius(exponent: corner.exponent)
  }

  /// The corner's radius with its nudge applied, clamped to 1 px up to half the panel's shorter side.
  private func effectiveRadius(_ c: ScreenCornerFit) -> Double? {
    unclampedRadius(c).map { min(max($0, 1), Double(min(fit.panelWidth, fit.panelHeight)) / 2) }
  }

  /// The corner's shape with its nudge applied, or nil for a square corner.
  public func screenCornerShape(_ id: ScreenCornerID) -> PanelCorner? {
    let c = screenCorner(id)
    guard case .reported(let corner) = c.start, let radius = effectiveRadius(c) else { return nil }
    return PanelCorner(curve: corner.curve, radius: radius)
  }

  /// The corner's own curve as a polyline in panel px, `step` px apart along it: the quarter superellipse
  /// |x/R|^n + |y/R|^n = 1 anchored at that panel corner, from one straight edge to the other. Empty for a square
  /// corner.
  public func screenCornerPoints(_ id: ScreenCornerID, step: Double = 1) -> [Point<PanelPixels>] {
    guard let shape = screenCornerShape(id), step > 0 else { return [] }
    let r = shape.radius
    let power = 2 / shape.exponent
    let width = Double(fit.panelWidth)
    let height = Double(fit.panelHeight)
    let samples = 512
    let dense: [Point<PanelPixels>] = (0...samples).map { i in
      let t = Double(i) / Double(samples) * Double.pi / 2
      let u = r * (1 - pow(cos(t), power))
      let v = r * (1 - pow(sin(t), power))
      return Point(x: id.isRight ? width - u : u, y: id.isBottom ? height - v : v)
    }
    var out = [dense[0]]
    var walked = 0.0
    var next = step
    for i in 1...samples {
      let a = dense[i - 1]
      let b = dense[i]
      let length = ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot()
      while length > 0, walked + length >= next {
        let f = (next - walked) / length
        out.append(Point(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f))
        next += step
      }
      walked += length
    }
    if let last = out.last, last != dense[samples] { out.append(dense[samples]) }
    return out
  }

  /// The words on a corner's chip: the state, with the radius once it is set.
  func screenCornerChipText(_ id: ScreenCornerID) -> String {
    switch screenCornerState(id) {
    case .fitting: "fitting"
    case .next, .waiting: "not set yet"
    case .fitted, .fromMacOS: "set · R \(Int((screenCornerShape(id)?.radius ?? 0).rounded()))"
    case .square: "square"
    case .notMeasured: "left unmeasured"
    }
  }

  /// Whether Return on the active corner asks first: a corner with no macOS outline to start from that was never
  /// adjusted is still the typical shape, nobody's measurement.
  var returnAsksBeforeFitting: Bool {
    let c = screenCorner(activeScreenCorner)
    return screenOutline == nil && c.nudge == 0 && c.decision != .confirmed
  }

  /// Whether `c` still stands where macOS reports it: no nudge, on the start the outline gives (a corner restored from
  /// a saved seed starts on its saved shape, which is its own).
  private func isFromMacOS(_ c: ScreenCornerFit) -> Bool {
    guard let outline = screenOutline, c.nudge == 0 else { return false }
    return outline[c.id].map { $0.normalised(panelWidth: fit.panelWidth, panelHeight: fit.panelHeight) } == c.start
  }

  /// The state of a corner as its chip and the Review row say it.
  public func screenCornerState(_ id: ScreenCornerID) -> ScreenCornerState {
    let c = screenCorner(id)
    guard c.isRounded else { return .square }
    if stage == .screenCorners, id == activeScreenCorner { return .fitting }
    switch c.decision {
    case .notMeasured: return .notMeasured
    case .confirmed: return isFromMacOS(c) ? .fromMacOS : .fitted
    case .pending:
      let nextPending = ScreenCornerID.allCases.drop { $0 != activeScreenCorner }.dropFirst().first {
        screenCorner($0).isRounded && screenCorner($0).decision == .pending
      }
      return id == nextPending ? .next : .waiting
    }
  }

  /// The chips of the Screen corners strip, in tracing order.
  var cornerChips: [CornerChip] {
    ScreenCornerID.allCases.map {
      CornerChip(
        id: $0, name: $0.name, state: screenCornerChipText($0), status: screenCornerState($0),
        selected: stage == .screenCorners && $0 == activeScreenCorner)
    }
  }

  /// The magnified view of the active corner.
  var screenCornerInset: ScreenCornerInset {
    let id = activeScreenCorner
    let crop = screenCornerCrop(id)
    let glass = (0..<crop.height).flatMap { row in
      (0..<crop.width).map { column in screenCornerGlassContains(id, x: crop.x + column, y: crop.y + row) }
    }
    return ScreenCornerInset(
      id: id, points: screenCornerPoints(id), crop: crop, glass: glass, dots: screenCornerDots(id, in: crop),
      panelWidth: fit.panelWidth, panelHeight: fit.panelHeight)
  }

  /// The px that hold the corner's curve and lie in `crop`, as the top left of each. A curve point on the right or
  /// bottom edge belongs to the last px, which ends at the edge.
  private func screenCornerDots(_ id: ScreenCornerID, in crop: PixelRect) -> [Point<PanelPixels>] {
    var seen = Set<[Int]>()
    var out: [Point<PanelPixels>] = []
    for p in screenCornerPoints(id) {
      let x = min(Int(p.x.rounded(.down)), fit.panelWidth - 1)
      let y = min(Int(p.y.rounded(.down)), fit.panelHeight - 1)
      guard x >= crop.x, x < crop.x + crop.width, y >= crop.y, y < crop.y + crop.height else { continue }
      if seen.insert([x, y]).inserted { out.append(Point(x: Double(x), y: Double(y))) }
    }
    return out
  }

  /// Where the corner's curve crosses the panel's diagonal from that corner: its distance from both screen edges, or
  /// nil for a square corner.
  func screenCornerDiagonalOffset(_ id: ScreenCornerID) -> Double? {
    guard let shape = screenCornerShape(id) else { return nil }
    return shape.radius * (1 - pow(2, -1 / shape.exponent))
  }

  /// The curve's diagonal point in panel px, or nil for a square corner.
  func screenCornerDiagonalPoint(_ id: ScreenCornerID) -> Point<PanelPixels>? {
    guard let d = screenCornerDiagonalOffset(id) else { return nil }
    return Point(x: id.isRight ? Double(fit.panelWidth) - d : d, y: id.isBottom ? Double(fit.panelHeight) - d : d)
  }

  /// The part of the panel the magnified picture shows: 100 x 34 px centred on the corner's diagonal point, moved
  /// back inside the panel when it would cross an edge. A square corner is centred on its panel corner.
  public func screenCornerCrop(_ id: ScreenCornerID) -> PixelRect {
    let width = ScreenCornerInset.cropWidth
    let height = ScreenCornerInset.cropHeight
    let centre =
      screenCornerDiagonalPoint(id)
      ?? Point(x: id.isRight ? Double(fit.panelWidth) : 0, y: id.isBottom ? Double(fit.panelHeight) : 0)
    let x = Int((centre.x - Double(width) / 2).rounded())
    let y = Int((centre.y - Double(height) / 2).rounded())
    return PixelRect(
      x: min(max(x, 0), max(fit.panelWidth - width, 0)), y: min(max(y, 0), max(fit.panelHeight - height, 0)),
      width: width, height: height)
  }

  /// Whether the panel px at column `x`, row `y` lies on the glass: inside the corner's curve, or clear of the corner.
  /// The px is judged at its centre. A square corner is all glass.
  public func screenCornerGlassContains(_ id: ScreenCornerID, x: Int, y: Int) -> Bool {
    guard let shape = screenCornerShape(id) else { return true }
    let cx = Double(x) + 0.5
    let cy = Double(y) + 0.5
    let u = id.isRight ? Double(fit.panelWidth) - cx : cx
    let v = id.isBottom ? Double(fit.panelHeight) - cy : cy
    let r = shape.radius
    if u >= r || v >= r { return true }
    let n = shape.exponent
    return pow((r - u) / r, n) + pow((r - v) / r, n) <= 1
  }

  /// "R 71 · n 4" for a rounded corner's effective shape, "square" for a square one.
  func screenCornerValue(_ id: ScreenCornerID) -> String {
    guard let shape = screenCornerShape(id) else { return "square" }
    return "R \(Int(shape.radius.rounded())) · n \(String(format: "%g", shape.exponent))"
  }

  // MARK: moving between corners

  /// The four screen corners a session made with `screenOutline` on a panel of `panelWidth` × `panelHeight` px starts
  /// from, in tracing order: each as the outline reports it (a corner it leaves out is square), or every one from a
  /// typical shape when it is nil.
  static func screenCornerStarts(
    screenOutline: [ScreenCornerID: ScreenCornerOrigin]?, panelWidth: Int, panelHeight: Int
  ) -> [ScreenCornerFit] {
    ScreenCornerID.allCases.map { id in
      let reported = screenOutline.map { $0[id] ?? .square } ?? .typical
      return ScreenCornerFit(id: id, start: reported.normalised(panelWidth: panelWidth, panelHeight: panelHeight))
    }
  }

  /// Whether a session made with `screenOutline` on a panel of `panelWidth` × `panelHeight` px has a rounded screen
  /// corner, so `start(at: .screenCorners)` can start it: false only when every corner is square.
  public static func hasRoundedScreenCorner(
    screenOutline: [ScreenCornerID: ScreenCornerOrigin]?, panelWidth: Int, panelHeight: Int
  ) -> Bool {
    screenCornerStarts(screenOutline: screenOutline, panelWidth: panelWidth, panelHeight: panelHeight)
      .contains(where: \.isRounded)
  }

  /// The panel corners a saved fit states, or nil when no corner was confirmed, so a session that touched none writes
  /// what it always wrote. A confirmed corner is written with its curve and radius to the thousandth of a pixel; a
  /// corner macOS reports as square is `square`; one left unmeasured, or never reached, is left out. No technology:
  /// a hand fit does not know it.
  var savedPanel: PanelConstruction? {
    guard screenCorners.contains(where: { $0.decision == .confirmed }) else { return nil }
    func stated(_ id: ScreenCornerID) -> PanelCorner? {
      let c = screenCorner(id)
      switch c.decision {
      case .notMeasured: return nil
      case .pending: return c.start == .square ? .square : nil
      case .confirmed:
        guard let shape = screenCornerShape(id) else { return .square }
        return PanelCorner(curve: shape.curve, radius: thousandths(shape.radius))
      }
    }
    return PanelConstruction(
      corners: PanelCorners(
        topLeft: stated(.topLeft), topRight: stated(.topRight), bottomLeft: stated(.bottomLeft),
        bottomRight: stated(.bottomRight)))
  }

  /// `starts` with the corners a saved seed states put back as they were: a stated corner is confirmed on its saved
  /// curve and radius (a nudge from the start macOS reports when that has the same curve, else a start of its own), a
  /// square one is square, and one the seed leaves out is not measured. A seed with no `corners` changes nothing.
  static func restoring(
    _ saved: PanelCorners?, to starts: [ScreenCornerFit], screenOutline: [ScreenCornerID: ScreenCornerOrigin]?,
    panelWidth: Int, panelHeight: Int
  ) -> [ScreenCornerFit] {
    guard let saved else { return starts }
    let stated: [ScreenCornerID: PanelCorner?] = [
      .topLeft: saved.topLeft, .topRight: saved.topRight, .bottomLeft: saved.bottomLeft,
      .bottomRight: saved.bottomRight,
    ]
    return starts.map { c in
      guard let corner = stated[c.id] ?? nil else {
        var out = c
        out.decision = .notMeasured
        return out
      }
      if corner.curve == .square {
        return ScreenCornerFit(id: c.id, start: .square)
      }
      var out = ScreenCornerFit(
        id: c.id,
        start: ScreenCornerOrigin.reported(corner).normalised(panelWidth: panelWidth, panelHeight: panelHeight))
      out.decision = .confirmed
      // against the outline's own start when it has this curve, so the nudge reads as it was set
      if screenOutline != nil, case .reported(let from) = c.start, from.curve == corner.curve,
        case .reported(let saved) = out.start
      {
        out = ScreenCornerFit(id: c.id, start: c.start)
        out.decision = .confirmed
        out.nudge = (saved.radius - from.radius) * diagonalPerRadius(exponent: from.exponent)
      }
      return out
    }
  }

  /// The first rounded corner after `id` in tracing order, or the first of all for nil.
  func roundedScreenCorner(after id: ScreenCornerID?) -> ScreenCornerID? {
    let all = ScreenCornerID.allCases
    let from = id.flatMap { all.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
    return all[from...].first { screenCorner($0).isRounded }
  }

  /// The last rounded corner before `id` in tracing order, or the last of all for nil.
  func roundedScreenCorner(before id: ScreenCornerID?) -> ScreenCornerID? {
    let all = ScreenCornerID.allCases
    let to = id.flatMap { all.firstIndex(of: $0) } ?? all.count
    return all[..<to].last { screenCorner($0).isRounded }
  }

  private mutating func setScreenCorner(_ id: ScreenCornerID, _ change: (inout ScreenCornerFit) -> Void) {
    guard let i = screenCorners.firstIndex(where: { $0.id == id }) else { return }
    change(&screenCorners[i])
  }

  /// ↩: the active corner is fitted; on to the next rounded corner, or the Review after the last.
  mutating func confirmScreenCorner() {
    setScreenCorner(activeScreenCorner) { $0.decision = .confirmed }
    advanceScreenCorner()
  }

  /// The question was answered yes: the active corner stays not measured; on as after ↩.
  mutating func leaveScreenCornerNotMeasured() {
    setScreenCorner(activeScreenCorner) { $0.decision = .notMeasured }
    advanceScreenCorner()
  }

  private mutating func advanceScreenCorner() {
    if let next = roundedScreenCorner(after: activeScreenCorner) {
      activeScreenCorner = next
    } else {
      stage = .review
    }
  }

  /// An arrow key on the active corner: → inward (+), ← outward (−), ↑ and ↓ nothing. Shift halves the step.
  mutating func moveScreenCorner(_ key: FitKey, shift: Bool) {
    guard key == .left || key == .right else { return }
    let sign: Double = key == .right ? 1 : -1
    let id = activeScreenCorner
    let c = screenCorner(id)
    guard case .reported(let corner) = c.start else { return }
    let perRadius = screenOutline == nil ? 1 : diagonalPerRadius(exponent: corner.exponent)
    var moved = c
    moved.nudge += sign * Self.screenCornerStep(shift: shift)
    // a nudge past the clamp stops at it
    if let radius = effectiveRadius(moved), radius != unclampedRadius(moved) {
      moved.nudge = (radius - corner.radius) * perRadius
    }
    setScreenCorner(id) { $0 = moved }
  }

  // MARK: raster

  /// The corners whose curve is drawn: the active one and every confirmed rounded one, in the Screen corners stage
  /// of a notch fit; none elsewhere.
  public var screenCornersDrawn: [ScreenCornerID] {
    guard kind == .notch, stage == .screenCorners else { return [] }
    return ScreenCornerID.allCases.filter { id in
      let c = screenCorner(id)
      return c.isRounded && (id == activeScreenCorner || c.decision == .confirmed)
    }
  }

  /// Draws the curve of the active corner and of every confirmed rounded corner as 1 px lines in the mark colour.
  func drawScreenCorners(into out: inout [UInt8], window: PixelRect) {
    for id in screenCornersDrawn {
      for p in screenCornerPoints(id, step: 0.5) {
        let column = min(max(Int(p.x.rounded(.down)), 0), fit.panelWidth - 1) - window.x
        let row = min(max(Int(p.y.rounded(.down)), 0), fit.panelHeight - 1) - window.y
        guard column >= 0, column < window.width, row >= 0, row < window.height else { continue }
        let i = (row * window.width + column) * 4
        out.replaceSubrange(i..<i + 4, with: FitColour.mark)
      }
    }
  }
}
