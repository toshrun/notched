import AppKit
import NotchedCore
import NotchedMac
import Testing

@testable import NotchedMeasure

/// A stage that keeps what a runner drew, in order, in place of the panel window.
@MainActor
final class RecordingStage: Stage {
  enum Drawn: Equatable {
    case shown, closed, blank
    case text(String)
    case stimulus(Stimulus)
    case ring(String)
    case hint(String)
    case placed(CGRect)
  }

  private(set) var drawn: [Drawn] = []

  func show() { drawn.append(.shown) }
  func close() { drawn.append(.closed) }
  func showStimulus(
    _ s: Stimulus, progress: Double?, text: String?, hint: String?, loud: Bool, layout: SubpixelLayout
  ) { drawn.append(.stimulus(s)) }
  func blank(progress: Double?) { drawn.append(.blank) }
  func showRing(at centre: Point<PanelPixels>?, radius: Double, text: String) { drawn.append(.ring(text)) }
  func showText(_ text: String) { drawn.append(.text(text)) }
  func showPointer(_ r: PixelRect?, color: CGColor) {}
  func setHint(_ hint: String, loud: Bool) { drawn.append(.hint(hint)) }
  func place(frame: CGRect) { drawn.append(.placed(frame)) }

  /// The text of the last card drawn, when the last thing drawn is a card.
  var card: String? {
    guard case .text(let t) = drawn.last else { return nil }
    return t
  }

  /// The last stimulus drawn, when the last thing drawn is one.
  var stimulus: Stimulus? {
    guard case .stimulus(let s) = drawn.last else { return nil }
    return s
  }
}

/// A display change under a probe, a session or a camera target: the card stops the drawing and the answers, and the
/// session carries on from the same trial once the display is back.
@MainActor
struct DisplayPauseTests {
  private static let key = ProfileKey(
    modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1, displayProduct: 1)
  private static let p3 = LinearDisplaySpace(screen: CGColorSpace(name: CGColorSpace.displayP3)!, name: "Display P3")!
  private static let frame = CGRect(x: 0, y: 0, width: 1512, height: 982)

  /// The changes of mode, scale and colour profile, each as `DisplayChange.change` names it.
  nonisolated static let changes: [DisplayChange] = [
    .mode(from: "3024×1964 px", to: "3456×2234 px"), .scale(from: "1512×982 pt", to: "1800×1169 pt"),
    .profile(from: "Display P3", to: "sRGB IEC61966-2.1"),
  ]

  /// A display's facts: the built-in one by default, at the panel's own size, main, at the origin.
  private static func facts(
    framebuffer: (Int, Int) = (3024, 1964), points: (Double, Double) = (1512, 982), origin: (Double, Double) = (0, 0),
    id: UInt32 = 1, isMain: Bool = true, isBuiltIn: Bool = true
  ) -> DisplayFacts {
    DisplayFacts(
      displayID: id, isMain: isMain, isBuiltIn: isBuiltIn, name: isBuiltIn ? "Built-in" : "External",
      key: isBuiltIn
        ? key
        : ProfileKey(
          modelIdentifier: "external", panelWidth: 2560, panelHeight: 1440, displayVendor: 2, displayProduct: 2),
      fingerprint: Fingerprint(reportedNotch: Rect(x: 662, y: 0, width: 188, height: 32), scale: 2),
      geometry: DisplayGeometry(
        panelWidth: isBuiltIn ? 3024 : 2560, panelHeight: isBuiltIn ? 1964 : 1440, framebufferWidth: framebuffer.0,
        framebufferHeight: framebuffer.1, pointWidth: points.0, pointHeight: points.1,
        globalOrigin: Point(x: origin.0, y: origin.1)))
  }

  /// A session on `stage`, on its first trial's picture, its log on a sink that takes every line; returns that
  /// picture.
  private func sessionAtFirstTrial(on stage: RecordingStage) throws -> (TaskRunner, FlakySink, Stimulus) {
    let (log, sink) = try flakySessionLog(failOn: 10_000)
    let runner = TaskRunner(log: log, onBlockEnd: { _ in }, onFinished: { _ in }, stage: { _ in stage })
    runner.beginBlock()
    // the start screen, "close one eye", the ring, then the card of the first kind of picture
    for _ in 1...4 { runner.key(.enter) }
    let shown = try #require(stage.stimulus, "the first picture is up: \(stage.drawn.last.map { "\($0)" } ?? "")")
    return (runner, sink, shown)
  }

  /// AC1: the card names what changed, and the picture up when the display changed is not answered.
  @Test(arguments: changes) func aDisplayChangeDuringATrialRecordsNothingAndShowsTheCard(_ change: DisplayChange) throws
  {
    try withTemporaryStorageRoot {
      let stage = RecordingStage()
      let (runner, sink, _) = try sessionAtFirstTrial(on: stage)
      runner.displayChanged(change)
      let card = try #require(stage.card)
      #expect(card.hasPrefix("PAUSED: THE DISPLAY CHANGED\n\n\(change.what)\n"), "\(card)")
      #expect(card.contains("Picture 1 was not answered; it comes again."))
      #expect(card.hasSuffix("\(change.nextStep)\nQ: stop here"))
      #expect(!card.contains("Return"), "Return carries on only once the display is back")
      #expect(runner.log.run.completed == 0 && sink.calls == 0)
    }
  }

  @Test func aModeScaleOrProfileChangeIsNamed() throws {
    let start = DisplayState(Self.facts(), space: Self.p3)
    #expect(DisplayChange.change(from: start, to: start) == nil)
    let mode = DisplayState(Self.facts(framebuffer: (3456, 2234), points: (1728, 1117)), space: Self.p3)
    #expect(DisplayChange.change(from: start, to: mode) == .mode(from: "3024×1964 px", to: "3456×2234 px"))
    let scale = DisplayState(Self.facts(points: (1800, 1169)), space: Self.p3)
    #expect(DisplayChange.change(from: start, to: scale) == .scale(from: "1512×982 pt", to: "1800×1169 pt"))
    let srgb = LinearDisplaySpace(screen: CGColorSpace(name: CGColorSpace.sRGB)!, name: "sRGB IEC61966-2.1")
    let profile = DisplayState(Self.facts(), space: srgb)
    #expect(DisplayChange.change(from: start, to: profile) == .profile(from: "Display P3", to: "sRGB IEC61966-2.1"))
    // two profiles can share a name: their data tells them apart
    let renamed = LinearDisplaySpace(screen: CGColorSpace(name: CGColorSpace.sRGB)!, name: "Display P3")
    let sameName = try #require(DisplayChange.change(from: start, to: DisplayState(Self.facts(), space: renamed)))
    #expect(sameName == .profile(from: "Display P3", to: "Display P3"))
    #expect(sameName.what == "The built-in display's colour profile, Display P3, changed.")
    #expect(sameName.nextStep == "Set the colour profile back as it was to carry on.")
    #expect(Self.changes[2].what == "The built-in display's colour profile is now sRGB IEC61966-2.1, not Display P3.")
    // another panel at the same mode: its key tells it apart
    var otherPanel = start
    otherPanel.key.displayProduct = 2
    let panel = try #require(DisplayChange.change(from: start, to: otherPanel))
    #expect(panel == .mode(from: "3024×1964 px", to: "3024×1964 px"))
    #expect(panel.what == "The built-in display is now another panel, at the same 3024×1964 px.")
    #expect(panel.nextStep == "Go back to the panel this started on to carry on.")
    #expect(Self.changes[0].what == "The built-in display now runs at 3456×2234 px, not 3024×1964 px.")
    #expect(Self.changes.map(\.title) == Array(repeating: "PAUSED: THE DISPLAY CHANGED", count: 3))
  }

  /// AC2: no key answers while the card shows, Return included, until the display is back.
  @Test func keysOnTheDisplayCardNeverReachTheLog() throws {
    try withTemporaryStorageRoot {
      let stage = RecordingStage()
      let (runner, sink, _) = try sessionAtFirstTrial(on: stage)
      runner.displayChanged(Self.changes[0])
      let card = try #require(stage.card)
      let drawn = stage.drawn.count
      for key: RunnerKey in [.left, .right, .up, .down, .space, .character("p"), .escape, .enter] { runner.key(key) }
      #expect(runner.log.run.completed == 0 && sink.calls == 0)
      #expect(stage.drawn.count == drawn && stage.card == card, "the card stays as it was")
    }
  }

  /// AC2, the probe: no key answers its question while the card shows; once the display is back, Return asks the same
  /// question again, and Esc leaves without saving.
  @Test func keysOnTheProbesDisplayCardNeverAnswerAndReturnAsksAgain() throws {
    let start = probeStart(
      reported: PixelRect(x: 1324, y: 0, width: 376, height: 64), model: Self.key.modelIdentifier, panelWidth: 3024,
      panelHeight: 1964, radius: 16)
    let stage = RecordingStage()
    var left: [Probe?] = []
    let runner = ProbeRunner(start: start, done: { left.append($0) }, stage: { _ in stage })
    runner.begin()
    runner.key(.right)
    runner.key(.right)
    let question = try #require(runner.probe.question)
    let lit = try #require(stage.drawn.last { if case .stimulus = $0 { true } else { false } })
    runner.displayChanged(.gone)
    #expect(stage.card?.hasPrefix("PAUSED: NO BUILT-IN DISPLAY") == true)
    #expect(stage.card?.hasSuffix("Open the lid to carry on.\nEsc: leave without saving") == true)
    for key: RunnerKey in [.right, .left, .character("y"), .character("n"), .character("u"), .enter] { runner.key(key) }
    #expect(runner.probe.progress.asked == 0 && runner.probe.question == question)
    runner.displayBack(frame: Self.frame)
    #expect(stage.card?.contains("Return: carry on") == true)
    runner.key(.enter)
    #expect(stage.drawn.last { if case .stimulus = $0 { true } else { false } } == lit)
    #expect(stage.card == nil, "the question is up again")
    runner.key(.right)
    #expect(runner.probe.progress.asked == 1)
    runner.key(.escape)
    #expect(left.count == 1 && left[0] == nil)
  }

  /// AC3: once the display is back, Return asks for alignment again, then shows the interrupted picture, still
  /// unanswered; its answer is then the session's first.
  @Test func backToTheFirstModeAlignsAgainAndRepeatsTheTrial() throws {
    try withTemporaryStorageRoot {
      let stage = RecordingStage()
      let (runner, sink, interrupted) = try sessionAtFirstTrial(on: stage)
      runner.displayChanged(Self.changes[0])
      runner.displayBack(frame: Self.frame)
      #expect(
        stage.card
          == "PAUSED\n\nThe display is back as it was. Your answers are saved.\n\nReturn: carry on\nQ: stop here")
      runner.key(.enter)
      #expect(stage.card?.contains("Close one eye.") == true)
      runner.key(.enter)
      guard case .ring = stage.drawn.last else {
        Issue.record("the ring is not up: \(stage.drawn.last.map { "\($0)" } ?? "")")
        return
      }
      #expect(runner.log.run.completed == 0)
      runner.key(.enter)
      #expect(stage.stimulus == interrupted)
      #expect(runner.log.run.completed == 0 && sink.calls == 0)
      runner.key(.space)
      #expect(runner.log.run.completed == 1 && sink.written == 1)
    }
  }

  /// AC4: an external display that comes and becomes main, moving the built-in one, leaves it as it was.
  @Test func anExternalDisplayOrAMovedOriginIsNoChange() throws {
    let before = try #require(DisplayState.builtIn(in: [Self.facts()]))
    let external = Self.facts(id: 2, isMain: true, isBuiltIn: false)
    let moved = Self.facts(origin: (-1512, 120), isMain: false)
    let after = try #require(DisplayState.builtIn(in: [external, moved]))
    #expect(after.displayID == 1)
    #expect(
      DisplayChange.change(from: DisplayState(before, space: Self.p3), to: DisplayState(after, space: Self.p3)) == nil)
  }

  /// AC4, the session: a change that leaves the built-in display as it was only follows its screen; the picture stays
  /// up and its answer is recorded.
  @Test func aChangeThatLeavesTheBuiltInAloneKeepsTheTrial() throws {
    try withTemporaryStorageRoot {
      let stage = RecordingStage()
      let (runner, sink, _) = try sessionAtFirstTrial(on: stage)
      let drawn = stage.drawn.count
      let moved = Self.frame.offsetBy(dx: -1512, dy: 120)
      runner.displayBack(frame: moved)
      #expect(Array(stage.drawn.dropFirst(drawn)) == [.placed(moved)])
      runner.key(.space)
      #expect(runner.log.run.completed == 1 && sink.written == 1)
    }
  }

  /// AC5: a closed lid shows its own card; opening it offers Return and draws nothing else until Return is pressed.
  @Test func aClosedLidPausesAndOpeningItLeavesTheCardWaiting() throws {
    try withTemporaryStorageRoot {
      let stage = RecordingStage()
      let (runner, sink, _) = try sessionAtFirstTrial(on: stage)
      runner.displayChanged(.gone)
      let gone = try #require(stage.card)
      #expect(gone.hasPrefix("PAUSED: NO BUILT-IN DISPLAY\n\nThe lid is closed or the built-in display is off.\n"))
      #expect(gone.hasSuffix("Open the lid to carry on.\nQ: stop here"))
      let drawn = stage.drawn.count
      runner.displayBack(frame: Self.frame)
      let back = try #require(stage.card)
      #expect(back.contains("Return: carry on"))
      #expect(Array(stage.drawn.dropFirst(drawn)) == [.placed(Self.frame), .text(back)], "only the card, waiting")
      #expect(runner.log.run.completed == 0 && sink.calls == 0)
    }
  }

  @Test func aMissingBuiltInIsGone() {
    #expect(DisplayState.builtIn(in: [Self.facts(id: 2, isBuiltIn: false)]) == nil)
    #expect(DisplayChange.change(from: DisplayState(Self.facts(), space: Self.p3), to: nil) == .gone)
    #expect(DisplayChange.gone.title == "PAUSED: NO BUILT-IN DISPLAY")
  }

  /// AC6: the Display section reads the display again on a screen change, through the model's reader, with no real
  /// change of the screens.
  @Test func theDisplaySectionRefreshesOnAScreenChange() throws {
    final class Reader { var reading: BuiltInReading? }
    let reader = Reader()
    let facts = Self.facts()
    reader.reading = BuiltInReading(facts: facts, screen: nil, space: Self.p3)
    let suite = "NotchedMeasureTests.display.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let centre = NotificationCenter()
    try withTemporaryStorageRoot {
      let model = AppModel(defaults: defaults, readDisplay: { reader.reading }, notifications: centre)
      #expect(model.facts == facts && model.problem == nil)
      let held = reader.reading
      reader.reading = nil
      centre.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
      #expect(model.facts == nil && model.problem == "No built-in display is active. Open the lid.")
      reader.reading = held
      centre.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
      #expect(model.facts == facts && model.problem == nil)
    }
  }
}
