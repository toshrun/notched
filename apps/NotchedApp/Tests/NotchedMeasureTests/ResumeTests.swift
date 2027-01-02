import AppKit
import Foundation
import NotchedCore
import Testing

@testable import NotchedMeasure

/// A session left in the middle keeps every answer in its log, and continues from there: the log is read up to its
/// last whole line, replayed, and appended to. Which log is offered, here and on the home screen, is `CarryOnTests`'.
struct ResumeTests {
  private let day = "2026-11-03"

  /// A log of `ReportFixture`'s session holding `answers` answers, in the temporary storage root, and the fit of a
  /// session started as it was; the run is small, so a few answers are not all of it.
  private func log(answers: Int, trialsPerPoint: Int = 35) throws -> (url: URL, total: Int, fit: SessionFit) {
    let header = try ReportFixture.header(trialsPerPoint: trialsPerPoint)
    var run = try ObserverRun(header: header)
    let url = Storage.sessions.appendingPathComponent("\(day)-1.jsonl")
    var log = SessionLog(run: run, sink: try LogWriter(url: url, first: try run.headerLine()))
    var driver = SessionDriver()
    for _ in 0..<answers { #expect(driver.answer(&log) == nil) }
    run = log.run
    return (url, run.totalTrials, SessionFit.of(header))
  }

  private func lines(_ url: URL) throws -> [String] {
    try String(contentsOf: url, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false).map(
      String.init)
  }

  @Test func aSavedSessionSaysHowFarItGot() {
    #expect(SavedSession(date: day, completed: 3, total: 80).words == "3 of 80 answers saved")
  }

  @Test func aLogWithEveryAnswerDoesNotContinue() throws {
    try withTemporaryStorageRoot {
      let header = try ReportFixture.header(trialsPerPoint: 1)
      var run = try ObserverRun(header: header)
      let url = Storage.sessions.appendingPathComponent("\(day)-1.jsonl")
      do {
        var log = SessionLog(run: run, sink: try LogWriter(url: url, first: try run.headerLine()))
        var driver = SessionDriver()
        while log.run.completed < log.run.totalTrials { #expect(driver.answer(&log) == nil) }
        run = log.run
      }
      #expect(run.completed == run.totalTrials)
      #expect(throws: WriteFailure(file: url, reason: "the session is finished")) {
        try SessionLog.carryOn(at: url, fit: SessionFit.of(header))
      }
    }
  }

  @Test func aLogThatCannotBeReadDoesNotContinue() throws {
    try withTemporaryStorageRoot {
      try Storage.ensure()
      let url = Storage.sessions.appendingPathComponent("\(day)-1.jsonl")
      try Data("not a session\n".utf8).write(to: url)
      let fit = SessionFit.of(try ReportFixture.header())
      #expect(throws: WriteFailure.self) { try SessionLog.carryOn(at: url, fit: fit) }
      #expect(throws: WriteFailure.self) {
        try SessionLog.carryOn(at: Storage.sessions.appendingPathComponent("gone.jsonl"), fit: fit)
      }
    }
  }

  /// Continuing appends after the last whole line: a line a crash cut short is cut off, the answers given are kept,
  /// and the next answer is written once.
  @Test func continuingKeepsTheAnswersAndAppendsAfterTheLastWholeLine() throws {
    try withTemporaryStorageRoot {
      let (url, _, fit) = try log(answers: 3)
      let handle = try FileHandle(forWritingTo: url)
      try handle.seekToEnd()
      try handle.write(contentsOf: Data(#"{"n":4,"cut"#.utf8))
      try handle.close()
      let carried = try SessionLog.carryOn(at: url, fit: fit)
      var resumed = carried.log
      #expect(resumed.run.completed == 3 && carried.droppedLine)
      var driver = SessionDriver()
      // the driver's alignment state is new: the run asks for alignment again, as a continued session does
      #expect(driver.answer(&resumed) == nil)
      #expect(resumed.run.completed == 4)
      let written = try lines(url)
      #expect(written.count == 6 && written.last == "", "the header, 4 answers, and the end of the last line")
      #expect(try TrialLog.parse([UInt8](Data(contentsOf: url))).trials.count == 4)
    }
  }

  @Test func aLogThatDoesNotReplayIsRefused() throws {
    try withTemporaryStorageRoot {
      let (url, _, fit) = try log(answers: 3)
      var text = try String(contentsOf: url, encoding: .utf8)
      // the second answer says it is the fifth trial
      text = text.replacingOccurrences(of: #""n":2"#, with: #""n":5"#)
      try text.write(to: url, atomically: true, encoding: .utf8)
      let before = try Data(contentsOf: url)
      #expect(throws: WriteFailure.self) { try SessionLog.carryOn(at: url, fit: fit) }
      #expect(try Data(contentsOf: url) == before)
    }
  }

  /// The home screen reads the day of the newest session; with no display it offers none to continue.
  @Test func theHomeScreenReadsTheDayOfTheNewestSession() throws {
    try withTemporaryStorageRoot {
      #expect(MeasureHistory.read(key: nil, colourProfile: nil, handle: "sim") == .none)
      _ = try log(answers: 2)
      #expect(MeasureHistory.read(key: nil, colourProfile: nil, handle: "sim") == MeasureHistory(lastDate: day))
    }
  }

  /// The old app's sessions are in `Application Support/Notched Measure/sessions`, and a log it wrote (the fixture, a
  /// session stopped after 3 answers) lists, reads, and continues from there.
  @Test func aSessionTheOldAppSavedOpens() throws {
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    #expect(Storage.root == support.appendingPathComponent("Notched Measure", isDirectory: true))
    #expect(Storage.sessions == Storage.root.appendingPathComponent("sessions", isDirectory: true))
    let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("Fixtures/old-app-session.jsonl")
    try withTemporaryStorageRoot {
      try Storage.ensure()
      let url = Storage.sessions.appendingPathComponent("2026-11-03-1.jsonl")
      try FileManager.default.copyItem(at: fixture, to: url)
      #expect(Storage.sessionLogs().map(\.lastPathComponent) == [url.lastPathComponent])
      #expect(MeasureHistory.read(key: nil, colourProfile: nil, handle: "sim").lastDate == "2026-11-03")
      let header = try TrialLog.parseWholeLines([UInt8](Data(contentsOf: url))).log.header
      var resumed = try SessionLog.carryOn(at: url, fit: SessionFit.of(header)).log
      #expect(resumed.run.completed == 3)
      var driver = SessionDriver()
      #expect(driver.answer(&resumed) == nil && resumed.run.completed == 4)
      #expect(try TrialLog.parse([UInt8](Data(contentsOf: url))).trials.count == 4)
    }
  }

  /// The handle, glass, mask path and Details setting the old app kept in its own domain come over once, and never
  /// replace a value the Notched app already has.
  @Test func theOldAppsSettingsAreCarriedOver() throws {
    let old = "NotchedMeasureTests.old.\(UUID().uuidString)"
    let new = "NotchedMeasureTests.new.\(UUID().uuidString)"
    let oldDefaults = try #require(UserDefaults(suiteName: old))
    let defaults = try #require(UserDefaults(suiteName: new))
    defer {
      oldDefaults.removePersistentDomain(forName: old)
      defaults.removePersistentDomain(forName: new)
    }
    oldDefaults.set("ana", forKey: "handle")
    oldDefaults.set("glossy", forKey: "glass")
    oldDefaults.set("~/mask.json", forKey: "maskFilePath")
    oldDefaults.set(true, forKey: "reportDetailsOpen")
    defaults.set("ben", forKey: "handle")
    // the home screen reads them as the step would once carried over, writing nothing
    #expect(MeasureSettings.value("handle", in: defaults, old: old) as? String == "ben")
    #expect(MeasureSettings.value("glass", in: defaults, old: old) as? String == "glossy")
    #expect(defaults.object(forKey: "glass") == nil)
    MeasureSettings.carryOver(from: old, into: defaults)
    #expect(defaults.string(forKey: "handle") == "ben", "a handle already here stays")
    #expect(defaults.string(forKey: "glass") == "glossy" && defaults.string(forKey: "maskFilePath") == "~/mask.json")
    #expect(defaults.bool(forKey: "reportDetailsOpen"))
    MeasureSettings.carryOver(from: "NotchedMeasureTests.none.\(UUID().uuidString)", into: defaults)
  }

  @Test func aSessionNamedAnythingElseHasNoDate() {
    #expect(Storage.logDate(URL(fileURLWithPath: "/s/2026-11-03-2.jsonl")) == "2026-11-03")
    #expect(Storage.logDate(URL(fileURLWithPath: "/s/notes.jsonl")) == nil)
    #expect(Storage.logDate(URL(fileURLWithPath: "/s/x.jsonl")) == nil)
  }
}

/// The step's window: shown from home, left by its red button or by `leave`, once.
@MainActor
struct MeasureStepTests {
  @Test(.enabled(if: hasAScreen, "the step's window needs a screen"))
  func theWindowIsShownOnceAndLeavingCallsBackOnce() throws {
    _ = NSApplication.shared
    try withTemporaryStorageRoot {
      let suite = "NotchedMeasureTests.step.\(UUID().uuidString)"
      let defaults = try #require(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      NSApp.appearance = NSAppearance(named: .aqua)
      let before = NSApp.appearance
      defer { NSApp.appearance = nil }
      let step = MeasureStep(defaults: defaults, notifications: NotificationCenter())
      var left = 0
      step.onLeave = { left += 1 }
      step.show()
      step.show()
      #expect(step.isShowing)
      #expect(NSApp.appearance?.name == .darkAqua, "the step's alerts and panels are dark")
      step.leave()
      step.leave()
      #expect(!step.isShowing && left == 1)
      #expect(NSApp.appearance == before, "the app's own look comes back")
    }
  }

  @Test(.enabled(if: hasAScreen, "the step's window needs a screen"))
  func theRedButtonLeavesTheStep() throws {
    _ = NSApplication.shared
    try withTemporaryStorageRoot {
      let suite = "NotchedMeasureTests.step.\(UUID().uuidString)"
      let defaults = try #require(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      let step = MeasureStep(defaults: defaults, notifications: NotificationCenter())
      var left = 0
      step.onLeave = { left += 1 }
      step.show()
      // the step's own window: another test's step may show one of the same title meanwhile
      let window = try #require(NSApp.windows.first { $0.delegate === step })
      #expect(window.delegate?.windowShouldClose?(window) == false, "the window goes through the step, not by itself")
      #expect(!step.isShowing && left == 1)
    }
  }
}

extension SessionFit {
  /// The fit of a session started as `h` records, which its log fits.
  static func of(_ h: SessionHeader) -> SessionFit {
    SessionFit(key: h.key, subpixels: h.subpixels, colourProfile: h.colourProfile, start: h.start, observer: h.observer)
  }
}
