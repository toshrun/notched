import Foundation
import NotchedCore

@testable import NotchedMeasure

/// One simulated session on a notch, reduced: a report the Report tab draws with its plot, its capped lines and a
/// failed check. The truth, the start and the eye are NotchedCoreTests' `ObserverRig`: a 368 × 64 px notch with
/// unequal corners, a hand-fit-like start up to 2.2 px off it, and an eye 50 cm away. Reducing it takes about two
/// minutes in a debug build, so only the pictures use it.
enum ReportFixture {
  static let key = ProfileKey(
    modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 0, displayProduct: 0)
  static let truth = notchOutline(
    x: 1328, width: 368, height: 64, radius: 20, exponent: 2, rightRadius: 24, rightExponent: 4, shoulder: 6)
  static let start = notchOutline(x: 1328.7, width: 366.9, height: 63.3, radius: 18, exponent: 2, shoulder: 5)
  /// The session's log, as the Report tab lists it.
  static let log = URL(fileURLWithPath: "/sessions/2026-11-03-1.jsonl")

  /// The session's header: the start's sample plan on the 3024 × 1964 panel.
  static func header() throws -> SessionHeader {
    SessionHeader(
      date: "2026-11-03", observer: "sim", simulated: true, glass: .glossy, alignment: .reflection,
      colourProfile: "simulated", key: key,
      fingerprint: Fingerprint(reportedNotch: Rect(x: 664, y: 0, width: 184, height: 32), scale: 2), start: start,
      plan: try samplePlan(contour: start, panelWidth: 3024, panelHeight: 1964), seed: 3)
  }

  /// The session's observer: the truth seen by an eye 50 cm away.
  static func observer() -> SimulatedObserver {
    var observer = SimulatedObserver(truth: truth, eye: CameraCentre(x: 1512, y: 32, z: 5000), seed: 3 ^ 0xabcdef)
    observer.depth = 5
    return observer
  }

  static func report() throws -> ObserverReport {
    var observer = observer()
    let run = try simulateSession(header: try header(), observer: &observer)
    return try reduceObserverLogs([try TrialLog.parse(try run.logBytes())])
  }

  /// `model` with the session's log listed and selected, and `report`, when given, reduced from it.
  @MainActor static func show(_ report: ObserverReport?, in model: AppModel) {
    model.logs = [log]
    model.selected = [log]
    model.report = report
  }
}
