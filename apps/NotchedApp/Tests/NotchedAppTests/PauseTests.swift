import AppKit
import Foundation
import NotchFitCore
import NotchedCore
import NotchedMac
import Testing

@testable import NotchFit
@testable import NotchedApp

/// A fit whose screens the test sets, windows made and never shown.
@MainActor private final class Rig {
  let folder: URL
  /// The controller's own centre: a post here reaches this rig alone.
  let centre = NotificationCenter()
  let controller: AppController
  var screens: [DisplayFacts]
  var leaves = 0

  init(stage: Stage = .box, on fitted: DisplayFacts = display()) throws {
    _ = NSApplication.shared
    folder = try temporaryFolder()
    screens = [fitted]
    let box = Box()
    // Screen corners saves into a seed, so one is there; reading it back takes minutes in a debug build, so it is not
    if stage == .screenCorners { _ = try saveSeed(try seed("2026-12-01"), in: folder) }
    controller = AppController(
      seeds: folder, handle: { _ in "tester" }, showsWindows: false, reading: { _ in (nil, false) },
      displays: { box.screens }, notifications: centre)
    box.rig = self
    self.box = box
    controller.onLeave = { [unowned self] in leaves += 1 }
    controller.start(display: fitted, at: stage)
  }

  /// Hands the controller the rig's current screens.
  final class Box: @unchecked Sendable {
    weak var rig: Rig?
    @MainActor var screens: [DisplayFacts] { rig?.screens ?? [] }
  }
  var box: Box?

  deinit { try? FileManager.default.removeItem(at: folder) }

  func change(to screens: [DisplayFacts]) {
    self.screens = screens
    controller.displaysChanged()
  }
}

private let external = DisplayFacts(
  displayID: 0x7fff_ff02, isMain: false, isBuiltIn: false, name: "External", key: macKey,
  fingerprint: Fingerprint(reportedNotch: nil, scale: 1),
  geometry: DisplayGeometry(
    panelWidth: 3840, panelHeight: 2160, framebufferWidth: 3840, framebufferHeight: 2160, pointWidth: 1920,
    pointHeight: 1080))

@Suite(.serialized) struct PauseTests {
  @Test @MainActor func aScaledModePausesTheFitBehindTheScaledCard() throws {
    let rig = try Rig()
    _ = rig.controller.fit?.model.session.press(.left)
    rig.change(to: [display(mode: (3600, 2338), points: (1800, 1169))])
    #expect(rig.controller.fit?.isPaused == true)
    #expect(rig.controller.card != nil)
    #expect(rig.leaves == 0, "paused, not left")
    #expect(try files(in: rig.folder).isEmpty)
  }

  /// Return presses the scaled card's filled button, Open Displays Settings, not Close.
  @Test @MainActor func returnOnTheScaledCardOpensDisplaysSettings() throws {
    let rig = try Rig()
    rig.change(to: [display(mode: (3600, 2338), points: (1800, 1169))])
    #expect(try #require(rig.controller.card).onReturn != nil)
  }

  @Test @MainActor func thePauseCardHandsOutItsCardMenuCommandsAndTakesThemBack() throws {
    let rig = try Rig()
    let dismiss = NSMenuItem(title: "", action: #selector(CardCommands.dismissItem), keyEquivalent: "")
    let settings = NSMenuItem(title: "", action: #selector(CardCommands.openDisplaySettingsItem), keyEquivalent: "")
    rig.change(to: [display(mode: (3600, 2338), points: (1800, 1169))])
    #expect(CardCommands.shared.validateMenuItem(dismiss))
    #expect(CardCommands.shared.validateMenuItem(settings))
    rig.change(to: [display()])
    #expect(!CardCommands.shared.validateMenuItem(dismiss), "the card is gone, so are its commands")
    #expect(!CardCommands.shared.validateMenuItem(settings))
  }

  @Test @MainActor func openingDisplaySettingsFromThePauseCardKeepsThePausedFit() throws {
    let rig = try Rig()
    var opened: [URL] = []
    rig.controller.openURL = { opened.append($0) }
    rig.change(to: [display(mode: (3600, 2338), points: (1800, 1169))])
    CardCommands.shared.openDisplaySettingsItem()
    #expect(opened.count == 1)
    #expect(rig.controller.fit?.isPaused == true && rig.controller.card != nil)
    #expect(rig.leaves == 0)
    rig.change(to: [display()])
    #expect(rig.controller.fit?.isPaused == false, "the fit goes on at the same stage")
  }

  @Test @MainActor func theDefaultSizeAgainReturnsToTheSameStageWithTheSameValues() throws {
    let rig = try Rig(stage: .screenCorners)
    let fit = try #require(rig.controller.fit)
    _ = fit.model.session.press(.left)
    let before = fit.model.session
    rig.change(to: [display(mode: (3600, 2338), points: (1800, 1169))])
    rig.change(to: [display()])
    #expect(rig.controller.fit === fit)
    #expect(fit.isPaused == false)
    #expect(rig.controller.card == nil)
    #expect(fit.model.session.stage == before.stage)
    #expect(fit.model.session.fit == before.fit)
    #expect(rig.leaves == 0)
  }

  @Test @MainActor func aClosedLidPausesWithoutSavingAndOpeningItGoesOn() throws {
    let rig = try Rig()
    let fit = try #require(rig.controller.fit)
    rig.change(to: [])
    #expect(fit.isPaused)
    #expect(rig.leaves == 0)
    #expect(try files(in: rig.folder).isEmpty)
    rig.change(to: [display()])
    #expect(!fit.isPaused)
    #expect(rig.controller.fit === fit)
  }

  /// The real trigger: the system's screen-change notification, not a direct call.
  @Test @MainActor func theScreenChangeNotificationPausesTheFitAndLeavingStopsListening() throws {
    let rig = try Rig()
    let fit = try #require(rig.controller.fit)
    #expect(rig.controller.screenObserver != nil)
    rig.screens = []
    rig.centre.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
    #expect(fit.isPaused)
    rig.controller.closeCard()
    #expect(rig.controller.screenObserver == nil)
    let heard = rig.controller.screenChanges
    rig.screens = [display()]
    rig.centre.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
    #expect(rig.controller.screenChanges == heard)
    #expect(rig.controller.fit == nil && rig.controller.card == nil)
  }

  @Test @MainActor func keysDoNothingWhilePaused() throws {
    let rig = try Rig()
    let fit = try #require(rig.controller.fit)
    rig.change(to: [])
    let before = fit.model.session
    fit.apply(.right, shift: false)
    fit.apply(.escape, shift: false)
    #expect(fit.model.session.fit == before.fit)
    #expect(fit.model.session.confirmingCancel == before.confirmingCancel)
  }

  @Test @MainActor func anExternalDisplayComingOrGoingDoesNotDisturbTheFit() throws {
    let rig = try Rig()
    let fit = try #require(rig.controller.fit)
    rig.change(to: [display(), external])
    #expect(!fit.isPaused && rig.controller.card == nil)
    rig.change(to: [display()])
    #expect(!fit.isPaused && rig.controller.card == nil)
  }

  @Test @MainActor func closingThePauseCardLeavesOnceAndSavesNothing() throws {
    let rig = try Rig()
    rig.change(to: [])
    rig.controller.closeCard()
    #expect(rig.leaves == 1)
    #expect(rig.controller.fit == nil)
    #expect(try files(in: rig.folder).isEmpty)
  }

  @Test @MainActor func aScreenChangeThatAltersNothingLeavesAHoleFitRunning() throws {
    for model in ["Mac17,10", "MacBookAir10,1"] {
      let hole = holeFacts(model: model, rectangle: false)
      let rig = try Rig(stage: .place, on: hole)
      let fit = try #require(rig.controller.fit, "\(model)")
      #expect(rig.controller.screenObserver != nil, "a hole fit hears screen changes: \(model)")
      rig.change(to: [hole])
      rig.change(to: [hole, external])
      #expect(!fit.isPaused && rig.controller.card == nil, "\(model)")
    }
  }

  @Test @MainActor func aChangedModeOrAGoneDisplayPausesAHoleFitAndTheDisplayBackResumesIt() throws {
    let hole = holeFacts(model: "Mac17,10", rectangle: false)
    let rig = try Rig(stage: .place, on: hole)
    let fit = try #require(rig.controller.fit)
    rig.change(to: [holeFacts(model: "Mac17,10", rectangle: false, scaled: true)])
    #expect(fit.isPaused && rig.controller.card != nil)
    rig.change(to: [hole])
    #expect(!fit.isPaused && rig.controller.card == nil)
    rig.change(to: [])
    #expect(fit.isPaused && rig.controller.card != nil)
    #expect(rig.leaves == 0)
    #expect(try files(in: rig.folder).isEmpty)
  }

  @Test func holeAndNotchFitsPauseOnTheVerdictsTheyShare() {
    let d = display()
    let hole = holeFacts(model: "Mac17,10", rectangle: false)
    let other = holeFacts(model: "Mac17,10", rectangle: false, scaled: true)
    // a notch fit pauses where a hole fit is at home
    #expect(fitPause(verdict: .holeStated(hole), fitted: d)?.title == EdgeCase.noNotch.title)
    #expect(fitPause(verdict: .noNotch(hole), fitted: hole)?.title == EdgeCase.noNotch.title)
    #expect(fitPause(verdict: .holeStated(hole), fitted: hole, holeOnly: true) == nil)
    #expect(fitPause(verdict: .noNotch(hole), fitted: hole, holeOnly: true) == nil)
    // a hole fit pauses on a changed mode, whatever the verdict
    #expect(fitPause(verdict: .noNotch(other), fitted: hole, holeOnly: true)?.title == EdgeCase.scaled.title)
    #expect(fitPause(verdict: .scaled(other), fitted: hole, holeOnly: true)?.title == EdgeCase.scaled.title)
    #expect(
      fitPause(verdict: .noBuiltInDisplay, fitted: hole, holeOnly: true)?.title == EdgeCase.noBuiltInDisplay.title)
  }

  @Test func theVerdictsThatPauseAndTheOneThatDoesNot() {
    let d = display()
    #expect(fitPause(verdict: .ready(d), fitted: d) == nil)
    #expect(fitPause(verdict: .scaled(d), fitted: d)?.title == EdgeCase.scaled.title)
    #expect(fitPause(verdict: .noBuiltInDisplay, fitted: d)?.title == EdgeCase.noBuiltInDisplay.title)
    #expect(fitPause(verdict: .noNotch(d), fitted: d)?.title == EdgeCase.noNotch.title)
    #expect(fitPause(verdict: .noBuiltInDisplay, fitted: d)?.note.contains("kept") == true)
    // the same panel at another mode is not the fit's display, whatever the verdict says
    let other = display(mode: (3600, 2338), points: (1800, 1169))
    #expect(fitPause(verdict: .ready(other), fitted: d) != nil)
  }
}
