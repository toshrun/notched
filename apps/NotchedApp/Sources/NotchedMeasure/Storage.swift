// Where the app keeps its work: Application Support/Notched Measure, with seed profiles, session trial logs, and the
// panel descriptions that say whether a photo verified a display's subpixel layout.
// Logs are appended after every trial, so an interrupted session keeps every answer given, and an answer that cannot
// be written stops the session (SessionLog).
import Foundation
import NotchedCore

enum Storage {
  /// A directory standing in for Application Support/Notched Measure; tests bind it for the work they run, so tests
  /// that run at the same time each keep to their own folder.
  @TaskLocal static var rootOverride: URL?

  static var root: URL {
    if let rootOverride { return rootOverride }
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return base.appendingPathComponent("Notched Measure", isDirectory: true)
  }
  /// The shared seeds folder, `Application Support/Notched/seeds`; under a test's `rootOverride`, `seeds` in that root.
  static var seeds: URL {
    if let rootOverride { return rootOverride.appendingPathComponent("seeds", isDirectory: true) }
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return SeedsFolder.url(applicationSupport: support)
  }
  static var sessions: URL { root.appendingPathComponent("sessions", isDirectory: true) }
  static var panels: URL { root.appendingPathComponent("panels", isDirectory: true) }

  static func ensure() throws {
    if rootOverride == nil {
      let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      _ = try? SeedsFolder.migrate(applicationSupport: support)
    }
    for d in [seeds, sessions, panels] {
      try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    }
  }

  /// The seed file of `kind` for a display: a notch's, or the separate file a hole fit is saved to. A display with
  /// no cut-out has none, and the notch's is named.
  static func seedURL(_ key: ProfileKey, kind: CutoutKind = .notch) -> URL {
    seeds.appendingPathComponent(seedFileName(key, kind: kind) ?? seedFileName(key, kind: .notch)!)
  }

  /// The panel description file for a display.
  static func panelURL(_ key: ProfileKey) -> URL {
    panels.appendingPathComponent("\(key.modelIdentifier)-\(key.panelWidth)x\(key.panelHeight).json")
  }

  /// Saves a panel description for a display after decoding it; a file that does not decode is refused and nothing is
  /// written. Returns what it decoded.
  @discardableResult
  static func savePanel(_ bytes: [UInt8], key: ProfileKey) throws -> PanelConstruction {
    let panel = try PanelConstruction.decodeFile(bytes)
    try ensure()
    try Data(bytes).write(to: panelURL(key), options: .atomic)
    return panel
  }

  /// The saved panel description for a display; nil when there is none. A saved file that no longer decodes throws its
  /// `.file` error, so a caller can say so instead of reporting that no layout is stated.
  static func loadPanel(_ key: ProfileKey) throws -> PanelConstruction? {
    guard let data = FileManager.default.contents(atPath: panelURL(key).path) else { return nil }
    return try PanelConstruction.decodeFile([UInt8](data))
  }

  /// Saves the seed to the file of `kind`, the notch's by default, keeping the one it replaces as
  /// `<display>.previous.json`, one generation deep. A probe's hole seed passes `.hole`, so it never replaces the
  /// display's notch seed.
  static func saveSeed(_ p: Profile, kind: CutoutKind = .notch) throws {
    try ensure()
    try writeKeepingPrevious(try p.fileBytes(), to: seedURL(p.key, kind: kind))
  }

  /// Where a probe's answers are kept: `<display>.probe.json`, beside the seeds.
  static func probeRecordURL(_ key: ProfileKey) -> URL {
    seeds.appendingPathComponent("\(key.modelIdentifier)-\(key.panelWidth)x\(key.panelHeight).probe.json")
  }

  /// Keeps a probe's answers at `probeRecordURL`, replacing the last probe's; a failure names that file and why.
  @discardableResult
  static func saveProbeRecord(_ record: JSONValue, key: ProfileKey) throws(WriteFailure) -> URL {
    let url = probeRecordURL(key)
    do {
      try ensure()
      try Data(try record.canonicalCompact()).write(to: url, options: .atomic)
    } catch {
      throw WriteFailure(file: url, error: error)
    }
    return url
  }

  /// The line the probe's message ends with: where its answers are, or which file they could not be saved to and why.
  static func probeRecordNote(_ saved: Result<URL, WriteFailure>) -> String {
    switch saved {
    case .success(let url): "\n\nThe answers are in \(url.lastPathComponent), beside the seeds."
    case .failure(let f): "\n\nThe answers could not be saved to \(f.file.lastPathComponent): \(f.reason)."
    }
  }

  /// Copies each log in `logs` into `folder` under its own name, never replacing a file already there. Returns the
  /// logs not copied, by name, each with the reason; empty when every one was copied.
  static func exportLogs(_ logs: [URL], to folder: URL) -> [WriteFailure] {
    var failures: [WriteFailure] = []
    for url in logs {
      let target = folder.appendingPathComponent(url.lastPathComponent)
      do { try FileManager.default.copyItem(at: url, to: target) } catch {
        failures.append(WriteFailure(file: target, error: error))
      }
    }
    return failures.sorted { $0.file.lastPathComponent < $1.file.lastPathComponent }
  }

  /// What an export of `total` logs says when some were not copied, ending on what to do next; nil when every one was.
  static func exportMessage(_ failures: [WriteFailure], total: Int) -> String? {
    guard !failures.isEmpty else { return nil }
    let lines = failures.map(exportLine).joined(separator: "\n")
    let copied = total - failures.count
    let next =
      failures.contains(where: \.fileExisted)
      ? "A file already in the folder is never replaced: choose another folder, or move that file first."
      : "Make room on the disk or choose another folder, then export again."
    return "\(copied) of \(total) \(total == 1 ? "log" : "logs") exported. Not exported:\n\(lines)\n\n\(next)"
  }

  /// A log not exported and why: the reason alone when it already names the log, else the log's name before it.
  private static func exportLine(_ f: WriteFailure) -> String {
    let name = f.file.lastPathComponent
    return f.reason.contains(name) ? "\(f.reason)." : "\(name): \(f.reason)."
  }

  /// The failure shown when a session's log cannot be created: no trial was shown, so nothing is lost.
  static func logCreateMessage(_ f: WriteFailure) -> String {
    "The session could not start: its log \(f.file.lastPathComponent) could not be created in "
      + "\(f.file.deletingLastPathComponent().path): \(f.reason).\n\n"
      + "No trial was shown, so no answer is lost. Make room on the disk or fix that folder, then start again."
  }

  /// The message after a session stopped at answer `failed` because it could not be saved: where it stopped, why,
  /// which answers are on disk, and what to do next: reduce the log, which the app selects, when it holds answers,
  /// else start a new session once the cause is fixed.
  static func sessionStoppedMessage(_ f: WriteFailure, failed: Int, fileExists: Bool) -> String {
    let safe =
      fileExists
      ? "\(savedAnswers(failed - 1)) in \(f.file.lastPathComponent)."
      : "The log \(f.file.lastPathComponent) is gone, so no answer of this session is on disk."
    let next =
      fileExists && failed > 1
      ? "The log is selected: choose Reduce selected to see what those answers show."
      : "Make room on the disk or fix that folder, then start a new session."
    return
      "The session stopped at answer \(failed): it could not be written to \(f.file.lastPathComponent): "
      + "\(f.reason).\n\n\(safe) \(next)"
  }

  /// Which answers a log holds when it holds the first `count`.
  static func savedAnswers(_ count: Int) -> String {
    switch count {
    case ...0: "No answers are"
    case 1: "Answer 1 is"
    default: "Answers 1 to \(count) are"
    }
  }

  /// Whether `p` can start a session from a seed of `kind`: a notch by `requireNotchSeed`, a hole when it is one.
  private static func require(_ p: Profile, kind: CutoutKind) throws {
    if kind == .notch { return try requireNotchSeed(p) }
    let found = p.resolvedCutout.kind
    guard found == kind else {
      throw NotchedError(
        .profile, "profile \(p.id) has cutout kind \(found.rawValue): this seed file holds a \(kind.rawValue)")
    }
  }

  /// Reads the saved seed of `kind` once: the seed when it is valid and of that kind, or the reason a valid one is
  /// refused (a hole in the notch's file). Both are nil when there is no file or it is invalid.
  static func readSeed(_ key: ProfileKey, kind: CutoutKind = .notch) -> (seed: Profile?, refusal: String?) {
    guard let p = try? loadProfile(atPath: seedURL(key, kind: kind).path) else { return (nil, nil) }
    do { try require(p, kind: kind) } catch { return (nil, (error as? NotchedError)?.message ?? "\(error)") }
    return (p, nil)
  }

  /// The saved seed of `kind`, when it is valid and of that kind; `seedRefusal` says why a valid one is not returned.
  static func loadSeed(_ key: ProfileKey, kind: CutoutKind = .notch) -> Profile? {
    readSeed(key, kind: kind).seed
  }

  /// Why a valid saved seed of `kind` is refused (a hole in the notch's file), or nil when there is
  /// none, it is invalid, or it is accepted.
  static func seedRefusal(_ key: ProfileKey, kind: CutoutKind = .notch) -> String? {
    readSeed(key, kind: kind).refusal
  }

  /// The kinds of seed a session can start from: the notch's when its file holds one, then the hole's.
  static func availableSeedKinds(_ key: ProfileKey) -> [CutoutKind] {
    availableSeedKinds(notch: loadSeed(key, kind: .notch) != nil, hole: loadSeed(key, kind: .hole) != nil)
  }

  /// The kinds offered, notch first, for which a seed exists.
  static func availableSeedKinds(notch: Bool, hole: Bool) -> [CutoutKind] {
    (notch ? [CutoutKind.notch] : []) + (hole ? [CutoutKind.hole] : [])
  }

  /// The kind a refresh settles on: the chosen one, or the notch when the chosen hole seed is gone.
  static func settledSeedKind(chosen: CutoutKind, available: [CutoutKind]) -> CutoutKind {
    chosen == .hole && !available.contains(.hole) ? .notch : chosen
  }

  /// What a display that reports no notch lacks for the chosen kind, or nil when it has nothing to lack: only a notch
  /// seed needs a reported notch. With a hole seed saved the Seed picker is shown and names the way out; without
  /// one, the hole seed's file `holeFile` is named.
  static func noNotchProblem(chosen: CutoutKind, available: [CutoutKind], holeFile: String) -> String? {
    guard chosen == .notch else { return nil }
    let head = "macOS reports no notch on the built-in display."
    if available.contains(.hole) {
      return "\(head) A display with a hole is measured from a hole seed: choose it under Seed."
    }
    return
      "\(head) A display with a hole is measured from a hole seed, which is read from `\(holeFile)`; none is saved."
  }

  /// The failure shown when a session cannot start from a seed of `kind`, with what can be done about it: a notch seed
  /// is made again by the probe or from a row-mask file, a hole seed by saving another hole fit to `holeFile`.
  static func sessionStartMessage(reason: String, kind: CutoutKind, holeFile: String) -> String {
    let advice =
      kind == .hole
      ? "Save a new hole fit to `\(holeFile)`."
      : "Probe again, or use \(ButtonName.probeFile.title) to make a new one."
    return "The session could not start: \(reason).\n\nThe seed decides where the session measures. \(advice)"
  }

  /// Session logs, newest first.
  static func sessionLogs() -> [URL] {
    let urls =
      (try? FileManager.default.contentsOfDirectory(at: sessions, includingPropertiesForKeys: nil)) ?? []
    return urls.filter { $0.pathExtension == "jsonl" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
  }

  /// The day a session log's name starts with, YYYY-MM-DD; nil for a name that does not start with one.
  static func logDate(_ url: URL) -> String? {
    let name = url.lastPathComponent
    guard name.count >= 10 else { return nil }
    let day = String(name.prefix(10))
    return day.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) == nil ? nil : day
  }

  /// A session log read up to its last whole line, and the run that carries on from it. Throws when the log does not
  /// parse or its trials are not the ones its header's run would ask.
  static func readSession(at url: URL) throws -> (prefix: TrialLogPrefix, run: ObserverRun) {
    guard let data = FileManager.default.contents(atPath: url.path) else {
      throw NotchedError(.file, "no file at \(url.path)")
    }
    let prefix = try TrialLog.parseWholeLines([UInt8](data))
    return (prefix, try ObserverRun(continuing: prefix.log))
  }

  /// The session `url` holds when it stopped before its last answer; nil when it is complete or cannot be read.
  static func unfinishedSession(at url: URL) -> SavedSession? {
    guard let read = try? readSession(at: url), read.run.completed < read.run.totalTrials else { return nil }
    return SavedSession(
      date: logDate(url) ?? read.prefix.log.header.date, completed: read.run.completed, total: read.run.totalTrials)
  }

  static func newSessionURL(date: String) -> URL {
    var n = 1
    var url = sessions.appendingPathComponent("\(date)-\(n).jsonl")
    while FileManager.default.fileExists(atPath: url.path) {
      n += 1
      url = sessions.appendingPathComponent("\(date)-\(n).jsonl")
    }
    return url
  }
}

/// A file that could not be written: which, and why, in words a person can act on.
struct WriteFailure: Error, Equatable {
  var file: URL
  var reason: String
  /// Whether the write failed because a file of that name was already there.
  var fileExisted: Bool

  init(file: URL, reason: String, fileExisted: Bool = false) {
    self.file = file
    self.reason = reason
    self.fileExisted = fileExisted
  }

  /// The failure to write `file` that `error` describes, in a NotchedError's own words when it is one.
  init(file: URL, error: Error) {
    let text =
      (error as? WriteFailure)?.reason ?? (error as? NotchedError)?.message ?? (error as NSError).localizedDescription
    let existed = (error as? WriteFailure)?.fileExisted ?? ((error as? CocoaError)?.code == .fileWriteFileExists)
    self.init(file: file, reason: text.hasSuffix(".") ? String(text.dropLast()) : text, fileExisted: existed)
  }
}

/// Where a session's lines go, one whole line at a time.
protocol LineSink: AnyObject {
  /// The file the lines are written to.
  var url: URL { get }
  /// Writes `bytes` after the last line written, or throws and leaves the file as it was before the call.
  func append(_ bytes: [UInt8]) throws(WriteFailure)
}

/// A log file written a whole line at a time. Each line is written and synced to disk before `append` returns; a line
/// that fails is cut off, here or by the next `append`, so the file ends on a whole line and a retried line is written
/// once.
final class LogWriter: LineSink {
  /// Writes a line's bytes to the open file; a test passes one that writes part of them and throws, as a full disk does.
  typealias Write = (FileHandle, Data) throws -> Void

  let url: URL
  /// The length of the file's whole lines.
  private var committed: UInt64
  private let write: Write

  /// Creates the file at `url` holding `first`; never replaces a file already there. When `first` cannot be written
  /// in full the new file is removed, so no part-written log is left to be listed.
  init(url: URL, first: [UInt8], write: @escaping Write = { try $0.write(contentsOf: $1) }) throws(WriteFailure) {
    self.url = url
    self.write = write
    do {
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data().write(to: url, options: .withoutOverwriting)
    } catch {
      // a file already there is not this writer's, so it is left as it was
      throw WriteFailure(file: url, error: error)
    }
    do {
      let handle = try FileHandle(forWritingTo: url)
      do {
        try write(handle, Data(first))
        try handle.synchronize()
      } catch {
        try? handle.close()
        throw error
      }
      try handle.close()
    } catch {
      try? FileManager.default.removeItem(at: url)
      throw WriteFailure(file: url, error: error)
    }
    committed = UInt64(first.count)
  }

  /// Opens the log at `url` to carry on after its first `committed` bytes, the whole lines a read of it found; what
  /// follows them, a line a crash cut short, is cut off by the first `append`.
  init(resuming url: URL, committed: Int, write: @escaping Write = { try $0.write(contentsOf: $1) }) {
    self.url = url
    self.write = write
    self.committed = UInt64(committed)
  }

  func append(_ bytes: [UInt8]) throws(WriteFailure) {
    do {
      // opened for each line, so a file removed during the session fails here instead of taking lines unseen
      let handle = try FileHandle(forWritingTo: url)
      do {
        try handle.truncate(atOffset: committed)
        try write(handle, Data(bytes))
        try handle.synchronize()
      } catch {
        // a line written in part is cut off, so the file still ends on a whole line
        try? handle.truncate(atOffset: committed)
        try? handle.close()
        throw error
      }
      try handle.close()
    } catch {
      throw WriteFailure(file: url, error: error)
    }
    committed += UInt64(bytes.count)
  }
}

/// Today as YYYY-MM-DD in the local calendar.
func today() -> String {
  let f = DateFormatter()
  f.locale = Locale(identifier: "en_US_POSIX")
  f.calendar = Calendar(identifier: .gregorian)
  f.dateFormat = "yyyy-MM-dd"
  return f.string(from: Date())
}
