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
    /// A camera target's frame, by its hint line, which names it.
    case frame(String)
    case hintVisible(Bool)
  }

  private(set) var drawn: [Drawn] = []
  /// The runner the stage was made for, to press its keys as the window would.
  weak var input: PanelInput?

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
  func showFrame(_ image: CGImage?, hint: String, hintVisible: Bool) { drawn.append(.frame(hint)) }
  func setHintVisible(_ visible: Bool, hint: String) { drawn.append(.hintVisible(visible)) }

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
      #expect(card.hasPrefix("\(change.title)\n\n\(change.what)\n"), "\(card)")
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
    // System Settings names sizes, not pixels; a runner starts only at the default size, so that is the way back
    #expect(
      Self.changes[0...1].map(\.nextStep)
        == Array(
          repeating: "Choose the default size in System Settings > Displays to carry on.", count: 2))
    // one title per cause: a mode or a scale, another panel with them, a colour profile
    #expect(
      (Self.changes + [panel, sameName]).map(\.title) == [
        "PAUSED: THE DISPLAY MODE CHANGED", "PAUSED: THE DISPLAY MODE CHANGED", "PAUSED: THE COLOUR PROFILE CHANGED",
        "PAUSED: THE DISPLAY MODE CHANGED", "PAUSED: THE COLOUR PROFILE CHANGED",
      ])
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
    let runner = ProbeRunner(start: start, stage: { _ in stage }, done: { left.append($0) })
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

  /// F1: a new colour profile posts only `NSScreen.colorSpaceDidChangeNotification`; the model reads the display again
  /// on it as on any screen change.
  @Test func aColourProfileChangeIsReadAsAScreenChange() throws {
    let reader = DisplayReader()
    reader.reading = BuiltInReading(facts: Self.facts(), screen: nil, space: Self.p3)
    let suite = "NotchedMeasureTests.display.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let centre = NotificationCenter()
    try withTemporaryStorageRoot {
      let model = AppModel(defaults: defaults, readDisplay: { reader.reading }, notifications: centre)
      #expect(model.space?.name == "Display P3")
      let srgb = LinearDisplaySpace(screen: CGColorSpace(name: CGColorSpace.sRGB)!, name: "sRGB IEC61966-2.1")
      reader.reading?.space = srgb
      centre.post(name: NSScreen.colorSpaceDidChangeNotification, object: nil)
      #expect(model.space?.name == "sRGB IEC61966-2.1")
    }
  }

  /// A1: a refused seed is named at launch and on Check again, and not on a screen change, which leaves a message
  /// already showing, such as a stopped session's, in place.
  @Test func aScreenChangeDoesNotNameARefusedSeedAgain() throws {
    let reader = DisplayReader()
    reader.reading = BuiltInReading(facts: Self.facts(), screen: nil, space: Self.p3)
    let suite = "NotchedMeasureTests.display.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let centre = NotificationCenter()
    try withTemporaryStorageRoot {
      // a hole in the notch's file: valid, and refused as the notch seed
      let contour = ReportFixture.evenStart.map { ContourVertex(x: $0.x, y: $0.y, sigma: 0.5) }
      var hole = try Profile(
        id: "hole", key: Self.key, fingerprint: Fingerprint(reportedNotch: nil, scale: 2), contour: contour,
        status: .seed, scope: .device,
        measurements: [Measurement(method: .probe, version: "0.1.0", date: "2026-11-07", contributor: "t")])
      hole.cutout = .hole(.topEdge)
      hole.schema = Profile.cutoutSchemaVersion
      try Storage.saveSeed(try hole.sealed())
      let model = AppModel(defaults: defaults, readDisplay: { reader.reading }, notifications: centre)
      let refused = try #require(model.message, "the refusal is named at launch")
      #expect(refused.hasPrefix("The saved seed is not used: ") && model.seed == nil)
      let pending = "a message already showing"
      model.message = pending
      for name in [NSApplication.didChangeScreenParametersNotification, NSScreen.colorSpaceDidChangeNotification] {
        centre.post(name: name, object: nil)
        #expect(model.message == pending, "\(name.rawValue)")
      }
      // the lid closed and opened again: the same refusal, not named again
      let held = reader.reading
      reader.reading = nil
      centre.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
      reader.reading = held
      centre.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
      #expect(model.message == pending)
      model.refresh()
      #expect(model.message == refused, "Check again names it again")
    }
  }

  /// A2: while a session runs or waits between blocks, the Seed section says why the probe is dimmed; not when idle,
  /// and not when the display is the reason, which the Display section's problem line says.
  @Test(.enabled(if: hasAScreen, "a ready display needs a screen"))
  func theSeedSectionSaysWhyTheProbeWaitsForTheSession() throws {
    let reader = DisplayReader()
    let (native, larger) = try readings()
    reader.reading = native
    let suite = "NotchedMeasureTests.display.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let centre = NotificationCenter()
    try withTemporaryStorageRoot {
      let stage = RecordingStage()
      let model = try readyModel(reader: reader, centre: centre, stage: stage, defaults: defaults)
      #expect(model.probeWait == nil, "idle: the probe can start")
      model.startSession()
      #expect(model.activity == .measuring, "\(model.message ?? "")")
      let wait = "Finish the session to run a probe."
      #expect(model.probeWait == wait)
      model.activity = .betweenBlocks(next: 2)
      #expect(model.probeWait == wait)
      reader.reading = larger
      centre.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
      #expect(model.problem != nil && model.probeWait == nil, "the display's problem line gives the reason")
    }
  }

  /// A model reading `reader`, told of screen changes on `centre`, its runners drawing on `stage`, with a notch seed
  /// saved for the display, a handle and a glass: ready to start a session or a probe. Runs inside a storage root.
  private func readyModel(
    reader: DisplayReader, centre: NotificationCenter, stage: RecordingStage, defaults: UserDefaults
  ) throws -> AppModel {
    // a notch with round corners and shoulders, which a session's sample plan can place its points on
    let contour = ReportFixture.evenStart.map { ContourVertex(x: $0.x, y: $0.y, sigma: 0.5) }
    try Storage.saveSeed(
      try Profile(
        id: "seed", key: Self.key, fingerprint: Fingerprint(reportedNotch: nil, scale: 2), contour: contour,
        status: .seed, scope: .device,
        measurements: [Measurement(method: .probe, version: "0.1.0", date: "2026-11-07", contributor: "t")]
      ).sealed())
    // the caller's storage root
    let model = AppModel(
      defaults: defaults, readDisplay: { reader.reading }, notifications: centre,
      stage: { input, _, _ in
        stage.input = input
        return stage
      })
    model.handle = "t1"
    model.glass = .glossy
    try #require(model.ready && model.seed != nil, "\(model.problem ?? "no seed")")
    return model
  }

  /// The built-in display read at the panel's own mode on this Mac's first screen, and the same in a larger mode.
  private func readings() throws -> (native: BuiltInReading, larger: BuiltInReading) {
    let screen = try #require(NSScreen.screens.first)
    return (
      BuiltInReading(facts: Self.facts(), screen: screen, space: Self.p3),
      BuiltInReading(facts: Self.facts(framebuffer: (3456, 2234), points: (1728, 1117)), screen: screen, space: Self.p3)
    )
  }

  /// The answers in the one session log: its lines after the header.
  private func answersInTheLog() throws -> Int {
    let url = try #require(Storage.sessionLogs().first)
    return try Data(contentsOf: url).filter { $0 == UInt8(ascii: "\n") }.count - 1
  }

  /// F2: the model passes a screen change to the session it started: the card at once, no answer from any key, the
  /// change named on the model for Continue; once back, Return, alignment and the same picture.
  @Test(.enabled(if: hasAScreen, "a runner the model starts needs a screen"))
  func aScreenChangeReachesTheSessionThroughTheModel() throws {
    let reader = DisplayReader()
    let (native, larger) = try readings()
    reader.reading = native
    let suite = "NotchedMeasureTests.display.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let centre = NotificationCenter()
    try withTemporaryStorageRoot {
      let stage = RecordingStage()
      let model = try readyModel(reader: reader, centre: centre, stage: stage, defaults: defaults)
      model.startSession()
      let input = try #require(stage.input, "the session draws on the model's stage: \(model.message ?? "")")
      for _ in 1...4 { input.key(.enter) }
      let interrupted = try #require(stage.stimulus)
      reader.reading = larger
      centre.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
      let change = DisplayChange.mode(from: "3024×1964 px", to: "3456×2234 px")
      #expect(model.displayChange == change)
      #expect(stage.card?.hasPrefix("PAUSED: THE DISPLAY MODE CHANGED\n\n\(change.what)\n") == true)
      for key: RunnerKey in [.left, .right, .up, .down, .space, .enter] { input.key(key) }
      #expect(try answersInTheLog() == 0)
      reader.reading = native
      centre.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
      #expect(model.displayChange == nil)
      #expect(stage.card?.contains("Return: carry on") == true)
      for _ in 1...3 { input.key(.enter) }
      #expect(stage.stimulus == interrupted)
      input.key(.space)
      #expect(try answersInTheLog() == 1)
    }
  }

  /// F5: a new mode places the stage on the built-in display's screen before the card shows, so the card is laid out
  /// on the screen as it is now; a closed lid has no screen to place it on.
  @Test(.enabled(if: hasAScreen, "a runner the model starts needs a screen"))
  func aModeChangePlacesTheStageOnTheScreenBeforeTheCard() throws {
    let reader = DisplayReader()
    let (native, larger) = try readings()
    reader.reading = native
    let suite = "NotchedMeasureTests.display.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let centre = NotificationCenter()
    try withTemporaryStorageRoot {
      let stage = RecordingStage()
      let model = try readyModel(reader: reader, centre: centre, stage: stage, defaults: defaults)
      model.startSession()
      let input = try #require(stage.input, "the session draws on the model's stage: \(model.message ?? "")")
      for _ in 1...4 { input.key(.enter) }
      _ = try #require(stage.stimulus)
      reader.reading = larger
      var drawn = stage.drawn.count
      centre.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
      let changed = try #require(stage.card)
      let frame = try #require(larger.screen?.frame)
      #expect(Array(stage.drawn.dropFirst(drawn)) == [.placed(frame), .text(changed)])
      reader.reading = nil
      drawn = stage.drawn.count
      centre.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
      let gone = try #require(stage.card)
      #expect(Array(stage.drawn.dropFirst(drawn)) == [.text(gone)], "no screen to place the stage on")
    }
  }

  /// F6: Run probe between blocks does nothing, so the session keeps the stage and its watch on the display.
  @Test(.enabled(if: hasAScreen, "a runner the model starts needs a screen"))
  func aProbeBetweenBlocksDoesNotStart() throws {
    let reader = DisplayReader()
    let (native, larger) = try readings()
    reader.reading = native
    let suite = "NotchedMeasureTests.display.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let centre = NotificationCenter()
    try withTemporaryStorageRoot {
      let stage = RecordingStage()
      let model = try readyModel(reader: reader, centre: centre, stage: stage, defaults: defaults)
      model.startSession()
      let session = try #require(stage.input, "the session draws on the model's stage: \(model.message ?? "")")
      // as the end of a block leaves it: the session's runner kept for the next block
      model.activity = .betweenBlocks(next: 2)
      model.startProbe()
      #expect(stage.input === session, "no probe drew")
      #expect(model.activity == .betweenBlocks(next: 2))
      reader.reading = larger
      centre.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
      #expect(model.displayChange == .mode(from: "3024×1964 px", to: "3456×2234 px"), "the session still watches")
    }
  }

  /// F2: the model passes a screen change to the probe it started; once back, Return draws the probe's screen again.
  @Test(.enabled(if: hasAScreen, "a runner the model starts needs a screen"))
  func aScreenChangeReachesTheProbeThroughTheModel() throws {
    let reader = DisplayReader()
    let (native, larger) = try readings()
    reader.reading = native
    let suite = "NotchedMeasureTests.display.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let centre = NotificationCenter()
    try withTemporaryStorageRoot {
      let stage = RecordingStage()
      let model = try readyModel(reader: reader, centre: centre, stage: stage, defaults: defaults)
      model.startProbe()
      let input = try #require(stage.input, "the probe draws on the model's stage")
      let intro = try #require(stage.card)
      reader.reading = larger
      centre.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
      #expect(stage.card?.hasPrefix("PAUSED: THE DISPLAY MODE CHANGED") == true)
      #expect(stage.card?.hasSuffix("Esc: leave without saving") == true)
      reader.reading = native
      centre.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
      #expect(stage.card?.contains("Return: carry on") == true)
      input.key(.enter)
      #expect(stage.card == intro)
    }
  }

  /// A camera target's photometry plan around the notch seed: the edge frame, the dark frame, then the phases.
  private func targetPlanAroundTheSeed() throws -> TargetPlan {
    try targetPlan(
      TargetSpec(method: .photometry, key: Self.key, start: "start.json"),
      start: try notchSeedProfile(key: Self.key, id: "start"))
  }

  /// F2: the model passes a screen change to the camera target it opened.
  @Test(.enabled(if: hasAScreen, "a runner the model starts needs a screen"))
  func aScreenChangeReachesTheCameraTargetThroughTheModel() throws {
    let reader = DisplayReader()
    let (native, larger) = try readings()
    reader.reading = native
    let suite = "NotchedMeasureTests.display.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let centre = NotificationCenter()
    try withTemporaryStorageRoot {
      let stage = RecordingStage()
      let model = try readyModel(reader: reader, centre: centre, stage: stage, defaults: defaults)
      let start = try notchSeedProfile(key: Self.key, id: "start")
      let folder = Storage.sessions.deletingLastPathComponent().appendingPathComponent("camera")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try Data(try start.fileBytes()).write(to: folder.appendingPathComponent("start.json"))
      let session = JSONValue.object([
        "method": .string("photometry"), "key": start.json["key"]!, "fingerprint": start.json["fingerprint"]!,
        "start": .string("start.json"),
      ])
      let url = folder.appendingPathComponent("session.json")
      try Data(try session.canonicalPretty()).write(to: url)
      model.showCameraTarget(url)
      guard case .frame = stage.drawn.last else {
        Issue.record("no frame: \(model.message ?? "")")
        return
      }
      reader.reading = larger
      centre.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
      #expect(stage.card?.hasPrefix("PAUSED: THE DISPLAY MODE CHANGED") == true)
      #expect(
        stage.card?.hasSuffix(
          "Nothing is recorded.\n\nChoose the default size in System Settings > Displays to carry on.\nEsc: close")
          == true)
    }
  }

  /// F3: on the camera target's card only Esc works; once the display is back, Return draws the same frame again.
  @Test func keysOnTheCameraTargetsCardDoNothingButEscAndReturnRedraws() throws {
    let plan = try targetPlanAroundTheSeed()
    let stage = RecordingStage()
    var closed = 0
    let viewer = TargetViewer(space: Self.p3, plan: plan, key: Self.key, done: { closed += 1 }, stage: { _ in stage })
    viewer.begin()
    viewer.key(.right)
    var state = TargetViewerState(names: plan.frames.map(\.name))
    _ = state.handle(.right)
    #expect(stage.drawn.last == .frame(state.hint))
    viewer.displayChanged(.profile(from: "Display P3", to: "sRGB IEC61966-2.1"))
    let card = try #require(stage.card)
    #expect(card.hasPrefix("PAUSED: THE COLOUR PROFILE CHANGED") && card.hasSuffix("Esc: close"))
    let drawn = stage.drawn.count
    for key: RunnerKey in [.right, .left, .character("h"), .enter, .space] { viewer.key(key) }
    #expect(stage.drawn.count == drawn && closed == 0, "only Esc works on the card")
    viewer.displayBack(frame: Self.frame)
    #expect(stage.card?.contains("Return: carry on") == true)
    viewer.key(.enter)
    #expect(stage.drawn.last == .frame(state.hint), "the same frame again")
    viewer.key(.escape)
    #expect(closed == 1)
  }

  /// F4: a change on the card of a new kind of picture shows that card again after alignment, so the picture never
  /// shows without it.
  @Test func aChangeOnANewKindsCardShowsTheCardAgain() throws {
    try withTemporaryStorageRoot {
      let (log, sink) = try flakySessionLog(failOn: 10_000)
      let stage = RecordingStage()
      let runner = TaskRunner(log: log, onBlockEnd: { _ in }, onFinished: { _ in }, stage: { _ in stage })
      runner.beginBlock()
      for _ in 1...3 { runner.key(.enter) }
      let card = try #require(stage.card)
      try #require(card.hasPrefix("NEW KIND OF PICTURE"))
      runner.displayChanged(Self.changes[1])
      runner.displayBack(frame: Self.frame)
      #expect(stage.card?.contains("Picture 1 was not answered") == false, "no picture was up")
      for _ in 1...3 { runner.key(.enter) }
      #expect(stage.card == card, "the card again, after \"Close one eye\" and the ring")
      runner.key(.enter)
      #expect(stage.stimulus != nil && sink.calls == 0)
    }
  }

  /// F5: a change on the card of an answer not saved returns to that card, never to alignment or a repeated picture.
  @Test func aChangeOnTheAnswerNotSavedCardComesBackToThatCard() throws {
    try withTemporaryStorageRoot {
      let (log, _) = try flakySessionLog(failOn: 1)
      let stage = RecordingStage()
      let runner = TaskRunner(log: log, onBlockEnd: { _ in }, onFinished: { _ in }, stage: { _ in stage })
      runner.beginBlock()
      for _ in 1...4 { runner.key(.enter) }
      try #require(stage.stimulus != nil)
      runner.key(.space)
      let unsaved = try #require(stage.card)
      try #require(unsaved.contains("ANSWER NOT SAVED"))
      runner.displayChanged(Self.changes[0])
      #expect(stage.card?.contains("ANSWER NOT SAVED") == false, "the display card replaces it")
      runner.displayBack(frame: Self.frame)
      runner.key(.enter)
      #expect(stage.card == runner.log.unsavedText && stage.card?.contains("ANSWER NOT SAVED") == true)
      #expect(runner.log.run.completed == 0)
    }
  }

  /// F6: a change in the gap after the answer that ends a block, or the session, shows the card, and once the display
  /// is back Return ends the block or the session, with no alignment and no repeated picture.
  @Test(arguments: [false, true]) func aChangeInTheGapAfterTheLastAnswerStillEndsTheBlockOrSession(
    session: Bool
  ) throws {
    try withTemporaryStorageRoot {
      // the trials answered before the last one of the block, or of the session
      let count = try withTemporaryStorageRoot { () throws -> Int in
        var count = 0
        var scratch = try flakySessionLog(failOn: 100_000).log
        var driver = SessionDriver()
        while session ? scratch.run.completed < scratch.run.totalTrials : scratch.run.currentBlock == 1 {
          _ = driver.answer(&scratch)
          count += 1
        }
        return count
      }
      var (log, _) = try flakySessionLog(failOn: 100_000)
      var driver = SessionDriver()
      for _ in 1..<count { _ = driver.answer(&log) }
      let ended = Ended()
      let stage = RecordingStage()
      let runner = TaskRunner(
        log: log, onBlockEnd: { _ in ended.blocks += 1 }, onFinished: { _ in ended.finished += 1 },
        stage: { _ in stage })
      runner.beginBlock()
      var presses = 0
      while stage.stimulus == nil && presses < 10 {
        runner.key(.enter)
        presses += 1
      }
      try #require(stage.stimulus != nil, "the last picture is up")
      runner.key(.space)
      try #require(runner.log.run.completed == count)
      runner.displayChanged(Self.changes[0])
      runner.displayBack(frame: Self.frame)
      #expect(ended.blocks == 0 && ended.finished == 0, "nothing ends while the card shows")
      runner.key(.enter)
      #expect(session ? ended.finished == 1 && ended.blocks == 0 : ended.blocks == 1 && ended.finished == 0)
      #expect(stage.card?.contains("Close one eye.") != true && stage.stimulus == nil)
    }
  }

  /// What a runner's callbacks were told.
  @MainActor private final class Ended {
    var blocks = 0
    var finished = 0
  }
}

/// A display reading a test sets, read by the model in place of macOS's.
@MainActor final class DisplayReader {
  var reading: BuiltInReading?
}

/// Whether this Mac has a display: a runner the model starts needs a real `NSScreen`, which a headless machine lacks.
let hasAScreen: Bool = {
  var count: UInt32 = 0
  return CGGetActiveDisplayList(0, nil, &count) == .success && count > 0
}()

/// Leaving the step in the middle of a session, and carrying the session on from the home screen.
extension DisplayPauseTests {
  private func model(
    root stage: RecordingStage, reader: DisplayReader, defaults: UserDefaults
  ) throws -> AppModel {
    try readyModel(reader: reader, centre: NotificationCenter(), stage: stage, defaults: defaults)
  }

  /// A person leaves in the middle of a session: the panel is put away, nothing is reduced, and the log holds every
  /// answer given. A new model, as the next visit makes, carries on from the log: the same answers, then the next.
  @Test(.enabled(if: hasAScreen, "a runner the model starts needs a screen"))
  func aSessionLeftInTheMiddleCarriesOnFromItsLog() throws {
    let reader = DisplayReader()
    reader.reading = try readings().native
    let suite = "NotchedMeasureTests.resume.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    try withTemporaryStorageRoot {
      let first = RecordingStage()
      let model = try model(root: first, reader: reader, defaults: defaults)
      model.startSession()
      let input = try #require(first.input, "the session draws on the model's stage: \(model.message ?? "")")
      for _ in 1...4 { input.key(.enter) }
      input.key(.space)
      try #require(try answersInTheLog() == 1)
      model.leave()
      #expect(first.drawn.last == .closed, "the panel is put away")
      #expect(model.activity == .idle && model.report == nil && model.displayChange == nil)
      #expect(try answersInTheLog() == 1, "nothing more is written")
      // the pause after the answer was still running: it ends with the step, drawing nothing
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.6))
      #expect(first.drawn.last == .closed, "no picture comes after the panel is put away")
      let url = try #require(Storage.sessionLogs().first)
      let saved = try #require(Storage.unfinishedSession(at: url))
      #expect(saved.completed == 1)

      let second = RecordingStage()
      let next = try self.model(root: second, reader: reader, defaults: defaults)
      next.resumeSavedSession()
      #expect(next.message == nil && next.activity == .measuring, "\(next.message ?? "")")
      let again = try #require(second.input)
      #expect(second.card?.contains("Close one eye.") == true, "no start screen: it goes on at once, aligning again")
      for _ in 1...3 { again.key(.enter) }
      again.key(.space)
      #expect(try answersInTheLog() == 2, "the log holds the first answer once and the next after it")
      #expect(Storage.sessionLogs().count == 1, "no second log is made")
    }
  }

  @Test(.enabled(if: hasAScreen, "a runner the model starts needs a screen"))
  func nothingSavedMeansNothingToCarryOn() throws {
    let reader = DisplayReader()
    reader.reading = try readings().native
    let suite = "NotchedMeasureTests.resume.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    try withTemporaryStorageRoot {
      let stage = RecordingStage()
      let model = try model(root: stage, reader: reader, defaults: defaults)
      model.resumeSavedSession()
      #expect(model.message == "No unfinished session is saved." && model.activity == .idle && stage.input == nil)
    }
  }

  /// A session measured on another display is never carried on here: its trials are for that display's panel.
  @Test(.enabled(if: hasAScreen, "a runner the model starts needs a screen"))
  func aSessionOfAnotherDisplayIsNotCarriedOn() throws {
    let reader = DisplayReader()
    reader.reading = try readings().native
    let suite = "NotchedMeasureTests.resume.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    try withTemporaryStorageRoot {
      let stage = RecordingStage()
      let model = try model(root: stage, reader: reader, defaults: defaults)
      // the fixture's session is on a display of vendor 0, this one is vendor 1
      let run = try ObserverRun(header: try ReportFixture.header())
      _ = try LogWriter(url: Storage.newSessionURL(date: "2026-11-03"), first: try run.headerLine())
      model.resumeSavedSession()
      #expect(model.message?.hasPrefix("The saved session was measured on another display") == true)
      #expect(model.activity == .idle && stage.input == nil)
    }
  }

  /// Without a display that passes, a saved session waits: the home screen's button opens the window, which says why.
  @Test(.enabled(if: hasAScreen, "a ready display needs a screen"))
  func aSavedSessionWaitsForTheDisplayCheck() throws {
    let suite = "NotchedMeasureTests.resume.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    try withTemporaryStorageRoot {
      let model = AppModel(defaults: defaults, readDisplay: { nil }, notifications: NotificationCenter())
      model.resumeSavedSession()
      #expect(model.message == "The saved session carries on once the display check above passes.")
    }
  }

  /// A model that is done with stops watching the screens: a later change reaches no one, and the centre holds none of
  /// its observers.
  @Test(.enabled(if: hasAScreen, "a ready display needs a screen"))
  func aClosedModelStopsWatchingTheScreens() throws {
    let reader = DisplayReader()
    let (native, larger) = try readings()
    reader.reading = native
    let suite = "NotchedMeasureTests.close.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let centre = NotificationCenter()
    try withTemporaryStorageRoot {
      let model = try readyModel(reader: reader, centre: centre, stage: RecordingStage(), defaults: defaults)
      model.close()
      reader.reading = larger
      centre.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
      #expect(model.facts?.geometry.framebufferWidth == 3024, "the change is not read")
    }
  }
}
