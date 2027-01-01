import Foundation
import NotchFitCore
import NotchedCore
import NotchedDesign
import Testing

private func point(_ x: Double, _ y: Double) -> Point<PanelPixels> { Point(x: x, y: y) }

@Suite struct PointerZoneTests {
  private let box = fit(halfWidth: 184, depth: 64, corner: 20, shoulder: 8)

  @Test func theBoxStageHasSidesAndTheBottom() {
    #expect(box.target(at: point(1328, 30), stage: .box) == .width)
    #expect(box.target(at: point(1330, 30), stage: .box) == .width)
    #expect(box.target(at: point(1696 + 20, 30), stage: .box) == .width)
    #expect(box.target(at: point(1512, 64), stage: .box) == .depth)
    #expect(box.target(at: point(1512, 64 + 24), stage: .box) == .depth)
    // beyond 24 px of the outline nothing is live, in the middle of the notch included
    #expect(box.target(at: point(1512, 20), stage: .box) == nil)
    #expect(box.target(at: point(1328 - 25, 30), stage: .box) == nil)
    #expect(box.target(at: point(1512, 64 + 25), stage: .box) == nil)
  }

  @Test func theCornersStageIsInsideEitherLowerCorner() {
    #expect(box.target(at: point(1340, 55), stage: .corners) == .cornerRadius)
    #expect(box.target(at: point(1512 + 172, 55), stage: .corners) == .cornerRadius)
    #expect(box.target(at: point(1512, 30), stage: .corners) == nil)
    #expect(box.target(at: point(1340, 10), stage: .corners) == nil)
    var elliptical = box
    elliptical.toggleCircular()
    #expect(elliptical.target(at: point(1330, 40), stage: .corners) == .cornerY)  // nearer the side: tall and thin
    #expect(elliptical.target(at: point(1340, 62), stage: .corners) == .cornerX)
  }

  @Test func aCornerOfZeroStillHasAZone() {
    let f = fit(halfWidth: 184, depth: 64, corner: 0)
    #expect(f.target(at: point(1335, 60), stage: .corners) == .cornerRadius)
  }

  @Test func theShouldersStageIsBesideTheTopOfASide() {
    #expect(box.target(at: point(1328 - 4, 4), stage: .shoulders) == .shoulder)
    #expect(box.target(at: point(1696 + 10, 10), stage: .shoulders) == .shoulder)
    #expect(box.target(at: point(1328 - 4, 40), stage: .shoulders) == nil)
    #expect(box.target(at: point(1512, 4), stage: .shoulders) == nil)
  }

  @Test func otherStagesZonesAreInert() {
    #expect(box.target(at: point(1328, 30), stage: .corners) == nil)
    #expect(box.target(at: point(1328, 30), stage: .shoulders) == nil)
    #expect(box.target(at: point(1340, 55), stage: .shoulders) == nil)
    #expect(box.target(at: point(1328 - 4, 4), stage: .box) == .width)  // the side's own zone, not the shoulder's
    for p in [point(1328, 30), point(1512, 64), point(1340, 55), point(1324, 4)] {
      #expect(box.target(at: p, stage: .review) == nil)
    }
  }

  @Test func aDragSnapsToThePixelUnderThePointerMirrored() {
    let f = fit(halfWidth: 185, depth: 64)
    // the pixel under the pointer becomes the dot: column 1327 puts the edge at 1328
    #expect(f.settingTarget(.width, at: point(1327.4, 30)).width == 368)
    #expect(f.settingTarget(.width, at: point(1696.9, 30)).width == 368)  // its mirror, column 1696
    #expect(f.settingTarget(.width, at: point(1300, 30)).width == 422)  // dot column 1300: edge 1301
    #expect(f.settingTarget(.depth, at: point(1512, 70.8)).depth == 70)
    #expect(f.settingTarget(.depth, at: point(1512, 70.8)).left == f.left)
  }

  @Test func aCornerDragSetsTheRadiiFromThePixel() {
    let f = fit(halfWidth: 184, depth: 64)
    // 20 px in from the side and 20 px up from the bottom
    let p = f.settingTarget(.cornerRadius, at: point(1347.5, 44.5))
    #expect(p.cornerX == 20 && p.cornerY == 20)
    var elliptical = f
    elliptical.toggleCircular()
    let e = elliptical.settingTarget(.cornerX, at: point(1337.5, 60))
    #expect(e.cornerX == 10 && e.cornerY == 0)
    #expect(elliptical.settingTarget(.cornerY, at: point(1337.5, 50)).cornerY == 14)
  }

  @Test func aShoulderDragSetsTheRadiusFromTheDistanceToTheSide() {
    let f = fit(halfWidth: 184, depth: 64, corner: 20)
    #expect(f.settingTarget(.shoulder, at: point(1327.5, 3)).shoulder == 1)
    #expect(f.settingTarget(.shoulder, at: point(1320.5, 3)).shoulder == 8)
    #expect(f.settingTarget(.shoulder, at: point(1696 + 7.5, 3)).shoulder == 8)
    #expect(f.settingTarget(.shoulder, at: point(1400, 3)).shoulder == 0)  // inside the notch: the minimum
  }
}

@Suite struct SessionFlowTests {
  private func session(replaces: Bool = false) -> FitSession {
    let start = HandFit.start(
      panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
    return FitSession(reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: replaces)
  }

  @Test func theReportedRectangleTheStartAndTheResultStayApart() {
    var s = session()
    #expect(s.reported.x == 1330 && s.start.left == 1327)
    _ = s.press(.left)
    #expect(s.fit.left == 1328 && s.fit.right == 1696)
    #expect(s.start.left == 1327 && s.reported == Rect(x: 1330, y: 0, width: 370, height: 64))
  }

  @Test func oneLeftArrowGivesSnugFromTheStart() {
    var s = session()
    #expect(s.stage == .box && s.target == .width && s.fit.width == 370)
    _ = s.press(.left)
    #expect(s.fit.width == 368)
    _ = s.press(.left, shift: true)
    #expect(s.fit.width == 360)
    _ = s.press(.right)
    #expect(s.fit.width == 362)
  }

  @Test func boxKeys() {
    var s = session()
    _ = s.press(.down)
    #expect(s.fit.depth == 65 && s.target == .depth)
    _ = s.press(.up, shift: true)
    #expect(s.fit.depth == 61)
    _ = s.press(.right)
    #expect(s.target == .width)
  }

  /// A walks width, lower corners, shoulders and corner shape, then the width again, each with the value it had; Next
  /// from any part leaves the Notch step for the first rounded pair of screen corners, keeping every part's value.
  @Test func adjustWalksTheNotchsPartsAndNextLeavesThem() {
    var s = session()
    _ = s.press(.left)
    #expect(s.press(.adjust) == .none && s.stage == .corners && s.target == .cornerRadius)
    _ = s.press(.right, shift: true)  // circular: the linked radius
    #expect(s.fit.cornerX == 4 && s.fit.cornerY == 4)
    _ = s.press(.adjust)
    #expect(s.stage == .shoulders && s.target == .shoulder)
    _ = s.press(.right)
    _ = s.press(.adjust)
    #expect(s.stage == .detail && s.target == .squareness)
    _ = s.press(.adjust)
    #expect(s.stage == .box && s.target == .width)
    #expect(s.fit.width == 368 && s.fit.cornerX == 4 && s.fit.shoulder == 1, "each part keeps its value")
    for parts in 0..<4 {
      var t = session()
      for _ in 0..<parts { _ = t.press(.adjust) }
      #expect(t.press(.lock) == .none && t.stage == .screenCorners && t.activeScreenCornerPair == .top, "\(parts)")
    }
  }

  /// Back goes to the part before, and on the width, where no part lies before, opens the card that asks before
  /// leaving, with the fit as it was.
  @Test func backStepsThroughThePartsAndAsksOnTheWidth() {
    var s = session()
    _ = s.press(.left, shift: true)
    for _ in 0..<3 { _ = s.press(.adjust) }
    #expect(s.stage == .detail)
    for expected in [Stage.shoulders, .corners, .box] {
      #expect(s.press(.back) == .none && s.stage == expected && !s.confirmingCancel)
    }
    let onTheWidth = s
    #expect(s.press(.back) == .none && s.confirmingCancel && s.stage == .box)
    #expect(s.fit == onTheWidth.fit && s.fit.width == 362, "Back on the width changes no value")
    _ = s.press(.lock)
    lockToReview(&s)
    #expect(s.press(.back) == .none && s.stage == .screenCorners && s.activeScreenCornerPair == .bottom)
    _ = s.press(.back)
    #expect(s.stage == .screenCorners && s.activeScreenCornerPair == .top)
    _ = s.press(.back)
    #expect(s.stage == .box && s.target == .width, "from Screen corners Back goes to the width")
  }

  @Test func cornersCircularOrElliptical() {
    var s = session()
    _ = s.press(.adjust)
    _ = s.press(.down, shift: true)  // circular: any arrow moves the linked radius
    #expect(s.fit.cornerX == 4 && s.fit.cornerY == 4 && s.target == .cornerRadius)
    _ = s.press(.toggleCorners)
    #expect(!s.fit.circular && s.target == .cornerX)
    _ = s.press(.right)
    _ = s.press(.down, shift: true)
    #expect(s.fit.cornerX == 5 && s.fit.cornerY == 8 && s.target == .cornerY)
    _ = s.press(.toggleCorners)
    #expect(s.fit.circular && s.fit.cornerX == 8 && s.fit.cornerY == 8)
  }

  @Test func shouldersStopAtZero() {
    var s = session()
    _ = s.press(.adjust)
    _ = s.press(.adjust)
    _ = s.press(.left)
    #expect(s.fit.shoulder == 0)
    #expect(s.press(.up) == .none && s.fit.shoulder == 0)  // no vertical key in this stage
  }

  @Test func escapeOpensTheCardAndASecondEscapeQuits() {
    var s = session()
    #expect(s.press(.escape) == .none && s.confirmingCancel)
    #expect(s.press(.escape) == .close)
  }

  /// Behind the open card no key but its three does anything, in every stage of both fits: the session stays equal to
  /// what it was when the card opened, and F asks for no Finder. With no card open each of those keys but `other` and F
  /// changes one of the sessions, so behind the card it is the card that holds it.
  @Test func theCardHoldsEveryKeyButItsThreeInEveryStage() {
    let sessions = stagedSessions().map { (name: $0.name, made: $0.make()) }
    func sessionsChanged(by key: FitKey) -> [String] {
      sessions.filter {
        var s = $0.made
        _ = s.press(key)
        return s != $0.made
      }.map(\.name)
    }
    for (key, name) in [
      (FitKey.adjust, "box"), (.toggleCorners, "corners"), (.toggleCorners, "size"), (.notMeasured, "screen corners"),
    ] {
      #expect(sessionsChanged(by: key).contains(name), "with no card open \(key) acts in \(name)")
    }
    for key in everyKeyButTheQuitCardsThree {
      #expect(
        [.other, .finder].contains(key) || !sessionsChanged(by: key).isEmpty, "\(key) acts in none of these sessions")
      for (name, made) in sessions {
        var s = made
        #expect(s.press(.escape) == .none && s.confirmingCancel, "\(name)")
        let opened = s
        #expect(s.press(key) == .none, "\(name): \(key)")
        #expect(s == opened, "\(name): \(key) changed the session behind the card")
      }
    }
  }

  @Test func returnOnTheCardKeepsFitting() {
    var s = session()
    _ = s.press(.adjust)
    _ = s.press(.left)
    _ = s.press(.escape)
    #expect(s.press(.lock) == .none && !s.confirmingCancel)
    #expect(s.stage == .corners, "Return closed the card and did not lock the stage")
    #expect(s.press(.escape) == .none && s.confirmingCancel, "Esc asks again")
  }

  @Test func rOnTheCardStartsOver() {
    var s = session()
    _ = s.press(.left)
    _ = s.press(.lock)
    _ = s.press(.blink)
    _ = s.press(.escape)
    #expect(s.press(.startOver) == .none)
    #expect(!s.confirmingCancel && s.stage == .box && s.fit == s.start && !s.blinking)
    #expect(s.press(.escape) == .none && s.confirmingCancel, "Esc asks again after starting over")
  }

  /// The table the two tests below walk holds what it says: each session is in its stage, and together they are every
  /// stage of both fits, so a stage added to a sequence fails here until the table has it.
  @Test func theStagedSessionsAreEveryStageOfBothFits() {
    let staged = stagedSessions().map { (name: $0.name, stage: $0.stage, session: $0.make()) }
    for entry in staged {
      #expect(entry.session.stage == entry.stage, "\(entry.name) is in \(entry.session.stage)")
    }
    #expect(staged.filter { $0.session.kind == .notch }.map(\.stage) == Stage.sequence(for: .notch))
    #expect(staged.filter { $0.session.kind == .hole }.map(\.stage) == Stage.sequence(for: .hole))
    #expect(Set(staged.map(\.stage)) == Set(Stage.allCases))
  }

  @Test func escapeThenEachKeyFromEveryStage() {
    for (name, stage, make) in stagedSessions() {
      var s = make()
      #expect(s.press(.escape) == .none && s.confirmingCancel, "\(name)")
      #expect(s.press(.escape) == .close, "\(name): Esc Esc quits")
      s = make()
      _ = s.press(.escape)
      #expect(s.press(.lock) == .none, "\(name): Return on the card only closes it")
      #expect(!s.confirmingCancel && s.stage == stage, "\(name): Esc Return keeps the stage")
      #expect(s == make(), "\(name): Esc Return leaves the fit as it was")
      _ = s.press(.escape)
      #expect(s.press(.startOver) == .none && s.stage == .box && s.kind == .notch && !s.confirmingCancel, "\(name)")
      #expect(s == stagedStart(), "\(name): Esc R leaves the session as it was made")
    }
  }

  @Test func startOverKeepsWhatTheSessionWasMadeFromAndDiscardsTheFit() {
    var s = session(replaces: true)
    _ = s.press(.left)
    _ = s.press(.lock)
    _ = s.press(.right, shift: true)
    _ = s.press(.mode)
    _ = s.press(.startOver)
    #expect(s.fit == s.start && s.stage == .box && s.kind == .notch && s.hole == s.holeStart)
    #expect(s.replacesSeed && s.reported == session(replaces: true).reported, "the seed facts stay")
    #expect(s.press(.left) == .none && s.fit.width == 370 - 2, "the fit is live again")
  }

  @Test func startOverWithoutTheCardIsImmediateAndNeverSaves() {
    for (name, _, make) in stagedSessions() {
      var s = make()
      #expect(s.press(.startOver) == .none && s.stage == .box && s.kind == .notch, "\(name)")
      #expect(s == stagedStart(), "\(name): R leaves the session as it was made")
    }
  }

  /// Through the keys the Review's question is closed before `startOver()` runs, so only a call of `startOver()` itself
  /// finds it open. Left open, it would let the next Review's first Return replace the seed unasked. Only the screen
  /// corners run alone, of a notch fit, ask.
  @Test func startOverClosesTheReviewsReplaceQuestion() {
    var alone = stagedStart()
    alone.start(at: .screenCorners)
    let made = alone
    var s = alone
    lockToReview(&s)
    #expect(s.press(.lock) == .none && s.confirmingReplace, "the Review asks before replacing the seed")
    s.startOver()
    #expect(!s.confirmingReplace, "the Review's question is still open")
    #expect(s == made)
  }

  @Test func returnInReviewSaves() {
    var s = session()
    lockToReview(&s)
    #expect(s.stage == .review)
    #expect(s.press(.left) == .none && s.fit.width == 370, "Review is read only")
    #expect(s.press(.lock) == .save)
  }

  /// The Save card says Replace before the press, so a whole notch fit's first Return replaces the saved seed.
  @Test func theFirstReturnOnSaveReplacesASeed() {
    var s = session(replaces: true)
    lockToReview(&s)
    #expect(s.press(.lock) == .save && !s.confirmingReplace)
  }

  @Test func blinkToggles() {
    var s = session()
    _ = s.press(.blink)
    #expect(s.blinking)
    _ = s.press(.blink)
    #expect(!s.blinking)
  }

  @Test func hoveringChangesTheTargetNotTheValue() {
    var s = session()
    let before = s.fit
    s.hover(at: point(1512, 64))
    #expect(s.target == .depth && s.fit == before)
    s.hover(at: point(1512, 20))  // no zone there: the target stays
    #expect(s.target == .depth)
  }

  @Test func draggingSetsTheValueUnderThePointer() {
    var s = session()
    s.drag(to: point(1327.5, 30))
    #expect(s.fit.width == 368 && s.target == .width)
    s.drag(to: point(1512, 70))
    #expect(s.fit.depth == 70 && s.target == .depth)
    s.drag(to: point(1512, 20))  // outside every zone: inert
    #expect(s.fit.depth == 70)
    _ = s.press(.lock)
    s.drag(to: point(1328, 30))  // a Box zone in the Corners stage: inert
    #expect(s.fit.width == 368)
  }
}

@Suite struct TargetMarkTests {
  private let f = fit(halfWidth: 184, depth: 64, corner: 20, shoulder: 8)

  @Test(arguments: [Target.width, .depth, .cornerRadius, .cornerX, .cornerY, .shoulder])
  func marksAreOnTheOutlineAndMirrored(_ target: Target) {
    let marks = f.marks(for: target)
    #expect(marks.count == 2)
    #expect(marks[0].point.x + marks[1].point.x == 3024)
    #expect(marks[0].point.y == marks[1].point.y)
    #expect(marks[0].outward.dx == -marks[1].outward.dx && marks[0].outward.dy == marks[1].outward.dy)
    let contour = f.shape.contour()
    for m in marks {
      let nearest = contour.map { $0.distance(to: m.point) }.min()!
      #expect(nearest < 0.3, "\(target) mark \(m.point) is \(nearest) from the outline")
      #expect(abs(m.outward.length - 1) < 1e-9)
      // a step outward leaves the cut-out; a step inward does not
      let out = m.point + m.outward * 1.5
      let into = m.point + m.outward * -1.5
      #expect(!f.shape.contains(x: out.x, y: out.y), "\(target) \(m.point)")
      #expect(f.shape.contains(x: into.x, y: into.y), "\(target) \(m.point)")
    }
  }

  @Test func sharpCornersAndNoShoulderStillGetMarks() {
    let sharp = fit(halfWidth: 184, depth: 64)
    #expect(sharp.marks(for: .cornerRadius)[0].point == Point(x: 1696, y: 64))
    #expect(sharp.marks(for: .shoulder)[0].point == Point(x: 1696, y: 0))
  }
}

@Suite struct DetailStageTests {
  private func start() -> FitSession {
    let start = HandFit.start(
      panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
    return FitSession(reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: false)
  }

  private func review() -> FitSession {
    var s = start()
    lockToReview(&s)
    return s
  }

  /// The corner shape part, reached by A from the width.
  private func cornerShape() -> FitSession {
    var s = start()
    for _ in 0..<3 { _ = s.press(.adjust) }
    return s
  }

  @Test func cornerShapeIsTheLastPartAndAdjustActsInTheNotchStepOnly() {
    var s = cornerShape()
    #expect(s.stage == .detail && s.target == .squareness)
    _ = s.press(.back)
    #expect(s.stage == .shoulders)
    var review = review()
    let before = review
    #expect(review.press(.adjust) == .none && review == before, "A does nothing on Save")
    _ = review.press(.back)
    let pair = review
    #expect(review.press(.adjust) == .none && review == pair, "A does nothing on Screen corners")
  }

  @Test func arrowsSetTheSquarenessInTenthsWithinItsRange() {
    var s = cornerShape()
    _ = s.press(.right)
    #expect(s.fit.exponent == 2.1)
    _ = s.press(.right, shift: true)
    #expect(s.fit.exponent == 2.6)
    _ = s.press(.left, shift: true)
    _ = s.press(.left, shift: true)
    #expect(s.fit.exponent == 2.0, "round is the minimum")
    for _ in 0..<100 { _ = s.press(.right, shift: true) }
    #expect(s.fit.exponent == 8.0, "the schema's largest")
    #expect(s.stepCard?.value == "8.0" && s.steps.first?.state == .current)
  }

  @Test func returnGoesOnToTheScreenCornersKeepingTheShape() {
    var s = cornerShape()
    _ = s.press(.right)
    #expect(s.press(.lock) == .none && s.stage == .screenCorners && s.fit.exponent == 2.1)
  }

  @Test func pointerZonesAreInertInDetail() {
    let f = fit(corner: 20)
    #expect(f.target(at: Point(x: 1340, y: 55), stage: .detail) == nil)
  }
}

@Suite struct SquareCornerShapeTests {
  @Test func squarerCornersEnclosePixelsRoundOnesLeaveOut() {
    var round = fit(corner: 20)
    var square = round
    square.setExponent(4)
    #expect(abs(signedArea(square.shape.contour())) > abs(signedArea(round.shape.contour())) + 20)
    #expect(square.shape.contains(x: 1332, y: 60) && !round.shape.contains(x: 1332, y: 60))
    round.setExponent(2)
  }

  @Test func theContourStaysValidAndMirrored() throws {
    var f = fit(corner: 20, shoulder: 6)
    f.setExponent(3.4)
    let contour = f.shape.contour()
    for (i, a) in contour.enumerated() {
      let gap = a.distance(to: contour[(i + 1) % contour.count])
      #expect(gap <= 0.25 && gap > 0)
    }
    #expect(signedArea(contour) > 0)
    let profile = try f.profile(key: testKey, fingerprint: testFingerprint, date: "2026-11-07", contributor: "x")
    let report = try validateProfile(bytes: try profile.fileBytes())
    #expect(report.ok, "\(report.problems)")
    let dots = Set(f.dots)
    for d in dots { #expect(dots.contains(PanelPixel(column: 3023 - d.column, row: d.row))) }
  }

  @Test func exponentTwoIsTheCircle() {
    let f = fit(corner: 20, shoulder: 8)
    let model = NotchModel(left: 1328, right: 1696, depth: 64, cornerRadius: 20, exponent: 2, shoulderRadius: 8)
    #expect(abs(signedArea(f.shape.contour()) - signedArea(Array(model.outline))) < 0.5)
    var square = f
    square.setExponent(3)
    let theirs = NotchModel(left: 1328, right: 1696, depth: 64, cornerRadius: 20, exponent: 3, shoulderRadius: 8)
    #expect(abs(signedArea(square.shape.contour()) - signedArea(Array(theirs.outline))) < 0.5)
  }
}

/// The session every staged session starts as: the Mac17,2 display's reported box, with a seed to replace.
private func stagedStart() -> FitSession {
  let start = HandFit.start(
    panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
  return FitSession(reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: true)
}

/// A session in each stage of a notch fit and a hole fit, with the stage it must be in, made afresh by each closure.
/// The Screen corners one has its top pair nudged and fitted and the bottom pair in turn.
private func stagedSessions() -> [(name: String, stage: Stage, make: () -> FitSession)] {
  func after(_ keys: [FitKey]) -> () -> FitSession {
    {
      var s = stagedStart()
      for k in keys { _ = s.press(k) }
      return s
    }
  }
  /// The Review, reached by locking every stage and every screen corner, then `keys`.
  func review(then keys: [FitKey] = []) -> () -> FitSession {
    {
      var s = stagedStart()
      lockToReview(&s)
      for k in keys { _ = s.press(k) }
      return s
    }
  }
  return [
    ("box", .box, after([])), ("corners", .corners, after([.adjust])),
    ("shoulders", .shoulders, after([.adjust, .adjust])), ("detail", .detail, after([.adjust, .adjust, .adjust])),
    ("screen corners", .screenCorners, after([.lock, .right, .lock])), ("review", .review, review()),
    ("place", .place, after([.mode])),
    ("size", .size, after([.mode, .lock])), ("hole review", .review, after([.mode, .lock, .lock])),
  ]
}
