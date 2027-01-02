// A fit's outline as the Report and the Inspector draw it (146.10): the contour in each part's colour by
// `ContourCurvature`'s segments, the housing in the slack grey, the 95% intervals as white bars, on the screen's black
// in a well, open at the panel's top edge. One part for both tabs, so the two read alike.
import NotchFit
import NotchFitCore
import NotchedCore
import NotchedDesign
import Rigging
import SwiftUI

/// What an outline shows, in panel pixels: the contour with each vertex's part, and the bars.
struct OutlineDrawing {
  /// One interval: from its lower end to its upper end along the point's normal.
  struct Bar {
    let from: Point<PanelPixels>
    let to: Point<PanelPixels>
  }

  /// The contour, closed; empty when there is no profile, and only the bars are drawn.
  let polygon: [Point<PanelPixels>]
  /// Each vertex's part, whose colour the line into it takes; nil on the panel's top edge, where no line is drawn.
  let parts: [PartColour?]
  let bars: [Bar]

  /// `profile`'s contour, each vertex in its part's colour: a notch's lower corners cyan, its shoulders pink, its sides
  /// and bottom yellow, by `contourShape`; a hole's whole outline yellow. A contour that does not segment is yellow,
  /// closed.
  init(profile: Profile?, bars: [Bar] = []) {
    self.bars = bars
    guard let profile else {
      polygon = []
      parts = []
      return
    }
    polygon = profile.polygon
    guard profile.resolvedCutout.kind == .notch, let shape = contourShape(profile) else {
      parts = polygon.map { _ in .notch }
      return
    }
    parts = shape.vertexSegments.map { segment in
      segment.map { segment -> PartColour in
        switch segment.kind {
        case .corner: .lowerCorners
        case .shoulder: .shoulders
        case .side, .bottom, .straight: .notch
        }
      }
    }
  }

  /// `report`'s outline: its profile's contour, and the intervals of its in-range points of every task but
  /// calibration, as the estimate between blocks draws them.
  init(_ report: ObserverReport) {
    let marks = report.estimates.filter { !$0.point.task.isCalibration && $0.inRange }
    self.init(
      profile: report.profile,
      bars: marks.map {
        Bar(from: $0.point.point + $0.point.normal * $0.lower, to: $0.point.point + $0.point.normal * $0.upper)
      })
  }

  /// Whether there is anything to draw.
  var isEmpty: Bool { polygon.isEmpty && bars.isEmpty }

  /// Every point drawn, contour and bar ends.
  private var points: [Point<PanelPixels>] { polygon + bars.flatMap { [$0.from, $0.to] } }

  /// The room round the drawing inside the well: a block at the sides and below, a line's space above, where a notch
  /// meets the panel's top edge.
  static let sides = RiggingNotched.Space.s5
  static let above = RiggingNotched.Space.s2
  static let below = RiggingNotched.Space.s3

  /// The scale from panel pixels to points in a well `width` wide, at most `Look.outlineHeight` high.
  private func scale(width: Double) -> Double? {
    guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(), let minY = points.map(\.y).min(),
      let maxY = points.map(\.y).max()
    else { return nil }
    let across = (width - 2 * Self.sides) / max(maxX - minX, 1)
    let down = (Look.outlineHeight - Self.above - Self.below) / max(maxY - minY, 1)
    return min(across, down)
  }

  /// The well's height at `width`: the drawing's, at the aspect of the contour, and its room, so a flat notch leaves
  /// no empty band under it.
  func height(width: Double) -> Double {
    guard let k = scale(width: width), let minY = points.map(\.y).min(), let maxY = points.map(\.y).max() else {
      return Look.outlineHeight
    }
    return ((maxY - minY) * k + Self.above + Self.below).rounded(.up)
  }

  /// Panel pixels to the well's points: the drawing centred across, its top `above` from the well's top.
  func map(width: Double) -> ((Point<PanelPixels>) -> CGPoint)? {
    guard let k = scale(width: width), let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
      let minY = points.map(\.y).min()
    else { return nil }
    let left = (width - (maxX - minX) * k) / 2
    return { p in CGPoint(x: left + (p.x - minX) * k, y: Self.above + (p.y - minY) * k) }
  }

  /// The contour's lines, each a run of edges of one part, with its colour; an edge between two vertices on the top
  /// edge is not drawn, so a notch's outline is open there.
  func runs() -> [(part: PartColour, points: [Point<PanelPixels>])] {
    let n = polygon.count
    guard n > 1 else { return [] }
    var out: [(part: PartColour, points: [Point<PanelPixels>])] = []
    for i in 0..<n {
      let j = (i + 1) % n
      guard let part = parts[j] ?? parts[i] else { continue }
      if let last = out.last, last.part == part, last.points.last == polygon[i] {
        out[out.count - 1].points.append(polygon[j])
      } else {
        out.append((part, [polygon[i], polygon[j]]))
      }
    }
    return out
  }
}

/// A fit's outline in its well, `Look.outlineWidth` wide and as high as the drawing asks: the housing in the slack
/// grey, each part's line in its colour, and the intervals as white bars, on the screen's black.
struct PartOutline: View {
  let drawing: OutlineDrawing

  var body: some View {
    let width = Look.outlineWidth
    Canvas { context, _ in
      guard let map = drawing.map(width: width) else { return }
      if !drawing.polygon.isEmpty {
        var housing = Path()
        housing.addLines(drawing.polygon.map(map))
        housing.closeSubpath()
        context.fill(housing, with: .color(Palette.slack))
      }
      let style = StrokeStyle(lineWidth: Look.outlineLine, lineCap: .round, lineJoin: .round)
      for run in drawing.runs() {
        var line = Path()
        line.addLines(run.points.map(map))
        context.stroke(line, with: .color(run.part.colour), style: style)
      }
      for bar in drawing.bars {
        var line = Path()
        line.move(to: map(bar.from))
        line.addLine(to: map(bar.to))
        context.stroke(line, with: .color(Palette.paper), style: StrokeStyle(lineWidth: Look.barLine, lineCap: .round))
      }
    }
    .frame(width: width, height: drawing.height(width: width))
    .background(RoundedRectangle(cornerRadius: RiggingNotched.Radius.card, style: .continuous).fill(Palette.stage))
    .clipShape(RoundedRectangle(cornerRadius: RiggingNotched.Radius.card, style: .continuous))
    .wellRim()
    .accessibilityHidden(true)
  }
}
