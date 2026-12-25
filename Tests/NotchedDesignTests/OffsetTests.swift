import Foundation
import NotchedCore
import NotchedDesign
import Testing

@Suite struct OffsetTests {
  static let distances: [Double] = [-8, -6, -4, -2, -1, -0.5, 0, 0.5, 1, 2, 4, 8, 12, 16, 24, 32]

  @Test(arguments: Shapes.all.map(\.0))
  func polygonAndFieldAgree(_ name: String) throws {
    let c = try Shapes.contour(Shapes.all.first { $0.0 == name }!.1)
    let poly = try c.offsets(Self.distances, method: .polygon)
    // the jittered contour has detail finer than the default grid
    let field = try c.offsets(Self.distances, method: .distanceField, spacing: name == "noisy" ? 0.1 : 0.25)
    for (p, f) in zip(poly, field) {
      let gap = hausdorff(p.loops, f.loops)
      #expect(p.loops.count == f.loops.count, "\(name) \(p.distance)")
      #expect(gap <= 0.05, "\(name) \(p.distance): \(gap)")
      #expect(p.maxDeviation <= 0.002, "\(name) \(p.distance)")
    }
  }

  /// The largest distance the 3024×1964 test panel holds, either way: 2 × (3024 + 1964).
  static let reach = 9976.0
  static let beyond: [Double] = [1e6, -1e6, 1e10, -1e10, 1e19, -1e19, 1e308, -1e308, .infinity, -.infinity, .nan]

  /// The limit itself is allowed, either way, and the next step past it is refused: the boundary is pinned.
  @Test(arguments: [1.0, -1.0]) func theLimitItselfIsAllowedAndJustPastItIsRefused(_ sign: Double) throws {
    let c = try Shapes.contour(Shapes.all[0].1)
    // an inward offset may meet the other, interior, limit; it must not be the panel's
    do { _ = try c.offset(sign * Self.reach, method: .polygon) } catch let e as NotchedError {
      #expect(sign < 0 && !e.message.contains("at most"), "\(e.message)")
    }
    do {
      _ = try c.offset(sign * (Self.reach + 0.001), method: .polygon)
      Issue.record("\(sign) past the limit: no error")
    } catch let e as NotchedError {
      #expect(e.code == .usage && e.message.contains("9976"), "\(e.message)")
    }
    _ = try c.freeRectangles(clearance: Self.reach)
    #expect(throws: NotchedError.self) { _ = try c.freeRectangles(clearance: Self.reach + 0.001) }
  }

  /// Every way into an offset refuses a distance the panel cannot hold, by name with the limit, before any geometry.
  @Test(arguments: beyond)
  func aDistanceBeyondThePanelIsRefusedByNameWithTheLimit(_ d: Double) throws {
    let c = try Shapes.contour(Shapes.all[0].1)
    let hole = try Shapes.holeContour(Shapes.circleHole)
    func refused(_ what: String, _ body: () throws -> Void) {
      do {
        try body()
        Issue.record("\(what) \(d): no error")
      } catch let e as NotchedError {
        #expect(e.code == .usage && e.message.contains("9976"), "\(what) \(d): \(e.message)")
      } catch { Issue.record("\(what) \(d): \(error)") }
    }
    for contour in [c, hole] {
      for method in OffsetMethod.allCases {
        refused("offset \(method)") { _ = try contour.offset(d, method: method) }
        refused("offsets \(method)") { _ = try contour.offsets([0, d], method: method) }
        refused("ring outer \(method)") { _ = try contour.ring(inner: -1, outer: d, method: method) }
        refused("ring inner \(method)") { _ = try contour.ring(inner: d, outer: 5, method: method) }
      }
      refused("clearance") { _ = try contour.freeRectangles(clearance: abs(d)) }
      refused("blend") { _ = try contour.smoothUnion(with: Disc(centre: Point(x: 10, y: 10), radius: 5), radius: d) }
      refused("union offset") {
        _ = try contour.smoothUnion(with: Disc(centre: Point(x: 10, y: 10), radius: 5), radius: 4, offset: d)
      }
      refused("disc radius") {
        _ = try contour.smoothUnion(with: Disc(centre: Point(x: 10, y: 10), radius: d), radius: 4)
      }
      refused("disc centre") {
        _ = try contour.smoothUnion(with: Disc(centre: Point(x: d, y: 10), radius: 5), radius: 4)
      }
    }
    let rectangle = try TopEdgeRectangle(
      Rect(x: 1000, y: 0, width: 300, height: 40), panel: Rect(x: 0, y: 0, width: 3024, height: 1964))
    refused("rectangle offset") { _ = try rectangle.offset(d) }
    refused("rectangle ring") { _ = try rectangle.ring(inner: -1, outer: d) }
  }

  /// A circle of radius 20 and a stadium of radius 18: the inscribed radius is the offset the contour cannot take.
  @Test(arguments: [("circle", Shapes.circleHole, 20.0), ("stadium", Shapes.stadiumHole, 18.0)])
  func aHoleRefusesAnInwardOffsetAtOrPastItsRadius(_ name: String, _ points: [Point<PanelPixels>], _ radius: Double)
    throws
  {
    let c = try Shapes.holeContour(points)
    for method in OffsetMethod.allCases {
      for d in [-radius, -radius - 0.001, -radius - 5, -500] {
        do {
          _ = try c.offset(d, method: method)
          Issue.record("\(name) \(method) \(d): no error")
        } catch let e as NotchedError {
          #expect(e.code == .usage && e.message.contains("offset \(d)") && e.message.contains(c.profile.id))
        }
      }
      // just under the radius: a small loop, region on the left, nothing turned inside out
      let shape = try c.offset(-radius + 0.5, method: method)
      #expect(!shape.loops.isEmpty && area(shape.loops) > 0, "\(name) \(method)")
    }
    // the refusal covers every entry that takes offsets
    #expect(throws: NotchedError.self) { try c.offsets([-1, -radius - 1]) }
    #expect(throws: NotchedError.self) { try c.ring(inner: -radius - 1, outer: 2) }
    // outward and zero offsets are untouched
    for d in [0.0, 4, 30] { #expect(!(try c.offset(d).loops.isEmpty)) }
  }

  @Test func aTopEdgeContourKeepsItsInwardOffsets() throws {
    let c = try Shapes.contour(Shapes.shouldered)
    for d in [-8.0, -4, -1] { #expect(!(try c.offset(d).loops.isEmpty), "\(d)") }
  }
}
