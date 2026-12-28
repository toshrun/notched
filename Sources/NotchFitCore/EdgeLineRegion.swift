// The outline of the visible region of a display, traced clockwise on the panel (y down): the panel's four corners,
// the cut-out spliced into the top edge or set apart as a hole, and the named stretches of it.
import Foundation
import NotchedCore

private typealias XY = Point<PanelPixels>

struct RegionSegment {
  var name: EdgeSegmentName?
  var label: String
  var loop: Int
  var range: ClosedRange<Int>
  var unmeasured: Bool
}

struct VisibleRegion {
  /// Every loop closed: the last point repeats the first.
  var points: [Point<PanelPixels>] = []
  var loops: [Range<Int>] = []
  var segments: [RegionSegment] = []
}

/// The visible region's boundary. The border loop runs clockwise from the start of the top-left corner; a hole loop
/// runs counter-clockwise, so the visible side is on the right of both.
func visibleRegion(_ profile: Profile) throws -> VisibleRegion {
  let w = Double(profile.key.panelWidth)
  let h = Double(profile.key.panelHeight)
  var region = VisibleRegion()

  let cutout = profile.resolvedCutout
  var notchPath: [(point: XY, name: EdgeSegmentName?)]?
  var holeLoop: [XY]?
  if cutout.kind != .noCutout, !profile.contour.isEmpty {
    if cutout.attachment == .topEdge {
      notchPath = try topEdgePath(profile, named: cutout.kind == .notch)
    } else {
      let pts = profile.polygon
      holeLoop = signedArea(pts) > 0 ? pts.reversed() : pts
    }
  }

  var pending: (name: EdgeSegmentName?, label: String, from: Int)?
  func finishEdge(at index: Int) {
    if let edge = pending {
      region.segments.append(
        RegionSegment(name: edge.name, label: edge.label, loop: 0, range: edge.from...index, unmeasured: false))
    }
    pending = nil
  }
  func addCorner(_ id: ScreenCornerID) {
    // a corner left out, or no corners at all, is unmeasured; a corner stated as square is not
    let corner = profile.panel?.corners?.corner(id)
    let start = region.points.count
    finishEdge(at: start)
    region.points += cornerPath(corner, id, width: w, height: h)
    region.segments.append(
      RegionSegment(
        name: id.edgeSegmentName, label: id.edgeSegmentName.rawValue, loop: 0,
        range: start...(region.points.count - 1), unmeasured: corner == nil))
  }

  addCorner(.topLeft)
  if let path = notchPath {
    pending = (.topEdge, "top edge", region.points.count - 1)
    finishEdge(at: region.points.count)
    appendCutout(path, to: &region)
    pending = (.topEdge, "top edge", region.points.count - 1)
  } else {
    pending = (.topEdge, "top edge", region.points.count - 1)
  }
  addCorner(.topRight)
  pending = (nil, "right edge", region.points.count - 1)
  addCorner(.bottomRight)
  pending = (nil, "bottom edge", region.points.count - 1)
  addCorner(.bottomLeft)
  pending = (nil, "left edge", region.points.count - 1)
  region.points.append(region.points[0])
  finishEdge(at: region.points.count - 1)
  region.loops.append(0..<region.points.count)

  if let hole = holeLoop {
    let start = region.points.count
    region.points += hole
    region.points.append(hole[0])
    region.loops.append(start..<region.points.count)
    region.segments.append(
      RegionSegment(
        name: .cutoutRing, label: "hole", loop: 1, range: start...(region.points.count - 1), unmeasured: false))
  }
  return region
}

/// A corner's vertices in clockwise order, on the same curve `ScreenShape.visibleOutline()` draws: the top-left corner
/// from the left edge to the top edge, the top-right from the top edge to the right edge, and so on. A square corner,
/// and a nil one that nobody measured, is the panel's own corner alone.
private func cornerPath(_ corner: PanelCorner?, _ id: ScreenCornerID, width: Double, height: Double) -> [XY] {
  switch id {
  case .topLeft: cornerPoints(corner, at: XY(x: 0, y: 0), dx: 1, dy: 1, increasing: true)
  case .topRight: cornerPoints(corner, at: XY(x: width, y: 0), dx: -1, dy: 1, increasing: false)
  case .bottomRight: cornerPoints(corner, at: XY(x: width, y: height), dx: -1, dy: -1, increasing: true)
  case .bottomLeft: cornerPoints(corner, at: XY(x: 0, y: height), dx: 1, dy: -1, increasing: false)
  }
}

extension PanelCorners {
  /// The corner `id` names, or nil when the profile leaves it out.
  func corner(_ id: ScreenCornerID) -> PanelCorner? {
    switch id {
    case .topLeft: topLeft
    case .topRight: topRight
    case .bottomRight: bottomRight
    case .bottomLeft: bottomLeft
    }
  }
}

/// The cut-out's boundary from its left end on the top edge to its right end, one name per vertex.
private func topEdgePath(_ profile: Profile, named: Bool) throws -> [(point: XY, name: EdgeSegmentName?)] {
  let polygon = profile.polygon
  let split = try splitAtTopEdge(polygon)
  guard let top = split.top else {
    throw NotchedError(
      .profile,
      "profile \(profile.id): a cut-out attached to the top edge needs a contour vertex on the panel's top edge")
  }
  // contour order runs from the top edge's right end to its left end, clockwise; the visible region meets it the
  // other way
  let indices = Array(split.indices.reversed())
  // a hole in the top edge is one ring, named for every vertex like a hole in the interior
  guard named else { return indices.map { (polygon[$0], .cutoutRing) } }
  let curvature = try ContourCurvature(polygon)
  let centre = (top.lowerBound + top.upperBound) / 2
  var names: [EdgeSegmentName?] = indices.map { index in
    guard let segment = curvature.vertexSegments[index] else { return nil }
    let left = (segment.side.map { $0 == .left }) ?? (polygon[index].x < centre)
    switch segment.kind {
    case .shoulder: return left ? .shoulderLeft : .shoulderRight
    case .side: return left ? .cutoutSideLeft : .cutoutSideRight
    // a rounded lower corner belongs to the bottom: no segment name of its own
    case .bottom, .corner: return .cutoutBottom
    case .straight: return nil
    }
  }
  // a straight stretch takes the name of the stretch before it; the first takes the one after
  for i in names.indices.dropFirst() where names[i] == nil { names[i] = names[i - 1] }
  if let firstNamed = names.first(where: { $0 != nil }) {
    for i in names.indices where names[i] == nil { names[i] = firstNamed }
  } else {
    names = names.map { _ in .cutoutBottom }
  }
  return zip(indices, names).map { (polygon[$0], $1) }
}

/// Adds the cut-out's vertices after the top-left corner and its named stretches; the stretches share their end
/// vertices.
private func appendCutout(_ path: [(point: XY, name: EdgeSegmentName?)], to region: inout VisibleRegion) {
  let base = region.points.count
  region.points += path.map(\.point)
  var start = 0
  for i in 1..<path.count + 1 {
    let boundary = i == path.count || path[i].name != path[start].name
    guard boundary else { continue }
    let name = path[start].name
    region.segments.append(
      RegionSegment(
        name: name, label: name?.rawValue ?? "cut-out", loop: 0,
        range: (base + start)...(base + min(i, path.count - 1)),
        unmeasured: false))
    start = i
  }
}
