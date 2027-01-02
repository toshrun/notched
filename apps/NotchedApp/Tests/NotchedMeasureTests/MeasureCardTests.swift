import AppKit
import Foundation
import NotchFit
import NotchFitCore
import NotchedCore
import NotchedMac
import Rigging
import SwiftUI
import Testing

@testable import NotchedMeasure

/// Holds a check's wait until released, so a test reads the card while it says Checking.
private actor CheckGate {
  private var released = false
  private var waiting: [CheckedContinuation<Void, Never>] = []

  func wait() async {
    if released { return }
    await withCheckedContinuation { waiting.append($0) }
  }

  func release() {
    released = true
    for w in waiting { w.resume() }
    waiting = []
  }
}

/// The Measure tab as one card (#254): the states the drawings give, worked out from the model as the view draws them
/// and the keyboard reads them.
@MainActor
struct MeasureCardTests {
  private static let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

  /// Runs `body` with defaults of its own, empty, inside a storage root of its own.
  private func withRootAndDefaults(_ body: @MainActor (UserDefaults) async throws -> Void) async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("measure-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    try await Storage.$rootOverride.withValue(dir) { @MainActor in
      let suite = "NotchedMeasureTests.card.\(UUID().uuidString)"
      let defaults = try #require(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      try await body(defaults)
    }
  }

  /// A model of the made-up Mac at `framebuffer`, with a hand fit saved when `fitted`, its check landed unless `gate`
  /// holds it.
  private func model(
    _ defaults: UserDefaults, framebuffer: (Int, Int) = (3024, 1964), fitted: Bool = true, gate: CheckGate? = nil
  ) async throws -> AppModel {
    if fitted { try Storage.saveSeed(try MadeUpMac.handFit()) }
    let reading = BuiltInReading(
      facts: MadeUpMac.facts(framebuffer: framebuffer), screen: NSScreen.screens.first, space: MadeUpMac.space)
    let wait: @Sendable (ContinuousClock.Instant) async -> Void = { _ in await gate?.wait() }
    // the caller's storage root
    let model = AppModel(
      defaults: defaults, readDisplay: { reading }, notifications: NotificationCenter(), checkMinimum: .zero,
      checkWait: wait)
    if gate == nil { await model.checkTask?.value }
    await model.offerTask?.value
    return model
  }

  private func titles(_ buttons: [CardButton<MeasureAction>]) -> [String] { buttons.map(\.title) }

  // MARK: ready

  /// With a saved hand fit and nothing set, the card is ready: two chips, Display ready and Hand fit, the one line, and
  /// Start, working, on Return.
  @Test(.enabled(if: hasAScreen, "a ready display needs a screen"))
  func readyWithASavedHandFitAndEmptySettingsShowsStartAndTwoChips() async throws {
    try await withRootAndDefaults { defaults in
      let model = try await model(defaults)
      defer { model.close() }
      let card = MeasureCardState(model: model)
      #expect(card.face == .ready)
      #expect(
        card.chips == [
          MeasureChip(text: "Display ready", icon: .tick, tint: .passed),
          MeasureChip(text: "Hand fit", icon: .tick, tint: .handFit),
        ])
      #expect(card.tag == MeasureChip(text: "Optional", tint: .unselected))
      #expect(card.line == "About 90 minutes, in a dark room.")
      let start = try #require(card.buttons.last)
      #expect(titles(card.buttons) == ["Start"] && start.primary && start.works, "\(card.buttons)")
      #expect(card.action(isReturn: true, characters: nil) == .start)
      #expect(card.offersDetails)
    }
  }

  /// With no outline the card says to fit the notch, Start is dimmed, and Fit notch is Return's; pressing it asks the
  /// step for the fit.
  @Test func noOutlineShowsFitTheNotchFirstAndFitNotchOnReturn() async throws {
    try await withRootAndDefaults { defaults in
      // held on Checking, so no display problem shows, with or without a screen
      let gate = CheckGate()
      let model = try await model(defaults, fitted: false, gate: gate)
      defer { model.close() }
      var asked = 0
      model.onFitNotch = { asked += 1 }
      let card = MeasureCardState(model: model)
      #expect(card.face == .noOutline && card.line == "Fit the notch first.")
      #expect(titles(card.buttons) == ["More", "Start", "Fit notch"])
      #expect(card.buttons.map(\.works) == [true, false, true] && card.buttons.map(\.primary) == [false, false, true])
      let pressed = try #require(card.action(isReturn: true, characters: nil))
      #expect(pressed == .fitNotch)
      MeasureActions(model: model).perform(pressed)
      #expect(asked == 1, "Fit notch asks for the fit")
      await gate.release()
    }
  }

  // MARK: display

  /// A display problem shows its chip at the title's right, its sentence in red and Check again on Return and C; its
  /// row's button is the one that fixes it, and Settings opens Displays settings.
  @Test func aDisplayProblemShowsItsChipSentenceAndFix() async throws {
    try await withRootAndDefaults { defaults in
      let model = try await model(defaults, framebuffer: (3456, 2234))
      defer { model.close() }
      #expect(model.displayCheck == .problem(.wrongSize))
      let card = MeasureCardState(model: model)
      #expect(card.face == .problem(.wrongSize))
      #expect(card.tag == MeasureChip(text: "Wrong size", icon: .cross, tint: .failed))
      #expect(card.line == "Set the display to its default size to carry on." && card.lineIsProblem)
      #expect(card.action(isReturn: true, characters: nil) == .checkAgain)
      #expect(card.action(isReturn: false, characters: "c") == .checkAgain)
      #expect(DisplayProblem.wrongSize.short == "Use the default size.")
      #expect(MeasureAction.fixing(.wrongSize) == .openSettings && DisplayFix.openSettings.title == "Settings")
      #expect(MeasureAction.fixing(.noDisplay) == .checkAgain && MeasureAction.fixing(.colourProfile) == .openSettings)
      var opened = 0
      MeasureActions(model: model, openSettings: { opened += 1 }).perform(.fixing(.wrongSize))
      #expect(opened == 1, "Settings opens Displays settings")
    }
  }

  /// While a check runs the display's chip says Checking with the cyan ring, turning, or still under Reduce Motion;
  /// once it lands, the result.
  @Test(.enabled(if: hasAScreen, "a ready display needs a screen"))
  func theCheckingChipShowsWhileCheckingAndTheResultAfter() async throws {
    try await withRootAndDefaults { defaults in
      let gate = CheckGate()
      let model = try await model(defaults, gate: gate)
      defer { model.close() }
      let checking = MeasureCardState(model: model)
      #expect(checking.chips.first == MeasureChip(text: "Checking", icon: .ring, tint: .display, spinning: true))
      let still = MeasureCardState(model: model, reduceMotion: true)
      #expect(still.chips.first == MeasureChip(text: "Checking", icon: .ring, tint: .display, spinning: false))
      await gate.release()
      await model.checkTask?.value
      #expect(MeasureCardState(model: model).chips.first?.text == "Display ready")
      #expect(MeasureChip.display(.ready, inRow: true, reduceMotion: false).text == "Ready")
    }
  }

  // MARK: Details

  /// Details open: the rows stand for the chips, the line says the eye and the distance, and More joins Start; the
  /// Display row's facts hide the rest, with Check again, keyless, at the bottom.
  @Test(.enabled(if: hasAScreen, "a ready display needs a screen"))
  func detailsShowTheRowsAndTheDisplaysFacts() async throws {
    try await withRootAndDefaults { defaults in
      let model = try await model(defaults)
      defer { model.close() }
      let rows = MeasureCardState(model: model, details: .rows)
      #expect(rows.chips.isEmpty && rows.line == "About 90 minutes in a dark room, one eye open, 50cm from the screen.")
      #expect(titles(rows.buttons) == ["More", "Start"])
      let facts = MeasureCardState(model: model, details: .facts)
      #expect(facts.line == nil && titles(facts.buttons) == ["Check again"] && facts.buttons.first?.key == nil)
      #expect(facts.action(isReturn: true, characters: nil) == nil, "no filled button under the facts")
      #expect(
        displayFactLines(model.facts, colourProfile: model.space?.name) == [
          "Mac17,2 · panel 3024×1964px · mode 3024×1964px",
          "Reported notch 185.000×32.000pt at x 663.500 · Color LCD",
        ])
    }
  }

  /// Each row's chip: where the outline came from, and the glass.
  @Test func theRowsChipsSayWhereTheOutlineCameFromAndTheGlass() throws {
    func seed(_ method: MeasurementMethod) throws -> Profile {
      let contour = ReportFixture.evenStart.map { ContourVertex(x: $0.x, y: $0.y, sigma: nil) }
      return try Profile(
        id: "s", key: MadeUpMac.key, fingerprint: Fingerprint(reportedNotch: nil, scale: 2), contour: contour,
        status: .seed, scope: .device,
        measurements: [Measurement(method: method, version: "0.1.0", date: "2026-12-31", contributor: "t")]
      ).sealed()
    }
    #expect(MeasureChip.outline(try seed(.handFit)) == MeasureChip(text: "Hand fit", icon: .tick, tint: .handFit))
    #expect(MeasureChip.outline(try seed(.probe)).text == "Probe")
    #expect(MeasureChip.outline(try seed(.rowMask)).text == "Imported")
    #expect(MeasureChip.outline(nil).text == "Not fitted")
    #expect(MeasureChip.glass(.glossy) == MeasureChip(text: "Glossy", icon: .tick, tint: .glass))
    #expect(MeasureChip.glass(.nanoTexture).text == "Nano-texture")
  }

  // MARK: More

  /// More: the probe's card with Import seed, Probe a file and Run probe on Return, Show target under it, and Back on
  /// Backspace.
  @Test(.enabled(if: hasAScreen, "a ready display needs a screen"))
  func moreHasItsButtonsAndBack() async throws {
    try await withRootAndDefaults { defaults in
      let model = try await model(defaults)
      defer { model.close() }
      let more = MeasureCardState(model: model, more: true)
      #expect(more.face == .more && more.title == "More ways to measure" && more.tag == nil)
      #expect(more.boxes.map(\.line).first == "Run probe: yes or no about a blinking dot. Fitting by hand is quicker.")
      #expect(
        more.boxes.map { titles($0.buttons) } == [["Import seed", "Probe a file", "Run probe"], ["Show target"]])
      #expect(more.boxes.flatMap(\.buttons).allSatisfy { $0.works })
      #expect(more.back?.title == "Back" && more.back?.keycap == "⌫")
      #expect(more.action(isReturn: true, characters: nil) == .runProbe)
      #expect(more.action(isReturn: false, characters: "⌫") == .back)
    }
  }

  // MARK: sessions

  /// Between blocks: Continue on Return; while the display differs, the problem's chip and sentence, Check again on C,
  /// and Continue dimmed; once back, Display ready.
  @Test func theBetweenBlocksCardFollowsTheDisplayChange() async throws {
    try await withRootAndDefaults { defaults in
      let gate = CheckGate()
      let model = try await model(defaults, gate: gate)
      defer { model.close() }
      model.activity = .betweenBlocks(next: 2)
      let fine = MeasureCardState(model: model)
      #expect(
        fine.face == .betweenBlocks(next: 2) && fine.tag == MeasureChip(text: "Between blocks", tint: .unselected))
      #expect(fine.boxes.map(\.line) == ["Continue with block 2."])
      #expect(fine.action(isReturn: true, characters: nil) == .continueSession)
      model.displayChange = .mode(from: "3024×1964 px", to: "3456×2234 px")
      let changed = MeasureCardState(model: model)
      #expect(changed.tag == MeasureChip(text: "Wrong size", icon: .cross, tint: .failed))
      let box = try #require(changed.boxes.first)
      #expect(box.line == "Set the display to its default size to carry on." && box.isProblem)
      #expect(titles(box.buttons) == ["Check again", "Continue"] && box.buttons.map(\.works) == [true, false])
      #expect(changed.action(isReturn: true, characters: nil) == nil, "Continue waits for the display")
      #expect(changed.action(isReturn: false, characters: "c") == .checkAgain)
      #expect(!changed.offersDetails && changed.note == nil)
      model.displayChange = nil
      model.displayBack = true
      let back = MeasureCardState(model: model)
      #expect(back.tag?.text == "Display ready" && back.action(isReturn: true, characters: nil) == .continueSession)
      model.activity = .idle
      await gate.release()
    }
  }

  /// An unfinished session is offered on a card of its own: where it stopped, Start over on R and Continue on Return;
  /// one that cannot carry on leaves the ready card with its reason.
  @Test func theCarryOnCardHasStartOverAndContinue() async throws {
    try await withRootAndDefaults { defaults in
      let gate = CheckGate()
      let model = try await model(defaults, gate: gate)
      defer { model.close() }
      let log = Storage.sessions.appendingPathComponent("2026-12-27-1.jsonl")
      model.carryOn = .offered(url: log, block: 3, blocks: 8, answers: 1104, total: 2975)
      let card = MeasureCardState(model: model)
      #expect(card.face == .carryOn)
      let box = try #require(card.boxes.first)
      #expect(box.line == "The session of 2026-12-27 stopped in block 3 of 8, after 1,104 of 2,975 answers.")
      #expect(titles(box.buttons) == ["Start over", "Continue"] && box.buttons.first?.keycap == "R")
      model.carryOn = .notOffered(url: log, reason: "it was measured on another display")
      let not = MeasureCardState(model: model)
      #expect(
        not.face == .ready
          && not.note == "The session of 2026-12-27 cannot continue: it was measured on another display.")
      await gate.release()
    }
  }

  // MARK: Observer

  /// Change on the Observer row saves only a valid handle: an invalid one is refused with the reason, and the handle
  /// stays.
  @Test func changeOnObserverRefusesAnInvalidHandle() async throws {
    try await withRootAndDefaults { defaults in
      defaults.set(MadeUpMac.handle, forKey: "handle")
      let model = try await model(defaults, fitted: false)
      defer { model.close() }
      #expect(saveHandle("not a handle", to: model) == handleRefusal)
      #expect(model.handle == MadeUpMac.handle && defaults.string(forKey: "handle") == MadeUpMac.handle)
      #expect(saveHandle(" ana_2 ", to: model) == nil)
      #expect(model.handle == "ana_2" && defaults.string(forKey: "handle") == "ana_2")
    }
  }

  // MARK: words and type

  /// No state names a file, a path or NotchFit, and every number has its unit with no space.
  @Test func theCardsWordsNameNoFileNoPathAndNoNotchFit() async throws {
    try await withRootAndDefaults { defaults in
      let gate = CheckGate()
      let model = try await model(defaults, gate: gate)
      defer { model.close() }
      let log = Storage.sessions.appendingPathComponent("2026-12-27-1.jsonl")
      var words: [String] = []
      func read(_ card: MeasureCardState) {
        words += [card.title, card.line, card.note].compactMap { $0 } + card.chips.map(\.text)
        words += (card.tag.map { [$0.text] } ?? []) + card.boxes.map(\.line) + card.allButtons.map(\.title)
      }
      for details in [MeasureDetails.closed, .rows] { read(MeasureCardState(model: model, details: details)) }
      read(MeasureCardState(model: model, more: true))
      model.carryOn = .offered(url: log, block: 3, blocks: 8, answers: 1104, total: 2975)
      read(MeasureCardState(model: model))
      model.activity = .betweenBlocks(next: 2)
      read(MeasureCardState(model: model))
      model.activity = .idle
      model.seedKind = .notch
      #expect(words.count > 20)
      for w in words {
        #expect(!w.contains("NotchFit") && !w.contains(".json") && !w.contains("/"), "\(w)")
        #expect(w.range(of: #"\d (px|pt|cm|mm|s)\b"#, options: .regularExpression) == nil, "a spaced unit: \(w)")
      }
      await gate.release()
    }
  }

  /// No text on the card is under 11pt: every size MeasureCard.swift draws text at is one of the library's sizes of
  /// 11pt or more.
  @Test func noTextOnTheCardIsUnder11pt() throws {
    let source = try String(
      contentsOf: Self.root.appendingPathComponent("apps/NotchedApp/Sources/NotchedMeasure/MeasureCard.swift"),
      encoding: .utf8)
    let sizes: [String: Double] = [
      "caption": Size.caption, "secondary": Size.secondary, "body": Size.body, "heading": Size.heading,
      "title": Size.title,
    ]
    let used = source.matches(of: #/size: (?:box\.explains \? )?Size\.(\w+)(?: : Size\.(\w+))?/#).flatMap {
      [String($0.1)] + ($0.2.map { [String($0)] } ?? [])
    }
    #expect(used.count >= 8, "the card's text sizes are read: \(used)")
    for name in used {
      let size = try #require(sizes[name], "Size.\(name) is not a text size")
      #expect(size >= 11, "Size.\(name) is \(size)pt")
    }
    #expect(!source.contains(".font(Look."), "every text takes a size the test reads")
    #expect(source.firstMatch(of: #/size: \d/#) == nil, "no text at a size of its own")
    #expect(sizes.values.min() == 11)
  }

  // MARK: window

  /// The step's own window is 640pt wide on Measure and 760pt on Report and Inspector, each as high as its card,
  /// following each tab as it changes.
  @Test(.enabled(if: hasAScreen, "the step's window needs a screen"))
  func theWindowIs640OnMeasureAnd760OnReportAndInspector() async throws {
    _ = NSApplication.shared
    try await withRootAndDefaults { defaults in
      let step = MeasureStep(defaults: defaults, notifications: NotificationCenter())
      step.show()
      defer { step.leave() }
      // the step's own window: another test's step may show one of the same title meanwhile
      let window = try #require(NSApp.windows.first { $0.delegate === step })
      let model = try #require(step.model)
      /// The window's content size once it has followed its content, waited for up to two seconds.
      @MainActor func settled(width: Double) async throws -> NSSize {
        for _ in 0..<100 {
          window.contentView?.layoutSubtreeIfNeeded()
          if abs(window.contentRect(forFrameRect: window.frame).width - width) < 0.5 { break }
          try await Task.sleep(for: .milliseconds(20))
        }
        return window.contentRect(forFrameRect: window.frame).size
      }
      let measure = try await settled(width: 640)
      #expect(abs(measure.width - 640) < 0.5 && measure.height < 620, "Measure: \(measure)")
      for tab in [MeasureWindowTab.report, .inspector] {
        model.windowTab = tab
        let size = try await settled(width: 760)
        #expect(abs(size.width - 760) < 0.5, "\(tab): \(size)")
        // no sessions: the Report is as high as its empty card, with no band under it
        if tab == .report { #expect(size.height < 400, "the empty Report: \(size)") }
      }
      model.windowTab = .measure
      let back = try await settled(width: 640)
      #expect(abs(back.width - 640) < 0.5 && abs(back.height - measure.height) < 0.5, "Measure again: \(back)")
    }
  }

  /// The step's own window cannot be made smaller than its content: it is not resizable, so no drag cuts the card off,
  /// and on every tab it is as big as its content asks, inside the screen (146.1).
  @Test(.enabled(if: hasAScreen, "the step's window needs a screen"))
  func theWindowCannotBeMadeSmallerThanItsContent() async throws {
    _ = NSApplication.shared
    try await withRootAndDefaults { defaults in
      let step = MeasureStep(defaults: defaults, notifications: NotificationCenter())
      step.show()
      defer { step.leave() }
      let window = try #require(NSApp.windows.first { $0.delegate === step })
      let model = try #require(step.model)
      #expect(!window.styleMask.contains(.resizable), "a person cannot drag the window smaller than its card")
      #expect(window.titlebarAppearsTransparent && window.titleVisibility == .hidden)
      for tab in MeasureWindowTab.allCases {
        model.windowTab = tab
        let content = try #require(window.contentView)
        var size = NSSize.zero
        var asked = NSSize.zero
        for _ in 0..<100 {
          content.layoutSubtreeIfNeeded()
          size = window.contentRect(forFrameRect: window.frame).size
          asked = MeasureStep.clamped(window, content: content.fittingSize)
          if abs(size.width - tab.width) < 0.5 && abs(size.height - asked.height) < 0.5 { break }
          try await Task.sleep(for: .milliseconds(20))
        }
        #expect(abs(size.width - tab.width) < 0.5, "\(tab): \(size)")
        #expect(size.height >= asked.height - 0.5, "\(tab): the window is \(size), its content asks \(asked)")
        let visible = try #require(window.screen?.visibleFrame)
        #expect(window.frame.height <= visible.height + 0.5, "\(tab): the window is taller than the screen")
      }
    }
  }

  /// The real window takes the tab and button keys: ⌘1, ⌘2 and ⌘3 show Measure, Report and Inspector; on the Report ↓
  /// moves down the list, L exports the logs, and Return presses the violet Reduce; on the Inspector Return opens a
  /// profile.
  @Test(.enabled(if: hasAScreen, "the step's window needs a screen"))
  func theRealWindowTakesTheTabAndButtonKeys() async throws {
    _ = NSApplication.shared
    try await withRootAndDefaults { defaults in
      let logs = ["2026-12-19-1.jsonl", "2026-12-18-1.jsonl"].map { Storage.sessions.appendingPathComponent($0) }
      try Storage.ensure()
      for log in logs { try Data("not a trial log\n".utf8).write(to: log) }
      let step = MeasureStep(defaults: defaults, notifications: NotificationCenter())
      step.show()
      defer { step.leave() }
      let window = try #require(NSApp.windows.first { $0.delegate === step })
      let model = try #require(step.model)
      // no panel opens and no log is reduced: the test records what the keys ask for
      final class Asked { var folder = 0, profile = 0, reduced: [[URL]] = [] }
      let asked = Asked()
      model.chooseLogsFolder = {
        asked.folder += 1
        return nil
      }
      model.chooseProfile = {
        asked.profile += 1
        return nil
      }
      model.reduceLogs = { _ in .failed("line 1: not a trial log") }
      /// Presses `characters` with `modifiers` in the window, and lets the window's content catch up.
      @MainActor func press(
        _ characters: String, keyCode: UInt16 = 0, _ modifiers: NSEvent.ModifierFlags = []
      ) async throws -> Bool {
        window.contentView?.layoutSubtreeIfNeeded()
        let event = try #require(
          NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false,
            keyCode: keyCode))
        let taken = window.performKeyEquivalent(with: event)
        for _ in 0..<5 { await Task.yield() }
        return taken
      }
      for tab in [MeasureWindowTab.report, .inspector, .measure] {
        #expect(try await press(String(tab.key), .command), "⌘\(tab.key) is taken")
        #expect(model.windowTab == tab, "⌘\(tab.key) shows \(tab)")
      }

      #expect(try await press("2", .command))
      let names = { model.selected.map(\.lastPathComponent).sorted() }
      #expect(names() == [logs[0].lastPathComponent], "the newest session is selected")
      let down = String(Character(UnicodeScalar(NSDownArrowFunctionKey)!))
      #expect(try await press(down, keyCode: 125, [.function, .numericPad]), "↓ is taken")
      #expect(names() == [logs[1].lastPathComponent], "↓ moves down the list")
      #expect(try await press("l", keyCode: 37), "L is taken")
      #expect(asked.folder == 1, "L asks where to export the logs")
      #expect(try await press("\r", keyCode: 36), "Return is taken")
      for _ in 0..<50 where model.reductions.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
      #expect(
        model.reductions.keys.map { $0.map(\.lastPathComponent) } == [[logs[1].lastPathComponent]],
        "Return reduces the selected session")

      #expect(try await press("3", .command))
      #expect(try await press("\r", keyCode: 36), "Return is taken")
      #expect(asked.profile == 1, "Return asks for a profile to open")
    }
  }
}
