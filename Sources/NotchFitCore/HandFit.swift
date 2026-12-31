// HandFit: the numbers a person sets, and the limits they keep to. The centre line is fixed at the middle of the panel.
// The sides are mirrored about it until a person sets them apart; then each side keeps its own edge, lower corner,
// and shoulder.
import Foundation
import NotchedCore
import NotchedDesign

/// The version recorded for an outline the first release of the tool could draw: a notch with its sides mirrored.
public let notchFitVersion = "0.1.0"

/// The version recorded for an outline only this release draws: a notch whose sides differ, or a hole.
public let handFitVersion = "0.2.0"

/// The version recorded for an outline with superellipse shoulders, which only a fit started from the display outline
/// macOS reports has.
public let outlineFitVersion = "0.3.0"

/// The version recorded for the `macos-bezel-path` measurement: the tool version that read and fitted the outline.
public let outlineReadVersion = "0.1.0"

/// The version recorded for the `hand-fit` measurement a save of the screen corners alone adds to a seed: it dates the
/// corners and leaves the notch's own date as it was.
public let screenCornersFitVersion = "0.4.0"

/// The version recorded for a notch fit with a part filled in from another profile (a published profile, or the
/// nearest panel's) that nobody confirmed: told apart from a fitted one, and reopened mirrored with those parts still
/// filled in.
public let filledFitVersion = "0.5.0"

/// Whether a fit's sides are tied together or set separately.
public enum Sides: Equatable, Sendable {
  /// Both sides take every value; the notch is symmetric about the centre line.
  case mirrored
  /// Each side keeps its own edge, lower corner, and shoulder.
  case apart
}

/// One side of the notch.
public enum Side: Equatable, Sendable {
  case left, right

  public var other: Side { self == .left ? .right : .left }
}

/// A hand fit of the notch on one panel. Values are whole pixels as the keys and the pointer set them.
///
/// `halfWidth`, `cornerX`, `cornerY`, and `shoulder` are both sides' values while `sides` is `mirrored` and the right
/// side's while it is `apart`; `values(of:)` gives either side's in both states.
public struct HandFit: Equatable, Sendable {
  public let panelWidth: Int
  public let panelHeight: Int
  /// From the centre line to a side, px.
  public private(set) var halfWidth: Double
  public private(set) var depth: Double
  /// The lower corners' radii, px. Equal while `circular`.
  public private(set) var cornerX: Double
  public private(set) var cornerY: Double
  /// Whether the corner radii are linked into one.
  public private(set) var circular: Bool
  /// The quarter-round shoulder's radius, px; 0 is the minimum.
  public private(set) var shoulder: Double
  /// The lower corners' squareness: 2 is round, larger is squarer, in tenths.
  public private(set) var exponent: Double
  /// The shoulders' squareness, in tenths: 2 is the quarter circle. Only a fit started from the display outline sets it.
  public private(set) var shoulderExponent: Double
  /// The left side's own values while the sides are apart; nil while mirrored.
  private var apartLeft: NotchShape.Side?

  /// The centre line's x, panel px: fixed at the middle of the panel.
  public var centre: Double { Double(panelWidth) / 2 }
  /// Whether the sides are mirrored or apart.
  public var sides: Sides { apartLeft == nil ? .mirrored : .apart }
  /// The distance between the sides, px.
  public var width: Double { sides == .mirrored ? 2 * halfWidth : right - left }
  public var left: Double { centre - values(of: .left).halfWidth }
  public var right: Double { centre + halfWidth }

  /// One side's own values: the right side's are the scalars above.
  public func values(of side: Side) -> NotchShape.Side {
    side == .right ? rightValues : (apartLeft ?? rightValues)
  }

  private var rightValues: NotchShape.Side {
    get { NotchShape.Side(halfWidth: halfWidth, cornerX: cornerX, cornerY: cornerY, shoulder: shoulder) }
    set {
      halfWidth = newValue.halfWidth
      cornerX = newValue.cornerX
      cornerY = newValue.cornerY
      shoulder = newValue.shoulder
    }
  }

  /// The shape the values describe.
  public var shape: NotchShape {
    guard let apartLeft else {
      return NotchShape(
        centre: centre, halfWidth: halfWidth, depth: depth, cornerX: cornerX, cornerY: cornerY, shoulder: shoulder,
        exponent: exponent, shoulderExponent: shoulderExponent)
    }
    return NotchShape(
      centre: centre, leftSide: apartLeft, rightSide: rightValues, depth: depth, exponent: exponent,
      shoulderExponent: shoulderExponent)
  }

  /// A fit with the given box and no corners or shoulders, kept within the limits.
  public init(panelWidth: Int, panelHeight: Int, halfWidth: Double, depth: Double) {
    self.panelWidth = panelWidth
    self.panelHeight = panelHeight
    self.halfWidth = halfWidth
    self.depth = depth
    cornerX = 0
    cornerY = 0
    circular = true
    shoulder = 0
    exponent = Self.roundExponent
    shoulderExponent = Self.roundExponent
    clamp()
  }

  public static let roundExponent = 2.0
  public static let exponentRange = 2.0...8.0

  // MARK: limits

  /// The widest half-width: the shoulder must stay on the panel. While the sides are apart, the right side's.
  public var maximumHalfWidth: Double { (centre - shoulder).rounded(.down) }
  /// The widest half-width of one side: its own shoulder must stay on the panel.
  public func maximumHalfWidth(of side: Side) -> Double { (centre - values(of: side).shoulder).rounded(.down) }
  public var maximumDepth: Double { Double(panelHeight) }
  /// The largest x radius while mirrored: the corner may not pass the centre line. While the sides are apart, the
  /// limit of one side is `maximumCornerX(of:)`.
  public var maximumCornerX: Double { halfWidth }
  /// The largest y radius: below the shoulder's end, as NotchedDesign's fit model requires.
  public var maximumCornerY: Double { depth - shoulder }
  /// The largest radius while circular.
  public var maximumCircularCorner: Double { min(maximumCornerX, maximumCornerY) }
  /// The largest shoulder: half the depth, and clear of the lower corners.
  public var maximumShoulder: Double { max(0, min(depth / 2, depth - cornerY)) }

  /// The largest x radius of one side: the two corners may not overlap along the bottom.
  public func maximumCornerX(of side: Side) -> Double {
    guard sides == .apart else { return maximumCornerX }
    return max(0, width - values(of: side.other).cornerX)
  }
  /// The largest y radius of one side: below its shoulder's end.
  public func maximumCornerY(of side: Side) -> Double { depth - values(of: side).shoulder }
  /// The largest shoulder of one side: half the depth, and clear of its lower corner.
  public func maximumShoulder(of side: Side) -> Double {
    max(0, min(depth / 2, depth - values(of: side).cornerY))
  }

  /// Brings every value into its limits; the box first, then what hangs from it.
  private mutating func clamp() {
    guard apartLeft != nil else { return clampMirrored() }
    clampApart(setting: .right)
  }

  private mutating func clampMirrored() {
    depth = min(max(depth.rounded(), 1), maximumDepth)
    shoulder = min(max(shoulder.rounded(), 0), depth / 2)
    halfWidth = min(max(halfWidth.rounded(), 1), maximumHalfWidth)
    cornerX = min(max(cornerX.rounded(), 0), maximumCornerX)
    cornerY = min(max(cornerY.rounded(), 0), maximumCornerY)
    if circular {
      let r = min(max(cornerX, cornerY), maximumCircularCorner)
      cornerX = r
      cornerY = r
    }
    shoulder = min(shoulder, maximumShoulder)
  }

  /// The same limits for sides that differ: each side's shoulder stays on the panel, the sides are at least 1 px
  /// apart, the corners do not overlap, and what hangs from a side stays within that side's own box. `side` is the
  /// side being set: it gives way where the two sides compete for the same room.
  private mutating func clampApart(setting side: Side) {
    guard var left = apartLeft else { return }
    var right = rightValues
    depth = min(max(depth.rounded(), 1), maximumDepth)
    func rounded(_ v: inout NotchShape.Side) {
      v.shoulder = min(max(v.shoulder.rounded(), 0), depth / 2)
      v.halfWidth = v.halfWidth.rounded()
      v.cornerX = max(v.cornerX.rounded(), 0)
      v.cornerY = min(max(v.cornerY.rounded(), 0), depth - v.shoulder)
    }
    rounded(&left)
    rounded(&right)
    left.halfWidth = min(left.halfWidth, (centre - left.shoulder).rounded(.down))
    right.halfWidth = min(right.halfWidth, (centre - right.shoulder).rounded(.down))
    // at least 1 px between the sides: the side being set gives way
    if side == .left {
      left.halfWidth = max(left.halfWidth, 1 - right.halfWidth)
    } else {
      right.halfWidth = max(right.halfWidth, 1 - left.halfWidth)
    }
    let width = left.halfWidth + right.halfWidth
    left.cornerX = min(left.cornerX, width)
    right.cornerX = min(right.cornerX, width)
    if side == .left {
      left.cornerX = min(left.cornerX, width - right.cornerX)
    } else {
      right.cornerX = min(right.cornerX, width - left.cornerX)
    }
    if circular {
      func link(_ v: inout NotchShape.Side, otherCornerX: Double) {
        let r = min(max(v.cornerX, v.cornerY), min(max(0, width - otherCornerX), depth - v.shoulder))
        v.cornerX = r
        v.cornerY = r
      }
      if side == .left {
        link(&left, otherCornerX: right.cornerX)
        link(&right, otherCornerX: left.cornerX)
      } else {
        link(&right, otherCornerX: left.cornerX)
        link(&left, otherCornerX: right.cornerX)
      }
    }
    left.shoulder = min(left.shoulder, max(0, min(depth / 2, depth - left.cornerY)))
    right.shoulder = min(right.shoulder, max(0, min(depth / 2, depth - right.cornerY)))
    apartLeft = left
    rightValues = right
  }

  // MARK: setters

  /// Applies `change` to the right side's values, and to the left side's too while the sides are apart.
  private mutating func both(_ change: (inout NotchShape.Side) -> Void) {
    var right = rightValues
    change(&right)
    rightValues = right
    if var left = apartLeft {
      change(&left)
      apartLeft = left
    }
  }

  /// Sets the half-width of both sides.
  public mutating func setHalfWidth(_ value: Double) {
    both { $0.halfWidth = value }
    clamp()
  }

  public mutating func setDepth(_ value: Double) {
    depth = value
    clamp()
  }

  /// Sets the x radius; while circular, both radii. Applies to both sides.
  public mutating func setCornerX(_ value: Double) {
    let circular = circular
    both {
      $0.cornerX = value
      if circular { $0.cornerY = value }
    }
    clamp()
  }

  /// Sets the y radius; while circular, both radii. Applies to both sides.
  public mutating func setCornerY(_ value: Double) {
    let circular = circular
    both {
      $0.cornerY = value
      if circular { $0.cornerX = value }
    }
    clamp()
  }

  /// Sets both radii to one value and links them. Applies to both sides.
  public mutating func setCircularCorner(_ value: Double) {
    circular = true
    both {
      $0.cornerX = value
      $0.cornerY = value
    }
    clamp()
  }

  /// Links the radii into the larger of the two, or unlinks them keeping their values.
  public mutating func toggleCircular() {
    circular.toggle()
    clamp()
  }

  /// Sets the shoulder, stopping at 0 and at `maximumShoulder`. Applies to both sides.
  public mutating func setShoulder(_ value: Double) {
    if apartLeft == nil {
      shoulder = min(max(value.rounded(), 0), maximumShoulder)
    } else {
      setShoulder(value, side: .left)
      setShoulder(value, side: .right)
    }
  }

  /// Sets the corners' squareness, in tenths within `exponentRange`.
  public mutating func setExponent(_ value: Double) {
    let tenths = (value * 10).rounded() / 10
    exponent = min(max(tenths, Self.exponentRange.lowerBound), Self.exponentRange.upperBound)
  }

  /// Sets the shoulders' squareness, in tenths within `exponentRange`.
  mutating func setShoulderExponent(_ value: Double) {
    let tenths = (value * 10).rounded() / 10
    shoulderExponent = min(max(tenths, Self.exponentRange.lowerBound), Self.exponentRange.upperBound)
  }

  // MARK: setters for one side

  /// Sets the sides apart: both start from the values they have now.
  public mutating func split() {
    guard apartLeft == nil else { return }
    apartLeft = rightValues
  }

  /// Ties the sides together again: both take `side`'s values.
  public mutating func mirror(from side: Side) {
    let kept = values(of: side)
    rightValues = kept
    apartLeft = nil
    clamp()
  }

  private mutating func set(_ side: Side, _ change: (inout NotchShape.Side) -> Void) {
    guard apartLeft != nil else { return }
    if side == .left {
      var v = apartLeft!
      change(&v)
      apartLeft = v
    } else {
      var v = rightValues
      change(&v)
      rightValues = v
    }
    clampApart(setting: side)
  }

  /// Puts one side's edge at panel x `x`.
  public mutating func setEdge(_ side: Side, x: Double) {
    let centre = centre
    set(side) { $0.halfWidth = side == .left ? centre - x : x - centre }
  }

  /// Sets one side's half-width: its edge's distance from the centre line.
  public mutating func setHalfWidth(_ value: Double, side: Side) { set(side) { $0.halfWidth = value } }

  /// Sets one side's x radius; while circular, both radii.
  public mutating func setCornerX(_ value: Double, side: Side) {
    let circular = circular
    set(side) {
      $0.cornerX = value
      if circular { $0.cornerY = value }
    }
  }

  /// Sets one side's y radius; while circular, both radii.
  public mutating func setCornerY(_ value: Double, side: Side) {
    let circular = circular
    set(side) {
      $0.cornerY = value
      if circular { $0.cornerX = value }
    }
  }

  /// Sets one side's radii to one value and links them.
  public mutating func setCircularCorner(_ value: Double, side: Side) {
    circular = true
    set(side) {
      $0.cornerX = value
      $0.cornerY = value
    }
  }

  /// Sets one side's shoulder, stopping at 0 and at that side's `maximumShoulder(of:)`.
  public mutating func setShoulder(_ value: Double, side: Side) {
    guard apartLeft != nil else { return setShoulder(value) }
    let limit = maximumShoulder(of: side)
    set(side) { $0.shoulder = min(max(value.rounded(), 0), limit) }
  }

  // MARK: start

  /// The fit NotchFit starts from on a display whose outline macOS reports: the notch's width and depth, its lower
  /// corners, and its shoulders, as `outline` fitted them, in whole pixels. A piece fitted as a circle starts round
  /// (exponent 2); one fitted as a superellipse starts with its radius and its exponent in tenths. When the two sides
  /// differ by more than a pixel, each side starts with its own values and the sides apart. The exact values stay in
  /// `outline`.
  public static func start(outline: ScreenOutline, panelWidth: Int, panelHeight: Int) -> HandFit {
    func radiusAndExponent(_ piece: OutlinePiece) -> (radius: Double, exponent: Double) {
      switch piece.shape {
      case .square: (0, 2)
      case .circular(let r): (r.rounded(), 2)
      case .superellipse(let r, let n): (r.rounded(), (n * 10).rounded() / 10)
      }
    }
    let leftCorner = radiusAndExponent(outline.leftLowerCorner)
    let rightCorner = radiusAndExponent(outline.rightLowerCorner)
    let leftShoulder = radiusAndExponent(outline.leftShoulder)
    let rightShoulder = radiusAndExponent(outline.rightShoulder)
    let centre = Double(panelWidth) / 2
    var out = HandFit(
      panelWidth: panelWidth, panelHeight: panelHeight, halfWidth: (centre - outline.notchLeft).rounded(),
      depth: outline.notchDepth.rounded())
    let apart =
      abs((outline.notchLeft + outline.notchRight) / 2 - centre) > 1 || abs(leftCorner.radius - rightCorner.radius) > 1
      || abs(leftShoulder.radius - rightShoulder.radius) > 1
    out.setCircularCorner(rightCorner.radius)
    out.setShoulder(rightShoulder.radius)
    if apart {
      out.split()
      out.setEdge(.left, x: outline.notchLeft.rounded())
      out.setEdge(.right, x: outline.notchRight.rounded())
      out.setCircularCorner(leftCorner.radius, side: .left)
      out.setShoulder(leftShoulder.radius, side: .left)
    }
    // one squareness for both lower corners, and one for both shoulders: the mean of the two sides
    out.setExponent((leftCorner.exponent + rightCorner.exponent) / 2)
    out.setShoulderExponent((leftShoulder.exponent + rightShoulder.exponent) / 2)
    return out
  }

  /// The box NotchFit starts from when no seed exists: the reported width and depth, recentred on the panel's centre
  /// line. `reported` is the rectangle macOS reports, in points; `scale` converts to panel px.
  public static func start(
    panelWidth: Int, panelHeight: Int, reported: Rect<DisplayPoints>, scale: Double
  ) -> HandFit {
    HandFit(
      panelWidth: panelWidth, panelHeight: panelHeight, halfWidth: (reported.width * scale / 2).rounded(),
      depth: (reported.maxY * scale).rounded())
  }

  /// The fit an existing seed describes. A seed NotchFit saved gives that fit back exactly: with its sides mirrored
  /// (measurement version `notchFitVersion`, see `mirroredFit(from:)`), apart (see `apart(from:)`), or from the display
  /// outline (see `outlineFit(from:)`). Any other seed, or one whose contour no such fit draws, gives its two-radius
  /// model fitted to the contour, recentred on the panel's centre line, with circular corners, sides mirrored. Nil when
  /// the seed's contour does not suit the model.
  public static func start(from seed: Profile) -> HandFit? {
    start(reading: seed).fit
  }

  /// `start(from:)` and `isUnreadableApart(_:)` together, reading the seed's sides once: the fit a seed describes (nil
  /// when its contour does not suit the model), and whether the seed was saved apart but could not be rebuilt. A seed
  /// saved mirrored skips the search for sides apart, which cannot succeed on it.
  public static func start(reading seed: Profile) -> (fit: HandFit?, unreadableApart: Bool) {
    // a filled-in fit is always saved mirrored, with the shoulders it took, round or not
    if wasSavedFilledIn(seed) {
      return (mirroredFit(from: seed) ?? outlineFit(from: seed) ?? mirroredStart(from: seed), false)
    }
    if wasSavedMirrored(seed) { return (mirroredFit(from: seed) ?? mirroredStart(from: seed), false) }
    // a fit saved from the display outline comes back with its exponents: the outline's search ends with round
    // shoulders and either sides, so it reads every seed the search for sides apart reads, and that search is skipped
    if wasSavedFromOutline(seed) {
      return outlineFit(from: seed).map { ($0, false) } ?? (mirroredStart(from: seed), true)
    }
    if let apart = apart(from: seed) { return (apart, false) }
    return (mirroredStart(from: seed), wasSavedApart(seed))
  }

  /// The two-radius model fitted to the seed's contour, recentred, with circular corners and the sides mirrored.
  private static func mirroredStart(from seed: Profile) -> HandFit? {
    guard let contour = try? NotchContour(profile: seed), let fit = try? contour.fitModel(.twoRadius) else {
      return nil
    }
    let m = fit.model
    var out = HandFit(
      panelWidth: seed.key.panelWidth, panelHeight: seed.key.panelHeight, halfWidth: ((m.right - m.left) / 2).rounded(),
      depth: m.depth.rounded())
    out.setCircularCorner(m.cornerRadius)
    out.setShoulder(m.shoulderRadius)
    return out
  }

  /// Whether the seed was saved with its sides apart (measurement version `handFitVersion`) but `start(from:)` cannot
  /// rebuild that fit, so it would start mirrored.
  public static func isUnreadableApart(_ seed: Profile) -> Bool {
    wasSavedApart(seed) && apart(from: seed) == nil
  }

  private static func wasSavedApart(_ seed: Profile) -> Bool {
    seed.measurements.contains {
      $0.method == .handFit && ($0.version == handFitVersion || $0.version == outlineFitVersion)
    }
  }

  /// Whether the seed was saved with its sides mirrored: a hand-fit measurement at `notchFitVersion`, and none at a
  /// version that records sides apart or the display outline.
  private static func wasSavedMirrored(_ seed: Profile) -> Bool {
    seed.measurements.contains { $0.method == .handFit && $0.version == notchFitVersion } && !wasSavedApart(seed)
  }

  /// Whether the seed was saved with a part of the notch filled in from another profile and never confirmed: a hand-fit
  /// measurement at `filledFitVersion`.
  public static func wasSavedFilledIn(_ seed: Profile) -> Bool {
    seed.measurements.contains { $0.method == .handFit && $0.version == filledFitVersion }
  }

  private static func wasSavedFromOutline(_ seed: Profile) -> Bool {
    seed.measurements.contains { $0.method == .handFit && $0.version == outlineFitVersion }
  }

  /// The `macos-bezel-path` reading a seed was saved with, so a fit started from the seed saves it again: the
  /// outline's source with the frame and panel scale of the display it is reopened on.
  public static func outlineSource(
    of seed: Profile, frame: (width: Double, height: Double), panelScale: Double
  ) -> ScreenOutline.Source? {
    guard let m = seed.measurements.first(where: { $0.method == .macosBezelPath }), let osBuild = m.osBuild,
      let scale = m.scale, let fits = m.fits
    else { return nil }
    return ScreenOutline.Source(osBuild: osBuild, scale: scale, frame: frame, panelScale: panelScale, fits: fits)
  }

  /// The fit, mirrored or apart, with superellipse corners and shoulders that drew a seed saved from the display
  /// outline (measurement version `outlineFitVersion`), or nil. The shoulder's squareness is found first, from the
  /// shoulder arcs alone, so the search does not multiply it into the corners'.
  static func outlineFit(from seed: Profile) -> HandFit? {
    // only the first squareness whose arc lies on the contour gets the corner search: it is the shoulder's own
    let plausible = shoulderPlausibility(of: seed)
    if let n = (21...80).lazy.map({ Double($0) / 10 }).first(where: plausible),
      let fit = apart(from: seed, shoulderExponent: n, accepting: .either)
    {
      return fit
    }
    return apart(from: seed, shoulderExponent: roundExponent, accepting: .either)
  }

  /// The fit with mirrored sides and round shoulders that drew a seed saved mirrored (measurement version
  /// `notchFitVersion`), or nil: the search of `apart(from:)` for two equal sides.
  static func mirroredFit(from seed: Profile) -> HandFit? {
    apart(from: seed, shoulderExponent: roundExponent, accepting: .mirrored)
  }

  /// Whether some shoulder of a given squareness has its whole arc on the seed's contour, on the right side. Without it
  /// the corner search in `apart(from:)` cannot succeed, and it is far cheaper than that search. The contour is read
  /// once, for every squareness tried.
  private static func shoulderPlausibility(of seed: Profile) -> (Double) -> Bool {
    let tolerance = 0.0011
    let points = seed.contour.map { (x: $0.x, y: $0.y) }
    guard let depth = points.map(\.y).max(), depth >= 1, depth <= Double(seed.key.panelHeight),
      abs(depth - depth.rounded()) < tolerance, let topRight = points.filter({ $0.y < tolerance }).map(\.x).max()
    else { return { _ in false } }
    let centre = Double(seed.key.panelWidth) / 2
    let vertices = Set(points.map { [Int(($0.x * 1000).rounded()), Int(($0.y * 1000).rounded())] })
    // the shoulders whose edge is a whole pixel from the centre and a vertex: they do not depend on the squareness
    let shoulders = (1...max(1, Int(depth / 2))).filter { shoulder in
      let edge = topRight - Double(shoulder)
      return abs(edge - centre - (edge - centre).rounded()) < tolerance
        && vertices.contains([Int((edge * 1000).rounded()), shoulder * 1000])
    }
    return { exponent in
      shoulders.contains { shoulder in
        let edge = topRight - Double(shoulder)
        let arc = NotchShape(
          centre: centre, halfWidth: edge - centre, depth: depth, cornerX: 0, cornerY: 0, shoulder: Double(shoulder),
          exponent: roundExponent, shoulderExponent: exponent
        ).rightHalf(step: 0.2).filter { $0.y > 1e-9 && $0.y < Double(shoulder) - 1e-9 && $0.x > edge + 1e-9 }
        return arc.allSatisfy { vertices.contains([Int(($0.x * 1000).rounded()), Int(($0.y * 1000).rounded())]) }
      }
    }
  }

  /// The fit whose sides are apart that drew the seed's contour, or nil.
  ///
  /// Each side's edge, lower corner, and shoulder, the depth, and the squareness are read off the contour's top and
  /// bottom edges and its sides. A reading is kept only when the fit it gives draws the seed's contour vertex for
  /// vertex, so the sides come back with the values they were saved with, and a contour NotchFit did not draw (or
  /// whose sides match) gives nil. Before a side is drawn whole, its lower corner's arc must lie on the contour, which
  /// rules out most readings at a fraction of the cost.
  static func apart(from seed: Profile) -> HandFit? {
    apart(from: seed, shoulderExponent: roundExponent, accepting: .apart)
  }

  /// Which pairs of sides the search accepts.
  private enum AcceptedSides {
    /// Two sides that differ: a fit saved apart.
    case apart
    /// Any two sides; two equal ones give the mirrored fit.
    case either
    /// Two equal sides only: a fit saved mirrored.
    case mirrored
  }

  /// `apart(from:)` for shoulders of squareness `shoulderExponent`, accepting the pairs of sides `accepting` names.
  private static func apart(from seed: Profile, shoulderExponent: Double, accepting: AcceptedSides) -> HandFit? {
    let points = seed.contour.map { (x: $0.x, y: $0.y) }
    let tolerance = 0.0011
    guard let depth = points.map(\.y).max(), depth >= 1, depth <= Double(seed.key.panelHeight),
      abs(depth - depth.rounded()) < tolerance
    else { return nil }
    let centre = Double(seed.key.panelWidth) / 2
    let top = points.filter { $0.y < tolerance }.map(\.x)
    guard let topLeft = top.min(), let topRight = top.max() else { return nil }

    struct Spot: Hashable {
      var x: Int
      var y: Int
      init(_ x: Double, _ y: Double) {
        self.x = Int((x * 1000).rounded())
        self.y = Int((y * 1000).rounded())
      }
    }
    let bottom = points.filter { abs($0.y - depth) < tolerance }.map(\.x)
    guard let bottomLeft = bottom.min(), let bottomRight = bottom.max() else { return nil }
    let vertices = Set(points.map { Spot($0.x, $0.y) })
    func whole(_ v: Double) -> Bool { abs(v - v.rounded()) < tolerance }
    /// Whether a point of one side drawn alone about the centre line is a vertex of the contour.
    func onContour(_ p: Point<PanelPixels>, _ side: Side) -> Bool {
      vertices.contains(Spot(side == .right ? p.x : 2 * centre - p.x, p.y))
    }

    /// The whole pixels a radius read as `reading` could be, up to `limit`. A corner's arc runs so close to the flat
    /// bottom and the straight side that its first vertices round onto them, so a reading is short of the radius by an
    /// amount that grows with the squareness and the radius; the search is bounded by the side's own limits instead.
    func radii(from reading: Double, upTo limit: Double) -> [Double] {
      guard reading > -tolerance else { return [] }
      let low = max(0, (reading - tolerance).rounded(.up))
      return Array(stride(from: low, through: limit, by: 1))
    }

    /// Whether every vertex of one side drawn alone, but the ones on the flat bottom and the flat top, is a vertex of
    /// the contour. The corner, the straight side, and the shoulder do not depend on the other side. The flat top and
    /// bottom are divided from where the two sides meet, which does depend on both, so they are left to the exact
    /// compare below.
    func drawn(_ v: NotchShape.Side, _ side: Side, exponent: Double) -> Bool {
      let half = NotchShape(
        centre: centre, halfWidth: v.halfWidth, depth: depth, cornerX: v.cornerX, cornerY: v.cornerY,
        shoulder: v.shoulder, exponent: exponent, shoulderExponent: shoulderExponent
      ).rightHalf(step: 0.2)
      return half.allSatisfy { p in
        p.y > depth - 1e-9 || p.y < 1e-9 || abs(p.x - centre) < 1e-9 || onContour(p, side)
      }
    }

    /// Point `k` of the side's lower-corner arc and the arc's step count, as `drawn` draws them.
    func cornerArc(_ v: NotchShape.Side, exponent: Double) -> (steps: Int, point: (Int) -> Point<PanelPixels>) {
      NotchShape(
        centre: centre, halfWidth: v.halfWidth, depth: depth, cornerX: v.cornerX, cornerY: v.cornerY,
        exponent: exponent
      ).lowerCornerArc(step: 0.2)
    }

    /// Whether the side's lower corner ends on a vertex of the bottom. The arc's last point is computed, not taken as
    /// the corner's box: at the largest squareness it lies up to 0.0001 of the x radius inside it, a few thousandths of
    /// a pixel for a wide corner. A square corner passes.
    func endsOnBottom(_ v: NotchShape.Side, _ side: Side, exponent: Double) -> Bool {
      guard v.cornerX > 0, v.cornerY > 0 else { return true }
      let arc = cornerArc(v, exponent: exponent)
      let end = arc.point(arc.steps)
      // a point within 1e-6 px of the one before is dropped from the drawing, so it need not be a vertex
      return onContour(end, side) || arc.point(arc.steps - 1).distance(to: end) <= 2e-6
    }

    /// The bottom's vertices as each side drawn alone about the centre line sees them, sorted.
    let bottomSeen: [Side: [Double]] = [
      .right: bottom.sorted(), .left: bottom.map { 2 * centre - $0 }.sorted(),
    ]

    /// Whether some reading of the side with this edge and x radius can pass `endsOnBottom` at squareness `exponent`,
    /// whatever its y radius: false only when none can. The arc's end lies on the bottom within
    /// `cornerX * pow(1e-15, 2 / exponent)` of the corner's box, on either side (its angle is a right angle to within
    /// rounding), so it must round onto a vertex there; and the point before it, at the most steps any y radius gives,
    /// must be more than 1e-5 px away along x, or the fallback could pass.
    func mayEndOnBottom(halfWidth: Double, cornerX: Double, _ side: Side, exponent: Double) -> Bool {
      let boxX = centre + halfWidth - cornerX
      let inside = cornerX * pow(1e-15, 2 / exponent)
      let seen = bottomSeen[side] ?? []
      // the first vertex at or past the near end of that span, less a rounding margin
      var low = 0
      var high = seen.count
      while low < high {
        let mid = (low + high) / 2
        if seen[mid] < boxX - inside - 0.001 { low = mid + 1 } else { high = mid }
      }
      if low < seen.count, seen[low] <= boxX + inside + 0.001 { return true }
      let steps = NotchShape.arcSteps(rx: cornerX, ry: max(cornerX, depth), from: 0, to: .pi / 2, step: 0.2)
      guard steps > 1 else { return true }
      let before = Double.pi / 2 * Double(steps - 1) / Double(steps)
      return !(cornerX * (pow(cos(before), 2 / exponent) - pow(1e-15, 2 / exponent)) > 1e-5)
    }

    /// Whether every point of the side's lower-corner arc between its two ends is a vertex of the contour, but the
    /// points `drawn` skips and any `drawn` may drop as within 1e-6 px of the point before it. These are a subset of
    /// the points `drawn` tests, computed alike, so the pre-check removes no reading `drawn` keeps. The middle point is
    /// tried first: a wrong radius or squareness is furthest from the contour there. A square corner passes.
    func arcOnContour(_ v: NotchShape.Side, _ side: Side, exponent: Double) -> Bool {
      guard v.cornerX > 0, v.cornerY > 0 else { return true }
      let arc = cornerArc(v, exponent: exponent)
      func passes(_ k: Int) -> Bool {
        let p = arc.point(k)
        if p.y > depth - 1e-9 || p.y < 1e-9 || abs(p.x - centre) < 1e-9 || onContour(p, side) { return true }
        return arc.point(k - 1).distance(to: p) <= 2e-6
      }
      guard arc.steps > 1 else { return true }
      let middle = arc.steps / 2
      guard passes(middle) else { return false }
      for k in 1..<arc.steps where k != middle {
        guard passes(k) else { return false }
      }
      return true
    }

    /// What each side could be, at any squareness: the shoulder ends at a vertex on the edge, and the corner's arc
    /// starts at a vertex on the edge. Where the arc ends on the bottom depends on the squareness, so `candidates`
    /// tests that.
    func readings(_ side: Side) -> [NotchShape.Side] {
      var out: [NotchShape.Side] = []
      for shoulder in 0...Int(depth / 2) {
        let edge = side == .right ? topRight - Double(shoulder) : topLeft + Double(shoulder)
        let halfWidth = side == .right ? edge - centre : centre - edge
        guard whole(halfWidth), vertices.contains(Spot(edge, Double(shoulder))) else { continue }
        guard let low = points.filter({ abs($0.x - edge) < tolerance && $0.y > tolerance }).map(\.y).max() else {
          continue
        }
        func reading(_ x: Double, _ y: Double) -> NotchShape.Side {
          NotchShape.Side(halfWidth: halfWidth.rounded(), cornerX: x, cornerY: y, shoulder: Double(shoulder))
        }
        if vertices.contains(Spot(edge, depth)) { out.append(reading(0, 0)) }
        for cornerX in radii(from: side == .right ? edge - bottomRight : bottomLeft - edge, upTo: topRight - topLeft)
        where cornerX > 0 {
          for cornerY in radii(from: depth - low, upTo: depth - Double(shoulder)) where cornerY > 0 {
            if vertices.contains(Spot(edge, depth - cornerY)) { out.append(reading(cornerX, cornerY)) }
          }
        }
      }
      return out
    }
    let leftReadings = readings(.left)
    let rightReadings = readings(.right)

    /// Whether a reading of one side, drawn alone at squareness `exponent`, lies on the contour.
    func fits(_ v: NotchShape.Side, _ side: Side, exponent: Double) -> Bool {
      endsOnBottom(v, side, exponent: exponent) && arcOnContour(v, side, exponent: exponent)
        && drawn(v, side, exponent: exponent)
    }

    /// The readings of one side that lie on the contour at squareness `exponent`, in reading order. Each reading's end
    /// on the bottom is tested on its own: the test's fallback compares the end with the point before it, which moves
    /// with the y radius through the arc's step count. Readings whose edge and x radius no y radius can end on the
    /// bottom with are skipped first, a check made once for each edge and x radius.
    func candidates(_ side: Side, exponent: Double) -> [NotchShape.Side] {
      // readings come grouped by edge and x radius, so the last answer is the one to reuse
      var last: (halfWidth: Double, cornerX: Double, may: Bool)?
      return (side == .right ? rightReadings : leftReadings).filter { v in
        if v.cornerX > 0, v.cornerY > 0 {
          if last?.halfWidth != v.halfWidth || last?.cornerX != v.cornerX {
            last = (
              v.halfWidth, v.cornerX,
              mayEndOnBottom(halfWidth: v.halfWidth, cornerX: v.cornerX, side, exponent: exponent)
            )
          }
          guard last?.may == true else { return false }
        }
        return fits(v, side, exponent: exponent)
      }
    }

    /// The pairs of sides to try at squareness `exponent`, left side first, in the order the search tries them.
    func pairs(exponent: Double) -> [(left: NotchShape.Side, right: NotchShape.Side)] {
      let rights = candidates(.right, exponent: exponent)
      switch accepting {
      case .mirrored:
        // each right side in order, kept when the left side drawn with the same values lies on the contour too
        return rights.filter { leftReadings.contains($0) && fits($0, .left, exponent: exponent) }.map { ($0, $0) }
      case .apart, .either:
        let lefts = candidates(.left, exponent: exponent)
        return lefts.flatMap { left in
          rights.filter { accepting == .either || left != $0 }.map { (left, $0) }
        }
      }
    }

    for tenths in 20...80 {
      let exponent = Double(tenths) / 10
      for (left, right) in pairs(exponent: exponent) {
        var candidate = HandFit(
          panelWidth: seed.key.panelWidth, panelHeight: seed.key.panelHeight, left: left, right: right,
          depth: depth.rounded(), exponent: exponent, shoulderExponent: shoulderExponent)
        if left == right { candidate.apartLeft = nil }
        var kept = candidate
        kept.clamp()
        guard kept == candidate else { continue }
        let contour = candidate.shape.contour()
        guard contour.count == points.count,
          zip(contour, points).allSatisfy({
            abs(thousandths($0.x) - $1.x) < 1e-9 && abs(thousandths($0.y) - $1.y) < 1e-9
          })
        else { continue }
        return candidate
      }
    }
    return nil
  }

  /// A fit with the sides apart, as given: the corners are linked when each side's radii are equal.
  private init(
    panelWidth: Int, panelHeight: Int, left: NotchShape.Side, right: NotchShape.Side, depth: Double, exponent: Double,
    shoulderExponent: Double = roundExponent
  ) {
    self.panelWidth = panelWidth
    self.panelHeight = panelHeight
    halfWidth = right.halfWidth
    cornerX = right.cornerX
    cornerY = right.cornerY
    shoulder = right.shoulder
    self.depth = depth
    self.exponent = exponent
    self.shoulderExponent = shoulderExponent
    circular = left.cornerX == left.cornerY && right.cornerX == right.cornerY
    apartLeft = left
  }

  /// This fit with its sides mirrored at the mean of the two: each side's half-width, lower corner radii and shoulder
  /// become the mean of both sides', rounded to a whole px, and kept within the limits. A fit already mirrored is
  /// returned as it is.
  public func mirroredAtMean() -> HandFit {
    guard let left = apartLeft else { return self }
    let right = rightValues
    // `clamp()` rounds each mean to a whole px
    func mean(_ a: Double, _ b: Double) -> Double { (a + b) / 2 }
    var out = self
    out.apartLeft = nil
    out.rightValues = NotchShape.Side(
      halfWidth: mean(left.halfWidth, right.halfWidth), cornerX: mean(left.cornerX, right.cornerX),
      cornerY: mean(left.cornerY, right.cornerY), shoulder: mean(left.shoulder, right.shoulder))
    out.clamp()
    return out
  }

  /// This fit's box with `other`'s lower corners, shoulders and corner shape, mirrored at their mean when `other`'s
  /// sides differ, and kept within the box's limits: the start of a fit on a panel nothing is published for, from the
  /// published profile of the nearest panel.
  public func takingCornersAndShoulders(of other: HandFit) -> HandFit {
    let from = other.mirroredAtMean()
    var out = mirroredAtMean()
    out.circular = from.circular
    out.cornerX = from.cornerX
    out.cornerY = from.cornerY
    out.shoulder = from.shoulder
    out.exponent = from.exponent
    out.shoulderExponent = from.shoulderExponent
    out.clamp()
    return out
  }

  /// The values with the box set back to `start`'s, and what hangs from it kept within the limits.
  public func resettingBox(to start: HandFit) -> HandFit {
    var out = self
    if start.sides == .apart {
      // apart start: each side goes back to its own edge, and the sides stay apart
      out.split()
      out.apartLeft?.halfWidth = start.values(of: .left).halfWidth
      out.halfWidth = start.values(of: .right).halfWidth
    } else {
      out.both { $0.halfWidth = start.halfWidth }
    }
    out.depth = start.depth
    out.clamp()
    return out
  }
}
