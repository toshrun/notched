// Where the app keeps its work: Application Support/Notched Measure, with seed profiles and session trial logs.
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

  static func ensure() throws {
    if rootOverride == nil {
      let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      _ = try? SeedsFolder.migrate(applicationSupport: support)
    }
    for d in [seeds, sessions] {
      try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    }
  }

  /// The seed file of `kind` for a display: a notch's, or the separate file a hole fit is saved to. A display with
  /// no cut-out has none, and the notch's is named.
  static func seedURL(_ key: ProfileKey, kind: CutoutKind = .notch) -> URL {
    seeds.appendingPathComponent(seedFileName(key, kind: kind) ?? seedFileName(key, kind: .notch)!)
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
  /// seed needs a reported notch. With a hole seed saved the Outline row under Details offers Hole, and the message names it; without
  /// one, the hole seed's file `holeFile` is named.
  static func noNotchProblem(chosen: CutoutKind, available: [CutoutKind], holeFile: String) -> String? {
    guard chosen == .notch else { return nil }
    let head = "macOS reports no notch on the built-in display."
    if available.contains(.hole) {
      return "\(head) A display with a hole is measured from a hole seed: choose Hole in the Outline row under Details."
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

  /// Session logs, newest first by name.
  static func sessionLogs() -> [URL] {
    let urls =
      (try? FileManager.default.contentsOfDirectory(at: sessions, includingPropertiesForKeys: nil)) ?? []
    return urls.filter { $0.pathExtension == "jsonl" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
  }

  /// What the Report lists of the session logged at `url`: the day it started, the blocks its answers finish, and the
  /// display it was measured on. The day is the one in the log's name, else the header's. Throws when the log does not
  /// read; a last line a crash cut short is dropped, as carrying on drops it.
  static func readSession(_ url: URL) throws -> SessionEntry {
    guard let data = FileManager.default.contents(atPath: url.path) else {
      throw NotchedError(.file, "\(url.lastPathComponent) cannot be opened")
    }
    let log = try TrialLog.parseWholeLines([UInt8](data)).log
    let header = log.header
    return SessionEntry(
      url: url, day: logDate(url) ?? dayOnly(header.date),
      blocksDone: ObserverRun.wholeBlocks(header, answered: log.trials.count), blocks: max(1, header.blocks),
      modelIdentifier: header.key.modelIdentifier)
  }

  /// Each log in `logs`, read by `readSession`; a log that does not read keeps only its url and the day in its name.
  static func sessionFiles(_ logs: [URL]) -> [SessionFile] {
    logs.map { url in SessionFile(url: url, entry: try? readSession(url)) }
  }

  /// The first ten characters of `date` when they are a day, YYYY-MM-DD; nil otherwise.
  private static func dayOnly(_ date: String) -> String? {
    let day = String(date.prefix(10))
    return day.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) == nil ? nil : day
  }

  /// The Report's list rows for `files`, in their order: each named by its day ("19 December"), with the year on every
  /// row when the days span more than one year, and a letter after the day when that day has more than one session,
  /// a, b and so on in file order; under it the whole blocks its answers finish ("3 of 8 parts"), or "Not readable".
  /// No row holds a file name.
  static func sessionRows(_ files: [SessionFile]) -> [SessionRow] {
    let days = files.map { $0.entry?.day ?? logDate($0.url) }
    let years = Set(days.compactMap { $0.map { String($0.prefix(4)) } })
    var letters: [URL: String] = [:]
    for (_, group) in Dictionary(grouping: files.indices.filter { days[$0] != nil }, by: { days[$0]! })
    where group.count > 1 {
      let ordered = group.map { files[$0].url }.sorted(by: fileOrder)
      for (i, url) in ordered.enumerated() { letters[url] = sessionLetter(i) }
    }
    return files.indices.map { i in
      let file = files[i]
      let named = days[i].map { dayTitle($0, withYear: years.count > 1) } ?? "Undated session"
      let title = letters[file.url].map { "\(named) \($0)" } ?? named
      let detail = file.entry.map { "\($0.blocksDone) of \($0.blocks) \($0.blocks == 1 ? "part" : "parts")" }
      return SessionRow(url: file.url, title: title, detail: detail ?? "Not readable", readable: file.entry != nil)
    }
  }

  /// Whether log `a` was written before log `b` on the same day: by the number in its name, else by its name.
  private static func fileOrder(_ a: URL, _ b: URL) -> Bool {
    switch (sessionOrder(a), sessionOrder(b)) {
    case (let x?, let y?): (x.date, x.n) < (y.date, y.n)
    default: a.lastPathComponent < b.lastPathComponent
    }
  }

  /// The letter of the `index`th session of a day, from 0: a to z, then a number.
  private static func sessionLetter(_ index: Int) -> String {
    let letters = Array("abcdefghijklmnopqrstuvwxyz")
    return index < letters.count ? String(letters[index]) : "\(index + 1)"
  }

  /// A day YYYY-MM-DD as the list names it: "19 December", or "19 December 2026" `withYear`.
  static func dayTitle(_ day: String, withYear: Bool) -> String {
    let read = DateFormatter()
    read.locale = Locale(identifier: "en_US_POSIX")
    read.calendar = Calendar(identifier: .gregorian)
    read.timeZone = TimeZone(identifier: "UTC")
    read.dateFormat = "yyyy-MM-dd"
    guard let date = read.date(from: day) else { return day }
    let write = DateFormatter()
    write.locale = Locale(identifier: "en_GB")
    write.calendar = Calendar(identifier: .gregorian)
    write.timeZone = TimeZone(identifier: "UTC")
    write.dateFormat = withYear ? "d MMMM yyyy" : "d MMMM"
    return write.string(from: date)
  }

  /// The date and number in a log's name, `<YYYY-MM-DD>-<n>.jsonl`; nil for another name.
  static func sessionOrder(_ url: URL) -> (date: String, n: Int)? {
    let name = url.deletingPathExtension().lastPathComponent
    guard url.pathExtension == "jsonl", let dash = name.lastIndex(of: "-"),
      let n = Int(name[name.index(after: dash)...])
    else { return nil }
    let date = String(name[..<dash])
    guard date.count == 10, date.allSatisfy({ $0.isNumber || $0 == "-" }) else { return nil }
    return (date, n)
  }

  /// The newest unfinished log of a session from a seed of `kind` among `logs`, newest first by the date and number
  /// in its name; a log with another name comes last. A log that does not read, a simulated one, one from the other
  /// kind of seed, and one with no answer are passed over, and so is a finished one: a log with as many whole trial
  /// lines as its schedule has trials, which is passed over without a replay. The first that remains is replayed, and
  /// when its trials do not replay it is returned as damaged. Only one unfinished log is ever returned.
  static func newestUnfinishedLog(_ logs: [URL], kind: CutoutKind) -> UnfinishedLog? {
    let ordered = logs.sorted { a, b in
      switch (sessionOrder(a), sessionOrder(b)) {
      case (let x?, let y?): (x.date, x.n) > (y.date, y.n)
      case (.some, nil): true
      case (nil, .some): false
      case (nil, nil): a.lastPathComponent > b.lastPathComponent
      }
    }
    for url in ordered {
      guard let data = FileManager.default.contents(atPath: url.path),
        let read = try? TrialLog.parseWholeLines([UInt8](data))
      else { continue }
      let header = read.log.header
      let logKind: CutoutKind = header.plan.contains { $0.segment.isHole } ? .hole : .notch
      guard !header.simulated, logKind == kind, !read.log.trials.isEmpty else { continue }
      // every trial written: finished, damaged or not, and never carried on, so it is not replayed
      if let total = try? ObserverRun(header: header).totalTrials, read.log.trials.count >= total { continue }
      let run: ObserverRun
      do { run = try ObserverRun(continuing: read.log) } catch {
        return .damaged(url: url, reason: replayReason(error))
      }
      guard run.completed < run.totalTrials else { continue }
      return .unfinished(url: url, run: run)
    }
    return nil
  }

  /// Why a log's trials do not replay, from its line: "line 5: n is 3, the run asks 4".
  static func replayReason(_ error: Error) -> String {
    let text = (error as? NotchedError)?.message ?? "\(error)"
    return text.hasPrefix("trial log ") ? String(text.dropFirst("trial log ".count)) : text
  }

  /// What the Measure card offers from `log`, the newest unfinished one, for a session that would start as `fit`
  /// describes: Carry on when the log fits and no other copy of the app writes to it, else the reason it does not.
  static func carryOn(_ log: UnfinishedLog?, fit: SessionFit) -> CarryOn {
    switch log {
    case nil: return .none
    case .damaged(let url, let reason): return .notOffered(url: url, reason: reason)
    case .unfinished(let url, let run):
      if let problem = fit.problem(with: run.header) { return .notOffered(url: url, reason: problem) }
      if LogWriter.isInUse(url) { return .notOffered(url: url, reason: LogWriter.inUseReason) }
      return .offered(
        url: url, block: run.currentBlock, blocks: run.header.blocks, answers: run.completed, total: run.totalTrials)
    }
  }

  /// The Measure card's line for an unfinished session: where the offered one stopped, or why the newest one cannot
  /// carry on; nil when there is none. It names the session by the day it started, never by its file.
  static func carryOnLine(_ carryOn: CarryOn) -> String? {
    switch carryOn {
    case .none: nil
    case .offered(let url, let block, let blocks, let answers, let total):
      "The session of \(sessionDay(url)) stopped in block \(block) of \(blocks), after \(counted(answers)) of "
        + "\(counted(total)) answers."
    case .notOffered(let url, let reason): "The session of \(sessionDay(url)) cannot continue: \(reason)."
    }
  }

  /// The day the session logged at `url` started, YYYY-MM-DD, or its name when the name holds no day.
  private static func sessionDay(_ url: URL) -> String { logDate(url) ?? sessionName(url) }

  /// The message when the session at `url` could not carry on: why, that its answers are untouched, and one next
  /// step: close the other copy when one writes to it, else start a new session.
  static func carryOnFailedMessage(_ f: WriteFailure) -> String {
    let next =
      f.reason == LogWriter.inUseReason
      ? "Close the other copy of Notched, then continue again." : "Start a new session."
    return
      "Session \(sessionName(f.file)) could not continue: \(f.reason).\n\n"
      + "Its answers are untouched in \(f.file.lastPathComponent). \(next)"
  }

  /// A log's name without its extension: `2026-12-27-1`.
  static func sessionName(_ url: URL) -> String { url.deletingPathExtension().lastPathComponent }

  /// A count with thousands separated by commas: 1,104.
  private static func counted(_ n: Int) -> String {
    let f = NumberFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.numberStyle = .decimal
    f.usesGroupingSeparator = true
    f.groupingSeparator = ","
    return f.string(from: NSNumber(value: n)) ?? "\(n)"
  }

  /// The day a session log's name starts with, YYYY-MM-DD; nil for a name that does not start with one.
  static func logDate(_ url: URL) -> String? {
    let name = url.lastPathComponent
    guard name.count >= 10 else { return nil }
    let day = String(name.prefix(10))
    return day.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) == nil ? nil : day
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

/// A session log as the Report lists it, read by `Storage.readSession`.
struct SessionEntry: Equatable, Sendable {
  var url: URL
  /// The day the session started, YYYY-MM-DD; nil when neither the log's name nor its header holds one.
  var day: String?
  /// The whole blocks its answers finish; a block only started is not counted.
  var blocksDone: Int
  /// The blocks the session has.
  var blocks: Int
  /// The Mac it was measured on, by model identifier.
  var modelIdentifier: String
}

/// A log in the sessions folder and what it reads as; `entry` is nil when it does not read.
struct SessionFile: Equatable, Sendable {
  var url: URL
  var entry: SessionEntry?
}

/// One row of the Report's session list, as `Storage.sessionRows` names it.
struct SessionRow: Equatable, Sendable {
  var url: URL
  /// The day, with the year when the list spans two, and a letter when the day has two sessions: "19 December a".
  var title: String
  /// "3 of 8 parts", or "Not readable".
  var detail: String
  var readable: Bool
}

/// The newest unfinished log of a seed kind, as `Storage.newestUnfinishedLog` finds it.
enum UnfinishedLog: Sendable {
  /// Its trials do not replay: the reason, by line.
  case damaged(url: URL, reason: String)
  /// The run replayed from its whole lines, with trials left.
  case unfinished(url: URL, run: ObserverRun)
}

/// What the Measure card offers besides Start.
enum CarryOn: Equatable {
  /// No unfinished log of the chosen seed kind.
  case none
  /// Carry on the log at `url`, stopped in `block` of `blocks` after `answers` of `total`.
  case offered(url: URL, block: Int, blocks: Int, answers: Int, total: Int)
  /// The newest unfinished log cannot carry on, for `reason`.
  case notOffered(url: URL, reason: String)
}

/// What a session started now would record of the display, the seed and the observer: a log carries on only when its
/// header records the same.
struct SessionFit: Sendable {
  var key: ProfileKey
  var subpixels: SubpixelLayout
  var colourProfile: String
  var start: [Point<PanelPixels>]
  var observer: String

  /// The fit of a session started now by `observer` from `seed` on the display `key`, in the colour profile
  /// `colourProfile`: the stripe layout is assumed, as `AppModel.sessionHeader` records it.
  static func startedNow(key: ProfileKey, colourProfile: String, seed: Profile, observer: String) -> SessionFit {
    SessionFit(key: key, subpixels: .assumed, colourProfile: colourProfile, start: seed.polygon, observer: observer)
  }

  /// Why a log with `header` does not fit, checked in order: the display, the panel, the colour profile, the seed
  /// outline, the observer; nil when it fits. The outline is compared in the log's 48ths of a pixel.
  func problem(with header: SessionHeader) -> String? {
    let k = header.key
    if k.modelIdentifier != key.modelIdentifier || k.displayVendor != key.displayVendor
      || k.displayProduct != key.displayProduct
    {
      return "it was measured on another display, a \(k.modelIdentifier)"
    }
    if k.panelWidth != key.panelWidth || k.panelHeight != key.panelHeight {
      return
        "it was measured on a \(k.panelWidth)×\(k.panelHeight) panel, not this \(key.panelWidth)×\(key.panelHeight) one"
    }
    if !Self.sameLayout(header.subpixels, subpixels) { return "it assumed another subpixel layout" }
    if header.colourProfile != colourProfile {
      return "it was measured under the colour profile \(header.colourProfile), not \(colourProfile)"
    }
    func units(_ points: [Point<PanelPixels>]) -> [[Int]] {
      points.map { [Int(($0.x * 48).rounded()), Int(($0.y * 48).rounded())] }
    }
    if units(header.start) != units(start) { return "the seed has changed since it started" }
    if header.observer != observer {
      return "it is \(header.observer)'s session: type \(header.observer) as the handle to continue it"
    }
    return nil
  }

  /// Whether two layouts are the same as a log records them: its numbers are written to three decimals.
  private static func sameLayout(_ a: SubpixelLayout, _ b: SubpixelLayout) -> Bool {
    let numbers = { (l: SubpixelLayout) in l.weights + [l.apertureWidth, l.apertureHeight] }
    return a.order == b.order && a.verified == b.verified
      && zip(numbers(a), numbers(b)).allSatisfy { abs($0 - $1) < 0.0005 }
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
  /// Replaces every line of the file with `first`, under the lock the sink holds; throws when the lock is gone or the
  /// write fails.
  func restart(with first: [UInt8]) throws(WriteFailure)
}

/// A log file written a whole line at a time. Each line is written and synced to disk before `append` returns; a line
/// that fails is cut off, here or by the next `append`, so the file ends on a whole line and a retried line is written
/// once. The writer holds an exclusive lock on the file (`flock`) until `release` or its end, so a second writer, in
/// this copy of the app or another, is refused; the system drops the lock when the app quits or crashes, so no stale
/// lock is left.
final class LogWriter: LineSink {
  /// Writes a line's bytes to the open file; a test passes one that writes part of them and throws, as a full disk does.
  typealias Write = (FileHandle, Data) throws -> Void

  /// Why a log another writer holds is refused.
  static let inUseReason = "another copy of Notched is writing to it"
  /// How long, in milliseconds, carrying on waits for a lock another copy holds before it is refused: an `isInUse`
  /// check holds its shared lock for an instant, a writer for the whole session.
  static let lockWait = 250

  let url: URL
  /// The length of the file's whole lines.
  private var committed: UInt64
  private let write: Write
  /// The descriptor that holds the lock; -1 once released.
  private var lock: Int32

  /// Creates the file at `url` holding `first`, locked from the moment it exists; never replaces a file already there.
  /// When `first` cannot be written in full the new file is removed, so no part-written log is left to be listed.
  init(url: URL, first: [UInt8], write: @escaping Write = { try $0.write(contentsOf: $1) }) throws(WriteFailure) {
    self.url = url
    self.write = write
    do {
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    } catch {
      throw WriteFailure(file: url, error: error)
    }
    // created and locked in one call, so no other writer can take the file between the two
    let fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_EXLOCK | O_NONBLOCK | O_CLOEXEC, 0o644)
    // a file already there is not this writer's, so it is left as it was
    guard fd >= 0 else { throw Self.failure(url, errno: errno) }
    lock = fd
    do {
      let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
      try write(handle, Data(first))
      try handle.synchronize()
    } catch {
      close(fd)
      lock = -1
      try? FileManager.default.removeItem(at: url)
      throw WriteFailure(file: url, error: error)
    }
    committed = UInt64(first.count)
  }

  /// Takes the lock on the existing log at `url`, to carry it on; refused with `inUseReason` while another writer
  /// holds it. A lock that is let go within a quarter of a second, as another copy's `isInUse` check lets go of its
  /// own, is waited for. Nothing is written until `cut(to:)` or `append`.
  init(continuing url: URL, write: @escaping Write = { try $0.write(contentsOf: $1) }) throws(WriteFailure) {
    self.url = url
    self.write = write
    var fd = open(url.path, O_RDWR | O_EXLOCK | O_NONBLOCK | O_CLOEXEC)
    var waited = 0
    while fd < 0, errno == EWOULDBLOCK, waited < Self.lockWait {
      usleep(10_000)
      waited += 10
      fd = open(url.path, O_RDWR | O_EXLOCK | O_NONBLOCK | O_CLOEXEC)
    }
    guard fd >= 0 else { throw Self.failure(url, errno: errno) }
    var info = stat()
    guard fstat(fd, &info) == 0 else {
      let failure = Self.failure(url, errno: errno)
      close(fd)
      throw failure
    }
    lock = fd
    committed = UInt64(info.st_size)
  }

  deinit { release() }

  /// Lets go of the lock, so another writer can take the file; lines can still be appended. Once is enough.
  func release() {
    guard lock >= 0 else { return }
    close(lock)
    lock = -1
  }

  /// Whether another writer holds the lock on the log at `url`.
  static func isInUse(_ url: URL) -> Bool {
    // a shared lock conflicts only with a writer's exclusive one, so two checks never refuse each other
    let fd = open(url.path, O_RDONLY | O_SHLOCK | O_NONBLOCK | O_CLOEXEC)
    if fd >= 0 {
      close(fd)
      return false
    }
    return errno == EWOULDBLOCK
  }

  /// Cuts the file to its first `length` bytes, its whole lines, and syncs it, so the next line follows them.
  func cut(to length: Int) throws(WriteFailure) {
    guard ftruncate(lock, off_t(length)) == 0, fsync(lock) == 0 else { throw Self.failure(url, errno: errno) }
    committed = UInt64(length)
  }

  /// Cuts the file to nothing and writes `first` as its only line, through the descriptor that holds the lock; once the
  /// lock is released, the cut fails and nothing changes.
  func restart(with first: [UInt8]) throws(WriteFailure) {
    try cut(to: 0)
    try append(first)
  }

  /// The failure an `open` or another call on `url` gave as `errno`: another writer's lock as `inUseReason`.
  private static func failure(_ url: URL, errno code: Int32) -> WriteFailure {
    if code == EWOULDBLOCK { return WriteFailure(file: url, reason: inUseReason) }
    return WriteFailure(file: url, reason: String(cString: strerror(code)), fileExisted: code == EEXIST)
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
