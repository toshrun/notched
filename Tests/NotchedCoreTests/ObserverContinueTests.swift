// Continuing an observer session from its trial log: the continued log is the uninterrupted one, a line cut short is
// dropped, a trial the run would not ask is refused by field and line, and alignment is asked for again.
import Foundation
@_spi(Testing) import NotchedCore
import Testing

@Suite(.serialized) struct ObserverContinueTests {
  /// A short session: two trials a point and two a calibration point.
  static func smallHeader(seed: UInt64 = 1) throws -> SessionHeader {
    var h = try ObserverRig.header(seed: seed)
    h.trialsPerPoint = 2
    h.calibrationTrials = 2
    return h
  }

  static func session(_ header: SessionHeader, observerSeed: UInt64 = 1) throws -> ObserverRun {
    var o = ObserverRig.observer(seed: observerSeed)
    return try simulateSession(header: header, observer: &o)
  }

  /// The run's log cut after `k` trials, on a line boundary.
  static func cut(_ run: ObserverRun, after k: Int) throws -> [UInt8] {
    try run.headerLine() + run.records.prefix(k).flatMap { try run.line(for: $0) }
  }

  /// Answers the rest of `run` as `records` answer it, confirming alignment whenever the run asks for it.
  static func finish(_ run: inout ObserverRun, as records: [TrialRecord]) {
    while run.completed < run.totalTrials {
      if run.needsAlignment { run.confirmAlignment() }
      guard run.next() != nil else { return }
      let r = records[run.completed]
      run.record(r.answer, milliseconds: r.milliseconds)
    }
  }

  /// The log with trial line `line` (from 1, the header is line 1) changed by `edit`.
  static func editing(_ bytes: [UInt8], line: Int, _ edit: (inout [String: JSONValue]) -> Void) throws -> [UInt8] {
    var lines = bytes.split(separator: 0x0a).map(Array.init)
    guard case .object(var o) = try JSONValue.parse(lines[line - 1]) else { throw NotchedError(.file, "not a line") }
    edit(&o)
    lines[line - 1] = try JSONValue.object(o).canonicalCompact()
    return lines.flatMap { $0 + [0x0a] }
  }

  @Test func continuedLogIsTheUninterruptedLog() throws {
    let full = try Self.session(try Self.smallHeader())
    let whole = try full.logBytes()
    let firstBlock = full.records.filter { $0.block == 1 }.count
    #expect(firstBlock > 1 && firstBlock < full.totalTrials)
    for k in [0, 1, firstBlock, full.totalTrials - 1] {
      let prefix = try TrialLog.parseWholeLines(try Self.cut(full, after: k))
      var run = try ObserverRun(continuing: prefix.log)
      #expect(run.completed == k)
      Self.finish(&run, as: full.records)
      #expect(try run.logBytes() == whole, "cut after \(k)")
    }
  }

  @Test func cutLineIsDroppedAndReported() throws {
    let full = try Self.session(try Self.smallHeader())
    let kept = try Self.cut(full, after: 5)
    let sixth = try full.line(for: full.records[5])
    for tail in [Array(sixth.prefix(sixth.count / 2)), Array(sixth.dropLast())] {
      let prefix = try TrialLog.parseWholeLines(kept + tail)
      #expect(prefix.droppedLine)
      #expect(prefix.byteCount == kept.count)
      #expect(prefix.log.trials == Array(full.records.prefix(5)))
      #expect(prefix.log.digest == SHA256.hash(kept).prefixed)
      #expect(try ObserverRun(continuing: prefix.log).completed == 5)
    }
    let whole = try TrialLog.parseWholeLines(kept)
    #expect(!whole.droppedLine && whole.byteCount == kept.count && whole.log.trials.count == 5)
    let header = try full.headerLine()
    #expect(throws: NotchedError(.file, "trial log: the header line is cut short")) {
      _ = try TrialLog.parseWholeLines(Array(header.dropLast(10)))
    }
  }

  @Test func mismatchIsRefusedByNameAndLine() throws {
    let full = try Self.session(try Self.smallHeader())
    let bytes = try full.logBytes()
    // trial 6 is file line 7
    let r = full.records[5]
    let other = try #require(full.header.plan.first { $0.id != r.point && $0.task.isVernier })
    let x = try #require(try JSONValue.parse(try full.line(for: r).dropLast())["x"]?.intValue)
    let cases: [(edit: (inout [String: JSONValue]) -> Void, message: String)] = [
      ({ $0["n"] = .integer(9) }, "trial log line 7: n is 9, the run asks 6"),
      ({ $0["block"] = .integer(r.block + 1) }, "trial log line 7: block is \(r.block + 1), the run asks \(r.block)"),
      ({ $0["point"] = .string(other.id) }, "trial log line 7: point is \"\(other.id)\", the run asks \"\(r.point)\""),
      ({ $0["x"] = .integer(x + 1) }, "trial log line 7: x is \(x + 1), the run asks \(x)"),
    ]
    for c in cases {
      let edited = try Self.editing(bytes, line: 7, c.edit)
      #expect(throws: NotchedError(.file, c.message)) { _ = try ObserverRun(continuing: try TrialLog.parse(edited)) }
    }
    // two wrong fields on one line: the one checked first (n, block, point, x) is named
    let pairs: [(edit: (inout [String: JSONValue]) -> Void, message: String)] = [
      (
        {
          $0["n"] = .integer(9)
          $0["x"] = .integer(x + 1)
        }, "trial log line 7: n is 9, the run asks 6"
      ),
      (
        {
          $0["n"] = .integer(9)
          $0["block"] = .integer(r.block + 1)
        }, "trial log line 7: n is 9, the run asks 6"
      ),
      (
        {
          $0["block"] = .integer(r.block + 1)
          $0["point"] = .string(other.id)
        },
        "trial log line 7: block is \(r.block + 1), the run asks \(r.block)"
      ),
      (
        {
          $0["point"] = .string(other.id)
          $0["x"] = .integer(x + 1)
        },
        "trial log line 7: point is \"\(other.id)\", the run asks \"\(r.point)\""
      ),
    ]
    for c in pairs {
      let edited = try Self.editing(bytes, line: 7, c.edit)
      #expect(throws: NotchedError(.file, c.message)) { _ = try ObserverRun(continuing: try TrialLog.parse(edited)) }
    }
    let extra = bytes + (try full.line(for: full.records[full.totalTrials - 1]))
    #expect(
      throws: NotchedError(
        .file, "trial log line \(full.totalTrials + 2): a trial after the session's last (\(full.totalTrials))")
    ) { _ = try ObserverRun(continuing: try TrialLog.parse(extra)) }
    // a damaged line before the last is refused with its line, not taken for the cut
    var lines = bytes.split(separator: 0x0a).map(Array.init)
    lines[6] = Array(lines[6].prefix(10))
    #expect(throws: NotchedError(.file, "trial log line 7: bad trial line")) {
      _ = try TrialLog.parseWholeLines(lines.flatMap { $0 + [0x0a] })
    }
    // a point the plan does not hold is refused by name
    let unknown = try Self.editing(bytes, line: 7) { $0["point"] = .string("V-nowhere-1") }
    #expect(throws: NotchedError(.file, "trial log line 7: point \"V-nowhere-1\" is not in the plan")) {
      _ = try TrialLog.parse(unknown)
    }
  }

  @Test func blankLinesCountInLineNumbers() throws {
    let full = try Self.session(try Self.smallHeader())
    let bytes = try full.logBytes()
    /// `bytes` with a blank line after the header: trial 6 moves from file line 7 to 8.
    func blankAfterHeader(_ b: [UInt8]) -> [UInt8] {
      var lines = b.split(separator: 0x0a).map(Array.init)
      lines.insert([], at: 1)
      return lines.flatMap { $0 + [0x0a] }
    }
    #expect(try TrialLog.parse(blankAfterHeader(bytes)).trials == full.records)
    let mismatched = blankAfterHeader(try Self.editing(bytes, line: 7) { $0["n"] = .integer(9) })
    #expect(throws: NotchedError(.file, "trial log line 8: n is 9, the run asks 6")) {
      _ = try ObserverRun(continuing: try TrialLog.parse(mismatched))
    }
    var lines = bytes.split(separator: 0x0a).map(Array.init)
    lines[6] = Array(lines[6].prefix(10))
    #expect(throws: NotchedError(.file, "trial log line 8: bad trial line")) {
      _ = try TrialLog.parseWholeLines(blankAfterHeader(lines.flatMap { $0 + [0x0a] }))
    }
  }

  @Test func logWithNoHeaderIsRefused() throws {
    // nothing, or only newlines, is an empty log; a header cut short after a blank line is still a cut header
    for bytes: [UInt8] in [[], [0x0a], [0x0a, 0x0a]] {
      #expect(throws: NotchedError(.file, "trial log: empty"), "\(bytes)") {
        _ = try TrialLog.parseWholeLines(bytes)
      }
    }
    let header = try Self.session(try Self.smallHeader()).headerLine()
    #expect(throws: NotchedError(.file, "trial log: the header line is cut short")) {
      _ = try TrialLog.parseWholeLines([0x0a] + header.dropLast(10))
    }
  }

  /// A format 1 log (lengths in sixteenths, no subpixel layout) replays and carries on, its geometry read in
  /// sixteenths.
  @Test func formatOneLogIsContinued() throws {
    let bytes = try ObserverSessionTests.logWithoutLayout(seed: 1, format: "notchatlas-observer-log/1")
    let log = try TrialLog.parse(bytes)
    let replayed = try ObserverRun(continuing: log)
    #expect(replayed.completed == log.trials.count && replayed.completed == replayed.totalTrials)
    #expect(replayed.records == log.trials)
    // the evenly lit pixel, read from the apertures: the run's header holds the weights to three decimals, as logged
    let layout = replayed.header.subpixels
    #expect(
      layout.apertureWidth == 1 && layout.apertureHeight == 1 && layout.weights.allSatisfy { abs($0 - 1.0 / 3) < 1e-3 })
    let lines = bytes.split(separator: 0x0a).map(Array.init)
    let plan = try #require(try JSONValue.parse(lines[0])["plan"]?.arrayValue)
    let points = try plan.map { p in try #require(p["point"]?.arrayValue).map { Double($0.intValue ?? -1) / 16 } }
    #expect(replayed.header.plan.map { [$0.point.x, $0.point.y] } == points)
    let k = log.trials.count / 2
    let cut = try TrialLog.parseWholeLines(lines.prefix(1 + k).flatMap { $0 + [0x0a] })
    var run = try ObserverRun(continuing: cut.log)
    #expect(run.completed == k)
    Self.finish(&run, as: log.trials)
    #expect(run.records == log.trials)
  }

  @Test func finishedLogHasNothingLeft() throws {
    let full = try Self.session(try Self.smallHeader())
    var run = try ObserverRun(continuing: try TrialLog.parseWholeLines(try full.logBytes()).log)
    #expect(run.completed == run.totalTrials && run.totalTrials == full.totalTrials)
    #expect(!run.needsAlignment)
    #expect(run.next() == nil)
    #expect(try run.logBytes() == full.logBytes())
  }

  @Test func alignmentIsAskedAgain() throws {
    let full = try Self.session(try Self.smallHeader())
    let firstBlock = full.records.filter { $0.block == 1 }.count
    var run = try ObserverRun(continuing: try TrialLog.parse(try Self.cut(full, after: firstBlock / 2)))
    #expect(run.currentBlock == 1)
    #expect(!run.records.isEmpty && run.records.allSatisfy(\.aligned))
    #expect(run.needsAlignment)
    _ = run.next()
    run.record(.positive, milliseconds: 1000)
    #expect(run.records.last?.aligned == false)
    #expect(run.needsAlignment)
    run.confirmAlignment()
    #expect(!run.needsAlignment)
    _ = run.next()
    run.record(.positive, milliseconds: 1000)
    #expect(run.records.last?.aligned == true)
  }

  @Test func reduceGivesTheSameProfile() throws {
    let full = try Self.session(try ObserverRig.header(seed: 10), observerSeed: 11)
    var run = try ObserverRun(continuing: try TrialLog.parse(try Self.cut(full, after: 1500)))
    Self.finish(&run, as: full.records)
    let a = try #require(try reduceObserverLogs([try TrialLog.parse(try full.logBytes())]).profile)
    let b = try #require(try reduceObserverLogs([try TrialLog.parse(try run.logBytes())]).profile)
    #expect(a.id == b.id && a.digest == b.digest)
    #expect(try a.fileBytes() == b.fileBytes())
  }
}
