import AppKit
import Foundation
import NotchedCore
import NotchedMac
import Testing

@testable import NotchedMeasure

/// A model reading `reader`, told of screen changes on `centre`, its runners drawing on `stage`, with a notch seed
/// saved for the display, a handle and a glass: ready to start a session or a probe. Runs inside a storage root.
@MainActor func readyModel(
  reader: DisplayReader, centre: NotificationCenter, stage: RecordingStage, defaults: UserDefaults
) throws -> AppModel {
  try Storage.saveSeed(try CarryOnFixture.modelSeed())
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

/// Logs a session can carry on from, written as the app writes them, and answered by ReportFixture's simulated
/// observer. Sessions are short (2 trials a point, 8 a calibration point) so a test answers into block 3 in seconds.
enum CarryOnFixture {
  static let fit = SessionFit(
    key: DisplayPauseTests.key, subpixels: .assumed, colourProfile: "Display P3", start: ReportFixture.evenStart,
    observer: "t1")

  /// A notch session's header for `fit`'s display, seed and observer, or another seed outline `start`.
  static func header(
    trialsPerPoint: Int = 2, calibrationTrials: Int = 8, simulated: Bool = false,
    start: [Point<PanelPixels>] = fit.start
  ) throws -> SessionHeader {
    SessionHeader(
      date: "2026-01-05", observer: fit.observer, simulated: simulated, glass: .glossy, alignment: .reflection,
      colourProfile: fit.colourProfile, subpixels: fit.subpixels, key: fit.key,
      fingerprint: Fingerprint(reportedNotch: Rect(x: 662, y: 0, width: 188, height: 32), scale: 2), start: start,
      plan: try samplePlan(contour: start, panelWidth: fit.key.panelWidth, panelHeight: fit.key.panelHeight),
      seed: 7, trialsPerPoint: trialsPerPoint, calibrationTrials: calibrationTrials)
  }

  /// The notch seed `readyModel` saves for the display: a notch with round corners and shoulders, which a session's
  /// sample plan can place its points on.
  static func modelSeed() throws -> Profile {
    let contour = ReportFixture.evenStart.map { ContourVertex(x: $0.x, y: $0.y, sigma: 0.5) }
    return try Profile(
      id: "seed", key: DisplayPauseTests.key, fingerprint: Fingerprint(reportedNotch: nil, scale: 2),
      contour: contour, status: .seed, scope: .device,
      measurements: [Measurement(method: .probe, version: "0.1.0", date: "2026-11-07", contributor: "t")]
    ).sealed()
  }

  /// A run of `header` answered while `going` holds, aligned at each new block as the app asks.
  static func answered(_ header: SessionHeader, while going: (ObserverRun) -> Bool) throws -> ObserverRun {
    var run = try ObserverRun(header: header)
    var observer = ReportFixture.observer()
    var block = 0
    while going(run), let t = run.next() {
      if t.block != block {
        block = t.block
        observer.align(to: run.ring(block: block))
        run.confirmAlignment()
      }
      run.record(observer.answer(t.point, x: t.x), milliseconds: 1750)
    }
    return run
  }

  /// A run of `header` stopped after its first answer in block 3.
  static func stoppedInBlock3(_ header: SessionHeader) throws -> ObserverRun {
    try answered(header) { $0.records.last?.block != 3 }
  }

  /// `header()` stopped after its first answer in block 3, answered once for the whole test run: a debug build takes
  /// seconds to answer it, and the model tests, which share the main actor, would each wait for the others' answering.
  private static let stopped = Result { try stoppedInBlock3(try header()) }

  /// `header()` stopped after its first answer in block 3, as `stopped` holds it.
  static func stoppedInBlock3() throws -> ObserverRun { try stopped.get() }

  /// A session that fits a ready model, from `modelSeed()`, stopped after its first answer in block 3; answered once
  /// for the whole test run, as `stopped` is.
  private static let stoppedForModel = Result {
    try stoppedInBlock3(try header(start: try modelSeed().polygon))
  }

  /// `stoppedForModel`'s run.
  static func stoppedInBlock3ForModel() throws -> ObserverRun { try stoppedForModel.get() }

  /// The session of `stoppedForModel` stopped after its third answer, in block 1: a log that replays in a moment, for
  /// tests that need an unfinished log but not where in it the session stopped.
  private static let stoppedEarly = Result {
    try answered(try header(start: try modelSeed().polygon)) { $0.completed < 3 }
  }

  /// `stoppedEarly`'s run.
  static func stoppedEarlyForModel() throws -> ObserverRun { try stoppedEarly.get() }

  /// `bytes` written to `name` in the sessions folder.
  @discardableResult
  static func write(_ bytes: [UInt8], as name: String) throws -> URL {
    try Storage.ensure()
    let url = Storage.sessions.appendingPathComponent(name)
    try Data(bytes).write(to: url)
    return url
  }

  static func contents(_ url: URL) throws -> [UInt8] { [UInt8](try Data(contentsOf: url)) }

  /// `bytes`, a log, with its last trial claiming a number 5 past the one the run asks, so its trials do not replay;
  /// and the number the run asks.
  static func misnumbered(_ bytes: [UInt8]) -> (bytes: [UInt8], n: Int) {
    var lines = bytes.split(separator: 0x0a).map(Array.init)
    let last = String(decoding: lines.removeLast(), as: UTF8.self)
    let n = lines.count
    lines.append(Array(last.replacingOccurrences(of: "\"n\":\(n)", with: "\"n\":\(n + 5)").utf8))
    return (lines.joined(separator: [0x0a]) + [0x0a], n)
  }

  /// Saves a hole seed for `DisplayPauseTests.key`'s display: a circle of radius 20 at (1512, 60), clockwise.
  static func saveHoleSeed() throws {
    let n = 800
    let contour = (0..<n).map { k -> ContourVertex in
      let a = -Double.pi / 2 + 2 * Double.pi * Double(k) / Double(n)
      return ContourVertex(x: 1512 + 20 * cos(a), y: 60 + 20 * sin(a), sigma: nil)
    }
    let p = try Profile(
      id: "hole", key: DisplayPauseTests.key, fingerprint: Fingerprint(reportedNotch: nil, scale: 2),
      contour: contour, status: .seed, scope: .device,
      measurements: [Measurement(method: .handFit, version: "0.1.0", date: "2026-11-07", contributor: "t")],
      cutout: .hole(.interior)
    ).sealed()
    try Storage.saveSeed(p, kind: .hole)
  }
}

/// Holds each read of the logs a model starts until the test lets it go, numbered from 0 in the order they start. A
/// wait that lasts `turns` turns of the main actor records an issue and goes on, so a read the test never lets go fails
/// the test instead of hanging it. A wait resumed in time stops its timer, so it wakes the main actor no more.
actor HeldReads {
  /// Turns of the main actor a wait lasts. Other tests holding the main actor spend none, so a held read can always be
  /// let go; half the budget of the test's own waits, so a read never let go fails by its own name before the wait on
  /// the task that reads it does.
  private let turns: Int
  private var started = 0
  private var released: Set<Int> = []
  private var waiting: [Int: CheckedContinuation<Void, Never>] = [:]
  private var watching: [Int: CheckedContinuation<Void, Never>] = [:]
  private var waitTimers: [Int: Task<Void, Never>] = [:]
  private var watchTimers: [Int: Task<Void, Never>] = [:]

  init(turns: Int = MainActorTurns.budget / 2) { self.turns = turns }

  /// Reads `logs` for the newest unfinished log of `kind` now, then waits to be let go before handing it back.
  func read(_ logs: [URL], kind: CutoutKind) async -> UnfinishedLog? {
    let found = Storage.newestUnfinishedLog(logs, kind: kind)
    let n = started
    started += 1
    watching.removeValue(forKey: n)?.resume()
    watchTimers.removeValue(forKey: n)?.cancel()
    if !released.contains(n) {
      waitTimers[n] = expire { $0.waiting.removeValue(forKey: n).map { ($0, "read \(n) was never let go") } }
      await withCheckedContinuation { waiting[n] = $0 }
    }
    return found
  }

  /// Returns once read `n` has read the logs.
  func untilRead(_ n: Int) async {
    if started <= n {
      watchTimers[n] = expire { $0.watching.removeValue(forKey: n).map { ($0, "read \(n) never started") } }
      await withCheckedContinuation { watching[n] = $0 }
    }
  }

  /// Lets read `n` land, now or as soon as it starts.
  func release(_ n: Int) {
    released.insert(n)
    waiting.removeValue(forKey: n)?.resume()
    waitTimers.removeValue(forKey: n)?.cancel()
  }

  /// After `turns` turns of the main actor, resumes the wait `take` removes, if it is still there, and records why it
  /// lasted; cancelled, it stops counting and does neither.
  private func expire(
    _ take: @escaping @Sendable (isolated HeldReads) -> (CheckedContinuation<Void, Never>, String)?
  ) -> Task<Void, Never> {
    let turns = turns
    return Task {
      guard await MainActorTurns.spend(turns) else { return }
      await self.timeOut(take)
    }
  }

  private func timeOut(_ take: @Sendable (isolated HeldReads) -> (CheckedContinuation<Void, Never>, String)?) {
    guard let (wait, why) = take(self) else { return }
    Issue.record("\(why) within \(turns) turns of the main actor")
    wait.resume()
  }
}

/// Carrying on an unfinished session: which log is offered and why another is not, the file cut back to whole lines
/// before the first new answer, and the lock that keeps a second copy of the app from writing to it.
struct CarryOnTests {
  /// AC1, the offer: a log stopped in block 3 is offered with its block and its answers.
  @Test func aLogStoppedInBlock3IsOfferedWithItsBlock() throws {
    try withTemporaryStorageRoot {
      let run = try CarryOnFixture.stoppedInBlock3()
      let url = try CarryOnFixture.write(try run.logBytes(), as: "2026-01-05-1.jsonl")
      let offer = Storage.carryOn(Storage.newestUnfinishedLog([url], kind: .notch), fit: CarryOnFixture.fit)
      #expect(
        offer
          == .offered(url: url, block: 3, blocks: 8, answers: run.completed, total: run.totalTrials))
      #expect(
        Storage.carryOnLine(offer)
          == "The session of 2026-01-05 stopped in block 3 of 8, after \(run.completed) of \(run.totalTrials) answers.")
      // stopped on block 2's last answer, it carries on in block 3, and the offer names block 3
      let atEnd = try CarryOnFixture.answered(try CarryOnFixture.header()) { $0.currentBlock < 3 }
      try #require(atEnd.records.last?.block == 2)
      try CarryOnFixture.write(try atEnd.logBytes(), as: "2026-01-05-1.jsonl")
      #expect(
        Storage.carryOn(Storage.newestUnfinishedLog([url], kind: .notch), fit: CarryOnFixture.fit)
          == .offered(url: url, block: 3, blocks: 8, answers: atEnd.completed, total: atEnd.totalTrials))
      #expect(
        Storage.carryOnLine(.offered(url: url, block: 3, blocks: 8, answers: 1104, total: 2975))
          == "The session of 2026-01-05 stopped in block 3 of 8, after 1,104 of 2,975 answers.")
    }
  }

  /// A last line cut short, the way a crash leaves it.
  private static let cutShort = Array(#"{"aligned":true,"answer":"pos"#.utf8)

  /// AC2: a last line cut short is still offered; carrying on removes it before the first new answer, and the file
  /// parses then and after each answer.
  @Test func aLastLineCutShortIsRemovedBeforeTheFirstNewAnswer() throws {
    try withTemporaryStorageRoot {
      let run = try CarryOnFixture.stoppedInBlock3()
      let whole = try run.logBytes()
      let url = try CarryOnFixture.write(whole + Self.cutShort, as: "2026-01-05-1.jsonl")
      let offer = Storage.carryOn(Storage.newestUnfinishedLog([url], kind: .notch), fit: CarryOnFixture.fit)
      guard case .offered = offer else {
        Issue.record("not offered: \(offer)")
        return
      }
      var (log, dropped) = try SessionLog.carryOn(at: url, fit: CarryOnFixture.fit)
      #expect(dropped)
      #expect(try CarryOnFixture.contents(url) == whole, "cut back to its whole lines before any answer")
      #expect(try TrialLog.parse(try CarryOnFixture.contents(url)).trials.count == run.completed)
      var driver = SessionDriver()
      for n in 1...3 {
        #expect(driver.answer(&log) == nil)
        let parsed = try TrialLog.parse(try CarryOnFixture.contents(url))
        #expect(parsed.trials.count == run.completed + n, "answer \(n)")
      }
    }
  }

  /// What differs between the log and the session that would start now, by name.
  nonisolated static let misfits = ["display", "panel", "colour profile", "seed outline", "observer"]

  /// AC3: a log from another display, panel, colour profile or seed outline, or another observer's, is not offered,
  /// and the line says why, each in its own words.
  @Test(arguments: misfits) func aLogThatDoesNotFitIsNotOfferedWithTheReason(_ misfit: String) throws {
    var fit = CarryOnFixture.fit
    let reason: String
    switch misfit {
    case "display":
      fit.key.modelIdentifier = "Test2,1"
      reason = "it was measured on another display, a Test1,1"
    case "panel":
      fit.key.panelWidth = 3456
      fit.key.panelHeight = 2234
      reason = "it was measured on a 3024×1964 panel, not this 3456×2234 one"
    case "colour profile":
      fit.colourProfile = "sRGB IEC61966-2.1"
      reason = "it was measured under the colour profile Display P3, not sRGB IEC61966-2.1"
    case "seed outline":
      fit.start = fit.start.map { Point(x: $0.x + 1, y: $0.y) }
      reason = "the seed has changed since it started"
    default:
      fit.observer = "t2"
      reason = "it is t1's session: type t1 as the handle to continue it"
    }
    try withTemporaryStorageRoot {
      let run = try CarryOnFixture.stoppedInBlock3()
      let url = try CarryOnFixture.write(try run.logBytes(), as: "2026-01-05-1.jsonl")
      let offer = Storage.carryOn(Storage.newestUnfinishedLog([url], kind: .notch), fit: fit)
      #expect(offer == .notOffered(url: url, reason: reason))
      #expect(Storage.carryOnLine(offer) == "The session of 2026-01-05 cannot continue: \(reason).")
      #expect(throws: WriteFailure(file: url, reason: reason)) { try SessionLog.carryOn(at: url, fit: fit) }
    }
  }

  /// AC4: a finished log is never offered; with an unfinished one older than it, the older one is.
  @Test func aFinishedLogIsNeverOffered() throws {
    try withTemporaryStorageRoot {
      let finished = try CarryOnFixture.answered(
        try CarryOnFixture.header(trialsPerPoint: 1, calibrationTrials: 1)
      ) { _ in true }
      try #require(finished.completed == finished.totalTrials)
      let done = try CarryOnFixture.write(try finished.logBytes(), as: "2026-01-06-1.jsonl")
      #expect(Storage.newestUnfinishedLog([done], kind: .notch) == nil)
      #expect(Storage.carryOn(nil, fit: CarryOnFixture.fit) == .none)
      #expect(throws: WriteFailure(file: done, reason: "the session is finished")) {
        try SessionLog.carryOn(at: done, fit: CarryOnFixture.fit)
      }
      let stopped = try CarryOnFixture.stoppedInBlock3()
      let older = try CarryOnFixture.write(try stopped.logBytes(), as: "2026-01-05-1.jsonl")
      let offer = Storage.carryOn(Storage.newestUnfinishedLog([done, older], kind: .notch), fit: CarryOnFixture.fit)
      guard case .offered(let url, _, _, _, _) = offer else {
        Issue.record("not offered: \(offer)")
        return
      }
      #expect(url == older)
    }
  }

  /// A log with every trial written is passed over by its count, without a replay: one whose trials would not replay
  /// is passed over all the same, and an older unfinished one is offered.
  @Test func aFinishedLogIsPassedOverWithoutAReplay() throws {
    try withTemporaryStorageRoot {
      let finished = try CarryOnFixture.answered(
        try CarryOnFixture.header(trialsPerPoint: 1, calibrationTrials: 1)
      ) { _ in true }
      try #require(finished.completed == finished.totalTrials)
      let done = try CarryOnFixture.write(
        CarryOnFixture.misnumbered(try finished.logBytes()).bytes, as: "2026-01-06-1.jsonl")
      // a replay would name it damaged
      #expect(throws: (any Error).self) {
        try ObserverRun(continuing: try TrialLog.parse(try CarryOnFixture.contents(done)))
      }
      #expect(Storage.newestUnfinishedLog([done], kind: .notch) == nil)
      let stopped = try CarryOnFixture.stoppedInBlock3()
      let older = try CarryOnFixture.write(try stopped.logBytes(), as: "2026-01-05-1.jsonl")
      guard case .unfinished(let url, _)? = Storage.newestUnfinishedLog([done, older], kind: .notch) else {
        Issue.record("nothing found")
        return
      }
      #expect(url == older)
    }
  }

  /// Logs are ordered by the date and number in their names, so the tenth session of a day is newer than the ninth;
  /// the newest unfinished one is the only one weighed: when it does not replay, an older one is not offered.
  @Test func theNewestByDateAndNumberIsTheOneWeighed() throws {
    try withTemporaryStorageRoot {
      let bytes = try CarryOnFixture.stoppedInBlock3().logBytes()
      let ninth = try CarryOnFixture.write(bytes, as: "2026-01-05-9.jsonl")
      let tenth = try CarryOnFixture.write(bytes, as: "2026-01-05-10.jsonl")
      guard case .unfinished(let url, _)? = Storage.newestUnfinishedLog([ninth, tenth], kind: .notch) else {
        Issue.record("nothing found")
        return
      }
      #expect(url == tenth)
      // the tenth's last trial claims another number than the run asks
      let (misnumbered, n) = CarryOnFixture.misnumbered(bytes)
      try CarryOnFixture.write(misnumbered, as: "2026-01-05-10.jsonl")
      let offer = Storage.carryOn(Storage.newestUnfinishedLog([ninth, tenth], kind: .notch), fit: CarryOnFixture.fit)
      #expect(offer == .notOffered(url: tenth, reason: "line \(n + 1): n is \(n + 5), the run asks \(n)"))
    }
  }

  /// A log with no answer, a simulated one, and one from the other kind of seed are passed over.
  @Test func aLogWithNoAnswerASimulatedOneOrAHoleOneIsPassedOver() throws {
    try withTemporaryStorageRoot {
      let header = try CarryOnFixture.header()
      let empty = try CarryOnFixture.write(try ObserverRun(header: header).headerLine(), as: "2026-01-07-1.jsonl")
      let simulated = try CarryOnFixture.stoppedInBlock3(try CarryOnFixture.header(simulated: true))
      let sim = try CarryOnFixture.write(try simulated.logBytes(), as: "2026-01-06-1.jsonl")
      let stopped = try CarryOnFixture.stoppedInBlock3(header)
      let real = try CarryOnFixture.write(try stopped.logBytes(), as: "2026-01-05-1.jsonl")
      guard case .unfinished(let url, _)? = Storage.newestUnfinishedLog([empty, sim, real], kind: .notch) else {
        Issue.record("nothing found")
        return
      }
      #expect(url == real)
      #expect(Storage.newestUnfinishedLog([empty, sim, real], kind: .hole) == nil, "every one is a notch session")
    }
  }

  /// AC6: while one writer holds a log, a second is refused and the file stays as it was, and the log is not offered;
  /// a new log is held from the moment it is made. Once the first lets go, the log can be taken.
  @Test func twoWritersCannotAppendToOneLog() throws {
    try withTemporaryStorageRoot {
      let run = try CarryOnFixture.stoppedInBlock3()
      let bytes = try run.logBytes()
      let url = try CarryOnFixture.write(bytes + Self.cutShort, as: "2026-01-05-1.jsonl")
      let first = try LogWriter(continuing: url)
      #expect(LogWriter.isInUse(url))
      #expect(throws: WriteFailure(file: url, reason: LogWriter.inUseReason)) { try LogWriter(continuing: url) }
      #expect(throws: WriteFailure(file: url, reason: LogWriter.inUseReason)) {
        try SessionLog.carryOn(at: url, fit: CarryOnFixture.fit)
      }
      #expect(try CarryOnFixture.contents(url) == bytes + Self.cutShort, "the file is unchanged")
      let offer = Storage.carryOn(Storage.newestUnfinishedLog([url], kind: .notch), fit: CarryOnFixture.fit)
      #expect(offer == .notOffered(url: url, reason: LogWriter.inUseReason))
      first.release()
      #expect(!LogWriter.isInUse(url))
      _ = try LogWriter(continuing: url)

      let made = Storage.sessions.appendingPathComponent("2026-01-06-1.jsonl")
      let maker = try LogWriter(url: made, first: try run.headerLine())
      #expect(throws: WriteFailure(file: made, reason: LogWriter.inUseReason)) { try LogWriter(continuing: made) }
      try maker.append(try run.line(for: run.records[0]))
      #expect(try CarryOnFixture.contents(made) == (try run.headerLine()) + (try run.line(for: run.records[0])))
    }
  }

  /// Another copy's check holds a shared lock for an instant: carrying on waits it out instead of being refused. A
  /// writer's lock, held throughout, is still refused once the wait is over.
  @Test func aMomentaryCheckDoesNotRefuseCarryingOn() throws {
    try withTemporaryStorageRoot {
      let url = try CarryOnFixture.write(
        try CarryOnFixture.stoppedInBlock3().logBytes(), as: "2026-01-05-1.jsonl")
      // as `isInUse` in another copy takes it, let go 30 ms later
      let check = open(url.path, O_RDONLY | O_SHLOCK | O_NONBLOCK | O_CLOEXEC)
      try #require(check >= 0)
      // a thread of its own, so a busy queue cannot hold the lock past the wait
      Thread {
        usleep(30_000)
        close(check)
      }.start()
      let writer = try LogWriter(continuing: url)
      writer.release()
      let first = try LogWriter(continuing: url)
      let start = Date()
      #expect(throws: WriteFailure(file: url, reason: LogWriter.inUseReason)) { try LogWriter(continuing: url) }
      #expect(Date().timeIntervalSince(start) >= Double(LogWriter.lockWait) / 1000)
      first.release()
    }
  }

  /// The message when a log cannot carry on: what happened, that its answers are untouched, and one next step for
  /// the cause.
  @Test func theFailureSaysWhatIsSafeAndOneNextStep() {
    let url = URL(fileURLWithPath: "/sessions/2026-12-27-1.jsonl")
    let busy = Storage.carryOnFailedMessage(WriteFailure(file: url, reason: LogWriter.inUseReason))
    #expect(
      busy == "Session 2026-12-27-1 could not continue: another copy of Notched is writing to it.\n\n"
        + "Its answers are untouched in 2026-12-27-1.jsonl. Close the other copy of Notched, then continue again."
    )
    let finished = Storage.carryOnFailedMessage(WriteFailure(file: url, reason: "the session is finished"))
    #expect(finished.hasSuffix("Its answers are untouched in 2026-12-27-1.jsonl. Start a new session."))
  }
}

/// Carrying on through the model, on a stage that records what the session draws.
@MainActor
struct CarryOnModelTests {
  /// A ready model on this Mac's first screen, at the panel's own mode in Display P3, drawing on `stage`.
  private func model(_ stage: RecordingStage, defaults: UserDefaults) throws -> AppModel {
    let reader = DisplayReader()
    let screen = try #require(NSScreen.screens.first)
    reader.reading = BuiltInReading(facts: DisplayPauseTests.facts(), screen: screen, space: DisplayPauseTests.p3)
    return try readyModel(reader: reader, centre: NotificationCenter(), stage: stage, defaults: defaults)
  }

  /// A log of a session that fits `model`, short, stopped after its first answer in block 3, or, `early`, its third. It is answered off the
  /// main actor, and once for the whole run, so no model test holds the main actor while it answers.
  private func stoppedLog(_ model: AppModel, as name: String, early: Bool = false) async throws -> (
    url: URL, run: ObserverRun
  ) {
    let answered = await withinTurns("the fixture's answers") {
      Result { try early ? CarryOnFixture.stoppedEarlyForModel() : CarryOnFixture.stoppedInBlock3ForModel() }
    }
    let run = try #require(answered).get()
    let now = try model.sessionHeader(
      try #require(model.facts), space: try #require(model.space), seed: try #require(model.seed), glass: .glossy)
    try #require(SessionFit.of(now).problem(with: run.header) == nil, "the session fits the one the model would start")
    try CarryOnFixture.write(try run.logBytes(), as: name)
    // the folder as the app lists it, which may name it by another path than the storage root
    let url = try #require(Storage.sessionLogs().first { $0.lastPathComponent == name })
    return (url, run)
  }

  /// Runs `body` with defaults of its own, inside a storage root of its own.
  private func withDefaults(_ body: @MainActor (UserDefaults) async throws -> Void) async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("measure-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    try await Storage.$rootOverride.withValue(dir) { @MainActor in
      let suite = "NotchedMeasureTests.carryOn.\(UUID().uuidString)"
      let defaults = try #require(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      try await body(defaults)
    }
  }

  /// Waits for `task`, a task of the model, to end, within `MainActorTurns.budget` turns of the main actor: a task
  /// that never ends fails the test, named `what`, instead of hanging the run.
  private func landed(
    _ task: Task<Void, Never>?, _ what: String, sourceLocation: SourceLocation = #_sourceLocation
  ) async {
    _ = await withinTurns(what, sourceLocation: sourceLocation) { await task?.value }
  }

  /// Reads the sessions folder again and waits for the offer worked out off the main thread.
  private func refreshed(_ model: AppModel, sourceLocation: SourceLocation = #_sourceLocation) async {
    model.refresh()
    await landed(model.offerTask, "the offer", sourceLocation: sourceLocation)
  }

  /// Presses Carry on and waits for the log to be locked, read and checked off the main thread.
  private func carriedOn(_ model: AppModel, sourceLocation: SourceLocation = #_sourceLocation) async {
    model.carryOnSession()
    await landed(model.carryOnTask, "Carry on", sourceLocation: sourceLocation)
  }

  /// AC1: after a quit, a session stopped in block 3 carries on in block 3, after "close one eye" and the ring, and
  /// its next answer is appended to the same file after the bytes already there.
  @Test(.enabled(if: hasAScreen, "a runner the model starts needs a screen"))
  func aSessionStoppedInBlock3CarriesOnInBlock3InTheSameFile() async throws {
    try await withDefaults { defaults in
      let stage = RecordingStage()
      let model = try model(stage, defaults: defaults)
      let (url, run) = try await stoppedLog(model, as: "2026-01-05-1.jsonl")
      let before = try CarryOnFixture.contents(url)
      await refreshed(model)
      #expect(model.carryOn == .offered(url: url, block: 3, blocks: 8, answers: run.completed, total: run.totalTrials))
      // a second press while the first is in flight is ignored, so it neither runs nor names the first's lock
      model.carryOnSession()
      model.carryOnSession()
      await landed(model.carryOnTask, "Carry on")
      #expect(model.message == nil)
      #expect(model.activity == .measuring, "\(model.message ?? "")")
      let input = try #require(stage.input, "the session draws on the model's stage")
      #expect(stage.drawn.first == .shown)
      #expect(stage.card?.hasPrefix("PART 3 OF 8\n\nClose one eye.") == true, "\(stage.card ?? "")")
      input.key(.enter)
      guard case .ring = stage.drawn.last else {
        Issue.record("no ring: \(stage.drawn)")
        return
      }
      input.key(.enter)
      #expect(stage.card?.hasPrefix("NEW KIND OF PICTURE") == true)
      input.key(.enter)
      _ = try #require(stage.stimulus)
      input.key(.space)
      let after = try CarryOnFixture.contents(url)
      #expect(Array(after.prefix(before.count)) == before, "the bytes already there are unchanged")
      let log = try TrialLog.parse(after)
      let last = try #require(log.trials.last)
      #expect(log.trials.count == run.completed + 1)
      #expect(last.n == run.completed + 1 && last.block == 3 && last.aligned && last.answer == .cantTell)
      #expect(Storage.sessionLogs() == [url], "no new file")
    }
  }

  /// AC2, through the model: carrying on cuts the file back to its whole lines before the first new answer.
  @Test(.enabled(if: hasAScreen, "a runner the model starts needs a screen"))
  func carryingOnCutsALastLineCutShortBeforeTheFirstAnswer() async throws {
    try await withDefaults { defaults in
      let stage = RecordingStage()
      let model = try model(stage, defaults: defaults)
      let (url, run) = try await stoppedLog(model, as: "2026-01-05-1.jsonl")
      let whole = try CarryOnFixture.contents(url)
      try CarryOnFixture.write(whole + Array(#"{"aligned":tr"#.utf8), as: "2026-01-05-1.jsonl")
      await refreshed(model)
      await carriedOn(model)
      _ = try #require(stage.input, "the session started: \(model.message ?? "")")
      #expect(try CarryOnFixture.contents(url) == whole)
      #expect(try TrialLog.parse(try CarryOnFixture.contents(url)).trials.count == run.completed)
    }
  }

  /// AC5: a new session leaves the unfinished log as it was, in a file of its own; stopped before its first answer,
  /// it is not offered, its lock is gone, and the unfinished log is offered again.
  @Test(.enabled(if: hasAScreen, "a runner the model starts needs a screen"))
  func aNewSessionLeavesTheUnfinishedOneOffered() async throws {
    try await withDefaults { defaults in
      let stage = RecordingStage()
      let model = try model(stage, defaults: defaults)
      let (url, run) = try await stoppedLog(model, as: "2026-01-05-1.jsonl")
      let before = try CarryOnFixture.contents(url)
      await refreshed(model)
      let offered = CarryOn.offered(url: url, block: 3, blocks: 8, answers: run.completed, total: run.totalTrials)
      #expect(model.carryOn == offered)
      model.startSession()
      let input = try #require(stage.input, "the session started: \(model.message ?? "")")
      let new = try #require(Storage.sessionLogs().first { $0 != url }, "a log of its own")
      #expect(LogWriter.isInUse(new), "the new session holds its log")
      #expect(try CarryOnFixture.contents(url) == before)
      // the start screen: Esc pauses, Q stops
      input.key(.escape)
      input.key(.character("q"))
      #expect(model.activity == .idle)
      #expect(!LogWriter.isInUse(new), "the stopped session let go of its log")
      #expect(model.carryOn == .none, "no Continue while the folder is read again")
      await landed(model.offerTask, "the offer")
      #expect(model.carryOn == offered)
      #expect(try CarryOnFixture.contents(url) == before)
    }
  }

  /// AC5 with an answer (179.4): a new session stopped after its first answer is the newest unfinished log, so it is
  /// the one offered; the older log is no longer offered but stays on disk, byte for byte.
  @Test(.enabled(if: hasAScreen, "a runner the model starts needs a screen"))
  func aNewSessionWithAnAnswerIsOfferedInsteadOfTheOlder() async throws {
    try await withDefaults { defaults in
      let stage = RecordingStage()
      let model = try model(stage, defaults: defaults)
      let (url, _) = try await stoppedLog(model, as: "2026-01-05-1.jsonl")
      let before = try CarryOnFixture.contents(url)
      await refreshed(model)
      guard case .offered(url, _, _, _, _) = model.carryOn else {
        Issue.record("not offered: \(model.carryOn)")
        return
      }
      model.startSession()
      let input = try #require(stage.input, "the session started: \(model.message ?? "")")
      let new = try #require(Storage.sessionLogs().first { $0 != url }, "a log of its own")
      for _ in 1...4 { input.key(.enter) }
      _ = try #require(stage.stimulus)
      input.key(.space)
      #expect(try TrialLog.parse(try CarryOnFixture.contents(new)).trials.count == 1)
      // keys wait out the gap after an answer, until the next picture or card is drawn
      let drawn = stage.drawn.count
      for _ in 0..<500 where stage.drawn.count == drawn { try await Task.sleep(for: .milliseconds(10)) }
      try #require(stage.drawn.count > drawn, "the gap ended")
      input.key(.escape)
      input.key(.character("q"))
      #expect(model.activity == .idle)
      await landed(model.offerTask, "the offer")
      guard case .offered(let offered, _, _, let answers, _) = model.carryOn else {
        Issue.record("not offered: \(model.carryOn)")
        return
      }
      #expect(offered == new && answers == 1)
      #expect(try CarryOnFixture.contents(url) == before, "the older log is untouched")
      #expect(Set(Storage.sessionLogs()) == [url, new])
    }
  }

  /// AC6, through the model: a log another writer holds is not offered; one taken between the offer and Carry on is
  /// refused with a message, nothing runs, and the file is unchanged; and a session the model runs holds its log.
  @Test(.enabled(if: hasAScreen, "a runner the model starts needs a screen"))
  func aLogAnotherCopyWritesIsNotCarriedOn() async throws {
    try await withDefaults { defaults in
      let stage = RecordingStage()
      let model = try model(stage, defaults: defaults)
      let (url, _) = try await stoppedLog(model, as: "2026-01-05-1.jsonl")
      let before = try CarryOnFixture.contents(url)
      await refreshed(model)
      guard case .offered = model.carryOn else {
        Issue.record("not offered: \(model.carryOn)")
        return
      }
      let other = try LogWriter(continuing: url)
      await carriedOn(model)
      #expect(stage.input == nil && model.activity == .idle, "nothing runs")
      #expect(model.message == Storage.carryOnFailedMessage(WriteFailure(file: url, reason: LogWriter.inUseReason)))
      #expect(model.carryOn == .notOffered(url: url, reason: LogWriter.inUseReason))
      #expect(try CarryOnFixture.contents(url) == before)
      other.release()
      model.message = nil
      model.startSession()
      _ = try #require(stage.input, "the session started: \(model.message ?? "")")
      let new = try #require(Storage.sessionLogs().first { $0 != url })
      #expect(throws: WriteFailure(file: new, reason: LogWriter.inUseReason)) { try LogWriter(continuing: new) }
    }
  }

  /// The offer is worked out off the main thread, and shows no Carry on until it lands; a read of logs that have since
  /// changed is dropped when it lands, even after the newer one, so the offer is the newer read's.
  @Test(.enabled(if: hasAScreen, "a ready model needs a screen"))
  func aStaleReadOfTheLogsIsDropped() async throws {
    try await withDefaults { defaults in
      let model = try model(RecordingStage(), defaults: defaults)
      await landed(model.offerTask, "the first offer")
      let held = HeldReads()
      model.readUnfinished = { await held.read($0, kind: $1) }
      let (url, _) = try await stoppedLog(model, as: "2026-01-05-1.jsonl", early: true)
      model.refresh()
      #expect(model.carryOn == .none, "no Continue while the log is replayed")
      let first = model.offerTask
      await held.untilRead(0)
      // the first read has found the log; it goes and a log with no answer comes, so the newer read, which finds
      // nothing to carry on, lands first and is the answer
      try FileManager.default.removeItem(at: url)
      try CarryOnFixture.write(
        try ObserverRun(header: try CarryOnFixture.header()).headerLine(), as: "2026-01-06-1.jsonl")
      model.refresh()
      await held.release(1)
      await landed(model.offerTask, "the newer read")
      await held.release(0)
      await landed(first, "the stale read")
      #expect(model.carryOn == .none)
    }
  }

  /// A seed kind changed and changed back before the other kind's read lands shows the first kind's offer again at
  /// once, with no replay, and the other kind's read is dropped when it lands.
  @Test(.enabled(if: hasAScreen, "a ready model needs a screen"))
  func aSeedKindChangedBackShowsItsOfferAgain() async throws {
    try await withDefaults { defaults in
      let model = try model(RecordingStage(), defaults: defaults)
      try CarryOnFixture.saveHoleSeed()
      let (url, run) = try await stoppedLog(model, as: "2026-01-05-1.jsonl", early: true)
      await refreshed(model)
      try #require(model.availableSeedKinds == [.notch, .hole])
      let offered = CarryOn.offered(url: url, block: 1, blocks: 8, answers: run.completed, total: run.totalTrials)
      #expect(model.carryOn == offered)
      let held = HeldReads()
      model.readUnfinished = { await held.read($0, kind: $1) }
      model.seedKind = .hole
      #expect(model.seedKind == .hole && model.carryOn == .none, "the hole's read is in flight")
      let holeRead = model.offerTask
      model.seedKind = .notch
      #expect(model.carryOn == offered)
      await held.release(0)
      await landed(holeRead, "the hole's read")
      #expect(model.carryOn == offered)
    }
  }

  /// What the home screen reads of Measure for `model(_:defaults:)`'s display and the handle `handle`, read off the
  /// main actor, as a replay of the log takes seconds in a debug build.
  private func home(handle: String) async -> MeasureHistory {
    let key = DisplayPauseTests.key
    let profile = DisplayPauseTests.p3.name
    // a detached task does not inherit the test's storage root
    let root = Storage.rootOverride
    return await Task.detached {
      Storage.$rootOverride.withValue(root) { MeasureHistory.read(key: key, colourProfile: profile, handle: handle) }
    }.value
  }

  /// Presses the home screen's Continue measuring for `model` and waits for it to continue or say why not.
  private func resumed(_ model: AppModel, sourceLocation: SourceLocation = #_sourceLocation) async {
    model.resumeSavedSession()
    await landed(model.resumeTask, "Continue measuring", sourceLocation: sourceLocation)
  }

  /// The answers in the log at `url`: its lines after the header.
  private func answers(_ url: URL) throws -> Int {
    try Data(contentsOf: url).filter { $0 == UInt8(ascii: "\n") }.count - 1
  }

  /// The home row and the Session section offer the same session, or both none: the newest unfinished log of the
  /// notch seed, when it fits the display, the seed and the handle, and no other copy writes to it.
  @Test(.enabled(if: hasAScreen, "a ready model needs a screen"))
  func theHomeRowOffersWhatTheSessionSectionOffers() async throws {
    try await withDefaults { defaults in
      let model = try model(RecordingStage(), defaults: defaults)
      let (url, run) = try await stoppedLog(model, as: "2026-01-05-1.jsonl", early: true)
      await refreshed(model)
      #expect(model.carryOn == .offered(url: url, block: 1, blocks: 8, answers: run.completed, total: run.totalTrials))
      let saved = SavedSession(date: "2026-01-05", completed: run.completed, total: run.totalTrials)
      #expect(
        await home(handle: "t1")
          == MeasureHistory(lastDate: "2026-01-05", unfinished: saved))
      #expect(MeasureSettings.value("handle", in: defaults) as? String == "t1", "the home row reads the step's handle")
      model.handle = "t2"
      guard case .notOffered = model.carryOn else {
        Issue.record("offered to another handle: \(model.carryOn)")
        return
      }
      #expect(await home(handle: "t2") == MeasureHistory(lastDate: "2026-01-05"))
      model.handle = "t1"
      let other = try LogWriter(continuing: url)
      await refreshed(model)
      #expect(model.carryOn == .notOffered(url: url, reason: LogWriter.inUseReason))
      #expect(await home(handle: "t1") == MeasureHistory(lastDate: "2026-01-05"))
      other.release()
      #expect(await home(handle: "t1").unfinished == saved)
    }
  }

  /// A person leaves in the middle of a session: the panel is put away, nothing is reduced, the log holds every answer
  /// given, and its lock goes at once. A new model, as the next visit makes, continues from the log when the home
  /// screen's button asks: the same answers, then the next.
  @Test(.enabled(if: hasAScreen, "a runner the model starts needs a screen"))
  func aSessionLeftInTheMiddleContinuesFromItsLog() async throws {
    try await withDefaults { defaults in
      let first = RecordingStage()
      let model = try model(first, defaults: defaults)
      model.startSession()
      let input = try #require(first.input, "the session draws on the model's stage: \(model.message ?? "")")
      for _ in 1...4 { input.key(.enter) }
      input.key(.space)
      let url = try #require(Storage.sessionLogs().first)
      try #require(try answers(url) == 1)
      model.leave()
      #expect(first.drawn.last == .closed, "the panel is put away")
      #expect(model.activity == .idle && model.reductions.isEmpty && model.displayChange == nil)
      #expect(!LogWriter.isInUse(url), "the lock goes as the step is left, not when the runner is freed")
      // the pause after the answer was still running: it ends with the step, drawing nothing
      try await Task.sleep(for: .milliseconds(600))
      #expect(first.drawn.last == .closed, "no picture comes after the panel is put away")
      #expect(try answers(url) == 1, "nothing more is written")
      #expect(await home(handle: "t1").unfinished?.completed == 1)

      let second = RecordingStage()
      let next = try self.model(second, defaults: defaults)
      await resumed(next)
      #expect(next.message == nil && next.activity == .measuring, "\(next.message ?? "")")
      let again = try #require(second.input)
      #expect(second.card?.contains("Close one eye.") == true, "no start screen: it goes on at once, aligning again")
      for _ in 1...3 { again.key(.enter) }
      again.key(.space)
      #expect(try answers(url) == 2, "the log holds the first answer once and the next after it")
      #expect(Storage.sessionLogs() == [url], "no second log is made")
    }
  }

  @Test(.enabled(if: hasAScreen, "a runner the model starts needs a screen"))
  func nothingSavedMeansNothingToContinue() async throws {
    try await withDefaults { defaults in
      let stage = RecordingStage()
      let model = try model(stage, defaults: defaults)
      await resumed(model)
      #expect(model.message == "No unfinished session is saved." && model.activity == .idle && stage.input == nil)
    }
  }

  /// A session measured on another display is never continued here: the home button's press says why, in the
  /// Session section's words.
  @Test(.enabled(if: hasAScreen, "a runner the model starts needs a screen"))
  func aSessionOfAnotherDisplayIsNotContinued() async throws {
    try await withDefaults { defaults in
      var header = try CarryOnFixture.header()
      header.key.modelIdentifier = "Other1,1"
      let stopped = try await Task.detached { try CarryOnFixture.stoppedInBlock3(header) }.value
      // written before the step opens, as a log of an earlier visit is
      let url = try CarryOnFixture.write(try stopped.logBytes(), as: "2026-01-05-1.jsonl")
      let before = try CarryOnFixture.contents(url)
      let stage = RecordingStage()
      let model = try model(stage, defaults: defaults)
      await resumed(model)
      #expect(
        model.message == "The session of 2026-01-05 cannot continue: it was measured on another display, a Other1,1.")
      #expect(model.activity == .idle && stage.input == nil)
      #expect(try CarryOnFixture.contents(url) == before)
    }
  }

  /// Without a display that passes, a saved session waits: the home screen's button opens the window, which says why.
  @Test(.enabled(if: hasAScreen, "a ready display needs a screen"))
  func aSavedSessionWaitsForTheDisplayCheck() async throws {
    try await withDefaults { defaults in
      // the caller's storage root, which `withDefaults` sets
      let model = AppModel(defaults: defaults, readDisplay: { nil }, notifications: NotificationCenter())
      await resumed(model)
      #expect(model.message == "The saved session continues once the display check passes.")
    }
  }

  /// Leaving the step while Continue is in flight, from the Session section or from the home screen's button, starts
  /// no session: nothing is drawn, the log is let go of and unchanged, and the model is idle.
  @Test(.enabled(if: hasAScreen, "a runner the model starts needs a screen"))
  func leavingWhileContinuingStartsNothing() async throws {
    try await withDefaults { defaults in
      let stage = RecordingStage()
      let model = try model(stage, defaults: defaults)
      let (url, _) = try await stoppedLog(model, as: "2026-01-05-1.jsonl", early: true)
      let before = try CarryOnFixture.contents(url)
      await refreshed(model)
      guard case .offered = model.carryOn else {
        Issue.record("not offered: \(model.carryOn)")
        return
      }
      model.carryOnSession()
      let carrying = try #require(model.carryOnTask)
      model.leave()
      await landed(carrying, "Carry on")
      #expect(stage.input == nil && model.activity == .idle, "the session's panel is not shown")
      #expect(model.carryOnTask == nil, "a later Continue is not refused")
      model.resumeSavedSession()
      let resuming = try #require(model.resumeTask)
      model.leave()
      await landed(resuming, "Continue measuring")
      await landed(model.carryOnTask, "Carry on")
      #expect(stage.input == nil && model.activity == .idle, "the home screen's press starts nothing either")
      #expect(!LogWriter.isInUse(url))
      #expect(try CarryOnFixture.contents(url) == before)
    }
  }
}
