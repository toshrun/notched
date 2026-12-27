import Foundation
import NotchFitCore
import NotchedCore
import Testing

private let round60 = ScreenCornerOrigin.reported(.circular(radius: 60))
private let squareBottom: [ScreenCornerID: ScreenCornerOrigin] = [
  .topLeft: round60, .topRight: round60, .bottomRight: .square, .bottomLeft: .square,
]

private func session(
  outline: [ScreenCornerID: ScreenCornerOrigin]? = squareBottom, saved: PanelCorners? = nil
) -> FitSession {
  let start = HandFit.start(
    panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
  return FitSession(
    reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: saved != nil,
    screenOutline: outline, savedCorners: saved)
}

private func save(_ s: FitSession) throws -> Profile {
  try s.profile(key: testKey, fingerprint: testFingerprint, date: "2026-12-27", contributor: "tester")
}

/// The profile as a file holds it: written, validated and read back.
private func reread(_ p: Profile) throws -> Profile {
  let report = try validateProfile(bytes: try p.fileBytes())
  #expect(report.problems == [])
  return try #require(report.profile)
}

@Suite struct SaveScreenCornersTests {
  @Test func roundTopAndSquareBottomSaveAsSchema07AndReopenAsTheyWere() throws {
    var s = session()
    fitToReview(&s)
    _ = s.press(.right)  // nothing: Review ignores it
    let p = try reread(try save(s))
    #expect(p.schema == "0.7" && p.status == .seed)
    let corners = try #require(p.panel?.corners)
    #expect(p.panel?.technology == nil)
    #expect(corners.topLeft?.curve == .circular && corners.topRight?.curve == .circular)
    #expect(corners.bottomLeft == .square && corners.bottomRight == .square)
    let reopened = session(saved: corners)
    for id in ScreenCornerID.allCases {
      let was = try #require(s.screenCorners.first { $0.id == id })
      let now = try #require(reopened.screenCorners.first { $0.id == id })
      #expect(abs(was.nudge - now.nudge) <= 0.001)
      #expect(was.start == now.start)
      #expect(was.decision == .confirmed || id.isBottom)
      #expect(now.decision == was.decision || id.isBottom)
      #expect(
        reopened.screenCornerShape(id)?.radius ?? 0 == (s.screenCornerShape(id)?.radius ?? 0).rounded(toPlaces: 3))
    }
    #expect(reopened.screenCornerState(.topLeft) == .fitted)
  }

  @Test func aCornerLeftUnmeasuredIsAbsentAndReopensNotMeasured() throws {
    var s = session()
    s.start(at: .screenCorners)
    _ = s.press(.right)
    _ = s.press(.lock)  // top left fitted
    _ = s.press(.notMeasured)
    _ = s.press(.notMeasured)  // top right left unmeasured
    #expect(s.stage == .review)
    let p = try reread(try save(s))
    let corners = try #require(p.panel?.corners)
    #expect(corners.topLeft != nil && corners.topRight == nil)
    let reopened = session(saved: corners)
    #expect(reopened.screenCornerState(.topRight) == .notMeasured)
    #expect(reopened.screenCornerState(.topLeft) == .fitted)
  }

  @Test func aSeedWithNoCornersStartsThemAsBefore() throws {
    #expect(session(saved: nil) == session())
    #expect(session(outline: nil, saved: nil) == session(outline: nil))
    let plain = try reread(try save(session()))
    #expect(plain.panel == nil)
    #expect(session(saved: plain.panel?.corners) == session())
  }

  @Test func aSessionThatTouchedNoCornerWritesTheBytesItWroteBefore() throws {
    var s = session()
    for _ in 0..<3 { _ = s.press(.lock) }
    #expect(s.stage == .screenCorners)
    let direct = try s.fit.profile(
      key: testKey, fingerprint: testFingerprint, date: "2026-12-27", contributor: "tester")
    #expect(try save(s).fileBytes() == direct.fileBytes())
    #expect(try save(s).panel == nil)
  }

  @Test func changingOnlyTheNotchKeepsTheCornersAndTheReverse() throws {
    var first = session()
    fitToReview(&first)
    let saved = try reread(try save(first))
    // the notch changes, the corners are not touched
    var second = session(saved: saved.panel?.corners)
    _ = second.press(.right)
    lockToReview(&second)
    let again = try reread(try save(second))
    #expect(again.panel == saved.panel)
    #expect(again.contour != saved.contour)
    // a corner changes, the notch is not touched
    var third = session(saved: saved.panel?.corners)
    for _ in 0..<3 { _ = third.press(.lock) }
    _ = third.press(.right)
    _ = third.press(.right)
    lockToReview(&third)
    let changed = try reread(try save(third))
    #expect(changed.contour == saved.contour)
    #expect(changed.panel != saved.panel)
    #expect(changed.panel?.corners?.topLeft != saved.panel?.corners?.topLeft)
  }

  @Test func aHoleFileStatesTheCornersToo() throws {
    var s = session()
    fitToReview(&s)
    let corners = try #require(try save(s).panel?.corners)
    _ = s.press(.startOver)
    #expect(s.press(.mode) == .none)
    var hole = session(saved: corners)
    _ = hole.press(.mode)
    #expect(hole.kind == .hole)
    let p = try reread(
      try hole.profile(key: testKey, fingerprint: testFingerprint, date: "2026-12-27", contributor: "t"))
    #expect(p.panel?.corners == corners && p.resolvedCutout.kind == .hole)
  }
}

extension SaveScreenCornersTests {
  /// The app reads no outline when a seed exists: a saved corner starts on its saved shape, already fitted.
  @Test func reopeningWithNoOutlineStartsEachCornerOnItsSavedShape() throws {
    var s = session()
    fitToReview(&s)
    let corners = try #require(try save(s).panel?.corners)
    var reopened = session(outline: nil, saved: corners)
    for id in [ScreenCornerID.topLeft, .topRight] {
      let was = try #require(s.screenCornerShape(id))
      let now = try #require(reopened.screenCornerShape(id))
      #expect(abs(was.radius - now.radius) <= 0.001 && was.curve == now.curve)
      #expect(reopened.screenCornerState(id) == .fitted)
    }
    #expect(reopened.screenCornerState(.bottomLeft) == .square)
    // Return on a saved corner confirms it; it never offers to leave it unmeasured
    reopened.start(at: .screenCorners)
    _ = reopened.press(.lock)
    #expect(!reopened.confirmingNotMeasured && reopened.activeScreenCorner == .topRight)
    // starting over brings the saved corners back, and saving again keeps them
    _ = reopened.press(.startOver)
    // run alone, the run begins again on the first corner, which is the one being fitted
    #expect(reopened.screenCornerState(.topLeft) == .fitting && reopened.screenCornerState(.topRight) == .fitted)
    lockToReview(&reopened)
    #expect(try save(reopened).panel?.corners == corners)
  }

  @Test func aSeedWithNoCornersLeavesTheHoleFilesOutOfIt() throws {
    var s = session()
    fitToReview(&s)
    let withCorners = try save(s)
    let older = try save(session(outline: nil, saved: nil))
    #expect(savedScreenCorners(seed: older, holeFile: withCorners) == nil)
    #expect(savedScreenCorners(seed: nil, holeFile: withCorners) == withCorners.panel?.corners)
    #expect(savedScreenCorners(seed: withCorners, holeFile: older) == withCorners.panel?.corners)
  }
}

extension Double {
  fileprivate func rounded(toPlaces places: Int) -> Double {
    let f = pow(10, Double(places))
    return (self * f).rounded() / f
  }
}
