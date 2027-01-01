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

/// A session in the Screen corners stage: one Return from the width.
private func atScreenCorners(outline: [ScreenCornerID: ScreenCornerOrigin]? = nil) -> FitSession {
  var s = session(outline: outline)
  _ = s.press(.lock)
  return s
}

/// A session at the Screen corners stage whose first pair was moved, so Return confirms it.
private func nudged(_ s: inout FitSession) { _ = s.press(.right) }

@Suite struct ScreenCornerStageTests {
  @Test func theStageIsTheSecondOfThreeStepsAndNamedScreenCorners() {
    #expect(Stage.screenCorners.title == "Screen corners")
    #expect(Stage.sequence(for: .notch) == [.box, .corners, .shoulders, .detail, .screenCorners, .review])
    #expect(Stage.sequence(for: .hole) == [.place, .size, .review])
    var s = atScreenCorners()
    #expect(s.stage == .screenCorners)
    let h = s.hud
    #expect(h.stages.map(\.title) == ["Notch", "Screen corners", "Save"])
    #expect(h.stages.map(\.state) == [.done, .current, .upcoming])
    #expect(h.stages[1].number == 2)
    _ = s.press(.back)
    #expect(s.stage == .box)
  }

  @Test func cornerShapeIsAPartOfTheNotchStep() {
    var s = session()
    for _ in 0..<3 { _ = s.press(.adjust) }
    #expect(s.stage == .detail)
    #expect(s.hud.stages.map(\.state) == [.current, .upcoming, .upcoming])
  }

  @Test func theCardNamesThePairAndItsRadius() {
    var s = atScreenCorners(outline: proOutline)
    #expect(s.stepCard?.label == "Top corners" && s.stepCard?.value == "R 70px")
    _ = s.press(.right)
    _ = s.press(.right)
    #expect(s.stepCard?.value == "R 78px")
    _ = s.press(.left, shift: true)
    #expect(s.stepCard?.value == "R 77px")
    for _ in 0..<3 { _ = s.press(.left, shift: true) }
    for _ in 0..<2 { _ = s.press(.left) }
    #expect(s.stepCard?.value == "R 66px")
    #expect(atScreenCorners().stepCard?.value == "R 70px")
  }
}

@Suite struct ScreenCornerStateTests {
  @Test func withoutAnOutlineEveryCornerStartsTypicalAndTheTopPairIsFitting() {
    let s = atScreenCorners()
    #expect(!s.hasScreenOutline)
    for id in ScreenCornerID.allCases {
      #expect(s.screenCornerShape(id) == reportedRound)
    }
    #expect(ScreenCornerPair.allCases.map(s.screenCornerState) == [.fitting, .next])
    #expect(s.activeScreenCornerPair == .top && s.stepCard?.label == "Top corners")
  }

  @Test func theProSkipsTheSquarePairAndItsStateSaysWhy() {
    var s = atScreenCorners(outline: proOutline)
    #expect(ScreenCornerPair.allCases.map(s.screenCornerState) == [.fitting, .square])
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
    #expect(ScreenCornerPair.allCases.map(t.screenCornerState) == [.fitted, .fitting])
    #expect(t.screenCornerPair(.top).radius == 74)
  }

  @Test func allSquareSkipsTheStage() {
    let square = Dictionary(uniqueKeysWithValues: ScreenCornerID.allCases.map { ($0, ScreenCornerOrigin.square) })
    var s = session(outline: square)
    _ = s.press(.lock)
    #expect(s.stage == .review)
    _ = s.press(.back)
    #expect(s.stage == .box)
  }
}

@Suite struct ScreenCornerNotMeasuredTests {
  @Test func uLeavesBothCornersOfThePairOutAtOnce() {
    var s = atScreenCorners()
    #expect(s.press(.notMeasured) == .none)
    #expect(s.hud.notice == nil && s.activeScreenCornerPair == .bottom)
    #expect(s.screenCornerState(.top) == .notMeasured)
    #expect(ScreenCornerPair.allCases.map(s.screenCornerState) == [.notMeasured, .fitting])
  }

  /// A typical shape nobody moved is a guess: Return leaves it out, never saved as fitted, and asks nothing. With the
  /// bottom pair one too, both are left out and Save is next (decision 253.46); with the bottom pair moved, Return on
  /// the top goes to it.
  @Test func returnOnAPairNeverMovedFromTheTypicalShapeLeavesItOut() {
    var s = atScreenCorners()
    #expect(s.press(.lock) == .none)
    #expect(s.hud.notice == nil)
    #expect(s.stage == .review)
    #expect(ScreenCornerPair.allCases.map(s.screenCornerState) == [.notMeasured, .notMeasured])
    _ = s.press(.back)
    _ = s.press(.right)
    _ = s.press(.back)
    #expect(s.activeScreenCornerPair == .top)
    _ = s.press(.lock)
    #expect(s.screenCornerState(.top) == .notMeasured && s.activeScreenCornerPair == .bottom)
  }

  @Test func aMovedTypicalPairIsConfirmedByReturn() {
    var s = atScreenCorners()
    _ = s.press(.right)
    _ = s.press(.lock)
    #expect(s.activeScreenCornerPair == .bottom && s.screenCornerState(.top) == .fitted)
  }

  @Test func aMoveBackToTheStartIsLeftOutAgain() {
    var s = atScreenCorners()
    _ = s.press(.right)
    _ = s.press(.left)
    _ = s.press(.lock)
    #expect(s.screenCornerState(.top) == .notMeasured)
  }

  @Test func aPairStartedFromTheOutlineIsExemptAndNeedsNoQuestion() {
    var s = atScreenCorners(outline: proOutline)
    _ = s.press(.lock)
    #expect(s.stage == .review)
    #expect(s.screenCornerState(.top) == .fromMacOS)
  }

  @Test func theLastTypicalPairLeftOutGoesToReview() {
    var s = atScreenCorners(outline: nil)
    nudged(&s)
    _ = s.press(.lock)
    _ = s.press(.lock)
    #expect(s.stage == .review && s.screenCornerState(.bottom) == .notMeasured)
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
    let before = s
    _ = s.press(.notMeasured)
    #expect(s == before)
  }

  @Test func aNotMeasuredLastPairGoesToReviewAndTheRowSaysSo() {
    var s = atScreenCorners(outline: proOutline)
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
    #expect(s.screenCornerShape(.topLeft)?.radius == 74 && s.stepCard?.value == "R 74px")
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
    #expect(s.stage == .box && s.target == .width)
  }

  @Test func reviewBackGoesToTheLastRoundedPairOnThePro() {
    var s = atScreenCorners(outline: proOutline)
    _ = s.press(.lock)
    #expect(s.stage == .review)
    _ = s.press(.back)
    #expect(s.stage == .screenCorners && s.activeScreenCornerPair == .top)
    _ = s.press(.back)
    #expect(s.stage == .box)
  }

  @Test func aPairGoneBackToKeepsItsRadius() {
    var s = atScreenCorners()
    _ = s.press(.right)
    _ = s.press(.lock)
    _ = s.press(.back)
    #expect(s.screenCornerShape(.topLeft)?.radius == 74 && s.screenCornerShape(.topRight)?.radius == 74)
    #expect(s.screenCornerState(.top) == .fitting)
  }

  @Test func theNotchsKeysAreInertHere() {
    var s = atScreenCorners()
    let before = s
    _ = s.press(.adjust)
    _ = s.press(.toggleCorners)
    #expect(s == before)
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
    // Return fits a pair the outline starts; U leaves a typical one out, where Return would leave both (253.46)
    _ = s.press(outline == nil ? .notMeasured : .lock)
  }
  return s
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

@Suite struct SaveReturnTests {
  @Test func returnInReviewNeverOpensDetail() {
    var s = atScreenCorners(outline: proOutline)
    for _ in 0..<2 { _ = s.press(.lock) }
    #expect(s.stage == .review)
    #expect(s.press(.lock) == .save && s.stage == .review)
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

  /// `made(reported:)` after the keys set every value they reach: the hole moved and sized, then the notch's box, a
  /// lower corner, a shoulder and the blink, then the top pair moved and fitted and the bottom one left not measured
  /// (square on a Mac17,2, so U does nothing there).
  private func fitted(reported: Bool) -> FitSession {
    var s = made(reported: reported)
    for key in [FitKey.mode, .right, .lock, .down, .back, .mode] { _ = s.press(key) }
    for key in [FitKey.left, .adjust, .right, .adjust, .right, .blink, .lock] { _ = s.press(key) }
    for key in [FitKey.right, .lock, .notMeasured] { _ = s.press(key) }
    return s
  }

  @Test(arguments: [false, true])
  func startOverLeavesTheSessionAsItWasMade(_ reported: Bool) {
    let fresh = made(reported: reported)
    var s = fitted(reported: reported)
    #expect(s.fit != s.start && s.fit.shoulder == 1 && s.blinking && s.hole != s.holeStart)
    #expect(s.screenCornerPairs[0].radius == 74 && s.screenCornerPairs[0].decision == .confirmed)
    #expect(s.screenCornerPairs[1].decision == (reported ? .pending : .notMeasured))
    #expect(s.stage == .review && s.activeScreenCornerPair == (reported ? .top : .bottom))
    #expect(s.press(.startOver) == .none)
    #expect(s == fresh, "R leaves nothing of the fit, the screen corners included")

    var onTheCard = fitted(reported: reported)
    #expect(onTheCard.press(.escape) == .none && onTheCard.confirmingCancel)
    #expect(onTheCard.press(.startOver) == .none)
    #expect(onTheCard == fresh, "Esc then R leaves the same")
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
