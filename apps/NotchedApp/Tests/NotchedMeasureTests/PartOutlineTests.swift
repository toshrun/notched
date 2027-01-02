// The outline the Report and the Inspector share (146.10, 146.23): each edge in its part's colour, open at the
// screen's edge, with the report's intervals as bars.
import Foundation
import NotchFit
import NotchedCore
import Testing

@testable import NotchedMeasure

@Suite struct PartOutlineTests {
  /// The synthetic notch's outline has its sides and bottom in the notch's colour and its lower corners in theirs (it
  /// has no shoulders), every vertex below the screen's edge is drawn, and no line along the edge joins its two ends.
  @Test func theOutlineIsColouredByPartAndOpenAtTheScreensEdge() throws {
    let drawing = OutlineDrawing(profile: try syntheticProfile())
    let runs = drawing.runs()
    #expect(Set(runs.map(\.part)) == [.notch, .lowerCorners], "\(Set(runs.map(\.part)))")
    let top = try #require(drawing.polygon.map(\.y).min())
    #expect(drawing.polygon.filter { $0.y == top }.count > 100, "the contour runs along the screen's edge")
    // at most the one edge at each end, where a side meets the screen's edge
    let alongTheEdge = runs.flatMap { run in
      zip(run.points, run.points.dropFirst()).filter { $0.y == top && $1.y == top }
    }
    #expect(alongTheEdge.count <= 2, "\(alongTheEdge.count) edges along the screen's edge are drawn")
    let drawn = Set(runs.flatMap { $0.points.map { "\($0.x) \($0.y)" } })
    let below = drawing.polygon.filter { $0.y > top }
    #expect(below.allSatisfy { drawn.contains("\($0.x) \($0.y)") }, "every vertex below the screen's edge is drawn")
  }

  /// A hole's outline is all in the notch's yellow and closed: every edge is drawn, the last back to the first.
  @Test func aHolesOutlineIsYellowAndClosed() throws {
    let hole = OutlineDrawing(profile: try syntheticProfile("vectors/schema-0.4/profile-synthetic-hole.json"))
    let runs = hole.runs()
    #expect(Set(runs.map(\.part)) == [.notch])
    #expect(runs.reduce(0) { $0 + $1.points.count - 1 } == hole.polygon.count, "every edge, the closing one too")
  }

  /// A contour that does not segment into parts is drawn all in the notch's yellow, as a hole is.
  @Test func anUnsegmentedContourIsAllYellow() throws {
    let profile = try syntheticProfile()
    let line = try Profile(
      id: "line", key: profile.key, fingerprint: profile.fingerprint,
      contour: [ContourVertex(x: 0, y: 0, sigma: nil), ContourVertex(x: 10, y: 0, sigma: nil)], status: .seed,
      scope: .device, measurements: profile.measurements)
    #expect(Set(OutlineDrawing(profile: line).parts) == [.notch])
    #expect(OutlineDrawing(profile: nil).isEmpty)
  }

  /// A report's outline has one white bar for each in-range estimate of every task but calibration, along its normal
  /// from the interval's lower end to its upper.
  @Test func eachInRangeEstimateIsABar() async throws {
    let report = try await Task.detached { try ReportFixture.quick.get() }.value
    let drawing = OutlineDrawing(report)
    let marks = report.estimates.filter { !$0.point.task.isCalibration && $0.inRange }
    #expect(report.estimates.contains { !$0.inRange }, "the quick report has an estimate out of range")
    #expect(drawing.bars.count == marks.count && !marks.isEmpty)
    for (bar, mark) in zip(drawing.bars, marks) {
      let lower = mark.point.point + mark.point.normal * mark.lower
      let upper = mark.point.point + mark.point.normal * mark.upper
      #expect(bar.from == lower && bar.to == upper)
    }
  }
}
