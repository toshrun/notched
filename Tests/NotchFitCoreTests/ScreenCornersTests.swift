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

/// A Mac17,2: macOS reports the top two corners rounded and the bottom two square.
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

/// A session at the Screen corners stage whose first pair was moved, so Return fits it without a question.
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
      "Goal: round each pair of screen corners to the bezel. → until both violet lines follow the bezel all the way round; a line vanishes: ← back. Return: next pair."
    #expect(typical.goal == goal)
    let reported = atScreenCorners(outline: proOutline).hud
    #expect(reported.goal == goal)
    let help = "A cut-off line: → once more. A line looks off the glass at either end: ← one step."
    #expect(typical.help == help && reported.help == help)
    #expect(session().hud.goal.hasPrefix("Goal: ") && session().hud.help == nil)
  }

  @Test func theHUDNamesThePairValueKeysAndInset() {
    var s = atScreenCorners(outline: proOutline)
    var h = s.hud
    #expect(h.target == "Screen corners" && h.value == "R 70 · n 4" && h.step == "4 px")
    #expect(h.detail == "on the outline macOS reports")
    #expect(
      h.keys.map(\.keys) == ["← →", "⇧", "⏎", "⌫", "U"]
        && h.keys.map(\.action) == ["outward / inward", "1 px", "next pair", "back", "unmeasured"])
    #expect(h.inset?.id == .topLeft && h.inset?.points == s.screenCornerPoints(.topLeft))
    _ = s.press(.right)
    _ = s.press(.right)
    h = s.hud
    #expect(h.detail == "+8 px from the outline macOS reports" && h.value == "R 78 · n 4")
    _ = s.press(.left, shift: true)
    #expect(s.hud.detail == "+7 px from the outline macOS reports")
    for _ in 0..<3 { _ = s.press(.left, shift: true) }
    for _ in 0..<2 { _ = s.press(.left) }
    #expect(s.hud.detail == "-4 px from the outline macOS reports")
    let typical = atScreenCorners().hud
    #expect(typical.value == "R 70 px" && typical.detail == "from a typical shape, n 4")
  }
}

@Suite struct ScreenCornerStateTests {
  @Test func withoutAnOutlineEveryCornerStartsTypicalAndTheTopPairIsFitting() {
    let s = atScreenCorners()
    #expect(!s.hasScreenOutline)
    for id in ScreenCornerID.allCases {
      #expect(s.screenCornerShape(id) == reportedRound)
    }
    #expect(s.hud.cornerChips.map(\.state) == ["fitting", "not set yet"])
    #expect(s.hud.cornerChips.map(\.status) == [.fitting, .next])
    #expect(s.hud.cornerChips.map(\.selected) == [true, false])
    #expect(s.hud.cornerChips.map(\.name) == ["Top corners", "Bottom corners"])
    #expect(s.hud.cornerChips.map(\.id) == [.top, .bottom])
  }

  @Test func theProSkipsTheSquarePairAndChipsSayWhy() {
    var s = atScreenCorners(outline: proOutline)
    #expect(s.hud.cornerChips.map(\.state) == ["fitting", "square"])
    _ = s.press(.lock)
    #expect(s.stage == .review, "the square bottom pair is skipped")
    #expect(s.screenCornerState(.top) == .fromMacOS && s.screenCornerState(.bottom) == .square)
    #expect(s.screenCornerShape(.bottomLeft) == nil && s.screenCornerPoints(.bottomLeft).isEmpty)
  }

  @Test func aMovedConfirmedPairIsFittedAndWithoutAnOutlineAllAre() {
    var s = atScreenCorners(outline: proOutline)
    _ = s.press(.right)
    _ = s.press(.lock)
    #expect(s.stage == .review && s.screenCornerState(.top) == .fitted)
    var t = atScreenCorners()
    _ = t.press(.right)
    _ = t.press(.lock)
    #expect(t.hud.cornerChips.map(\.state) == ["set · R 74", "fitting"])
    #expect(t.hud.cornerChips.map(\.status) == [.fitted, .fitting])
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
  @Test func uAsksOnceAndASecondUConfirmsForBothCorners() {
    var s = atScreenCorners()
    _ = s.press(.notMeasured)
    #expect(s.confirmingNotMeasured && s.hud.notice?.hasPrefix("Leave these corners unmeasured?") == true)
    #expect(
      s.hud.notice == "Leave these corners unmeasured? U or ⏎ leaves them · any other key keeps fitting",
      "the question speaks of both corners of the pair")
    #expect(s.hud.pointerHint == "Keys only · the lines follow the corners' own shape")
    #expect(s.activeScreenCornerPair == .top)
    _ = s.press(.notMeasured)
    #expect(!s.confirmingNotMeasured && s.hud.notice == nil)
    #expect(s.activeScreenCornerPair == .bottom)
    #expect(s.screenCornerState(.top) == .notMeasured)
    #expect(s.hud.cornerChips.map(\.state) == ["left unmeasured", "fitting"])
  }

  @Test func anyOtherKeyCancelsTheQuestionAndDoesNothingElse() {
    var s = atScreenCorners()
    _ = s.press(.notMeasured)
    _ = s.press(.right)
    #expect(!s.confirmingNotMeasured && s.activeScreenCornerPair == .top)
    #expect(s.screenCornerPairs[0].radius == 70 && s.screenCornerPairs[0].decision == .pending)
    _ = s.press(.notMeasured)
    _ = s.press(.blink)
    #expect(s.activeScreenCornerPair == .top && !s.confirmingNotMeasured, "another key cancels, it does not advance")
    _ = s.press(.notMeasured)
    #expect(s.confirmingNotMeasured, "a fresh U asks again")
  }

  @Test func returnOnAPairNeverMovedFromTheTypicalShapeAsksOnce() {
    var s = atScreenCorners()
    #expect(s.press(.lock) == .none)
    #expect(
      s.confirmingNotMeasured && s.activeScreenCornerPair == .top && s.screenCornerPairs[0].decision == .pending)
    #expect(s.hud.notice?.hasPrefix("Leave these corners unmeasured?") == true)
    _ = s.press(.lock)
    #expect(!s.confirmingNotMeasured && s.hud.notice == nil)
    #expect(s.screenCornerState(.top) == .notMeasured && s.activeScreenCornerPair == .bottom)
    #expect(s.hud.cornerChips.map(\.state) == ["left unmeasured", "fitting"])
  }

  @Test func anotherKeyAnswersNoAndThePairStaysToBeFitted() {
    var s = atScreenCorners()
    _ = s.press(.lock)
    _ = s.press(.right)
    #expect(
      !s.confirmingNotMeasured && s.activeScreenCornerPair == .top && s.screenCornerPairs[0].decision == .pending)
    #expect(s.screenCornerPairs[0].radius == 70, "the key that answers no does nothing else")
    _ = s.press(.right)
    _ = s.press(.lock)
    #expect(!s.confirmingNotMeasured && s.activeScreenCornerPair == .bottom, "once moved, Return fits it")
    #expect(s.screenCornerState(.top) == .fitted)
  }

  @Test func aMoveBackToTheStartAsksAgain() {
    var s = atScreenCorners()
    _ = s.press(.right)
    _ = s.press(.left)
    _ = s.press(.lock)
    #expect(s.confirmingNotMeasured)
  }

  @Test func aPairStartedFromTheOutlineIsExemptAndNeedsNoQuestion() {
    var s = atScreenCorners(outline: proOutline)
    _ = s.press(.lock)
    #expect(!s.confirmingNotMeasured && s.stage == .review)
    #expect(s.screenCornerState(.top) == .fromMacOS)
  }

  @Test func theLastTypicalPairAskedAndLeftUnmeasuredGoesToReview() {
    var s = atScreenCorners(outline: nil)
    nudged(&s)
    _ = s.press(.lock)
    _ = s.press(.lock)
    _ = s.press(.lock)
    #expect(s.stage == .review && s.screenCornerState(.bottom) == .notMeasured)
  }

  @Test func escapeDuringTheQuestionOnlyCancelsTheQuestion() {
    var s = atScreenCorners()
    _ = s.press(.notMeasured)
    #expect(s.press(.escape) == .none)
    #expect(!s.confirmingNotMeasured && !s.confirmingCancel && s.stage == .screenCorners)
    #expect(s.screenCornerPairs[0].decision == .pending)
  }

  @Test func theReviewRowsCarryTheirPairAndState() {
    var s = atScreenCorners(outline: proOutline)
    for _ in 0..<4 { _ = s.press(.lock) }
    let rows = s.reviewRows.filter { $0.group != nil }
    #expect(rows.compactMap(\.pair) == ScreenCornerPair.allCases)
    #expect(rows.compactMap(\.cornerState).count == 2)
    #expect(rows.first { $0.pair == .bottom }?.cornerState == .square)
    #expect(rows.filter { $0.pair == nil }.count == 1, "the back line")
  }

  @Test func uOutsideTheStageDoesNothing() {
    var s = session()
    _ = s.press(.notMeasured)
    #expect(!s.confirmingNotMeasured)
  }

  @Test func aNotMeasuredLastPairGoesToReviewAndTheRowSaysSo() {
    var s = atScreenCorners(outline: proOutline)
    _ = s.press(.notMeasured)
    _ = s.press(.notMeasured)
    #expect(s.stage == .review)
    let row = s.reviewRows.first { $0.label == "Top corners" }
    #expect(row?.detail == "not measured" && row?.value == "—")
  }

  @Test func theReviewHintSaysHowToGoBackAndSetAnUnmeasuredPair() {
    func hint(_ s: FitSession) -> String? { s.reviewRows.last { $0.group != nil && $0.pair == nil }?.detail }
    var s = atScreenCorners()
    nudged(&s)
    _ = s.press(.lock)
    nudged(&s)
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
    #expect(s.stage == .screenCorners && s.activeScreenCornerPair == .bottom, "⌫ lands on the unmeasured pair")
  }
}

@Suite struct ScreenCornerStepTests {
  @Test func rightIsInwardAndLeftOutwardByFourAndShiftByOne() {
    var s = atScreenCorners(outline: proOutline)
    #expect(s.screenCornerPairs[0].radius == 70)
    #expect(FitSession.screenCornerStep(shift: false) == 4 && FitSession.screenCornerStep(shift: true) == 1)
    _ = s.press(.right)
    #expect(s.screenCornerPairs[0].radius == 74 && s.screenCornerShape(.topLeft)?.radius == 74)
    _ = s.press(.left, shift: true)
    #expect(s.screenCornerPairs[0].radius == 73)
    _ = s.press(.left)
    _ = s.press(.left)
    #expect(s.screenCornerPairs[0].radius == 65 && s.screenCornerShape(.topRight)?.radius == 65)
    let before = s.screenCornerPairs
    _ = s.press(.up)
    _ = s.press(.down)
    #expect(s.screenCornerPairs == before, "vertical keys are ignored")
  }

  @Test func withoutAnOutlineTheKeysMoveTheSameWholePx() {
    var s = atScreenCorners()
    _ = s.press(.right)
    #expect(s.screenCornerShape(.topLeft)?.radius == 74 && s.hud.value == "R 74 px")
    _ = s.press(.left, shift: true)
    #expect(s.screenCornerShape(.topLeft)?.radius == 73)
  }

  @Test func theRadiusStopsAtOnePixelAndHalfTheShorterSide() {
    var s = atScreenCorners()
    #expect(s.screenCornerRadiusLimit == 982)
    for _ in 0..<100 { _ = s.press(.left) }
    #expect(s.screenCornerShape(.topLeft)?.radius == 1 && s.screenCornerPairs[0].radius == 1)
    _ = s.press(.right)
    #expect(s.screenCornerShape(.topLeft)?.radius == 5, "one press back leaves the limit at once")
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
    #expect(s.screenCornerPairs.allSatisfy { $0.start == .square })
    #expect(s.screenCornerShape(.topLeft) == nil && s.screenCornerState(.top) == .square)
    #expect(s.stage == .review, "no rounded pair is left to fit")
  }

  @Test func aReportedRadiusOutsideTheLimitsIsHeldAtTheStart() {
    let big: [ScreenCornerID: ScreenCornerOrigin] = [
      .topLeft: .reported(.superellipse(radius: 5000, exponent: 4)),
      .topRight: .reported(.superellipse(radius: 5000, exponent: 4)),
      .bottomRight: .reported(.superellipse(radius: 0.25, exponent: 4)),
      .bottomLeft: .reported(.superellipse(radius: 0.25, exponent: 4)),
    ]
    var s = atScreenCorners(outline: big)
    #expect(s.screenCornerShape(.topLeft)?.radius == 982)
    _ = s.press(.right)
    #expect(s.screenCornerShape(.topLeft)?.radius == 982, "the first → does not move outward")
    _ = s.press(.left)
    #expect(s.screenCornerShape(.topLeft)?.radius == 978)
    _ = s.press(.lock)
    #expect(s.screenCornerShape(.bottomRight)?.radius == 1)
    _ = s.press(.left)
    #expect(s.screenCornerShape(.bottomRight)?.radius == 1, "← cannot go below 1 px")
    _ = s.press(.right)
    #expect(s.screenCornerShape(.bottomRight)?.radius == 5)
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
  @Test func lockWalksTheRoundedPairsThenReviewAndBackReturns() {
    var s = atScreenCorners()
    #expect(s.activeScreenCornerPair == .top)
    var seen: [ScreenCornerPair] = []
    for _ in 0..<10 where s.stage == .screenCorners {
      seen.append(s.activeScreenCornerPair)
      _ = s.press(.right)
      _ = s.press(.lock)
    }
    #expect(seen == [.top, .bottom] && s.stage == .review)
    _ = s.press(.back)
    #expect(s.stage == .screenCorners && s.activeScreenCornerPair == .bottom)
    _ = s.press(.back)
    #expect(s.activeScreenCornerPair == .top)
    _ = s.press(.back)
    #expect(s.stage == .shoulders && s.target == .shoulder)
  }

  @Test func reviewBackGoesToTheLastRoundedPairOnThePro() {
    var s = atScreenCorners(outline: proOutline)
    _ = s.press(.lock)
    #expect(s.stage == .review)
    _ = s.press(.back)
    #expect(s.stage == .screenCorners && s.activeScreenCornerPair == .top)
    _ = s.press(.back)
    #expect(s.stage == .shoulders)
  }

  @Test func aPairGoneBackToKeepsItsRadius() {
    var s = atScreenCorners()
    _ = s.press(.right)
    _ = s.press(.lock)
    _ = s.press(.back)
    #expect(s.screenCornerShape(.topLeft)?.radius == 74 && s.screenCornerShape(.topRight)?.radius == 74)
    #expect(s.screenCornerState(.top) == .fitting)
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
    for _ in 0..<10 where s.stage == .screenCorners { _ = s.press(.lock) }
    return s.reviewRows.filter { $0.group == "Screen corners" }
  }

  @Test func rowsSayShapeAndStateAndTheBackLine() {
    let rows = review(proOutline)
    #expect(rows.map(\.label) == ["Top corners", "Bottom corners", "Screen corners"])
    #expect(rows[0].value == "R 74 · n 4" && rows[0].detail == "fitted")
    #expect(rows[1].value == "square" && rows[1].detail == "square, as macOS reports")
    #expect(rows[2].value == "" && rows[2].detail == "⌫ goes back to any rounded corner")
  }

  @Test func theOtherRowsStayAndHaveNoGroup() {
    var s = atScreenCorners()
    fitToReview(&s)
    let rows = s.reviewRows
    #expect(rows.first?.label == "Centre" && rows.first?.group == nil)
    #expect(rows.filter { $0.group == nil }.map(\.label).last == "Reported")
    #expect(rows.filter { $0.group != nil }.count == 3)
  }
}

/// Every corner reported as a superellipse of exponent 4 and radius `radius`.
private func outline(radius: Double) -> [ScreenCornerID: ScreenCornerOrigin] {
  Dictionary(
    uniqueKeysWithValues: ScreenCornerID.allCases.map {
      ($0, ScreenCornerOrigin.reported(.superellipse(radius: radius, exponent: 4)))
    })
}

/// The panel's width and height of `session`'s fixtures.
private let panelWidth = 3024
private let panelHeight = 1964

/// A session at the Screen corners stage with the pair of `id` active.
private func at(_ id: ScreenCornerID, outline: [ScreenCornerID: ScreenCornerOrigin]?) -> FitSession {
  var s = atScreenCorners(outline: outline)
  for _ in 0..<4 where s.activeScreenCornerPair != id.pair {
    // Return fits a pair the outline starts; a typical one is asked about first, and the second Return leaves it
    _ = s.press(.lock)
    if s.confirmingNotMeasured { _ = s.press(.lock) }
  }
  return s
}

@Suite struct ScreenCornerCropTests {
  @Test(arguments: ScreenCornerID.allCases, [20.0, 64, 120, 400])
  func theCropIs100By34ContainsTheDiagonalPointAndStaysInThePanel(_ id: ScreenCornerID, _ radius: Double) throws {
    let s = at(id, outline: outline(radius: radius))
    let crop = s.screenCornerCrop(id)
    #expect(crop.width == 100 && crop.height == 34)
    #expect(crop.x >= 0 && crop.y >= 0 && crop.x + crop.width <= panelWidth && crop.y + crop.height <= panelHeight)
    // the curve crosses the panel's diagonal this far from both screen edges
    let d = radius * (1 - pow(2, -0.25))
    let x = id.isRight ? Double(panelWidth) - d : d
    let y = id.isBottom ? Double(panelHeight) - d : d
    #expect(Double(crop.x) <= x && x <= Double(crop.x + crop.width), "\(id) R \(radius) x")
    #expect(Double(crop.y) <= y && y <= Double(crop.y + crop.height), "\(id) R \(radius) y")
  }

  /// The rule by hand: x = round(diagonal x - 50), y = round(diagonal y - 17), then moved inside the panel
  /// (x within 0...2924, y within 0...1930). The diagonal point is R * (1 - 2^-0.25) = 0.1591 R from both edges.
  @Test(arguments: [
    // R 64: 10.18 px in, so every crop is clamped against the panel
    (ScreenCornerID.topLeft, 64.0, 0, 0), (.topRight, 64, 2924, 0), (.bottomRight, 64, 2924, 1930),
    (.bottomLeft, 64, 0, 1930),
    // R 120: 19.09 px in; the vertical position is centred, the horizontal one is still clamped
    (.topLeft, 120, 0, 2), (.topRight, 120, 2924, 2), (.bottomRight, 120, 2924, 1928), (.bottomLeft, 120, 0, 1928),
    // R 400: 63.64 px in; centred both ways
    (.topLeft, 400, 14, 47), (.topRight, 400, 2910, 47), (.bottomRight, 400, 2910, 1883), (.bottomLeft, 400, 14, 1883),
  ])
  func theCropIsCentredOnTheDiagonalPointThenMovedInsideThePanel(
    _ id: ScreenCornerID, _ radius: Double, _ x: Int, _ y: Int
  ) {
    #expect(
      at(id, outline: outline(radius: radius)).screenCornerCrop(id) == PixelRect(x: x, y: y, width: 100, height: 34),
      "\(id) R \(radius)")
  }

  /// A pair of R 20 at the bottom: the crop shows its left corner, whose curve starts on the left edge and ends on the
  /// bottom edge, so its last point lies on the panel's edge and belongs to the last row.
  @Test func dotsOfABottomCornerKeepTheEdgePointInTheLastRowAndRepeatNone() throws {
    let s = at(.bottomLeft, outline: outline(radius: 20))
    let inset = try #require(s.hud.inset)
    #expect(inset.id == .bottomLeft)
    let dots = inset.dots.map { [Int($0.x), Int($0.y)] }
    // from (0, 1944) on the left edge to (20, 1964) on the bottom edge, one entry per px
    #expect(dots.first == [0, 1944])
    #expect(dots.allSatisfy { $0[0] >= 0 && $0[0] <= 20 && $0[1] >= 1944 && $0[1] <= 1963 })
    #expect(dots.last?[1] == 1963 && dots.contains([19, 1963]))
    #expect(Set(dots).count == dots.count)
  }

  @Test(arguments: ScreenCornerID.allCases)
  func theCropMovesWithTheRadius(_ id: ScreenCornerID) {
    var s = at(id, outline: outline(radius: 120))
    let before = s.screenCornerCrop(id)
    _ = s.press(.right)
    #expect(s.screenCornerCrop(id) != before, "inward moves the picture with the curve")
    #expect(s.hud.inset?.crop == s.screenCornerCrop(id.pair.corners[0]))
  }

  @Test func aCropAtThePanelEdgeIsMovedBackInsideNotShrunk() {
    // a corner of R 20 puts its diagonal point 3.3 px from the edges: the crop sits flush with them
    #expect(
      at(.topLeft, outline: outline(radius: 20)).screenCornerCrop(.topLeft)
        == PixelRect(x: 0, y: 0, width: 100, height: 34))
    #expect(
      at(.bottomRight, outline: outline(radius: 20)).screenCornerCrop(.bottomRight)
        == PixelRect(x: panelWidth - 100, y: panelHeight - 34, width: 100, height: 34))
  }
}

@Suite struct ScreenCornerGlassTests {
  @Test(arguments: ScreenCornerID.allCases)
  func pxOutsideTheCurveAreBezelAndPxInsideAreGlassInEveryCorner(_ id: ScreenCornerID) {
    let s = at(id, outline: outline(radius: 64))
    func glass(_ u: Int, _ v: Int) -> Bool {
      s.screenCornerGlassContains(id, x: id.isRight ? panelWidth - 1 - u : u, y: id.isBottom ? panelHeight - 1 - v : v)
    }
    #expect(!glass(0, 0), "the very corner is bezel")
    #expect(!glass(3, 3))
    // the curve's diagonal point is 10.5 px in
    #expect(!glass(9, 9) && glass(11, 11))
    #expect(glass(40, 40), "deep inside")
    #expect(glass(0, 70) && glass(70, 0) && glass(0, 100) && glass(100, 0), "past the radius along an edge is glass")
    #expect(!glass(0, 10), "on the edge, short of the radius, the px is bezel")
  }

  @Test func aSquareCornerIsAllGlass() {
    let s = at(.topRight, outline: proOutline)
    #expect(s.screenCornerGlassContains(.bottomLeft, x: 0, y: panelHeight - 1))
  }

  @Test func theGlassFollowsTheRadius() {
    var s = at(.topLeft, outline: outline(radius: 64))
    #expect(!s.screenCornerGlassContains(.topLeft, x: 9, y: 9))
    _ = s.press(.left)
    _ = s.press(.left)
    #expect(s.screenCornerGlassContains(.topLeft, x: 9, y: 9), "outward 8 px of radius opens the corner up")
  }

  @Test func theInsetCarriesTheGlassOfItsCropAndDotsThatLieOnTheCurve() throws {
    let s = at(.topLeft, outline: outline(radius: 64))
    let inset = try #require(s.hud.inset)
    #expect(inset.glass.count == 100 * 34)
    // the crop starts at the panel's corner: the first px is bezel and the last of the first row is glass
    #expect(inset.glass[0] == false && inset.glass[99] == true)
    #expect(!inset.dots.isEmpty)
    for d in inset.dots {
      #expect(d.x >= Double(inset.crop.x) && d.x < Double(inset.crop.x + 100) && d.y < Double(inset.crop.y + 34))
    }
  }
}

@Suite struct ScreenCornerTitleTests {
  @Test func eachPairIsNamedWithItsPlaceAmongTheRoundedPairs() {
    var s = atScreenCorners(outline: outline(radius: 64))
    var titles: [String] = []
    for _ in 0..<2 {
      titles.append(s.hud.cornerTitle)
      _ = s.press(.lock)
    }
    #expect(titles == ["Top corners, 1 of 2", "Bottom corners, 2 of 2"])
  }

  @Test func aSquarePairIsNotCountedAndAOneSidedPairIs() {
    let s = atScreenCorners(outline: proOutline)
    #expect(s.hud.cornerTitle == "Top corners, 1 of 1")
    var square = atScreenCorners(
      outline: [
        .topLeft: .square, .topRight: .reported(reportedRound), .bottomRight: .reported(reportedRound),
        .bottomLeft: .reported(reportedRound),
      ])
    #expect(square.hud.cornerTitle == "Top corners, 1 of 2")
    _ = square.press(.lock)
    #expect(square.hud.cornerTitle == "Bottom corners, 2 of 2")
  }

  @Test func theTitleIsEmptyOutsideTheStage() {
    var s = atScreenCorners(outline: outline(radius: 64))
    _ = s.press(.back)
    #expect(s.stage == .shoulders && s.hud.cornerTitle.isEmpty)
    #expect(session().hud.cornerTitle.isEmpty)
  }
}

@Suite struct ScreenCornerGuidesTests {
  @Test(arguments: ScreenCornerID.allCases, [20.0, 64, 120, 400])
  func thePatchHoldsTheCurveAndTheArrowAndTheArrowPointsAtTheCorner(_ id: ScreenCornerID, _ radius: Double) throws {
    let s = at(id, outline: outline(radius: radius))
    #expect(s.screenCornerGuides.map(\.id) == id.pair.corners, "one for each corner of the pair, left then right")
    let g = try #require(s.screenCornerGuides.first { $0.id == id })
    let corner = Point<PanelPixels>(x: id.isRight ? Double(panelWidth) : 0, y: id.isBottom ? Double(panelHeight) : 0)
    #expect(g.patch.width == g.patch.height && g.patch.width == max(300, Int(2 * radius)))
    // anchored at the panel's corner
    #expect(g.patch.x == (id.isRight ? panelWidth - g.patch.width : 0))
    #expect(g.patch.y == (id.isBottom ? panelHeight - g.patch.height : 0))
    func inPatch(_ p: Point<PanelPixels>) -> Bool {
      p.x >= Double(g.patch.x) && p.x <= Double(g.patch.x + g.patch.width) && p.y >= Double(g.patch.y)
        && p.y <= Double(g.patch.y + g.patch.height)
    }
    for p in s.screenCornerPoints(id) { #expect(inPatch(p), "\(id) R \(radius) curve \(p)") }
    #expect(inPatch(g.tail) && inPatch(g.tip))
    let length = ((g.tail.x - g.tip.x) * (g.tail.x - g.tip.x) + (g.tail.y - g.tip.y) * (g.tail.y - g.tip.y))
      .squareRoot()
    #expect(abs(length - 160) < 1e-9)
    // the tip is nearer the corner than the tail, on the diagonal, and 24 px off the curve's diagonal point
    func distance(_ a: Point<PanelPixels>, _ b: Point<PanelPixels>) -> Double {
      ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot()
    }
    #expect(distance(g.tip, corner) < distance(g.tail, corner))
    #expect(abs((g.tip.x - corner.x).magnitude - (g.tip.y - corner.y).magnitude) < 1e-9, "on the diagonal")
    let d = radius * (1 - pow(2, -0.25)) * 2.0.squareRoot()
    #expect(abs(distance(g.tip, corner) - (d + 24)) < 1e-9)
  }

  @Test func thereAreNoGuidesOutsideTheStageOrOnASquarePair() {
    var s = atScreenCorners(outline: outline(radius: 64))
    #expect(s.screenCornerGuides.count == 2)
    _ = s.press(.back)
    #expect(s.screenCornerGuides.isEmpty)
    #expect(session(outline: outline(radius: 64)).screenCornerGuides.isEmpty)
    // a square pair is never active, so the guides are empty only when nothing is rounded: no stage at all
    #expect(
      session(outline: [.topLeft: .square, .topRight: .square, .bottomRight: .square, .bottomLeft: .square])
        .screenCornerGuides.isEmpty)
  }
}

@Suite struct ScreenCornerFirstViewTests {
  @Test(arguments: ScreenCornerID.allCases, [true, false])
  func theFirstViewOfEveryCornerDrawsDots(_ id: ScreenCornerID, _ reported: Bool) throws {
    // no outline starts on the typical R 70 n 4; an outline starts on the reported shape
    let s = at(id, outline: reported ? outline(radius: 64) : nil)
    #expect(!s.screenCornerPoints(id).isEmpty)
    #expect(s.screenCornersDrawn.contains(id))
    let window = PixelRect(
      x: id.isRight ? panelWidth - 120 : 0, y: id.isBottom ? panelHeight - 120 : 0, width: 120, height: 120)
    let image = s.raster(window: window, apronDistance: 12)
    let marks = stride(from: 0, to: image.count, by: 4).filter { image[$0 + 3] != 0 }.count
    #expect(marks > 60, "\(id): the curve is drawn at once, \(marks) px")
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
  /// A session with a seed to replace, on the screen outline a Mac17,2 reports or on none.
  private func made(reported: Bool) -> FitSession {
    let start = HandFit.start(
      panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
    return FitSession(
      reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: true,
      screenOutline: reported ? proOutline : nil)
  }

  /// `made(reported:)` after the keys set every value they reach: the hole moved and sized, then the notch's box, its
  /// sides apart, a lower corner, a shoulder and the blink, then the top pair moved and fitted and the bottom one left
  /// not measured (square on a Mac17,2, so nothing is asked there).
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
    #expect(s.screenCornerPairs[0].radius == 74 && s.screenCornerPairs[0].decision == .confirmed)
    #expect(s.screenCornerPairs[1].decision == (reported ? .pending : .notMeasured))
    #expect(s.stage == .review && s.activeScreenCornerPair == (reported ? .top : .bottom))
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
    #expect(s.stage == .screenCorners && s.confirmingNotMeasured && s.screenCornerPairs[0].radius == 74)
    s.startOver()
    #expect(s == made(reported: reported))
  }

  @Test func rDuringTheQuestionOnlyClosesItAndTheNextRStartsOver() {
    var s = atScreenCorners()
    _ = s.press(.right)
    _ = s.press(.notMeasured)
    #expect(s.press(.startOver) == .none)
    #expect(!s.confirmingNotMeasured && s.stage == .screenCorners, "the first R closes the question")
    #expect(
      s.screenCornerPairs[0].radius == 74 && s.screenCornerPairs[0].decision == .pending, "and keeps the fit")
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
    #expect(s == before, "Return closes the card and fits no pair")
  }
}
