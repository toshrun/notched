import NotchFitCore
import NotchedCore
import Testing

@testable import NotchFit

/// What the toast and the Review say of the screen corners: that they are saved, never that they are not.
@Suite struct SavedCornersTextTests {
  @Test func theToastAfterSavingTheCornersAloneSaysSoAndKeepsTheNotchAsItWas() {
    let toast = SavedToast(model: "Mac17,2", width: 368, depth: 64, corners: 3, cornersAlone: true)
    #expect(toast.title == "Screen corners saved" && toast.tag == "Corners")
    #expect(toast.detail == "Mac17,2 · 3 screen corners set")
    #expect(toast.note == SavedToast.cornersNote)
    let none = SavedToast(model: "Mac17,2", width: 368, depth: 64, corners: 0, cornersAlone: true)
    #expect(none.detail == "Mac17,2 · no screen corners set")
    let one = SavedToast(model: "Mac17,2", width: 368, depth: 64, corners: 1, cornersAlone: true)
    #expect(one.detail == "Mac17,2 · 1 screen corner set")
  }

  @Test func theToastAfterAWholeFitCountsTheCornersSavedWithIt() {
    let toast = SavedToast(model: "Mac17,2", width: 368, depth: 64, corners: 4)
    #expect(toast.title == "Seed saved")
    #expect(toast.detail == "Mac17,2 · hand fit · 368 × 64 px · 4 screen corners set")
    let hole = SavedToast(model: "Mac17,2", width: 120, depth: 120, hole: true, corners: 2)
    #expect(hole.detail == "Mac17,2 · hand fit, hole · 120 × 120 px · 2 screen corners set")
  }

  @Test func noReviewLineSaysTheCornersAreNotSaved() {
    var alone = FitSession(
      reported: Rect(x: 1330, y: 0, width: 370, height: 64),
      start: HandFit.start(
        panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2),
      replacesSeed: true)
    alone.start(at: .screenCorners)
    let lines = [
      alone.reviewStatusLine, FitSession.screenCornersAloneGoal, FitSession.savesWithScreenCorners,
      FitSession.savesScreenCornersAlone,
      SavedToast.cornersNote, SavedToast.note,
    ]
    for line in lines { #expect(!line.lowercased().contains("not saved"), "\(line)") }
    #expect(FitSession.savesWithScreenCorners.contains("with the screen corners"))
  }
}
