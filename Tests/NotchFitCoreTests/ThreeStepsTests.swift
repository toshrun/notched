import Foundation
import NotchedCore
import Testing

@testable import NotchFitCore

// The usual path is three presses of Return, Notch, Screen corners and Save, on a panel whose bottom screen corners are
// square (decision 253.2), from each start the fit can have.

private let reported = Rect<PanelPixels>(x: 1330, y: 0, width: 370, height: 64)

private let round70 = PanelCorner.superellipse(radius: 70, exponent: 4)

/// A Mac whose top screen corners macOS reports round and its bottom ones square.
private let squareBottoms: [ScreenCornerID: ScreenCornerOrigin] = [
  .topLeft: .reported(round70), .topRight: .reported(round70), .bottomLeft: .square, .bottomRight: .square,
]

/// Presses Return three times and gives what each press asked for.
private func threeReturns(_ s: inout FitSession) -> [FitEvent] { (0..<3).map { _ in s.press(.lock) } }

/// The profile Save writes, as the file holds it.
private func saved(_ s: FitSession) throws -> Profile {
  let p = try s.profile(key: testKey, fingerprint: testFingerprint, date: "2026-12-31", contributor: "tester")
  let report = try validateProfile(bytes: try p.fileBytes())
  #expect(report.problems == [])
  return try #require(report.profile)
}

/// The fit the synthetic seed describes, as `HandFit.start(from:)` reads it, without the read, which is slow in a debug
/// build: a 368 × 64 px notch at x 1328 with round lower corners of radius 20.
private let seedFit = fit(halfWidth: 184, depth: 64, corner: 20)

@Suite struct ThreeStepsTests {
  @Test func threeReturnsSaveFromASavedFit() throws {
    let corners = PanelCorners(topLeft: round70, topRight: round70, bottomLeft: .square, bottomRight: .square)
    var s = FitSession(
      reported: reported, start: seedFit, replacesSeed: true, startedFromSeed: true, savedCorners: corners)
    #expect(threeReturns(&s) == [.none, .none, .save])
    #expect(s.stage == .review && !s.confirmingReplace)
    #expect(s.saveCard?.actions.last == KeyHint(keys: "⏎", action: "Replace"))
    #expect(s.saveCard?.details.first == "Started from the saved fit.")
    #expect(try saved(s).panel?.corners == corners)
  }

  @Test func threeReturnsSaveFromAPublishedProfile() throws {
    var s = FitSession(
      reported: reported, start: seedFit, replacesSeed: false, publishedStart: "synthetic-seed",
      screenOutline: squareBottoms)
    #expect(threeReturns(&s) == [.none, .none, .save])
    #expect(s.saveCard?.actions.last == KeyHint(keys: "⏎", action: "Save") && s.saveCard?.note == nil)
    #expect(s.saveCard?.details.first == "Started from the published profile synthetic-seed.")
    let corners = try #require(try saved(s).panel?.corners)
    #expect(corners.topLeft == round70 && corners.topRight == round70 && corners.bottomLeft == .square)
  }

  @Test func threeReturnsSaveFromTheReportedBox() throws {
    let start = HandFit.start(
      panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
    var s = FitSession(reported: reported, start: start, replacesSeed: false, screenOutline: squareBottoms)
    #expect(threeReturns(&s) == [.none, .none, .save])
    #expect(s.saveCard?.details.first == "Started from the box macOS reports.")
    let p = try saved(s)
    #expect(p.panel?.corners?.topLeft == round70 && p.status == .seed)
  }

  /// With no outline from macOS both pairs open typical: Return on the top pair, nobody having moved either, leaves both
  /// out and goes to Save, so the box takes three Returns too (decision 253.46); Backspace from Save reaches the bottom
  /// pair, and a top pair moved goes on to the bottom one as before.
  @Test func threeReturnsSaveWithNoOutline() throws {
    let start = HandFit.start(
      panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
    var s = FitSession(reported: reported, start: start, replacesSeed: false)
    #expect(threeReturns(&s) == [.none, .none, .save])
    #expect(s.screenCornerPairs.map(\.decision) == [.notMeasured, .notMeasured])
    #expect(try saved(s).panel == nil, "no guess is saved")
    _ = s.press(.back)
    #expect(s.stage == .screenCorners && s.activeScreenCornerPair == .bottom)
    var moved = FitSession(reported: reported, start: start, replacesSeed: false)
    _ = moved.press(.lock)
    _ = moved.press(.right, shift: true)
    _ = moved.press(.lock)
    #expect(moved.stage == .screenCorners && moved.activeScreenCornerPair == .bottom)
  }

  /// Values filled in from another profile and never confirmed are saved with `filledFitVersion`, and the Save card and
  /// its Details say so; reaching every part with A confirms them, and the fit saves as a fitted one (decision 253.47).
  @Test func aFilledInPartIsMarkedApartFromAFittedOne() throws {
    func version(_ s: FitSession) throws -> String? {
      try saved(s).measurements.first { $0.method == .handFit }?.version
    }
    let starts: [(FitSession, String, Set<Stage>)] = [
      (
        FitSession(
          reported: reported, start: seedFit, replacesSeed: false, publishedStart: "synthetic-seed",
          screenOutline: squareBottoms),
        "Filled in from the published profile synthetic-seed, and never adjusted: lower corners, shoulders and corner"
          + " shape.",
        [.box, .corners, .shoulders, .detail]
      ),
      (
        FitSession(
          reported: reported, start: seedFit, replacesSeed: false, filledFrom: .nearestPanel("other-panel"),
          screenOutline: squareBottoms),
        "Filled in from other-panel, the published profile of the nearest panel, and never adjusted: lower corners,"
          + " shoulders and corner shape.",
        [.corners, .shoulders, .detail]
      ),
    ]
    for (start, line, parts) in starts {
      #expect(start.filledParts == parts)
      var filled = start
      #expect(threeReturns(&filled) == [.none, .none, .save])
      #expect(try version(filled) == filledFitVersion)
      let card = try #require(filled.saveCard)
      #expect(card.rows.map(\.value).prefix(3) == ["368 × 64px", "20px · filled in", "0px · filled in"])
      #expect(card.details.contains(line))
      var fitted = start
      for _ in 0..<3 { _ = fitted.press(.adjust) }
      #expect(fitted.filledParts == parts.intersection([.box]), "the width waits for Return")
      #expect(threeReturns(&fitted) == [.none, .none, .save])
      #expect(try version(fitted) == notchFitVersion)
      #expect(fitted.saveCard?.rows.allSatisfy { !$0.value.contains("filled in") } == true)
      #expect(fitted.saveCard?.details.contains(line) == false)
      // a part left unreached keeps the mark, on the row that shows it; start over brings every mark back
      var some = start
      _ = some.press(.adjust)
      _ = some.press(.adjust)
      _ = some.press(.lock)
      _ = some.press(.lock)
      #expect(some.filledParts == [.detail])
      #expect(some.saveCard?.rows.map(\.value).prefix(3) == ["368 × 64px", "20px · filled in", "0px"])
      some.startOver()
      #expect(some.filledParts == parts)
    }
  }

  /// A seed saved filled in reopens mirrored, as saved, and its parts stay filled in until reached: saved again
  /// untouched, it keeps `filledFitVersion`.
  @Test func aReopenedFilledInFitKeepsItsMark() throws {
    let start = fit(halfWidth: 184, depth: 64, corner: 20, shoulder: 6)
    var first = FitSession(
      reported: reported, start: start, replacesSeed: false, filledFrom: .nearestPanel("other-panel"),
      screenOutline: squareBottoms)
    _ = threeReturns(&first)
    let seed = try saved(first)
    #expect(HandFit.wasSavedFilledIn(seed))
    let read = HandFit.start(reading: seed)
    #expect(read.fit == start && !read.unreadableApart)
    var again = FitSession(
      reported: reported, start: try #require(read.fit), replacesSeed: true, startedFromSeed: true,
      filledFrom: .savedFit, savedCorners: seed.panel?.corners)
    #expect(again.filledParts == [.corners, .shoulders, .detail])
    #expect(threeReturns(&again) == [.none, .none, .save])
    let resaved = try saved(again)
    #expect(resaved.measurements.first { $0.method == .handFit }?.version == filledFitVersion)
    #expect(
      again.saveCard?.details.contains(
        "Filled in when the saved fit was made, and never adjusted: lower corners, shoulders and corner shape.")
        == true)
  }

  /// A filled-in fit with the superellipse shoulders another panel's profile gave reopens with them, not as the
  /// two-radius model.
  @Test func aReopenedFilledInFitKeepsSuperellipseShoulders() throws {
    var start = fit(halfWidth: 184, depth: 64, corner: 20, shoulder: 8)
    start.setShoulderExponent(3)
    var first = FitSession(
      reported: reported, start: start, replacesSeed: false, filledFrom: .nearestPanel("other-panel"),
      screenOutline: squareBottoms)
    _ = threeReturns(&first)
    let seed = try saved(first)
    #expect(seed.measurements.first { $0.method == .handFit }?.version == filledFitVersion)
    #expect(HandFit.start(reading: seed).fit == start)
  }

  /// The box nothing is published for takes the lower corners, shoulders and corner shape of another panel's fit, at
  /// the mean of its sides, and keeps its own width and depth.
  @Test func theBoxTakesTheCornersShouldersAndShapeOfAnotherFit() {
    let box = HandFit(panelWidth: 3024, panelHeight: 1964, halfWidth: 190, depth: 70)
    var other = HandFit(panelWidth: 3456, panelHeight: 2234, halfWidth: 200, depth: 74)
    other.setCircularCorner(22)
    other.setShoulder(9)
    other.setExponent(3.7)
    other.split()
    other.setCircularCorner(18, side: .left)
    let taken = box.takingCornersAndShoulders(of: other)
    #expect(taken.halfWidth == 190 && taken.depth == 70 && taken.panelWidth == 3024 && taken.sides == .mirrored)
    #expect(taken.cornerX == 20 && taken.cornerY == 20 && taken.circular)
    #expect(taken.shoulder == 9 && taken.exponent == 3.7)
  }
}
