// A session's run and the log it is written to, kept in step: an answer counts only once its line is on disk.
import Foundation
import NotchedCore

/// An observer run and its log. Each answer is recorded on a copy of the run, its line written, and the copy kept only
/// when the write succeeded, so `run` never holds an answer the log lacks. After a failed write the answer waits in
/// `unsaved`: later answers are refused until `retry` writes it.
struct SessionLog {
  /// The run as far as the log holds it.
  private(set) var run: ObserverRun
  let sink: LineSink
  /// The run with the answer whose line could not be written.
  private var unsaved: ObserverRun?
  /// Why the last write failed; nil when it succeeded.
  private(set) var failure: WriteFailure?
  /// Whether the last `retry` failed too, so the card can say the retry ran.
  private(set) var retryFailed = false

  /// A log over `sink`, which already holds the run's header line.
  init(run: ObserverRun, sink: LineSink) {
    self.run = run
    self.sink = sink
  }

  /// Creates the log file at `url` with the run's header line; never replaces a file already there.
  static func create(run: ObserverRun, at url: URL) throws(WriteFailure) -> SessionLog {
    let header: [UInt8]
    do { header = try run.headerLine() } catch { throw WriteFailure(file: url, error: error) }
    return SessionLog(run: run, sink: try LogWriter(url: url, first: header))
  }

  /// Carries on the log at `url`: takes its lock first, so no other copy of the app writes to it, then reads it under
  /// the lock, replays its whole lines, and refuses it when its trials do not replay, it is finished, or it does not
  /// fit `fit`. Only then is a last line cut short removed, so the file parses before the first new answer is written.
  /// Returns the log and whether a cut-short line was removed; on any refusal the file is left as it was.
  static func carryOn(at url: URL, fit: SessionFit) throws(WriteFailure) -> (log: SessionLog, droppedLine: Bool) {
    let writer = try LogWriter(continuing: url)
    let read: TrialLogPrefix
    let run: ObserverRun
    do {
      read = try TrialLog.parseWholeLines([UInt8](try Data(contentsOf: url)))
      run = try ObserverRun(continuing: read.log)
    } catch {
      throw WriteFailure(file: url, reason: Storage.replayReason(error))
    }
    guard run.completed < run.totalTrials else { throw WriteFailure(file: url, reason: "the session is finished") }
    if let problem = fit.problem(with: run.header) { throw WriteFailure(file: url, reason: problem) }
    try writer.cut(to: read.byteCount)
    return (SessionLog(run: run, sink: writer), read.droppedLine)
  }

  /// Whether the last write reached the file.
  var lastWriteSaved: Bool { failure == nil }

  /// The next trial, as `ObserverRun.next` gives it.
  mutating func next() -> (point: SamplePoint, x: Double, stimulus: Stimulus, block: Int)? { run.next() }

  mutating func confirmAlignment() { run.confirmAlignment() }

  /// Records `answer` to the current trial and writes its line. Returns why the line could not be written, and then
  /// the run stays where it was; while an earlier answer is unsaved, nothing is recorded and that failure returns.
  mutating func answer(_ answer: Answer, milliseconds: Int) -> WriteFailure? {
    if let failure { return failure }
    var next = run
    next.record(answer, milliseconds: milliseconds)
    return write(next)
  }

  /// Writes the unsaved answer again. Returns nil once it is written, or when none waits; otherwise the new reason.
  mutating func retry() -> WriteFailure? {
    guard let unsaved else { return nil }
    let f = write(unsaved)
    retryFailed = f != nil
    return f
  }

  /// Writes the last record of `next` and keeps `next` as the run when it is written.
  private mutating func write(_ next: ObserverRun) -> WriteFailure? {
    guard let record = next.records.last else { return nil }
    do {
      try sink.append(try next.line(for: record))
    } catch {
      let f = WriteFailure(file: sink.url, error: error)
      unsaved = next
      failure = f
      return f
    }
    run = next
    unsaved = nil
    failure = nil
    return nil
  }

  /// What the pause cards say of the answers: saved only when the last write reached the file.
  var savedLine: String {
    lastWriteSaved
      ? "Your answers are saved."
      : "Answer \(run.completed + 1) is not saved: \(failure?.reason ?? "")."
  }

  /// The pause card.
  var pauseText: String { "PAUSED\n\n\(savedLine)\n\nReturn: carry on\nQ: stop here" }

  /// What the display card says is safe: the answers, and, when a picture was up, that it comes again.
  func heldSafeLine(pictureUp: Bool) -> String {
    savedLine + (pictureUp ? " Picture \(run.completed + 1) was not answered; it comes again." : "")
  }

  /// The card after an answer could not be written: which file and why, what is on disk, whether Try again failed
  /// again, and the two ways on.
  var unsavedText: String {
    let n = run.completed + 1
    let file = sink.url.lastPathComponent
    let safe =
      FileManager.default.fileExists(atPath: sink.url.path)
      ? "\(Storage.savedAnswers(n - 1)) in it."
      : "The log is gone: no answer of this session is on disk."
    let retried = retryFailed ? "\nTried again: still not saved." : ""
    return """
      ANSWER NOT SAVED

      Answer \(n) could not be written to \(file): \(failure?.reason ?? "unknown reason").
      \(safe)\(retried)

      Return: try again
      Q: stop here
      """
  }
}
