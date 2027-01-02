import Foundation
import NotchedCore
import Testing

@testable import NotchedMeasure

/// A real log file that fails to take its `failOn`th line, the way a full disk does, until `fixed`.
final class FlakySink: LineSink {
  let inner: LogWriter
  let failOn: Int
  var fixed = false
  /// Every call to `append`, failed or not.
  private(set) var calls = 0
  /// The lines that reached the file.
  private(set) var written = 0

  init(_ inner: LogWriter, failOn: Int) {
    self.inner = inner
    self.failOn = failOn
  }

  var url: URL { inner.url }

  func append(_ bytes: [UInt8]) throws(WriteFailure) {
    calls += 1
    if !fixed, written + 1 == failOn { throw WriteFailure(file: url, error: CocoaError(.fileWriteOutOfSpace)) }
    try inner.append(bytes)
    written += 1
  }

  func restart(with first: [UInt8]) throws(WriteFailure) { try inner.restart(with: first) }
}

/// Answers a session's trials as ReportFixture's simulated observer does, 1750 ms each, aligning at each new block as
/// `simulateSession` does.
struct SessionDriver {
  var observer = ReportFixture.observer()
  var block = 0

  /// Answers the next trial of `log`, with `given` when set, else as the observer sees it.
  mutating func answer(_ log: inout SessionLog, with given: Answer? = nil) -> WriteFailure? {
    guard let t = log.next() else {
      Issue.record("no trial left")
      return nil
    }
    if t.block != block {
      block = t.block
      observer.align(to: log.run.ring(block: block))
      log.confirmAlignment()
    }
    return log.answer(given ?? observer.answer(t.point, x: t.x), milliseconds: 1750)
  }
}

/// A session log in a temporary storage root whose sink fails on answer `failOn`.
func flakySessionLog(failOn: Int) throws -> (log: SessionLog, sink: FlakySink) {
  let run = try ObserverRun(header: try ReportFixture.header())
  let url = Storage.sessions.appendingPathComponent("2026-11-03-1.jsonl")
  let sink = FlakySink(try LogWriter(url: url, first: try run.headerLine()), failOn: failOn)
  return (SessionLog(run: run, sink: sink), sink)
}

struct SessionLogTests {
  private func contents(_ url: URL) throws -> [UInt8] { [UInt8](try Data(contentsOf: url)) }

  /// The reason `CocoaError(.fileWriteOutOfSpace)` gives, as a WriteFailure states it.
  private let fullDisk = WriteFailure(file: URL(fileURLWithPath: "/x"), error: CocoaError(.fileWriteOutOfSpace)).reason

  /// AC1: a sink that fails on answer 5 stops the run at 5; a later answer is neither recorded nor written, and the file
  /// holds the header and 4 whole lines, and parses.
  @Test func aFailedWriteStopsTheRunAtThatAnswer() throws {
    try withTemporaryStorageRoot {
      var (log, sink) = try flakySessionLog(failOn: 5)
      var driver = SessionDriver()
      for n in 1...4 { #expect(driver.answer(&log) == nil, "answer \(n)") }
      let fifth = driver.answer(&log)
      let failure = try #require(fifth)
      #expect(failure == WriteFailure(file: sink.url, reason: fullDisk))
      #expect(log.run.completed == 4 && log.run.records.count == 4)
      #expect(driver.answer(&log) == failure, "a later answer returns the waiting failure")
      #expect(log.run.completed == 4, "and is not recorded")
      #expect(sink.calls == 5, "and is not written")
      let bytes = try contents(sink.url)
      #expect(bytes.split(separator: 0x0a).count == 5 && bytes.last == 0x0a)
      #expect(try TrialLog.parse(bytes).trials.count == 4)
      let logged = try log.run.logBytes()
      #expect(bytes == logged)
    }
  }

  /// AC2: once the fault is gone, Try again writes answer 5 once, and the log carried on to 40 answers is byte for byte
  /// the one a sink that never failed writes for the same answers. A whole session's trials take minutes to choose in a
  /// debug build, so it stops at 40, well past the retry.
  @Test func tryAgainWritesTheAnswerOnceAndTheLogEqualsOneThatNeverFailed() throws {
    try withTemporaryStorageRoot {
      var (log, sink) = try flakySessionLog(failOn: 5)
      var driver = SessionDriver()
      for _ in 1...4 { _ = driver.answer(&log) }
      #expect(driver.answer(&log) != nil)
      #expect(log.retry() != nil, "still failing")
      sink.fixed = true
      #expect(log.retry() == nil)
      #expect(log.retry() == nil, "nothing waits: a second retry writes nothing")
      #expect(log.run.completed == 5 && sink.written == 5)
      for _ in 6...40 { #expect(driver.answer(&log) == nil) }
      #expect(sink.written == 40 && sink.calls == 42, "every answer written once, the fifth after two failures")

      let run = try ObserverRun(header: try ReportFixture.header())
      let url = Storage.sessions.appendingPathComponent("2026-11-03-2.jsonl")
      var plain = SessionLog(run: run, sink: try LogWriter(url: url, first: try run.headerLine()))
      var replay = SessionDriver()
      for r in log.run.records { #expect(replay.answer(&plain, with: r.answer) == nil) }
      let bytes = try contents(sink.url)
      let plainBytes = try contents(url)
      let logged = try log.run.logBytes()
      #expect(bytes == plainBytes)
      #expect(bytes == logged)
    }
  }

  /// AC3: the pause card says the answers are saved only while the last write succeeded.
  @Test func thePauseCardSaysSavedOnlyWhenTheLastWriteSucceeded() throws {
    try withTemporaryStorageRoot {
      var (log, sink) = try flakySessionLog(failOn: 2)
      var driver = SessionDriver()
      #expect(log.lastWriteSaved && log.pauseText.contains("Your answers are saved."))
      _ = driver.answer(&log)
      #expect(log.lastWriteSaved && log.pauseText.contains("Your answers are saved."))
      _ = driver.answer(&log)
      #expect(!log.lastWriteSaved)
      #expect(!log.pauseText.contains("saved."), "\(log.pauseText)")
      #expect(log.pauseText.contains("Answer 2 is not saved"))
      sink.fixed = true
      _ = log.retry()
      #expect(log.lastWriteSaved && log.pauseText.contains("Your answers are saved."))
    }
  }

  /// The not-saved card in the pause card's layout: what happened, what is on disk while the file is there, and the
  /// two keys. With the file removed it says the log is gone, and Try again names the new reason.
  @Test func theNotSavedCardSaysWhatHappenedAndWhatIsSafe() throws {
    try withTemporaryStorageRoot {
      var (log, sink) = try flakySessionLog(failOn: 3)
      var driver = SessionDriver()
      for _ in 1...3 { _ = driver.answer(&log) }
      #expect(
        log.unsavedText == """
          ANSWER NOT SAVED

          Answer 3 could not be written to 2026-11-03-1.jsonl: \(fullDisk).
          Answers 1 to 2 are in it.

          Return: try again
          Q: stop here
          """)
      try FileManager.default.removeItem(at: sink.url)
      #expect(!log.unsavedText.contains("are in it"))
      #expect(log.unsavedText.contains("The log is gone"))
      sink.fixed = true
      let retried = log.retry()
      let gone = try #require(retried, "a removed file fails the retry")
      #expect(gone.reason != fullDisk && gone.reason.contains("2026-11-03-1.jsonl"))
      #expect(log.unsavedText.contains(gone.reason))
      #expect(log.run.completed == 2)
    }
  }

  /// Return on the card when the write fails again: the card adds one line above the keys, so the retry shows it ran.
  /// A retry that then succeeds and a later failure start the card afresh, without that line.
  @Test func theNotSavedCardSaysWhenTryAgainFailedAgain() throws {
    try withTemporaryStorageRoot {
      var (log, sink) = try flakySessionLog(failOn: 3)
      var driver = SessionDriver()
      for _ in 1...3 { _ = driver.answer(&log) }
      let first = log.unsavedText
      #expect(!first.contains("Tried again"))
      #expect(log.retry() != nil)
      #expect(
        log.unsavedText == """
          ANSWER NOT SAVED

          Answer 3 could not be written to 2026-11-03-1.jsonl: \(fullDisk).
          Answers 1 to 2 are in it.
          Tried again: still not saved.

          Return: try again
          Q: stop here
          """)
      sink.fixed = true
      #expect(log.retry() == nil)
      #expect(!log.unsavedText.contains("Tried again"), "a retry that worked clears the line")
    }
  }

  @Test func savedAnswersCountsTheLinesInTheLog() {
    #expect(Storage.savedAnswers(0) == "No answers are")
    #expect(Storage.savedAnswers(1) == "Answer 1 is")
    #expect(Storage.savedAnswers(7) == "Answers 1 to 7 are")
  }

  /// The app's message after Q on the not-saved card says where the session stopped, what is on disk, and one next
  /// step: reduce the selected log when it holds answers, else start a new session once the cause is fixed.
  @Test func theStopMessageSaysWhereTheSessionStopped() {
    let f = WriteFailure(file: URL(fileURLWithPath: "/s/2026-11-03-1.jsonl"), reason: "no space")
    let reduce = "The log is selected: choose Reduce selected to see what those answers show."
    let startAgain = "Make room on the disk or fix that folder, then start a new session."
    let kept = Storage.sessionStoppedMessage(f, failed: 238, fileExists: true)
    #expect(
      kept.hasPrefix("The session stopped at answer 238: it could not be written to 2026-11-03-1.jsonl: no space."))
    #expect(kept.hasSuffix("Answers 1 to 237 are in 2026-11-03-1.jsonl. \(reduce)"))
    let gone = Storage.sessionStoppedMessage(f, failed: 238, fileExists: false)
    #expect(gone.contains("is gone") && !gone.contains("237"))
    #expect(gone.hasSuffix("no answer of this session is on disk. \(startAgain)"))
    let empty = Storage.sessionStoppedMessage(f, failed: 1, fileExists: true)
    #expect(empty.hasSuffix("No answers are in 2026-11-03-1.jsonl. \(startAgain)"), "an empty log is not to reduce")
  }
}

/// The log file itself, and the other files the app writes: each failure names the file and why.
extension SessionLogTests {
  @Test func aLogWriterFailsOnceItsFileIsRemoved() throws {
    try withTemporaryStorageRoot {
      let url = Storage.sessions.appendingPathComponent("a.jsonl")
      let writer = try LogWriter(url: url, first: Array("h\n".utf8))
      try writer.append(Array("1\n".utf8))
      try FileManager.default.removeItem(at: url)
      #expect(throws: WriteFailure.self) { try writer.append(Array("2\n".utf8)) }
      #expect(!FileManager.default.fileExists(atPath: url.path), "nothing is made in its place")
    }
  }

  /// A line left in part, as a full disk can leave it, is cut off by the next line, so the file ends on whole lines.
  @Test func aLineLeftInPartIsCutOffByTheNext() throws {
    try withTemporaryStorageRoot {
      let url = Storage.sessions.appendingPathComponent("a.jsonl")
      let writer = try LogWriter(url: url, first: Array("h\n".utf8))
      let handle = try FileHandle(forWritingTo: url)
      try handle.seekToEnd()
      try handle.write(contentsOf: Data("{\"n\":".utf8))
      try handle.close()
      try writer.append(Array("1\n".utf8))
      #expect(try contents(url) == Array("h\n1\n".utf8))
    }
  }

  /// A full disk that takes part of answer 4's line before it fails: the file is cut back to the header and 3 whole
  /// lines, and parses; once there is room, Try again writes the line once.
  @Test func aLineWrittenInPartIsCutOffWhenItsWriteFails() throws {
    final class Disk: @unchecked Sendable { var full = false }
    let disk = Disk()
    try withTemporaryStorageRoot {
      let run = try ObserverRun(header: try ReportFixture.header())
      let url = Storage.sessions.appendingPathComponent("2026-11-03-1.jsonl")
      let writer = try LogWriter(url: url, first: try run.headerLine()) { handle, data in
        guard disk.full else { return try handle.write(contentsOf: data) }
        try handle.write(contentsOf: data.prefix(data.count / 2))
        throw CocoaError(.fileWriteOutOfSpace)
      }
      var log = SessionLog(run: run, sink: writer)
      var driver = SessionDriver()
      for _ in 1...3 { #expect(driver.answer(&log) == nil) }
      disk.full = true
      #expect(driver.answer(&log) != nil)
      let bytes = try contents(url)
      #expect(bytes.last == 0x0a && bytes.split(separator: 0x0a).count == 4)
      #expect(try TrialLog.parse(bytes).trials.count == 3)
      disk.full = false
      #expect(log.retry() == nil)
      #expect(log.run.completed == 4)
      #expect(try contents(url) == (try log.run.logBytes()))
    }
  }

  /// AC4: a log that cannot be created throws, naming the file and the reason; an existing file is never replaced.
  @Test func aLogThatCannotBeCreatedSaysWhichAndWhy() throws {
    try withTemporaryStorageRoot {
      let run = try ObserverRun(header: try ReportFixture.header())
      try FileManager.default.createDirectory(at: Storage.root, withIntermediateDirectories: true)
      try Data("not a folder".utf8).write(to: Storage.sessions)
      let url = Storage.sessions.appendingPathComponent("2026-11-03-1.jsonl")
      do {
        _ = try SessionLog.create(run: run, at: url)
        Issue.record("created a log inside a file")
      } catch let error as WriteFailure {
        #expect(error.file == url && !error.reason.isEmpty)
        let message = Storage.logCreateMessage(error)
        #expect(message.hasPrefix("The session could not start: its log 2026-11-03-1.jsonl could not be created in "))
        #expect(message.contains(error.reason) && message.contains(Storage.sessions.path))
        #expect(!message.contains("Probe again") && !message.contains("seed"))
      }

      try FileManager.default.removeItem(at: Storage.sessions)
      try FileManager.default.createDirectory(at: Storage.sessions, withIntermediateDirectories: true)
      try Data("kept\n".utf8).write(to: url)
      #expect(throws: WriteFailure.self) { try SessionLog.create(run: run, at: url) }
      #expect(try contents(url) == Array("kept\n".utf8), "the existing file is unchanged")
    }
  }

  /// A header that a full disk takes only part of leaves no file to be listed as a log; a file already there is never
  /// removed, even when the header cannot be written.
  @Test func aLogWhoseHeaderCannotBeWrittenIsRemovedUnlessItWasThere() throws {
    let halfThenFull: LogWriter.Write = { handle, data in
      try handle.write(contentsOf: data.prefix(data.count / 2))
      throw CocoaError(.fileWriteOutOfSpace)
    }
    try withTemporaryStorageRoot {
      let url = Storage.sessions.appendingPathComponent("2026-11-03-1.jsonl")
      #expect(throws: WriteFailure.self) { try LogWriter(url: url, first: Array("header\n".utf8), write: halfThenFull) }
      #expect(!FileManager.default.fileExists(atPath: url.path), "no part-written log is left")
      #expect(Storage.sessionLogs().isEmpty)

      try Data("kept\n".utf8).write(to: url)
      #expect(throws: WriteFailure.self) { try LogWriter(url: url, first: Array("header\n".utf8), write: halfThenFull) }
      #expect(try contents(url) == Array("kept\n".utf8), "the existing file stays byte for byte")
    }
  }

  /// AC5: of three logs, the one whose name is already in the folder is named with the reason; the other two are copied
  /// byte for byte, and the file already there is unchanged.
  @Test func anExportNamesTheLogItCouldNotCopyAndCopiesTheRest() throws {
    try withTemporaryStorageRoot {
      try FileManager.default.createDirectory(at: Storage.sessions, withIntermediateDirectories: true)
      let logs = ["a", "b", "c"].map { Storage.sessions.appendingPathComponent("2026-11-03-\($0).jsonl") }
      for (i, url) in logs.enumerated() { try Data("log \(i)\n".utf8).write(to: url) }
      let folder = Storage.root.appendingPathComponent("export", isDirectory: true)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let existing = folder.appendingPathComponent("2026-11-03-c.jsonl")
      try Data("someone else's\n".utf8).write(to: existing)

      let failures = Storage.exportLogs(logs, to: folder)
      #expect(failures.count == 1)
      #expect(failures.first?.file == existing && failures.first?.reason.isEmpty == false)
      #expect(failures.first?.fileExisted == true, "the cause is the file of the same name")
      for url in logs.prefix(2) {
        #expect(try contents(folder.appendingPathComponent(url.lastPathComponent)) == (try contents(url)))
      }
      #expect(try contents(existing) == Array("someone else's\n".utf8))

      let message = try #require(Storage.exportMessage(failures, total: 3))
      #expect(message.hasPrefix("2 of 3 logs exported. Not exported:\n"))
      #expect(message.contains(failures[0].reason) && message.contains("2026-11-03-c.jsonl"))
      #expect(message.hasSuffix("never replaced: choose another folder, or move that file first."))
      #expect(Storage.exportMessage([], total: 3) == nil)
    }
  }

  /// A log not copied for another reason than a file of its name already there gets the reason alone, not the advice
  /// about an existing file.
  @Test func anExportThatFailsForAnotherReasonGivesOnlyTheReason() throws {
    try withTemporaryStorageRoot {
      let missing = Storage.sessions.appendingPathComponent("2026-11-03-gone.jsonl")
      let folder = Storage.root.appendingPathComponent("export", isDirectory: true)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let failures = Storage.exportLogs([missing], to: folder)
      let failure = try #require(failures.first)
      #expect(!failure.fileExisted)
      let message = try #require(Storage.exportMessage(failures, total: 1))
      #expect(message.hasPrefix("0 of 1 log exported. Not exported:\n"))
      #expect(message.contains(failure.reason) && message.contains("2026-11-03-gone.jsonl"))
      #expect(message.hasSuffix("\n\nMake room on the disk or choose another folder, then export again."))
      #expect(!message.contains("never replaced"))
    }
  }

  /// Each log not exported is named once: by the reason when it names the log, else before it. One log is "log".
  @Test func anExportMessageNamesEachLogOnceAndEndsOnANextStep() {
    let folder = URL(fileURLWithPath: "/e")
    let full = WriteFailure(file: folder.appendingPathComponent("a.jsonl"), reason: "no space")
    let named = WriteFailure(file: folder.appendingPathComponent("b.jsonl"), reason: "“b.jsonl” couldn’t be opened")
    #expect(
      Storage.exportMessage([full, named], total: 3)
        == "1 of 3 logs exported. Not exported:\na.jsonl: no space.\n“b.jsonl” couldn’t be opened.\n\n"
        + "Make room on the disk or choose another folder, then export again.")
    #expect(Storage.exportMessage([full], total: 1)?.hasPrefix("0 of 1 log exported. Not exported:\n") == true)
  }

  /// A NotchedError, as from encoding a line, is given in its own words, not as an error number.
  @Test func aNotchedErrorIsGivenInItsOwnWords() {
    let error = NotchedError(.file, "trial log: bad sample point.")
    let f = WriteFailure(file: URL(fileURLWithPath: "/s/a.jsonl"), error: error)
    #expect(f.reason == "trial log: bad sample point")
  }

  /// A probe's answers that cannot be saved are named with the file and the reason, not left out of the message.
  @Test func aProbeRecordThatCannotBeSavedSaysWhichAndWhy() throws {
    let key = ReportFixture.key
    try withTemporaryStorageRoot {
      try FileManager.default.createDirectory(at: Storage.root, withIntermediateDirectories: true)
      try Data("not a folder".utf8).write(to: Storage.seeds)
      let saved = Result { () throws(WriteFailure) in try Storage.saveProbeRecord(.object([:]), key: key) }
      guard case .failure(let f) = saved else {
        Issue.record("saved a probe record inside a file")
        return
      }
      #expect(f.file == Storage.probeRecordURL(key) && !f.reason.isEmpty)
      #expect(
        Storage.probeRecordNote(saved)
          == "\n\nThe answers could not be saved to \(f.file.lastPathComponent): \(f.reason).")
      #expect(f.file.lastPathComponent == "Test1,1-3024x1964.probe.json")

      try FileManager.default.removeItem(at: Storage.seeds)
      let url = try Storage.saveProbeRecord(.object([:]), key: key)
      #expect(
        Storage.probeRecordNote(.success(url))
          == "\n\nThe answers are in Test1,1-3024x1964.probe.json, beside the seeds.")
    }
  }
}
