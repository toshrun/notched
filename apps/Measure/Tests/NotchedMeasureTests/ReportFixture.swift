import Foundation
import NotchedCore

@testable import NotchedMeasure

/// The Report tab's session list: one session's log, listed and selected.
enum ReportFixture {
  /// The session's log, as the Report tab lists it.
  static let log = URL(fileURLWithPath: "/sessions/2026-11-03-1.jsonl")

  /// `model` with the session's log listed and selected, and `report`, when given, reduced from it.
  @MainActor static func show(_ report: ObserverReport?, in model: AppModel) {
    model.logs = [log]
    model.selected = [log]
    model.report = report
  }
}
