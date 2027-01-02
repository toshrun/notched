// Profiles made from another in memory, for tests that compare two outlines of one display. Not measurements.
import Foundation
import NotchedCore
import NotchedDesign

/// `profile` with the vertices off the panel's top edge whose segment `part` picks moved outward, along the contour's
/// outward normal, and given `id`, `date`, and `status`, then sealed again. Each run of picked vertices moves by
/// `distance` at its middle and less towards its ends, as a half sine, so the outline stays joined; with `bump` false
/// every picked vertex moves by `distance`. No vertex moves above the panel's top edge.
public func movedOutward(
  _ profile: Profile, by distance: Double, id: String, date: String = "2026-12-01", status: ProfileStatus? = nil,
  bump: Bool = true, where part: (CurveSegment) -> Bool = { _ in true }
) throws -> Profile {
  let pts = profile.polygon
  let shape = try ContourCurvature(pts, topTolerance: 0.05)
  let n = pts.count
  let picked = (0..<n).map { i in shape.vertexSegments[i].map(part) ?? false }
  // each picked vertex's place in its run, and the run's length
  var weight = [Double](repeating: 0, count: n)
  var i = 0
  while i < n {
    guard picked[i] else {
      i += 1
      continue
    }
    var j = i
    while j + 1 < n, picked[j + 1] { j += 1 }
    let count = j - i + 1
    for k in 0..<count {
      weight[i + k] = bump ? sin(Double.pi * (Double(k) + 0.5) / Double(count)) : 1
    }
    i = j + 1
  }
  var p = profile
  p.contour = (0..<n).map { i in
    let v = profile.contour[i]
    guard weight[i] > 0 else { return v }
    let a = pts[(i + n - 1) % n]
    let b = pts[(i + 1) % n]
    let (dx, dy) = (b.x - a.x, b.y - a.y)
    let l = (dx * dx + dy * dy).squareRoot()
    guard l > 0 else { return v }
    let d = distance * weight[i]
    return ContourVertex(x: v.x + d * dy / l, y: max(0, v.y - d * dx / l), sigma: v.sigma)
  }
  p.id = id
  if let status {
    p.status = status
    if status >= .measured {
      p.error = ProfileError(contourMax95Straight: 0.5, contourMax95Corner: 1)
      p.measurements = [Measurement(method: .edgeIntegration, version: "0.0.0", date: date, contributor: "test")]
      p.evidenceDigest = SHA256.hash(Array("evidence".utf8)).prefixed
    }
  }
  p.measurements = p.measurements.map { m in
    var m = m
    m.date = date
    return m
  }
  return try p.sealed()
}

/// The mean x of the vertices `part` picks, to check which side a test moved.
public func meanX(of profile: Profile, where part: (CurveSegment) -> Bool) throws -> Double {
  let pts = profile.polygon
  let shape = try ContourCurvature(pts, topTolerance: 0.05)
  let xs = pts.indices.filter { shape.vertexSegments[$0].map(part) ?? false }.map { pts[$0].x }
  return xs.reduce(0, +) / Double(max(1, xs.count))
}

/// `profile` with an observer vernier measurement and an observer summary whose one vernier calibration names
/// `configuration`, sealed again so its digest is valid: a fixture for the rule on that field.
public func withObserver(_ profile: Profile, configuration: String) throws -> Profile {
  var p = profile
  p.measurements.append(
    Measurement(method: .observerVernier, version: "0.0.0", date: "2026-11-03", contributor: "test"))
  p.observer = ObserverSummary(
    handle: "test",
    vernier: [
      VernierCalibration(
        configuration: configuration, bias: Interval(value: 0.1, lower: -0.2, upper: 0.4), sigma: 0.3)
    ],
    matching: MatchingCalibration(offset: 0, gain: 1, maxBias: 0.05), width: nil, centre: nil, canCorroborate: false)
  return try p.sealed()
}
