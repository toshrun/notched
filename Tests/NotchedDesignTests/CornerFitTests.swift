import Foundation
import Testing

@testable import NotchedDesign

/// `CornerFit` fits the piece together with one extent of each straight run beside it, so a curve that leaves a run
/// short of the model's tangent point is held to the run there.
@Suite struct CornerFitTests {
  /// A circle of radius `r` about (r, r) in local coordinates, from angle `from` to `to` (radians, 0 at the first run).
  static func arc(r: Double, from: Double, to: Double, count: Int = 120) -> [(Double, Double)] {
    (0...count).map { k in
      let t = from + (to - from) * Double(k) / Double(count)
      return (r * (1 - sin(t)), r * (1 - cos(t)))
    }
  }

  @Test func aWholeCircleKeepsItsRadius() {
    let fit = CornerFit.fit(piece: Self.arc(r: 12, from: 0, to: .pi / 2))
    #expect(fit.shape == .circular(radius: fit.circleRadius))
    #expect(abs(fit.circleRadius - 12) < 0.05 && fit.maxDeviation < 0.05)
  }

  /// A piece that ends short of the tangent point is held to the run beyond its end, so the fit gives up some radius
  /// to keep that run's samples near the model; without the run's samples it would be exactly the circle's 12.
  @Test func aPieceEndingShortOfTheTangentIsStillHeldToTheRuns() {
    let fit = CornerFit.fit(piece: Self.arc(r: 12, from: 0.6, to: .pi / 2 - 0.6))
    #expect(fit.circleRadius > 10.5 && fit.circleRadius < 11.5, "\(fit.circleRadius)")
    // the deviation is measured over the run's samples too
    #expect(fit.circleDeviation > 1.0 && fit.circleDeviation < 1.6, "\(fit.circleDeviation)")
  }

  /// A piece that bends away from the run it ends on is penalised there: the same curve with a run that does not
  /// continue it deviates more than a perfect circle.
  @Test func aCurveThatLeavesItsRunLateDeviatesMore() {
    let round = CornerFit.fit(piece: Self.arc(r: 12, from: 0, to: .pi / 2))
    // an ellipse-like bend: the same arc squeezed 15% along v, which no tangent-continuous model matches
    let squeezed = Self.arc(r: 12, from: 0, to: .pi / 2).map { ($0.0, $0.1 * 0.85) }
    let fit = CornerFit.fit(piece: squeezed)
    #expect(fit.maxDeviation > round.maxDeviation + 0.1, "\(fit.maxDeviation) vs \(round.maxDeviation)")
  }

  /// A superellipse arc with exponent `n` and radius `r`, in local coordinates, tangent to both runs.
  static func superellipse(r: Double, n: Double, count: Int = 160) -> [(Double, Double)] {
    CornerFit.model(radius: r, exponent: n, extent: r, count: count).dropFirst().dropLast().map { $0 }
  }

  /// A fit with a squarer exponent that gains under 0.01 px over the circle is stored as the circle: a small piece
  /// of exponent 2.3 and radius 1.5 is within a hair of a circle, though its exponent is past the 2.05 floor.
  @Test func aSquarerPieceThatGainsLessThanTheMinimumIsACircle() {
    let piece = Self.superellipse(r: 1.5, n: 2.3)
    let fit = CornerFit.fit(piece: piece)
    // the circle is within the minimum gain of an exact fit, and the exponent is above the floor
    #expect(fit.circleDeviation < CornerFit.minimumGain, "\(fit.circleDeviation)")
    guard case .circular = fit.shape else {
      Issue.record("\(fit.shape) with circle deviation \(fit.circleDeviation) and fit deviation \(fit.maxDeviation)")
      return
    }
    // the same shape, large enough to gain, is a superellipse
    guard case .superellipse = CornerFit.fit(piece: Self.superellipse(r: 60, n: 3)).shape else {
      Issue.record("a large squarer piece was stored as a circle")
      return
    }
  }

  /// An exponent of 8, the schema's largest, is reachable.
  @Test func anExponentUpTo8IsKept() {
    guard case .superellipse(_, let n) = CornerFit.fit(piece: Self.superellipse(r: 60, n: 7)).shape else {
      Issue.record("not a superellipse")
      return
    }
    #expect(n > 6.5 && n <= 8)
  }

  /// Each adjacent run holds the fit by itself: a curve that leaves only the first run early, or only the second,
  /// gives up radius and deviates, which it would not if that run's samples were dropped (the arc is a circle of 12).
  @Test func eachRunBesideThePieceHoldsTheFitAlone() {
    let leavesFirst = CornerFit.fit(piece: Self.arc(r: 12, from: 0.6, to: .pi / 2))
    let leavesSecond = CornerFit.fit(piece: Self.arc(r: 12, from: 0, to: .pi / 2 - 0.6))
    for (name, fit) in [("first", leavesFirst), ("second", leavesSecond)] {
      #expect(fit.circleRadius < 11.8, "\(name): \(fit.circleRadius)")
      #expect(fit.circleDeviation > 0.5, "\(name): \(fit.circleDeviation)")
    }
  }
}
