import AppKit
import Foundation
import NotchFitCore
import NotchedCore
import NotchedMac
import Testing

@testable import NotchFit
@testable import NotchedApp

private func keyEvent(code: UInt16, characters: String) throws -> NSEvent {
  try #require(
    NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
      characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
}

/// The fit run as a step from home, its windows made and never shown, saving into a folder of its own. It counts the
/// times it leaves.
@MainActor private final class Step {
  let folder: URL
  let controller: AppController
  /// The controller's own centre: a post here reaches this step alone.
  let centre = NotificationCenter()
  var leaves = 0

  init(handle: String? = "tester") throws {
    _ = NSApplication.shared
    folder = try temporaryFolder()
    controller = AppController(
      seeds: folder, handle: { handle }, showsWindows: false, reading: { _ in (nil, false) },
      notifications: centre)
    controller.onLeave = { [unowned self] in leaves += 1 }
  }

  deinit { try? FileManager.default.removeItem(at: folder) }

  /// The seed file's bytes when `seedFirst` saved one.
  private var seeded: Data?

  /// Saves a seed for the display first, as Screen corners needs one to save into.
  func seedFirst() throws {
    let url = try saveSeed(try seed("2026-12-01"), in: folder)
    seeded = try Data(contentsOf: url)
  }

  /// The folder holds what it held before the step: nothing, or the seed `seedFirst` saved, byte for byte.
  func expectNothingWritten() throws {
    let url = folder.appendingPathComponent(seedFileName(macKey))
    #expect(try files(in: folder) == (seeded == nil ? [] : [seedFileName(macKey)]))
    if let seeded { #expect(try Data(contentsOf: url) == seeded) }
  }

  var fit: FitWindowController { get throws { try #require(controller.fit, "the fit is open") } }
}

/// Leaving a step returns home, once, and writes nothing unsaved: every way out of the fit, started at Box and at
/// Screen corners.
@Suite(.serialized) struct LeaveTests {
  @Test(arguments: [Stage.box, .screenCorners])
  @MainActor func escTwiceLeavesOnceAndWritesNothing(_ stage: Stage) throws {
    let step = try Step()
    if stage == .screenCorners { try step.seedFirst() }
    step.controller.start(display: display(), at: stage)
    let fit = try step.fit
    #expect(fit.model.session.stage == stage)
    _ = fit.model.session.press(.left)
    #expect(fit.handle(try keyEvent(code: 53, characters: "\u{1b}")))
    #expect(step.leaves == 0, "the first Esc asks")
    #expect(fit.handle(try keyEvent(code: 53, characters: "\u{1b}")))
    #expect(step.leaves == 1)
    #expect(step.controller.fit == nil)
    try step.expectNothingWritten()
  }

  @Test(arguments: [Stage.box, .screenCorners])
  @MainActor func theHomeButtonLeavesOnceAndWritesNothing(_ stage: Stage) throws {
    let step = try Step()
    if stage == .screenCorners { try step.seedFirst() }
    step.controller.start(display: display(), at: stage)
    let fit = try step.fit
    // what the step card's x and then the quit card's Home button call
    fit.model.perform(.escape)
    #expect(fit.model.session.confirmingCancel && step.leaves == 0)
    let confirm = try #require(FitSession.quitActions.first { $0.action == "Home" })
    fit.model.perform(fitKey(for: confirm))
    #expect(step.leaves == 1)
    try step.expectNothingWritten()
  }

  @Test @MainActor func aDeclinedHandleLeavesBeforeTheFitOpens() throws {
    let step = try Step(handle: nil)
    step.controller.start(display: display())
    #expect(step.leaves == 1)
    #expect(step.controller.fit == nil)
    try step.expectNothingWritten()
  }

  /// A stage the fit cannot start at, as Screen corners on a screen with no rounded corner, opens no fit: it leaves
  /// once, writing nothing, rather than run a fit from Box under the step's name.
  @Test @MainActor func aStageTheFitCannotStartAtLeavesOnceAndWritesNothing() throws {
    let step = try Step()
    step.controller.start(display: display(), at: .corners)
    #expect(step.leaves == 1)
    #expect(step.controller.fit == nil, "no fit opens")
    try step.expectNothingWritten()
  }

  @Test @MainActor func anEdgeCardFromAStepLeavesWhenItCloses() throws {
    let step = try Step()
    // no reported notch: the fit cannot start, and its card shows
    step.controller.start(display: display(notch: false))
    let card = try #require(step.controller.card)
    #expect(step.leaves == 0)
    card.onClose()
    #expect(step.leaves == 1)
    #expect(step.controller.card == nil)
    try step.expectNothingWritten()
  }

  /// Return presses an edge card's filled button: Close, on the card of a display with no notch.
  @Test @MainActor func returnOnAnEdgeCardWithCloseFilledClosesIt() throws {
    let step = try Step()
    step.controller.start(display: display(notch: false))
    #expect(try #require(step.controller.card).onReturn == nil, "Return closes the card, as Esc does")
  }

  @Test @MainActor func returnThroughReviewSavesTheSeedThenLeavesOnce() throws {
    let step = try Step()
    step.controller.start(display: display(), at: .box)
    let fit = try step.fit
    try returnThroughReview(fit, step)
    #expect(step.leaves == 1)
    #expect(try files(in: step.folder) == [seedFileName(macKey)])
    #expect(existingSeed(macKey, in: step.folder) != nil)
    // the toast is up; closing it closes only the toast
    #expect(step.controller.toast != nil)
    step.controller.closeToast()
    #expect(step.controller.toast == nil && step.leaves == 1)
  }

  /// A second save while the first toast is up leaves one toast, the second, on its own timer: the first toast's window
  /// is closed and its timer cancelled.
  @Test @MainActor func aSecondSaveClosesTheFirstToastAndItsTimer() throws {
    let step = try Step()
    step.controller.start(display: display(), at: .box)
    try returnThroughReview(try step.fit, step)
    let first = try #require(step.controller.toast)
    let firstTimer = try #require(step.controller.dismiss)
    // the seed is removed so the second fit starts fresh: reading a saved seed back is slow in a debug build
    for file in try files(in: step.folder) {
      try FileManager.default.removeItem(at: step.folder.appendingPathComponent(file))
    }
    step.controller.start(display: display(), at: .box)
    try returnThroughReview(try step.fit, step)
    let second = try #require(step.controller.toast)
    let secondTimer = try #require(step.controller.dismiss)
    #expect(second !== first)
    #expect(firstTimer.isCancelled)
    #expect(secondTimer !== firstTimer && !secondTimer.isCancelled, "the second toast keeps its own full timer")
  }

  /// Leaving a later step without saving (Home, Esc twice) closes the earlier save's toast and timer; a save keeps its
  /// own toast up as it leaves.
  @Test @MainActor func leavingAStepWithoutSavingClosesAnEarlierToastAndItsTimer() throws {
    let step = try Step()
    step.controller.start(display: display(), at: .box)
    try returnThroughReview(try step.fit, step)
    let timer = try #require(step.controller.dismiss)
    #expect(step.controller.toast != nil, "a save leaves with its toast up")
    for file in try files(in: step.folder) {
      try FileManager.default.removeItem(at: step.folder.appendingPathComponent(file))
    }
    step.controller.start(display: display(), at: .box)
    let fit = try step.fit
    #expect(fit.handle(try keyEvent(code: 53, characters: "\u{1b}")))
    #expect(fit.handle(try keyEvent(code: 53, characters: "\u{1b}")))
    #expect(step.controller.toast == nil && step.controller.dismiss == nil && timer.isCancelled)
  }

  /// Quitting closes the toast and its timer.
  @Test @MainActor func quittingClosesTheToastAndItsTimer() throws {
    let step = try Step()
    step.controller.start(display: display(), at: .box)
    try returnThroughReview(try step.fit, step)
    let timer = try #require(step.controller.dismiss)
    step.centre.post(name: NSApplication.willTerminateNotification, object: nil)
    #expect(step.controller.toast == nil && step.controller.dismiss == nil && timer.isCancelled)
  }

  /// Closing the toast leaves no toast and no timer.
  @Test @MainActor func closingTheToastLeavesNoTimer() throws {
    let step = try Step()
    step.controller.start(display: display(), at: .box)
    try returnThroughReview(try step.fit, step)
    let timer = try #require(step.controller.dismiss)
    step.controller.closeToast()
    #expect(step.controller.toast == nil && step.controller.dismiss == nil && timer.isCancelled)
  }

  /// Screen corners run alone save the corners into the seed that is there and leave once; the seed's notch is as it
  /// was, and a copy of the seed it replaced is kept.
  @Test @MainActor func returnThroughTheScreenCornersReviewSavesIntoTheSeedAndLeavesOnce() throws {
    let step = try Step()
    try step.seedFirst()
    let before = try #require(existingSeed(macKey, in: step.folder))
    step.controller.start(display: display(), at: .screenCorners)
    let fit = try step.fit
    try returnThroughReview(fit, step)
    #expect(step.leaves == 1)
    #expect(step.controller.fit == nil)
    _ = try #require(step.controller.toast, "the saved toast is up")
    let after = try #require(existingSeed(macKey, in: step.folder))
    #expect(after.contour == before.contour && after.id == before.id)
    #expect(savedScreenCornersNote(in: after)?.set ?? 0 > 0)
    #expect(
      try files(in: step.folder) == [
        seedFileName(macKey), previousURL(of: seedURL(macKey, in: step.folder)).lastPathComponent,
      ])
  }

  /// A seed that states corners opens the step with them as they were saved, and opening it writes nothing.
  @Test @MainActor func screenCornersOpensWithTheSavedOnesAndWritesNothing() throws {
    let step = try Step()
    let round = PanelCorner(curve: .circular, radius: 60)
    let saved = try seed("2026-12-01").savingScreenCorners(
      PanelCorners(topLeft: round, topRight: round, bottomLeft: .square, bottomRight: .square), date: "2026-12-20",
      contributor: "tester")
    let url = try saveSeed(saved, in: step.folder)
    let bytes = try Data(contentsOf: url)
    step.controller.start(display: display(), at: .screenCorners)
    let session = try step.fit.model.session
    #expect(session.screenCornerPair(.top).decision == .confirmed)
    #expect(session.screenCornerShape(.topRight)?.radius == 60)
    #expect(session.screenCornerState(.bottom) == .square)
    #expect(session.screenCornerShape(.topLeft)?.radius == 60)
    #expect(try Data(contentsOf: url) == bytes)
    #expect(try files(in: step.folder) == [seedFileName(macKey)])
  }

  /// A seed 0.5.0 saved with its top corners fitted apart (decision 251.14): saved beside `step`'s folder, with its
  /// bytes.
  @MainActor private func apartSeed(in step: Step) throws -> (url: URL, bytes: Data) {
    let saved = try seed("2026-12-01").savingScreenCorners(
      PanelCorners(
        topLeft: .superellipse(radius: 72.413, exponent: 4.035), topRight: .superellipse(radius: 70.188, exponent: 4),
        bottomLeft: .square, bottomRight: .square),
      date: "2026-12-20", contributor: "tester")
    let url = try saveSeed(saved, in: step.folder)
    return (url, try Data(contentsOf: url))
  }

  /// A seed whose two sides differ opens both at their mean and says so; leaving writes nothing.
  @Test @MainActor func aSeedSavedApartOpensAtTheMeanSaysSoAndLeavingWritesNothing() throws {
    let step = try Step()
    let (url, bytes) = try apartSeed(in: step)
    step.controller.start(display: display(), at: .screenCorners)
    let fit = try step.fit
    let session = fit.model.session
    #expect(session.screenCornerShape(.topLeft) == .superellipse(radius: 71, exponent: 4))
    #expect(session.screenCornerShape(.topRight) == session.screenCornerShape(.topLeft))
    try returnToReview(fit)
    let line = fit.model.session.reviewRows.first { $0.label == "Saved apart" }?.detail
    #expect(
      line
        == "Top corners saved as R 72.413 · n 4.035 and R 70.188 · n 4: both open at R 71 · n 4. The seed changes only when saved."
    )
    #expect(try Data(contentsOf: url) == bytes, "opening and moving write nothing")
    #expect(fit.handle(try keyEvent(code: 53, characters: "\u{1b}")))
    #expect(fit.handle(try keyEvent(code: 53, characters: "\u{1b}")))
    #expect(step.leaves == 1)
    #expect(try Data(contentsOf: url) == bytes, "leaving writes nothing")
    #expect(try files(in: step.folder) == [seedFileName(macKey)])
  }

  /// Starting over opens the seed again at the mean, and writes nothing.
  @Test @MainActor func startingOverOnASeedSavedApartWritesNothing() throws {
    let step = try Step()
    let (url, bytes) = try apartSeed(in: step)
    step.controller.start(display: display(), at: .screenCorners)
    let fit = try step.fit
    fit.apply(.right, shift: false)
    fit.apply(.startOver, shift: false)
    #expect(fit.model.session.screenCornerShape(.topRight)?.radius == 71)
    #expect(try Data(contentsOf: url) == bytes)
    fit.model.perform(.escape)
    fit.model.perform(fitKey(for: try #require(FitSession.quitActions.first { $0.action == "Start over" })))
    #expect(step.leaves == 0 && fit.model.session.stage == .screenCorners)
    #expect(try Data(contentsOf: url) == bytes, "starting over from the quit card writes nothing")
    #expect(try files(in: step.folder) == [seedFileName(macKey)])
  }

  /// With no seed there is no file to save the corners into, and no notch nobody fitted is made into one: back home,
  /// nothing written.
  @Test @MainActor func screenCornersWithNoSeedLeavesAtOnceAndWritesNothing() throws {
    let step = try Step()
    step.controller.start(display: display(), at: .screenCorners)
    #expect(step.leaves == 1)
    #expect(step.controller.fit == nil)
    try step.expectNothingWritten()
  }

  /// With no seed the person is not asked for a handle only to be sent home.
  @Test @MainActor func screenCornersWithNoSeedDoesNotAskForAHandle() throws {
    _ = NSApplication.shared
    let folder = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    var asked = 0
    let controller = AppController(
      seeds: folder,
      handle: {
        asked += 1
        return "tester"
      }, showsWindows: false, reading: { _ in (nil, false) }, notifications: NotificationCenter())
    var leaves = 0
    controller.onLeave = { leaves += 1 }
    controller.start(display: display(), at: .screenCorners)
    #expect(leaves == 1 && asked == 0)
  }

  /// Esc in the Review of Screen corners run alone asks first, as the corners would be lost: a second Esc leaves with
  /// the seed as it was.
  @Test @MainActor func escInTheScreenCornersReviewAsksThenLeavesWritingNothing() throws {
    let step = try Step()
    try step.seedFirst()
    step.controller.start(display: display(), at: .screenCorners)
    let fit = try step.fit
    try returnToReview(fit)
    #expect(fit.handle(try keyEvent(code: 53, characters: "\u{1b}")))
    #expect(step.leaves == 0 && fit.model.session.confirmingCancel)
    #expect(fit.handle(try keyEvent(code: 53, characters: "\u{1b}")))
    #expect(step.leaves == 1)
    #expect(step.controller.fit == nil)
    try step.expectNothingWritten()
  }

  /// The Review of Screen corners run alone lists Save corners, and its Home button asks first.
  @Test @MainActor func theScreenCornersReviewOffersSaveCornersAndHome() throws {
    let step = try Step()
    try step.seedFirst()
    step.controller.start(display: display(), at: .screenCorners)
    let fit = try step.fit
    try returnToReview(fit)
    let card = ReviewCard(session: fit.model.session, context: fit.model.review)
    #expect(card.keys == [KeyHint(keys: "⌫", action: "Back"), KeyHint(keys: "⏎", action: "Save corners")])
    let home = try #require(card.actions.last)
    #expect(home == KeyHint(keys: "esc", action: "Home"))
    fit.model.perform(fitKey(for: home))
    #expect(fit.model.session.confirmingCancel && step.leaves == 0)
    try step.expectNothingWritten()
  }

  /// A seed that is there is replaced only after a second Return, and the one it replaced is kept beside it.
  @Test @MainActor func theFirstReturnInTheReviewWritesNothing() throws {
    let step = try Step()
    try step.seedFirst()
    step.controller.start(display: display(), at: .screenCorners)
    let fit = try step.fit
    try returnToReview(fit)
    fit.apply(.lock, shift: false)
    #expect(fit.model.session.confirmingReplace && step.leaves == 0)
    try step.expectNothingWritten()
  }

  /// Return until the Review, nudging each screen corner so Return asks nothing.
  @MainActor private func returnToReview(_ fit: FitWindowController) throws {
    for _ in 0..<20 where fit.model.session.stage != .review {
      if fit.model.session.stage == .screenCorners { fit.apply(.right, shift: false) }
      fit.apply(.lock, shift: false)
    }
    #expect(fit.model.session.stage == .review)
  }

  /// A fit left for home removes the screen, activation and space observers it added, as the app stays open.
  @Test @MainActor func leavingAStepRemovesTheFitsObservers() throws {
    let step = try Step()
    step.controller.start(display: display(), at: .box)
    let fit = try step.fit
    fit.observeScreenChanges()
    #expect(fit.observers.count == 3)
    #expect(fit.handle(try keyEvent(code: 53, characters: "\u{1b}")))
    #expect(fit.handle(try keyEvent(code: 53, characters: "\u{1b}")))
    #expect(step.leaves == 1)
    #expect(fit.observers.isEmpty)
  }

  /// Return until the fit closes, nudging each screen corner so Return asks nothing.
  @MainActor private func returnThroughReview(_ fit: FitWindowController, _ step: Step) throws {
    for _ in 0..<20 where step.controller.fit != nil {
      if fit.model.session.stage == .screenCorners { fit.apply(.right, shift: false) }
      fit.apply(.lock, shift: false)
    }
  }
}
