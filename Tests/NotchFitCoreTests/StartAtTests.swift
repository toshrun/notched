import Foundation
import NotchFitCore
import NotchedCore
import Testing

private func session(outline: [ScreenCornerID: ScreenCornerOrigin]? = nil) -> FitSession {
  let start = HandFit.start(
    panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
  return FitSession(
    reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: false, screenOutline: outline)
}

private let round = ScreenCornerOrigin.reported(PanelCorner.superellipse(radius: 70, exponent: 4))

/// A step run alone from the home screen: the fit starts at Screen corners, or at Box, and goes on as it would.
@Suite struct StartAtTests {
  @Test func screenCornersStartsOnTheFirstRoundedCorner() {
    var s = session()
    let started = s.start(at: .screenCorners)
    #expect(started)
    #expect(s.stage == .screenCorners && s.activeScreenCorner == .topLeft)
    // the top left reported square: the keys start on the top right, as Return from Shoulders would put them
    var squareFirst = session(outline: [.topLeft: .square, .topRight: round, .bottomRight: round, .bottomLeft: round])
    let startedOnTheRight = squareFirst.start(at: .screenCorners)
    #expect(startedOnTheRight)
    #expect(squareFirst.activeScreenCorner == .topRight)
  }

  @Test func backspaceAndStartOverGoBackAsFromAFullFit() {
    var back = session()
    back.start(at: .screenCorners)
    _ = back.press(.back)
    #expect(back.stage == .shoulders)
    var over = session()
    over.start(at: .screenCorners)
    _ = over.press(.startOver)
    #expect(over.stage == .box)
  }

  /// No file holds screen corners yet, so the step run alone saves nothing: Return in its Review closes the fit, and
  /// the Review says so.
  @Test func returnThroughTheCornersRunAloneClosesWithNothingSaved() {
    var s = session()
    s.start(at: .screenCorners)
    #expect(s.screenCornersAlone)
    for _ in 0..<8 where s.stage == .screenCorners {
      _ = s.press(.right)
      _ = s.press(.lock)
    }
    #expect(s.stage == .review)
    #expect(s.reviewStatusLine == FitSession.screenCornersAloneStatus)
    #expect(s.hud.keys.first == KeyHint(keys: "⏎", action: "home"))
    #expect(s.hud.caption.isEmpty, "the trust caption is a saved seed's")
    _ = s.press(.refine)
    #expect(s.stage == .review, "Detail refines a notch this step does not fit")
    let event = s.press(.lock)
    #expect(event == .close)
  }

  /// Starting over begins the whole notch fit again from Box, and that fit saves at its Review as any does.
  @Test func startingOverFromTheCornersRunAloneIsAWholeFit() {
    var s = session()
    s.start(at: .screenCorners)
    _ = s.press(.startOver)
    #expect(!s.screenCornersAlone)
    for _ in 0..<12 where s.stage != .review {
      if s.stage == .screenCorners { _ = s.press(.right) }
      _ = s.press(.lock)
    }
    #expect(s.stage == .review)
    #expect(s.press(.lock) == .save)
  }

  @Test func boxIsWhereASessionStarts() {
    var s = session()
    let started = s.start(at: .box)
    #expect(started)
    #expect(s.stage == .box && s.target == .width)
    #expect(!s.screenCornersAlone)
  }

  @Test func aStageAStepCannotStartAtLeavesTheSessionWhereItIs() {
    // every screen corner square: there is no Screen corners stage to start at
    var square = session(outline: [.topLeft: .square, .topRight: .square, .bottomRight: .square, .bottomLeft: .square])
    let started = square.start(at: .screenCorners)
    #expect(!started)
    #expect(square.stage == .box)
    for stage in [Stage.corners, .shoulders, .review, .detail, .place, .size] {
      var s = session()
      let started = s.start(at: stage)
      #expect(!started, "\(stage)")
      #expect(s.stage == .box, "\(stage)")
    }
    var hole = session()
    _ = hole.press(.mode)
    let holeStarted = hole.start(at: .screenCorners)
    #expect(!holeStarted)
    #expect(hole.stage == .place)
  }
}
