import Foundation
import NotchedCore

@testable import NotchedMeasure

/// One simulated session on a notch, reduced: a report the Report tab draws with its plot, its capped lines and a
/// failed check. The truth, the start and the eye are NotchedCoreTests' `ObserverRig`: a 368 × 64 px notch with
/// unequal corners, a hand-fit-like start up to 2.2 px off it, and an eye 50 cm away. Reducing it takes about two
/// minutes in a debug build, so only the pictures use it; `quick` is a smaller session of it, for the tests that run
/// every time. `passing()` is a session whose every check passes.
enum ReportFixture {
  static let key = ProfileKey(
    modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 0, displayProduct: 0)
  static let truth = notchOutline(
    x: 1328, width: 368, height: 64, radius: 20, exponent: 2, rightRadius: 24, rightExponent: 4, shoulder: 6)
  static let start = notchOutline(x: 1328.7, width: 366.9, height: 63.3, radius: 18, exponent: 2, shoulder: 5)
  /// A notch with equal corners, and a start well within a pixel of it, so no point falls out of range.
  static let evenTruth = notchOutline(x: 1328, width: 368, height: 64, radius: 20, exponent: 2, shoulder: 6)
  static let evenStart = notchOutline(x: 1328.3, width: 367.5, height: 63.7, radius: 19.5, exponent: 2, shoulder: 6)
  /// The session's log, as the Report tab lists it.
  static let log = URL(fileURLWithPath: "/sessions/2026-11-03-1.jsonl")

  static func report() throws -> ObserverReport { try reduced(truth: truth, start: start, seed: 3) }

  /// `report()`'s session with 5 trials a point and 20 bootstrap resamples, reduced once per test run: rougher, but a
  /// real report with caps, failed checks and points out of range, in 20 to 40 seconds, for the tests that run every
  /// time.
  static let quick = Result { try reduced(truth: truth, start: start, seed: 3, trialsPerPoint: 5, resamples: 20) }

  /// A session whose every check passes, still capped at seed: simulated.
  static func passing() throws -> ObserverReport { try reduced(truth: evenTruth, start: evenStart, seed: 3) }

  /// `passing()`'s session with a header that does not say its answers are simulated, so nothing caps it: a measured
  /// report whose every check passes, for the pictures of the report as drawn.
  static func measured() throws -> ObserverReport {
    try reduced(truth: evenTruth, start: evenStart, seed: 3, simulated: false)
  }

  /// The session's header: `start`'s sample plan on the 3024 × 1964 panel.
  static func header(
    start: [Point<PanelPixels>] = start, seed: UInt64 = 3, trialsPerPoint: Int = 35, simulated: Bool = true
  ) throws -> SessionHeader {
    SessionHeader(
      date: "2026-11-03", observer: "sim", simulated: simulated, glass: .glossy, alignment: .reflection,
      colourProfile: "simulated", key: key,
      fingerprint: Fingerprint(reportedNotch: Rect(x: 664, y: 0, width: 184, height: 32), scale: 2), start: start,
      plan: try samplePlan(contour: start, panelWidth: 3024, panelHeight: 1964), seed: seed,
      trialsPerPoint: trialsPerPoint, calibrationTrials: 2 * trialsPerPoint)
  }

  /// The session's observer: `truth` seen by an eye 50 cm away.
  static func observer(truth: [Point<PanelPixels>] = truth, seed: UInt64 = 3) -> SimulatedObserver {
    var observer = SimulatedObserver(
      truth: truth, eye: CameraCentre(x: 1512, y: 32, z: 5000), seed: seed ^ 0xabcdef)
    observer.depth = 5
    return observer
  }

  /// One simulated session of an observer looking at `truth`, planned from `start`, reduced.
  private static func reduced(
    truth: [Point<PanelPixels>], start: [Point<PanelPixels>], seed: UInt64, trialsPerPoint: Int = 35,
    resamples: Int = FitOptions().resamples, simulated: Bool = true
  ) throws -> ObserverReport {
    var observer = observer(truth: truth, seed: seed)
    let run = try simulateSession(
      header: try header(start: start, seed: seed, trialsPerPoint: trialsPerPoint, simulated: simulated),
      observer: &observer)
    var options = ObserverReductionOptions()
    options.fit.resamples = resamples
    return try reduceObserverLogs([try TrialLog.parse(try run.logBytes())], options: options)
  }

  /// `model` with the session's log listed and selected, and `report`, when given, reduced from it under the layout
  /// sessions assume.
  @MainActor static func show(_ report: ObserverReport?, in model: AppModel) {
    model.logs = [log]
    model.selected = [log]
    model.reductions = [:]
    if let report {
      model.reductions[[log]] = SelectionReduction(
        stamps: [AppModel.stamp(log)], outcome: .reduced(report, layouts: [.assumed]))
    }
  }
}
