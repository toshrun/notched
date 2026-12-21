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
}
