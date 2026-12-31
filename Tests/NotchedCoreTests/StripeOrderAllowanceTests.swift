// The stated error's allowance for the panel's stripe order, which is assumed and never checked: the light model's
// error for the other order, or for an evenly lit pixel, at every edge angle, and what the allowance adds to a
// reduction.
import Foundation
@_spi(Testing) import NotchedCore
import Testing

/// The panel's stripes in the other order than sessions assume.
let bgrStripes = SubpixelLayout(
  order: .bgr, weights: SubpixelLayout.assumed.weights, apertureWidth: 0.8, apertureHeight: 0.9, verified: false)

/// The worst error, over one pixel of edge offsets, of a matching bar's offset when `shown` is on the panel and
/// `assumed` reads it back, along `normal`, px.
func worstStripeError(_ normal: Vector<PanelPixels>, shown: SubpixelLayout, assumed: SubpixelLayout) -> Double {
  let centre = Point<PanelPixels>(x: 100.5, y: 100.5)
  return (0...200).map { k in
    let delta = Double(k) / 200 - 0.5
    let f = visibleFraction(at: centre, normal: normal, delta: delta, layout: shown)
    return abs(offsetForFraction(f, at: centre, normal: normal, layout: assumed) - delta)
  }.max()!
}

@Suite struct StripeOrderAllowanceTests {
  /// A wrong stripe order moves a side edge's estimate by a systematic amount, under the allowance; the bottom edge
  /// crosses every stripe alike, so the order changes nothing there.
  @Test func wrongStripeOrderBiasMatchesTheAnalysis() throws {
    let side = Vector<PanelPixels>(dx: 1, dy: 0)
    let wrong = worstStripeError(side, shown: bgrStripes, assumed: .assumed)
    #expect(wrong > 0.23 && wrong < SubpixelLayout.stripeOrderAllowance, "worst side-edge error \(wrong) px")
    // the same layout leaves only the black matrix's flat range: half the 0.2 gap between stripes' apertures
    #expect(worstStripeError(side, shown: .assumed, assumed: .assumed) < 0.04)
    let bottom = Vector<PanelPixels>(dx: 0, dy: 1)
    let alike =
      worstStripeError(bottom, shown: bgrStripes, assumed: .assumed)
      - worstStripeError(bottom, shown: .assumed, assumed: .assumed)
    #expect(abs(alike) < 1e-6)
  }

  /// At every edge angle, 0° (a side) to 90° (the bottom) every 7.5°, with the normal's horizontal part of either
  /// sign, the error a wrong layout adds over the panel's own is within the allowance times the normal's horizontal
  /// part, for either stripe order read as the other. An evenly lit pixel assumed on either order is within it too,
  /// except where the allowance is below half the black matrix's band between rows (0.05 px), which that model also
  /// misses: near the bottom (82.5°) it may exceed the allowance by up to that band (decision 258.15).
  @Test func stripeOrderAllowanceCoversEveryAngle() async throws {
    let allowance = SubpixelLayout.stripeOrderAllowance
    let layouts: [(name: String, layout: SubpixelLayout)] = [
      ("RGB", .assumed), ("BGR", bgrStripes), ("uniform", .uniform),
    ]
    let cases = [(0, 1), (1, 0), (0, 2), (1, 2)]
    struct Row: Sendable {
      var degrees: Double
      var normal: Vector<PanelPixels>
      var shown: String
      var assumed: String
      var extra: Double
    }
    let rows = try await withThrowingTaskGroup(of: [Row].self) { g in
      for step in 0...12 {
        for sx in [1.0, -1.0] {
          g.addTask {
            let degrees = Double(step) * 7.5
            let n = Vector<PanelPixels>(dx: sx * cos(degrees * Double.pi / 180), dy: sin(degrees * Double.pi / 180))
            var own: [Int: Double] = [:]
            return cases.map { shown, assumed in
              let base = own[shown] ?? worstStripeError(n, shown: layouts[shown].layout, assumed: layouts[shown].layout)
              own[shown] = base
              let wrong = worstStripeError(n, shown: layouts[shown].layout, assumed: layouts[assumed].layout)
              return Row(
                degrees: degrees, normal: n, shown: layouts[shown].name, assumed: layouts[assumed].name,
                extra: wrong - base)
            }
          }
        }
      }
      var out: [Row] = []
      for try await r in g { out += r }
      return out
    }
    #expect(rows.count == 13 * 2 * cases.count)
    let rowGap = (1 - SubpixelLayout.assumed.apertureHeight) / 2
    var worstShare = 0.0
    for r in rows {
      let bound = allowance * abs(r.normal.dx)
      let limit = r.assumed == "uniform" && bound < rowGap ? bound + rowGap : bound
      #expect(
        r.extra <= limit + 1e-9, "\(r.degrees)° dx \(r.normal.dx) \(r.shown) as \(r.assumed): \(r.extra) > \(limit)")
      if r.assumed != "uniform" && bound > 1e-9 { worstShare = max(worstShare, r.extra / bound) }
    }
    print(String(format: "other stripe order: worst share of the allowance %.3f", worstShare))
  }

  /// One log reduced with the allowance and without: each side bound grows by the allowance, the width's interval by
  /// twice it on each end and the centre's by once, the bottom's bounds not at all, and both error figures grow.
  @Test func allowanceWidensSidesAndWidthNotBottom() throws {
    let log = try ObserverRig.log(seed: 41)
    let allowance = 0.26
    #expect(SubpixelLayout.stripeOrderAllowance == allowance)
    var none = ObserverReductionOptions()
    none.stripeOrderAllowance = 0
    #expect(ObserverReductionOptions().stripeOrderAllowance == allowance)
    let with = try reduceObserverLogs([log])
    let without = try reduceObserverLogs([log], options: none)

    for (a, b) in zip(with.estimates, without.estimates) {
      #expect(a.point.id == b.point.id && a.offset == b.offset)
      let grow = a.point.task.isCalibration ? 0 : allowance * abs(a.point.normal.dx)
      #expect(abs((b.lower - a.lower) - grow) < 1e-9 && abs((a.upper - b.upper) - grow) < 1e-9, "\(a.point.id)")
    }
    func bounds(_ r: ObserverReport) -> [String: Double] {
      Dictionary(uniqueKeysWithValues: r.segmentBounds.map { ($0.id, $0.bound) })
    }
    let bw = bounds(with)
    let bo = bounds(without)
    for id in ["side-left V", "side-right V"] {
      let a = try #require(bw[id], "\(id)")
      let b = try #require(bo[id], "\(id)")
      #expect(abs(a - b - allowance) < 1e-9, "\(id): \(a) against \(b)")
    }
    let bottom = try #require(bw["bottom V"])
    #expect(bottom == bo["bottom V"], "the bottom's vernier bound does not move")

    let w = try #require(with.summary.width)
    let wo = try #require(without.summary.width)
    #expect(w.value == wo.value)
    #expect(abs((wo.lower - w.lower) - 2 * allowance) < 1e-9 && abs((w.upper - wo.upper) - 2 * allowance) < 1e-9)
    let c = try #require(with.summary.centre)
    let co = try #require(without.summary.centre)
    #expect(c.value == co.value)
    #expect(abs((co.lower - c.lower) - allowance) < 1e-9 && abs((c.upper - co.upper) - allowance) < 1e-9)

    let p = try #require(with.profile)
    let po = try #require(without.profile)
    // the contour runs where it did; only its bounds grow
    #expect(p.contour.map(\.point) == po.contour.map(\.point))
    #expect(zip(p.contour, po.contour).allSatisfy { ($0.sigma ?? 0) >= ($1.sigma ?? 0) })
    #expect((p.error.contourMax95Straight ?? 0) > (po.error.contourMax95Straight ?? .infinity))
    #expect((p.error.contourMax95Corner ?? 0) > (po.error.contourMax95Corner ?? .infinity))
    // the checks judge the intervals without the allowance
    let agreement = { (r: ObserverReport) in r.checks.first { $0.name == "task-agreement" } }
    #expect(agreement(with) != nil && agreement(with) == agreement(without))
    #expect(with.centred.z == without.centred.z)
  }

  /// The monotonic check judges the vertices' bounds without the allowance: on a notch whose sides lean out by a
  /// pixel per row going down, so every row's inset shrinks by more than its rows' own 95% bounds, the check fails
  /// alike with an allowance and without, though the allowance alone would widen its tolerance past the step.
  @Test func allowanceDoesNotLoosenTheMonotonicCheck() throws {
    // the truth sheared: each half moves out by its depth, the left edge a pixel left per row down, the right right
    let leaning = ObserverRig.truth.map { p in
      Point<PanelPixels>(x: p.x + 0.8 * (p.x < 1512 ? -p.y : p.y), y: p.y)
    }
    let log = try ObserverRig.log(seed: 41, start: leaning) { $0.truth = leaning }
    var none = ObserverReductionOptions()
    none.stripeOrderAllowance = 0
    var wide = ObserverReductionOptions()
    // the widened sigmas alone would put the tolerance at 1.96 times 2 px or more on the sides
    wide.stripeOrderAllowance = 2
    let monotonic = { (r: ObserverReport) in r.checks.first { $0.name == "monotonic" } }
    let without = try #require(monotonic(try reduceObserverLogs([log], options: none)))
    let with = try #require(monotonic(try reduceObserverLogs([log], options: wide)))
    #expect(!without.passed, "the leaning sides fail the check: \(without.detail)")
    #expect(with == without)
  }
}
