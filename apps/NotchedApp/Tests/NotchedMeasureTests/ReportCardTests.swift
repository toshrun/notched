// The Report's card as the drawings draw it (146.8, 146.11): its chip, its lines, and its buttons with their keys,
// read from `ReportCardState`, which the view draws and the keyboard reads.
import AppKit
import Foundation
import NotchFit
import NotchedCore
import NotchedMac
import SwiftUI
import Testing

@testable import NotchedMeasure

@MainActor
@Suite(.serialized) struct ReportCardTests {
  /// A model with ReportFixture's session listed and selected, reduced to `report` when given.
  private func model(_ report: ObserverReport? = nil) throws -> AppModel {
    let model = try withTemporaryStorageRoot { AppModel(notifications: NotificationCenter()) }
    ReportFixture.show(report, in: model)
    return model
  }

  /// The quick report, reduced off the main actor: its first read takes a while in a debug build.
  private func quick() async throws -> ObserverReport {
    try await Task.detached { try ReportFixture.quick.get() }.value
  }

  /// The chip by the title, each from its own report: Measured in green when every check passed and nothing holds the
  /// status, Held in grey when a cap holds it, "2 failed" in red over a cap when two checks failed, and Reducing while
  /// the selection is reduced; the chip never repeats the title.
  @Test func theChipIsMeasuredHeldFailedOrReducing() async throws {
    let measured = ReportDigestTests.digest(status: .measured, caps: [])
    #expect(ReportCardState.chip(measured) == MeasureChip(text: "Measured", icon: .tick, tint: .passed))
    #expect(
      ReportCardState.lines(measured) == [ReportLine(chip: MeasureChip(text: "9 checks", icon: .tick, tint: .passed))])

    let held = ReportDigestTests.digest()
    #expect(ReportCardState.chip(held) == MeasureChip(text: "Held", icon: .ring, tint: .unselected))
    #expect(ReportCardState.lines(held).map(\.chip.text) == ["Held", "Pass"], "the checks that passed are one line")

    let failed = ReportDigestTests.digest(checks: ReportDigestTests.checks(failing: ["range", "monotonic"]))
    #expect(ReportCardState.chip(failed) == MeasureChip(text: "2 failed", icon: .cross, tint: .failed))
    #expect(ReportCardState.lines(failed).map(\.chip.text) == ["Held", "Fail", "Fail", "Pass"])
    #expect(ReportCardState.lines(failed).last?.sentence == "The other 7 checks.")

    // a real report, reduced, through the model
    let report = try await quick()
    let shown = try model(report)
    let state = ReportCardState(model: shown)
    #expect(state.face == .report)
    let failures = report.checks.filter { !$0.passed }.count
    #expect(state.chip == MeasureChip(text: "\(failures) failed", icon: .cross, tint: .failed))
    #expect(state.title != state.chip?.text)

    let reducing = try model()
    reducing.reducingSelection = reducing.selected
    let card = ReportCardState(model: reducing, reduceMotion: false)
    #expect(card.face == .reducing)
    #expect(card.chip == MeasureChip(text: "Reducing", icon: .ring, tint: .display, spinning: true))
    #expect(card.line == "Reducing 3 November. This takes a moment.", "the session by its day, not its file")
  }

  /// Under Reduce Motion the Reducing chip's ring is still; otherwise it turns.
  @Test func theReducingChipIsStillUnderReduceMotion() throws {
    let model = try model()
    model.reducingSelection = model.selected
    #expect(ReportCardState(model: model, reduceMotion: true).chip?.spinning == false)
    #expect(ReportCardState(model: model, reduceMotion: false).chip?.spinning == true)
  }

  /// A report with a failed check cannot be saved, and its logs can still be exported.
  @Test func aFailedReportHasSaveOffAndExportLogsOn() async throws {
    let state = ReportCardState(model: try model(try await quick()))
    let save = try #require(state.buttons.first { $0.action == .save })
    let export = try #require(state.buttons.first { $0.action == .exportLogs })
    #expect(!save.works && save.primary, "Save is off")
    #expect(export.works, "Export logs is on")
    #expect(state.action(isReturn: true, characters: nil) == nil, "Return saves nothing")

    let passed = ReportDigestTests.digest(status: .measured, caps: [])
    let buttons = ReportCardState.reportButtons(passed, hasProfile: true, exportLogs: export)
    #expect(buttons.map(\.title) == ["Export logs", "Save"] && buttons.last?.works == true, "a passed report saves")
    #expect(ReportCardState.reportButtons(passed, hasProfile: false, exportLogs: export).last?.works == false)
  }

  /// A failed `range` check has the plain Measure again, which opens the Measure tab; no other failure has a button.
  @Test func onlyAFailedRangeCheckHasAButton() async throws {
    let export = CardButton("Export logs", key: "L", action: ReportAction.exportLogs)
    for name in ReportDigestTests.names {
      let digest = ReportDigestTests.digest(checks: ReportDigestTests.checks(failing: [name]))
      let titles = ReportCardState.reportButtons(digest, hasProfile: true, exportLogs: export).map(\.title)
      let expected = name == "range" ? ["Measure again", "Export logs", "Save"] : ["Export logs", "Save"]
      #expect(titles == expected, "\(name) failed: \(titles)")
    }
    let sessions = [CheckFact(name: "range (session 2)", passed: false, detail: "")]
    let twoSessions = ReportDigestTests.digest(checks: sessions + ReportDigestTests.checks())
    #expect(ReportCardState.reportButtons(twoSessions, hasProfile: true, exportLogs: export).first?.key == "M")

    let model = try model(try await quick())
    let state = ReportCardState(model: model)
    let again = try #require(state.buttons.first { $0.action == .measureAgain }, "the quick report's range failed")
    #expect(!again.primary && again.works)
    model.windowTab = .report
    performReport(again.action, on: model)
    #expect(model.windowTab == .measure, "Measure again opens the Measure tab")
  }

  /// Every button of every face has a key or is the violet one, Return presses the violet one, each key presses its
  /// button, and the Measure on the empty card opens the Measure tab.
  @Test func everyButtonHasAKeyAndReturnPressesTheVioletOne() async throws {
    let model = try model()
    var states: [(String, ReportCardState)] = [("not reduced", ReportCardState(model: model))]
    model.reducingSelection = model.selected
    states.append(("reducing", ReportCardState(model: model)))
    model.reducingSelection = nil
    model.reductions[model.selected] = SelectionReduction(
      stamps: [AppModel.stamp(ReportFixture.log)], outcome: .failed("line 1: bad trial line"))
    states.append(("not reducible", ReportCardState(model: model)))
    ReportFixture.show(try await quick(), in: model)
    states.append(("report", ReportCardState(model: model)))
    model.logs = []
    model.selected = []
    states.append(("empty", ReportCardState(model: model)))
    #expect(states.map(\.1.face) == [.notReduced, .reducing, .notReducible, .report, .empty])

    for (name, state) in states {
      #expect(state.buttons.filter(\.primary).count <= 1, "\(name): one violet button at most")
      #expect(state.buttons.last?.primary == true, "\(name): the violet button is the rightmost")
      for button in state.buttons {
        #expect(button.primary || button.key != nil, "\(name): \(button.title) has no key")
        if let key = button.key, button.works {
          #expect(state.action(isReturn: false, characters: key.lowercased()) == button.action, "\(name): \(key)")
        }
      }
      let violet = state.buttons.first { $0.primary && $0.works }
      #expect(state.action(isReturn: true, characters: nil) == violet?.action, "\(name): Return")
      #expect(violet?.keycap == violet.map { _ in CardButton<ReportAction>.returnKey }, "\(name): its keycap is Return")
    }
    let keys = Set(states.flatMap { $0.1.buttons.compactMap { b in b.key.map { "\($0) \(b.title)" } } })
    #expect(keys == ["L Export logs", "M Measure again"])
    #expect(states[0].1.action(isReturn: true, characters: nil) == .reduce, "Return reduces an unreduced selection")
    #expect(states[4].1.buttons.map(\.title) == ["Measure"])
    model.windowTab = .report
    performReport(.measure, on: model)
    #expect(model.windowTab == .measure)
  }

  /// The list moves from the keyboard: ↓ and ↑ move the selection a row, stopping at the ends, ⇧ extends it, and a
  /// list with nothing selected selects the newest.
  @Test func theSessionListMovesFromTheKeyboard() throws {
    let model = try withTemporaryStorageRoot { AppModel(notifications: NotificationCenter()) }
    let logs = ["2026-12-19-1", "2026-12-18-1", "2026-12-17-1"].map {
      URL(fileURLWithPath: "/sessions/\($0).jsonl")
    }
    model.logs = logs
    model.selectNewestIfNone()
    #expect(model.selected == [logs[0]])
    model.moveSelection(by: 1, extending: false)
    #expect(model.selected == [logs[1]])
    model.moveSelection(by: 1, extending: true)
    #expect(model.selected == [logs[1], logs[2]])
    model.moveSelection(by: 1, extending: false)
    #expect(model.selected == [logs[2]], "the end of the list stops it")
    model.moveSelection(by: -1, extending: false)
    model.moveSelection(by: -1, extending: false)
    model.moveSelection(by: -1, extending: false)
    #expect(model.selected == [logs[0]], "the top of the list stops it")
  }

  /// The card's title names the Mac by the catalogue's name when the session was measured on this Mac, or no display
  /// is known, else by its model identifier.
  @Test func theTitleNamesTheMac() throws {
    let model = try withTemporaryStorageRoot {
      AppModel(readDisplay: { nil }, notifications: NotificationCenter())
    }
    #expect(model.macTitle("Mac15,6") == "Mac15,6", "no name: the identifier")
    model.macName = "MacBook Pro 14-inch"
    #expect(model.macTitle("Mac15,6") == "MacBook Pro 14-inch", "no display known: this Mac")
    model.facts = DisplayFacts(
      displayID: 1, isMain: true, isBuiltIn: true, name: "Built-in",
      key: ProfileKey(
        modelIdentifier: "Mac15,6", panelWidth: 3024, panelHeight: 1964, displayVendor: 1, displayProduct: 1),
      fingerprint: Fingerprint(reportedNotch: nil, scale: 2),
      geometry: DisplayGeometry(
        panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
        pointHeight: 982, globalOrigin: Point(x: 0, y: 0)))
    #expect(model.macTitle("Mac15,6") == "MacBook Pro 14-inch", "this Mac's session: its name")
    #expect(model.macTitle("Mac16,1") == "Mac16,1", "another Mac's session: its identifier")
  }
}
