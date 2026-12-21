import AppKit
import CoreGraphics
import Foundation
import NotchFitCore
import NotchedCore
import SwiftUI
import Testing

@testable import NotchFit

/// A session on the Mac17,2 display's reported rectangle, with the screen outline macOS reports (or none), at the
/// Screen corners stage unless `locks` says otherwise.
func screenCornerSession(outline: [ScreenCornerID: ScreenCornerStart]?, locks: Int = 3) -> FitSession {
  let start = HandFit.start(
    panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
  var s = FitSession(
    reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: false, seedUnread: false,
    screenOutline: outline)
  for _ in 0..<locks { _ = s.press(.lock) }
  return s
}

/// What a Pro-like panel reports: the top two corners rounded, the bottom two square.
let proLikeOutline: [ScreenCornerID: ScreenCornerStart] = [
  .topLeft: .reported(.superellipse(radius: 64, exponent: 4)),
  .topRight: .reported(.superellipse(radius: 64, exponent: 4)),
  .bottomRight: .square, .bottomLeft: .square,
]

/// Every corner reported rounded.
let roundedOutline: [ScreenCornerID: ScreenCornerStart] = [
  .topLeft: .reported(.superellipse(radius: 64, exponent: 4)),
  .topRight: .reported(.superellipse(radius: 64, exponent: 4)),
  .bottomRight: .reported(.superellipse(radius: 64, exponent: 4)),
  .bottomLeft: .reported(.superellipse(radius: 64, exponent: 4)),
]

/// The top left corner is square; the other three are rounded.
let squareTopLeftOutline: [ScreenCornerID: ScreenCornerStart] = [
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
    #expect(states(screenCornerSession(outline: roundedOutline)) == ["fitting", "next", "waiting", "waiting"])
    #expect(states(screenCornerSession(outline: nil)) == ["fitting", "next", "waiting", "waiting"])
  }

  @Test func aProLikePanelShowsItsSquareCorners() {
    let s = screenCornerSession(outline: proLikeOutline)
    #expect(states(s) == ["fitting", "next", "square", "square"])
    #expect(s.hud.cornerChips.map(\.selected) == [true, false, false, false])
  }

  @Test func theChipsSayFittedFromMacOSAndNotMeasured() {
    var s = screenCornerSession(outline: roundedOutline)
    _ = s.press(.lock)
    #expect(states(s) == ["from macOS", "fitting", "next", "waiting"])
    _ = s.press(.right)
    _ = s.press(.lock)
    #expect(states(s) == ["from macOS", "fitted", "fitting", "next"])
    _ = s.press(.notMeasured)
    #expect(s.hud.notice == "Leave this corner not measured?")
    _ = s.press(.notMeasured)
    #expect(states(s) == ["from macOS", "fitted", "not measured", "fitting"])
  }

  @Test func theHUDShowsTheGoalHelpAndInset() throws {
    let s = screenCornerSession(outline: proLikeOutline)
    let hud = s.hud
    #expect(hud.target == "Screen corners — top left")
    #expect(hud.goal == FitSession.screenCornersGoalWithOutline)
    #expect(hud.help == FitSession.screenCornersHelp)
    let inset = try #require(hud.inset)
    #expect(inset.id == .topLeft && inset.magnification == 8 && !inset.points.isEmpty)
    #expect(screenCornerSession(outline: nil).hud.goal == FitSession.screenCornersGoalTypical)
    #expect(screenCornerSession(outline: nil, locks: 2).hud.inset == nil)
  }

  /// The HUD card's height in points, with the window's room checked.
  @MainActor private func height(_ image: CGImage) -> Double { Double(image.height) / 2 - 40 }

  @Test(arguments: [
    ("pro-fitting", 0), ("rounded-waiting", 1), ("typical", 2), ("notice", 3), ("mix", 4),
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
    noGoal.goal = nil
    #expect(full - height(try render.render(HUDCard(hud: noGoal))) > 40, "the goal is about 4 lines")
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

/// The Mac17,2 display's geometry at its default size.
private let geometry = DisplayGeometry(
  panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
  pointHeight: 982)
