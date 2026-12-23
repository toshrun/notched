// The Screen corners stage's violet curves, drawn over the whole screen so each lies on the glass's own corner. The
// window ignores the pointer and keys; the fit window above it takes them.
import AppKit
import NotchFitCore
import NotchedCore
import QuartzCore

/// A borderless, click-through window the size of the panel.
final class ScreenCornersWindow: NSWindow {
  override var canBecomeKey: Bool { false }
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// One 1 px line per corner in the mark colour: the active corner's, and each confirmed rounded corner's.
@MainActor
final class ScreenCornersView: NSView {
  let layout: FitLayout
  private var lines: [CAShapeLayer] = []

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
    for id in session.screenCornersDrawn {
      let points = session.screenCornerPoints(id, step: 0.5).map { layout.screenPoint(fromPanel: $0) }
      guard let first = points.first else { continue }
      let path = CGMutablePath()
      path.move(to: first)
      for p in points.dropFirst() { path.addLine(to: p) }
      let l = CAShapeLayer()
      l.path = path
      l.fillColor = nil
      l.strokeColor = Palette.accentCG
      // 1 panel px
      l.lineWidth = 1 / CGFloat(layout.scale)
      layer?.addSublayer(l)
      lines.append(l)
    }
    CATransaction.commit()
  }
}
