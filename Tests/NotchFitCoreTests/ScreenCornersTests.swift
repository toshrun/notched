import Foundation
import NotchFitCore
import NotchedCore
import Testing

private let reportedRound = PanelCorner.superellipse(radius: 70, exponent: 4)

private func session(outline: [ScreenCornerID: ScreenCornerOrigin]? = nil) -> FitSession {
  let start = HandFit.start(
    panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
  return FitSession(
    reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: false, screenOutline: outline)
}

/// The Pro: macOS reports the top two corners rounded and the bottom two square.
private let proOutline: [ScreenCornerID: ScreenCornerOrigin] = [
  .topLeft: .reported(reportedRound), .topRight: .reported(reportedRound), .bottomRight: .square,
  .bottomLeft: .square,
]

/// A session in the Screen corners stage.
private func atScreenCorners(outline: [ScreenCornerID: ScreenCornerOrigin]? = nil) -> FitSession {
  var s = session(outline: outline)
  for _ in 0..<3 { _ = s.press(.lock) }
  return s
}

/// A session at the Screen corners stage whose first corner was nudged, so Return fits it without a question.
private func nudged(_ s: inout FitSession) { _ = s.press(.right) }

@Suite struct ScreenCornerStageTests {
  @Test func theStageIsFourthOfFiveAndNamedScreenCorners() {
    #expect(Stage.screenCorners.title == "Screen corners")
    #expect(Stage.sequence(for: .notch) == [.box, .corners, .shoulders, .screenCorners, .review])
    #expect(Stage.sequence(for: .hole) == [.place, .size, .review])
    var s = atScreenCorners()
    #expect(s.stage == .screenCorners)
    let h = s.hud
    #expect(h.stages.map(\.title) == ["Box", "Corners", "Shoulders", "Screen corners", "Review"])
    #expect(h.stages.map(\.state) == [.done, .done, .done, .current, .upcoming])
    #expect(h.stages[3].number == 4)
    _ = s.press(.back)
    #expect(s.stage == .shoulders)
  }

  @Test func detailKeepsTheFiveStepStripWithReviewCurrent() {
    var s = atScreenCorners()
    fitToReview(&s)
    #expect(s.stage == .review)
    _ = s.press(.refine)
    #expect(s.stage == .detail)
    #expect(s.hud.stages.map(\.title).last == "Review")
    #expect(s.hud.stages.map(\.state) == [.done, .done, .done, .done, .current])
  }

  @Test func theGoalAndHelpAreExact() {
    let typical = atScreenCorners().hud
    let goal =
      "Goal: round each screen corner to the bezel. → until the violet line follows the bezel all the way round; the line vanishes: ← back. Return: next corner."
    #expect(typical.goal == goal)
    let reported = atScreenCorners(outline: proOutline).hud
    #expect(reported.goal == goal)
    let help = "A cut-off line: → once more. The line looks off the glass at either end: ← one step."
    #expect(typical.help == help && reported.help == help)
    #expect(session().hud.goal.hasPrefix("Goal: ") && session().hud.help == nil)
  }

  @Test func theHUDNamesTheCornerValueKeysAndInset() {
    var s = atScreenCorners(outline: proOutline)
    var h = s.hud
    #expect(h.target == "Screen corners — top left" && h.value == "R 70 · n 4")
    #expect(h.detail == "on the outline macOS reports")
    #expect(
      h.keys.map(\.keys) == ["← →", "⇧", "⏎", "⌫", "U"]
        && h.keys.map(\.action) == ["outward / inward", "half step", "next corner", "back", "unmeasured"])
    #expect(h.inset?.id == .topLeft && h.inset?.points == s.screenCornerPoints(.topLeft))
    _ = s.press(.right, shift: true)
    h = s.hud
    #expect(h.detail == "nudge +0.5 px along the diagonal")
    let typical = atScreenCorners().hud
    #expect(typical.value == "R 70 px")
  }
}

@Suite struct ScreenCornerStateTests {
  @Test func withoutAnOutlineEveryCornerStartsTypicalAndTheFirstIsFitting() {
    let s = atScreenCorners()
    #expect(!s.hasScreenOutline)
    for id in ScreenCornerID.allCases {
      #expect(s.screenCornerShape(id) == reportedRound)
    }
    #expect(s.hud.cornerChips.map(\.state) == ["fitting", "not set yet", "not set yet", "not set yet"])
    #expect(s.hud.cornerChips.map(\.status) == [.fitting, .next, .waiting, .waiting])
    #expect(s.hud.cornerChips.map(\.selected) == [true, false, false, false])
    #expect(s.hud.cornerChips.map(\.name) == ["top left", "top right", "bottom right", "bottom left"])
  }

  @Test func theProSkipsSquareCornersAndChipsSayWhy() {
    var s = atScreenCorners(outline: proOutline)
    #expect(s.hud.cornerChips.map(\.state) == ["fitting", "not set yet", "square", "square"])
    _ = s.press(.lock)
    #expect(s.activeScreenCorner == .topRight)
    #expect(s.hud.cornerChips.map(\.state) == ["set · R 70", "fitting", "square", "square"])
    #expect(s.hud.cornerChips.map(\.status) == [.fromMacOS, .fitting, .square, .square])
    _ = s.press(.lock)
    #expect(s.stage == .review, "the square corners are skipped")
    #expect(s.screenCornerShape(.bottomLeft) == nil && s.screenCornerPoints(.bottomLeft).isEmpty)
  }

  @Test func aNudgedConfirmedCornerIsFittedAndWithoutAnOutlineAllAre() {
    var s = atScreenCorners(outline: proOutline)
    _ = s.press(.right)
    _ = s.press(.lock)
    let radius = Int(s.screenCornerShape(.topLeft)!.radius.rounded())
    #expect(radius > 70)
    #expect(s.hud.cornerChips.map(\.state).first == "set · R \(radius)")
    #expect(s.hud.cornerChips.map(\.status).first == .fitted)
    var t = atScreenCorners()
    _ = t.press(.right)
    _ = t.press(.lock)
    #expect(t.hud.cornerChips.map(\.state) == ["set · R 71", "fitting", "not set yet", "not set yet"])
    #expect(t.hud.cornerChips.map(\.status) == [.fitted, .fitting, .next, .waiting])
  }

  @Test func allSquareSkipsTheStage() {
    let square = Dictionary(uniqueKeysWithValues: ScreenCornerID.allCases.map { ($0, ScreenCornerOrigin.square) })
    var s = session(outline: square)
    for _ in 0..<3 { _ = s.press(.lock) }
    #expect(s.stage == .review)
    _ = s.press(.back)
    #expect(s.stage == .shoulders)
  }
}

@Suite struct ScreenCornerNotMeasuredTests {
  @Test func uAsksOnceAndASecondUConfirms() {
    var s = atScreenCorners()
    _ = s.press(.notMeasured)
    #expect(s.confirmingNotMeasured && s.hud.notice?.hasPrefix("Leave this corner unmeasured?") == true)
    #expect(s.activeScreenCorner == .topLeft)
    _ = s.press(.notMeasured)
    #expect(!s.confirmingNotMeasured && s.hud.notice == nil)
    #expect(s.activeScreenCorner == .topRight)
    #expect(s.screenCornerState(.topLeft) == .notMeasured)
    #expect(s.hud.cornerChips.map(\.state) == ["left unmeasured", "fitting", "not set yet", "not set yet"])
  }

  @Test func anyOtherKeyCancelsTheQuestionAndDoesNothingElse() {
    var s = atScreenCorners()
    _ = s.press(.notMeasured)
    _ = s.press(.right)
    #expect(!s.confirmingNotMeasured && s.activeScreenCorner == .topLeft)
    #expect(s.screenCorners[0].nudge == 0 && s.screenCorners[0].decision == .pending)
    _ = s.press(.notMeasured)
    _ = s.press(.blink)
    #expect(s.activeScreenCorner == .topLeft && !s.confirmingNotMeasured, "another key cancels, it does not advance")
    _ = s.press(.notMeasured)
    #expect(s.confirmingNotMeasured, "a fresh U asks again")
  }

  @Test func returnOnACornerNeverAdjustedFromTheTypicalShapeAsksOnce() {
    var s = atScreenCorners()
    #expect(s.press(.lock) == .none)
    #expect(s.confirmingNotMeasured && s.activeScreenCorner == .topLeft && s.screenCorners[0].decision == .pending)
    #expect(s.hud.notice?.hasPrefix("Leave this corner unmeasured?") == true)
    _ = s.press(.lock)
    #expect(!s.confirmingNotMeasured && s.hud.notice == nil)
    #expect(s.screenCornerState(.topLeft) == .notMeasured && s.activeScreenCorner == .topRight)
    #expect(s.hud.cornerChips.map(\.state) == ["left unmeasured", "fitting", "not set yet", "not set yet"])
  }

  @Test func anotherKeyAnswersNoAndTheCornerStaysToBeFitted() {
    var s = atScreenCorners()
    _ = s.press(.lock)
    _ = s.press(.right)
    #expect(!s.confirmingNotMeasured && s.activeScreenCorner == .topLeft && s.screenCorners[0].decision == .pending)
    #expect(s.screenCorners[0].nudge == 0, "the key that answers no does nothing else")
    _ = s.press(.right)
    _ = s.press(.lock)
    #expect(!s.confirmingNotMeasured && s.activeScreenCorner == .topRight, "once nudged, Return fits it")
    #expect(s.screenCornerState(.topLeft) == .fitted)
  }

  @Test func aNudgeBackToZeroAsksAgain() {
    var s = atScreenCorners()
    _ = s.press(.right)
    _ = s.press(.left)
    _ = s.press(.lock)
    #expect(s.confirmingNotMeasured)
  }

  @Test func aCornerStartedFromTheOutlineIsExemptAndNeedsNoQuestion() {
    var s = atScreenCorners(outline: proOutline)
    _ = s.press(.lock)
    #expect(!s.confirmingNotMeasured && s.activeScreenCorner == .topRight)
    #expect(s.screenCornerState(.topLeft) == .fromMacOS)
  }

  @Test func theLastTypicalCornerAskedAndLeftUnmeasuredGoesToReview() {
    var s = atScreenCorners(outline: nil)
    for _ in 0..<3 {
      nudged(&s)
      _ = s.press(.lock)
    }
    _ = s.press(.lock)
    _ = s.press(.lock)
    #expect(s.stage == .review && s.screenCornerState(.bottomLeft) == .notMeasured)
  }

  @Test func escapeDuringTheQuestionOnlyCancelsTheQuestion() {
    var s = atScreenCorners()
    _ = s.press(.notMeasured)
    #expect(s.press(.escape) == .none)
    #expect(!s.confirmingNotMeasured && !s.confirmingCancel && s.stage == .screenCorners)
    #expect(s.screenCorners[0].decision == .pending)
  }

  @Test func theDrawnCornersAreTheActiveOneAndEveryConfirmedRoundedOne() {
    var s = atScreenCorners(outline: proOutline)
    #expect(s.screenCornersDrawn == [.topLeft])
    _ = s.press(.lock)
    #expect(s.screenCornersDrawn == [.topLeft, .topRight], "the confirmed corner stays, the next is active")
    _ = s.press(.back)
    #expect(s.screenCornersDrawn == [.topLeft])
    #expect(session(outline: proOutline).screenCornersDrawn.isEmpty, "none before the stage")
    var left = atScreenCorners(outline: proOutline)
    _ = left.press(.notMeasured)
    _ = left.press(.notMeasured)
    #expect(!left.screenCornersDrawn.contains(.topLeft), "a corner left not measured is not drawn")
  }

  @Test func theReviewRowsCarryTheirCornerAndState() {
    var s = atScreenCorners(outline: proOutline)
    for _ in 0..<4 { _ = s.press(.lock) }
    let rows = s.reviewRows.filter { $0.group != nil }
    #expect(rows.compactMap(\.corner) == ScreenCornerID.allCases)
    #expect(rows.compactMap(\.cornerState).count == 4)
    #expect(rows.first { $0.corner == .bottomLeft }?.cornerState == .square)
    #expect(rows.filter { $0.corner == nil }.count == 1, "the back line")
  }

  @Test func uOutsideTheStageDoesNothing() {
    var s = session()
    _ = s.press(.notMeasured)
    #expect(!s.confirmingNotMeasured)
  }

  @Test func aNotMeasuredLastCornerGoesToReviewAndTheRowSaysSo() {
    var s = atScreenCorners(outline: proOutline)
    _ = s.press(.lock)
    _ = s.press(.notMeasured)
    _ = s.press(.notMeasured)
    #expect(s.stage == .review)
    let row = s.reviewRows.first { $0.label == "Top right corner" }
    #expect(row?.detail == "not measured" && row?.value == "—")
  }

  @Test func theReviewHintSaysHowToGoBackAndSetAnUnmeasuredCorner() {
    func hint(_ s: FitSession) -> String? { s.reviewRows.first { $0.group != nil && $0.corner == nil }?.detail }
    var s = atScreenCorners(outline: proOutline)
    _ = s.press(.lock)
    _ = s.press(.lock)
    #expect(s.stage == .review)
    #expect(hint(s) == "⌫ goes back to any rounded corner")
    _ = s.press(.back)
    _ = s.press(.notMeasured)
    _ = s.press(.notMeasured)
    #expect(s.stage == .review)
    #expect(hint(s) == "Not measured: ⌫ goes back to set these corners.")
    #expect(!s.reviewRows.contains { $0.detail.contains("skipped") })
    _ = s.press(.back)
    #expect(s.stage == .screenCorners && s.activeScreenCorner == .topRight, "⌫ lands on the unmeasured corner")
  }
}

@Suite struct ScreenCornerNudgeTests {
  @Test func rightIsInwardAndLeftOutwardFromZeroAndShiftHalves() {
    var s = atScreenCorners(outline: proOutline)
    #expect(s.screenCorners[0].nudge == 0)
    _ = s.press(.right)
    #expect(s.screenCorners[0].nudge == 1)
    let perRadius = 2.0.squareRoot() * (1 - pow(2, -0.25))
    #expect(abs(s.screenCornerShape(.topLeft)!.radius - (70 + 1 / perRadius)) < 1e-9)
    _ = s.press(.left, shift: true)
    #expect(s.screenCorners[0].nudge == 0.5)
    _ = s.press(.left)
    _ = s.press(.left)
    #expect(s.screenCorners[0].nudge == -1.5 && s.screenCornerShape(.topLeft)!.radius < 70)
    let before = s.screenCorners
    _ = s.press(.up)
    _ = s.press(.down)
    #expect(s.screenCorners == before, "vertical keys are ignored")
  }

  @Test func withoutAnOutlineTheKeysChangeTheRadiusItself() {
    var s = atScreenCorners()
    _ = s.press(.right)
    #expect(s.screenCornerShape(.topLeft)?.radius == 71 && s.hud.value == "R 71 px")
    _ = s.press(.left, shift: true)
    #expect(s.screenCornerShape(.topLeft)?.radius == 70.5)
  }

  @Test func theRadiusStopsAtOnePixelAndHalfTheShorterSide() {
    var s = atScreenCorners()
    for _ in 0..<100 { _ = s.press(.left) }
    #expect(s.screenCornerShape(.topLeft)?.radius == 1 && s.screenCorners[0].nudge == -69)
    _ = s.press(.right)
    #expect(s.screenCornerShape(.topLeft)?.radius == 2, "one press back leaves the clamp at once")
    for _ in 0..<2000 { _ = s.press(.right) }
    #expect(s.screenCornerShape(.topLeft)?.radius == 982)
  }

  @Test(arguments: [0.0, -5.0])
  func aReportedRadiusOfZeroOrLessIsASquareCorner(_ radius: Double) {
    let outline = Dictionary(
      uniqueKeysWithValues: ScreenCornerID.allCases.map {
        ($0, ScreenCornerOrigin.reported(.superellipse(radius: radius, exponent: 4)))
      })
    let s = atScreenCorners(outline: outline)
    #expect(s.screenCorners.allSatisfy { $0.start == .square })
    #expect(s.screenCornerShape(.topLeft) == nil && s.screenCornerState(.topLeft) == .square)
    #expect(s.stage == .review, "no rounded corner is left to fit")
  }

  @Test func aReportedRadiusOutsideTheClampIsClampedAtTheStart() {
    let outline: [ScreenCornerID: ScreenCornerOrigin] = [
      .topLeft: .reported(.superellipse(radius: 5000, exponent: 4)),
      .topRight: .reported(.superellipse(radius: 0.25, exponent: 4)),
      .bottomRight: .square, .bottomLeft: .square,
    ]
    var s = atScreenCorners(outline: outline)
    #expect(s.screenCornerShape(.topLeft)?.radius == 982)
    _ = s.press(.right)
    #expect(s.screenCornerShape(.topLeft)?.radius == 982, "the first → does not move outward")
    #expect(s.screenCorners[0].nudge == 0)
    _ = s.press(.left)
    #expect(s.screenCornerShape(.topLeft)!.radius < 982)
    _ = s.press(.lock)
    #expect(s.screenCornerShape(.topRight)?.radius == 1)
    _ = s.press(.left)
    #expect(s.screenCornerShape(.topRight)?.radius == 1 && s.screenCorners[1].nudge == 0, "← cannot go below 1 px")
    _ = s.press(.right)
    #expect(s.screenCornerShape(.topRight)!.radius > 1)
  }

  @Test func theCurveIsTheCornersOwnQuarterSuperellipse() throws {
    let s = atScreenCorners(outline: proOutline)
    let p = s.screenCornerPoints(.topRight)
    #expect(p.first == Point(x: 3024, y: 70) && abs(p.last!.x - 2954) < 1e-5 && abs(p.last!.y) < 1e-5)
    for q in p {
      let u = 3024 - q.x
      #expect(abs(pow(abs(1 - u / 70), 4) + pow(abs(1 - q.y / 70), 4) - 1) < 1e-3)
    }
    let gaps = zip(p, p.dropFirst()).dropLast().map { a, b in hypot(a.x - b.x, a.y - b.y) }
    #expect(gaps.allSatisfy { abs($0 - 1) < 0.01 })
  }
}

@Suite struct ScreenCornerNavigationTests {
  @Test func lockWalksTheRoundedCornersThenReviewAndBackReturns() {
    var s = atScreenCorners()
    #expect(s.activeScreenCorner == .topLeft)
    var seen: [ScreenCornerID] = []
    while s.stage == .screenCorners {
      seen.append(s.activeScreenCorner)
      _ = s.press(.right)
      _ = s.press(.lock)
    }
    #expect(seen == [.topLeft, .topRight, .bottomRight, .bottomLeft] && s.stage == .review)
    _ = s.press(.back)
    #expect(s.stage == .screenCorners && s.activeScreenCorner == .bottomLeft)
    _ = s.press(.back)
    #expect(s.activeScreenCorner == .bottomRight)
    _ = s.press(.back)
    _ = s.press(.back)
    #expect(s.activeScreenCorner == .topLeft)
    _ = s.press(.back)
    #expect(s.stage == .shoulders && s.target == .shoulder)
  }

  @Test func reviewBackGoesToTheLastRoundedCornerOnThePro() {
    var s = atScreenCorners(outline: proOutline)
    _ = s.press(.lock)
    _ = s.press(.lock)
    #expect(s.stage == .review)
    _ = s.press(.back)
    #expect(s.stage == .screenCorners && s.activeScreenCorner == .topRight)
    _ = s.press(.back)
    #expect(s.activeScreenCorner == .topLeft)
    _ = s.press(.back)
    #expect(s.stage == .shoulders)
  }

  @Test func aCornerGoneBackToKeepsItsNudge() {
    var s = atScreenCorners()
    _ = s.press(.right)
    _ = s.press(.lock)
    _ = s.press(.back)
    #expect(s.screenCornerShape(.topLeft)?.radius == 71)
    #expect(s.screenCornerState(.topLeft) == .fitting)
  }

  @Test func sidesAndOtherNotchKeysAreInertHere() {
    var s = atScreenCorners()
    _ = s.press(.sides)
    _ = s.press(.toggleCorners)
    #expect(s.fit.sides == .mirrored && s.stage == .screenCorners)
  }
}

@Suite struct ScreenCornerReviewTests {
  private func review(_ outline: [ScreenCornerID: ScreenCornerOrigin]?) -> [ReviewRow] {
    var s = atScreenCorners(outline: outline)
    _ = s.press(.right)
    while s.stage == .screenCorners { _ = s.press(.lock) }
    return s.reviewRows.filter { $0.group == "Screen corners" }
  }

  @Test func rowsSayShapeAndStateAndTheBackLine() {
    let rows = review(proOutline)
    #expect(
      rows.map(\.label) == [
        "Top left corner", "Top right corner", "Bottom right corner", "Bottom left corner", "Screen corners",
      ])
    #expect(rows[0].value == "R 74 · n 4" && rows[0].detail == "fitted")
    #expect(rows[1].value == "R 70 · n 4" && rows[1].detail == "from macOS")
    #expect(rows[2].value == "square" && rows[2].detail == "square, as macOS reports")
    #expect(rows[3].value == "square")
    #expect(rows[4].value == "" && rows[4].detail == "⌫ goes back to any rounded corner")
  }

  @Test func theOtherRowsStayAndHaveNoGroup() {
    var s = atScreenCorners()
    while s.stage == .screenCorners { _ = s.press(.lock) }
    let rows = s.reviewRows
    #expect(rows.first?.label == "Centre" && rows.first?.group == nil)
    #expect(rows.filter { $0.group == nil }.map(\.label).last == "Reported")
    #expect(rows.filter { $0.group != nil }.count == 5)
  }
}

@Suite struct SquarerCornersControlTests {
  @Test func returnInReviewNeverOpensDetail() {
    var s = atScreenCorners(outline: proOutline)
    for _ in 0..<2 { _ = s.press(.lock) }
    #expect(s.stage == .review)
    #expect(s.press(.lock) == .save && s.stage == .review)
  }

  @Test func theOptionalControlIsLabelledAndKeyedD() {
    var s = atScreenCorners()
    for _ in 0..<4 {
      _ = s.press(.right)
      _ = s.press(.lock)
    }
    #expect(s.stage == .review)
    #expect(FitSession.squarerCornersControl == "Squarer corners (optional)")
    #expect(s.hud.keys.contains(KeyHint(keys: "D", action: "squarer corners (optional)")))
    _ = s.press(.refine)
    #expect(s.stage == .detail)
  }

  @Test func detailIsNotANumberedStageTab() {
    for kind in [FitKind.notch, .hole] { #expect(!Stage.sequence(for: kind).contains(.detail)) }
    var s = atScreenCorners()
    for _ in 0..<4 {
      _ = s.press(.right)
      _ = s.press(.lock)
    }
    _ = s.press(.refine)
    #expect(s.stage == .detail && !s.hud.stages.contains { $0.title == "Detail" })
  }
}

/// Start over and the quit card where the screen corners are fitted.
@Suite struct ScreenCornerStartOverTests {
  /// A session with a seed to replace, on the screen outline the Pro reports or on none.
  private func made(reported: Bool) -> FitSession {
    let start = HandFit.start(
      panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
    return FitSession(
      reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: true,
      screenOutline: reported ? proOutline : nil)
  }

  /// `made(reported:)` after the keys set every value they reach: the hole moved and sized, then the notch's box, its
  /// sides apart, a lower corner, a shoulder and the blink, then the first screen corner nudged and fitted and the
  /// second left not measured.
  private func fitted(reported: Bool) -> FitSession {
    var s = made(reported: reported)
    for key in [FitKey.mode, .right, .lock, .down, .back, .mode] { _ = s.press(key) }
    for key in [FitKey.left, .sides, .nextSide, .blink, .lock, .right, .lock, .right, .lock] { _ = s.press(key) }
    for key in [FitKey.right, .lock, .notMeasured, .notMeasured] { _ = s.press(key) }
    return s
  }

  @Test(arguments: [false, true])
  func startOverLeavesTheSessionAsItWasMade(_ reported: Bool) {
    let fresh = made(reported: reported)
    var s = fitted(reported: reported)
    #expect(s.fit.sides == .apart && s.side == .left && s.blinking && s.hole != s.holeStart)
    #expect(s.screenCorners[0].nudge == 1 && s.screenCorners[0].decision == .confirmed)
    #expect(s.screenCorners[1].decision == .notMeasured && s.activeScreenCorner != .topLeft)
    // the Pro's two rounded corners are done, so its fit is in the Review; with no outline two corners remain
    #expect(s.stage == (reported ? .review : .screenCorners))
    #expect(s.press(.startOver) == .none)
    #expect(s == fresh, "R leaves nothing of the fit, the screen corners included")

    var onTheCard = fitted(reported: reported)
    #expect(onTheCard.press(.escape) == .none && onTheCard.confirmingCancel)
    #expect(onTheCard.press(.startOver) == .none)
    #expect(onTheCard == fresh, "Esc then R leaves the same")

    var replacing = fitted(reported: reported)
    lockToReview(&replacing)
    #expect(replacing.press(.lock) == .none && replacing.confirmingReplace, "the Review asks before replacing the seed")
    #expect(replacing.press(.startOver) == .none)
    #expect(replacing == fresh, "R with the Review's question open leaves the same")
  }

  /// Through the keys R only closes the U question, so the question is open here when `startOver()` itself is called.
  @Test(arguments: [false, true])
  func startOverClosesTheNotMeasuredQuestion(_ reported: Bool) {
    var s = made(reported: reported)
    for key in [FitKey.lock, .lock, .lock, .right, .notMeasured] { _ = s.press(key) }
    #expect(s.stage == .screenCorners && s.confirmingNotMeasured && s.screenCorners[0].nudge == 1)
    s.startOver()
    #expect(s == made(reported: reported))
  }

  @Test func rDuringTheQuestionOnlyClosesItAndTheNextRStartsOver() {
    var s = atScreenCorners()
    _ = s.press(.right)
    _ = s.press(.notMeasured)
    #expect(s.press(.startOver) == .none)
    #expect(!s.confirmingNotMeasured && s.stage == .screenCorners, "the first R closes the question")
    #expect(s.screenCorners[0].nudge == 1 && s.screenCorners[0].decision == .pending, "and keeps the fit")
    #expect(s.press(.startOver) == .none)
    #expect(s == session(), "the next R starts over")
  }

  @Test func escDuringTheQuestionOnlyClosesItAndTheNextEscOpensTheCard() {
    var s = atScreenCorners()
    _ = s.press(.notMeasured)
    #expect(s.press(.escape) == .none && !s.confirmingNotMeasured && !s.confirmingCancel)
    #expect(s.press(.escape) == .none && s.confirmingCancel, "the next Esc opens the card")
    #expect(s.press(.escape) == .close, "and Esc on the card quits")
  }

  @Test func theQuitCardOverAScreenCornerHoldsEveryKeyButItsThree() {
    var s = atScreenCorners()
    _ = s.press(.right)
    let before = s
    #expect(s.press(.escape) == .none && s.confirmingCancel)
    let opened = s
    for key in everyKeyButTheQuitCardsThree {
      #expect(s.press(key) == .none, "\(key)")
      #expect(s == opened, "\(key) moved something behind the card")
    }
    #expect(s.press(.lock) == .none)
    #expect(s == before, "Return closes the card and fits no corner")
  }
}
