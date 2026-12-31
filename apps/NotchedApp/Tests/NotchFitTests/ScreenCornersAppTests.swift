import AppKit
import CoreGraphics
import Foundation
import NotchFitCore
import NotchedCore
import QuartzCore
import Rigging
import SwiftUI
import Testing

@testable import NotchFit

/// A session on the Mac17,2 display's reported rectangle, with the screen outline macOS reports (or none), at the
/// Screen corners stage, one Return from the width, unless `locks` says otherwise.
func screenCornerSession(outline: [ScreenCornerID: ScreenCornerOrigin]?, locks: Int = 1) -> FitSession {
  let start = HandFit.start(
    panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
  var s = FitSession(
    reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: false, seedUnread: false,
    screenOutline: outline)
  for _ in 0..<locks { _ = s.press(.lock) }
  return s
}

/// `screenCornerSession(outline:)` with `pair` active: Return on each pair before it, or with no outline U, as Return
/// on the untouched top pair would leave both out (decision 253.46).
func screenCornerSession(outline: [ScreenCornerID: ScreenCornerOrigin]?, at pair: ScreenCornerPair) -> FitSession {
  var s = screenCornerSession(outline: outline)
  for _ in 0..<4 where s.activeScreenCornerPair != pair { _ = s.press(outline == nil ? .notMeasured : .lock) }
  return s
}

/// What a Pro-like panel reports: the top two corners rounded, the bottom two square.
let proLikeOutline: [ScreenCornerID: ScreenCornerOrigin] = [
  .topLeft: .reported(.superellipse(radius: 64, exponent: 4)),
  .topRight: .reported(.superellipse(radius: 64, exponent: 4)),
  .bottomRight: .square, .bottomLeft: .square,
]

/// Every corner reported rounded.
let roundedOutline: [ScreenCornerID: ScreenCornerOrigin] = [
  .topLeft: .reported(.superellipse(radius: 64, exponent: 4)),
  .topRight: .reported(.superellipse(radius: 64, exponent: 4)),
  .bottomRight: .reported(.superellipse(radius: 64, exponent: 4)),
  .bottomLeft: .reported(.superellipse(radius: 64, exponent: 4)),
]

/// The top left corner is square; the other three are rounded.
let squareTopLeftOutline: [ScreenCornerID: ScreenCornerOrigin] = [
  .topLeft: .square,
  .topRight: .reported(.superellipse(radius: 64, exponent: 4)),
  .bottomRight: .reported(.superellipse(radius: 64, exponent: 4)),
  .bottomLeft: .reported(.superellipse(radius: 64, exponent: 4)),
]

@Suite struct ScreenCornersAppTests {
  private let render = RenderTests()

  @Test func theStepRowNamesTheThreeSteps() {
    let s = screenCornerSession(outline: proLikeOutline)
    #expect(s.steps.map(\.title) == ["Notch", "Screen corners", "Save"])
    #expect(s.steps.map(\.state) == [.done, .current, .upcoming])
    #expect(s.stepCard?.steps == s.steps)
  }

  @Test func eachPairStandsAsTheReviewSaysIt() {
    #expect(ScreenCornerPair.allCases.map(screenCornerSession(outline: nil).screenCornerState) == [.fitting, .next])
    #expect(
      ScreenCornerPair.allCases.map(screenCornerSession(outline: proLikeOutline).screenCornerState) == [
        .fitting, .square,
      ])
    var s = screenCornerSession(outline: roundedOutline)
    _ = s.press(.lock)
    #expect(ScreenCornerPair.allCases.map(s.screenCornerState) == [.fromMacOS, .fitting])
  }

  /// The card's height in points.
  @MainActor private func height(_ image: CGImage) -> Double { Double(image.height) / 2 - 40 }

  /// A screen corner pair's card in each state the stage reaches: 600 pt wide, inside the window, its preview's line
  /// drawn in the fit line's yellow.
  @Test(arguments: [
    ("pro-fitting", 0), ("rounded-waiting", 1), ("typical", 2), ("left-out", 3), ("mix", 4), ("more-open", 5),
  ])
  @MainActor func theScreenCornerCardFitsTheWindowAndDrawsItsPreview(_ name: String, _ which: Int) throws {
    var s: FitSession
    switch which {
    case 0, 5: s = screenCornerSession(outline: proLikeOutline)
    case 1: s = screenCornerSession(outline: roundedOutline)
    case 2: s = screenCornerSession(outline: nil)
    case 3:
      s = screenCornerSession(outline: roundedOutline)
      _ = s.press(.notMeasured)
    default:
      // top left square, so the top pair is fitted from the top right, then the bottom pair left out, and reached
      // again with back
      s = screenCornerSession(outline: squareTopLeftOutline)
      _ = s.press(.right)
      _ = s.press(.lock)
      _ = s.press(.notMeasured)
      _ = s.press(.back)
    }
    let card = try #require(s.stepCard, "\(name): no card")
    #expect(card.preview == .screenCorner(s.activeScreenCornerPair))
    let image = try render.render(StepCardView(card: card, moreOpen: which == 5))
    #expect(image.width == Int((StepCardView.width + 40) * 2))
    let h = height(image)
    #expect(FitLayout(geometry: geometry).hudTop(for: s.fit) + h <= FitLayout.height, "\(name) card is \(h) pt tall")
    #expect(try render.count(image, near: RenderTests.fitLine, tolerance: RenderTests.accentTolerance) > 500)
    try snapshot(image, "screen-corners-\(name).png")
  }

  /// The first view of every pair already has its line on the panel's own corners.
  @Test(arguments: ScreenCornerPair.allCases, [true, false])
  @MainActor func theFirstViewOfEveryPairAlreadyShowsItsLine(_ pair: ScreenCornerPair, _ reported: Bool) throws {
    let s = screenCornerSession(outline: reported ? roundedOutline : nil, at: pair)
    let view = ScreenCornersView(layout: FitLayout(geometry: geometry))
    view.update(session: s)
    for id in pair.corners {
      let line = view.lines[try #require(s.screenCornersDrawn.firstIndex(of: id))]
      #expect(line.path?.isEmpty == false, "the curve of the \(id.name) corner is on the screen")
    }
  }

  /// The Save card of a fit with a fitted pair and a pair left out: each pair's row says which.
  @Test @MainActor func theSaveCardListsEachPair() throws {
    var s = screenCornerSession(outline: squareTopLeftOutline)
    _ = s.press(.right)
    _ = s.press(.lock)
    _ = s.press(.notMeasured)
    #expect(s.stage == .review)
    let save = try #require(s.saveCard)
    let rows = save.rows.filter { $0.colour == .screenCorners }
    #expect(rows.map(\.label) == ["Top corners", "Bottom corners"])
    #expect(rows.map(\.value) == ["R 68px", "Not measured"])
    let image = try render.render(SaveCardView(card: save, path: "~/Library/Application Support/Notched/seeds/x.json"))
    #expect(
      FitLayout(geometry: geometry).hudTop(for: s.fit) + height(image) <= FitLayout.height, "\(height(image)) pt")
    try snapshot(image, "screen-corners-review.png")
  }
}

@Suite struct ScreenCornersOverlayTests {
  private let render = RenderTests()

  @Test func theOverlayCoversTheWholePanelAndMapsPanelPixelsToPoints() {
    let layout = FitLayout(geometry: geometry)
    #expect(layout.screenFrame.size == CGSize(width: 1512, height: 982))
    #expect(layout.screenPoint(fromPanel: Point(x: 3024, y: 1964)) == CGPoint(x: 1512, y: 982))
    #expect(layout.screenPoint(fromPanel: Point(x: 70, y: 0)) == CGPoint(x: 35, y: 0))
  }

  @Test @MainActor func eachDrawnCornerIsALineOnItsOwnPanelCorner() throws {
    let view = ScreenCornersView(layout: FitLayout(geometry: geometry))
    var s = screenCornerSession(outline: proLikeOutline)
    view.update(session: s)
    func boxes() -> [CGRect] { view.lines.compactMap { $0.path?.boundingBoxOfPath } }
    let drawn = boxes()
    #expect(drawn.count == 2, "both corners of the pair")
    // R 64 px is 32 pt, anchored at the top-left corner and mirrored at the top right
    let topLeft = try #require(drawn.first)
    #expect(abs(topLeft.minX) < 0.01 && abs(topLeft.minY) < 0.01 && topLeft.maxX > 28 && topLeft.maxX <= 32.01)
    let topRight = try #require(drawn.last)
    #expect(abs(topRight.maxX - 1512) < 0.01 && abs(topRight.minY) < 0.01)
    #expect(abs(topRight.width - topLeft.width) < 0.01 && abs(topRight.height - topLeft.height) < 0.01)
    let line = try #require(view.lines.first?.lineWidth)
    #expect(line == 0.5, "1 panel px is half a point at 2×")
    _ = s.press(.back)
    #expect(s.stage == .box)
    view.update(session: s)
    #expect(boxes().isEmpty, "nothing is drawn outside the stage")
  }

  @Test @MainActor func aConfirmedPairStaysDrawnBesideTheActiveOne() {
    let view = ScreenCornersView(layout: FitLayout(geometry: geometry))
    var s = screenCornerSession(outline: roundedOutline)
    _ = s.press(.lock)
    view.update(session: s)
    #expect(view.lines.count == 4 && view.patches.count == 2 && view.arrows.count == 2)
  }

  /// The overlay on `pair` of a session whose four corners are rounded.
  @MainActor private func overlay(at pair: ScreenCornerPair) -> (ScreenCornersView, FitSession) {
    let view = ScreenCornersView(layout: FitLayout(geometry: geometry))
    let s = screenCornerSession(outline: roundedOutline, at: pair)
    view.update(session: s)
    return (view, s)
  }

  @Test(arguments: ScreenCornerPair.allCases)
  @MainActor func aGreyPatchSitsUnderEachCurveOfThePairInTheNamedGrey(_ pair: ScreenCornerPair) throws {
    let (view, s) = overlay(at: pair)
    #expect(view.patches.count == 2 && view.arrows.count == 2, "one patch and one arrow per corner")
    let layers = try #require(view.layer?.sublayers)
    for (i, id) in pair.corners.enumerated() {
      let patch = view.patches[i]
      #expect(patch.backgroundColor == Palette.slackCG)
      // 300 px is 150 pt, flush with the panel's corner
      #expect(patch.frame.size == CGSize(width: 150, height: 150))
      #expect(patch.frame.minX == (id.isRight ? 1512 - 150 : 0) && patch.frame.minY == (id.isBottom ? 982 - 150 : 0))
      let active = view.lines[try #require(s.screenCornersDrawn.firstIndex(of: id))]
      #expect(layers.firstIndex(of: patch)! < layers.firstIndex(of: active)!, "the grey is under the line")
      let lineIndex = try #require(layers.firstIndex(of: active))
      for arrow in view.arrows {
        let arrowIndex = try #require(layers.firstIndex(of: arrow))
        #expect(lineIndex < arrowIndex, "the arrows are over it")
      }
      let line = try #require(active.path?.boundingBoxOfPath)
      #expect(patch.frame.insetBy(dx: -0.01, dy: -0.01).contains(line))
    }
  }

  @Test @MainActor func theArrowPathIsAShaftAndAHeadEndingAtTheTip() {
    let path = ScreenCornersView.arrowPath(tail: CGPoint(x: 100, y: 100), tip: CGPoint(x: 20, y: 20))
    let shaft = ScreenCornersView.shaftWidth
    #expect(path.contains(CGPoint(x: 21, y: 21)), "the tip end is filled")
    #expect(!path.contains(CGPoint(x: 19, y: 19)), "nothing goes past the tip")
    #expect(path.contains(CGPoint(x: 99, y: 99)), "the tail end is filled")
    #expect(!path.contains(CGPoint(x: 101, y: 101)), "nothing goes past the tail")
    // across the diagonal, 5 pt off: inside the head near the tip, outside the shaft near the tail
    let side = CGVector(dx: 0.5.squareRoot(), dy: -0.5.squareRoot())
    func off(_ p: CGPoint, _ d: Double) -> CGPoint { CGPoint(x: p.x + side.dx * d, y: p.y + side.dy * d) }
    #expect(path.contains(off(CGPoint(x: 30, y: 30), 5)))
    #expect(!path.contains(off(CGPoint(x: 80, y: 80), 5)))
    #expect(path.contains(off(CGPoint(x: 80, y: 80), shaft / 2 - 0.5)))
    #expect(shaft >= 6)
  }

  @Test(arguments: ScreenCornerID.allCases)
  @MainActor func anArrowPointsAtEachCornerOfTheActivePair(_ id: ScreenCornerID) throws {
    let (view, s) = overlay(at: id.pair)
    let index = try #require(id.pair.corners.firstIndex(of: id))
    let arrow = view.arrows[index]
    let guides = s.screenCornerGuides[index]
    #expect(guides.id == id)
    let layout = FitLayout(geometry: geometry)
    let tip = layout.screenPoint(fromPanel: guides.tip)
    let tail = layout.screenPoint(fromPanel: guides.tail)
    let corner = CGPoint(x: id.isRight ? 1512 : 0, y: id.isBottom ? 982 : 0)
    func gap(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }
    let path = try #require(arrow.path)
    #expect(gap(tip, corner) < gap(tail, corner), "the tip is the end nearer the corner")
    #expect(arrow.fillColor == Palette.fitLineCG)
    let nearTip = CGPoint(x: tip.x + (tail.x - tip.x) * 0.02, y: tip.y + (tail.y - tip.y) * 0.02)
    let along = CGVector(dx: (tail.x - tip.x) / gap(tip, tail), dy: (tail.y - tip.y) / gap(tip, tail))
    // 1 pt inside the tail end: the end itself lies on the path's edge
    let nearTail = CGPoint(x: tail.x - along.dx, y: tail.y - along.dy)
    #expect(path.contains(nearTail) && path.contains(nearTip))
    // 5 pt off the shaft's axis on either side: inside the head 12 pt from the tip, outside the shaft 12 pt from the tail
    func beside(_ end: CGPoint, toward direction: Double, side: Double) -> CGPoint {
      CGPoint(
        x: end.x + along.dx * 12 * direction - along.dy * side, y: end.y + along.dy * 12 * direction + along.dx * side)
    }
    for side in [-5.0, 5.0] {
      #expect(path.contains(beside(tip, toward: 1, side: side)), "the head is at the end nearer the corner")
      #expect(!path.contains(beside(tail, toward: -1, side: side)), "the far end is the shaft alone")
    }
    // 160 px is 80 pt long
    #expect(abs(gap(tip, tail) - 80) < 1e-6)
  }

  @Test @MainActor func theGuidesAreGoneAfterLeavingTheStage() {
    var (view, s) = overlay(at: .top)
    #expect(view.patches.count == 2 && view.arrows.count == 2)
    _ = s.press(.back)
    view.update(session: s)
    #expect(view.patches.isEmpty && view.arrows.isEmpty && view.lines.isEmpty)
    let sublayers = view.layer?.sublayers ?? []
    #expect(sublayers.isEmpty)
  }

  /// Draws the overlay's layers over the 150 pt square at the panel's corner `id`, as the screen shows them.
  @MainActor private func picture(of view: ScreenCornersView, at id: ScreenCornerID) throws -> CGImage {
    let side = 150
    let scale = 4
    let context = try #require(
      CGContext(
        data: nil, width: side * scale, height: side * scale, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    // y down, the way the view lays its layers out
    context.translateBy(x: 0, y: CGFloat(side * scale))
    context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
    context.translateBy(x: id.isRight ? -(1512 - 150) : 0, y: id.isBottom ? -(982 - 150) : 0)
    for sub in view.layer?.sublayers ?? [] { draw(sub, in: context) }
    return try #require(context.makeImage())
  }

  private func draw(_ layer: CALayer, in context: CGContext) {
    context.saveGState()
    context.translateBy(x: layer.frame.minX, y: layer.frame.minY)
    layer.render(in: context)
    context.restoreGState()
  }

  @Test(arguments: ScreenCornerID.allCases)
  @MainActor func theOverlayStillShowsTheGreyTheLineAndTheArrow(_ id: ScreenCornerID) throws {
    let (view, _) = overlay(at: id.pair)
    let image = try picture(of: view, at: id)
    let grey = try render.count(image, near: [0x55, 0x55, 0x5c], tolerance: 2)
    let lit = try render.count(image, near: RenderTests.fitLine, tolerance: RenderTests.accentTolerance)
    #expect(grey > image.width * image.height / 2, "the patch fills most of the picture")
    #expect(lit > 3000, "the arrow and the line are drawn")
    try snapshot(image, "screen-corners-overlay-\(id.name.replacingOccurrences(of: " ", with: "-")).png")
  }
}

/// The Mac17,2 display's geometry at its default size.
private let geometry = DisplayGeometry(
  panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
  pointHeight: 982)
