import AppKit
import Foundation
import NotchFitCore
import NotchedCore
import NotchedMac
import NotchedMeasure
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
  var started: [(DisplayFacts, Stage)] = []
  var measureStarts: [Bool] = []
  var measure = MeasureHistory.none
  var broughtToFront = 0
  private(set) var router: AppRouter!

  init(_ verdict: DisplayVerdict = .ready(display())) throws {
    folder = try temporaryFolder()
    self.verdict = verdict
    router = AppRouter(
      readHome: { [unowned self] in
        HomeState.read(
          verdict: self.verdict, seeds: folder, macOS: "macOS 26.2", published: [], measure: self.measure)
      },
      showHome: { [unowned self] in
        shown.append($0)
        placements.append($1)
      }, hideHome: { [unowned self] in hidden += 1 },
      startStep: { [unowned self] in started.append(($0, $1)) },
      bringToFront: { [unowned self] in broughtToFront += 1 },
      startMeasure: { [unowned self] in measureStarts.append($0) })
  }

  deinit { try? FileManager.default.removeItem(at: folder) }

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
    #expect(h.started.map(\.1) == [.box] && h.started.first?.0 == display())
    // the step saves a seed, then leaves: home shows it
    _ = try saveSeed(try seed("2026-12-20"), in: h.folder)
    h.router.leave()
    #expect(h.shown.count == 2 && h.notchRow == StepRow(step: .notchOutline, state: "done", date: "2026-12-20"))
    h.router.run(.screenCorners)
    #expect(h.started.map(\.1) == [.box, .screenCorners])
  }

  /// Measure is a step like the others: home hides while it runs, the fit starts nothing, and leaving comes home, read
  /// again, so a session it began shows there.
  @Test @MainActor func measureOpensItsWindowAndEveryWayOutComesHome() throws {
    let h = try Harness()
    h.router.launch()
    h.router.run(.measure)
    #expect(h.router.screen == .step(.measure))
    #expect(h.hidden == 1 && h.started.isEmpty && h.measureStarts == [false])
    h.measure = MeasureHistory(lastDate: "2026-12-27")
    h.router.leave()
    #expect(h.shown.count == 2 && h.placements == [.front, .front])
    guard case .home(let state) = h.router.screen, case .steps(_, let rows) = state.content else {
      Issue.record("home does not show the steps")
      return
    }
    #expect(rows.first { $0.step == .measure } == StepRow(step: .measure, state: "done", date: "2026-12-27"))
  }

  /// Fit notch from Measure starts the notch fit on the display Measure ran on; leaving the fit, every way, opens
  /// Measure again instead of home, and a later fit from home still comes home.
  @Test @MainActor func fitNotchFromMeasureComesBackToMeasure() throws {
    let h = try Harness()
    h.router.launch()
    h.router.fitFromMeasure()
    #expect(h.started.isEmpty, "only Measure running can ask for the fit")
    h.router.run(.measure)
    h.router.fitFromMeasure()
    #expect(h.router.screen == .step(.notchOutline))
    #expect(h.started.map(\.1) == [.box] && h.started.first?.0 == display())
    #expect(h.hidden == 1 && h.shown.count == 1, "home stays hidden")
    h.router.leave()
    #expect(h.router.screen == .step(.measure) && h.measureStarts == [false, false])
    #expect(h.shown.count == 1, "not home")
    h.router.leave()
    #expect(h.shown.count == 2, "Measure left: home")
    h.router.run(.notchOutline)
    h.router.leave()
    #expect(h.shown.count == 3 && h.measureStarts == [false, false], "a fit from home comes home")
  }

  /// A session that stopped before its last answer: the step's button goes on with it, and the home screen says so.
  @Test @MainActor func aSavedSessionIsContinuedFromHome() throws {
    let h = try Harness()
    h.measure = MeasureHistory(
      lastDate: "2026-12-27", unfinished: SavedSession(date: "2026-12-27", completed: 12, total: 80))
    h.router.launch()
    h.router.run(.measure)
    #expect(h.measureStarts == [true])
  }

  @Test @MainActor func measureRunsNothingOnABlockedHome() throws {
    let h = try Harness(.noBuiltInDisplay)
    h.router.launch()
    h.router.run(.measure)
    #expect(h.measureStarts.isEmpty && h.hidden == 0 && h.started.isEmpty)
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
    #expect(h.router.screen == .step(.notchOutline) && h.started.map(\.1) == [.box])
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
    #expect(h.shown.count == 1 && h.started.map(\.1) == [.box])
  }

  @Test @MainActor func otherLinksAreIgnored() throws {
    let h = try Harness()
    h.router.launch()
    for link in ["notched://check", "notched://", "https://fit", "fit://notched"] {
      h.router.open(try #require(URL(string: link)))
    }
    #expect(h.started.isEmpty && h.broughtToFront == 0)
  }

  @Test func theLinkIsNotchedFit() throws {
    #expect(AppLink(try #require(URL(string: "notched://fit"))) == .fit)
    #expect(AppLink(try #require(URL(string: "NOTCHED://FIT"))) == .fit)
    #expect(AppLink(try #require(URL(string: "notched://corners"))) == nil)
    #expect(AppLink(try #require(URL(string: "other://fit"))) == nil)
  }

  /// The app's own wiring: a step run from home starts the fit, and leaving it comes back home.
  @Test @MainActor func theAssembledAppComesHomeFromTheFit() throws {
    _ = NSApplication.shared
    let folder = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    // Screen corners saves into the seed, so it runs only with one
    _ = try saveSeed(try seed("2026-12-01"), in: folder)
    let controller = AppController(
      seeds: folder, handle: { _ in "tester" }, showsWindows: false, reading: { _ in (nil, false) },
      notifications: NotificationCenter())
    var shown = 0
    var measureStarts: [Bool] = []
    let router = assemble(
      controller: controller, startMeasure: { measureStarts.append($0) },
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
    // the saved card's "Open in Notched Measure" runs the step from home
    controller.onOpenMeasure()
    #expect(router.screen == .step(.measure) && measureStarts == [false])
  }
}

@Suite struct HomeKeyTests {
  private let steps = HomeState.Content.steps(display(), HomeStep.allCases.map { StepRow(step: $0, state: "") })
  private let blocked = HomeState.Content.blocked(.noBuiltInDisplay)

  /// The page's table numbers the steps 1 to 5, with 3 the edge check's, which the app has not yet.
  @Test func aStepsKeyRunsIt() {
    #expect(homeKeyAction(keyCode: 18, characters: "1", content: steps) == .run(.notchOutline))
    #expect(homeKeyAction(keyCode: 19, characters: "2", content: steps) == .run(.screenCorners))
    #expect(homeKeyAction(keyCode: 20, characters: "3", content: steps) == nil)
    #expect(homeKeyAction(keyCode: 21, characters: "4", content: steps) == .run(.measure))
    #expect(homeKeyAction(keyCode: 23, characters: "5", content: steps) == .run(.results))
  }

  /// Esc always quits; Return presses the filled button: Fit outline, Displays settings on a scaled display, and Quit
  /// where Quit is the next step: no notch, which nothing on this Mac changes. With the lid closed the next step is
  /// opening it.
  @Test func escQuitsAndReturnPressesTheFilledButton() {
    let noNotch = HomeState.Content.blocked(.noNotch)
    let scaled = HomeState.Content.blocked(.scaled)
    for content in [steps, blocked, noNotch, scaled] {
      #expect(homeKeyAction(keyCode: 53, characters: "\u{1b}", content: content) == .quit, "\(content)")
    }
    #expect(homeKeyAction(keyCode: 36, characters: "\r", content: steps) == .run(.notchOutline))
    #expect(homeKeyAction(keyCode: 36, characters: "\r", content: blocked) == nil)
    #expect(homeKeyAction(keyCode: 36, characters: "\r", content: scaled) == .openSettings)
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
    #expect(HomeStep.allCases.map(\.key) == ["1", "2", "4", "5"])
    #expect(HomeStep.allCases.map(\.stage) == [.box, .screenCorners, nil, nil])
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

  /// The Measure window's ⌘W, and the editing keys of its handle and path fields, which the old app's menu gave.
  @Test @MainActor func theMenuHasCloseWindowAndTheEditingKeys() throws {
    let items = makeAppMenu().items.compactMap(\.submenu).flatMap(\.items)
    func key(_ title: String) -> String? { items.first { $0.title == title }?.keyEquivalent }
    #expect(key("Close Window") == "w" && key("Copy") == "c" && key("Paste") == "v" && key("Cut") == "x")
    #expect(key("Select All") == "a" && key("Undo") == "z")
    #expect(items.first { $0.title == "Copy" }?.action == #selector(NSText.copy(_:)))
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
