// What the Results screen shows: the files saved for this Mac's built-in display, each with one line on what it is good
// for, and the files Start over removes. A value made from what was read; reading is `ResultsState.read`, at the edge.
import Foundation
import NotchFit
import NotchFitCore
import NotchedCore

/// One saved file, or one that could not be read.
struct ResultRow: Equatable, Sendable {
  enum Kind: Equatable, Sendable, CaseIterable {
    case seed, holeFit, measured, check

    var title: String {
      switch self {
      case .seed: "Seed"
      case .holeFit: "Hole fit"
      case .measured: "Measured profile"
      case .check: "Visual check"
      }
    }

    /// What a readable file of this kind is good for, in one line.
    var goodFor: String {
      switch self {
      case .seed:
        "Answers for this Mac before a published hand fit, and the start of a Measure session."
      case .holeFit: "Starts a Measure session on a display with a hole, and never stands as the outline."
      case .measured: "What Measure exported. It goes to review with notched contribute."
      case .check: "Records how the outline sat on this screen. It never changes the profile it checks."
      }
    }
  }

  /// What a file of `kind` that cannot be read is good for, and what Start over does with it.
  static func unreadableGoodFor(_ kind: Kind) -> String {
    kind == .measured
      ? "Nothing until it reads again. Start over keeps it."
      : "Nothing until it reads again. Start over removes it."
  }

  let kind: Kind
  let file: URL
  /// The state word on the row's chip.
  let state: String
  /// YYYY-MM-DD, as the row's meta; nil when the file says none.
  var date: String? = nil
  /// Why the file cannot be read; nil for a file that was.
  var unreadable: String? = nil

  var goodFor: String { unreadable == nil ? kind.goodFor : Self.unreadableGoodFor(kind) }
}

/// What a key does on the Results screen.
enum ResultsKeyAction: Equatable, Sendable {
  /// Back to the home screen, read again.
  case home
  /// The files, selected in Finder.
  case reveal
  /// Start over: asks first, then removes what the card lists.
  case startOver
  /// Keeps every file, after Start over asked.
  case keep
}

struct ResultsState: Equatable, Sendable {
  /// This Mac's name, as the home screen shows it.
  var name: String
  /// The display the files are for.
  var key: ProfileKey
  var rows: [ResultRow]
  /// The files Start over removes: this display's seed, hole file, the copies kept beside them, the probe's answers,
  /// and its check records. Never a published profile, a measured profile, or a session log.
  var removal: [URL]
  /// Start over asked and waits for its answer.
  var asking = false
  /// What a removal that failed says, in one line; nil when none did.
  var notice: String? = nil

  /// Every file a row names: what Reveal in Finder selects.
  var files: [URL] { rows.map(\.file) }
  var canStartOver: Bool { !removal.isEmpty }

  /// The most rows the card draws; more would push its buttons past the bottom of a small screen.
  static let maxRows = 5
  /// The rows the card draws: the first `maxRows`, which keep the order seed, hole fit, measured profile, checks.
  var shownRows: [ResultRow] { Array(rows.prefix(Self.maxRows)) }
  /// The rows the card does not draw; Reveal in Finder still selects them.
  var hiddenCount: Int { max(0, rows.count - Self.maxRows) }

  /// What the card says Start over keeps, one line each.
  static let kept = [
    "Profiles published with Notched.",
    "A measured profile.",
    "Measure's session logs: they are the evidence a profile stands on.",
  ]

  /// The lines the Start over card lists as removed: each file's name.
  var removedNames: [String] { removal.map(\.lastPathComponent) }

  /// This state asking, or not.
  func asking(_ asks: Bool) -> ResultsState {
    var copy = self
    copy.asking = asks
    return copy
  }

  /// The first part of every file name saved for `key`: `<model>-<width>x<height>`.
  static func prefix(of key: ProfileKey) -> String {
    let name = seedFileName(key)
    return String(name.dropLast(".json".count))
  }

  /// The probe's answers for a display, as Measure keeps them beside the seeds.
  static func probeRecordURL(_ key: ProfileKey, in seeds: URL) -> URL {
    seeds.appendingPathComponent("\(prefix(of: key)).probe.json")
  }

  /// The folder of measured profiles for the seeds folder `seeds`: `measured`, beside it. A profile above a seed in the
  /// seeds folder itself would be skipped, and named, by every `notched` command.
  static func measuredFolder(beside seeds: URL) -> URL {
    seeds.deletingLastPathComponent().appendingPathComponent("measured", isDirectory: true)
  }

  /// The folder of check records for the seeds folder `seeds`: `checks`, beside it, as `VisualCheckFolder` places it.
  static func checksFolder(beside seeds: URL) -> URL {
    seeds.deletingLastPathComponent().appendingPathComponent("checks", isDirectory: true)
  }

  /// The files saved for the display `key`, read from the seeds folder `seeds` and the measured and checks folders beside it. A file
  /// that cannot be read is a row of its own, with why.
  static func read(name: String, key: ProfileKey, seeds: URL) -> ResultsState {
    let fm = FileManager.default
    let prefix = prefix(of: key)
    let seedFile = seedURL(key, in: seeds)
    let holeFile = holeSeedURL(key, in: seeds)
    var rows: [ResultRow] = []
    var removal: [URL] = []

    func resultRow(_ kind: ResultRow.Kind, _ url: URL, _ profile: Profile, _ state: String) -> ResultRow {
      ResultRow(kind: kind, file: url, state: state, date: profile.measurements.map(\.date).max())
    }

    for (kind, url) in [(ResultRow.Kind.seed, seedFile), (.holeFit, holeFile)] where fm.fileExists(atPath: url.path) {
      do {
        rows.append(resultRow(kind, url, try loadProfile(atPath: url.path), kind == .seed ? "seed" : "hole fit"))
      } catch {
        rows.append(unreadableRow(kind, at: url, error))
      }
      removal.append(url)
      let previous = previousURL(of: url)
      if fm.fileExists(atPath: previous.path) { removal.append(previous) }
    }
    let probe = probeRecordURL(key, in: seeds)
    if fm.fileExists(atPath: probe.path) { removal.append(probe) }

    // Measure's export, saved in the measured folder beside the seeds: a valid profile of this display above a seed
    let measured = measuredFolder(beside: seeds)
    for name in sortedNames(in: measured) where name.hasSuffix(".json") {
      let url = measured.appendingPathComponent(name)
      do {
        let profile = try loadProfile(atPath: url.path)
        // a profile of another display, or one that is no more than a seed, is not a result of this one
        if profile.key == key && profile.status > .seed {
          rows.append(resultRow(.measured, url, profile, profile.status.rawValue))
        }
      } catch {
        // Measure names an export `<display>-<kind>-<date>.json`: only a name that starts as this display's is its row
        if name.hasPrefix(prefix + "-") || name.hasPrefix(prefix + ".") {
          rows.append(unreadableRow(.measured, at: url, error))
        }
      }
    }

    let checks = checksFolder(beside: seeds)
    for name in sortedNames(in: checks) where name.hasSuffix(".check.json") {
      let url = checks.appendingPathComponent(name)
      guard let bytes = fm.contents(atPath: url.path) else {
        if name.hasPrefix(prefix + "-") {
          rows.append(unreadableRow(.check, at: url, NotchedError(.file, "cannot read \(name)")))
          removal.append(url)
        }
        continue
      }
      let report = validateVisualCheck(bytes: [UInt8](bytes))
      if let record = report.record, report.ok {
        guard record.display == key else { continue }
        rows.append(ResultRow(kind: .check, file: url, state: checkState(record), date: record.date))
        removal.append(url)
      } else if name.hasPrefix(prefix + "-") {
        let why = report.problems.first ?? "not a visual check"
        rows.append(unreadableRow(.check, at: url, NotchedError(.file, why)))
        removal.append(url)
      }
    }
    return ResultsState(name: name, key: key, rows: rows, removal: removal)
  }

  private static func unreadableRow(_ kind: ResultRow.Kind, at url: URL, _ error: Error) -> ResultRow {
    let text = (error as? NotchedError)?.message ?? "\(error)"
    let first = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
    return ResultRow(kind: kind, file: url, state: "unreadable", unreadable: first)
  }

  /// The chip of a check record: how many of the segments it marked fit.
  static func checkState(_ record: VisualCheck) -> String {
    let marked = record.segments.filter { $0.result != .notChecked }
    guard !marked.isEmpty else { return "not checked" }
    return "\(marked.filter { $0.result == .fits }.count) of \(marked.count) fit"
  }

  private static func sortedNames(in folder: URL) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
  }

  /// Removes `urls`; the failures, each one line naming the file and why, empty when every one went.
  static func remove(_ urls: [URL]) -> [String] {
    urls.compactMap { url in
      do {
        try FileManager.default.removeItem(at: url)
        return nil
      } catch {
        return "\(url.lastPathComponent): \((error as NSError).localizedDescription)"
      }
    }
  }
}

extension ResultsState {
  /// The words on the buttons.
  static let homeTitle = "Home"
  static let revealTitle = "Reveal in Finder"
  static let startOverTitle = "Start over"
  static let removeTitle = "Remove"
  static let keepTitle = "Keep"

  /// The card's buttons, left to right, each with its key as the page's table gives it, the filled one Return's: Home
  /// (filled with no file), Start over (R) where there is something to remove, and Reveal in Finder (F, filled) where
  /// there is a file; while Start over asks, Remove (S) and Keep (filled). The view draws these and the keyboard reads
  /// them (`resultsKeyAction`).
  var buttons: [CardButton<ResultsKeyAction>] {
    if asking {
      return [
        CardButton(Self.removeTitle, key: "S", action: .startOver),
        CardButton(Self.keepTitle, key: nil, primary: true, action: .keep),
      ]
    }
    var out = [CardButton(Self.homeTitle, key: "esc", primary: rows.isEmpty, action: ResultsKeyAction.home)]
    if canStartOver { out.append(CardButton(Self.startOverTitle, key: "R", action: .startOver)) }
    if !rows.isEmpty { out.append(CardButton(Self.revealTitle, key: "F", primary: true, action: .reveal)) }
    return out
  }
}

/// The action of the key with `characters` (`keyCode` for Return and Esc) on a Results screen in `state`, as its
/// buttons (`ResultsState.buttons`) give it: Esc goes home, or keeps the files when Start over asked; Return presses the
/// filled button; F reveals the files and R starts over where there is something to do, and S removes the files once
/// Start over asked. A key held down does nothing.
func resultsKeyAction(
  keyCode: UInt16, characters: String?, isRepeat: Bool = false, state: ResultsState
) -> ResultsKeyAction? {
  if isRepeat { return nil }
  switch keyCode {
  case 53: return state.asking ? .keep : .home
  case 36, 76: return CardButton.action(of: state.buttons, isReturn: true, characters: nil)
  default: return CardButton.action(of: state.buttons, isReturn: false, characters: characters)
  }
}
