// The Screen corners stage's yellow curves, drawn over the whole screen so each lies on the glass's own corner, on a
// slack grey patch with a large arrow pointing at each corner of the pair being fitted. The window ignores the pointer
// and keys; the fit window above it takes them.
import AppKit
import NotchFitCore
import NotchedCore
import QuartzCore

/// A borderless, click-through window the size of the panel.
final class ScreenCornersWindow: NSWindow {
  override var canBecomeKey: Bool { false }
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// One 1 px line per corner in the fit line's yellow: both of the active pair's, and both of each confirmed rounded
/// pair's. Under them a slack grey patch round each corner of the active pair, and over them an arrow in the same
/// yellow pointing at each.
@MainActor
final class ScreenCornersView: NSView {
  /// The arrow's shaft width, the head's length and the head's width, in points.
  static let shaftWidth = 6.0
  static let headLength = 24.0
  static let headWidth = 24.0

  let layout: FitLayout
  private(set) var lines: [CAShapeLayer] = []
  /// One per corner of the active pair, left then right.
  private(set) var patches: [CALayer] = []
  private(set) var arrows: [CAShapeLayer] = []

  // y down, one unit per point
  override var isFlipped: Bool { true }

  init(layout: FitLayout) {
    self.layout = layout
    super.init(frame: CGRect(origin: .zero, size: layout.screenFrame.size))
    wantsLayer = true
  }

  required init?(coder: NSCoder) { nil }

  func update(session: FitSession) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for l in lines { l.removeFromSuperlayer() }
    lines = []
    for l in patches { l.removeFromSuperlayer() }
    for l in arrows { l.removeFromSuperlayer() }
    patches = []
    arrows = []
    let guides = session.screenCornerGuides
    for guides in guides {
      let grey = CALayer()
      let a = layout.screenPoint(fromPanel: Point(x: Double(guides.patch.x), y: Double(guides.patch.y)))
      let b = layout.screenPoint(
        fromPanel: Point(
          x: Double(guides.patch.x + guides.patch.width), y: Double(guides.patch.y + guides.patch.height)))
      grey.frame = CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
      grey.backgroundColor = Palette.slackCG
      layer?.addSublayer(grey)
      patches.append(grey)
    }
    for id in session.screenCornersDrawn {
      let points = session.screenCornerPoints(id, step: 0.5).map { layout.screenPoint(fromPanel: $0) }
      guard let first = points.first else { continue }
      let path = CGMutablePath()
      path.move(to: first)
      for p in points.dropFirst() { path.addLine(to: p) }
      let l = CAShapeLayer()
      l.path = path
      l.fillColor = nil
      l.strokeColor = Palette.fitLineCG
      // 1 panel px
      l.lineWidth = 1 / CGFloat(layout.scale)
      layer?.addSublayer(l)
      lines.append(l)
    }
    for guides in guides {
      let l = CAShapeLayer()
      l.path = Self.arrowPath(
        tail: layout.screenPoint(fromPanel: guides.tail), tip: layout.screenPoint(fromPanel: guides.tip))
      l.fillColor = Palette.fitLineCG
      l.strokeColor = nil
      layer?.addSublayer(l)
      arrows.append(l)
    }
    CATransaction.commit()
  }

  /// A straight arrow from `tail` to `tip`: a shaft and a triangular head ending at the tip.
  static func arrowPath(tail: CGPoint, tip: CGPoint) -> CGPath {
    let length = hypot(tip.x - tail.x, tip.y - tail.y)
    guard length > 0 else { return CGPath(rect: .zero, transform: nil) }
    let along = CGVector(dx: (tip.x - tail.x) / length, dy: (tip.y - tail.y) / length)
    let across = CGVector(dx: -along.dy, dy: along.dx)
    func at(_ back: Double, _ side: Double) -> CGPoint {
      CGPoint(
        x: tip.x - along.dx * back + across.dx * side, y: tip.y - along.dy * back + across.dy * side)
    }
    let shaft = shaftWidth / 2
    let head = headWidth / 2
    let path = CGMutablePath()
    path.addLines(between: [
      at(length, -shaft), at(headLength, -shaft), at(headLength, -head), at(0, 0), at(headLength, head),
      at(headLength, shaft), at(length, shaft),
    ])
    path.closeSubpath()
    return path
  }
}
