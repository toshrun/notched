// Two profiles of one display, compared: how far apart their outlines are, where, and by how much their width, height,
// lower corners, shoulders, and screen corners differ. The one comparison every tool uses: `notched compare-profiles`,
// `notched receive`, and the check that two published profiles of one display have an entry in `preferred.json`.
import Foundation
import NotchedCore

/// Two outlines of one display, measured against each other in panel pixels. The figures are the candidate's minus the
/// reference's.
public struct ProfileComparison: Equatable, Sendable {
  /// The largest distance, in panel pixels, at which two outlines agree: two units of one model differ by about a
  /// pixel.
  public static let agreementTolerance = 1.5

  /// One figure of both profiles, and the candidate's minus the reference's.
  public struct Figure: Equatable, Sendable {
    public let reference: Double
    public let candidate: Double
    public var difference: Double { candidate - reference }
  }

  /// A figure by name, nil when either profile does not state it.
  public struct Named: Equatable, Sendable {
    public let name: String
    public let figure: Figure?
  }

  public let reference: Profile
  public let candidate: Profile
  /// The largest distance between the two outlines, panel pixels: the symmetric Hausdorff distance, sampled at every
  /// vertex and edge midpoint of both.
  public let maxDistance: Double
  /// Where the largest distance is reached, on either outline; nil when the outlines are the same.
  public let at: Point<PanelPixels>?
  /// The part of the reference outline nearest `at`, in words, such as `left lower corner`; nil when `at` is.
  public let location: String?
  /// The width and height of each outline's bounding box.
  public let width: Figure
  public let height: Figure
  /// The radius of the lower corners and the shoulders of a notch, left then right: 1 / |mean curvature| of the first
  /// such segment on each side. Nil for a hole, and for a side that has none.
  public let lowerCorners: [Named]
  public let shoulders: [Named]
  /// The radius of each screen corner, topLeft, topRight, bottomLeft, bottomRight; nil when either profile does not
  /// state it. A square corner's radius is 0.
  public let screenCorners: [Named]

  /// Whether the outlines are at most `agreementTolerance` apart, read at 0.001 px as the JSON prints it.
  public var agrees: Bool { JSONValue.fixed(maxDistance) <= Self.agreementTolerance }
}

/// `candidate` measured against `reference`.
/// - Throws: `usage` naming both displays when the profiles are of different displays; `profile` when either has no
///   contour.
public func compareProfiles(_ reference: Profile, _ candidate: Profile) throws -> ProfileComparison {
  guard reference.key == candidate.key else {
    throw NotchedError(
      .usage,
      "profile \(reference.id) is for \(reference.key.described); profile \(candidate.id) is for \(candidate.key.described)"
    )
  }
  try requireContour(reference)
  try requireContour(candidate)
  let a = reference.polygon
  let b = candidate.polygon
  let far = farthestPoint([a], [b])
  // outlines the same at 0.001 px have no place where they differ
  let at = JSONValue.fixed(far.distance) > 0 ? far.point : nil
  let shapeA = contourShape(reference)
  let shapeB = contourShape(candidate)
  let location = at.map { p in
    let nearest = a.indices.min { a[$0].distance(to: p) < a[$1].distance(to: p) }
    let segment = nearest.flatMap { shapeA?.vertexSegments[$0] }
    return partName(segment, notch: reference.resolvedCutout.kind == .notch)
  }
  func box(_ pts: [Point<PanelPixels>]) -> (width: Double, height: Double) {
    let xs = pts.map(\.x)
    let ys = pts.map(\.y)
    return ((xs.max() ?? 0) - (xs.min() ?? 0), (ys.max() ?? 0) - (ys.min() ?? 0))
  }
  let (boxA, boxB) = (box(a), box(b))
  let notches = reference.resolvedCutout.kind == .notch && candidate.resolvedCutout.kind == .notch
  func radii(_ kind: CurveSegment.Kind) -> [ProfileComparison.Named] {
    [CurveSegment.Side.left, .right].map { side in
      let ra = notches ? segmentRadius(shapeA, kind, side) : nil
      let rb = notches ? segmentRadius(shapeB, kind, side) : nil
      return .init(name: side.rawValue, figure: pair(ra, rb))
    }
  }
  let cornersA = reference.panel?.corners?.named ?? []
  let cornersB = candidate.panel?.corners?.named ?? []
  let screenCorners = ["topLeft", "topRight", "bottomLeft", "bottomRight"].map { name in
    ProfileComparison.Named(
      name: name,
      figure: pair(
        cornersA.first { $0.name == name }?.corner?.radius, cornersB.first { $0.name == name }?.corner?.radius))
  }
  return ProfileComparison(
    reference: reference, candidate: candidate, maxDistance: far.distance, at: at, location: location,
    width: .init(reference: boxA.width, candidate: boxB.width),
    height: .init(reference: boxA.height, candidate: boxB.height), lowerCorners: radii(.corner),
    shoulders: radii(.shoulder), screenCorners: screenCorners)
}

private func pair(_ a: Double?, _ b: Double?) -> ProfileComparison.Figure? {
  guard let a, let b else { return nil }
  return .init(reference: a, candidate: b)
}

/// `profile`'s contour split into its segments as every tool reads them: a vertex within 0.05 px of the panel's top
/// edge lies on it. Nil when the contour is too short to segment.
public func contourShape(_ profile: Profile) -> ContourCurvature? {
  try? ContourCurvature(profile.polygon, topTolerance: 0.05)
}

/// 1 / |mean curvature| of the first segment of `kind` on `side`, px: a lower corner's or a shoulder's radius as
/// `notched compare-profiles` gives it; nil when there is none.
public func segmentRadius(_ shape: ContourCurvature?, _ kind: CurveSegment.Kind, _ side: CurveSegment.Side) -> Double? {
  guard let segment = shape?.segments.first(where: { $0.kind == kind && $0.side == side }),
    segment.meanCurvature != 0
  else { return nil }
  return 1 / abs(segment.meanCurvature)
}

/// A segment in words: `left lower corner`, `right shoulder`, `bottom`; `top edge` for a vertex on the panel's top
/// edge, which has no segment.
func partName(_ segment: CurveSegment?, notch: Bool) -> String {
  guard let segment else { return "top edge" }
  let side = segment.side.map { "\($0.rawValue) " } ?? ""
  switch segment.kind {
  case .corner: return side + (notch ? "lower corner" : "corner")
  case .shoulder: return side + "shoulder"
  case .side: return side + "side"
  case .bottom: return "bottom"
  case .straight: return "straight edge"
  }
}

// MARK: output

extension ProfileComparison {
  /// The comparison as JSON: `notched compare-profiles --json`.
  public var json: JSONValue {
    func ref(_ p: Profile) -> JSONValue {
      .object([
        "profile": .string(p.id), "digest": .string(p.digest), "status": .string(p.status.rawValue),
        "authoritative": .bool(p.status.isAuthoritative),
      ])
    }
    func figure(_ f: Figure?) -> JSONValue {
      guard let f else { return .null }
      return .object([
        "reference": .number(f.reference), "candidate": .number(f.candidate), "difference": .number(f.difference),
      ])
    }
    func named(_ list: [Named]) -> JSONValue {
      .object(Dictionary(uniqueKeysWithValues: list.map { ($0.name, figure($0.figure)) }))
    }
    return .object([
      "ok": .bool(true), "agrees": .bool(agrees), "tolerance": .number(Self.agreementTolerance),
      "maxDistance": .number(maxDistance),
      "at": at.map { JSONValue.object(["x": .number($0.x), "y": .number($0.y)]) } ?? .null,
      "where": location.map(JSONValue.string) ?? .null, "reference": ref(reference), "candidate": ref(candidate),
      "width": figure(width), "height": figure(height), "lowerCorners": named(lowerCorners),
      "shoulders": named(shoulders), "screenCorners": named(screenCorners),
    ])
  }

  /// The comparison as text: `notched compare-profiles`. The first line says whether they agree, and where they are
  /// farthest apart.
  public var text: String {
    func n(_ v: Double) -> String { String(format: "%.3f", JSONValue.fixed(v) + 0) }
    func d(_ v: Double) -> String { String(format: "%+.3f", JSONValue.fixed(v) + 0) }
    func line(_ label: String, _ f: Figure?) -> String {
      guard let f else { return "\(label): not stated by both" }
      return "\(label): \(n(f.reference)) against \(n(f.candidate)) px (\(d(f.difference)))"
    }
    func p(_ x: Profile) -> String { "\(x.id) (\(x.status.rawValue))" }
    let verdict = agrees ? "agrees" : "disagrees"
    let place = location.map { " at the \($0)" } ?? ""
    let head = [
      "\(verdict): largest distance \(n(maxDistance)) px\(place); tolerance \(n(Self.agreementTolerance)) px",
      "reference: \(p(reference))", "candidate: \(p(candidate))", line("width", width), line("height", height),
    ]
    let radii =
      lowerCorners.map { line("\($0.name) lower corner radius", $0.figure) }
      + shoulders.map { line("\($0.name) shoulder radius", $0.figure) }
      + screenCorners.map { line("screen corner \($0.name) radius", $0.figure) }
    return (head + radii).joined(separator: "\n")
  }
}

// MARK: preferred.json

/// Whether two published profiles of one display need an entry in `preferred.json` to say which is used: when they are
/// of equal status, since the date no longer decides, or when their outlines disagree. Two profiles without a contour
/// (cut-out kind none) are compared by status alone.
public func needsPreferredEntry(_ a: Profile, _ b: Profile) throws -> Bool {
  if a.status == b.status { return true }
  guard !a.contour.isEmpty, !b.contour.isEmpty, a.resolvedCutout.kind != .noCutout, b.resolvedCutout.kind != .noCutout
  else { return false }
  return try !compareProfiles(a, b).agrees
}

/// What is wrong with the `preferred` entries for the `published` profiles, one line each; empty when nothing is. An
/// entry must name a published profile, at most one per display; a display with two profiles that need an entry
/// (`needsPreferredEntry`) must have one.
public func preferredProblems(published: [Profile], preferred: Set<String>) throws -> [String] {
  var problems: [String] = []
  let ids = Set(published.map(\.id))
  for id in preferred.sorted() where !ids.contains(id) {
    problems.append("preferred.json names \(id), which is not a published profile")
  }
  var keys: [ProfileKey] = []
  for p in published where !keys.contains(p.key) { keys.append(p.key) }
  for key in keys {
    let ofKey = published.filter { $0.key == key }
    let named = ofKey.filter { preferred.contains($0.id) }.map(\.id)
    if named.count > 1 {
      problems.append(
        "preferred.json names \(named.joined(separator: " and ")), two profiles of display \(key.modelIdentifier)")
    }
    guard named.isEmpty else { continue }
    for i in ofKey.indices {
      for j in ofKey.indices where j > i {
        let (a, b) = (ofKey[i], ofKey[j])
        guard try needsPreferredEntry(a, b) else { continue }
        if a.status == b.status {
          problems.append(
            "display \(key.modelIdentifier) has \(a.id) and \(b.id) at status \(a.status.rawValue) and no entry in preferred.json"
          )
        } else {
          let c = try compareProfiles(a, b)
          problems.append(
            "display \(key.modelIdentifier): \(a.id) and \(b.id) disagree by \(String(format: "%.3f", c.maxDistance)) px at the \(c.location ?? "outline"), and preferred.json has no entry"
          )
        }
      }
    }
  }
  return problems
}
