// Notched: one product and one call for apps. `ScreenShape` is a screen's cut-out in points, labelled with how far to
// trust it, from the most trusted published profile or the rectangle macOS reports. This file is the portable part,
// which builds on Linux; ScreenShapeMac.swift adds `NSScreen`, `CGPath`, layers, screenshots, and changes on macOS.
import Foundation
import NotchedCore
import NotchedDesign
import NotchedProfiles

/// A screen's cut-out: its outline in points, how far to trust it, and the profile it comes from.
///
/// Never nil for a real screen: without a profile the outline is the rectangle macOS reports, labelled
/// `systemReported` (or, for an app that asks through `NotchedOutline`, the outline macOS reports, labelled the same), and a screen with no cut-out has `cutout == .none` and empty geometry. Geometry is in points, from
/// the screen's top-left corner, y down; pixels appear only in the screenshot calls. A no-cut-out answer is `measured`
/// when a published profile or the model catalogue states the model has none, and `systemReported` when nothing does
/// (an external display, an unlisted Mac).
public struct ScreenShape: Sendable, Equatable {
  /// What the screen has cut out of it.
  public enum Cutout: String, Sendable {
    case none, notch, hole
  }

  /// One of the panel's four outer corners.
  public enum Corner: String, Sendable, CaseIterable, Hashable {
    case topLeft, topRight, bottomRight, bottomLeft
  }

  /// How far the outline can be trusted. Ordered: `systemReported` < `seed` < `measured`, and among measurements the
  /// smaller error is the more trusted.
  public enum Trust: Sendable, Equatable, Comparable {
    /// What macOS reports: the rectangle, or, for an app that asks through `NotchedOutline`, its own outline. Nobody
    /// measured either.
    case systemReported
    /// A starting point, such as a hand fit: not a measurement.
    case seed
    /// A measured profile, with its largest 95% contour error in panel pixels (0 when it states none).
    case measured(errorPixels: Double)

    public static func < (a: Trust, b: Trust) -> Bool {
      switch (a, b) {
      case (.measured(let x), .measured(let y)): return x > y
      default: return a.rank < b.rank
      }
    }

    private var rank: Int {
      switch self {
      case .systemReported: return 0
      case .seed: return 1
      case .measured: return 2
      }
    }
  }

  public let cutout: Cutout
  public let trust: Trust
  /// The profile the outline comes from; nil for the reported rectangle, the outline macOS reports, or no cut-out.
  public let profileID: String?
  /// The digest of that profile, for reproducible screenshots; nil when `profileID` is.
  public let profileDigest: String?
  /// The screen's size in points.
  public let size: CGSize

  let geometry: DisplayGeometry
  let outline: Outline?
  /// The panel's outer corners from the profile in use, hand-fit and covered by no error; nil gives square corners, as
  /// for the reported rectangle.
  let corners: PanelCorners?

  /// The corners nobody measured: those the profile in use leaves out, or all four when it states no corners, as for
  /// the reported rectangle. `visibleOutline()` draws them square.
  public var unmeasuredCorners: Set<Corner> {
    guard let corners else { return Set(Corner.allCases) }
    func stated(_ corner: Corner) -> PanelCorner? {
      switch corner {
      case .topLeft: corners.topLeft
      case .topRight: corners.topRight
      case .bottomRight: corners.bottomRight
      case .bottomLeft: corners.bottomLeft
      }
    }
    return Set(Corner.allCases.filter { stated($0) == nil })
  }

  enum Outline: Sendable, Equatable {
    case profile(Profile)
    case rectangle(Rect<PanelPixels>)
  }

  /// The shape of a display with `key` in the mode `geometry`: the most trusted notch or hole profile among `profiles`
  /// for that key at `measured` or better, a seed when `allowSeed` and no measured profile exists, else the rectangle
  /// `reportedNotch` gives; no cut-out when the display reports none. A notch profile is used only when the display
  /// reports a notch; a hole, on the top edge or inside the panel, is used whether or not macOS reports a rectangle
  /// for it.
  ///
  /// `systemOutline`, the outline macOS reports, comes between a profile and the rectangle: with no usable notch or
  /// hole profile, a display that reports a notch takes the outline's notch and screen corners, still labelled
  /// `systemReported`. An outline read in another panel size is not used.
  package init(
    key: ProfileKey, geometry: DisplayGeometry, reportedNotch: Rect<DisplayPoints>?, profiles: [Profile],
    allowSeed: Bool, catalogue: ModelCatalogue? = BundledCatalogue.catalogue, systemOutline: ScreenOutline? = nil
  ) {
    self.geometry = geometry
    size = CGSize(width: geometry.pointWidth, height: geometry.pointHeight)
    let outlined = profiles.filter {
      switch $0.resolvedCutout.kind {
      case .notch: reportedNotch != nil
      case .hole: true
      case .noCutout: false
      }
    }
    let chosen = mostTrusted(
      outlined.filter { $0.status.isAuthoritative || (allowSeed && $0.status == .seed) }, for: key)
    if let chosen, (try? NotchContour(profile: chosen)) != nil {
      corners = chosen.panel?.corners
      outline = .profile(chosen)
      cutout = chosen.resolvedCutout.kind == .hole ? .hole : .notch
      profileID = chosen.id
      profileDigest = chosen.digest
      trust =
        chosen.status == .seed
        ? .seed
        : .measured(
          errorPixels: max(chosen.error.contourMax95Straight ?? 0, chosen.error.contourMax95Corner ?? 0))
      return
    }
    if reportedNotch != nil, let system = systemOutline.flatMap({ outlineProfile($0, key: key, geometry: geometry) }) {
      corners = system.panel?.corners
      outline = .profile(system)
      cutout = .notch
      profileID = nil
      profileDigest = nil
      trust = .systemReported
      return
    }
    // A display that reports no cut-out is known to have none when a published profile or the catalogue says so: that is
    // an answer (`measured`, no error to state), where a display nobody has stated anything about stays `systemReported`.
    let stated =
      reportedNotch == nil
      ? profiles.first { $0.key == key && $0.resolvedCutout.kind == .noCutout }
      : nil
    let knownNone =
      stated != nil || (reportedNotch == nil && catalogue?.noCutoutSources(for: key.modelIdentifier) != nil)
    profileID = stated?.id
    profileDigest = stated?.digest
    // a seed that states the absence keeps seed trust: only a non-seed statement or the catalogue is `measured`
    trust = stated?.status == .seed ? .seed : knownNone ? .measured(errorPixels: 0) : .systemReported
    // a display with no cut-out takes its corners from a profile that states it has none, when one is published
    corners =
      reportedNotch == nil
      ? profiles.first { $0.key == key && $0.resolvedCutout.kind == .noCutout && $0.panel?.corners != nil }?.panel?
        .corners : nil
    let panel = Rect<PanelPixels>(x: 0, y: 0, width: Double(geometry.panelWidth), height: Double(geometry.panelHeight))
    if let rect = reportedCutoutRectangle(notch: reportedNotch, geometry: geometry),
      let fitted = try? TopEdgeRectangle(rect, panel: panel)
    {
      outline = .rectangle(fitted.rect)
      cutout = .notch
    } else {
      outline = nil
      cutout = .none
    }
  }

  /// What the published data says about a model with no screen: a shape, or why there is none.
  public enum ModelAnswer: Sendable, Equatable {
    /// The model's shape, from a published profile, or `none` for a model stated to have no cut-out.
    case shape(ScreenShape)
    /// A model whose cut-out is stated or profiled, with no shape to give: a cut-out nobody has measured (no usable
    /// profile), or a stated absence of one for a model with no catalogued panel to size the shape by.
    case noProfile
    /// A catalogued model whose cut-out nobody has recorded: no profile of any kind and no expected kind in the
    /// catalogue. Not the same as a missing profile.
    case cutoutUnknown
    /// A model with no published profile and no catalogue row.
    case unknownModel

    /// The shape, nil for the other answers.
    public var shape: ScreenShape? {
      if case .shape(let shape) = self { return shape }
      return nil
    }
  }

  /// The shape of a model's built-in display from the published profiles, with no screen: for CI, tests, and Linux.
  /// `mode` is the framebuffer size in pixels (default: the panel's own), at 2 pixels per point.
  ///
  /// Without a shape the answer says why: `noProfile` for a model whose cut-out is stated or profiled but has no usable
  /// profile, `cutoutUnknown` for a catalogued one whose cut-out nobody has recorded, `unknownModel` for one neither
  /// profiled nor catalogued. Without a screen there is no reported rectangle to fall back to. The catalogue lists
  /// models, panels, and documentary expected kinds, never geometry; it supplies only a model's stated absence of a
  /// cut-out.
  public static func model(
    identifier id: String, mode: CGSize? = nil, allowSeed: Bool = SeedsFolder.answersByDefault
  ) -> ModelAnswer {
    answer(
      identifier: id, mode: mode, allowSeed: allowSeed, published: BundledProfiles.all,
      catalogue: BundledCatalogue.catalogue)
  }

  /// `model(identifier:mode:allowSeed:)` over the given `published` profiles and `catalogue`.
  package static func answer(
    identifier id: String, mode: CGSize?, allowSeed: Bool, published: [Profile], catalogue: ModelCatalogue?
  ) -> ModelAnswer {
    let ofModel = published.filter { $0.key.modelIdentifier == id }
    let usable = ofModel.filter { $0.status.isAuthoritative || (allowSeed && $0.status == .seed) }
    let outlined = usable.filter { [.notch, .hole].contains($0.resolvedCutout.kind) }
    if let best = mostTrusted(outlined) {
      let geometry = modelGeometry(panelWidth: best.key.panelWidth, panelHeight: best.key.panelHeight, mode: mode)
      return .shape(
        ScreenShape(
          key: best.key, geometry: geometry, reportedNotch: best.fingerprint.reportedNotch, profiles: outlined,
          allowSeed: allowSeed))
    }
    // a model stated to have no cut-out has the answer without an outline: `none`, `measured`. The stating profile is
    // a usable `none` profile, else the catalogue.
    if let stated = mostTrusted(usable.filter { $0.resolvedCutout.kind == .noCutout }) {
      return .shape(
        ScreenShape(
          key: stated.key,
          geometry: modelGeometry(panelWidth: stated.key.panelWidth, panelHeight: stated.key.panelHeight, mode: mode),
          reportedNotch: nil, profiles: [stated], allowSeed: allowSeed, catalogue: catalogue))
    }
    if let catalogue, catalogue.noCutoutSources(for: id) != nil, let panel = catalogue.model(id)?.panel {
      let key = ProfileKey(
        modelIdentifier: id, panelWidth: panel.width, panelHeight: panel.height, displayVendor: 0, displayProduct: 0)
      return .shape(
        ScreenShape(
          key: key, geometry: modelGeometry(panelWidth: panel.width, panelHeight: panel.height, mode: mode),
          reportedNotch: nil, profiles: [], allowSeed: allowSeed, catalogue: catalogue))
    }
    // a profile of any kind that is not usable (a seed with seeds off) still records the cut-out
    if !ofModel.isEmpty || catalogue?.statesCutout(for: id) == true { return .noProfile }
    return catalogue?.model(id) == nil ? .unknownModel : .cutoutUnknown
  }

  /// The shape of a model's built-in display, nil when there is none.
  @available(*, deprecated, message: "Use model(identifier:mode:allowSeed:), which says why there is no shape.")
  public static func model(_ id: String, mode: CGSize? = nil, allowSeed: Bool = SeedsFolder.answersByDefault)
    -> ScreenShape?
  {
    legacyShape(of: model(identifier: id, mode: mode, allowSeed: allowSeed))
  }

  /// The shape the deprecated `model(_:mode:allowSeed:)` gives for `answer`: nil for a model whose only usable profile
  /// states no cut-out, as before profiles could state that. A model the catalogue states has none keeps its shape.
  package static func legacyShape(of answer: ModelAnswer) -> ScreenShape? {
    guard let shape = answer.shape else { return nil }
    return shape.cutout == .none && shape.profileID != nil ? nil : shape
  }

  private static func modelGeometry(panelWidth: Int, panelHeight: Int, mode: CGSize?) -> DisplayGeometry {
    let width = mode.map { Int($0.width.rounded()) } ?? panelWidth
    let height = mode.map { Int($0.height.rounded()) } ?? panelHeight
    return DisplayGeometry(
      panelWidth: panelWidth, panelHeight: panelHeight, framebufferWidth: width, framebufferHeight: height,
      pointWidth: Double(width) / 2, pointHeight: Double(height) / 2)
  }

  /// Whether the screen has a cut-out: `cutout != .none`. Placement code needs no special case for a screen without
  /// one, because `safeAreaTop` is 0 there.
  public var hasCutout: Bool { cutout != .none }

  /// The height in points, from the top edge, that the cut-out takes out of the screen: the safe area under the top
  /// edge. 0 with no cut-out and for a hole that does not touch the top edge. For a notch it is the outline's bottom
  /// edge, which is the top inset macOS reports when no profile refines it; for a hole on the top edge, too.
  public var safeAreaTop: CGFloat {
    guard let bounds = outlinePath(outset: 0)?.bounds, bounds.y <= 1e-6 else { return 0 }
    return CGFloat(bounds.maxY)
  }

  /// Panel pixels per point, horizontally.
  private var pixelsPerPoint: Double { Double(geometry.panelWidth) / geometry.pointWidth }

  private var panel: Rect<PanelPixels> {
    Rect(x: 0, y: 0, width: Double(geometry.panelWidth), height: Double(geometry.panelHeight))
  }

  /// The outline grown by `outset` points (shrunk when negative), in points; nil with no cut-out, or when the offset
  /// cannot be made (such as shrinking past the outline).
  func outlinePath(outset: Double) -> DesignPath<DisplayPoints>? {
    guard let outline else { return nil }
    let distance = outset * pixelsPerPoint
    let path: DesignPath<PanelPixels>?
    switch outline {
    case .profile(let p):
      path = distance == 0 ? DesignPath(loops: [p.polygon]) : try? NotchContour(profile: p).offset(distance).path
    case .rectangle(let r):
      let shape = try? TopEdgeRectangle(r, panel: panel)
      path = distance == 0 ? shape.map { DesignPath(loops: [$0.corners]) } : try? shape?.offset(distance)
    }
    return path?.transformed(by: geometry.panelToPoints)
  }

  /// The band between the outline grown by `inner` and by `outer` points, in points; nil with no cut-out or out of
  /// range. Fill it with the nonzero rule.
  func ringPath(inner: Double, outer: Double) -> DesignPath<DisplayPoints>? {
    guard let outline, inner < outer else { return nil }
    let k = pixelsPerPoint
    let path: DesignPath<PanelPixels>?
    switch outline {
    case .profile(let p): path = try? NotchContour(profile: p).ring(inner: inner * k, outer: outer * k).path
    case .rectangle(let r): path = try? TopEdgeRectangle(r, panel: panel).ring(inner: inner * k, outer: outer * k)
    }
    return path?.transformed(by: geometry.panelToPoints)
  }

  /// The outline grown by `outset` points as closed polygons in points, from the screen's top-left, y down; curves are
  /// flattened. Empty with no cut-out, or when the offset cannot be made.
  public func cutoutOutline(outset: CGFloat = 0) -> [[CGPoint]] {
    outlinePath(outset: Double(outset)).map(polygons) ?? []
  }

  /// The visible area as closed polygons in points, from the screen's top-left, y down: the panel rectangle with its
  /// four corners rounded as the profile states them (square where it states a square corner or leaves one out,
  /// without a profile or corners, and for the reported rectangle; `unmeasuredCorners` names the corners nobody
  /// measured), and a notch, or a hole on the top edge, cut out of it. One clockwise loop (positive area in y down,
  /// as `cutoutOutline`); a hole inside the panel adds a second loop, counterclockwise, so the nonzero and even-odd
  /// rules both leave it out. A screen with no cut-out is the rounded rectangle alone. Corner arcs are sampled at most
  /// 0.25 panel pixels apart. Corner values are hand-fit: `trust` does not cover them.
  public func visibleOutline() -> [[CGPoint]] {
    visibleDesignPath().map(polygons) ?? []
  }

  func visibleDesignPath() -> DesignPath<DisplayPoints>? {
    var loops = [visibleLoop()]
    switch outline {
    case .profile(let p) where p.resolvedCutout.attachment == .interior: loops.append(p.polygon.reversed())
    case .rectangle(let r) where r.minY > 0:
      loops.append([
        Point(x: r.minX, y: r.minY), Point(x: r.minX, y: r.maxY), Point(x: r.maxX, y: r.maxY),
        Point(x: r.maxX, y: r.minY),
      ])
    default: break
    }
    return DesignPath(loops: loops).transformed(by: geometry.panelToPoints)
  }

  /// The outer loop in panel pixels: corners, then the top edge with the notch, clockwise.
  private func visibleLoop() -> [Point<PanelPixels>] {
    let w = panel.width
    let h = panel.height
    let c = corners
    var loop: [Point<PanelPixels>] = []
    /// Appends the curve of `corner` at `origin` (the panel corner), bending towards `dx` and `dy` (each 1 or -1, the
    /// inward directions), in increasing or decreasing parameter order.
    func arc(_ corner: PanelCorner?, at origin: Point<PanelPixels>, dx: Double, dy: Double, increasing: Bool) {
      // a square corner and one nobody measured are the panel corner itself
      guard let corner, corner.curve != .square else {
        loop.append(origin)
        return
      }
      let r = corner.radius
      let ry = corner.verticalRadius
      let curve = increasing ? quarterCurve(corner) : quarterCurve(corner).reversed()
      for u in curve { loop.append(Point(x: origin.x + dx * r * (1 - u.c), y: origin.y + dy * ry * (1 - u.s))) }
    }
    // top-left, from the left edge to the top edge
    arc(c?.topLeft, at: Point(x: 0, y: 0), dx: 1, dy: 1, increasing: true)
    loop += topEdgeNotch()
    arc(c?.topRight, at: Point(x: w, y: 0), dx: -1, dy: 1, increasing: false)
    arc(c?.bottomRight, at: Point(x: w, y: h), dx: -1, dy: -1, increasing: true)
    arc(c?.bottomLeft, at: Point(x: 0, y: h), dx: 1, dy: -1, increasing: false)
    return loop
  }

  /// The vertices after the top-left corner and before the top-right one: the cut-out merged into the top edge, in
  /// order left to right: a notch, or a hole of attachment `top-edge`. Empty without one on the top edge.
  private func topEdgeNotch() -> [Point<PanelPixels>] {
    switch outline {
    case .rectangle(let r) where r.minY <= 0:
      return [Point(x: r.minX, y: 0), Point(x: r.minX, y: r.maxY), Point(x: r.maxX, y: r.maxY), Point(x: r.maxX, y: 0)]
    case .profile(let p) where p.resolvedCutout.attachment == .topEdge:
      return mergedNotch(p.polygon)
    default:
      return []
    }
  }

  /// The ring between the outline grown by `inner` and by `outer` points, as closed polygons in points (nonzero fill).
  /// Empty with no cut-out, or when the distances are out of range.
  public func cutoutRingOutline(inner: CGFloat, outer: CGFloat) -> [[CGPoint]] {
    ringPath(inner: Double(inner), outer: Double(outer)).map(polygons) ?? []
  }

  /// The outline's bounding rectangle in AppKit global coordinates (origin at the main display's bottom-left, y up), for
  /// a window frame; `.zero` with no cut-out.
  public var cutoutRect: CGRect {
    guard let bounds = outlinePath(outset: 0)?.transformed(by: geometry.pointsToGlobal).bounds else { return .zero }
    return CGRect(x: bounds.x, y: bounds.y, width: bounds.width, height: bounds.height)
  }

  /// The share of each pixel of a screenshot of the whole screen at `width` × `height` pixels that the cut-out hides,
  /// as 8-bit alpha (255 = hidden), row-major from the top-left. All zero with no cut-out.
  public func coverageAlpha(width: Int, height: Int) -> [UInt8] {
    guard width > 0, height > 0 else { return [] }
    var bytes = [UInt8](repeating: 0, count: width * height)
    switch outline {
    case nil: break
    case .profile(let p):
      guard let raster = try? coverageRaster(p, mode: DisplayMode(width: width, height: height)) else { break }
      let b = raster.bounds
      for y in max(0, b.y)..<min(height, b.maxY) {
        for x in max(0, b.x)..<min(width, b.maxX) {
          bytes[y * width + x] = UInt8((raster.value(x: x, y: y) * 255).rounded())
        }
      }
    case .rectangle(let r):
      let sx = Double(width) / Double(geometry.panelWidth)
      let sy = Double(height) / Double(geometry.panelHeight)
      let x0 = r.minX * sx
      let x1 = r.maxX * sx
      let y0 = r.minY * sy
      let y1 = r.maxY * sy
      for y in max(0, Int(y0.rounded(.down)))..<min(height, Int(y1.rounded(.up))) {
        let h = min(y1, Double(y + 1)) - max(y0, Double(y))
        for x in max(0, Int(x0.rounded(.down)))..<min(width, Int(x1.rounded(.up))) {
          let w = min(x1, Double(x + 1)) - max(x0, Double(x))
          if w > 0 && h > 0 { bytes[y * width + x] = UInt8((min(1, w * h) * 255).rounded()) }
        }
      }
    }
    return bytes
  }
}

/// `outline` as a profile that is never written: status `reported`, the outline's notch as its contour, and its
/// four screen corners. Nil when it was read in a panel size other than `geometry`'s, or its notch makes no contour.
private func outlineProfile(_ outline: ScreenOutline, key: ProfileKey, geometry: DisplayGeometry) -> Profile? {
  let source = outline.source
  guard abs(source.frame.width * source.panelScale - Double(geometry.panelWidth)) <= 1,
    abs(source.frame.height * source.panelScale - Double(geometry.panelHeight)) <= 1
  else { return nil }
  func corner(_ piece: OutlinePiece) -> PanelCorner {
    switch piece.shape {
    case .square: .square
    case .circular(let r): .circular(radius: r)
    case .superellipse(let r, let n): .superellipse(radius: r, exponent: n)
    }
  }
  // sealed, as deriving geometry requires; the digest is never shown
  guard
    let profile = try? Profile(
      id: "", key: key, fingerprint: Fingerprint(reportedNotch: nil, scale: geometry.scale),
      contour: outline.notchContour.map { ContourVertex(x: $0.x, y: $0.y, sigma: nil) }, status: .reported,
      scope: .device,
      panel: PanelConstruction(
        corners: PanelCorners(
          topLeft: corner(outline.topLeft), topRight: corner(outline.topRight), bottomLeft: corner(outline.bottomLeft),
          bottomRight: corner(outline.bottomRight)))
    ).sealed()
  else { return nil }
  return (try? NotchContour(profile: profile)) == nil ? nil : profile
}

/// The most a corner arc's vertices are apart, in panel pixels.
private let maximumCornerSpacing = 0.25

/// The unit quarter curve `c^n + s^n = 1` of `corner` (n = 2 for a circular corner) as `(c, s)` pairs, from `(1, 0)` to
/// `(0, 1)`, with vertices at most `maximumCornerSpacing` panel pixels apart once scaled by the radius. Empty for a
/// square corner, which has no curve.
private func quarterCurve(_ corner: PanelCorner) -> [(c: Double, s: Double)] {
  let exponent: Double
  switch corner.curve {
  case .circular: exponent = 2
  case .superellipse(let n): exponent = n
  case .square: return []
  }
  let power = 2 / exponent
  func sample(_ count: Int) -> [(c: Double, s: Double)] {
    (0...count).map { i in
      let t = Double.pi / 2 * Double(i) / Double(count)
      return (c: i == count ? 0 : pow(cos(t), power), s: i == 0 ? 0 : pow(sin(t), power))
    }
  }
  let reach = max(corner.radius, corner.verticalRadius)
  var count = max(8, Int((Double.pi / 2 * reach / maximumCornerSpacing).rounded(.up)))
  var points = sample(count)
  // the parameter is not arc length for a superellipse: refine until every gap fits
  while count < 1 << 16 {
    let widest = zip(points, points.dropFirst()).map { a, b in hypot(a.c - b.c, a.s - b.s) }.max() ?? 0
    if widest * reach <= maximumCornerSpacing { break }
    count *= 2
    points = sample(count)
  }
  return points
}

/// The notch of a clockwise `contour` that runs along the top edge, as the vertices to put between the top edge's two
/// ends of the notch, left to right: the top edge's left end, the notch's own edge reversed, the right end. Empty when
/// the contour has no run on the top edge, or the run does not run left to right.
private func mergedNotch(_ contour: [Point<PanelPixels>]) -> [Point<PanelPixels>] {
  let n = contour.count
  func onTop(_ i: Int) -> Bool { contour[(i % n + n) % n].y <= 1e-9 }
  // the longest cyclic run of vertices on the top edge
  var best: (start: Int, length: Int)?
  for i in 0..<n where onTop(i) && !onTop(i - 1) {
    var length = 1
    while length < n && onTop(i + length) { length += 1 }
    if best == nil || length > best!.length { best = (i, length) }
  }
  guard let best, best.length < n else { return [] }
  let first = contour[best.start]
  let last = contour[(best.start + best.length - 1) % n]
  guard first.x < last.x else { return [] }
  let edge = (0..<(n - best.length)).map { contour[(best.start + best.length + $0) % n] }
  return [first] + edge.reversed() + [last]
}

/// The closed polygons of `path`, cubic curves flattened to 8 segments each.
private func polygons<Space: CoordinateSpace>(_ path: DesignPath<Space>) -> [[CGPoint]] {
  var loops: [[CGPoint]] = []
  var current: [CGPoint] = []
  for element in path.elements {
    switch element {
    case .move(let p):
      if !current.isEmpty { loops.append(current) }
      current = [CGPoint(x: p.x, y: p.y)]
    case .line(let p): current.append(CGPoint(x: p.x, y: p.y))
    case .cubic(let c1, let c2, let p):
      guard let start = current.last else { continue }
      for i in 1...8 {
        let t = Double(i) / 8
        let u = 1 - t
        let x = u * u * u * Double(start.x) + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * p.x
        let y = u * u * u * Double(start.y) + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * p.y
        current.append(CGPoint(x: x, y: y))
      }
    case .close:
      if !current.isEmpty { loops.append(current) }
      current = []
    }
  }
  if !current.isEmpty { loops.append(current) }
  return loops
}
