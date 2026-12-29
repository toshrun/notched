import AppKit
import CoreGraphics
import Foundation
import NotchFitCore
import NotchedCore
import SwiftUI
import Testing

@testable import NotchFit

/// The Mac17,2 display at its default size.
private let panel = DisplayGeometry(
  panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
  pointHeight: 982)

private let reviewContext = ReviewContext(
  display: "Built-in Retina Display · Mac17,2 · 1512 × 982 pt (default size)",
  seedPath: "~/Library/Application Support/Notched/seeds/Mac17,2-3024x1964.json",
  previousName: "Mac17,2-3024x1964.previous.json",
  holePath: "~/Library/Application Support/Notched/seeds/Mac17,2-3024x1964.hole.json",
  holePreviousName: "Mac17,2-3024x1964.hole.previous.json")

/// A session that replaces a seed and a hole file, so Review can ask for a second Return.
private func replacing(outline: [ScreenCornerID: ScreenCornerOrigin]?) -> FitSession {
  let start = HandFit.start(
    panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
  return FitSession(
    reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: true, replacesHoleFile: true,
    screenOutline: outline)
}

/// Presses Return until the stage is `stage`, a nudge first on each screen corner, which Return fits without a question.
private func advance(_ s: inout FitSession, to stage: Stage) {
  for _ in 0..<30 where s.stage != stage {
    if s.stage == .screenCorners { _ = s.press(.right) }
    _ = s.press(.lock)
  }
}

/// Every stage of both fits, each in the state that makes its card tallest: with a question showing, every corner in
/// some state, and the longest line of each.
private func everyCard() -> [(name: String, session: FitSession)] {
  var out: [(String, FitSession)] = []
  func add(_ name: String, _ s: FitSession) {
    out.append((name, s))
    var asking = s
    _ = asking.press(.escape)
    out.append((name + " + cancel question", asking))
  }
  for outline in [nil, roundedOutline, proLikeOutline] {
    let tag = outline == nil ? "typical" : (outline!.count == 4 && outline![.bottomLeft] == .square ? "pro" : "rounded")
    for stage in [Stage.box, .corners, .shoulders] {
      var s = replacing(outline: outline)
      advance(&s, to: stage)
      add("\(stage) \(tag)", s)
    }
    var corners = replacing(outline: outline)
    advance(&corners, to: .screenCorners)
    add("screen corners \(tag)", corners)
    var question = corners
    _ = question.press(.notMeasured)
    add("screen corners asking U \(tag)", question)
    var returnAsks = corners
    if outline == nil { _ = returnAsks.press(.lock) }
    add("screen corners asking Return \(tag)", returnAsks)
    // one corner fitted, one left unmeasured, the active one and one waiting: the longest chip words together
    var mixed = corners
    _ = mixed.press(.right)
    _ = mixed.press(.lock)
    _ = mixed.press(.notMeasured)
    _ = mixed.press(.notMeasured)
    add("screen corners mixed \(tag)", mixed)
    var review = replacing(outline: outline)
    advance(&review, to: .review)
    add("review \(tag)", review)
    var replace = review
    _ = replace.press(.lock)
    add("review replace \(tag)", replace)
    var unmeasured = replacing(outline: outline)
    advance(&unmeasured, to: .screenCorners)
    for _ in 0..<8 where unmeasured.stage == .screenCorners { _ = unmeasured.press(.lock) }
    add("review unmeasured \(tag)", unmeasured)
    var detail = review
    _ = detail.press(.refine)
    add("detail \(tag)", detail)
    // the screen corners run alone: its HUD has no Backspace on the first corner, and its Review saves the corners and asks before Home
    // and the line that says nothing is saved
    var alone = replacing(outline: outline)
    alone.start(at: .screenCorners)
    add("screen corners alone \(tag)", alone)
    var aloneQuestion = alone
    _ = aloneQuestion.press(.notMeasured)
    add("screen corners alone asking U \(tag)", aloneQuestion)
    var aloneReview = alone
    advance(&aloneReview, to: .review)
    add("review alone \(tag)", aloneReview)
    var aloneUnmeasured = alone
    for _ in 0..<8 where aloneUnmeasured.stage == .screenCorners { _ = aloneUnmeasured.press(.lock) }
    add("review alone unmeasured \(tag)", aloneUnmeasured)
  }
  var hole = replacing(outline: nil)
  _ = hole.press(.mode)
  for stage in [Stage.place, .size, .review] {
    add("hole \(stage)", hole)
    if stage == .review {
      var replace = hole
      _ = replace.press(.lock)
      add("hole review replace", replace)
    }
    _ = hole.press(.lock)
  }
  return out
}

@Suite struct EveryStageFitsTheWindowTests {
  private let render = RenderTests()

  /// A card's height in points: the picture is padded 20 pt on each side.
  @MainActor private func height<V: View>(_ card: V) throws -> Double {
    Double(try render.render(card).height) / 2 - 40
  }

  /// The room under the apron, in points, for a session's card.
  private func room(_ s: FitSession) -> Double {
    FitLayout.height - FitLayout(geometry: panel).hudTop(bottom: s.shapeBottom)
  }

  @Test @MainActor func noCardIsTallerThanTheWindowBelowTheApron() throws {
    let cards = everyCard()
    #expect(cards.count > 60)
    for (name, s) in cards {
      let h =
        s.stage == .review
        ? try height(ReviewCard(session: s, context: reviewContext)) : try height(HUDCard(hud: s.hud))
      #expect(h <= room(s), "\(name): the card is \(h) pt tall, the window has \(room(s)) pt under the apron")
    }
  }

  @Test func theCardsCoverEveryStageOfBothFits() {
    let stages = Set(everyCard().map(\.session.stage))
    #expect(stages == Set(Stage.allCases))
    let alone = everyCard().filter { $0.name.contains("alone") }
    #expect(alone.allSatisfy { $0.session.screenCornersAlone }, "every corners-alone card is of the run alone")
    #expect(Set(alone.map(\.session.stage)) == [.screenCorners, .review])
  }
}
