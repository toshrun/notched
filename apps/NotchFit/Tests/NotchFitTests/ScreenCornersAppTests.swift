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
/// Screen corners stage unless `locks` says otherwise.
func screenCornerSession(outline: [ScreenCornerID: ScreenCornerOrigin]?, locks: Int = 3) -> FitSession {
  let start = HandFit.start(
    panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
  var s = FitSession(
    reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: false, seedUnread: false,
    screenOutline: outline)
  for _ in 0..<locks { _ = s.press(.lock) }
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

  private func states(_ s: FitSession) -> [String] { s.hud.cornerChips.map(\.state) }

  @Test func theStageStripNamesTheFiveStages() {
    let s = screenCornerSession(outline: proLikeOutline)
    #expect(s.hud.stages.map(\.title) == ["Box", "Corners", "Shoulders", "Screen corners", "Review"])
    #expect(s.hud.stages.map(\.state) == [.done, .done, .done, .current, .upcoming])
  }

  @Test func theChipsSayFittingNextAndWaiting() {
    let notSet = ["fitting", "not set yet", "not set yet", "not set yet"]
    #expect(states(screenCornerSession(outline: roundedOutline)) == notSet)
    #expect(states(screenCornerSession(outline: nil)) == notSet)
    #expect(screenCornerSession(outline: nil).hud.cornerChips.map(\.status) == [.fitting, .next, .waiting, .waiting])
  }

  @Test func aProLikePanelShowsItsSquareCorners() {
    let s = screenCornerSession(outline: proLikeOutline)
    #expect(states(s) == ["fitting", "not set yet", "square", "square"])
    #expect(s.hud.cornerChips.map(\.selected) == [true, false, false, false])
  }

  @Test func theChipsSayFittedFromMacOSAndNotMeasured() {
    var s = screenCornerSession(outline: roundedOutline)
    _ = s.press(.lock)
    #expect(states(s) == ["set · R 64", "fitting", "not set yet", "not set yet"])
    _ = s.press(.right)
    _ = s.press(.lock)
    let nudged = Int(s.screenCornerShape(.topRight)!.radius.rounded())
    #expect(nudged != 64)
    #expect(states(s) == ["set · R 64", "set · R \(nudged)", "fitting", "not set yet"])
    #expect(s.hud.cornerChips.map(\.status) == [.fromMacOS, .fitted, .fitting, .next])
    _ = s.press(.notMeasured)
    #expect(s.hud.notice?.hasPrefix("Leave this corner unmeasured?") == true)
    _ = s.press(.notMeasured)
    #expect(states(s) == ["set · R 64", "set · R \(nudged)", "left unmeasured", "fitting"])
  }

  @Test func theHUDShowsTheGoalHelpAndInset() throws {
    let s = screenCornerSession(outline: proLikeOutline)
    let hud = s.hud
    #expect(hud.target == "Screen corners — top left")
    #expect(hud.goal == FitSession.screenCornersGoal)
    #expect(hud.help == FitSession.screenCornersHelp)
    let inset = try #require(hud.inset)
    #expect(inset.id == .topLeft && !inset.points.isEmpty)
    #expect(screenCornerSession(outline: nil).hud.goal == FitSession.screenCornersGoal)
    #expect(screenCornerSession(outline: nil, locks: 2).hud.inset == nil)
  }

  /// The squares of the inset as the view draws them, as rectangles in the picture.
  private func insetLayout(radius: Double, corner: ScreenCornerID = .topLeft) -> (
    ScreenCornerInsetView.Layout, [CGPoint]
  ) {
    let outline = Dictionary(
      uniqueKeysWithValues: ScreenCornerID.allCases.map {
        ($0, ScreenCornerOrigin.reported(.superellipse(radius: radius, exponent: 4)))
      })
    var s = screenCornerSession(outline: outline)
    while s.activeScreenCorner != corner { _ = s.press(.lock) }
    let inset = s.hud.inset!
    let layout = ScreenCornerInsetView.layout(of: inset, in: ScreenCornerInsetView.size)
    return (layout, inset.points.map { layout.point($0.x, $0.y) })
  }

  @Test func aSmallCornerIsMagnifiedEightTimes() {
    let (layout, _) = insetLayout(radius: 20)
    #expect(layout.magnification == 8 && layout.magnificationText == "8")
  }

  @Test(arguments: [30.0, 64, 120, 400], ScreenCornerID.allCases)
  func theWholeCurveShowsFromOneEdgeToTheOther(_ radius: Double, _ corner: ScreenCornerID) {
    let (layout, drawn) = insetLayout(radius: radius, corner: corner)
    let size = ScreenCornerInsetView.size
    #expect(layout.scale <= ScreenCornerInsetView.maximumScale)
    for p in drawn {
      #expect(p.x >= 0 && p.x <= size.width && p.y >= 0 && p.y <= size.height, "\(p) in \(radius) px \(corner)")
    }
    // the curve spans the full radius in both directions from the screen's corner
    let xs = drawn.map(\.x)
    let ys = drawn.map(\.y)
    #expect(abs((xs.max()! - xs.min()!) - radius * layout.scale) < 1e-6)
    #expect(abs((ys.max()! - ys.min()!) - radius * layout.scale) < 1e-6)
    if radius > 30 { #expect(layout.magnification < 8, "a large corner is drawn smaller, and says so") }
  }

  @Test func theLabelStatesTheRealMagnification() {
    let (layout, _) = insetLayout(radius: 100)
    // 120 pt tall less two margins over 100 px
    let expected = (120 - 2 * ScreenCornerInsetView.margin) / 100 / 0.5
    #expect(abs(layout.magnification - expected) < 1e-9)
    #expect(layout.magnificationText == String(format: "%.1f", expected))
  }

  @Test func theMapDrawsASquareCornerSquare() throws {
    let rect = CGRect(x: 0, y: 0, width: 78, height: 50)
    let square = ScreenMap.outline(rect, topLeft: 0, topRight: 0, bottomRight: 8, bottomLeft: 8)
    let rounded = ScreenMap.outline(rect, topLeft: 8, topRight: 8, bottomRight: 8, bottomLeft: 8)
    #expect(square.contains(CGPoint(x: 0.5, y: 0.5)) && !rounded.contains(CGPoint(x: 0.5, y: 0.5)))
    #expect(square.contains(CGPoint(x: 77.5, y: 0.5)))
    #expect(!square.contains(CGPoint(x: 0.5, y: 49.5)))
  }

  @Test func eachChipCarriesItsStateBesideItsText() {
    let s = screenCornerSession(outline: proLikeOutline)
    #expect(s.hud.cornerChips.map(\.status) == [.fitting, .next, .square, .square])
    #expect(s.hud.cornerChips.map(\.state) == ["fitting", "not set yet", "square", "square"])
  }

  /// The HUD card's height in points, with the window's room checked.
  @MainActor private func height(_ image: CGImage) -> Double { Double(image.height) / 2 - 40 }

  @Test(arguments: [
    ("pro-fitting", 0), ("rounded-waiting", 1), ("typical", 2), ("notice", 3), ("mix", 4), ("return-asks", 5),
  ])
  @MainActor func theScreenCornersHUDFitsItsCardAndTheWindow(_ name: String, _ which: Int) throws {
    var s: FitSession
    switch which {
    case 0: s = screenCornerSession(outline: proLikeOutline)
    case 1: s = screenCornerSession(outline: roundedOutline)
    case 2: s = screenCornerSession(outline: nil)
    case 3:
      s = screenCornerSession(outline: roundedOutline)
      _ = s.press(.notMeasured)
    case 5:
      s = screenCornerSession(outline: nil)
      _ = s.press(.lock)
    default:
      // top left square, then fitted, not measured, and the last corner reached again with back
      s = screenCornerSession(outline: squareTopLeftOutline)
      _ = s.press(.right)
      _ = s.press(.lock)
      _ = s.press(.notMeasured)
      _ = s.press(.notMeasured)
      _ = s.press(.lock)
      _ = s.press(.back)
    }
    let image = try render.render(HUDCard(hud: s.hud))
    #expect(image.width == Int((HUDCard.width + 40) * 2))
    let h = height(image)
    let layout = FitLayout(geometry: geometry)
    #expect(layout.hudTop(for: s.fit) + h <= FitLayout.height, "\(name) card is \(h) pt tall")
    // the curve's accent squares are drawn
    #expect(try render.count(image, near: RenderTests.accent, tolerance: RenderTests.accentTolerance) > 500)
    try snapshot(image, "screen-corners-\(name).png")
  }

  /// Each part of the card is drawn, not only present in the content: without it the card is shorter.
  @Test @MainActor func theCardDrawsTheGoalTheInsetAndEachChipsState() throws {
    let hud = screenCornerSession(outline: proLikeOutline).hud
    let full = height(try render.render(HUDCard(hud: hud)))
    var noGoal = hud
    noGoal.goal = ""
    #expect(full - height(try render.render(HUDCard(hud: noGoal))) > 25, "the goal is about 3 lines")
    var noInset = hud
    noInset.inset = nil
    #expect(full - height(try render.render(HUDCard(hud: noInset))) > 60, "the inset and the help under it")
    var noStates = hud
    for i in noStates.cornerChips.indices { noStates.cornerChips[i].state = "" }
    // an empty line keeps its height, so the state word shows as the accent of "fitting" and the paper of "next"
    let withStates = try render.render(HUDCard(hud: hud))
    let withoutStates = try render.render(HUDCard(hud: noStates))
    func accent(_ image: CGImage) throws -> Int {
      try render.count(image, near: RenderTests.accent, tolerance: RenderTests.accentTolerance)
    }
    #expect(try accent(withStates) - accent(withoutStates) > 100, "each chip's state")
    var noHelp = hud
    noHelp.help = nil
    #expect(full - height(try render.render(HUDCard(hud: noHelp))) > 15, "the help line")
  }

  /// R6: the selected chip carries the library's selected fill over all of it, and no accent bar along an edge.
  @Test @MainActor func theSelectedChipHasTheSelectedFillAndNoAccentBar() throws {
    var chips = screenCornerSession(outline: proLikeOutline).hud.cornerChips
    #expect(chips.map(\.selected) == [true, false, false, false])
    // without its state word, "fitting" in the accent, a chip holds no accent at all
    for i in chips.indices { chips[i].state = "" }
    let image = try render.render(CornerChips(chips: chips).frame(width: 416))
    #expect(try render.count(image, near: RenderTests.accent, tolerance: RenderTests.accentTolerance) == 0)
    func grey(_ fill: Color) -> Int {
      let ns = NSColor(fill).usingColorSpace(.sRGB)!
      return Int((ns.redComponent * ns.alphaComponent * 255).rounded())
    }
    let selected = grey(RiggingNotched.Dark.hudFillSelected)
    let plain = grey(RiggingNotched.Dark.hudTag)
    #expect(selected != plain)
    // 10 pt into the first and the second chip, 2 pt under the top edge and 2 pt above the bottom one
    let second = 2 * (20 + 10) + image.width / 4
    for y in [2 * (20 + 2), image.height - 2 * (20 + 2) - 1] {
      #expect(try render.pixel(image, 2 * (20 + 10), y) == [selected, selected, selected, selected], "row \(y)")
      #expect(try render.pixel(image, second, y) == [plain, plain, plain, plain], "row \(y)")
    }
  }

  @Test @MainActor func theReviewCardShowsTheGroupWithItsRows() throws {
    var s = screenCornerSession(outline: squareTopLeftOutline)
    _ = s.press(.right)
    _ = s.press(.lock)
    _ = s.press(.notMeasured)
    _ = s.press(.notMeasured)
    _ = s.press(.lock)
    #expect(s.stage == .review)
    let rows = s.reviewRows.filter { $0.group == "Screen corners" }
    #expect(
      rows.map(\.label) == [
        "Top left corner", "Top right corner", "Bottom right corner", "Bottom left corner", "Screen corners",
      ])
    #expect(rows.map(\.detail).prefix(4) == ["square, as macOS reports", "fitted", "not measured", "from macOS"])
    let context = ReviewContext(
      display: "Built-in Retina Display · Mac17,2 · 1512 × 982 pt (default size)",
      seedPath: "~/Library/Application Support/Notched/seeds/Mac17,2-3024x1964.json",
      previousName: "Mac17,2-3024x1964.previous.json")
    let image = try render.render(ReviewCard(session: s, context: context))
    #expect(
      FitLayout(geometry: geometry).hudTop(for: s.fit) + height(image) <= FitLayout.height, "\(height(image)) pt")
    try snapshot(image, "screen-corners-review.png")
  }
}

@Suite struct ScreenCornersOverlayTests {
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
    func boxes() -> [CGRect] {
      (view.layer?.sublayers ?? []).compactMap { ($0 as? CAShapeLayer)?.path?.boundingBoxOfPath }
    }
    var drawn = boxes()
    #expect(drawn.count == 1)
    // R 64 px is 32 pt, anchored at the top-left corner
    let topLeft = try #require(drawn.first)
    #expect(abs(topLeft.minX) < 0.01 && abs(topLeft.minY) < 0.01 && topLeft.maxX > 28 && topLeft.maxX <= 32.01)
    _ = s.press(.lock)
    view.update(session: s)
    drawn = boxes()
    #expect(drawn.count == 2, "the fitted corner stays beside the active one")
    let topRight = try #require(drawn.last)
    #expect(abs(topRight.maxX - 1512) < 0.01 && abs(topRight.minY) < 0.01)
    let line = try #require((view.layer?.sublayers?.first as? CAShapeLayer)?.lineWidth)
    #expect(line == 0.5, "1 panel px is half a point at 2×")
    _ = s.press(.back)
    _ = s.press(.back)
    #expect(s.stage == .shoulders)
    view.update(session: s)
    #expect(boxes().isEmpty, "nothing is drawn outside the stage")
  }
}

/// The Mac17,2 display's geometry at its default size.
private let geometry = DisplayGeometry(
  panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
  pointHeight: 982)
