// Selecting in the Report: each selection's reduction is kept under that selection while the window is open, shown
// with no press when it is selected again, and a reduction never lands on another selection's card (146.5, 146.6).
import Foundation
import NotchedCore
import Testing

@testable import NotchedMeasure

/// A reducer the test answers: each call waits until the test answers it, by the logs it was given.
private final class HeldReducer: @unchecked Sendable {
  private let lock = NSLock()
  private var waiting: [[URL]: CheckedContinuation<SelectionReduction.Outcome, Never>] = [:]
  private var asked: [[URL]] = []

  /// The logs of each call so far, in order.
  var calls: [[URL]] { lock.withLock { asked } }

  func reduce(_ urls: [URL]) async -> SelectionReduction.Outcome {
    await withCheckedContinuation { c in
      lock.withLock {
        asked.append(urls)
        waiting[urls] = c
      }
    }
  }

  /// Answers the call for `urls` with `outcome`; false when no call for them waits.
  @discardableResult
  func answer(_ urls: [URL], _ outcome: SelectionReduction.Outcome) -> Bool {
    guard let c = lock.withLock({ waiting.removeValue(forKey: urls) }) else { return false }
    c.resume(returning: outcome)
    return true
  }
}

/// Counts the calls of a reducer that answers at once.
private final class Calls: @unchecked Sendable {
  private let lock = NSLock()
  private var asked: [[URL]] = []
  var all: [[URL]] { lock.withLock { asked } }
  func add(_ urls: [URL]) { lock.withLock { asked.append(urls) } }
}

@MainActor
struct ReportSelectionTests {
  /// What a log the fake reducer reduces holds; any other content does not reduce.
  private static let good = Array("reduces\n".utf8)
  private static let bad = Array("not a trial log\n".utf8)

  /// Two logs on 19 and 18 December in a new folder, listed by a model that reduces with `reduce`.
  private func model(
    _ contents: [UInt8] = good, reduce: @escaping @Sendable ([URL]) async -> SelectionReduction.Outcome
  ) throws -> (model: AppModel, newer: URL, older: URL, dir: URL) {
    let model = try withTemporaryStorageRoot { AppModel(notifications: NotificationCenter()) }
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("measure-select-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let newer = dir.appendingPathComponent("2026-12-19-1.jsonl")
    let older = dir.appendingPathComponent("2026-12-18-1.jsonl")
    for url in [newer, older] { try Data(contents).write(to: url) }
    model.reduceLogs = reduce
    model.logs = [newer, older]
    return (model, newer, older, dir)
  }

  /// A reducer that answers at once: the quick report for logs that all hold `good`, else why not; each call counted.
  private static func immediate(_ calls: Calls) throws -> @Sendable ([URL]) async -> SelectionReduction.Outcome {
    let report = try ReportFixture.quick.get()
    let good = Data(good)
    return { urls in
      calls.add(urls)
      let readable = urls.allSatisfy { FileManager.default.contents(atPath: $0.path) == good }
      return readable ? .reduced(report, layouts: [.assumed]) : .failed("line 1: bad trial line")
    }
  }

  /// Waits, in turns of the main actor, until no reduction runs.
  private func settled(_ model: AppModel) async {
    _ = await MainActorTurns.spend(MainActorTurns.budget) {
      MainActor.assumeIsolated { model.reducingSelection == nil }
    }
    #expect(model.reducingSelection == nil, "the reduction ended")
  }

  /// Waits, in turns of the main actor, until `held` has been called `count` times.
  private func called(_ held: HeldReducer, _ count: Int) async {
    _ = await MainActorTurns.spend(MainActorTurns.budget) { held.calls.count >= count }
    #expect(held.calls.count == count)
  }

  @Test func aSelectionReducedBeforeShowsItsReportWithNoPress() async throws {
    let calls = Calls()
    let (model, newer, older, dir) = try model(reduce: try Self.immediate(calls))
    defer { try? FileManager.default.removeItem(at: dir) }
    model.selected = [newer]
    model.reduceSelected()
    await settled(model)
    #expect(model.report != nil)

    model.selected = [older]
    #expect(model.report == nil && model.selectedReduction == nil, "the other session is not reduced")
    model.selected = [newer]
    #expect(model.report != nil, "the report shows again with no press")
    #expect(calls.all == [[newer]], "nothing was reduced again")
  }

  @Test func aSelectionNotReducedShowsReduce() async throws {
    let calls = Calls()
    let (model, newer, _, dir) = try model(reduce: try Self.immediate(calls))
    defer { try? FileManager.default.removeItem(at: dir) }
    model.selected = [newer]
    #expect(model.selectedReduction == nil && model.report == nil && model.reductionFailure == nil)
    #expect(model.reducingSelection == nil && model.reduceBlocked == nil, "Reduce can act")
    #expect(calls.all.isEmpty, "selecting reduces nothing")
  }

  @Test func twoReducedTogetherLeaveEachAloneUnreduced() async throws {
    let calls = Calls()
    let (model, newer, older, dir) = try model(reduce: try Self.immediate(calls))
    defer { try? FileManager.default.removeItem(at: dir) }
    model.selected = [newer, older]
    model.reduceSelected()
    await settled(model)
    #expect(calls.all == [[older, newer]], "reduced together, by name")
    #expect(model.report != nil)
    model.selected = [newer]
    #expect(model.selectedReduction == nil, "19 December alone shows Reduce")
    model.selected = [older]
    #expect(model.selectedReduction == nil, "18 December alone shows Reduce")
    model.selected = [older, newer]
    #expect(model.report != nil, "the two together show their report again")
  }

  @Test func aReductionForAnEarlierSelectionIsNotShown() async throws {
    let held = HeldReducer()
    let (model, newer, older, dir) = try model(reduce: { await held.reduce($0) })
    defer { try? FileManager.default.removeItem(at: dir) }
    let report = try ReportFixture.quick.get()
    model.selected = [newer]
    model.reduceSelected()
    await called(held, 1)
    #expect(model.reducingSelected)

    model.selected = [older]
    #expect(!model.reducingSelected && model.reducingSelection == [newer])
    #expect(model.reduceBlocked == "Another reduction is under way.")
    model.reduceSelected()
    #expect(held.calls.count == 1, "a second reduction does not start while one runs")

    #expect(held.answer([newer], .reduced(report, layouts: [.assumed])))
    await settled(model)
    #expect(model.selected == [older])
    #expect(model.report == nil && model.selectedReduction == nil, "19 December's report is not on 18 December's card")
    #expect(model.reduceBlocked == nil, "Reduce can act again")
    model.selected = [newer]
    #expect(model.report != nil, "the report is kept under its own selection")
  }

  @Test func aLogThatCannotBeReducedSaysWhyOnTheCard() async throws {
    let calls = Calls()
    let (model, newer, _, dir) = try model(Self.bad, reduce: try Self.immediate(calls))
    defer { try? FileManager.default.removeItem(at: dir) }
    model.selected = [newer]
    model.reduceSelected()
    await settled(model)
    #expect(model.report == nil)
    #expect(model.reductionFailureLine == "19 December could not be reduced: line 1: bad trial line.")
    #expect(model.message == nil, "no alert opens")
    #expect(model.reducingSelection == nil && model.reduceBlocked == nil, "Reduce is on again")
    let card = ReportCardState(model: model)
    #expect(card.face == .notReducible)
    #expect(card.buttons.first { $0.action == .exportLogs }?.works == true, "Export logs is on")
    #expect(card.buttons.first { $0.action == .reduce }?.works == true, "Reduce is on again")

    try Data(Self.good).write(to: newer)
    model.reduceSelected()
    await settled(model)
    #expect(model.report != nil && model.reductionFailure == nil, "a second press after the repair shows the report")
    #expect(calls.all.count == 2)
  }

  /// A kept reduction whose log changes since it was read is dropped when the logs are listed again, or the selection
  /// changes, so a changed log never shows an older report.
  @Test func aChangedLogDropsItsKeptReduction() async throws {
    let calls = Calls()
    let (model, newer, older, dir) = try model(reduce: try Self.immediate(calls))
    defer { try? FileManager.default.removeItem(at: dir) }
    model.selected = [newer]
    model.reduceSelected()
    await settled(model)
    #expect(model.report != nil)
    try Data(Self.good + Self.good).write(to: newer)
    model.selected = [older]
    model.selected = [newer]
    #expect(model.selectedReduction == nil, "the changed log shows Reduce")
  }

  /// The real reducer: a log that does not parse says why, by the log's words, and no alert opens.
  @Test func theRealReducerSaysWhyALogDoesNotReduce() async throws {
    let model = try withTemporaryStorageRoot { AppModel(notifications: NotificationCenter()) }
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("measure-select-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let log = dir.appendingPathComponent("2026-12-17-1.jsonl")
    try Data(Self.bad).write(to: log)
    model.logs = [log]
    model.selected = [log]
    model.reduceSelected()
    await settled(model)
    let line = try #require(model.reductionFailureLine)
    #expect(line.hasPrefix("17 December could not be reduced: "), "\(line)")
    #expect(model.message == nil)
  }
}
