// Profile validation: the schema, then the rules a schema cannot express.

/// The result of validating one profile document.
public struct ProfileReport: Equatable, Sendable {
  /// Schema violations, then semantic problems; empty when the profile is valid.
  public var problems: [String]
  /// The decoded profile when the document matched the schema.
  public var profile: Profile?
  public var ok: Bool { problems.isEmpty }
}

/// Largest gap allowed between consecutive contour vertices, the closing edge included.
public let maximumContourSpacing = 0.25

/// Validates a profile document against `schema/profile.schema.json` and the semantic rules:
/// - the digest matches the canonical serialisation;
/// - the contour, when there is one, is closed by its last edge, spaced at most 0.25 px, clockwise as seen on the
///   panel (positive area in y-down coordinates), simple (no edge crosses another), and inside the panel;
/// - `cutout` and `panel` need schema 0.4 (`cutout-needs-schema-0.4`, `panel-needs-schema-0.4`), and `panel.corners`
///   schema 0.5 (`corners-need-schema-0.5`);
/// - a cut-out of kind `none` needs schema 0.5: in an earlier schema it is refused (`cutout-none-refused`), as a profile
///   was physical geometry only. Its shape is checked in every schema: no contour and no coverage
///   (`cutout-none-has-contour`), status `reported` (`cutout-none-not-reported`), and `reported` measurements alone,
///   with no observer record or parallax (`cutout-none-evidence`);
/// - a `macos-bezel-path` measurement needs schema 0.6 (`bezel-path-needs-schema-0.6`); it is what macOS reports, so
///   it never raises a status above `seed`, and a profile whose only measurement it is stays `reported`
///   (`bezel-path-alone-is-reported`); it carries the fit of each piece of the outline, and no other method does
///   (`bezel-path-fits-missing`, `fits-need-bezel-path`, `bezel-path-fit-invalid`);
/// - a corner reaches at most half the panel's width and half its height, and two corners on one edge together
///   are at most that edge's length (`corner-radius-too-large`; a square corner and one left out reach 0);
/// - a square corner, a corner left out of `panel.corners`, and a panel without technology need schema 0.7
///   (`square-corner-needs-schema-0.7`, `unmeasured-corner-needs-schema-0.7`,
///   `panel-without-technology-needs-schema-0.7`); a square corner has no radius or exponent
///   (`square-corner-has-radius`), a corner's curve is circular, superellipse or square (`corner-curve-unknown`), and
///   `corners` states at least one corner (`corners-empty`), named from the document when it does not decode;
/// - a notch or hole has a contour (`contour-missing`) that meets the panel as its attachment says: a vertex on the
///   top edge for `top-edge`, every vertex inside the border for `interior` (`cutout-attachment-mismatch`, checked
///   only when the profile states a cutout);
/// - each vernier calibration of an observer record names its `configuration` as a probe id: 1 to 64 letters, digits,
///   `-` and `_` (`configuration-not-a-probe-id`), which the schema states too;
/// - coverage pixels lie inside the panel, each listed once;
/// - schema 0.2 has no `hand-fit` method and no vertex without a sigma;
/// - a status above `seed` needs a measurement by a camera or observer method, so a hand fit stays a seed;
/// - `measured` and above carry a measurement by a reduction method, a sigma at every vertex, and every error figure
///   for it;
/// - `corroborated` and above by camera methods needs sessions on two or more dates, or both camera methods
///   (`corroborated-camera-independence`); by observer methods, both tasks on two or more dates;
/// - a status above `seed` by an observer method needs a panel subpixel layout named `rgb-stripe` or `bgr-stripe` and
///   verified by a photo (`observer-layout-unverified`);
/// - `validated` needs `instrumentVerification` `artefact` (`validated-needs-artefact`).
public func validateProfile(_ document: JSONValue) throws -> ProfileReport {
  let schema = try JSONSchema(try JSONValue.parse(profileSchemaText))
  let violations = try schema.validate(document)
  guard violations.isEmpty else {
    // the named cut-out rules first, when the document still decodes, so a fault the schema also states keeps its
    // name; the corner rules read the document itself, as a corner the schema refuses may not decode. The other
    // semantic rules assume a schema-valid document (coverage indices, contour bounds)
    let decoded = try? Profile.decode(document)
    let named =
      (decoded.map(cutoutProblems) ?? []) + (decoded.map(configurationProblems) ?? [])
      + cornerDocumentProblems(document)
    return ProfileReport(problems: named + violations.map(\.description), profile: nil)
  }
  let profile = try Profile.decode(document)
  return ProfileReport(problems: semanticProblems(profile), profile: profile)
}

public func validateProfile(bytes: [UInt8]) throws -> ProfileReport {
  do {
    return try validateProfile(JSONValue.parse(bytes))
  } catch let e as JSONParseError {
    return ProfileReport(problems: [e.description], profile: nil)
  }
}

/// `configuration-not-a-probe-id` for each vernier calibration whose `configuration` is not a probe id: 1 to 64
/// letters, digits, `-` and `_`, as the schema's pattern states. The value itself is not repeated, as it is input.
func configurationProblems(_ p: Profile) -> [String] {
  let allowed = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_".unicodeScalars
  let vernier = p.observer?.vernier ?? []
  return vernier.indices.compactMap { i in
    let scalars = vernier[i].configuration.unicodeScalars
    if (1...64).contains(scalars.count) && scalars.allSatisfy(allowed.contains) { return nil }
    return "configuration-not-a-probe-id: vernierCalibration[\(i)].configuration is not 1 to 64 letters, digits, - or _"
  }
}

/// The semantic rules alone, for a decoded profile; `validateProfile` runs these after the schema.
public func semanticProblems(_ p: Profile) -> [String] {
  var out: [String] = []
  do {
    let computed = try p.computedDigest()
    if computed != p.digest { out.append("digest is \(p.digest), the content hashes to \(computed)") }
  } catch {
    out.append("the profile cannot be written in canonical form: \(error)")
  }
  let pts = p.polygon
  let w = Double(p.key.panelWidth)
  let h = Double(p.key.panelHeight)
  out += cutoutProblems(p)
  out += configurationProblems(p)
  out += cornerProblems(p)
  for (i, a) in pts.enumerated() {
    let b = pts[(i + 1) % pts.count]
    let gap = a.distance(to: b)
    if gap > maximumContourSpacing + 1e-9 {
      out.append(
        "contour vertices \(i) and \((i + 1) % pts.count) are \(gap) px apart, more than \(maximumContourSpacing)")
      break
    }
    if gap == 0 {
      out.append("contour vertex \(i) repeats the next one")
      break
    }
  }
  // The orientation and crossing checks assume vertices on the panel: a vertex far beyond it would overflow the
  // crossing grid's integer cells or allocate a grid the size of its coordinates.
  if let outside = pts.firstIndex(where: { !($0.x >= 0 && $0.y >= 0 && $0.x <= w && $0.y <= h) }) {
    out.append("contour vertex \(outside) lies outside the \(p.key.panelWidth)×\(p.key.panelHeight) panel")
  } else if !pts.isEmpty {
    if signedArea(pts) <= 0 { out.append("contour is not clockwise as seen on the panel (its area is not positive)") }
    if let (i, j) = firstCrossing(pts) { out.append("contour edges \(i) and \(j) cross") }
  }
  if let coverage = p.coverage {
    var seen = Set<[Int]>()
    for c in coverage {
      if c.x < 0 || c.y < 0 || c.x >= p.key.panelWidth || c.y >= p.key.panelHeight {
        out.append("coverage pixel (\(c.x), \(c.y)) lies outside the panel")
        break
      }
      if !seen.insert([c.x, c.y]).inserted {
        out.append("coverage pixel (\(c.x), \(c.y)) is listed twice")
        break
      }
    }
  }
  if schemaPrecedes(p.schema, Profile.handFitSchemaVersion) {
    if p.measurements.contains(where: { $0.method == .handFit }) {
      out.append("schema \(p.schema) has no hand-fit method; it needs schema \(Profile.handFitSchemaVersion)")
    }
    if p.contour.contains(where: { $0.sigma == nil }) {
      out.append("schema \(p.schema) needs a sigma at every contour vertex")
    }
  }
  let observerMethods = p.measurements.filter { $0.method.isObserver }
  if !observerMethods.isEmpty && p.observer == nil { out.append("observer methods need an observer record") }
  if observerMethods.isEmpty && p.observer != nil { out.append("an observer record needs an observer method") }
  if p.status > .seed {
    if !p.measurements.contains(where: { $0.method.isReduction }) {
      out.append(
        "status \(p.status.rawValue) needs a measurement by a camera or observer method; a hand fit stays a seed")
    }
    if p.contour.contains(where: { $0.sigma == nil }) {
      out.append("status \(p.status.rawValue) needs a sigma at every contour vertex")
    }
    if p.error.contourMax95Straight == nil || p.error.contourMax95Corner == nil {
      out.append("status \(p.status.rawValue) needs contourMax95Straight and contourMax95Corner")
    }
    if p.coverage != nil && p.error.coverageRMS == nil {
      out.append("status \(p.status.rawValue) with coverage needs coverageRMS")
    }
    if p.evidenceDigest == nil { out.append("status \(p.status.rawValue) needs an evidenceDigest") }
  }
  if p.status > .seed && !observerMethods.isEmpty {
    if p.panel?.subpixelLayout?.liftsObserverCap != true {
      out.append(
        "observer-layout-unverified: status \(p.status.rawValue) by an observer method needs a panel subpixel layout, rgb-stripe or bgr-stripe, verified by a photo"
      )
    }
  }
  if p.status >= .corroborated && p.measurements.count < 2 {
    out.append("status \(p.status.rawValue) needs at least two measurements")
  }
  if p.status >= .corroborated && !observerMethods.isEmpty {
    let methods = Set(observerMethods.map(\.method))
    let dates = Set(observerMethods.map(\.date))
    if methods.count < 2 || dates.count < 2 {
      out.append("status \(p.status.rawValue) by the observer method needs both tasks on two or more dates")
    }
    if p.observer?.canCorroborate == false {
      out.append("status \(p.status.rawValue): the observer's calibration does not allow corroboration")
    }
  }
  let cameraMeasurements = p.measurements.filter { $0.method == .edgeIntegration || $0.method == .photometry }
  if p.status >= .corroborated && observerMethods.isEmpty {
    let methods = Set(cameraMeasurements.map(\.method))
    let dates = Set(cameraMeasurements.map(\.date))
    if methods.count < 2 && dates.count < 2 {
      out.append(
        "corroborated-camera-independence: status \(p.status.rawValue) by camera methods needs two camera sessions on different dates, or both camera methods"
      )
    }
  }
  if p.status == .validated && p.instrumentVerification != .artefact {
    out.append(
      "validated-needs-artefact: status validated needs instrumentVerification artefact, the method's error confirmed against an artefact of known shape"
    )
  }
  return out
}

/// Whether schema version `a` is older than `b`, by the order of `Profile.supportedSchemaVersions`.
private func schemaPrecedes(_ a: String, _ b: String) -> Bool {
  let order = Profile.supportedSchemaVersions
  guard let i = order.firstIndex(of: a), let j = order.firstIndex(of: b) else { return false }
  return i < j
}

/// The rules on `cutout`, `panel`, and how the contour agrees with them. Each problem is `"<name>: <sentence>"`.
private func cutoutProblems(_ p: Profile) -> [String] {
  var out: [String] = []
  if p.cutout != nil && schemaPrecedes(p.schema, Profile.cutoutSchemaVersion) {
    out.append(
      "cutout-needs-schema-0.4: schema \(p.schema) has no cutout; it needs schema \(Profile.cutoutSchemaVersion)")
  }
  if p.panel != nil && schemaPrecedes(p.schema, Profile.cutoutSchemaVersion) {
    out.append(
      "panel-needs-schema-0.4: schema \(p.schema) has no panel; it needs schema \(Profile.cutoutSchemaVersion)")
  }
  if p.panel?.corners != nil && schemaPrecedes(p.schema, Profile.cornersSchemaVersion) {
    out.append(
      "corners-need-schema-0.5: schema \(p.schema) has no panel corners; it needs schema \(Profile.cornersSchemaVersion)"
    )
  }
  out += cornerKindsSchemaProblems(p)
  if p.measurements.contains(where: { $0.method == .macosBezelPath })
    && schemaPrecedes(p.schema, Profile.bezelPathSchemaVersion)
  {
    out.append(
      "bezel-path-needs-schema-0.6: schema \(p.schema) has no macos-bezel-path method; it needs schema \(Profile.bezelPathSchemaVersion)"
    )
  }
  out += bezelFitProblems(p)
  if !p.measurements.isEmpty, p.measurements.allSatisfy({ $0.method == .macosBezelPath }), p.status != .reported {
    out.append(
      "bezel-path-alone-is-reported: status \(p.status.rawValue) needs a measurement besides macos-bezel-path; what macOS reports stays reported"
    )
  }
  let cutout = p.resolvedCutout
  if cutout.kind == .noCutout {
    if schemaPrecedes(p.schema, Profile.cornersSchemaVersion) {
      out.append(
        "cutout-none-refused: schema \(p.schema) does not state a cut-out of kind none; it needs schema \(Profile.cornersSchemaVersion)"
      )
    }
    if !p.contour.isEmpty || !(p.coverage ?? []).isEmpty {
      out.append("cutout-none-has-contour: a cut-out of kind none has no contour and no coverage")
    }
    if p.status != .reported {
      out.append("cutout-none-not-reported: a cut-out of kind none has status reported, not \(p.status.rawValue)")
    }
    if p.measurements.isEmpty || p.measurements.contains(where: { $0.method != .reported })
      || p.observer != nil || p.parallax != nil
    {
      out.append(
        "cutout-none-evidence: a cut-out of kind none rests on a reported measurement alone, with no observer record or parallax"
      )
    }
    return out
  }
  if p.contour.isEmpty {
    out.append("contour-missing: a cut-out of kind \(cutout.kind.rawValue) needs a contour")
  } else if let attachment = p.cutout?.attachment {
    let w = Double(p.key.panelWidth)
    let h = Double(p.key.panelHeight)
    switch attachment {
    case .topEdge:
      if !p.contour.contains(where: { $0.y == 0 }) {
        out.append("cutout-attachment-mismatch: attachment top-edge needs a contour vertex on the panel's top edge")
      }
    case .interior:
      if p.contour.contains(where: { $0.x <= 0 || $0.y <= 0 || $0.x >= w || $0.y >= h }) {
        out.append(
          "cutout-attachment-mismatch: attachment interior needs every contour vertex inside the panel's border")
      }
    }
  }
  return out
}

/// What only schema 0.7 allows, named in a profile written in an older schema that allows the block it sits in: a
/// square corner and a corner left out (in schema 0.5 and 0.6, where `corners` was first allowed), and a panel without
/// technology (in schema 0.4 to 0.6, where `panel` was first allowed). An older schema is named by the earlier rule.
private func cornerKindsSchemaProblems(_ p: Profile) -> [String] {
  guard let panel = p.panel, schemaPrecedes(p.schema, Profile.cornerKindsSchemaVersion) else { return [] }
  let version = Profile.cornerKindsSchemaVersion
  var out: [String] = []
  if let corners = panel.corners, !schemaPrecedes(p.schema, Profile.cornersSchemaVersion) {
    if corners.hasASquareCorner {
      out.append(
        "square-corner-needs-schema-0.7: schema \(p.schema) has no square corner; it needs schema \(version)")
    }
    if corners.leavesACornerOut && !corners.isEmpty {
      out.append(
        "unmeasured-corner-needs-schema-0.7: schema \(p.schema) states all four corners; leaving one out needs schema \(version)"
      )
    }
  }
  if panel.technology == nil && !schemaPrecedes(p.schema, Profile.cutoutSchemaVersion) {
    out.append(
      "panel-without-technology-needs-schema-0.7: schema \(p.schema) needs the panel's technology; a panel without it needs schema \(version)"
    )
  }
  return out
}

/// The names of the four corners in `panel.corners`.
private let cornerNames = PanelCorners().named.map(\.name)

/// `corners-empty`, for a document and a profile built in memory alike.
private let cornersEmptyProblem =
  "corners-empty: panel.corners states no corner; leave out the block, or state at least one corner"

/// `square-corner-has-radius` for corner `name`, for a document and a profile built in memory alike.
private func squareCornerHasRadiusProblem(_ name: String) -> String {
  "square-corner-has-radius: corner \(name) is square and has a radius or exponent"
}

/// The corner rules read from a document the schema refused, which may not decode: a `corners` object that states no
/// corner (`corners-empty`), a square corner with a radius or exponent (`square-corner-has-radius`), and a corner whose
/// curve is missing or not circular, superellipse or square, or that is not an object (`corner-curve-unknown`).
private func cornerDocumentProblems(_ document: JSONValue) -> [String] {
  guard let corners = document["panel"]?["corners"]?.objectValue else { return [] }
  var out: [String] = []
  if !cornerNames.contains(where: { corners[$0] != nil }) {
    out.append(cornersEmptyProblem)
  }
  for name in cornerNames {
    guard let corner = corners[name] else { continue }
    guard corner.objectValue != nil else {
      out.append("corner-curve-unknown: corner \(name) is not an object, so it has no curve")
      continue
    }
    let curve = corner["curve"]?.stringValue
    if curve == "square" && (corner["radius"] != nil || corner["radiusY"] != nil || corner["exponent"] != nil) {
      out.append(squareCornerHasRadiusProblem(name))
    }
    if !["circular", "superellipse", "square"].contains(curve) {
      let found =
        curve.map { "curve \($0)" } ?? (corner["curve"] == nil ? "curve missing" : "a curve that is not a string")
      out.append("corner-curve-unknown: corner \(name) has \(found), not circular, superellipse or square")
    }
  }
  return out
}

/// The rules on a `macos-bezel-path` measurement's `fits`: present for that method and for no other
/// (`bezel-path-fits-missing`, `fits-need-bezel-path`), and for each piece a finite radius above 0 and, for a
/// superellipse, an exponent above 2 and at most 8, as a corner's; a square piece has no radius; and a finite deviation
/// of at least 0 (`bezel-path-fit-invalid`). The schema states the same for a document; this also holds a profile built
/// in memory.
private func bezelFitProblems(_ p: Profile) -> [String] {
  var out: [String] = []
  for m in p.measurements {
    guard m.method == .macosBezelPath else {
      if m.fits != nil {
        out.append("fits-need-bezel-path: a \(m.method.rawValue) measurement has fits; only macos-bezel-path has")
      }
      continue
    }
    guard let fits = m.fits else {
      out.append("bezel-path-fits-missing: a macos-bezel-path measurement needs the fit of each piece of the outline")
      continue
    }
    for (name, fit) in fits.named {
      var faults: [String] = []
      if !(fit.deviation.isFinite && fit.deviation >= 0) {
        faults.append("deviation \(fit.deviation) is not 0 or more")
      }
      switch fit.curve {
      case .square:
        if fit.radius != 0 { faults.append("is square and has radius \(fit.radius)") }
      case .circular:
        if !(fit.radius.isFinite && fit.radius > 0) { faults.append("radius \(fit.radius) is not above 0") }
      case .superellipse(let exponent):
        if !(fit.radius.isFinite && fit.radius > 0) { faults.append("radius \(fit.radius) is not above 0") }
        if !(exponent > 2 && exponent <= 8) { faults.append("exponent \(exponent) is not above 2 and at most 8") }
      }
      for fault in faults { out.append("bezel-path-fit-invalid: piece \(name) \(fault)") }
    }
  }
  return out
}

/// The rules on `panel.corners`: at least one corner is stated (`corners-empty`); a square corner has radius 0 and no
/// `radiusY` (`square-corner-has-radius`); each corner reaches at most half the panel's width along the top or bottom
/// edge and half its height along the side edge (`radiusY` when stated, else `radius`), and the two corners on an edge
/// together at most that edge's length, a square corner and one left out reaching 0. The schema states the first two
/// for a document; this also holds a profile built in memory.
private func cornerProblems(_ p: Profile) -> [String] {
  guard let c = p.panel?.corners else { return [] }
  let w = Double(p.key.panelWidth)
  let h = Double(p.key.panelHeight)
  var out: [String] = []
  if c.isEmpty {
    out.append(cornersEmptyProblem)
  }
  for case (let name, let corner?) in c.named
  where corner.curve == .square && (corner.radius != 0 || corner.radiusY != nil) {
    out.append(squareCornerHasRadiusProblem(name))
  }
  /// How far `corner` reaches along the top or bottom edge and along the side edge.
  func reach(_ corner: PanelCorner?) -> (along: Double, side: Double) {
    guard let corner, corner.curve != .square else { return (0, 0) }
    return (corner.radius, corner.verticalRadius)
  }
  for case (let name, let corner?) in c.named where reach(corner).along > w / 2 || reach(corner).side > h / 2 {
    let radii =
      corner.radiusY == nil ? "radius \(corner.radius) px" : "radii \(corner.radius) × \(corner.verticalRadius) px"
    out.append(
      "corner-radius-too-large: corner \(name) has \(radii), more than half the \(p.key.panelWidth)×\(p.key.panelHeight) panel's width or height"
    )
  }
  let edges: [(String, Double, Double, Double)] = [
    ("top", reach(c.topLeft).along, reach(c.topRight).along, w),
    ("bottom", reach(c.bottomLeft).along, reach(c.bottomRight).along, w),
    ("left", reach(c.topLeft).side, reach(c.bottomLeft).side, h),
    ("right", reach(c.topRight).side, reach(c.bottomRight).side, h),
  ]
  for (name, a, b, length) in edges where a + b > length {
    out.append("corner-radius-too-large: the corners on the \(name) edge total \(a + b) px, more than its \(length) px")
  }
  return out
}

/// Shoelace area in y-down coordinates: positive for a contour clockwise as seen on screen.
public func signedArea<Space>(_ pts: [Point<Space>]) -> Double {
  var s = 0.0
  for i in pts.indices {
    let a = pts[i]
    let b = pts[(i + 1) % pts.count]
    s += a.x * b.y - b.x * a.y
  }
  return s / 2
}

/// The largest coordinate magnitude `firstCrossing` buckets; beyond any panel, and small enough that every grid cell
/// index fits an `Int32`.
let crossingCoordinateLimit = 1e6

/// The first pair of non-adjacent edges that intersect, by edge index (edge i joins vertex i to i + 1); nil when the
/// closed polyline is simple, and nil without a search when a coordinate is not finite or lies beyond
/// `crossingCoordinateLimit` (such a contour fails the panel check first). Buckets edges on a grid, so the cost grows
/// with the number of nearby edge pairs.
func firstCrossing<Space>(_ pts: [Point<Space>]) -> (Int, Int)? {
  let n = pts.count
  guard n >= 4 else { return nil }
  guard pts.allSatisfy({ abs($0.x) <= crossingCoordinateLimit && abs($0.y) <= crossingCoordinateLimit }) else {
    return nil
  }
  let cell = 2.0
  var grid: [Int64: [Int]] = [:]
  func key(_ cx: Int, _ cy: Int) -> Int64 { Int64(cx) << 32 ^ Int64(UInt32(bitPattern: Int32(truncatingIfNeeded: cy))) }
  for i in 0..<n {
    let a = pts[i]
    let b = pts[(i + 1) % n]
    let x0 = Int((min(a.x, b.x) / cell).rounded(.down))
    let x1 = Int((max(a.x, b.x) / cell).rounded(.down))
    let y0 = Int((min(a.y, b.y) / cell).rounded(.down))
    let y1 = Int((max(a.y, b.y) / cell).rounded(.down))
    for cx in x0...x1 { for cy in y0...y1 { grid[key(cx, cy), default: []].append(i) } }
  }
  var best: (Int, Int)?
  for edges in grid.values {
    for (ai, i) in edges.enumerated() {
      for j in edges[(ai + 1)...] {
        let lo = min(i, j)
        let hi = max(i, j)
        if hi - lo <= 1 || (lo == 0 && hi == n - 1) { continue }
        if segmentsCross(pts[lo], pts[(lo + 1) % n], pts[hi], pts[(hi + 1) % n]) {
          if best == nil || (lo, hi) < best! { best = (lo, hi) }
        }
      }
    }
  }
  return best
}

private func segmentsCross<Space>(_ p: Point<Space>, _ q: Point<Space>, _ r: Point<Space>, _ s: Point<Space>) -> Bool {
  func orient(_ a: Point<Space>, _ b: Point<Space>, _ c: Point<Space>) -> Double {
    (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
  }
  let d1 = orient(r, s, p)
  let d2 = orient(r, s, q)
  let d3 = orient(p, q, r)
  let d4 = orient(p, q, s)
  if ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0)) { return true }
  func onSegment(_ a: Point<Space>, _ b: Point<Space>, _ c: Point<Space>) -> Bool {
    min(a.x, b.x) <= c.x && c.x <= max(a.x, b.x) && min(a.y, b.y) <= c.y && c.y <= max(a.y, b.y)
  }
  if d1 == 0 && onSegment(r, s, p) { return true }
  if d2 == 0 && onSegment(r, s, q) { return true }
  if d3 == 0 && onSegment(p, q, r) { return true }
  if d4 == 0 && onSegment(p, q, s) { return true }
  return false
}
