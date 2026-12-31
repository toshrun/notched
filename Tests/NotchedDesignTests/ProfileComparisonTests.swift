import Foundation
import NotchedCore
import NotchedDesign
import NotchedTestSupport
import Testing

private let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()

/// The published hand fit: a notch with lower corners and shoulders on both sides. Immutable, as every published
/// profile is.
func handFit() throws -> Profile {
  try loadProfile(
    atPath: packageRoot.appendingPathComponent(
      "Sources/NotchedProfiles/Profiles/Mac17,2-3024x1964-hand-fit-2026-11-07.json"
    ).path)
}

private func lowerCorner(_ side: CurveSegment.Side) -> (CurveSegment) -> Bool {
  { $0.kind == .corner && $0.side == side }
}

@Suite struct ProfileComparisonTests {
  /// Two outlines 1 px apart everywhere agree: two units of one model differ by about a pixel.
  @Test func onePixelApartAgrees() throws {
    let a = try handFit()
    let b = try movedOutward(a, by: 1, id: "test-one-pixel", bump: false)
    let c = try compareProfiles(a, b)
    #expect(c.maxDistance > 0.9 && c.maxDistance < 1.2, "\(c.maxDistance)")
    #expect(c.agrees)
    #expect(c.json["agrees"] == .bool(true))
    #expect(c.text.hasPrefix("agrees: "), "\(c.text)")
  }

  /// Two outlines 3 px apart at one lower corner disagree, and the comparison names that corner, on either side.
  @Test(arguments: [CurveSegment.Side.left, .right])
  func threePixelsAtOneCornerDisagreeAndNameIt(_ side: CurveSegment.Side) throws {
    let a = try handFit()
    let b = try movedOutward(a, by: 3, id: "test-three-pixels", where: lowerCorner(side))
    // the corner moved is on the side named, by position, so a swapped name is caught
    let centre = (a.polygon.map(\.x).min()! + a.polygon.map(\.x).max()!) / 2
    #expect((try meanX(of: a, where: lowerCorner(side)) < centre) == (side == .left))
    let c = try compareProfiles(a, b)
    #expect(c.maxDistance > 2.8 && c.maxDistance < 3.1, "\(c.maxDistance)")
    #expect(!c.agrees)
    #expect(c.location == "\(side.rawValue) lower corner")
    #expect(c.json["where"] == .string("\(side.rawValue) lower corner"))
    #expect(c.text.hasPrefix("disagrees: largest distance "), "\(c.text)")
    #expect(c.text.contains("at the \(side.rawValue) lower corner"), "\(c.text)")
  }

  /// 1.5 px is the line: 1.4 px at a corner agrees, 1.7 px does not.
  @Test func theToleranceIsOneAndAHalfPixels() throws {
    #expect(ProfileComparison.agreementTolerance == 1.5)
    let a = try handFit()
    let near = try compareProfiles(a, movedOutward(a, by: 1.4, id: "test-near", where: lowerCorner(.left)))
    let far = try compareProfiles(a, movedOutward(a, by: 1.7, id: "test-far", where: lowerCorner(.left)))
    #expect(near.maxDistance < 1.5 && far.maxDistance > 1.5, "\(near.maxDistance) \(far.maxDistance)")
    #expect(near.agrees && !far.agrees)
  }

  /// Width, height, the lower corners and shoulders, and the screen corners are each profile's figure and the
  /// candidate's minus the reference's; a screen corner only one states is nil.
  @Test func theFiguresAreTheDifferences() throws {
    var a = try handFit()
    a.panel = PanelConstruction(
      corners: PanelCorners(topLeft: .circular(radius: 20), bottomLeft: .circular(radius: 30)))
    a = try a.sealed()
    var b = try movedOutward(a, by: 1, id: "test-wider", bump: false)
    b.panel = PanelConstruction(corners: PanelCorners(topLeft: .circular(radius: 22)))
    b = try b.sealed()
    let c = try compareProfiles(a, b)
    // the top edge does not move, so the box keeps its width; the bottom moves down by 1 px
    #expect(abs(c.width.difference) < 0.05, "\(c.width)")
    #expect(abs(c.height.difference - 1) < 0.05, "\(c.height)")
    #expect(c.width.reference == 390 && c.height.reference == 64)
    for figure in c.lowerCorners + c.shoulders {
      let f = try #require(figure.figure, "\(figure.name)")
      #expect(f.reference > 5 && f.candidate > 5, "\(figure.name) \(f)")
    }
    #expect(c.lowerCorners.map(\.name) == ["left", "right"] && c.shoulders.map(\.name) == ["left", "right"])
    // a convex corner grows when its outline moves out
    #expect(c.lowerCorners.allSatisfy { $0.figure!.difference > 0.5 })
    // the right half moved 2 px right: the box is 2 px wider
    var wider = a
    let centre = 1512.0
    wider.contour = a.contour.map { $0.x > centre ? ContourVertex(x: $0.x + 2, y: $0.y, sigma: $0.sigma) : $0 }
    wider.id = "test-two-wider"
    let w = try compareProfiles(a, wider.sealed())
    #expect(abs(w.width.difference - 2) < 1e-9 && w.height.difference == 0, "\(w.width) \(w.height)")
    let top = try #require(c.screenCorners.first { $0.name == "topLeft" }?.figure)
    #expect(top.reference == 20 && top.candidate == 22 && top.difference == 2)
    #expect(c.screenCorners.first { $0.name == "bottomLeft" }?.figure == nil)
    #expect(c.json["screenCorners"]?["bottomLeft"] == .null)
    #expect(c.json["screenCorners"]?["topLeft"]?["difference"] == .number(2))
  }

  /// The same outline is 0 px from itself, with no place named.
  @Test func anOutlineAgreesWithItself() throws {
    let a = try handFit()
    let c = try compareProfiles(a, a)
    #expect(c.maxDistance < 1e-9 && c.at == nil && c.location == nil && c.agrees)
  }

  /// Two displays are not compared: a usage error names both.
  @Test func twoDisplaysAreRefused() throws {
    let a = try handFit()
    var b = a
    b.key.modelIdentifier = "Test1,1"
    b.id = "test-other-display"
    b = try b.sealed()
    #expect(throws: NotchedError.self) { try compareProfiles(a, b) }
    do {
      _ = try compareProfiles(a, b)
    } catch let e as NotchedError {
      #expect(e.code == .usage)
      #expect(e.message.contains("Mac17,2") && e.message.contains("Test1,1"), "\(e.message)")
    }
  }

  /// `farthestPoint` gives `hausdorff`'s distance and the sample that reaches it, from either loop.
  @Test func farthestPointIsWhereHausdorffIsReached() {
    let square: Loop<PanelPixels> = [.init(x: 0, y: 0), .init(x: 10, y: 0), .init(x: 10, y: 10), .init(x: 0, y: 10)]
    let poked: Loop<PanelPixels> = [
      .init(x: 0, y: 0), .init(x: 10, y: 0), .init(x: 13, y: 5), .init(x: 10, y: 10), .init(x: 0, y: 10),
    ]
    for (a, b) in [(square, poked), (poked, square)] {
      let far = farthestPoint([a], [b])
      #expect(far.distance == hausdorff([a], [b]))
      #expect(abs(far.distance - 3) < 1e-9)
      #expect(far.point == Point(x: 13, y: 5))
    }
    #expect(farthestPoint([square], [square]).point == nil)
  }
}

@Suite struct PreferredProblemsTests {
  /// Two published profiles of one display at the same status need an entry: the date no longer decides.
  @Test func equalStatusNeedsAnEntry() throws {
    let a = try handFit()
    let b = try movedOutward(a, by: 0.5, id: "test-second-seed", where: lowerCorner(.left))
    let problems = try preferredProblems(published: [a, b], preferred: [])
    #expect(problems.count == 1)
    #expect(problems.first?.contains("at status seed and no entry in preferred.json") == true, "\(problems)")
    #expect(try preferredProblems(published: [a, b], preferred: [a.id]).isEmpty)
    #expect(try preferredProblems(published: [a, b], preferred: [b.id]).isEmpty)
  }

  /// A more trusted profile that disagrees with one already published needs an entry, and the problem names where.
  @Test func aDisagreeingPairNeedsAnEntry() throws {
    let a = try handFit()
    let b = try movedOutward(a, by: 3, id: "test-measured", status: .measured, where: lowerCorner(.right))
    let problems = try preferredProblems(published: [a, b], preferred: [])
    #expect(problems.count == 1)
    #expect(problems.first?.contains("disagree by") == true, "\(problems)")
    #expect(problems.first?.contains("at the right lower corner") == true, "\(problems)")
    #expect(try preferredProblems(published: [a, b], preferred: [a.id]).isEmpty)
  }

  /// A more trusted profile that agrees needs no entry: its status decides.
  @Test func anAgreeingMoreTrustedOneNeedsNone() throws {
    let a = try handFit()
    let b = try movedOutward(a, by: 1, id: "test-measured", status: .measured, where: lowerCorner(.right))
    #expect(try !needsPreferredEntry(a, b))
    #expect(try preferredProblems(published: [a, b], preferred: []).isEmpty)
  }

  /// An entry that names no published profile is a problem, and so is a second entry for one display.
  @Test func anEntryNamingNoFileIsAProblem() throws {
    let a = try handFit()
    let problems = try preferredProblems(published: [a], preferred: ["test-missing"])
    #expect(problems == ["preferred.json names test-missing, which is not a published profile"])
  }

  @Test func twoEntriesForOneDisplayAreAProblem() throws {
    let a = try handFit()
    let b = try movedOutward(a, by: 3, id: "test-measured", status: .measured, where: lowerCorner(.right))
    let problems = try preferredProblems(published: [a, b], preferred: [a.id, b.id])
    #expect(problems.count == 1 && problems.first?.contains("two profiles of display Mac17,2") == true, "\(problems)")
  }
}
