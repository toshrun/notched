// The app's state: the built-in display, the observer's settings, the seed, the session in progress, and reports.
import AppKit
import NotchedCore
import NotchedMac
import Observation

@MainActor
@Observable
final class AppModel {
  enum Activity: Equatable {
    case idle
    case probing
    case measuring
    case betweenBlocks(next: Int)
    case showingTarget
  }

  var facts: DisplayFacts?
  /// The window's tab showing: Measure when the step opens.
  var windowTab = MeasureWindowTab.measure
  var screen: NSScreen?
  var space: LinearDisplaySpace?
  var problem: String?
  var activity = Activity.idle
  var seed: Profile? {
    didSet { updateCarryOn() }
  }
  /// What the Measure card offers besides Start: the newest unfinished log of the chosen seed kind, or
  /// why it cannot carry on.
  var carryOn = CarryOn.none
  /// Which seed a session starts from: the display's notch seed, or its hole seed when it has one. Not kept between
  /// launches: every launch starts on the notch seed, so a notched Mac never measures a hole by default.
  var seedKind = CutoutKind.notch {
    didSet { if seedKind != oldValue { refresh() } }
  }
  /// The kind of cut-out the probe measures. Read once at launch from the environment variable
  /// `NOTCHED_MEASURE_PROBE_KIND` (`hole` for a hole on the top edge); every other value, and no value, is a notch.
  /// Not a control: the app cannot tell what the display has.
  let probeKind: CutoutKind
  /// The kinds of seed saved for the display.
  var availableSeedKinds: [CutoutKind] = []
  var logs: [URL] = [] {
    didSet { if logs != oldValue { sessions = Self.sessionFiles(logs, known: sessions) } }
  }
  /// Each log in `logs` as the Report lists it, read again only when its file changes.
  private(set) var sessions: [SessionFile] = []
  /// The logs selected in the Report: one session, or several reduced together.
  var selected: Set<URL> = [] {
    didSet {
      guard selected != oldValue else { return }
      exportedPath = nil
      saveFailure = nil
      dropStaleReductions()
    }
  }
  /// Each selection reduced while the window is open, keyed by the selected logs; nothing of it is written to disk.
  var reductions: [Set<URL>: SelectionReduction] = [:]
  /// The selection being reduced, if any: one reduction runs at a time (146.5).
  var reducingSelection: Set<URL>?
  /// Whether the estimate between blocks is being worked out; not a reduction the Report shows.
  private(set) var estimateUpdating = false
  var message: String?
  /// Where the report's profile was last saved; nil before a save, after a failed one, and once the selection changes
  /// or a new report shows.
  var exportedPath: String?
  /// Why the last save could not be written; nil before a save, after one that worked, and once the selection changes.
  var saveFailure: String?
  /// The live estimate between blocks.
  var estimate: ObserverReport?
  var inspected: Profile?
  /// Why the last profile opened in the Inspector could not be read; the profile open before stays open.
  var inspectFailure: String?
  /// How the built-in display differs from the one the probe, session or camera target started on; nil when it is as
  /// it was, or nothing runs.
  var displayChange: DisplayChange?
  /// Whether the display came back as it was after a change while the session waits between blocks: the card says
  /// Display ready until the session continues.
  var displayBack = false
  /// What the display's chip and row show: Checking while a check runs, for at least `checkMinimum`, then the result.
  /// Start and the runners never wait for it: they follow `ready`, read at once (254.4).
  private(set) var displayCheck = DisplayCheck.checking

  /// Where the settings below are kept between launches.
  @ObservationIgnored private let defaults: UserDefaults
  /// Reads the built-in display: macOS's, or a test's.
  @ObservationIgnored private let readDisplay: @MainActor () -> BuiltInReading?
  /// Makes the stage a probe, session or camera target draws on, for its input, on the screen in its colour space: the
  /// panel window, or a test's.
  @ObservationIgnored private let makeStage: @MainActor (PanelInput, NSScreen, LinearDisplaySpace) -> Stage
  /// The built-in display as the probe, session or camera target running found it; nil when none runs.
  @ObservationIgnored private var runnerStart: DisplayState?
  /// The screen-change observers, and the centre they are on, so `close` removes them.
  @ObservationIgnored private var observers: [NSObjectProtocol] = []
  @ObservationIgnored private var watched: NotificationCenter?
  /// Why the saved seed was refused when last read; nil when it was used, or there was none to read.
  @ObservationIgnored private var seedRefusal: String?
  /// The newest unfinished log of the chosen seed kind, as last read; `carryOn` is worked out from it.
  @ObservationIgnored private var unfinished: UnfinishedLog?
  /// The last read that landed: the seed kind and the logs, each with its size and modification time, it was read
  /// from, and what it found. A refresh that finds them unchanged, as a screen change does, or back again after a seed
  /// kind change, replays no log and puts the found log back as `unfinished`.
  @ObservationIgnored private var lastRead: (stamps: [String], found: UnfinishedLog?)?
  /// The stamps of the read in flight, if any; a refresh that finds the same starts no second one.
  @ObservationIgnored private var unfinishedReading: [String]?
  /// Counts the reads started: a read whose number is no longer the latest is dropped when it lands, so a slow read of
  /// logs that have since changed never overwrites a newer answer.
  @ObservationIgnored private var unfinishedGeneration = 0
  /// The read of the sessions folder in flight, which replays the newest unfinished log off the main thread; a test
  /// awaits it.
  @ObservationIgnored private(set) var offerTask: Task<Void, Never>?
  /// Finds the newest unfinished log of a seed kind among the logs, off the main thread; a test holds a read here to
  /// land it late.
  @ObservationIgnored var readUnfinished: @Sendable ([URL], CutoutKind) async -> UnfinishedLog? = { logs, kind in
    await Task.detached { Storage.newestUnfinishedLog(logs, kind: kind) }.value
  }
  /// The Carry on in flight, which locks, reads, replays and cuts the log off the main thread; a test awaits it. While
  /// it runs a second Carry on is ignored.
  @ObservationIgnored private(set) var carryOnTask: Task<Void, Never>?
  /// The Continue the home screen asked for, which waits for the offer, then continues or says why not; a test awaits
  /// it.
  @ObservationIgnored private(set) var resumeTask: Task<Void, Never>?
  /// Counts the times the step was left: a Continue or a home screen's Continue measuring still in flight when the
  /// step is left finds a newer count when it lands, and starts nothing.
  @ObservationIgnored private var visit = 0
  /// What the last read of the display found: the result a check shows once its minimum has passed.
  @ObservationIgnored private var displayFound = DisplayCheck.checking
  /// How long a check shows Checking at least, from the moment it began.
  @ObservationIgnored private let checkMinimum: Duration
  /// Waits until the instant given, the end of a check's minimum; a test records the instant instead.
  @ObservationIgnored private let checkWait: @Sendable (ContinuousClock.Instant) async -> Void
  /// The wait of the check last begun, which shows its result once `checkMinimum` has passed. A test awaits it.
  @ObservationIgnored private(set) var checkTask: Task<Void, Never>?
  /// Whether a check waits to show its result: a read outside it then leaves Checking showing.
  @ObservationIgnored private var checkWaiting = false
  /// Counts the checks begun: a wait whose number is no longer the latest shows nothing when it ends.
  @ObservationIgnored private var checkGeneration = 0
  /// Called by `fitNotch`: the step leaves for the notch fit, which comes back here when it is left.
  @ObservationIgnored var onFitNotch: @MainActor () -> Void = {}
  /// Reduces logs together, off the main thread: the report, or why they could not be reduced. A test passes one that
  /// answers at once, or when it says.
  @ObservationIgnored var reduceLogs: @Sendable ([URL]) async -> SelectionReduction.Outcome = { urls in
    await Task.detached { AppModel.reduce(urls) }.value
  }
  /// Asks where Export logs copies the selected logs: a folder, or nil when cancelled. A test answers without a panel.
  @ObservationIgnored var chooseLogsFolder: @MainActor () -> URL? = {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.prompt = "Export logs here"
    return panel.runModal() == .OK ? panel.url : nil
  }
  /// Asks where Save writes a profile, offering its file name: a file, or nil when cancelled. A test answers without a
  /// panel.
  @ObservationIgnored var chooseProfileDestination: @MainActor (String) -> URL? = { name in
    let panel = NSSavePanel()
    panel.nameFieldStringValue = name
    return panel.runModal() == .OK ? panel.url : nil
  }
  /// Asks which profile Open shows in the Inspector: a file, or nil when cancelled. A test answers without a panel.
  @ObservationIgnored var chooseProfile: @MainActor () -> URL? = {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.json]
    return panel.runModal() == .OK ? panel.url : nil
  }
  /// This Mac's name from the catalogue, such as "MacBook Pro 14-inch"; nil when the catalogue does not list it. The
  /// app passes it in (146.13).
  var macName: String?

  /// The display's glass: glossy while none is saved, and written only once it changes (254.3).
  var glass: CoverGlass {
    didSet { if glass != oldValue { defaults.set(glass.rawValue, forKey: "glass") } }
  }
  var handle: String {
    didSet {
      defaults.set(handle, forKey: "handle")
      updateCarryOn()
    }
  }
  /// A row-mask file's path as typed, `~` allowed.
  var maskFilePath: String {
    didSet { defaults.set(maskFilePath, forKey: "maskFilePath") }
  }
  /// Whether the report's Details are open: closed until a person opens them, then as they left them, across
  /// launches.
  var reportDetailsOpen: Bool {
    didSet { defaults.set(reportDetailsOpen, forKey: "reportDetailsOpen") }
  }

  /// The typed row-mask file path as a file URL, or nil when empty.
  var maskFileURL: URL? {
    let p = maskFilePath.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !p.isEmpty else { return nil }
    return URL(fileURLWithPath: (p as NSString).expandingTildeInPath)
  }

  private var probeRunner: ProbeRunner?
  private var taskRunner: TaskRunner?
  private var targetViewer: TargetViewer?
  private var sessionLog: URL?

  /// The model, checking the built-in display with `readDisplay` at launch and again each time `notifications` says the
  /// screens or a screen's colour profile changed, each check showing Checking for at least `checkMinimum`, waited out
  /// by `checkWait`; its probe, sessions and camera targets draw on what `stage` makes. A saved handle that is valid is kept; with none, or an
  /// invalid one, a handle is made from the display's model identifier and saved (254.2).
  init(
    environment: [String: String] = ProcessInfo.processInfo.environment, defaults: UserDefaults = .standard,
    readDisplay: @escaping @MainActor () -> BuiltInReading? = readBuiltIn, notifications: NotificationCenter = .default,
    stage: @escaping @MainActor (PanelInput, NSScreen, LinearDisplaySpace) -> Stage = {
      PanelWindow(screen: $1, space: $2, input: $0)
    }, checkMinimum: Duration = .milliseconds(400),
    checkWait: @escaping @Sendable (ContinuousClock.Instant) async -> Void = {
      try? await Task.sleep(until: $0, clock: .continuous)
    }
  ) {
    probeKind = Self.probeKind(environment: environment)
    self.defaults = defaults
    self.readDisplay = readDisplay
    makeStage = stage
    self.checkMinimum = checkMinimum
    self.checkWait = checkWait
    glass = defaults.string(forKey: "glass").flatMap(CoverGlass.init(rawValue:)) ?? .glossy
    handle = defaults.string(forKey: "handle") ?? ""
    maskFilePath = defaults.string(forKey: "maskFilePath") ?? ""
    reportDetailsOpen = defaults.bool(forKey: "reportDetailsOpen")
    check()
    // set once every property is, through the observed setter, whose observer saves it and works out `carryOn` again
    if !handleValid { handle = MeasureSettings.newHandle(modelIdentifier: facts?.key.modelIdentifier) }
    // a new colour profile posts only the second
    for name in [NSApplication.didChangeScreenParametersNotification, NSScreen.colorSpaceDidChangeNotification] {
      observers.append(
        notifications.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
          MainActor.assumeIsolated { self?.screensChanged() }
        })
    }
    watched = notifications
  }

  /// The model is done with: it stops watching the screens. `leave` does not, as the model may go on.
  func close() {
    for token in observers { watched?.removeObserver(token) }
    observers = []
    checkGeneration += 1
    checkTask?.cancel()
    checkWaiting = false
  }

  /// The probe's cut-out kind named by the environment: `hole` is a hole on the top edge, anything else a notch.
  nonisolated static func probeKind(environment: [String: String]) -> CutoutKind {
    environment["NOTCHED_MEASURE_PROBE_KIND"] == "hole" ? .hole : .notch
  }

  /// What a session still needs before it can start, as the Measure tab lists it; empty when it can start.
  var sessionNeeds: [String] {
    var needs: [String] = []
    if !ready { needs.append("the display check to pass") }
    if seed == nil { needs.append("a fit of the notch") }
    return needs
  }

  var handleValid: Bool { MeasureSettings.isValid(handle: handle) }

  /// The alignment protocol the glass allows: reflection on glossy glass, a fixed head position on nano-texture.
  var alignment: Alignment { glass == .nanoTexture ? .fixed : .reflection }

  /// Reads the display and the saved seed again, and says why a saved seed is refused: when the seed's kind changes,
  /// and inside each check. Outside a check the display's chip shows the result at once.
  func refresh() { refresh(repeatingRefusal: true) }

  /// Checks the display: reads it and the saved seed at once, as `refresh` does, so `ready`, `problem` and the runners
  /// follow the new reading, and shows Checking until `checkMinimum` has passed since the check began, then the result,
  /// the same result as before included. A check begun while another waits replaces it. At launch, on Check again, on
  /// a screen change, and when the step's window comes forward.
  func check() { check(repeatingRefusal: true) }

  /// `check()`, naming a refused seed again only when `repeatingRefusal` or the refusal is new, as a screen change or
  /// the window coming forward does.
  func check(repeatingRefusal: Bool) {
    let began = ContinuousClock.now
    checkGeneration += 1
    let generation = checkGeneration
    checkTask?.cancel()
    displayCheck = .checking
    checkWaiting = true
    refresh(repeatingRefusal: repeatingRefusal)
    let end = began + checkMinimum
    let wait = checkWait
    checkTask = Task { [weak self] in
      await wait(end)
      guard let self, generation == self.checkGeneration else { return }
      self.checkWaiting = false
      self.displayCheck = self.displayFound
    }
  }

  /// Leaves the step for the notch fit (`onFitNotch`), which opens Measure again when it is left; nothing while a
  /// probe, session or camera target runs.
  func fitNotch() {
    guard activity == .idle else { return }
    onFitNotch()
  }

  /// Reads the display and the saved seed again; says why a saved seed is refused when `repeatingRefusal`, or else only
  /// when the refusal is not the one read last, so a screen change neither repeats it nor hides another message.
  private func refresh(repeatingRefusal: Bool) {
    defer {
      // a display with no screen to draw on reads as none
      displayFound = ready ? .ready : .problem(displayProblem ?? .noDisplay)
      if !checkWaiting { displayCheck = displayFound }
    }
    try? Storage.ensure()
    readLogs()
    problem = nil
    displayProblem = nil
    guard let reading = readDisplay() else {
      facts = nil
      problem = "No built-in display is active. Open the lid."
      displayProblem = .noDisplay
      updateCarryOn()
      return
    }
    let built = reading.facts
    facts = built
    availableSeedKinds = Storage.availableSeedKinds(built.key)
    screen = reading.screen
    space = reading.space
    if !built.geometry.isNative {
      displayProblem = .wrongSize
      problem =
        "The built-in display runs at \(built.geometry.framebufferWidth)×\(built.geometry.framebufferHeight) px, not the panel's own \(built.key.panelWidth)×\(built.key.panelHeight). Choose its default size in System Settings > Displays: only there does each screen pixel sit on one panel pixel."
    } else if built.fingerprint.reportedNotch == nil,
      let lack = Storage.noNotchProblem(
        chosen: seedKind, available: availableSeedKinds, holeFile: seedFileName(built.key, kind: .hole) ?? "")
    {
      problem = lack
      displayProblem = .noNotch
    } else if space == nil {
      displayProblem = .colourProfile
      problem = "The display's colour profile cannot be made linear, so stimuli cannot be drawn in linear light."
    }
    // a hole seed that is gone (or never was) leaves the notch seed chosen
    let settled = Storage.settledSeedKind(chosen: seedKind, available: availableSeedKinds)
    if settled != seedKind {
      seedKind = settled
      return
    }
    let read = Storage.readSeed(built.key, kind: seedKind)
    seed = read.seed
    let known = seedRefusal
    seedRefusal = read.refusal
    if let refusal = read.refusal, repeatingRefusal || refusal != known {
      message = "The saved seed is not used: \(refusal)."
    }
    findUnfinished()
  }

  /// Reads the sessions folder for the newest unfinished log of the chosen seed kind, and works out `carryOn` from it.
  /// The read replays a log, which takes seconds for a long one, so it runs off the main thread, and Carry on is not
  /// offered until it lands. While a probe, session or camera target runs the answer is left as it was: the log a
  /// session writes is read once it ends.
  private func findUnfinished() {
    if activity == .idle {
      let stamps = [seedKind.rawValue] + logs.map(Self.stamp)
      if let lastRead, stamps == lastRead.stamps {
        unfinished = lastRead.found
        // a read in flight for other logs would land after this answer: it is dropped
        if unfinishedReading != nil {
          unfinishedGeneration += 1
          unfinishedReading = nil
        }
      } else if stamps != unfinishedReading {
        unfinishedGeneration += 1
        let generation = unfinishedGeneration
        unfinishedReading = stamps
        unfinished = nil
        let logs = logs
        let kind = seedKind
        let read = readUnfinished
        offerTask = Task { [weak self] in
          let found = await read(logs, kind)
          guard let self, generation == self.unfinishedGeneration else { return }
          self.unfinished = found
          self.lastRead = (stamps, found)
          self.unfinishedReading = nil
          self.updateCarryOn()
        }
      }
    }
    updateCarryOn()
  }

  /// A log's path, size and modification time, which change whenever a line is written to it. It reads no state of
  /// the model, so it is nonisolated: Swift 6.0 treats `logs.map(Self.stamp)` as a call from outside the main actor.
  nonisolated static func stamp(_ url: URL) -> String {
    let a = try? FileManager.default.attributesOfItem(atPath: url.path)
    let modified = (a?[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
    return "\(url.path) \((a?[.size] as? Int) ?? -1) \(modified)"
  }

  /// What a session started now would record of the display, the seed and the observer; nil without a display, a
  /// colour space or a seed.
  private var sessionFit: SessionFit? {
    guard let f = facts, let space, let seed else { return nil }
    return SessionFit.startedNow(key: f.key, colourProfile: space.name, seed: seed, observer: handle)
  }

  /// Works out `carryOn` from the log last read and the display, seed and handle as they are now.
  private func updateCarryOn() {
    carryOn = sessionFit.map { Storage.carryOn(unfinished, fit: $0) } ?? .none
  }

  var ready: Bool { problem == nil && facts != nil && screen != nil && space != nil }

  /// The kind of `problem`, for the display's chip; nil when there is none.
  @ObservationIgnored private var displayProblem: DisplayProblem?

  /// Why Probe a file and Run probe are dimmed while a session runs or waits between blocks; nil when they are not, or
  /// when the display or a hole seed dims them as well, which the Display section's problem line or the picker shows.
  var probeWait: String? {
    switch activity {
    case .measuring, .betweenBlocks:
      ready && seedKind != .hole ? "Run probe is off until the session is finished." : nil
    case .idle, .probing, .showingTarget: nil
    }
  }

  /// The screens changed: the Display section reads the display again, a refused seed is named again only when the
  /// refusal is new, and a runner up follows the built-in display's screen while there is one, stops while the display
  /// differs from the one it started on, and carries on once back.
  private func screensChanged() {
    check(repeatingRefusal: false)
    let runners: [DisplayHolding?] = [probeRunner, taskRunner, targetViewer]
    guard let start = runnerStart, let runner = runners.compactMap({ $0 }).first else { return }
    let changed = displayChange != nil
    displayChange = DisplayChange.change(from: start, to: facts.map { DisplayState($0, space: space) })
    displayBack = displayChange == nil && (changed || displayBack)
    // a new mode resizes the screen; with no built-in display, `screen` is the one last read
    let frame = facts == nil ? nil : screen?.frame
    if let displayChange {
      // placed first, so the card is laid out on the screen as it is now
      if let frame { runner.place(frame: frame) }
      runner.displayChanged(displayChange)
    } else if let frame {
      runner.displayBack(frame: frame)
    }
  }

  /// The runner ended: nothing is held any more.
  private func runnerEnded() {
    runnerStart = nil
    displayChange = nil
    displayBack = false
  }

  // MARK: seed

  /// Runs the panel probe, starting from the reported rectangle with rounded corners, or from a row-mask file.
  func startProbe(from maskFile: URL? = nil) {
    guard seedKind == .notch, ready, let f = facts, let screen, let space, let n = f.fingerprint.reportedNotch,
      activity == .idle
    else { return }
    var start: RowMask
    if let url = maskFile {
      guard let data = FileManager.default.contents(atPath: url.path) else {
        message = "No file at \(url.path)."
        return
      }
      guard let m = RowMask.decodeJSON([UInt8](data)), m.panelWidth == f.key.panelWidth,
        m.panelHeight == f.key.panelHeight
      else {
        message =
          "\(url.lastPathComponent) is not a row-mask file for this "
          + "\(f.key.panelWidth)×\(f.key.panelHeight) panel."
        return
      }
      start = m
    } else {
      let s = f.fingerprint.scale
      let r = PixelRect(
        x: Int((n.x * s).rounded()), y: 0, width: Int((n.width * s).rounded()), height: Int((n.height * s).rounded()))
      start = probeStart(
        reported: r, model: f.key.modelIdentifier, panelWidth: f.key.panelWidth, panelHeight: f.key.panelHeight,
        radius: Double(r.height) / 4)
    }
    start.model = f.key.modelIdentifier
    activity = .probing
    runnerStart = DisplayState(f, space: space)
    let stage: (PanelInput) -> Stage = { [makeStage] in makeStage($0, screen, space) }
    probeRunner = ProbeRunner(start: start, kind: probeKind, stage: stage) { [weak self] probe in
      guard let self else { return }
      self.activity = .idle
      self.probeRunner = nil
      self.runnerEnded()
      guard let probe else {
        self.message = "Probe left without saving."
        return
      }
      let kept = Storage.probeRecordNote(
        Result { () throws(WriteFailure) in try Storage.saveProbeRecord(probe.record(date: today()), key: f.key) })
      let contributor = self.handleValid ? self.handle : "observer"
      let outcome: ProbeSeedOutcome
      do {
        outcome = try probeSeedOutcome(
          probe, kind: self.probeKind, key: f.key, fingerprint: f.fingerprint, contributor: contributor, date: today())
      } catch {
        self.message = "The probe result is not a valid seed: \(error)"
        return
      }
      switch outcome {
      case .problems(let problems):
        self.message =
          "No seed saved: " + problems.joined(separator: "; ")
          + ".\n\nProbe again, or use \(ButtonName.probeFile.title) to start from a closer outline." + kept
      case .seed(let p):
        do {
          try Storage.saveSeed(p, kind: self.probeKind)
          // a hole seed has a file of its own: the notch seed in use stays, and the picker offers the hole
          if self.seedKind == self.probeKind { self.seed = p } else { self.refresh() }
          self.message =
            "Seed saved: \(probe.placed) of \(probe.edgeCount) edges placed"
            + (probe.unresolved.isEmpty ? "." : "; \(probe.unresolved.count) kept their start value.") + kept
        } catch {
          self.message = "The probe result is not a valid seed: \(error)"
        }
      }
    }
    probeRunner?.begin()
  }

  /// Shows the frames of the camera session file `url` full screen on the built-in display: the session's target,
  /// drawn by the same core functions `notched target` uses. Nothing is recorded.
  func showCameraTarget(_ url: URL) {
    guard ready, let f = facts, let screen, let space, activity == .idle else { return }
    do {
      guard let data = FileManager.default.contents(atPath: url.path) else {
        message = "No file at \(url.path)."
        return
      }
      let spec = try TargetSpec.decode(try JSONValue.parse([UInt8](data)))
      if let problem = TargetViewerState.problem(session: spec.key, display: f.key) {
        message = problem
        return
      }
      let startURL = url.deletingLastPathComponent().appendingPathComponent(spec.start)
      let plan = try targetPlan(spec, start: try loadProfile(atPath: startURL.path))
      activity = .showingTarget
      runnerStart = DisplayState(f, space: space)
      targetViewer = TargetViewer(
        space: space, plan: plan, key: f.key,
        done: { [weak self] in
          self?.activity = .idle
          self?.targetViewer = nil
          self?.runnerEnded()
        }, stage: { makeStage($0, screen, space) })
      targetViewer?.begin()
    } catch {
      activity = .idle
      message = (error as? NotchedError)?.message ?? "\(error)"
    }
  }

  /// Uses a row-mask file directly as the seed, without probing.
  func importSeed(_ url: URL) {
    guard seedKind == .notch, let f = facts else { return }
    guard let data = FileManager.default.contents(atPath: url.path) else {
      message = "No file at \(url.path)."
      return
    }
    guard let m = RowMask.decodeJSON([UInt8](data)) else {
      message = "\(url.lastPathComponent) is not a row-mask file."
      return
    }
    guard m.panelWidth == f.key.panelWidth, m.panelHeight == f.key.panelHeight else {
      message = "That mask is for a \(m.panelWidth)×\(m.panelHeight) panel."
      return
    }
    let problems = seedProblems(m)
    guard problems.isEmpty else {
      message = "That mask can't seed a session: " + problems.joined(separator: "; ") + "."
      return
    }
    do {
      let p = try seedProfile(
        from: m, key: f.key, fingerprint: f.fingerprint, method: .rowMask,
        contributor: handleValid ? handle : "observer", date: today())
      try Storage.saveSeed(p)
      seed = p
      message = "Seed imported. A probe from it gives a closer start."
    } catch {
      message = "That mask does not make a valid seed: \(error)"
    }
  }

  // MARK: session

  /// The header of a session started now on display `f`, in colour space `space`, from `seed`, behind `glass`.
  func sessionHeader(
    _ f: DisplayFacts, space: LinearDisplaySpace, seed: Profile, glass: CoverGlass
  ) throws -> SessionHeader {
    var rng = SystemRandomNumberGenerator()
    return SessionHeader(
      date: today(), observer: handle, simulated: false, glass: glass, alignment: alignment,
      // the stripe layout is assumed, not read from the panel: recorded so a corrected one can re-reduce the log
      colourProfile: space.name, subpixels: .assumed,
      key: f.key, fingerprint: f.fingerprint, start: seed.polygon,
      plan: try samplePlan(
        contour: seed.polygon, panelWidth: f.key.panelWidth, panelHeight: f.key.panelHeight, seedKind: seedKind),
      seed: rng.next())
  }

  func startSession() {
    guard ready, let f = facts, let screen, let space, let seed, handleValid else { return }
    do {
      let header = try sessionHeader(f, space: space, seed: seed, glass: glass)
      let run = try ObserverRun(header: header)
      let url = Storage.newSessionURL(date: header.date)
      let log: SessionLog
      do { log = try SessionLog.create(run: run, at: url) } catch {
        activity = .idle
        message = Storage.logCreateMessage(error)
        return
      }
      begin(log, url: url, facts: f, screen: screen, space: space)
    } catch {
      activity = .idle
      let reason = (error as? NotchedError)?.message ?? "\(error)"
      message = Storage.sessionStartMessage(
        reason: reason, kind: seedKind, holeFile: seedFileName(f.key, kind: .hole) ?? "")
    }
  }

  /// Carries on the offered unfinished session in its own file, from the next trial, after "close one eye" and the
  /// block's alignment. The log is locked, read and checked again first; when it cannot carry on, a message says why
  /// and that its answers are untouched.
  func carryOnSession() {
    guard carryOnTask == nil, ready, seed != nil, handleValid,
      case .offered(let url, _, _, _, _) = carryOn, let fit = sessionFit
    else { return }
    let visit = visit
    carryOnTask = Task { [weak self] in
      let carried = await Task.detached {
        CarriedOn(Result { () throws(WriteFailure) in try SessionLog.carryOn(at: url, fit: fit).log })
      }.value
      // the step was left, or closed, while the log was read: the lock goes with the log, and nothing runs
      guard let self, self.visit == visit else { return }
      self.carryOnTask = nil
      switch carried.result {
      case .success(let log):
        // the display may have gone while the log was read: the lock goes with the log, and nothing runs
        guard self.ready, self.activity == .idle, let f = self.facts, let screen = self.screen, let space = self.space
        else { return }
        self.begin(log, url: url, facts: f, screen: screen, space: space)
      case .failure(let error):
        self.message = Storage.carryOnFailedMessage(error)
        self.findUnfinished()
      }
    }
  }

  /// Runs the session written to `log` at `url` on display `f`, drawn on `screen` in `space`.
  private func begin(_ log: SessionLog, url: URL, facts f: DisplayFacts, screen: NSScreen, space: LinearDisplaySpace) {
    sessionLog = url
    activity = .measuring
    estimate = nil
    runnerStart = DisplayState(f, space: space)
    taskRunner = TaskRunner(
      log: log, onBlockEnd: { [weak self] next in self?.blockEnded(next: next) },
      onFinished: { [weak self] failure in self?.sessionFinished(failure) },
      onNanoTexture: { [weak self] in self?.glass = .nanoTexture }, stage: { makeStage($0, screen, space) })
    taskRunner?.beginBlock()
  }

  /// The read of the logs in flight, if any: the one that sets `carryOn` when it lands.
  private var pendingOffer: Task<Void, Never>? { unfinishedReading == nil ? nil : offerTask }

  /// Continues the session the home screen offered, by the rules the Measure card's Continue follows: once the
  /// offer is worked out, the offered session continues; otherwise a message says why not. The home screen reads the
  /// offer by the same rules, so it offers no session the Measure card would refuse.
  func resumeSavedSession() {
    guard resumeTask == nil else { return }
    let visit = visit
    resumeTask = Task { [weak self] in
      // a read dropped for a newer one lands first; the newer is waited for in turn
      while let read = self?.pendingOffer { await read.value }
      // the model is not held while the log is read, so closing the step lets it go
      let carrying = self?.resumeOnceOffered(visit: visit)
      await carrying?.value
    }
  }

  /// What `resumeSavedSession` does once the offer is worked out: presses Continue, returning its task, or says why
  /// not. Does nothing when the step was left since the press, as `visit` tells.
  private func resumeOnceOffered(visit: Int) -> Task<Void, Never>? {
    guard self.visit == visit else { return nil }
    resumeTask = nil
    guard activity == .idle else { return nil }
    guard ready else {
      message = "The saved session continues once the display check passes."
      return nil
    }
    switch carryOn {
    case .offered:
      guard sessionNeeds.isEmpty else {
        message = "To continue the saved session: \(sessionNeeds.joined(separator: "; "))."
        return nil
      }
      carryOnSession()
      return carryOnTask
    case .notOffered:
      message = Storage.carryOnLine(carryOn)
    case .none:
      message = "No unfinished session is saved."
    }
    return nil
  }

  /// Leaves the step: a probe, session or camera target on the panel is put away, nothing more is written, and
  /// nothing is reduced. A session's log holds every answer given, and its lock goes at once, so the home screen and the
  /// next visit offer to continue it.
  func leave() {
    // a Continue in flight starts nothing once it lands
    visit += 1
    for task in [resumeTask, carryOnTask] { task?.cancel() }
    resumeTask = nil
    carryOnTask = nil
    // a pause after the last answer may keep the runner, and so its writer, a moment longer
    (taskRunner?.log.sink as? LogWriter)?.release()
    for runner in [probeRunner, taskRunner, targetViewer] as [DisplayHolding?] { runner?.leave() }
    probeRunner = nil
    taskRunner = nil
    targetViewer = nil
    activity = .idle
    runnerEnded()
    readLogs()
  }

  func continueSession() {
    displayBack = false
    activity = .measuring
    taskRunner?.beginBlock()
  }

  private func blockEnded(next: Int) {
    // a change and its return during the block are the stage's to show, not the card's
    displayBack = false
    activity = .betweenBlocks(next: next)
    guard let url = sessionLog else { return }
    updateEstimate(url)
  }

  /// The session ended: reduced and shown as the report, or, when it stopped on an answer that could not be saved, a
  /// message saying where it stopped and what is on disk, left for the person to reduce, so no later message hides it.
  private func sessionFinished(_ failure: WriteFailure?) {
    let failed = (taskRunner?.log.run.completed ?? 0) + 1
    // the lock goes now, not when the runner ends after this call, so the log can be offered to carry on
    (taskRunner?.log.sink as? LogWriter)?.release()
    activity = .idle
    taskRunner = nil
    runnerEnded()
    readLogs()
    findUnfinished()
    if let failure {
      let exists = FileManager.default.fileExists(atPath: failure.file.path)
      if exists { selected = [failure.file] }
      message = Storage.sessionStoppedMessage(failure, failed: failed, fileExists: exists)
      return
    }
    if let url = sessionLog {
      selected = [url]
      reduceSelected()
    }
  }

  // MARK: reports

  /// The selected logs, in the order they are reduced: by name.
  var selectedLogs: [URL] { selected.sorted { $0.lastPathComponent < $1.lastPathComponent } }

  /// The selection's reduction, when it was reduced while the window is open and none of its logs has changed since.
  var selectedReduction: SelectionReduction? { selected.isEmpty ? nil : reductions[selected] }

  /// The selection's report; nil before it is reduced, or when it could not be.
  var report: ObserverReport? { selectedReduction?.outcome.report }

  /// The subpixel layout each of the report's logs assumed, for Details' stripe order line.
  var reportLayouts: [SubpixelLayout] { selectedReduction?.outcome.layouts ?? [] }

  /// Why the selection could not be reduced; nil before a reduction, and after one that worked.
  var reductionFailure: String? { selectedReduction?.outcome.failure }

  /// The Report's list rows, one for each log in `logs`, named by day (146.4).
  var sessionRows: [SessionRow] { Storage.sessionRows(sessions) }

  /// The selection named by its days, as its rows name them, in list order: "19 December a and 18 December".
  var selectionName: String {
    let titles = sessionRows.filter { selected.contains($0.url) }.map(\.title)
    guard let last = titles.last else { return "" }
    return titles.count == 1 ? last : titles.dropLast().joined(separator: ", ") + " and " + last
  }

  /// The card's line when the selection could not be reduced: the sessions by day, and why (146.6).
  var reductionFailureLine: String? {
    reductionFailure.map { "\(selectionName) could not be reduced: \($0.hasSuffix(".") ? String($0.dropLast()) : $0)." }
  }

  /// Whether the selection's reduction is running now.
  var reducingSelected: Bool { reducingSelection != nil && reducingSelection == selected }

  /// Why Reduce cannot act now: another selection is being reduced. Nil when it can, or nothing is selected.
  var reduceBlocked: String? {
    guard !selected.isEmpty, let running = reducingSelection, running != selected else { return nil }
    return "Another reduction is under way."
  }

  /// The Mac a session or a profile of the model identifier `id` was measured on, as a card's title names it: this
  /// Mac's name when `id` is this Mac's, or the display is not known, and the name is listed; else `id` (146.13).
  func macTitle(_ id: String) -> String {
    let thisMac = facts.map { $0.key.modelIdentifier == id } ?? true
    return thisMac ? macName ?? id : id
  }

  /// The model identifier of the Mac the selected sessions were measured on; nil when none reads, or they differ.
  var selectionModelIdentifier: String? {
    let ids = Set(sessions.filter { selected.contains($0.url) }.compactMap(\.entry?.modelIdentifier))
    return ids.count == 1 ? ids.first : nil
  }

  /// Selects the newest session when none is selected, or the selected ones are no longer listed (146.4).
  func selectNewestIfNone() {
    guard let newest = logs.first, selected.isEmpty || !selected.isSubset(of: Set(logs)) else { return }
    selected = [newest]
  }

  /// Moves the selection one row down the list (`by` 1) or up (-1), from the row last moved to while it is selected,
  /// else the first selected; `extending` adds the row to the selection, as ⇧ does. Nothing selected selects the newest; the ends of the list stop it (146.11).
  func moveSelection(by step: Int, extending: Bool) {
    guard !logs.isEmpty else { return }
    let anchor = selectionAnchor.flatMap { selected.contains($0) ? logs.firstIndex(of: $0) : nil }
    let current = anchor ?? logs.firstIndex { selected.contains($0) }
    guard let current else {
      selected = [logs[0]]
      selectionAnchor = logs[0]
      return
    }
    let next = logs[min(max(current + step, 0), logs.count - 1)]
    selected = extending ? selected.union([next]) : [next]
    selectionAnchor = next
  }

  /// The row the keyboard last moved the selection to; the next move goes on from it.
  @ObservationIgnored private var selectionAnchor: URL?

  /// Reduces the selected logs together and keeps the result under that selection, shown while it stays selected. A
  /// second press while a reduction runs starts nothing (146.5).
  func reduceSelected() {
    guard !selected.isEmpty, reducingSelection == nil else { return }
    let selection = selected
    let urls = selectedLogs
    // read before the logs are, so a line written during the reduction makes the result stale
    let stamps = urls.map(Self.stamp)
    reducingSelection = selection
    let reduce = reduceLogs
    Task { [weak self] in
      let outcome = await reduce(urls)
      guard let self else { return }
      self.reductions[selection] = SelectionReduction(stamps: stamps, outcome: outcome)
      self.reducingSelection = nil
      if selection == self.selected { self.exportedPath = nil }
    }
  }

  /// Drops each kept reduction one of whose logs has changed or gone since it was read, so a changed log is reduced
  /// again and never shows an older report.
  private func dropStaleReductions() {
    reductions = reductions.filter { selection, kept in
      kept.stamps == selection.sorted { $0.lastPathComponent < $1.lastPathComponent }.map(Self.stamp)
    }
  }

  /// `logs` read as the Report lists them; a log whose stamp is the one last read keeps its entry unread.
  private static func sessionFiles(_ logs: [URL], known: [SessionFile]) -> [SessionFile] {
    let kept = Dictionary(known.map { (stamp($0.url), $0) }, uniquingKeysWith: { a, _ in a })
    return logs.map { url in kept[stamp(url)] ?? Storage.sessionFiles([url])[0] }
  }

  /// Reads the session logs again, and drops the reductions of any that changed.
  private func readLogs() {
    logs = Storage.sessionLogs()
    dropStaleReductions()
  }

  /// Reduces the logs at `urls` together: the report, with the layout each log assumed, or why not.
  nonisolated static func reduce(_ urls: [URL]) -> SelectionReduction.Outcome {
    do {
      let logs = try urls.map { url -> TrialLog in
        guard let data = FileManager.default.contents(atPath: url.path) else {
          throw NotchedError(.file, "\(url.lastPathComponent) cannot be read")
        }
        return try TrialLog.parse([UInt8](data))
      }
      return .reduced(try reduceObserverLogs(logs), layouts: logs.map(\.header.subpixels))
    } catch {
      return .failed((error as? NotchedError)?.message ?? "\(error)")
    }
  }

  /// Works out the estimate between blocks from the session's log so far; it stays as it was when that fails.
  private func updateEstimate(_ url: URL) {
    estimateUpdating = true
    let reduce = reduceLogs
    Task { [weak self] in
      let outcome = await reduce([url])
      guard let self else { return }
      self.estimateUpdating = false
      self.estimate = outcome.report
    }
  }

  func export(profile: Profile) {
    guard let url = chooseProfileDestination("\(profile.id).json") else { return }
    export(profile: profile, to: url)
  }

  /// Writes `profile` to `url` and records the path in `exportedPath`; on a failed write clears it and says why in
  /// `saveFailure`, on the card, and Save stays on (146.6).
  func export(profile: Profile, to url: URL) {
    do {
      try Data(try profile.fileBytes()).write(to: url, options: .atomic)
      exportedPath = url.path
      saveFailure = nil
    } catch {
      exportedPath = nil
      saveFailure = "\(url.lastPathComponent) could not be saved: \(WriteFailure(file: url, error: error).reason)."
    }
  }

  func exportLogs() {
    guard let dir = chooseLogsFolder() else { return }
    let urls = Array(selected)
    if let failed = Storage.exportMessage(Storage.exportLogs(urls, to: dir), total: urls.count) { message = failed }
  }

  func inspect() {
    guard let url = chooseProfile() else { return }
    inspect(url)
  }

  /// Opens the profile at `url` in the Inspector; one that cannot be read says why in `inspectFailure` and leaves the
  /// profile open before in place (146.6).
  func inspect(_ url: URL) {
    guard let data = FileManager.default.contents(atPath: url.path) else {
      inspectFailure = "\(url.lastPathComponent) cannot be opened."
      return
    }
    do {
      let r = try validateProfile(bytes: [UInt8](data))
      guard r.ok, let p = r.profile else {
        inspectFailure =
          "\(url.lastPathComponent) is not a valid profile: " + r.problems.prefix(3).joined(separator: "; ") + "."
        return
      }
      inspected = p
      inspectFailure = nil
    } catch {
      inspectFailure = "\(url.lastPathComponent) is not a profile: \((error as? NotchedError)?.message ?? "\(error)")."
    }
  }
}

/// A selection's reduction, kept while the window is open (146.5).
struct SelectionReduction: Sendable {
  /// What the reduction gave.
  enum Outcome: Sendable {
    /// The report, with the subpixel layout each log assumed.
    case reduced(ObserverReport, layouts: [SubpixelLayout])
    /// Why the logs could not be read or reduced.
    case failed(String)

    var report: ObserverReport? {
      if case .reduced(let r, _) = self { r } else { nil }
    }
    var layouts: [SubpixelLayout] {
      if case .reduced(_, let layouts) = self { layouts } else { [] }
    }
    var failure: String? {
      if case .failed(let reason) = self { reason } else { nil }
    }
  }

  /// Each log's stamp (`AppModel.stamp`) when the reduction read it, in the order reduced; a change drops the entry.
  var stamps: [String]
  var outcome: Outcome
}

/// A log carried on off the main thread, handed to the main actor once: the background task that made it keeps no
/// reference, so nothing else touches its writer.
private final class CarriedOn: @unchecked Sendable {
  let result: Result<SessionLog, WriteFailure>
  init(_ result: Result<SessionLog, WriteFailure>) { self.result = result }
}

/// A probe over `start` for a cut-out of `kind`: a hole on the top edge probes every row.
func makeProbe(start: RowMask, kind: CutoutKind) -> Probe {
  Probe(start: start, rows: defaultProbeRows(start, kind: kind))
}

/// What a finished probe makes: the reasons it cannot seed a session, or the seed profile, stating a hole on the top
/// edge when `kind` is a hole and a notch otherwise.
enum ProbeSeedOutcome {
  case problems([String])
  case seed(Profile)
}

func probeSeedOutcome(
  _ probe: Probe, kind: CutoutKind, key: ProfileKey, fingerprint: Fingerprint, contributor: String, date: String
) throws -> ProbeSeedOutcome {
  let problems = probe.seedProblems(updated: date, kind: kind)
  guard problems.isEmpty else { return .problems(problems) }
  return .seed(
    try seedProfile(
      from: probe.result(updated: date), key: key, fingerprint: fingerprint, method: .probe, contributor: contributor,
      date: date, cutout: kind == .hole ? .hole(.topEdge) : nil))
}
