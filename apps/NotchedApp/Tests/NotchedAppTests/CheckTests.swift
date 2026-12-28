import AppKit
import CoreGraphics
import Foundation
import NotchFitCore
import NotchedCore
import NotchedMac
import NotchedProfiles
import Rigging
import SwiftUI
import Testing

@testable import NotchFit
@testable import NotchedApp

private func keyEvent(code: UInt16, characters: String) throws -> NSEvent {
  try #require(
    NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
      characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
}

/// A Mac17,2 display with a key no profile is published for.
func displayWithoutProfile() -> DisplayFacts {
  let known = display()
  var key = macKey
  key.displayProduct += 1
  return DisplayFacts(
    displayID: known.displayID, isMain: true, isBuiltIn: true, name: known.name, key: key,
    fingerprint: known.fingerprint, geometry: known.geometry)
}

/// What a run reads and counts, shared with the closures the controller is given.
@MainActor final class CheckSurroundings {
  var displays: [DisplayFacts]
  var handlesAsked = 0
  /// Runs while the handle prompt is open, to change the world under it.
  var whileAsking: () -> Void = {}
  var leaves = 0
  init(_ displays: [DisplayFacts]) { self.displays = displays }
}

/// The edge check run by a controller whose windows are made and never shown, over displays the test sets, saving into
/// folders of its own. It counts the times it leaves and the handles it asks for.
@MainActor final class CheckRun {
  let seeds: URL
  let checks: URL
  let around: CheckSurroundings
  let controller: AppController

  init(displays: [DisplayFacts] = [display()], handle: String? = "tester", date: String = "2026-12-22") throws {
    _ = NSApplication.shared
    seeds = try temporaryFolder()
    checks = try temporaryFolder()
    let around = CheckSurroundings(displays)
    self.around = around
    controller = AppController(
      seeds: seeds,
      handle: {
        around.handlesAsked += 1
        around.whileAsking()
        return handle
      }, showsWindows: false, checks: checks, readDisplays: { around.displays }, date: { date })
    controller.onLeave = { around.leaves += 1 }
  }

  deinit {
    try? FileManager.default.removeItem(at: seeds)
    try? FileManager.default.removeItem(at: checks)
  }

  var leaves: Int { around.leaves }
  var records: [String] { ((try? files(in: checks)) ?? []).filter { $0.hasSuffix(".check.json") } }

  /// The check window, which a test that gets this far has opened.
  var window: CheckWindowController { get throws { try #require(controller.checking, "the check is open") } }

  /// Marks every segment fits, from the line to the summary.
  func markEverythingFits() throws {
    let w = try window
    w.apply(.confirm)
    while w.model.marking.phase == .marking { w.apply(.fits) }
    try #require(w.model.marking.phase == .summary)
  }
}

@Suite struct CheckKeyMapTests {
  @Test @MainActor func theKeysThatMarkAndMove() throws {
    let expected: [(UInt16, String, CheckKey)] = [
      (3, "f", .fits), (45, "n", .doesNotFit), (5, "g", .gap), (4, "h", .hidden), (2, "d", .doubled),
      (1, "s", .step), (49, " ", .skip), (51, "", .back), (36, "\r", .confirm), (76, "\r", .confirm),
      (53, "", .escape), (0, "a", .other), (123, "", .other),
    ]
    for (code, characters, key) in expected {
      #expect(CheckWindowController.key(for: try keyEvent(code: code, characters: characters)) == key, "\(code)")
    }
    #expect(CheckWindowController.key(for: try keyEvent(code: 3, characters: "F")) == .fits)
  }
}

@Suite(.serialized) struct CheckWindowTests {
  @Test @MainActor func theWindowIsTheWholePanelInPoints() throws {
    #expect(
      CheckWindowController.frame(of: display().geometry) == CGRect(x: 0, y: 0, width: 1512, height: 982))
  }

  /// The picture is one image pixel on one panel pixel, opaque, with nothing resampled.
  @Test @MainActor func theLineIsOneImagePixelPerPanelPixelWithNoInterpolation() throws {
    let run = try CheckRun()
    run.controller.startCheck(CheckOptions())
    let window = try run.window
    let layer = window.picture
    #expect(layer.magnificationFilter == .nearest && layer.minificationFilter == .nearest)
    #expect(abs(layer.contentsScale - display().geometry.scale) < 1e-6)
    #expect(abs(layer.frame.width * layer.contentsScale - 3024) < 1e-6)
    #expect(abs(layer.frame.height * layer.contentsScale - 1964) < 1e-6)
    window.redraw()
    let contents = try #require(layer.contents)
    #expect(CFGetTypeID(contents as CFTypeRef) == CGImage.typeID)
    let image = contents as! CGImage  // swiftlint:disable:this force_cast
    #expect(image.width == 3024 && image.height == 1964)
  }

  /// The window's own picture changes when the segment being marked does: the next segment is the one highlighted.
  @Test @MainActor func theSegmentBeingMarkedIsTheOneHighlightedInTheWindowsPicture() throws {
    let run = try CheckRun()
    run.controller.startCheck(CheckOptions())
    let window = try run.window
    func drawn() throws -> Data {
      window.redraw()
      let image = try #require(window.picture.contents) as! CGImage  // swiftlint:disable:this force_cast
      return try #require(image.dataProvider?.data as Data?)
    }
    let looking = try drawn()
    #expect(try drawn() == looking, "nothing changed, nothing redrawn")
    window.apply(.confirm)
    let first = try drawn()
    #expect(first != looking)
    window.apply(.fits)
    #expect(try drawn() != first)
  }
}

/// Marking, saving, and leaving the check: the criteria of the edge check as the window runs them.
@Suite(.serialized) struct CheckCourseTests {
  /// Return in the summary writes the record, once, with the marks and the date, naming the profile drawn; the profile's
  /// file is never touched, and Return or Esc afterwards leaves.
  @Test @MainActor func returnInTheSummarySavesTheRecordAndEscThenLeaves() throws {
    let run = try CheckRun()
    run.controller.startCheck(CheckOptions())
    let window = try run.window
    #expect(run.around.handlesAsked == 1 && window.model.marking.phase == .looking)
    try run.markEverythingFits()
    #expect(run.records.isEmpty, "nothing is written before Return in the summary")
    window.apply(.confirm)
    let name = try #require(run.records.first)
    let id = try publishedProfile().id
    #expect(run.records.count == 1 && name == "\(id).2026-12-22.tester.check.json")
    guard case .saved(let path) = window.model.result else {
      Issue.record("no result: \(String(describing: window.model.result))")
      return
    }
    #expect(path.hasSuffix(name))
    let bytes = try Data(contentsOf: run.checks.appendingPathComponent(name))
    let report = validateVisualCheck(bytes: [UInt8](bytes))
    let record = try #require(report.record)
    #expect(report.ok && record.style == .crisp && record.handle == "tester" && record.mode.native)
    #expect(record.profileID == id && record.display == macKey)
    #expect(record.segments.allSatisfy { $0.result == .fits } && !record.segments.isEmpty)
    #expect(record.osBuild == kernelOSBuild())
    #expect(run.leaves == 0, "the result shows until it is closed")
    window.apply(.other)
    #expect(run.leaves == 0)
    window.apply(.escape)
    #expect(run.leaves == 1 && run.controller.checking == nil)
    #expect(run.records.count == 1, "leaving writes nothing more")
  }

  /// Esc asks once; any other key goes on; a second Esc leaves with no record, and a skipped segment is saved as not
  /// checked.
  @Test @MainActor func escapeAsksOnceAndASecondOneLeavesWithNothingSaved() throws {
    let run = try CheckRun()
    run.controller.startCheck(CheckOptions())
    let window = try run.window
    window.apply(.confirm)
    window.apply(.fits)
    window.apply(.escape)
    #expect(window.model.marking.confirmingCancel && run.leaves == 0 && window.model.marking.markedCount == 1)
    window.apply(.fits)
    #expect(!window.model.marking.confirmingCancel && run.leaves == 0, "a key goes on")
    #expect(window.model.marking.markedCount == 1, "the key that went on marked nothing")
    window.apply(.escape)
    window.apply(.escape)
    #expect(run.leaves == 1 && run.controller.checking == nil && run.records.isEmpty)
  }

  @Test @MainActor func theCardsCloseButtonPressesEscapeAsksOnceAndThenCloses() throws {
    let run = try CheckRun()
    run.controller.startCheck(CheckOptions())
    let window = try run.window
    window.model.perform(.escape)
    #expect(window.model.marking.confirmingCancel && run.leaves == 0)
    window.model.perform(.escape)
    #expect(run.leaves == 1 && run.records.isEmpty)
  }

  @Test @MainActor func aSkippedSegmentIsSavedAsNotChecked() throws {
    let run = try CheckRun()
    run.controller.startCheck(CheckOptions())
    let window = try run.window
    window.apply(.confirm)
    let segments = window.model.marking.segments
    try #require(segments.count > 2)
    window.apply(.fits)
    window.apply(.skip)
    window.apply(.doesNotFit)
    window.apply(.gap)
    while window.model.marking.phase == .marking { window.apply(.fits) }
    window.apply(.confirm)
    let name = try #require(run.records.first)
    let record = try #require(
      validateVisualCheck(bytes: [UInt8](try Data(contentsOf: run.checks.appendingPathComponent(name)))).record)
    #expect(record.segments[0] == VisualCheckEntry(segment: segments[0], result: .fits))
    #expect(record.segments[1] == VisualCheckEntry(segment: segments[1], result: .notChecked))
    #expect(record.segments[2] == VisualCheckEntry(segment: segments[2], result: .doesNotFit, misfit: .gap))
  }

  /// A record already there is never replaced: a second check on the day takes the next number.
  @Test @MainActor func aSecondCheckOfTheDayKeepsTheFirstRecord() throws {
    let run = try CheckRun()
    for _ in 0..<2 {
      run.controller.startCheck(CheckOptions())
      try run.markEverythingFits()
      try run.window.apply(.confirm)
      try run.window.apply(.confirm)
    }
    #expect(run.records.count == 2 && run.records.contains { $0.hasSuffix(".tester.2.check.json") })
  }

  /// The mode changes while the check runs: it stops, home returns, and no record is written, however far it had got.
  @Test @MainActor func aModeChangeDuringTheCheckStopsItAndSavesNothing() throws {
    let run = try CheckRun()
    run.controller.startCheck(CheckOptions())
    try run.markEverythingFits()
    run.around.displays = [display(mode: (3600, 2338), points: (1800, 1169))]
    run.controller.checkDisplaysChanged()
    #expect(run.leaves == 1 && run.controller.checking == nil && run.records.isEmpty)
    // the same display told again does nothing more
    run.controller.checkDisplaysChanged()
    #expect(run.leaves == 1)
  }

  /// The mode changes while the handle prompt is open: the line drawn for the old mode is never shown.
  @Test @MainActor func aModeChangeWhileTheHandlePromptIsOpenShowsNoLine() throws {
    let run = try CheckRun()
    run.around.whileAsking = { run.around.displays = [display(mode: (3600, 2338), points: (1800, 1169))] }
    run.controller.startCheck(CheckOptions())
    #expect(run.around.handlesAsked == 1 && run.leaves == 1 && run.controller.checking == nil && run.records.isEmpty)
  }

  /// A window that was never shown never unhides the cursor, so the hide and unhide counts stay balanced.
  @Test @MainActor func closingAWindowThatWasNeverShownLeavesTheCursorAlone() throws {
    let run = try CheckRun()
    run.controller.startCheck(CheckOptions())
    let window = try run.window
    #expect(!window.cursorHidden)
    window.close()
    #expect(!window.cursorHidden)
  }

  /// A change that no notification announced still saves nothing false: Return re-reads the display first.
  @Test @MainActor func returnAfterAModeChangeNoOneAnnouncedStillSavesNothing() throws {
    let run = try CheckRun()
    run.controller.startCheck(CheckOptions())
    try run.markEverythingFits()
    let window = try run.window
    run.around.displays = [display(mode: (3600, 2338), points: (1800, 1169))]
    window.apply(.confirm)
    #expect(run.leaves == 1 && run.controller.checking == nil && run.records.isEmpty)
    #expect(window.model.result == nil)
  }

  @Test @MainActor func theBuiltInDisplayGoingAwayStopsTheCheckToo() throws {
    let run = try CheckRun()
    run.controller.startCheck(CheckOptions())
    run.around.displays = []
    run.controller.checkDisplaysChanged()
    #expect(run.leaves == 1 && run.records.isEmpty)
  }

  @Test @MainActor func aDisplayChangeWithNoCheckRunningDoesNothing() throws {
    let run = try CheckRun()
    run.controller.checkDisplaysChanged()
    #expect(run.leaves == 0)
  }

  /// The glow line is for finding the outline, never for judging: nothing is marked, nothing is saved, and no handle is
  /// asked for a record that will not be made.
  @Test @MainActor func aGlowCheckMarksNothingAndSavesNothing() throws {
    let run = try CheckRun()
    run.controller.startCheck(CheckOptions(style: .glow))
    let window = try run.window
    #expect(window.model.style == .glow && !window.model.image.forJudging)
    #expect(run.around.handlesAsked == 0)
    window.apply(.fits)
    window.apply(.doesNotFit)
    window.apply(.skip)
    #expect(window.model.marking.markedCount == 0 && window.model.marking.phase == .looking)
    window.apply(.confirm)
    #expect(run.leaves == 1 && run.controller.checking == nil && run.records.isEmpty)
    #expect(window.model.result == nil)
  }

  @Test @MainActor func aDeclinedHandleLeavesWithNothingDrawnOrSaved() throws {
    let run = try CheckRun(handle: nil)
    run.controller.startCheck(CheckOptions())
    #expect(run.leaves == 1 && run.controller.checking == nil && run.controller.card == nil && run.records.isEmpty)
  }
}

/// A check that cannot run shows a card that says why, draws nothing, saves nothing, and leaves when it closes.
@Suite(.serialized) struct CheckCardTests {
  @MainActor private func expectCard(_ run: CheckRun, _ title: String) throws {
    #expect(run.controller.cardEdge?.title == title, "\(String(describing: run.controller.cardEdge?.title))")
    #expect(run.controller.checking == nil, "nothing is drawn")
    #expect(run.controller.card != nil, "a card is shown")
    #expect(run.records.isEmpty && run.around.handlesAsked == 0)
    #expect(run.leaves == 0)
    run.controller.closeCard()
    #expect(run.leaves == 1 && run.controller.card == nil && run.records.isEmpty)
  }

  @Test @MainActor func aScaledModeShowsItsCardAndSavesNothing() throws {
    let run = try CheckRun(displays: [display(mode: (3600, 2338), points: (1800, 1169))])
    run.controller.startCheck(CheckOptions())
    try expectCard(run, "Switch to the default size")
  }

  @Test @MainActor func aMacWithNoProfileShowsItsCardAndSavesNothing() throws {
    let run = try CheckRun(displays: [displayWithoutProfile()])
    run.controller.startCheck(CheckOptions())
    try expectCard(run, "No profile to check")
  }

  @Test @MainActor func noBuiltInDisplayAnUnknownProfileAndAForeignOneEachShowACard() throws {
    let none = try CheckRun(displays: [])
    none.controller.startCheck(CheckOptions())
    try expectCard(none, "No built-in display")
    let unknown = try CheckRun()
    unknown.controller.startCheck(CheckOptions(profile: "no-such-profile"))
    try expectCard(unknown, "The edge check cannot run")
    let external = try CheckRun(
      displays: [display()].map { d in
        DisplayFacts(
          displayID: d.displayID, isMain: true, isBuiltIn: false, name: "External", key: d.key,
          fingerprint: d.fingerprint, geometry: d.geometry)
      })
    external.controller.startCheck(CheckOptions())
    try expectCard(external, "No built-in display")
  }

  @Test @MainActor func theCardNamesTheModeAndTheProfileItCouldNotFind() throws {
    let scaled = EdgeCase.checkScaled("display mode 3600x2338 is scaled")
    #expect(scaled.opensDisplaySettings && scaled.body.contains("3600x2338"))
    let key = EdgeCase.checkNoProfile(macKey)
    #expect(key.body.contains("Mac17,2") && key.body.contains("3024×1964") && !key.opensDisplaySettings)
    #expect(EdgeCase.checkProblem("--style is soft; use crisp or glow").body.contains("crisp or glow"))
    #expect(EdgeCase.checkNoOSBuild.title.contains("OS build") && !EdgeCase.checkNoOSBuild.body.contains("unknown"))
  }

  /// A link whose query the app cannot read shows its reason and writes nothing.
  @Test @MainActor func aRefusedLinkShowsItsReasonAndSavesNothing() throws {
    let run = try CheckRun()
    run.controller.refuseCheck("--style is soft; use crisp or glow")
    #expect(run.controller.cardEdge?.body == "--style is soft; use crisp or glow")
    try expectCard(run, "The edge check cannot run")
  }
}

/// The record from the app's own step and the one from the command's link are the same file, byte for byte, apart from
/// the time they carry.
@Suite(.serialized) struct CheckRecordsAgreeTests {
  @MainActor private func recordBytes(
    start: (AppRouter) throws -> Void, date: String
  ) throws -> (name: String, bytes: Data) {
    let run = try CheckRun(date: date)
    let controller = run.controller
    let router = assemble(
      controller: controller,
      readHome: { HomeState.read(verdict: .ready(display()), seeds: run.seeds, macOS: "macOS 26.2") },
      showHome: { _, _ in }, hideHome: {}, bringToFront: {})
    router.launch()
    try start(router)
    try run.markEverythingFits()
    try run.window.apply(.confirm)
    let name = try #require(run.records.first)
    try run.window.apply(.confirm)
    guard case .home = router.screen else {
      Issue.record("the router is at \(router.screen), not home")
      return (name, Data())
    }
    return (name, try Data(contentsOf: run.checks.appendingPathComponent(name)))
  }

  /// The command's link names the checks folder, so it is the one place this run differs; the check there saves under
  /// the same name with the same bytes.
  @Test @MainActor func theStepAndTheLinkSaveTheSameRecord() throws {
    let fromStep = try recordBytes(start: { $0.run(.edgeCheck) }, date: "2026-12-22")
    let folder = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    // the link as `notched check` builds it; the run's own checks folder is replaced by the one it names
    let link = CheckOptions(checks: folder.path).link
    let run = try CheckRun(date: "2026-12-22")
    let router = assemble(
      controller: run.controller,
      readHome: { HomeState.read(verdict: .ready(display()), seeds: run.seeds, macOS: "macOS 26.2") },
      showHome: { _, _ in }, hideHome: {}, bringToFront: {})
    router.launch()
    router.open(link)
    try run.markEverythingFits()
    try run.window.apply(.confirm)
    let name = try #require(try files(in: folder).first)
    #expect(try files(in: folder).count == 1 && run.records.isEmpty, "the link's folder holds it")
    let fromLink = try Data(contentsOf: folder.appendingPathComponent(name))
    #expect(name == fromStep.name)
    #expect(fromLink == fromStep.bytes)
  }

  /// Apart from the time: two days later the files differ in the date and the digest sealing it, and nowhere else.
  @Test @MainActor func twoRecordsOfDifferentDaysDifferOnlyInTheDateAndItsDigest() throws {
    let a = try recordBytes(start: { $0.run(.edgeCheck) }, date: "2026-12-22")
    let b = try recordBytes(start: { $0.open(CheckOptions().link) }, date: "2026-12-23")
    func plain(_ data: Data) throws -> [String: JSONValue] {
      var object = try #require(try JSONValue.parse([UInt8](data)).objectValue)
      object["date"] = nil
      object["digest"] = nil
      return object
    }
    #expect(a.bytes != b.bytes)
    #expect(try plain(a.bytes) == plain(b.bytes))
    #expect(a.name.contains("2026-12-22") && b.name.contains("2026-12-23"))
  }
}

/// The check's cards drawn offscreen, so a broken layout shows in a test.
@Suite(.serialized) struct CheckRenderTests {
  @MainActor private func model(_ options: CheckOptions = CheckOptions()) throws -> CheckModel {
    let run = try CheckRun()
    run.controller.startCheck(options)
    let m = try run.window.model
    withExtendedLifetime(run) {}
    return m
  }

  @MainActor private func size(_ view: some View) -> CGSize { NSHostingView(rootView: view).fittingSize }

  @Test @MainActor func theCardIsFiveHundredTwentyWideAndFitsEveryPhase() throws {
    let m = try model()
    var heights: [Double] = []
    func measure() { heights.append(size(CheckCard(model: m)).height) }
    #expect(abs(size(CheckCard(model: m)).width - 520) < 0.5)
    measure()
    _ = m.marking.press(.confirm)
    measure()
    _ = m.marking.press(.doesNotFit)
    measure()
    _ = m.marking.press(.step)
    while m.marking.phase == .marking { _ = m.marking.press(.fits) }
    measure()
    m.result = .saved(path: "~/Library/Application Support/Notched/checks/x.check.json")
    measure()
    m.result = .failed(reason: "cannot write /nowhere/x.check.json")
    measure()
    m.result = nil
    _ = m.marking.press(.escape)
    measure()
    for h in heights { #expect(h > 120 && h < 800, "\(h) pt") }
  }

  @Test @MainActor func theCardHasItsXAtThePaddingInFromTheTopAndTheRight() throws {
    let m = try model()
    var found: [CardPart: CGRect] = [:]
    let host = NSHostingView(rootView: CheckCard(model: m).onPreferenceChange(CardFrames.self) { found = $0 })
    host.frame = CGRect(origin: .zero, size: host.fittingSize)
    let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    let close = try #require(found[.close])
    #expect(abs(close.minY - NotchCard.padding) < 0.01)
    #expect(abs(host.frame.width - close.maxX - NotchCard.padding) < 0.01)
  }

  @Test @MainActor func aGlowCardSaysItIsNotForJudging() throws {
    let glow = try model(CheckOptions(style: .glow))
    #expect(edgeCheckStyleLabel(glow.style).contains("not for judging"))
    #expect(!edgeCheckStyleLabel(try model().style).contains("not for judging"))
  }

  @Test @MainActor func aLabelStandsByEachUnmeasuredCornerAndNoneByAMeasuredOne() throws {
    let m = try model()
    #expect(m.labels.count == m.image.unmeasuredCorners.count)
    #expect(m.labels.map(\.corner) == m.image.unmeasuredCorners)
    let width = size(CornerLabel(label: try #require(m.labels.first))).width
    #expect(abs(width - 190) < 0.5)
  }

  @Test @MainActor func theWholeScreenLaysOutWithTheCardInTheMiddle() throws {
    let m = try model()
    let renderer = ImageRenderer(
      content: CheckRootView(model: m).frame(width: 1512, height: 982).background(Palette.stage))
    renderer.scale = 1
    let image = try #require(renderer.cgImage)
    #expect(image.width == 1512 && image.height == 982)
  }
}
