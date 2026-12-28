import AppKit
import Foundation
import NotchFitCore
import NotchedCore
import NotchedMac
import Testing

@testable import NotchFit
@testable import NotchedApp

/// A router over a home screen read from a folder of its own, recording what it shows and starts.
@MainActor private final class Harness {
  let folder: URL
  var verdict: DisplayVerdict
  var shown: [HomeState] = []
  var placements: [HomePlacement] = []
  var hidden = 0
  var started: [StepStart] = []
  var checkDisplayChanges = 0
  var broughtToFront = 0
  private(set) var router: AppRouter!

  init(_ verdict: DisplayVerdict = .ready(display())) throws {
    folder = try temporaryFolder()
    self.verdict = verdict
    router = AppRouter(
      readHome: { [unowned self] in
        HomeState.read(verdict: self.verdict, seeds: folder, macOS: "macOS 26.2", published: [])
      },
      showHome: { [unowned self] in
        shown.append($0)
        placements.append($1)
      }, hideHome: { [unowned self] in hidden += 1 },
      startStep: { [unowned self] in started.append($0) }, bringToFront: { [unowned self] in broughtToFront += 1 },
      checkDisplaysChanged: { [unowned self] in checkDisplayChanges += 1 })
  }

  deinit { try? FileManager.default.removeItem(at: folder) }

  /// The stages the fit was started at.
  var stages: [Stage] {
    started.compactMap {
      if case .fit(_, let stage) = $0 { stage } else { nil }
    }
  }

  var notchRow: StepRow? {
    guard case .home(let state) = router.screen, case .steps(_, let rows) = state.content else { return nil }
    return rows.first
  }
}

@Suite struct RouterTests {
  @Test @MainActor func homeThenAStepThenHomeReadAgain() throws {
    let h = try Harness()
    h.router.launch()
    #expect(h.shown.count == 1 && h.notchRow == StepRow(step: .notchOutline, state: "not done yet"))
    h.router.run(.notchOutline)
    #expect(h.router.screen == .step(.notchOutline))
    #expect(h.hidden == 1)
    #expect(h.started == [.fit(display(), .box)])
    // the step saves a seed, then leaves: home shows it
    _ = try saveSeed(try seed("2026-12-20"), in: h.folder)
    h.router.leave()
    #expect(h.shown.count == 2 && h.notchRow == StepRow(step: .notchOutline, state: "done", date: "2026-12-20"))
    h.router.run(.screenCorners)
    #expect(h.stages == [.box, .screenCorners])
  }

  @Test @MainActor func leavingWhenNoStepRunsDoesNothing() throws {
    let h = try Harness()
    h.router.launch()
    h.router.leave()
    #expect(h.shown.count == 1)
  }

  @Test @MainActor func aBlockedHomeRunsNoStep() throws {
    let h = try Harness(.noBuiltInDisplay)
    h.router.launch()
    h.router.run(.notchOutline)
    h.router.open(try #require(URL(string: "notched://fit")))
    #expect(h.started.isEmpty && h.hidden == 0)
  }

  @Test @MainActor func theDisplaysChangingReadsAShowingHomeAgain() throws {
    let h = try Harness(.noBuiltInDisplay)
    h.router.launch()
    h.verdict = .ready(display())
    h.router.displaysChanged()
    #expect(h.shown.count == 2 && h.notchRow == StepRow(step: .notchOutline, state: "not done yet"))
    h.router.run(.notchOutline)
    h.router.displaysChanged()
    #expect(h.shown.count == 2, "a step running is left alone")
  }

  /// Launching and coming back from a step bring home to the front; a display change redraws it in place, so it never
  /// takes the keyboard from the app in front, where Esc would quit Notched and 1 would start the fit.
  @Test @MainActor func onlyADisplayChangeRedrawsHomeInPlace() throws {
    let h = try Harness()
    h.router.launch()
    h.router.displaysChanged()
    h.router.run(.notchOutline)
    h.router.leave()
    h.router.displaysChanged()
    #expect(h.placements == [.front, .inPlace, .front, .inPlace])
  }

  @Test @MainActor func theFitLinkRunsTheFitFromHome() throws {
    let fit = try #require(URL(string: "notched://fit"))
    let h = try Harness()
    h.router.launch()
    h.router.open(fit)
    #expect(h.router.screen == .step(.notchOutline) && h.stages == [.box])
    #expect(h.broughtToFront == 1)
    // mid-step the step runs on, and the app still comes to the front
    h.router.open(fit)
    #expect(h.started.count == 1)
    #expect(h.broughtToFront == 2)
  }

  /// A link to a home that cannot run the fit still brings the app, and its card saying why, to the front.
  @Test @MainActor func theFitLinkToABlockedHomeBringsTheAppToTheFront() throws {
    let h = try Harness(.noBuiltInDisplay)
    h.router.launch()
    h.router.open(try #require(URL(string: "notched://fit")))
    #expect(h.started.isEmpty && h.broughtToFront == 1)
  }

  @Test @MainActor func theFitLinkBeforeHomeWaitsForIt() throws {
    let h = try Harness()
    h.router.open(try #require(URL(string: "notched://fit")))
    #expect(h.started.isEmpty && h.shown.isEmpty)
    h.router.launch()
    #expect(h.shown.count == 1 && h.stages == [.box])
  }

  @Test @MainActor func otherLinksAreIgnored() throws {
    let h = try Harness()
    h.router.launch()
    for link in ["notched://checks", "notched://", "https://fit", "https://check", "fit://notched"] {
      h.router.open(try #require(URL(string: link)))
    }
    #expect(h.started.isEmpty && h.broughtToFront == 0)
  }

  @Test func theLinksAreNotchedFitAndNotchedCheck() throws {
    #expect(AppLink(try #require(URL(string: "notched://fit"))) == .fit)
    #expect(AppLink(try #require(URL(string: "NOTCHED://FIT"))) == .fit)
    #expect(AppLink(try #require(URL(string: "notched://corners"))) == nil)
    #expect(AppLink(try #require(URL(string: "other://fit"))) == nil)
    #expect(AppLink(try #require(URL(string: "other://check"))) == nil)
  }

  /// The query of a check link is the command's options; a link with none is the defaults, and one the app cannot read
  /// is refused with its reason, never guessed at.
  @Test func aCheckLinkCarriesItsOptions() throws {
    #expect(AppLink(try #require(URL(string: "notched://check"))) == .check(CheckOptions()))
    #expect(AppLink(try #require(URL(string: "NOTCHED://CHECK"))) == .check(CheckOptions()))
    let options = CheckOptions(profile: "/p/my file.json", profiles: "/p", checks: "/c&d", style: .glow)
    #expect(AppLink(options.link) == .check(options))
    #expect(
      AppLink(try #require(URL(string: "notched://check?style=soft")))
        == .refusedCheck("--style is soft; use crisp or glow"))
    #expect(AppLink(try #require(URL(string: "notched://check?profile="))) == .refusedCheck("profile needs a value"))
  }

  @Test @MainActor func theHomeButtonRunsTheCheckWithTheDefaultOptions() throws {
    let h = try Harness()
    h.router.launch()
    h.router.run(.edgeCheck)
    #expect(h.router.screen == .step(.edgeCheck) && h.hidden == 1)
    #expect(h.started == [.check(CheckOptions())])
  }

  @Test @MainActor func theCheckLinkRunsTheCheckWithItsOptionsFromAnyHomeAndBringsTheAppForward() throws {
    let options = CheckOptions(profile: "mine", checks: "/c", style: .glow)
    for verdict in [DisplayVerdict.ready(display()), .noBuiltInDisplay, .scaled(display(mode: (3600, 2338)))] {
      let h = try Harness(verdict)
      h.router.launch()
      h.router.open(options.link)
      #expect(h.started == [.check(options)], "\(verdict)")
      #expect(h.router.screen == .step(.edgeCheck) && h.hidden == 1 && h.broughtToFront == 1)
    }
  }

  @Test @MainActor func theCheckLinkBeforeHomeWaitsForItAndOneMidStepChangesNothing() throws {
    let h = try Harness()
    h.router.open(CheckOptions(style: .glow).link)
    #expect(h.started.isEmpty && h.shown.isEmpty)
    h.router.launch()
    #expect(h.shown.count == 1 && h.started == [.check(CheckOptions(style: .glow))])
    h.router.open(CheckOptions().link)
    h.router.open(try #require(URL(string: "notched://fit")))
    #expect(h.started.count == 1 && h.broughtToFront == 3)
  }

  @Test @MainActor func aCheckLinkWithABadStyleStartsNothingButTheRefusal() throws {
    let h = try Harness()
    h.router.launch()
    h.router.open(try #require(URL(string: "notched://check?style=soft")))
    #expect(h.started == [.refusedCheck("--style is soft; use crisp or glow")])
    #expect(h.router.screen == .step(.edgeCheck))
  }

  /// A display change while the edge check runs is the check's to answer, and home stays hidden and unread.
  @Test @MainActor func aDisplayChangeDuringTheCheckIsToldToTheCheckAndNotToHome() throws {
    let h = try Harness()
    h.router.launch()
    h.router.run(.edgeCheck)
    h.router.displaysChanged()
    #expect(h.checkDisplayChanges == 1 && h.shown.count == 1)
    h.router.leave()
    h.router.displaysChanged()
    #expect(h.checkDisplayChanges == 1, "home is read again, not the check told")
    h.router.run(.notchOutline)
    h.router.displaysChanged()
    #expect(h.checkDisplayChanges == 1, "the fit is left alone")
  }

  /// The app's own wiring: a step run from home starts the fit, and leaving it comes back home.
  @Test @MainActor func theAssembledAppComesHomeFromTheFit() throws {
    _ = NSApplication.shared
    let folder = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let controller = AppController(seeds: folder, handle: { "tester" }, showsWindows: false)
    var shown = 0
    let router = assemble(
      controller: controller,
      readHome: { HomeState.read(verdict: .ready(display()), seeds: folder, macOS: "macOS 26.2", published: []) },
      showHome: { _, _ in shown += 1 }, hideHome: {}, bringToFront: {})
    router.launch()
    router.run(.screenCorners)
    let fit = try #require(controller.fit, "running a step starts the fit")
    #expect(fit.model.session.stage == .screenCorners)
    fit.apply(.escape, shift: false)
    fit.apply(.escape, shift: false)
    #expect(shown == 2)
    guard case .home = router.screen else {
      Issue.record("the router is at \(router.screen), not home")
      return
    }
  }
}

@Suite struct HomeKeyTests {
  private let steps = HomeState.Content.steps(display(), [])
  private let blocked = HomeState.Content.blocked(.noBuiltInDisplay)

  @Test func aStepsKeyRunsIt() {
    #expect(homeKeyAction(keyCode: 18, characters: "1", content: steps) == .run(.notchOutline))
    #expect(homeKeyAction(keyCode: 19, characters: "2", content: steps) == .run(.screenCorners))
    #expect(homeKeyAction(keyCode: 20, characters: "3", content: steps) == .run(.edgeCheck))
    #expect(homeKeyAction(keyCode: 21, characters: "4", content: steps) == nil)
  }

  /// Esc always quits; Return presses Quit only where Quit is the filled button: no notch, which nothing on this Mac
  /// changes. With the lid closed the next step is opening it, and a scaled display's is Displays settings.
  @Test func escQuitsAndReturnQuitsOnlyWhereQuitIsTheNextStep() {
    let noNotch = HomeState.Content.blocked(.noNotch)
    let scaled = HomeState.Content.blocked(.scaled)
    for content in [steps, blocked, noNotch, scaled] {
      #expect(homeKeyAction(keyCode: 53, characters: "\u{1b}", content: content) == .quit, "\(content)")
    }
    #expect(homeKeyAction(keyCode: 36, characters: "\r", content: steps) == nil)
    #expect(homeKeyAction(keyCode: 36, characters: "\r", content: blocked) == nil)
    #expect(homeKeyAction(keyCode: 36, characters: "\r", content: scaled) == nil)
    #expect(homeKeyAction(keyCode: 36, characters: "\r", content: noNotch) == .quit)
    #expect(homeKeyAction(keyCode: 76, characters: "\r", content: noNotch) == .quit)
    #expect([steps, blocked, noNotch, scaled].map(\.quitIsTheNextStep) == [false, false, true, false])
  }

  /// A key held down does nothing on home: Esc held to leave a step does not quit the app once home shows, and a held
  /// step key or Return runs nothing. The key event's own repeat flag is the one read.
  @Test func aHeldKeyDoesNothing() throws {
    let noNotch = HomeState.Content.blocked(.noNotch)
    #expect(homeKeyAction(keyCode: 53, characters: "\u{1b}", isRepeat: true, content: steps) == nil)
    #expect(homeKeyAction(keyCode: 18, characters: "1", isRepeat: true, content: steps) == nil)
    #expect(homeKeyAction(keyCode: 36, characters: "\r", isRepeat: true, content: noNotch) == nil)
    func esc(repeating: Bool) throws -> NSEvent {
      try #require(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
          characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: repeating, keyCode: 53))
    }
    #expect(homeKeyAction(for: try esc(repeating: true), content: steps) == nil)
    #expect(homeKeyAction(for: try esc(repeating: false), content: steps) == .quit)
  }

  @Test func aBlockedHomeRunsNothing() {
    #expect(homeKeyAction(keyCode: 18, characters: "1", content: blocked) == nil)
  }

  @Test func eachStepHasItsOwnKey() {
    #expect(HomeStep.allCases.map(\.key) == ["1", "2", "3"])
    #expect(HomeStep.allCases.map(\.stage) == [.box, .screenCorners, nil])
  }
}

@Suite struct LaunchTests {
  @Test func theOptionsAreTheHandleAndTheSeedsFolder() {
    let o = LaunchOptions(arguments: ["--handle", "ana", "--seeds", "/tmp/seeds"])
    #expect(o.handle == "ana" && o.seeds?.path == "/tmp/seeds")
    let none = LaunchOptions(arguments: ["-NSDocumentRevisionsDebugMode", "YES", "--seeds"])
    #expect(none.handle == nil && none.seeds == nil)
  }

  @Test @MainActor func commandQIsQuitNotched() throws {
    let item = try #require(makeAppMenu().items.first?.submenu?.items.first)
    #expect(item.title == "Quit Notched")
    #expect(item.keyEquivalent == "q" && item.keyEquivalentModifierMask.contains(.command))
    #expect(item.action == #selector(NSApplication.terminate(_:)))
  }

  /// The bundle's Info.plist: one app, Notched, in the Dock, answering `notched://`.
  @Test func theBundleIsNotchedInTheDockAndAnswersItsScheme() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("Resources/Info.plist")
    let plist = try #require(
      try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
    #expect(plist["CFBundleIdentifier"] as? String == "com.iamramtin.notched")
    #expect(plist["CFBundleExecutable"] as? String == "Notched")
    #expect(plist["CFBundleName"] as? String == "Notched")
    // no LSUIElement: the app shows in the Dock and has its menu
    #expect(plist["LSUIElement"] == nil)
    let types = try #require(plist["CFBundleURLTypes"] as? [[String: Any]])
    #expect(types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] } == ["notched"])
  }
}
