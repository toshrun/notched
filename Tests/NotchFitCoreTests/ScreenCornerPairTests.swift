import Foundation
import NotchedCore
import Testing

@testable import NotchFitCore

// The left and right screen corners of an edge are one mirrored pair (#251): one start from the two reported sides,
// whole px steps that move both, both drawn, and both saved with the same curve and radius.

private let panelWidth = 3024
private let panelHeight = 1964

private func superellipse(_ radius: Double, _ exponent: Double = 4) -> ScreenCornerOrigin {
  .reported(.superellipse(radius: radius, exponent: exponent))
}

/// A session on a 3024 × 1964 panel with the screen outline `outline` (nil for none) and the saved corners `saved`.
private func session(
  outline: [ScreenCornerID: ScreenCornerOrigin]?, saved: PanelCorners? = nil, replacesSeed: Bool = false
) -> FitSession {
  let start = HandFit.start(
    panelWidth: panelWidth, panelHeight: panelHeight, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
  return FitSession(
    reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: replacesSeed,
    screenOutline: outline, savedCorners: saved)
}

/// An outline whose left corners report `left` and right corners `right`, top and bottom alike.
private func sides(_ left: ScreenCornerOrigin, _ right: ScreenCornerOrigin) -> [ScreenCornerID: ScreenCornerOrigin] {
  [.topLeft: left, .bottomLeft: left, .topRight: right, .bottomRight: right]
}

/// A session at Screen corners, run alone.
private func alone(_ outline: [ScreenCornerID: ScreenCornerOrigin]?, saved: PanelCorners? = nil) -> FitSession {
  var s = session(outline: outline, saved: saved, replacesSeed: saved != nil)
  _ = s.start(at: .screenCorners)
  return s
}

/// The shape both corners of `pair` have, after checking they have the same one.
private func shape(_ s: FitSession, _ pair: ScreenCornerPair) -> PanelCorner? {
  let left = s.screenCornerShape(pair.corners[0])
  #expect(left == s.screenCornerShape(pair.corners[1]), "\(pair): the two sides differ")
  return left
}

/// A fixed pseudo-random sequence: SplitMix64.
private struct SplitMix: RandomNumberGenerator {
  var state: UInt64
  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}

/// The keys of a run: ← and →, either with Shift, Return, Backspace, and U.
private let runKeys: [(FitKey, Bool)] = [
  (.left, false), (.right, false), (.left, true), (.right, true), (.lock, false), (.back, false), (.notMeasured, false),
]

@Suite struct ScreenCornerPairStartTests {
  private func start(_ left: ScreenCornerOrigin, _ right: ScreenCornerOrigin, width: Int = 3024, height: Int = 1964)
    -> ScreenCornerOrigin
  {
    ScreenCornerPairFit.start(left: left, right: right, panelWidth: width, panelHeight: height)
  }

  @Test func theMeanRadiusRoundsHalfAwayFromZeroAndTheMeanExponentToATenth() {
    #expect(start(superellipse(72.413, 4.035), superellipse(70.188, 4)) == superellipse(71, 4))
    #expect(start(superellipse(76), superellipse(77)) == superellipse(77), "76.5 rounds to 77")
    #expect(start(superellipse(76.4), superellipse(76.5)) == superellipse(76), "76.45 rounds to 76")
    #expect(start(superellipse(70, 4), superellipse(70, 4.24)) == superellipse(70, 4.1), "4.12 rounds to 4.1")
    #expect(start(superellipse(70, 4), superellipse(70, 4.28)) == superellipse(70, 4.1), "4.14 rounds to 4.1")
    #expect(start(superellipse(70, 4), superellipse(70, 4.32)) == superellipse(70, 4.2), "4.16 rounds to 4.2")
  }

  @Test func aCircleCountsAsTwoAndAMeanOfTwoOrLessIsCircular() {
    let circle = ScreenCornerOrigin.reported(.circular(radius: 60))
    #expect(start(circle, circle) == .reported(.circular(radius: 60)))
    #expect(start(circle, .reported(.circular(radius: 63))) == .reported(.circular(radius: 62)))
    #expect(start(circle, superellipse(60, 2.08)) == .reported(.circular(radius: 60)), "2.04 rounds to 2.0")
    #expect(start(circle, superellipse(60, 2.18)) == superellipse(60, 2.1), "2.09 rounds to 2.1")
  }

  @Test func theRadiusIsHeldBetweenOnePxAndHalfTheShorterSideRoundedDown() {
    #expect(start(superellipse(5000), superellipse(5000)) == superellipse(982))
    #expect(start(superellipse(0.25), superellipse(0.25)) == superellipse(1))
    #expect(start(superellipse(900), superellipse(900), width: 2000, height: 1117) == superellipse(558))
    #expect(ScreenCornerPairFit.radiusLimit(panelWidth: 2000, panelHeight: 1117) == 558)
    #expect(ScreenCornerPairFit.radiusLimit(panelWidth: 3024, panelHeight: 1964) == 982)
  }

  @Test func aSquareSideBesideARoundOneStartsFromTheRoundOneAndRadiusYIsIgnored() {
    #expect(start(.square, superellipse(70.188)) == superellipse(70))
    #expect(start(superellipse(71.6, 4.04), .square) == superellipse(72, 4))
    #expect(start(superellipse(0), superellipse(64)) == superellipse(64), "a radius of 0 is square")
    #expect(start(.square, .square) == .square)
    #expect(start(superellipse(0), superellipse(-3)) == .square)
    let tall = ScreenCornerOrigin.reported(.superellipse(radius: 70, radiusY: 90, exponent: 4))
    #expect(start(tall, tall) == superellipse(70))
  }
}

@Suite struct ScreenCornerPairKeyTests {
  /// Criterion 1: from every whole start radius, with the right side reported up to 3 px and 0.3 of exponent off the
  /// left, a fixed run of 40 keys leaves both corners of each pair with one shape after every key, and the saved panel
  /// states them equal.
  @Test(arguments: [0.0, 0.5, 1, 2, 3])
  func bothCornersOfAPairStayEqualAfterEveryKey(_ offset: Double) throws {
    for radius in 1...982 {
      for exponentOffset in [0.0, 0.3] {
        let outline = sides(superellipse(Double(radius)), superellipse(Double(radius) + offset, 4 + exponentOffset))
        var s = alone(outline)
        var random = SplitMix(state: UInt64(radius) &* 1009 &+ UInt64(offset * 2) &* 31 &+ UInt64(exponentOffset * 10))
        for _ in 0..<40 {
          let (key, shift) = runKeys[Int(random.next() % UInt64(runKeys.count))]
          _ = s.press(key, shift: shift)
          for pair in ScreenCornerPair.allCases {
            guard s.screenCornerShape(pair.corners[0]) == s.screenCornerShape(pair.corners[1]) else {
              Issue.record("R \(radius) +\(offset) n +\(exponentOffset): \(pair) differs after \(key)")
              return
            }
          }
        }
        if let corners = s.savedPanel?.corners {
          #expect(corners.topLeft == corners.topRight && corners.bottomLeft == corners.bottomRight, "R \(radius)")
        }
      }
    }
  }

  /// Criterion 2: every whole radius from 1 px to the limit is reached from each start, 77 included.
  @Test(arguments: [1.0, 70, 76, 77, 78, 982])
  func everyWholeRadiusIsReachedFromEachStart(_ from: Double) {
    var s = alone(sides(superellipse(from), superellipse(from)))
    #expect(s.screenCornerPair(.top).radius == Int(from))
    var seen: Set<Int> = [s.screenCornerPair(.top).radius]
    for _ in 0..<1000 {
      _ = s.press(.left, shift: true)
      seen.insert(s.screenCornerPair(.top).radius)
    }
    for _ in 0..<1000 {
      _ = s.press(.right, shift: true)
      seen.insert(s.screenCornerPair(.top).radius)
    }
    #expect(seen == Set(1...982), "missing \(Set(1...982).subtracting(seen).sorted().prefix(5))")
    #expect(seen.contains(77))
    #expect(shape(s, .top)?.radius == 982)
  }

  /// The owner's case: a left side that fits at 77 and a right side reported a fraction lower reach 77 together.
  @Test func sidesReportedApartReach77Together() {
    var s = alone(sides(superellipse(77.2), superellipse(75.9)))
    #expect(shape(s, .top) == .superellipse(radius: 77, exponent: 4))
    _ = s.press(.right)
    #expect(shape(s, .top)?.radius == 81)
    for _ in 0..<4 { _ = s.press(.left, shift: true) }
    #expect(shape(s, .top)?.radius == 77)
    _ = s.press(.lock)
    let corners = s.savedPanel?.corners
    #expect(corners?.topLeft == .superellipse(radius: 77, exponent: 4) && corners?.topRight == corners?.topLeft)
  }

  @Test func plainStepsAreFourPxAndShiftStepsOnePxStoppingAtTheLimits() {
    var s = alone(sides(superellipse(3), superellipse(3)))
    _ = s.press(.left)
    #expect(shape(s, .top)?.radius == 1, "4 px back from 3 stops at 1")
    _ = s.press(.right)
    #expect(shape(s, .top)?.radius == 5)
    _ = s.press(.right, shift: true)
    #expect(shape(s, .top)?.radius == 6)
    var top = alone(sides(superellipse(980), superellipse(980)))
    _ = top.press(.right)
    #expect(shape(top, .top)?.radius == 982, "4 px on from 980 stops at the limit")
  }
}

@Suite struct ScreenCornerPairFlowTests {
  private let four = sides(superellipse(64), superellipse(64))

  @Test func returnConfirmsBothCornersAndGoesToTheNextPair() throws {
    var s = alone(four)
    #expect(s.hud.cornerTitle == "Top corners, 1 of 2")
    _ = s.press(.right)
    _ = s.press(.lock)
    #expect(s.activeScreenCornerPair == .bottom && s.hud.cornerTitle == "Bottom corners, 2 of 2")
    let corners = try #require(s.savedPanel?.corners)
    #expect(corners.topLeft == .superellipse(radius: 68, exponent: 4) && corners.topRight == corners.topLeft)
    #expect(corners.bottomLeft == nil && corners.bottomRight == nil, "the bottom pair is not reached yet")
    _ = s.press(.lock)
    #expect(s.stage == .review)
    let all = try #require(s.savedPanel?.corners)
    #expect(all.bottomLeft == .superellipse(radius: 64, exponent: 4) && all.bottomRight == all.bottomLeft)
  }

  @Test func uThenULeavesBothCornersOut() throws {
    var s = alone(four)
    _ = s.press(.right)
    _ = s.press(.lock)
    _ = s.press(.notMeasured)
    _ = s.press(.notMeasured)
    #expect(s.stage == .review && s.screenCornerState(.bottom) == .notMeasured)
    let corners = try #require(s.savedPanel?.corners)
    #expect(corners.bottomLeft == nil && corners.bottomRight == nil)
    #expect(corners.topLeft != nil && corners.topRight != nil)
  }

  @Test func backspaceGoesToThePreviousPairAndFromTheReviewToTheLast() {
    var s = session(outline: four)
    for _ in 0..<3 { _ = s.press(.lock) }
    _ = s.press(.lock)
    #expect(s.activeScreenCornerPair == .bottom)
    _ = s.press(.back)
    #expect(s.stage == .screenCorners && s.activeScreenCornerPair == .top)
    _ = s.press(.back)
    #expect(s.stage == .shoulders)
    var r = alone(four)
    _ = r.press(.lock)
    _ = r.press(.lock)
    #expect(r.stage == .review)
    _ = r.press(.back)
    #expect(r.stage == .screenCorners && r.activeScreenCornerPair == .bottom)
    _ = r.press(.back)
    #expect(r.activeScreenCornerPair == .top)
    _ = r.press(.back)
    #expect(r.stage == .screenCorners && r.activeScreenCornerPair == .top, "run alone, Backspace stops here")
  }

  @Test func returnOnATypicalPairNeverMovedAsksForBothCorners() {
    var s = alone(nil)
    _ = s.press(.lock)
    #expect(s.confirmingNotMeasured && s.hud.notice?.hasPrefix(FitSession.notMeasuredQuestion) == true)
    #expect(FitSession.notMeasuredQuestion == "Leave these corners unmeasured?")
    _ = s.press(.lock)
    #expect(s.screenCornerState(.top) == .notMeasured && s.activeScreenCornerPair == .bottom)
  }

  @Test func theStageNamesItsPairStepAndKeys() {
    let h = alone(four).hud
    #expect(h.step == "4 px")
    #expect(h.keys.map(\.action) == ["outward / inward", "1 px", "next pair", "unmeasured"])
    #expect(h.cornerChips.map(\.name) == ["Top corners", "Bottom corners"])
    #expect(h.inset?.id == .topLeft)
  }
}

@Suite struct ScreenCornerPairDrawnTests {
  @Test func guidesAreDrawnForBothCornersMirrored() throws {
    let s = alone(sides(superellipse(64), superellipse(64)))
    let guides = s.screenCornerGuides
    #expect(guides.map(\.id) == [.topLeft, .topRight])
    let left = try #require(guides.first)
    let right = try #require(guides.last)
    #expect(right.patch.x == panelWidth - left.patch.width && left.patch.x == 0 && left.patch.y == right.patch.y)
    #expect(abs(right.tip.x - (Double(panelWidth) - left.tip.x)) < 1e-9 && right.tip.y == left.tip.y)
    #expect(abs(right.tail.x - (Double(panelWidth) - left.tail.x)) < 1e-9 && right.tail.y == left.tail.y)
  }

  @Test func guidesFollowTheActivePairToTheBottom() {
    var s = alone(sides(superellipse(64), superellipse(64)))
    _ = s.press(.lock)
    #expect(s.screenCornerGuides.map(\.id) == [.bottomLeft, .bottomRight])
    #expect(s.screenCornerGuides.allSatisfy { $0.patch.y == panelHeight - $0.patch.height })
  }

  @Test func theDrawnCornersAreBothOfTheActivePairAndOfEveryConfirmedPair() {
    var s = alone(sides(superellipse(64), superellipse(64)))
    #expect(s.screenCornersDrawn == [.topLeft, .topRight])
    _ = s.press(.lock)
    #expect(s.screenCornersDrawn == [.topLeft, .topRight, .bottomRight, .bottomLeft])
    var u = alone(sides(superellipse(64), superellipse(64)))
    _ = u.press(.notMeasured)
    _ = u.press(.notMeasured)
    #expect(u.screenCornersDrawn == [.bottomRight, .bottomLeft], "a pair left unmeasured is not drawn")
    // both lines are in the picture: the right corner's too
    let window = PixelRect(x: panelWidth - 120, y: 0, width: 120, height: 120)
    let image = s.raster(window: window, apronDistance: 12)
    #expect(stride(from: 0, to: image.count, by: 4).filter { image[$0 + 3] != 0 }.count > 60)
  }
}

@Suite struct ScreenCornerPairDisplayTests {
  @Test func anAllSquareDisplayHasNoPairToFit() {
    let square = sides(.square, .square)
    #expect(!FitSession.hasRoundedScreenCorner(screenOutline: square, panelWidth: panelWidth, panelHeight: panelHeight))
    var s = session(outline: square)
    let started = s.start(at: .screenCorners)
    #expect(!started)
    for _ in 0..<3 { _ = s.press(.lock) }
    #expect(s.stage == .review && s.screenCornerGuides.isEmpty && s.screenCornersDrawn.isEmpty)
    #expect(s.savedPanel == nil)
    #expect(s.reviewRows.filter { $0.pair != nil }.map(\.value) == ["square", "square"])
  }

  /// Square bottoms, and a square top left beside a rounded top right: one pair, fitted and saved round on both sides
  /// from the round side.
  @Test func aOneSidedDisplayFitsItsTopPairRoundOnBothSides() throws {
    let outline: [ScreenCornerID: ScreenCornerOrigin] = [
      .topLeft: .square, .topRight: superellipse(70.188), .bottomLeft: .square, .bottomRight: .square,
    ]
    var s = alone(outline)
    #expect(s.hud.cornerTitle == "Top corners, 1 of 1")
    #expect(shape(s, .top) == .superellipse(radius: 70, exponent: 4))
    #expect(s.screenCornersDrawn == [.topLeft, .topRight] && s.screenCornerGuides.count == 2)
    #expect(s.hud.detail == "on the outline macOS reports")
    _ = s.press(.right, shift: true)
    _ = s.press(.lock)
    #expect(s.stage == .review)
    let corners = try #require(s.savedPanel?.corners)
    #expect(corners.topLeft == .superellipse(radius: 71, exponent: 4) && corners.topRight == corners.topLeft)
    #expect(corners.bottomLeft == .square && corners.bottomRight == .square)
  }

  @Test func aFourCornerDisplayFitsTwoPairs() throws {
    var s = alone(sides(superellipse(64), superellipse(66)))
    #expect(shape(s, .top)?.radius == 65 && shape(s, .bottom)?.radius == 65)
    _ = s.press(.right)
    _ = s.press(.lock)
    _ = s.press(.left, shift: true)
    _ = s.press(.lock)
    #expect(s.stage == .review)
    let corners = try #require(s.savedPanel?.corners)
    #expect(corners.topLeft?.radius == 69 && corners.topRight == corners.topLeft)
    #expect(corners.bottomLeft?.radius == 64 && corners.bottomRight == corners.bottomLeft)
  }
}

@Suite struct ScreenCornerPairSavedTests {
  /// Criterion 3: a confirmed fit saved to a profile and opened again gives both corners of each pair one shape.
  @Test func aSavedFitReadsBackTheSameOnBothSidesOfEachPair() throws {
    var s = alone(sides(superellipse(63.6, 4.04), superellipse(66.1, 4.17)))
    _ = s.press(.right)
    _ = s.press(.lock)
    _ = s.press(.right, shift: true)
    _ = s.press(.lock)
    let profile = try s.profile(key: testKey, fingerprint: testFingerprint, date: "2026-12-30", contributor: "tester")
    let report = try validateProfile(bytes: try profile.fileBytes())
    #expect(report.problems == [])
    let corners = try #require(report.profile?.panel?.corners)
    let reopened = session(outline: nil, saved: corners)
    for pair in ScreenCornerPair.allCases {
      #expect(shape(reopened, pair) == shape(s, pair), "\(pair)")
      #expect(reopened.screenCornerPair(pair).decision == .confirmed)
      #expect(reopened.screenCornerSavedApartLine(pair) == nil, "a whole px value on both sides is no change")
    }
    #expect(shape(reopened, .top) == .superellipse(radius: 69, exponent: 4.1))
  }

  /// The seed 0.5.0 wrote for a display fitted one corner at a time.
  private func apartSeed() throws -> Profile {
    try syntheticSeed().savingScreenCorners(
      PanelCorners(
        topLeft: .superellipse(radius: 72.413, exponent: 4.035), topRight: .superellipse(radius: 70.188, exponent: 4),
        bottomLeft: .square, bottomRight: .square),
      date: "2026-12-29", contributor: "tester")
  }

  /// Criterion 4: a seed whose sides differ opens at their mean, and the stage and the Review say so.
  @Test func aSeedSavedApartOpensAtTheMeanAndSaysSo() throws {
    let seed = try apartSeed()
    var s = alone(nil, saved: savedScreenCorners(seed: seed, holeFile: nil))
    #expect(shape(s, .top) == .superellipse(radius: 71, exponent: 4))
    #expect(s.screenCornerPair(.top).decision == .confirmed && s.screenCornerState(.bottom) == .square)
    #expect(s.hud.detail == "saved apart, opened at their mean")
    let line =
      "Top corners saved as R 72.413 · n 4.035 and R 70.188 · n 4: both open at R 71 · n 4. The seed changes only when saved."
    #expect(s.screenCornerSavedApartLine(.top) == line)
    _ = s.press(.lock)
    #expect(s.stage == .review)
    let rows = s.reviewRows.filter { $0.group == "Screen corners" }
    #expect(rows.map(\.label) == ["Top corners", "Bottom corners", "Saved apart", "Screen corners"])
    #expect(rows[2].detail == line && rows[2].pair == nil)
    #expect(rows[0].value == "R 71 · n 4")
    // moved, the stage says how far from the opening; the Review still says what the seed states
    _ = s.press(.back)
    _ = s.press(.right, shift: true)
    #expect(s.hud.detail == "from the saved seed, n 4")
    #expect(s.screenCornerSavedApartLine(.top) == line)
    // starting over opens it again as it opened
    _ = s.press(.startOver)
    #expect(shape(s, .top)?.radius == 71 && s.hud.detail == "saved apart, opened at their mean")
  }

  @Test func theLineSaysOnBothForEqualSidesAndNamesASquareOrMissingSide() {
    let even = alone(
      nil, saved: PanelCorners(topLeft: .circular(radius: 70.5), topRight: .circular(radius: 70.5)))
    #expect(
      even.screenCornerSavedApartLine(.top)
        == "Top corners saved as R 70.5 · n 2 on both: both open at R 71 · n 2. The seed changes only when saved.")
    #expect(even.screenCornerState(.bottom) == .notMeasured, "a pair the seed leaves out is not measured")
    #expect(even.screenCornerSavedApartLine(.bottom) == nil)
    let oneSided = alone(
      nil, saved: PanelCorners(topLeft: .square, topRight: .superellipse(radius: 70.188, exponent: 4)))
    #expect(shape(oneSided, .top) == .superellipse(radius: 70, exponent: 4))
    #expect(
      oneSided.screenCornerSavedApartLine(.top)
        == "Top corners saved as square and R 70.188 · n 4: both open at R 70 · n 4. The seed changes only when saved.")
    let missing = alone(nil, saved: PanelCorners(topRight: .superellipse(radius: 70, exponent: 4)))
    #expect(shape(missing, .top) == .superellipse(radius: 70, exponent: 4))
    #expect(
      missing.screenCornerSavedApartLine(.top)
        == "Top corners saved as left out and R 70 · n 4: both open at R 70 · n 4. The seed changes only when saved.")
    let whole = alone(nil, saved: PanelCorners(topLeft: .circular(radius: 64), topRight: .circular(radius: 64)))
    #expect(whole.screenCornerSavedApartLine(.top) == nil && whole.hud.detail == "from the saved seed, n 2")
  }

  /// What a session that opened the seed would write if saved without a key: the mean on both sides. Nothing is
  /// written until then, which the app's tests check on disk.
  @Test func savingTheOpenedSeedWritesTheMeanOnBothSides() throws {
    let s = alone(nil, saved: savedScreenCorners(seed: try apartSeed(), holeFile: nil))
    let corners = try #require(s.savedPanel?.corners)
    #expect(corners.topLeft == .superellipse(radius: 71, exponent: 4) && corners.topRight == corners.topLeft)
    #expect(corners.bottomLeft == .square && corners.bottomRight == .square)
  }
}
