import AppKit
import Foundation
import NotchedCore
import Testing

@testable import NotchedMeasure

/// A session left in the middle keeps every answer in its log, and the home screen carries on from there: the log is
/// read up to its last whole line, replayed, and appended to.
struct ResumeTests {
  private let day = "2026-11-03"

  /// A log of `ReportFixture`'s session holding `answers` answers, in the temporary storage root; the run is small, so
  /// a few answers are not all of it.
  private func log(answers: Int, trialsPerPoint: Int = 35) throws -> (url: URL, total: Int) {
    var run = try ObserverRun(header: try ReportFixture.header(trialsPerPoint: trialsPerPoint))
    let url = Storage.sessions.appendingPathComponent("\(day)-1.jsonl")
    var log = SessionLog(run: run, sink: try LogWriter(url: url, first: try run.headerLine()))
    var driver = SessionDriver()
    for _ in 0..<answers { #expect(driver.answer(&log) == nil) }
    run = log.run
    return (url, run.totalTrials)
  }

  private func lines(_ url: URL) throws -> [String] {
    try String(contentsOf: url, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false).map(
      String.init)
  }

  @Test func aLogThatStoppedShortIsSavedWithHowFarItGot() throws {
    try withTemporaryStorageRoot {
      let (url, total) = try log(answers: 3)
      #expect(Storage.unfinishedSession(at: url) == SavedSession(date: day, completed: 3, total: total))
      #expect(SavedSession(date: day, completed: 3, total: 80).words == "3 of 80 answers saved")
    }
  }

  @Test func aLogWithEveryAnswerIsNotUnfinished() throws {
    try withTemporaryStorageRoot {
      var run = try ObserverRun(header: try ReportFixture.header(trialsPerPoint: 1))
      let url = Storage.sessions.appendingPathComponent("\(day)-1.jsonl")
      var log = SessionLog(run: run, sink: try LogWriter(url: url, first: try run.headerLine()))
      var driver = SessionDriver()
      while log.run.completed < log.run.totalTrials { #expect(driver.answer(&log) == nil) }
      run = log.run
      #expect(run.completed == run.totalTrials)
      #expect(Storage.unfinishedSession(at: url) == nil)
    }
  }

  @Test func aLogThatCannotBeReadIsNotUnfinished() throws {
    try withTemporaryStorageRoot {
      try Storage.ensure()
      let url = Storage.sessions.appendingPathComponent("\(day)-1.jsonl")
      try Data("not a session\n".utf8).write(to: url)
      #expect(Storage.unfinishedSession(at: url) == nil)
      #expect(Storage.unfinishedSession(at: Storage.sessions.appendingPathComponent("gone.jsonl")) == nil)
    }
  }

  /// Carrying on appends after the last whole line: a line a crash cut short is cut off, the answers given are kept,
  /// and the next answer is written once.
  @Test func carryingOnKeepsTheAnswersAndAppendsAfterTheLastWholeLine() throws {
    try withTemporaryStorageRoot {
      let (url, _) = try log(answers: 3)
      let handle = try FileHandle(forWritingTo: url)
      try handle.seekToEnd()
      try handle.write(contentsOf: Data(#"{"n":4,"cut"#.utf8))
      try handle.close()
      var resumed = try SessionLog.resume(at: url)
      #expect(resumed.run.completed == 3)
      var driver = SessionDriver()
      // the driver's alignment state is new: the run asks for alignment again, as a carried-on session does
      #expect(driver.answer(&resumed) == nil)
      #expect(resumed.run.completed == 4)
      let written = try lines(url)
      #expect(written.count == 6 && written.last == "", "the header, 4 answers, and the end of the last line")
      #expect(try TrialLog.parse([UInt8](Data(contentsOf: url))).trials.count == 4)
    }
  }

  @Test func aLogThatDoesNotReplayIsRefused() throws {
    try withTemporaryStorageRoot {
      let (url, _) = try log(answers: 3)
      var text = try String(contentsOf: url, encoding: .utf8)
      // the second answer says it is the fifth trial
      text = text.replacingOccurrences(of: #""n":2"#, with: #""n":5"#)
      try text.write(to: url, atomically: true, encoding: .utf8)
      #expect(throws: (any Error).self) { try SessionLog.resume(at: url) }
      #expect(Storage.unfinishedSession(at: url) == nil)
    }
  }

  @Test func theHomeScreenReadsTheNewestSession() throws {
    try withTemporaryStorageRoot {
      #expect(MeasureHistory.read() == .none)
      let (_, total) = try log(answers: 2)
      #expect(
        MeasureHistory.read()
          == MeasureHistory(lastDate: day, unfinished: SavedSession(date: day, completed: 2, total: total)))
    }
  }

  /// The old app's sessions are in `Application Support/Notched Measure/sessions`, and a log it wrote (the fixture, a
  /// session stopped after 3 answers) lists, reads, and carries on from there.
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
      let saved = try #require(Storage.unfinishedSession(at: url))
      #expect(saved.date == "2026-11-03" && saved.completed == 3)
      var resumed = try SessionLog.resume(at: url)
      var driver = SessionDriver()
      #expect(driver.answer(&resumed) == nil && resumed.run.completed == 4)
      #expect(MeasureHistory.read().unfinished?.completed == 4)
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
      let window = try #require(NSApp.windows.first { $0.title == "Notched Measure" })
      #expect(window.delegate?.windowShouldClose?(window) == false, "the window goes through the step, not by itself")
      #expect(!step.isShowing && left == 1)
    }
  }
}
