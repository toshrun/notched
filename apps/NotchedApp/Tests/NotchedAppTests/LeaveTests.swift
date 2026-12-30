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
    controller = AppController(seeds: folder, handle: { handle }, showsWindows: false, notifications: centre)
    controller.onLeave = { [unowned self] in leaves += 1 }
  }

  deinit { try? FileManager.default.removeItem(at: folder) }

  var fit: FitWindowController { get throws { try #require(controller.fit, "the fit is open") } }
}

/// Leaving a step returns home, once, and writes nothing unsaved: every way out of the fit, started at Box and at
/// Screen corners.
@Suite(.serialized) struct LeaveTests {
  @Test(arguments: [Stage.box, .screenCorners])
  @MainActor func escTwiceLeavesOnceAndWritesNothing(_ stage: Stage) throws {
    let step = try Step()
    step.controller.start(display: display(), at: stage)
    let fit = try step.fit
    #expect(fit.model.session.stage == stage)
    _ = fit.model.session.press(.left)
    #expect(fit.handle(try keyEvent(code: 53, characters: "\u{1b}")))
    #expect(step.leaves == 0, "the first Esc asks")
    #expect(fit.handle(try keyEvent(code: 53, characters: "\u{1b}")))
    #expect(step.leaves == 1)
    #expect(step.controller.fit == nil)
    #expect(try files(in: step.folder).isEmpty)
  }

  @Test(arguments: [Stage.box, .screenCorners])
  @MainActor func theHomeButtonLeavesOnceAndWritesNothing(_ stage: Stage) throws {
    let step = try Step()
    step.controller.start(display: display(), at: stage)
    let fit = try step.fit
    // what the HUD's Home button and then the card's Home button call
    let quit = try #require(fit.model.session.hud.actions.last)
    #expect(quit.action == "Home")
    fit.model.perform(fitKey(for: quit))
    #expect(fit.model.session.confirmingCancel && step.leaves == 0)
    let confirm = try #require(FitSession.quitActions.first { $0.action == "Home" })
    fit.model.perform(fitKey(for: confirm))
    #expect(step.leaves == 1)
    #expect(try files(in: step.folder).isEmpty)
  }

  @Test @MainActor func aDeclinedHandleLeavesBeforeTheFitOpens() throws {
    let step = try Step(handle: nil)
    step.controller.start(display: display())
    #expect(step.leaves == 1)
    #expect(step.controller.fit == nil)
    #expect(try files(in: step.folder).isEmpty)
  }

  /// A stage the fit cannot start at, as Screen corners on a screen with no rounded corner, opens no fit: it leaves
  /// once, writing nothing, rather than run a fit from Box under the step's name.
  @Test @MainActor func aStageTheFitCannotStartAtLeavesOnceAndWritesNothing() throws {
    let step = try Step()
    step.controller.start(display: display(), at: .corners)
    #expect(step.leaves == 1)
    #expect(step.controller.fit == nil, "no fit opens")
    #expect(try files(in: step.folder).isEmpty)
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
    #expect(try files(in: step.folder).isEmpty)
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

  /// Screen corners run alone fitted no notch, and no file holds screen corners: Return through its Review leaves once
  /// and writes nothing, so no seed is made from a box nobody fitted.
  @Test @MainActor func returnThroughTheScreenCornersReviewLeavesOnceAndWritesNothing() throws {
    let step = try Step()
    step.controller.start(display: display(), at: .screenCorners)
    let fit = try step.fit
    try returnThroughReview(fit, step)
    #expect(step.leaves == 1)
    #expect(step.controller.fit == nil)
    #expect(step.controller.toast == nil)
    #expect(try files(in: step.folder).isEmpty)
  }

  /// The Review of Screen corners run alone saves nothing, so Esc leaves it at once, with no question, writing nothing.
  @Test @MainActor func escInTheScreenCornersReviewLeavesAtOnce() throws {
    let step = try Step()
    step.controller.start(display: display(), at: .screenCorners)
    let fit = try step.fit
    try returnToReview(fit)
    #expect(fit.handle(try keyEvent(code: 53, characters: "\u{1b}")))
    #expect(step.leaves == 1)
    #expect(step.controller.fit == nil)
    #expect(try files(in: step.folder).isEmpty)
  }

  /// The Review of Screen corners run alone shows one Home, filled, that Return and Esc both press: ⏎ is not listed
  /// apart from it, and a click on it leaves at once, writing nothing.
  @Test @MainActor func theScreenCornersReviewHasOneHomeThatLeaves() throws {
    let step = try Step()
    step.controller.start(display: display(), at: .screenCorners)
    let fit = try step.fit
    try returnToReview(fit)
    let card = ReviewCard(session: fit.model.session, context: fit.model.review)
    #expect(card.keys == [KeyHint(keys: "⌫", action: "Back")])
    let home = try #require(card.actions.last, "the filled button is the rightmost")
    #expect(home == KeyHint(keys: "⏎ esc", action: "Home"))
    #expect(card.actions.filter { $0.action == "Home" }.count == 1)
    fit.model.perform(fitKey(for: home))
    #expect(step.leaves == 1)
    #expect(try files(in: step.folder).isEmpty)
  }

  /// A seed file already there stays as it is: Screen corners run alone, then Return through its Review, leaves once
  /// with that file the only one, unchanged, and no copy of it made. The file's bytes are not a seed, so the fit does
  /// not start from it (reading a real seed is slow in a debug build); its being there is what counts.
  @Test @MainActor func theScreenCornersRunAloneLeavesASavedSeedAsItIs() throws {
    let step = try Step()
    let seed = step.folder.appendingPathComponent(seedFileName(macKey))
    let saved = Data("a seed saved before".utf8)
    try saved.write(to: seed)
    step.controller.start(display: display(), at: .screenCorners)
    let fit = try step.fit
    #expect(fit.model.session.replacesSeed, "the fit knows a seed is there")
    try returnThroughReview(fit, step)
    #expect(step.leaves == 1)
    #expect(try files(in: step.folder) == [seedFileName(macKey)])
    #expect(try Data(contentsOf: seed) == saved)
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
