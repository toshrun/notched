import Foundation
import NotchFitCore
import NotchedCore
import Testing

private let round60 = PanelCorner(curve: .circular, radius: 60)

private func seed(date: String = "2026-12-01") throws -> Profile {
  try HandFit.start(
    panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2
  ).profile(key: testKey, fingerprint: testFingerprint, date: date, contributor: "tester")
}

private func reread(_ p: Profile) throws -> Profile {
  let report = try validateProfile(bytes: try p.fileBytes())
  #expect(report.problems == [])
  return try #require(report.profile)
}

@Suite struct SaveCornersAloneTests {
  @Test func theNotchIsExactlyAsItWasAndTheCornersAreStated() throws {
    let before = try seed()
    let corners = PanelCorners(topLeft: round60, topRight: round60, bottomLeft: .square, bottomRight: .square)
    let after = try reread(
      try before.savingScreenCorners(corners, date: "2026-12-20", contributor: "tester"))
    #expect(after.contour == before.contour)
    #expect(after.id == before.id && after.key == before.key && after.fingerprint == before.fingerprint)
    #expect(after.status == before.status && after.scope == before.scope && after.cutout == before.cutout)
    #expect(after.panel?.corners == corners)
    #expect(Array(after.measurements.prefix(before.measurements.count)) == before.measurements)
    #expect(after.schema == "0.7")
    #expect(notchFitDate(of: after) == "2026-12-01", "saving the corners does not move the notch's day")
  }

  @Test func theContourKeepsItsBytesInTheFile() throws {
    // the contour's bytes in the file are the ones the seed had
    let before = try seed()
    let after = try before.savingScreenCorners(
      PanelCorners(topLeft: round60), date: "2026-12-20", contributor: "tester")
    let beforeText = String(decoding: try before.fileBytes(), as: UTF8.self)
    let afterText = String(decoding: try after.fileBytes(), as: UTF8.self)
    func contour(_ text: String) -> Substring {
      let start = text.range(of: "\"contour\"")!.lowerBound
      return text[start...].prefix { $0 != "]" }
    }
    #expect(contour(beforeText) == contour(afterText))
  }

  @Test func aSecondSaveReplacesTheFirstSavesDay() throws {
    let first = try seed().savingScreenCorners(
      PanelCorners(topLeft: round60), date: "2026-12-10", contributor: "tester")
    let second = try first.savingScreenCorners(
      PanelCorners(topLeft: round60, topRight: round60), date: "2026-12-20", contributor: "tester")
    #expect(second.measurements.count == first.measurements.count)
    #expect(savedScreenCornersNote(in: second) == SavedScreenCornersNote(set: 2, date: "2026-12-20"))
  }

  /// A later measurement of the notch does not move the day the corners were saved.
  @Test func aLaterMeasurementDoesNotMoveTheCornersDay() throws {
    var saved = try seed().savingScreenCorners(
      PanelCorners(topLeft: round60), date: "2026-12-10", contributor: "tester")
    saved.measurements.append(
      Measurement(method: .handFit, version: handFitVersion, date: "2026-12-30", contributor: "tester"))
    #expect(savedScreenCornersNote(in: saved)?.date == "2026-12-10")
    #expect(notchFitDate(of: saved) == "2026-12-30")
  }

  @Test func theNoteCountsFourTwoAndNoCornersWithTheirDay() throws {
    let plain = try seed()
    #expect(savedScreenCornersNote(in: plain) == nil, "a seed that never stated corners says none")
    #expect(savedScreenCornersNote(in: nil) == nil)
    let four = try plain.savingScreenCorners(
      PanelCorners(topLeft: round60, topRight: round60, bottomLeft: .square, bottomRight: round60),
      date: "2026-12-20", contributor: "tester")
    #expect(savedScreenCornersNote(in: four) == SavedScreenCornersNote(set: 4, date: "2026-12-20"))
    let two = try plain.savingScreenCorners(
      PanelCorners(topLeft: round60, bottomRight: .square), date: "2026-12-21", contributor: "tester")
    #expect(savedScreenCornersNote(in: try reread(two)) == SavedScreenCornersNote(set: 2, date: "2026-12-21"))
    let none = try four.savingScreenCorners(nil, date: "2026-12-22", contributor: "tester")
    #expect(none.panel == nil)
    #expect(savedScreenCornersNote(in: try reread(none)) == SavedScreenCornersNote(set: 0, date: "2026-12-22"))
  }

  @Test func aWholeFitsCornersAreDatedByTheFit() throws {
    var s = FitSession(
      reported: Rect(x: 1330, y: 0, width: 370, height: 64),
      start: HandFit.start(
        panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2),
      replacesSeed: false, screenOutline: [.topLeft: .reported(.circular(radius: 60))])
    fitToReview(&s)
    let p = try s.profile(key: testKey, fingerprint: testFingerprint, date: "2026-12-05", contributor: "tester")
    let note = try #require(savedScreenCornersNote(in: p))
    #expect(note.set >= 1 && note.date == "2026-12-05")
    #expect(notchFitDate(of: p) == "2026-12-05")
  }

  @Test func theSessionSavesIntoTheSeedItIsGiven() throws {
    let before = try seed()
    var s = FitSession(
      reported: Rect(x: 1330, y: 0, width: 370, height: 64),
      start: HandFit.start(
        panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2),
      replacesSeed: true, screenOutline: [.topLeft: .reported(.circular(radius: 60)), .bottomLeft: .square])
    s.start(at: .screenCorners)
    for _ in 0..<8 where s.stage == .screenCorners {
      _ = s.press(.right)
      _ = s.press(.lock)
    }
    let after = try s.profile(replacingCornersOf: before, date: "2026-12-20", contributor: "tester")
    #expect(after.contour == before.contour)
    #expect(after.panel?.corners?.topLeft?.curve == .circular)
    #expect(after.panel?.corners?.bottomLeft == .square)
  }

  @Test func otherPanelFactsSurvive() throws {
    var before = try seed()
    before.panel = PanelConstruction(technology: .oled)
    let after = try before.savingScreenCorners(
      PanelCorners(topLeft: round60), date: "2026-12-20", contributor: "tester")
    #expect(after.panel?.technology == .oled)
    let cleared = try after.savingScreenCorners(nil, date: "2026-12-21", contributor: "tester")
    #expect(cleared.panel?.technology == .oled && cleared.panel?.corners == nil)
  }
}
