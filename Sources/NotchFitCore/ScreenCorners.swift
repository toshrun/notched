// The Screen corners stage: the panel's four outer corners as two mirrored pairs, top and bottom, each started from the
// outline macOS reports (or a typical shape) and moved in whole px of radius until both drawn lines follow the glass.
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

/// What was decided about a pair of screen corners.
public enum ScreenCornerDecision: Equatable, Sendable {
  case pending, confirmed, notMeasured
}

/// The two screen corners of one edge, fitted as one mirrored pair: a key moves both, and both are saved with the same
/// curve and radius.
public enum ScreenCornerPair: CaseIterable, Hashable, Sendable {
  case top, bottom

  /// The pair's two corners, left then right.
  public var corners: [ScreenCornerID] {
    switch self {
    case .top: [.topLeft, .topRight]
    case .bottom: [.bottomLeft, .bottomRight]
    }
  }

  /// "Top corners" or "Bottom corners".
  public var name: String {
    switch self {
    case .top: "Top corners"
    case .bottom: "Bottom corners"
    }
  }
}

extension ScreenCornerID {
  /// The pair the corner is fitted in.
  public var pair: ScreenCornerPair { isBottom ? .bottom : .top }
}

/// One pair of screen corners in a session: where it started, its radius now, and what was decided. Both corners of
/// the pair read this one value, mirrored, so they cannot differ.
public struct ScreenCornerPairFit: Equatable, Sendable {
  public let pair: ScreenCornerPair
  /// The start rule's shape (`start(left:right:panelWidth:panelHeight:)`): a whole px radius and an exponent in tenths,
  /// or `square` for a pair square on both sides, which is never fitted.
  public let start: ScreenCornerOrigin
  /// The radius in whole px, moved by the keys; 0 for a square pair.
  public internal(set) var radius: Int
  public internal(set) var decision = ScreenCornerDecision.pending
  /// What the saved seed stated for the pair's two sides, left then right, nil for a side it leaves out; empty when the
  /// pair was not put back from a seed. The Review says when the pair opened at another value.
  public let saved: [PanelCorner?]

  init(pair: ScreenCornerPair, start: ScreenCornerOrigin, saved: [PanelCorner?] = []) {
    self.pair = pair
    self.start = start
    self.saved = saved
    if case .reported(let corner) = start { radius = Int(corner.radius) } else { radius = 0 }
  }

  var isRounded: Bool { start != .square }

  /// The largest radius a screen corner takes on a panel: half its shorter side, rounded down.
  public static func radiusLimit(panelWidth: Int, panelHeight: Int) -> Int { min(panelWidth, panelHeight) / 2 }

  /// The shape a pair whose sides report `left` and `right` starts as. A side whose radius is 0 or less is square;
  /// both square is `square`, and one square beside a round one starts from the round one alone. The radius is the
  /// mean of the round sides' radii, rounded half away from zero, then held between 1 px and `radiusLimit`. The
  /// exponent is their mean (a circle counts as 2), rounded to a tenth; both circular, or a mean that rounds to 2.0 or
  /// less, is circular. `radiusY` is ignored.
  public static func start(
    left: ScreenCornerOrigin, right: ScreenCornerOrigin, panelWidth: Int, panelHeight: Int
  ) -> ScreenCornerOrigin {
    func roundSide(_ origin: ScreenCornerOrigin) -> PanelCorner? {
      guard case .reported(let corner) = origin, corner.curve != .square, corner.radius > 0 else { return nil }
      return corner
    }
    let sides = [left, right].compactMap(roundSide)
    guard !sides.isEmpty else { return .square }
    let count = Double(sides.count)
    let mean = (sides.map(\.radius).reduce(0, +) / count).rounded()
    let radius = Double(min(max(Int(mean), 1), radiusLimit(panelWidth: panelWidth, panelHeight: panelHeight)))
    let exponent = (sides.map(\.exponent).reduce(0, +) / count * 10).rounded() / 10
    let circular = sides.allSatisfy { $0.curve == .circular } || exponent <= 2
    return .reported(circular ? .circular(radius: radius) : .superellipse(radius: radius, exponent: exponent))
  }
}

/// The magnified view of the active pair's left corner (the right is its mirror): a fixed crop of the panel round the curve, for the app to draw 8 times.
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

/// One chip of the Screen corners strip: one pair.
public struct CornerChip: Equatable, Sendable {
  public var id: ScreenCornerPair
  /// Such as "Top corners".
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

extension FitSession {
  /// Whether macOS reported an outline to start from.
  public var hasScreenOutline: Bool { screenOutline != nil }

  /// How many px of radius a key moves a pair: 4, or 1 with Shift.
  public static func screenCornerStep(shift: Bool) -> Int { shift ? 1 : 4 }

  /// The largest radius a pair takes on this panel: half its shorter side, rounded down. The smallest is 1 px.
  public var screenCornerRadiusLimit: Int {
    ScreenCornerPairFit.radiusLimit(panelWidth: fit.panelWidth, panelHeight: fit.panelHeight)
  }

  /// The pair in the session, or a square one for a pair it does not hold.
  public func screenCornerPair(_ pair: ScreenCornerPair) -> ScreenCornerPairFit {
    screenCornerPairs.first { $0.pair == pair } ?? ScreenCornerPairFit(pair: pair, start: .square)
  }

  /// The corner's shape: its pair's curve and radius, or nil for a square pair. The two corners of a pair always have
  /// the same shape; each is drawn mirrored at its own panel corner.
  public func screenCornerShape(_ id: ScreenCornerID) -> PanelCorner? {
    let p = screenCornerPair(id.pair)
    guard case .reported(let corner) = p.start else { return nil }
    return PanelCorner(curve: corner.curve, radius: Double(p.radius))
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

  /// The words on a pair's chip: the state, with the radius once it is set.
  func screenCornerChipText(_ pair: ScreenCornerPair) -> String {
    switch screenCornerState(pair) {
    case .fitting: "fitting"
    case .next, .waiting: "not set yet"
    case .fitted, .fromMacOS: "set · R \(screenCornerPair(pair).radius)"
    case .square: "square"
    case .notMeasured: "left unmeasured"
    }
  }

  /// Whether Return leaves the active pair out: a pair with no macOS outline to start from that was never moved or
  /// confirmed is still the typical shape, nobody's measurement.
  var returnLeavesPairOut: Bool {
    let p = screenCornerPair(activeScreenCornerPair)
    guard case .reported(let corner) = p.start else { return false }
    return screenOutline == nil && p.radius == Int(corner.radius) && p.decision != .confirmed
  }

  /// The shape the outline macOS reports gives `pair` by the start rule, or nil with no outline.
  func outlineStart(_ pair: ScreenCornerPair) -> ScreenCornerOrigin? {
    guard let outline = screenOutline else { return nil }
    return ScreenCornerPairFit.start(
      left: outline[pair.corners[0]] ?? .square, right: outline[pair.corners[1]] ?? .square,
      panelWidth: fit.panelWidth, panelHeight: fit.panelHeight)
  }

  /// Whether `p` stands where macOS reports it: on the curve and radius the outline gives the pair.
  private func isFromMacOS(_ p: ScreenCornerPairFit) -> Bool {
    guard case .reported(let from)? = outlineStart(p.pair), case .reported(let corner) = p.start else { return false }
    return from.curve == corner.curve && Int(from.radius) == p.radius
  }

  /// The state of a pair as its chip and the Review row say it.
  public func screenCornerState(_ pair: ScreenCornerPair) -> ScreenCornerState {
    let p = screenCornerPair(pair)
    guard p.isRounded else { return .square }
    if stage == .screenCorners, pair == activeScreenCornerPair { return .fitting }
    switch p.decision {
    case .notMeasured: return .notMeasured
    case .confirmed: return isFromMacOS(p) ? .fromMacOS : .fitted
    case .pending:
      let nextPending = ScreenCornerPair.allCases.drop { $0 != activeScreenCornerPair }.dropFirst().first {
        screenCornerPair($0).isRounded && screenCornerPair($0).decision == .pending
      }
      return pair == nextPending ? .next : .waiting
    }
  }

  /// The chips of the Screen corners strip: one per pair, top then bottom.
  var cornerChips: [CornerChip] {
    ScreenCornerPair.allCases.map {
      CornerChip(
        id: $0, name: $0.name, state: screenCornerChipText($0), status: screenCornerState($0),
        selected: stage == .screenCorners && $0 == activeScreenCornerPair)
    }
  }

  /// The magnified view of the active pair's left corner; the right one is its mirror.
  var screenCornerInset: ScreenCornerInset {
    let id = activeScreenCornerPair.corners[0]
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

  /// "R 71 · n 4" for a rounded pair's shape, "square" for a square one.
  func screenCornerValue(_ pair: ScreenCornerPair) -> String {
    guard let shape = screenCornerShape(pair.corners[0]) else { return "square" }
    return "R \(Int(shape.radius)) · n \(String(format: "%g", shape.exponent))"
  }

  /// The Review's line for a pair that opened at a value the saved seed does not state for one of its sides, or nil.
  /// Such as "Top corners saved as R 72.413 · n 4.035 and R 70.188 · n 4: both open at R 71 · n 4. The seed changes
  /// only when saved."
  func screenCornerSavedApartLine(_ pair: ScreenCornerPair) -> String? {
    let p = screenCornerPair(pair)
    guard p.saved.count == 2, case .reported(let opened) = p.start else { return nil }
    func same(_ side: PanelCorner?) -> Bool {
      guard let side, side.curve != .square else { return false }
      return thousandths(side.radius) == opened.radius
        && thousandths(side.exponent) == thousandths(opened.exponent)
        && (side.curve == .circular) == (opened.curve == .circular)
    }
    guard !p.saved.allSatisfy(same) else { return nil }
    func words(_ side: PanelCorner?) -> String {
      guard let side else { return "left out" }
      guard side.curve != .square else { return "square" }
      return
        "R \(String(format: "%g", thousandths(side.radius))) · n \(String(format: "%g", thousandths(side.exponent)))"
    }
    let left = words(p.saved[0])
    let right = words(p.saved[1])
    let stated = left == right ? "\(left) on both" : "\(left) and \(right)"
    let opening = "R \(Int(opened.radius)) · n \(String(format: "%g", opened.exponent))"
    return "\(pair.name) saved as \(stated): both open at \(opening). The seed changes only when saved."
  }

  // MARK: moving between pairs

  /// The two pairs a session made with `screenOutline` on a panel of `panelWidth` × `panelHeight` px starts from, top
  /// then bottom: each by the start rule from the sides the outline reports (a side it leaves out is square), or from a
  /// typical shape on both sides when it is nil.
  static func screenCornerStarts(
    screenOutline: [ScreenCornerID: ScreenCornerOrigin]?, panelWidth: Int, panelHeight: Int
  ) -> [ScreenCornerPairFit] {
    ScreenCornerPair.allCases.map { pair in
      let sides = pair.corners.map { id in screenOutline.map { $0[id] ?? .square } ?? .typical }
      return ScreenCornerPairFit(
        pair: pair,
        start: ScreenCornerPairFit.start(
          left: sides[0], right: sides[1], panelWidth: panelWidth, panelHeight: panelHeight))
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

  /// The panel corners a saved fit states, or nil when no pair was confirmed, so a session that touched none writes
  /// what it always wrote. Both corners of a confirmed pair are written with the pair's one curve and radius; a pair
  /// square on both sides is `square`; one left unmeasured, or never reached, is left out. No technology: a hand fit
  /// does not know it.
  var savedPanel: PanelConstruction? {
    guard screenCornerPairs.contains(where: { $0.decision == .confirmed }) else { return nil }
    func stated(_ id: ScreenCornerID) -> PanelCorner? {
      let p = screenCornerPair(id.pair)
      switch p.decision {
      case .notMeasured: return nil
      case .pending: return p.start == .square ? .square : nil
      case .confirmed: return screenCornerShape(id) ?? .square
      }
    }
    return PanelConstruction(
      corners: PanelCorners(
        topLeft: stated(.topLeft), topRight: stated(.topRight), bottomLeft: stated(.bottomLeft),
        bottomRight: stated(.bottomRight)))
  }

  /// `starts` with the pairs a saved seed states put back: a pair with a round side is confirmed at the start rule
  /// applied to what the seed states (a side left out or square beside a round one opens from the round side), a pair
  /// square on both sides is square, and one the seed leaves out on both sides is not measured. Each keeps what the seed
  /// stated, for the Review's note. A seed with no `corners` changes nothing.
  static func restoring(
    _ saved: PanelCorners?, to starts: [ScreenCornerPairFit], panelWidth: Int, panelHeight: Int
  ) -> [ScreenCornerPairFit] {
    guard let saved else { return starts }
    return starts.map { p in
      let sides = p.pair.corners.map { saved.corner($0) }
      guard sides.contains(where: { $0 != nil }) else {
        var out = p
        out.decision = .notMeasured
        return out
      }
      let origins = sides.map { side -> ScreenCornerOrigin in side.map { .reported($0) } ?? .square }
      let start = ScreenCornerPairFit.start(
        left: origins[0], right: origins[1], panelWidth: panelWidth, panelHeight: panelHeight)
      var out = ScreenCornerPairFit(pair: p.pair, start: start, saved: sides)
      if start != .square { out.decision = .confirmed }
      return out
    }
  }

  /// The first rounded pair after `pair`, or the first of all for nil.
  func roundedScreenCornerPair(after pair: ScreenCornerPair?) -> ScreenCornerPair? {
    let all = ScreenCornerPair.allCases
    let from = pair.flatMap { all.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
    return all[from...].first { screenCornerPair($0).isRounded }
  }

  /// The last rounded pair before `pair`, or the last of all for nil.
  func roundedScreenCornerPair(before pair: ScreenCornerPair?) -> ScreenCornerPair? {
    let all = ScreenCornerPair.allCases
    let to = pair.flatMap { all.firstIndex(of: $0) } ?? all.count
    return all[..<to].last { screenCornerPair($0).isRounded }
  }

  private mutating func setScreenCornerPair(_ pair: ScreenCornerPair, _ change: (inout ScreenCornerPairFit) -> Void) {
    guard let i = screenCornerPairs.firstIndex(where: { $0.pair == pair }) else { return }
    change(&screenCornerPairs[i])
  }

  /// ↩: the active pair is fitted; on to the next rounded pair, or the Review after the last.
  mutating func confirmScreenCornerPair() {
    setScreenCornerPair(activeScreenCornerPair) { $0.decision = .confirmed }
    advanceScreenCornerPair()
  }

  /// U, or ↩ on a typical pair nobody moved: the active pair stays not measured; on as after ↩.
  mutating func leaveScreenCornerPairNotMeasured() {
    setScreenCornerPair(activeScreenCornerPair) { $0.decision = .notMeasured }
    advanceScreenCornerPair()
  }

  private mutating func advanceScreenCornerPair() {
    if let next = roundedScreenCornerPair(after: activeScreenCornerPair) {
      activeScreenCornerPair = next
    } else {
      stage = .review
    }
  }

  /// An arrow key on the active pair: → inward (a larger radius), ← outward, ↑ and ↓ nothing. 4 px of radius a press,
  /// 1 px with Shift, held between 1 px and `screenCornerRadiusLimit`.
  mutating func moveScreenCornerPair(_ key: FitKey, shift: Bool) {
    guard key == .left || key == .right else { return }
    let step = Self.screenCornerStep(shift: shift) * (key == .right ? 1 : -1)
    let limit = screenCornerRadiusLimit
    setScreenCornerPair(activeScreenCornerPair) { p in
      guard p.isRounded else { return }
      p.radius = min(max(p.radius + step, 1), limit)
    }
  }

  // MARK: raster

  /// The corners whose curve is drawn: both corners of the active pair and of every confirmed rounded pair, in the
  /// Screen corners stage of a notch fit; none elsewhere.
  public var screenCornersDrawn: [ScreenCornerID] {
    guard kind == .notch, stage == .screenCorners else { return [] }
    return ScreenCornerID.allCases.filter { id in
      let p = screenCornerPair(id.pair)
      return p.isRounded && (id.pair == activeScreenCornerPair || p.decision == .confirmed)
    }
  }

  /// Draws the curve of each corner in `screenCornersDrawn` as 1 px lines in the mark colour.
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
