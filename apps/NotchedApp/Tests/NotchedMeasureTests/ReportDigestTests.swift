import AppKit
import Foundation
import NotchedCore
import SwiftUI
import Testing

@testable import NotchedMeasure

/// The report's summary and Details, from one digest of the report's facts: the summary says what a person acts on,
/// Details keeps every line the report had, and the two agree.
struct ReportDigestTests {
  static let simulated = StatusCap(
    reason: .simulatedObserver, status: .seed, detail: "the answers came from a simulated observer")
  static let names = [
    "vernier-precision", "matching-bias", "matching-transfer", "fatigue", "task-agreement", "range", "simple-curve",
    "monotonic", "reported-rectangle",
  ]

  /// One session's nine checks, those in `failing` failed, each with a detail naming it.
  static func checks(failing: Set<String> = []) -> [CheckFact] {
    names.map { CheckFact(name: $0, passed: !failing.contains($0), detail: "\($0) detail") }
  }

  static let width = Interval(value: 367.961, lower: 367.356, upper: 368.567)
  static let centre = Interval(value: 1511.969, lower: 1511.666, upper: 1512.272)

  static func digest(
    status: ProfileStatus? = .seed, caps: [StatusCap] = [simulated], checks: [CheckFact] = checks(),
    width: Interval? = width, centre: Interval? = centre, centredP: Double = 0.843, centringTested: Bool = true,
    kind: CutoutKind = .notch, outOfRange: [ContourSegment] = []
  ) -> ReportDigest {
    ReportDigest(
      status: status, eligible: .measured, caps: caps, checks: checks, width: width, centre: centre,
      centredP: centredP, centringTested: centringTested, kind: kind,
      bounds: [
        BoundFact(segment: .sideLeft, task: .vernier, bound: 0.688, points: 4),
        BoundFact(segment: .sideLeft, task: .matching, bound: 0.512, points: 4),
        BoundFact(segment: .cornerRight, task: .matching, bound: 0.547, points: 4),
      ],
      vernier: [
        VernierCalibration(
          configuration: "V0-bottom-1", bias: Interval(value: -0.082, lower: -0.237, upper: 0.124), sigma: 0.448)
      ],
      matching: MatchingCalibration(offset: 0.001, gain: 1.023, maxBias: 0.026),
      stripeOrder: stripeOrderLine([.assumed]),
      outOfRange: outOfRange)
  }

  /// The issue's picture, less the panel's cap: one cap, two of nine checks failed.
  @Test func aCapAndTwoFailuresReadAsTheIssueDrawsThem() {
    let d = Self.digest(
      checks: Self.checks(failing: ["range", "monotonic"]), outOfRange: Array(repeating: .cornerRight, count: 5))
    #expect(d.title == "Seed")
    #expect(d.standing == "The evidence supports measured. One thing holds it at seed.")
    #expect(d.held == ["The answers came from a simulated observer."])
    #expect(
      Self.digest(caps: [Self.simulated, Self.simulated]).standing
        == "The evidence supports measured. Two things hold it at seed.")
    #expect(
      d.failed == [
        "Five points on the right corner were out of range. Plan the next session from this result.",
        "An inset shrinks going down.",
      ])
    #expect(d.passed == "The other 7 checks.")
  }

  /// Nothing holds the status back: the second line says only what the evidence supports.
  @Test func withNoCapTheSecondLineSaysOnlyWhatTheEvidenceSupports() {
    let d = Self.digest(status: .measured, caps: [])
    #expect(d.title == "Measured")
    #expect(d.standing == "The evidence supports measured.")
    #expect(d.held.isEmpty && d.failed.isEmpty)
    #expect(d.passed == "All 9 checks.")
    let one = Self.digest(caps: [Self.simulated])
    #expect(one.standing == "The evidence supports measured. One thing holds it at seed.")
  }

  /// The Pass line's wording follows the counts, and there is none when nothing passed.
  @Test func thePassLineFollowsTheCounts() {
    #expect(Self.digest(checks: Self.checks(failing: Set(Self.names.dropFirst()))).passed == "The other check.")
    #expect(Self.digest(checks: Self.checks(failing: Set(Self.names))).passed == nil)
    #expect(Self.digest(checks: [CheckFact(name: "range", passed: true, detail: "")]).passed == "The one check.")
  }

  /// No width or centre: that row is left out, in the summary and in Details; no profile: the title says so.
  @Test func aMissingValueLeavesItsRowOut() {
    let d = Self.digest(status: nil, width: nil, centre: nil)
    #expect(d.rows.isEmpty)
    #expect(!d.details.contains { $0.text.hasPrefix("Width") || $0.text.hasPrefix("Centre") })
    #expect(d.title == "No profile")
    #expect(d.details.first?.text == "Status: none (the evidence supports measured)")
    #expect(Self.digest(width: nil).rows.map(\.label) == ["Centre"])
    #expect(Self.digest(centre: nil).rows.map(\.label) == ["Width"])
  }

  /// The summary's numbers are Details' rounded to a tenth of a pixel, and the centre's third column says whether a
  /// notch is centred on the panel.
  @Test func theSummaryRoundsDetailsNumbersToATenth() {
    let d = Self.digest()
    #expect(
      d.rows == [
        SummaryRow(label: "Width", value: "368.0 px", range: "367.4 to 368.6"),
        SummaryRow(label: "Centre", value: "1512.0 px", range: "centred on the panel"),
      ])
    #expect(d.details.map(\.text).contains("Width 367.961 px, 95% 367.356 to 368.567"))
    #expect(Self.digest(centredP: 0.01).rows.last?.range == "off centre")
    #expect(Self.digest(kind: .hole).rows.last?.range == "1511.7 to 1512.3")
  }

  /// A centring the report did not test claims nothing: with several sessions the p is the first session's, or 1 when
  /// it had no centre, so the centre's third column gives its range, as the width's does; Details keeps its line.
  @Test func anUntestedCentringGivesTheCentresRange() {
    let d = Self.digest(centredP: 1, centringTested: false)
    #expect(d.rows.last == SummaryRow(label: "Centre", value: "1512.0 px", range: "1511.7 to 1512.3"))
    #expect(Self.digest(centredP: 0.01, centringTested: false).rows.last?.range == "1511.7 to 1512.3")
    #expect(
      d.details.map(\.text).contains("Centre 1511.969 px, 95% 1511.666 to 1512.272; centred on the panel: p 1.000"))
    // tested only for one session's report with a centre
    #expect(ReportDigest.testsCentring(centre: Self.centre, checks: Self.checks()))
    #expect(!ReportDigest.testsCentring(centre: nil, checks: Self.checks()))
    let twoSessions = [1, 2].flatMap { n in
      Self.names.map { CheckFact(name: "\($0) (session \(n))", passed: true, detail: "") }
    }
    #expect(!ReportDigest.testsCentring(centre: Self.centre, checks: twoSessions + Self.checks()))
  }

  /// The two lists and the numbers outside Details come from the same values: each row's numbers are its Details
  /// line's rounded to a tenth, and the Held, Fail and Pass lines count the caps and checks Details lists.
  @Test func theSummaryAndDetailsAgree() throws {
    let intervals = [
      Self.width, Interval(value: 12.25, lower: 0.049, upper: 99.951),
      Interval(value: -0.05, lower: -1.15, upper: 3.35),
    ]
    for w in intervals {
      for failing in [Set<String>(), ["range"], ["fatigue", "monotonic", "simple-curve"]] {
        let d = Self.digest(checks: Self.checks(failing: failing), width: w, centre: w, kind: .hole)
        for (row, prefix) in zip(d.rows, ["Width ", "Centre "]) {
          let line = try #require(d.details.first { $0.text.hasPrefix(prefix) }?.text)
          let numbers = line.matches(of: /-?\d+\.\d{3}/).map { Double(String($0.output))! }
          try #require(numbers.count == 3, "\(line)")
          #expect(row.value == "\(String(format: "%.1f", numbers[0])) px", "\(row) against \(line)")
          #expect(
            row.range == "\(String(format: "%.1f", numbers[1])) to \(String(format: "%.1f", numbers[2]))",
            "\(row) against \(line)")
        }
        let texts = d.details.map(\.text)
        #expect(d.held.count == texts.filter { $0.hasPrefix("Capped ") }.count)
        #expect(d.failed.count == texts.filter { $0.hasPrefix("Fail ") }.count)
        let passCount = texts.filter { $0.hasPrefix("Pass ") }.count
        let expected =
          passCount == 0 ? nil : failing.isEmpty ? "All \(passCount) checks." : "The other \(passCount) checks."
        #expect(d.passed == expected)
      }
    }
  }

  /// Details holds every line the report had, word for word, both tasks' bounds of a segment among them, each line
  /// with an id of its own.
  @Test func detailsHoldsEveryLineTheReportHad() {
    let d = Self.digest(checks: Self.checks(failing: ["monotonic"]))
    let expected =
      [
        "Status: seed (the evidence supports measured)",
        "Capped at seed: simulated-observer. the answers came from a simulated observer",
        "Stripe order: RGB assumed, not checked; the error allows 0.26 px for the other order on the sides",
        "Instrument verification: none (observer method)",
        "Width 367.961 px, 95% 367.356 to 368.567",
        "Centre 1511.969 px, 95% 1511.666 to 1512.272; centred on the panel: p 0.843",
        "Bounds per segment (95%)",
        "side-left, V: 0.688 px over 4 points",
        "side-left, M: 0.512 px over 4 points",
        "corner-right, M: 0.547 px over 4 points",
        "Calibration",
        "V0-bottom-1: bias -0.082 px (95% -0.237 to 0.124), spread 0.448 px",
        "M0: known = 0.001 + 1.023 × matched; largest bias 0.026",
        "Checks",
      ] + Self.names.map { "\($0 == "monotonic" ? "Fail" : "Pass") \($0): \($0) detail" }
    #expect(d.details.map(\.text) == expected)
    #expect(Set(d.details.map(\.id)).count == d.details.count, "every line has an id of its own")
    #expect(d.detailsMeta == "3 segment bounds, 1 calibration point, 9 checks")
  }

  /// Details says in one line, after the status and its caps, which stripe order the logs assumed, that it was not
  /// checked, and that the stated error allows for the other order, where the panel description line was (#258).
  @Test func detailsStatesTheAssumedStripeOrderAndItsAllowance() throws {
    let report = try ReportFixture.quick.get()
    let rgb = "Stripe order: RGB assumed, not checked; the error allows 0.26 px for the other order on the sides"
    let texts = ReportDigest(report, layouts: [.assumed]).details.map(\.text)
    #expect(texts.filter { $0.hasPrefix("Stripe order: ") } == [rgb])
    let capped = texts.lastIndex { $0.hasPrefix("Capped") } ?? 0
    #expect(texts.firstIndex(of: rgb) == capped + 1, "right after the status and its caps: \(texts)")
    #expect(!texts.contains { $0.localizedCaseInsensitiveContains("photo") || $0.hasPrefix("Panel") })

    var bgr = SubpixelLayout.assumed
    bgr.order = .bgr
    #expect(
      stripeOrderLine([bgr, bgr])
        == "Stripe order: BGR assumed, not checked; the error allows 0.26 px for the other order on the sides")
    #expect(
      stripeOrderLine([.uniform])
        == "Stripe order: none assumed (an evenly lit pixel); the error allows 0.26 px on the sides")
    #expect(
      stripeOrderLine([.assumed, .uniform])
        == "Stripe order: assumed per session, not checked; the error allows 0.26 px on the sides")
  }

  /// The range sentence counts the points out of range by segment, in words up to ten; a check of one of several
  /// sessions starts with its session; a check the table does not know gives its detail.
  @Test func aFailedCheckReadsAsAPlainSentence() {
    func sentence(_ name: String, detail: String = "", outOfRange: [ContourSegment] = []) -> String {
      Self.digest(outOfRange: outOfRange).checkSentence(CheckFact(name: name, passed: false, detail: detail))
    }
    let next = "Plan the next session from this result."
    #expect(
      sentence("range", outOfRange: Array(repeating: .cornerRight, count: 5) + [.bottom])
        == "Five points on the right corner and one on the bottom were out of range. \(next)")
    #expect(sentence("range", outOfRange: [.sideLeft]) == "One point on the left side was out of range. \(next)")
    #expect(
      sentence("range", outOfRange: Array(repeating: .bottom, count: 12))
        == "12 points on the bottom were out of range. \(next)")
    #expect(sentence("range (session 2)") == "Session 2: some points were out of range. \(next)")
    #expect(
      sentence("fatigue (session 1)") == "Session 1: some blocks had too many lapses: the observer may have tired.")
    #expect(sentence("monotonic") == "An inset shrinks going down.")
    #expect(sentence("a-new-check", detail: "something odd") == "Something odd.")
  }

  /// A real report's facts reach the summary: its rows are the report's width and centre, its Held, Fail and Pass
  /// lines count the report's caps and checks, and its range sentence counts the points its failed range check lists.
  @Test func aRealReportsFactsReachTheSummary() throws {
    let report = try ReportFixture.quick.get()
    let d = ReportDigest(report, layouts: [.assumed])
    let width = try #require(report.summary.width)
    let centre = try #require(report.summary.centre)
    func tenth(_ v: Double) -> String { String(format: "%.1f", v) }
    #expect(
      d.rows == [
        SummaryRow(
          label: "Width", value: "\(tenth(width.value)) px", range: "\(tenth(width.lower)) to \(tenth(width.upper))"),
        SummaryRow(
          label: "Centre", value: "\(tenth(centre.value)) px",
          range: report.centred.p >= 0.05 ? "centred on the panel" : "off centre"),
      ])
    #expect(d.centringTested, "one session's report with a centre tests its centring")

    let failed = report.checks.filter { !$0.passed }
    let passed = report.checks.filter(\.passed)
    try #require(!report.statusCaps.isEmpty && !failed.isEmpty && passed.count > 1, "caps, failures and passes")
    #expect(d.held.count == report.statusCaps.count)
    #expect(d.failed.count == failed.count)
    #expect(d.passed == "The other \(passed.count) checks.")

    // the check's own list of the points it left out, "...: M-corner-right-3, M-corner-right-4; plan the next ..."
    let range = try #require(report.checks.first { ReportDigest.split($0.name).base == "range" })
    try #require(!range.passed, "the range check fails, so its sentence is in the summary")
    let list = try #require(range.detail.firstMatch(of: /: ([^;]+);/)?.output.1)
    let listed = list.split(separator: ", ").count
    try #require(listed > 0, "\(range.detail)")
    let sentence = try #require(d.failed.first { $0.contains(" out of range") })
    let counted = try #require(sentence.range(of: " out of range")).lowerBound
    let numbers = Dictionary(uniqueKeysWithValues: (0...10).map { (countWord($0), $0) })
    let total = sentence[..<counted].split(separator: " ").compactMap { word in
      numbers[word.lowercased()] ?? Int(word)
    }.reduce(0, +)
    #expect(total == listed, "\(sentence) for the \(listed) points the check lists: \(list)")
  }

  /// The Report tab opens Details as the model holds it, so the state remembered from the last launch is the one
  /// drawn.
  @Test @MainActor func theReportOpensDetailsAsTheModelHoldsIt() async throws {
    // reduced off the main actor: the first read of `quick` takes a minute in a debug build, and the model tests wait
    // for the main actor
    let report = try await Task.detached { try ReportFixture.quick.get() }.value
    let suite = "NotchedMeasureTests.reportDetails.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    try withTemporaryStorageRoot {
      let model = AppModel(defaults: defaults, notifications: NotificationCenter())
      // the storage root's closure runs on the test's main actor, where the view is hosted
      func height() -> Double {
        MainActor.assumeIsolated {
          let view = ReportView(model: model, report: report).frame(width: 480).fixedSize(
            horizontal: false, vertical: true
          )
          .measureLook()
          return Double(NSHostingView(rootView: view).fittingSize.height)
        }
      }
      model.reportDetailsOpen = false
      let closed = height()
      model.reportDetailsOpen = true
      let open = height()
      // each line at least the body's 13 pt and 8 pt apart
      let lines = Double(ReportDigest(report, layouts: [.assumed]).details.count)
      #expect(
        open - closed >= lines * 18, "open, the report is \(open) pt, closed \(closed) pt, for \(Int(lines)) lines")
    }
  }

  /// Details is closed at first, and stays as a person left it from one launch to the next.
  @Test @MainActor func detailsAreClosedAtFirstAndRememberedAcrossLaunches() throws {
    let suite = "NotchedMeasureTests.details.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    try withTemporaryStorageRoot {
      let model = AppModel(defaults: defaults, notifications: NotificationCenter())
      #expect(!model.reportDetailsOpen, "closed at first")
      model.reportDetailsOpen = true
      #expect(
        AppModel(defaults: defaults, notifications: NotificationCenter()).reportDetailsOpen, "open at the next launch")
      model.reportDetailsOpen = false
      #expect(
        !AppModel(defaults: defaults, notifications: NotificationCenter()).reportDetailsOpen,
        "closed again at the next launch")
    }
  }

  /// Closed, Details is one row; open, it is that row and every line of the report under it.
  @Test @MainActor func detailsShowItsLinesOnlyWhileOpen() {
    let d = Self.digest()
    func height(open: Bool) -> Double {
      let view = DetailsGroup(digest: d, isOpen: .constant(open)).frame(width: 480).measureLook()
      return Double(NSHostingView(rootView: view).fittingSize.height)
    }
    let (closed, open) = (height(open: false), height(open: true))
    #expect(closed < 30, "closed, Details is one row: \(closed) pt")
    // each line at least the body's 13 pt and 8 pt apart
    let lines = Double(d.details.count)
    #expect(open - closed >= lines * 18, "open, Details is \(open) pt, closed \(closed) pt, for \(Int(lines)) lines")
  }
}
