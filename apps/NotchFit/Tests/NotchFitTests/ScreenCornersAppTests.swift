import AppKit
import CoreGraphics
import Foundation
import NotchFitCore
import NotchedCore
import QuartzCore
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
    #expect(hud.target == "Screen corners")
    #expect(hud.goal == FitSession.screenCornersGoal)
    #expect(hud.help == FitSession.screenCornersHelp)
    let inset = try #require(hud.inset)
    #expect(inset.id == .topLeft && !inset.points.isEmpty)
    #expect(screenCornerSession(outline: nil).hud.goal == FitSession.screenCornersGoal)
    #expect(screenCornerSession(outline: nil, locks: 2).hud.inset == nil)
  }

  /// The inset of `corner` on a display whose four corners are all rounded with radius `radius`.
  private func inset(radius: Double, corner: ScreenCornerID = .topLeft, nudges: Int = 0) -> ScreenCornerInset {
    let outline = Dictionary(
      uniqueKeysWithValues: ScreenCornerID.allCases.map {
        ($0, ScreenCornerOrigin.reported(.superellipse(radius: radius, exponent: 4)))
      })
    var s = screenCornerSession(outline: outline)
    while s.activeScreenCorner != corner { _ = s.press(.lock) }
    for _ in 0..<nudges { _ = s.press(.right) }
    return s.hud.inset!
  }

  @Test(arguments: [20.0, 64, 120, 400], ScreenCornerID.allCases)
  func theInsetIsEightTimesAtEveryRadius(_ radius: Double, _ corner: ScreenCornerID) {
    let crop = inset(radius: radius, corner: corner).crop
    // the picture is the crop at 4 pt a px, and a panel px is 0.5 pt on the screen: 8 times
    let size = ScreenCornerInsetView.size
    #expect(size == CGSize(width: 400, height: 136))
    #expect(size.width / Double(crop.width) / ScreenCornerInsetView.pointsPerPixel == 8)
    #expect(size.height / Double(crop.height) / ScreenCornerInsetView.pointsPerPixel == 8)
  }

  /// The picture's bytes, RGBA row by row from the top.
  private func bytes(_ image: CGImage) throws -> [UInt8] {
    var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let context = try #require(
      CGContext(
        data: &data, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return data
  }

  /// The panel on the first corner of a display rounded all round, with the caption it draws and with none, and the
  /// box of the image px that differ between the two: the caption's ink. Nil when the two pictures are the same.
  @MainActor private func captionInk() throws -> (image: CGImage, ink: CGRect?) {
    let s = screenCornerSession(outline: roundedOutline)
    let inset = try #require(s.hud.inset)
    let with = try render.render(ScreenCornerPanel(title: "t", inset: inset, chips: s.hud.cornerChips))
    let without = try render.render(
      ScreenCornerPanel(title: "t", inset: inset, chips: s.hud.cornerChips, caption: ""))
    #expect(with.width == without.width && with.height == without.height, "the caption adds no room: the map is taller")
    let a = try bytes(with)
    let b = try bytes(without)
    var ink: CGRect?
    for y in 0..<min(with.height, without.height) {
      for x in 0..<min(with.width, without.width) {
        let i = (y * with.width + x) * 4
        guard a[i..<i + 4] != b[i..<i + 4] else { continue }
        let px = CGRect(x: x, y: y, width: 1, height: 1)
        ink = ink?.union(px) ?? px
      }
    }
    return (with, ink)
  }

  @Test @MainActor func theLabelStatesTheMagnificationAndThePixelSize() throws {
    let s = screenCornerSession(outline: roundedOutline)
    let withLabel = try render.render(ScreenCornerPanel(title: "t", inset: s.hud.inset!, chips: s.hud.cornerChips))
    let secondary = [0xfb, 0xfa, 0xf7]
    #expect(ScreenCornerInsetView.magnification == 8)
    #expect(try render.count(withLabel, near: secondary, tolerance: 120) > 0)
  }

  /// The caption belongs to the crop: it starts at the crop's leading edge, 2 to 4 pt under it, as a subtext does.
  @Test @MainActor func theCaptionSitsRightUnderTheCropAtItsLeadingEdge() throws {
    let (image, found) = try captionInk()
    let ink = try #require(found, "the panel draws no caption")
    #expect((2.0...4.0).contains(ScreenCornerPanel.captionGap))
    // the crop's last row is the lowest flat grey in the picture; the render pads the panel by 20 pt, 40 px
    let data = try bytes(image)
    var cropBottom = 0
    for y in 0..<image.height {
      let row = (0..<image.width).filter { x in
        (0..<3).allSatisfy { abs(Int(data[(y * image.width + x) * 4 + $0]) - 0x80) <= 2 }
      }
      if row.count > 100 { cropBottom = y + 1 }
    }
    #expect(cropBottom > 0, "the crop's glass is drawn")
    // from the crop to the first ink, in points: the gap, and the room a line of 11 pt text keeps above its digits
    let gap = (Double(ink.minY) - Double(cropBottom)) / 2
    #expect(gap >= ScreenCornerPanel.captionGap && gap <= ScreenCornerPanel.captionGap + 4, "\(gap) pt under the crop")
    #expect(abs(Double(ink.minX) - 40) <= 4, "the ink starts \((Double(ink.minX) - 40) / 2) pt from the crop's edge")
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
    // the curve's gold squares are drawn
    #expect(try render.count(image, near: [0xe8, 0x96, 0x2e]) > 500)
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
    // an empty line keeps its height, so the state word shows as the gold of "fitting" and the paper of "next"
    let withStates = try render.render(HUDCard(hud: hud))
    let withoutStates = try render.render(HUDCard(hud: noStates))
    let gold = [0xe8, 0x96, 0x2e]
    #expect(
      try render.count(withStates, near: gold) - render.count(withoutStates, near: gold) > 100, "each chip's state")
    var noHelp = hud
    noHelp.help = nil
    #expect(full - height(try render.render(HUDCard(hud: noHelp))) > 15, "the help line")
  }

  /// The card with the corner `id` active, on a display whose four corners are rounded.
  private func card(at id: ScreenCornerID, outline: [ScreenCornerID: ScreenCornerOrigin]? = roundedOutline)
    -> FitSession
  {
    var s = screenCornerSession(outline: outline)
    while s.activeScreenCorner != id { _ = s.press(.lock) }
    return s
  }

  @Test(arguments: ScreenCornerID.allCases)
  @MainActor func theHUDCardDrawsTheCropWithItsGoldGreyAndBlack(_ id: ScreenCornerID) throws {
    let s = card(at: id)
    let image = try render.render(HUDCard(hud: s.hud))
    let gold = try render.count(image, near: [0xe8, 0x96, 0x2e], tolerance: 6)
    let grey = try render.count(image, near: [0x80, 0x80, 0x80], tolerance: 2)
    let black = try render.count(image, near: [0, 0, 0], tolerance: 2)
    #expect(grey > 50_000, "the glass is flat grey: \(grey) px")
    #expect(black > 2_000, "the bezel is black: \(black) px")
    #expect(gold > 3_000, "the dots are gold: \(gold) px")
    var flat = s.hud
    let cells = flat.inset!.glass.count
    flat.inset?.glass = Array(repeating: false, count: cells)
    #expect(
      try render.count(try render.render(HUDCard(hud: flat)), near: [0x80, 0x80, 0x80], tolerance: 2) < grey / 10)
    #expect(
      s.hud.cornerTitle
        == "\(id.name.prefix(1).uppercased())\(id.name.dropFirst()), \(ScreenCornerID.allCases.firstIndex(of: id)! + 1) of 4"
    )
  }

  /// The inset alone, so the card's other parts cannot supply a colour: a bezel px is black, a glass px flat grey and
  /// a curve px gold, each sampled at the centre of its square.
  @Test(arguments: ScreenCornerID.allCases)
  @MainActor func theInsetDrawsABezelPxBlackAGlassPxGreyAndACurvePxGold(_ id: ScreenCornerID) throws {
    let inset = try #require(card(at: id).hud.inset)
    let image = try render.render(ScreenCornerInsetView(inset: inset))
    let k = Int(ScreenCornerInsetView.scale * 2)
    // the render pads the view by 20 pt, which is 40 px
    func colour(column: Int, row: Int) throws -> [Int] {
      try render.pixel(image, 40 + column * k + k / 2, 40 + row * k + k / 2)
    }
    let dots = Set(inset.dots.map { [Int($0.x) - inset.crop.x, Int($0.y) - inset.crop.y] })
    func firstCell(glass: Bool) throws -> (Int, Int) {
      let cells = (5..<30).flatMap { row in (5..<95).map { ($0, row) } }
      return try #require(
        cells.first { !dots.contains([$0.0, $0.1]) && inset.glass[$0.1 * inset.crop.width + $0.0] == glass })
    }
    let bezel = try firstCell(glass: false)
    let glass = try firstCell(glass: true)
    let dot = try #require(dots.first { (5..<95).contains($0[0]) && (5..<30).contains($0[1]) })
    func near(_ got: [Int], _ want: [Int], _ tolerance: Int) -> Bool {
      (0..<3).allSatisfy { abs(got[$0] - want[$0]) <= tolerance }
    }
    #expect(near(try colour(column: bezel.0, row: bezel.1), [0, 0, 0], 2), "bezel \(bezel)")
    #expect(near(try colour(column: glass.0, row: glass.1), [0x80, 0x80, 0x80], 2), "glass \(glass)")
    #expect(near(try colour(column: dot[0], row: dot[1]), [0xe8, 0x96, 0x2e], 6), "dot \(dot)")
  }

  @Test @MainActor func theCardNamesTheCornerAboveTheInset() throws {
    let hud = card(at: .bottomRight).hud
    #expect(hud.cornerTitle == "Bottom right, 3 of 4")
    var untitled = hud
    untitled.cornerTitle = ""
    let with = height(try render.render(HUDCard(hud: hud)))
    let without = height(try render.render(HUDCard(hud: untitled)))
    #expect(with > without, "an empty title takes no more room than the title line")
    // the title is drawn: paper-coloured text over the card
    #expect(
      try render.count(try render.render(HUDCard(hud: hud)), near: [0xfb, 0xfa, 0xf7])
        > render.count(try render.render(HUDCard(hud: untitled)), near: [0xfb, 0xfa, 0xf7]))
  }

  @Test(arguments: ScreenCornerID.allCases, [true, false])
  @MainActor func theFirstViewOfEveryCornerAlreadyShowsDots(_ id: ScreenCornerID, _ reported: Bool) throws {
    let s = card(at: id, outline: reported ? roundedOutline : nil)
    let hud = s.hud
    #expect(!(hud.inset?.dots.isEmpty ?? true), "the HUD crop holds curve px")
    let view = ScreenCornersView(layout: FitLayout(geometry: geometry))
    view.update(session: s)
    let line = view.lines[try #require(s.screenCornersDrawn.firstIndex(of: id))]
    #expect(line.path?.isEmpty == false, "the curve is on the screen")
    let image = try render.render(HUDCard(hud: hud))
    #expect(try render.count(image, near: [0xe8, 0x96, 0x2e], tolerance: 6) > 3_000)
  }

  /// One still of the HUD card per corner, on a display whose four corners are rounded.
  @Test(arguments: ScreenCornerID.allCases)
  @MainActor func stillsOfTheInsetAtEachCorner(_ id: ScreenCornerID) throws {
    let image = try render.render(HUDCard(hud: card(at: id).hud))
    try snapshot(image, "screen-corners-inset-\(id.name.replacingOccurrences(of: " ", with: "-")).png")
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
    let line = try #require(view.lines.first?.lineWidth)
    #expect(line == 0.5, "1 panel px is half a point at 2×")
    _ = s.press(.back)
    _ = s.press(.back)
    #expect(s.stage == .shoulders)
    view.update(session: s)
    #expect(boxes().isEmpty, "nothing is drawn outside the stage")
  }

  /// The overlay on the corner `id` of a session whose four corners are rounded.
  @MainActor private func overlay(at id: ScreenCornerID) -> (ScreenCornersView, FitSession) {
    let view = ScreenCornersView(layout: FitLayout(geometry: geometry))
    var s = screenCornerSession(outline: roundedOutline)
    while s.activeScreenCorner != id { _ = s.press(.lock) }
    view.update(session: s)
    return (view, s)
  }

  @Test(arguments: ScreenCornerID.allCases)
  @MainActor func theGreyPatchSitsUnderTheCurveInTheTokenColour(_ id: ScreenCornerID) throws {
    let (view, s) = overlay(at: id)
    let patch = try #require(view.patch)
    #expect(patch.backgroundColor == Token.screenGreyCG)
    // 300 px is 150 pt, flush with the panel's corner
    #expect(patch.frame.size == CGSize(width: 150, height: 150))
    #expect(patch.frame.minX == (id.isRight ? 1512 - 150 : 0) && patch.frame.minY == (id.isBottom ? 982 - 150 : 0))
    let layers = try #require(view.layer?.sublayers)
    let active = view.lines[try #require(s.screenCornersDrawn.firstIndex(of: id))]
    #expect(layers.firstIndex(of: patch)! < layers.firstIndex(of: active)!, "the grey is under the line")
    let arrow = try #require(view.arrow)
    let lineIndex = try #require(layers.firstIndex(of: active))
    let arrowIndex = try #require(layers.firstIndex(of: arrow))
    #expect(lineIndex < arrowIndex, "the arrow is over it")
    let line = try #require(active.path?.boundingBoxOfPath)
    #expect(patch.frame.insetBy(dx: -0.01, dy: -0.01).contains(line))
  }

  @Test @MainActor func theArrowPathIsAShaftAndAHeadEndingAtTheTip() {
    let path = ScreenCornersView.arrowPath(tail: CGPoint(x: 100, y: 100), tip: CGPoint(x: 20, y: 20))
    let shaft = ScreenCornersView.shaftWidth
    #expect(path.contains(CGPoint(x: 21, y: 21)), "the tip end is filled")
    #expect(!path.contains(CGPoint(x: 19, y: 19)), "nothing goes past the tip")
    #expect(path.contains(CGPoint(x: 100, y: 100)), "the tail end is filled")
    // across the diagonal, 5 pt off: inside the head near the tip, outside the shaft near the tail
    let side = CGVector(dx: 0.5.squareRoot(), dy: -0.5.squareRoot())
    func off(_ p: CGPoint, _ d: Double) -> CGPoint { CGPoint(x: p.x + side.dx * d, y: p.y + side.dy * d) }
    #expect(path.contains(off(CGPoint(x: 30, y: 30), 5)))
    #expect(!path.contains(off(CGPoint(x: 80, y: 80), 5)))
    #expect(path.contains(off(CGPoint(x: 80, y: 80), shaft / 2 - 0.5)))
    #expect(shaft >= 6)
  }

  @Test(arguments: ScreenCornerID.allCases)
  @MainActor func theArrowPointsAtTheActiveCorner(_ id: ScreenCornerID) throws {
    let (view, s) = overlay(at: id)
    let arrow = try #require(view.arrow)
    let guides = try #require(s.screenCornerGuides)
    let layout = FitLayout(geometry: geometry)
    let tip = layout.screenPoint(fromPanel: guides.tip)
    let tail = layout.screenPoint(fromPanel: guides.tail)
    let corner = CGPoint(x: id.isRight ? 1512 : 0, y: id.isBottom ? 982 : 0)
    func gap(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }
    let path = try #require(arrow.path)
    #expect(gap(tip, corner) < gap(tail, corner), "the tip is the end nearer the corner")
    #expect(arrow.fillColor == Token.goldCG)
    let nearTip = CGPoint(x: tip.x + (tail.x - tip.x) * 0.02, y: tip.y + (tail.y - tip.y) * 0.02)
    #expect(path.contains(tail) && path.contains(nearTip))
    // 5 pt off the shaft's axis on either side: inside the head 12 pt from the tip, outside the shaft 12 pt from the tail
    let along = CGVector(dx: (tail.x - tip.x) / gap(tip, tail), dy: (tail.y - tip.y) / gap(tip, tail))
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
    var (view, s) = overlay(at: .topLeft)
    #expect(view.patch != nil && view.arrow != nil)
    _ = s.press(.back)
    view.update(session: s)
    #expect(view.patch == nil && view.arrow == nil && view.lines.isEmpty)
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
    let (view, _) = overlay(at: id)
    let image = try picture(of: view, at: id)
    let grey = try render.count(image, near: [0x80, 0x80, 0x80], tolerance: 2)
    let gold = try render.count(image, near: [0xe8, 0x96, 0x2e], tolerance: 6)
    #expect(grey > image.width * image.height / 2, "the patch fills most of the picture")
    #expect(gold > 3000, "the arrow and the line are drawn")
    try snapshot(image, "screen-corners-overlay-\(id.name.replacingOccurrences(of: " ", with: "-")).png")
  }
}

/// The Mac17,2 display's geometry at its default size.
private let geometry = DisplayGeometry(
  panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
  pointHeight: 982)
