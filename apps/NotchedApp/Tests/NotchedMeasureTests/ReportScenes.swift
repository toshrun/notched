import AppKit
import Foundation
import NotchedCore
import SwiftUI
import Testing

@testable import NotchedMeasure

/// The Report and Inspector as each drawing of them in docs/design/screens/ shows them, for the pictures: made-up
/// sessions on 19, 18 and 17 December 2026, the last stopped in block 4, on a Mac the catalogue names "MacBook Pro
/// 14-inch".
@MainActor enum ReportScenes {
  static let macName = "MacBook Pro 14-inch"
  /// The drawings of the Report, by name.
  static let reportNames = ["report", "report-details", "report-failed", "report-reducing", "report-empty"]
  /// The drawings of the Inspector, by name.
  static let inspectorNames = ["inspector", "inspector-empty"]

  /// A hand fit with the screen's corners, as the inspector drawing shows it: the bezel-path vector's notch, which has
  /// shoulders, with round top corners of radius 76 px and square bottom ones.
  static func handFitWithCorners() throws -> Profile {
    let notch = try syntheticProfile("vectors/schema-0.6/profile-bezel-path-mac17-2.json")
    return try Profile(
      id: "hand-fit", key: notch.key, fingerprint: notch.fingerprint, contour: notch.contour, status: .seed,
      scope: .device,
      measurements: [Measurement(method: .handFit, version: "0.1.0", date: "2026-12-31", contributor: "made-up")],
      cutout: .notch(),
      panel: PanelConstruction(
        corners: PanelCorners(
          topLeft: .circular(radius: 76), topRight: .circular(radius: 76), bottomLeft: .square,
          bottomRight: .square)))
  }

  /// `model` as the Inspector drawing `name` shows it.
  static func show(inspector name: String, in model: AppModel) throws {
    model.windowTab = .inspector
    model.inspectFailure = nil
    model.inspected = name == "inspector" ? try handFitWithCorners() : nil
  }

  /// The reports the drawings show: one whose every check passed with nothing holding it, and one with failed checks.
  struct Reports {
    let measured: ObserverReport
    let failed: ObserverReport

    /// Both reduced from ReportFixture's simulated sessions: about four minutes in a debug build.
    static func reduced() throws -> Reports {
      let measured = try ReportFixture.measured()
      try #require(measured.checks.allSatisfy(\.passed) && measured.statusCaps.isEmpty, "measured, nothing failed")
      let failed = try ReportFixture.report()
      try #require(failed.checks.contains { !$0.passed }, "a check fails")
      return Reports(measured: measured, failed: failed)
    }
  }

  /// A model that knows no display, so every card names the Mac by `macName`, with `defaults`, in the caller's
  /// temporary storage root.
  static func model(defaults: UserDefaults) -> AppModel {
    // the caller's storage root
    let model = AppModel(defaults: defaults, readDisplay: { nil }, notifications: NotificationCenter())
    model.macName = macName
    return model
  }

  /// The three sessions written to the storage root's sessions folder: 19 and 18 December finished, 17 December
  /// stopped after its first answer in block 4; newest first, as the list shows them.
  static func sessions() throws -> [URL] {
    let header = try CarryOnFixture.header()
    let finished = try CarryOnFixture.answered(header) { _ in true }.logBytes()
    let stopped = try CarryOnFixture.answered(header) { $0.records.last?.block != 4 }.logBytes()
    return [
      try CarryOnFixture.write(finished, as: "2026-12-19-1.jsonl"),
      try CarryOnFixture.write(finished, as: "2026-12-18-1.jsonl"),
      try CarryOnFixture.write(stopped, as: "2026-12-17-1.jsonl"),
    ]
  }

  /// `model` as the Report drawing `name` shows it, with `logs` listed and the newest selected.
  static func show(_ name: String, in model: AppModel, logs: [URL], reports: Reports) {
    model.windowTab = .report
    model.reductions = [:]
    model.reducingSelection = nil
    model.reportDetailsOpen = name == "report-details"
    guard name != "report-empty" else {
      model.logs = []
      model.selected = []
      return
    }
    model.logs = logs
    model.selected = [logs[0]]
    let stamps = [AppModel.stamp(logs[0])]
    switch name {
    case "report-reducing": model.reducingSelection = [logs[0]]
    case "report-failed":
      model.reductions[[logs[0]]] = SelectionReduction(
        stamps: stamps, outcome: .reduced(reports.failed, layouts: [.assumed]))
    default:
      model.reductions[[logs[0]]] = SelectionReduction(
        stamps: stamps, outcome: .reduced(reports.measured, layouts: [.assumed]))
    }
  }

  /// The window's content on its tab, as high as it asks, drawn at 2x, without the system's title bar. The Reducing
  /// ring is drawn at rest, as under Reduce Motion, so its picture is the same each time.
  static func still(_ model: AppModel) throws -> CGImage {
    let view = ContentView(model: model, reduceMotion: model.reducingSelected ? true : nil)
    let height = NSHostingView(rootView: view).fittingSize.height.rounded(.up)
    return try #require(try render(view, size: CGSize(width: model.windowTab.width, height: height)).cgImage)
  }
}
