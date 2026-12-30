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

  /// How many px of `image` inside `rect` are within `tolerance` of `colour`.
  private func count(_ image: CGImage, near colour: [Int], tolerance: Int, in rect: CGRect) throws -> Int {
    let data = try bytes(image)
    var n = 0
    for y in max(Int(rect.minY), 0)..<min(Int(rect.maxY), image.height) {
      for x in max(Int(rect.minX), 0)..<min(Int(rect.maxX), image.width) {
        let i = (y * image.width + x) * 4
        if (0..<3).allSatisfy({ abs(Int(data[i + $0]) - colour[$0]) <= tolerance }) { n += 1 }
      }
    }
    return n
  }

  /// The box of the px that differ between two pictures of one size: what one draws and the other does not. Nil when
  /// they are the same.
  private func difference(_ one: CGImage, _ other: CGImage) throws -> CGRect? {
    let a = try bytes(one)
    let b = try bytes(other)
    var box: CGRect?
    for y in 0..<min(one.height, other.height) {
      for x in 0..<min(one.width, other.width) {
        let i = (y * one.width + x) * 4
        guard a[i..<i + 4] != b[i..<i + 4] else { continue }
        let px = CGRect(x: x, y: y, width: 1, height: 1)
        box = box?.union(px) ?? px
      }
    }
    return box
  }

  /// The crop's glass: the slack grey.
  private let glass = [0x55, 0x55, 0x5c]
  /// The crop's glass under its one-point rim: the card's ring colour, white at 16%, over the slack grey.
  private var rimmedGlass: [Int] { glass.map { $0 + Int((Double(0xff - $0) * 0.16).rounded()) } }

  /// The image rows the crop's glass fills: every row with more than 100 px of slack grey, or of slack grey under the
  /// crop's rim, which lies on its outermost point. Nil when no row has.
  private func cropRows(_ image: CGImage) throws -> Range<Int>? {
    let data = try bytes(image)
    let rows = (0..<image.height).filter { y in
      (0..<image.width).filter { x in
        [glass, rimmedGlass].contains { grey in
          (0..<3).allSatisfy { abs(Int(data[(y * image.width + x) * 4 + $0]) - grey[$0]) <= 2 }
        }
      }.count > 100
    }
    guard let first = rows.first, let last = rows.last else { return nil }
    return first..<last + 1
  }

  /// A crop px in a render at 2 px a point: 8 by 8 image px.
  private let cell = Int(ScreenCornerInsetView.scale * 2)

  /// The crop's place in a picture of the HUD card: under the render's 20 pt and the card's 16 pt of padding, on the
  /// rows its glass fills. The picture is at 2 px a point.
  private func cropRect(inCard image: CGImage) throws -> CGRect {
    let rows = try #require(try cropRows(image), "the crop's glass is drawn")
    return CGRect(
      x: (20 + 16) * 2, y: rows.lowerBound, width: ScreenCornerInset.cropWidth * cell, height: rows.count)
  }

  /// A crop px is one panel px, 1 image px of a 2× screen, drawn 8 image px wide and high: each yellow dot is a square
  /// of 64. An edge line takes up to an eighth of a dot on the screen's edge.
  @Test(arguments: [20.0, 64, 120, 400], ScreenCornerID.allCases)
  @MainActor func theInsetIsEightTimesAtEveryRadius(_ radius: Double, _ corner: ScreenCornerID) throws {
    let inset = inset(radius: radius, corner: corner)
    let image = try render.render(ScreenCornerInsetView(inset: inset))
    // the render pads the view by 20 pt, which is 40 px
    #expect(image.width == 100 * 8 + 80 && image.height == 34 * 8 + 80, "\(image.width) × \(image.height) px")
    let lit = try render.count(image, near: RenderTests.fitLine, tolerance: RenderTests.accentTolerance)
    let dots = inset.dots.count
    #expect(dots > 0)
    #expect(lit <= dots * 64 && lit * 10 >= dots * 64 * 8, "\(lit) yellow px for \(dots) dots")
  }

  /// The panel on the first corner of a display rounded all round, with the caption it draws and with none, and the
  /// box of the image px that differ between the two: the caption's ink. Nil when the two pictures are the same.
  @MainActor private func captionInk() throws -> (image: CGImage, ink: CGRect?) {
    let s = screenCornerSession(outline: roundedOutline)
    let inset = try #require(s.hud.inset)
    let with = try render.render(ScreenCornerPanel(title: "t", inset: inset, chips: s.hud.cornerChips))
    let without = try render.render(
      ScreenCornerPanel(title: "t", inset: inset, chips: s.hud.cornerChips, caption: ""))
    #expect(with.width == without.width && with.height == without.height, "an empty caption keeps its line")
    return (with, try difference(with, without))
  }

  @Test @MainActor func theLabelStatesTheMagnificationAndThePixelSize() throws {
    #expect(ScreenCornerPanel.caption == "8× magnified · 1 px a square")
    // drawn, not only worded: the panel without it is another picture, by a line of small text
    let ink = try #require(try captionInk().ink, "the panel draws no caption")
    #expect(ink.width > 200 && ink.height > 10, "the caption's ink is \(ink.size) px")
  }

  /// The caption belongs to the crop: it starts at the crop's leading edge, 2 to 4 pt under it, as a subtext does.
  @Test @MainActor func theCaptionSitsRightUnderTheCropAtItsLeadingEdge() throws {
    let (image, found) = try captionInk()
    let ink = try #require(found, "the panel draws no caption")
    #expect((2.0...4.0).contains(ScreenCornerPanel.captionGap))
    // the crop's last row is the lowest slack grey in the picture; the render pads the panel by 20 pt, 40 px
    let cropBottom = try #require(try cropRows(image), "the crop's glass is drawn").upperBound
    // from the crop to the first ink, in points: the gap, and the room a line of 11 pt text keeps above its digits
    let gap = (Double(ink.minY) - Double(cropBottom)) / 2
    #expect(gap >= ScreenCornerPanel.captionGap && gap <= ScreenCornerPanel.captionGap + 4, "\(gap) pt under the crop")
    #expect(abs(Double(ink.minX) - 40) <= 4, "the ink starts \((Double(ink.minX) - 40) / 2) pt from the crop's edge")
  }

  /// Height follows content: the map stands in the title's row, which is no taller than the map and ends at the
  /// crop's right edge, and under the crop is the caption's one line alone.
  @Test @MainActor func theMapSharesTheTitlesRowAndTheCaptionAloneIsUnderTheCrop() throws {
    let s = card(at: .bottomRight)
    let inset = try #require(s.hud.inset)
    let image = try render.render(ScreenCornerPanel(title: s.hud.cornerTitle, inset: inset, chips: s.hud.cornerChips))
    let rows = try #require(try cropRows(image), "the crop's glass is drawn")
    // the render pads the panel by 20 pt, 40 px; the row is 6 pt above the crop
    #expect(rows.lowerBound == 40 + Int((ScreenMap.size.height + 6) * 2), "the crop starts at row \(rows.lowerBound)")
    let under = Double(image.height - 40 - rows.upperBound) / 2
    #expect(under <= ScreenCornerPanel.captionGap + 16, "\(under) pt under the crop")
    // the marker is the only yellow above the crop: a whole dot, on the map's bottom right corner
    let data = try bytes(image)
    var marker: CGRect?
    for y in 0..<rows.lowerBound {
      for x in 0..<image.width {
        let i = (y * image.width + x) * 4
        guard (0..<3).allSatisfy({ abs(Int(data[i + $0]) - RenderTests.fitLine[$0]) <= RenderTests.accentTolerance })
        else { continue }
        let px = CGRect(x: x, y: y, width: 1, height: 1)
        marker = marker?.union(px) ?? px
      }
    }
    let dot = try #require(marker, "the map's marker is drawn above the crop")
    let side = ScreenMap.markerRadius * 4
    #expect(
      dot.width >= side - 3 && dot.width <= side && abs(dot.width - dot.height) <= 1, "the marker is \(dot.size) px")
    let cropRight = 40.0 + Double(ScreenCornerInset.cropWidth * cell)
    #expect(
      dot.maxX <= cropRight && dot.maxX >= cropRight - 4, "the marker ends at \(dot.maxX), the crop at \(cropRight)")
    #expect(dot.maxY <= Double(rows.lowerBound) - 12 + 2 && dot.maxY >= Double(rows.lowerBound) - 12 - 4)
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
    // the curve's yellow squares are drawn
    #expect(try render.count(image, near: RenderTests.fitLine, tolerance: RenderTests.accentTolerance) > 500)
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

  /// The card with the corner `id` active, on a display whose four corners are rounded.
  private func card(at id: ScreenCornerID, outline: [ScreenCornerID: ScreenCornerOrigin]? = roundedOutline)
    -> FitSession
  {
    var s = screenCornerSession(outline: outline)
    while s.activeScreenCorner != id { _ = s.press(.lock) }
    return s
  }

  @Test(arguments: ScreenCornerID.allCases)
  @MainActor func theHUDCardDrawsTheCropWithItsFitLineSlackAndBlack(_ id: ScreenCornerID) throws {
    let s = card(at: id)
    let image = try render.render(HUDCard(hud: s.hud))
    // counted inside the crop, so the map's black and marker cannot stand in for it
    let crop = try cropRect(inCard: image)
    // 8 px a crop px; a screen edge's line can take the first or the last row
    #expect(abs(Int(crop.height) - ScreenCornerInset.cropHeight * cell) <= 1, "the crop is \(crop.height) px high")
    let inset = try #require(s.hud.inset)
    let dots = Set(inset.dots.map { [Int($0.x) - inset.crop.x, Int($0.y) - inset.crop.y] })
    let bezel = inset.glass.indices.filter {
      !inset.glass[$0] && !dots.contains([$0 % inset.crop.width, $0 / inset.crop.width])
    }.count
    #expect(!dots.isEmpty && bezel > 0)
    let lit = try count(image, near: RenderTests.fitLine, tolerance: RenderTests.accentTolerance, in: crop)
    let grey = try render.count(image, near: glass, tolerance: 2)
    let black = try count(image, near: [0, 0, 0], tolerance: 2, in: crop)
    #expect(grey > 50_000, "the glass is slack grey: \(grey) px")
    // a square of 64 px each, less what the crop's rounded corners and the screen's edge lines take
    #expect(black <= bezel * 64 && black * 10 >= bezel * 64 * 7, "the bezel is black: \(black) px of \(bezel * 64)")
    #expect(lit <= dots.count * 64 && lit * 10 >= dots.count * 64 * 8, "the dots are the fit line's yellow: \(lit) px")
    var flat = s.hud
    let cells = flat.inset!.glass.count
    flat.inset?.glass = Array(repeating: false, count: cells)
    #expect(try render.count(try render.render(HUDCard(hud: flat)), near: glass, tolerance: 2) < grey / 10)
    #expect(
      s.hud.cornerTitle
        == "\(id.name.prefix(1).uppercased())\(id.name.dropFirst()), \(ScreenCornerID.allCases.firstIndex(of: id)! + 1) of 4"
    )
  }

  /// The inset alone, so the card's other parts cannot supply a colour: a bezel px is black, a glass px slack grey and
  /// a curve px the fit line's yellow, each sampled at the centre of its square.
  @Test(arguments: ScreenCornerID.allCases)
  @MainActor func theInsetDrawsABezelPxBlackAGlassPxGreyAndACurvePxTheFitLine(_ id: ScreenCornerID) throws {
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
    #expect(near(try colour(column: glass.0, row: glass.1), self.glass, 2), "glass \(glass)")
    #expect(
      near(try colour(column: dot[0], row: dot[1]), RenderTests.fitLine, RenderTests.accentTolerance), "dot \(dot)")
  }

  @Test @MainActor func theCardNamesTheCornerAboveTheInset() throws {
    let hud = card(at: .bottomRight).hud
    #expect(hud.cornerTitle == "Bottom right, 3 of 4")
    var untitled = hud
    untitled.cornerTitle = ""
    // the title is drawn: paper-coloured text over the card
    #expect(
      try render.count(try render.render(HUDCard(hud: hud)), near: RenderTests.paper)
        > render.count(try render.render(HUDCard(hud: untitled)), near: RenderTests.paper))
    // where: the title's ink is what the panel without it lacks, above the crop and from its leading edge. The panel
    // alone, since two renders of the whole card can differ by a px here and there.
    let inset = try #require(hud.inset)
    let with = try render.render(ScreenCornerPanel(title: hud.cornerTitle, inset: inset, chips: hud.cornerChips))
    let without = try render.render(ScreenCornerPanel(title: "", inset: inset, chips: hud.cornerChips))
    #expect(with.width == without.width && with.height == without.height, "the map keeps the title's row")
    let ink = try #require(try difference(with, without), "the panel draws no corner title")
    let cropTop = Double(try #require(try cropRows(with), "the crop's glass is drawn").lowerBound)
    #expect(ink.width > 150 && ink.height > 10, "the title's ink is \(ink.size) px")
    #expect(
      ink.maxY <= cropTop && cropTop - ink.maxY <= 24, "the ink ends \((cropTop - ink.maxY) / 2) pt above the crop")
    // the render pads the panel by 20 pt, 40 px
    #expect(abs(ink.minX - 40) <= 4, "the ink starts \((ink.minX - 40) / 2) pt from the crop's edge")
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
    // drawn in the crop itself: the card's value and map marker cannot stand in for the dots
    let image = try render.render(HUDCard(hud: hud))
    let dots = hud.inset?.dots.count ?? 0
    let lit = try count(
      image, near: RenderTests.fitLine, tolerance: RenderTests.accentTolerance, in: try cropRect(inCard: image))
    #expect(lit * 10 >= dots * 64 * 8, "\(lit) yellow px in the crop for \(dots) dots")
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
  @MainActor func theGreyPatchSitsUnderTheCurveInTheNamedGrey(_ id: ScreenCornerID) throws {
    let (view, s) = overlay(at: id)
    let patch = try #require(view.patch)
    #expect(patch.backgroundColor == Palette.slackCG)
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
