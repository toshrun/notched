import Foundation
import Notched
import NotchedCore
import NotchedProfiles
import NotchedTestSupport
import Testing

#if canImport(QuartzCore)
  import QuartzCore
#endif

private let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()

/// The synthetic seed vector: a 368×64 px notch at x 1328 on a 3024×1964 panel, key Test1,1. Not a measurement.
private func syntheticSeed() throws -> Profile {
  try loadProfile(atPath: packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json").path)
}

/// `profile` promoted to `status` in memory and sealed again. For tests only: the geometry is the seed's.
private func promoted(_ profile: Profile, to status: ProfileStatus, error: Double) throws -> Profile {
  var p = profile
  p.id = "test-\(status.rawValue)-\(error)"
  p.status = status
  p.error = ProfileError(contourMax95Straight: error / 2, contourMax95Corner: error)
  p.measurements = [Measurement(method: .edgeIntegration, version: "0.0.0", date: "2026-11-04", contributor: "test")]
  p.evidenceDigest = SHA256.hash(Array("evidence".utf8)).prefixed
  return try p.sealed()
}

private let key = ProfileKey(
  modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41227)

/// 3024×1964 panel at 1512×982 pt, reporting a 184×32 pt notch at x 664 pt.
private let geometry = DisplayGeometry(
  panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
  pointHeight: 982)
private let reported = Rect<DisplayPoints>(x: 664, y: 0, width: 184, height: 32)

private func bounds(_ loops: [[CGPoint]]) -> CGRect? {
  let all = loops.flatMap { $0 }
  guard let first = all.first else { return nil }
  return all.reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
}

private func close(_ a: CGFloat, _ b: CGFloat, _ tolerance: CGFloat = 1e-6) -> Bool { abs(a - b) <= tolerance }

private func close(_ a: CGRect, _ b: CGRect, _ tolerance: CGFloat = 1e-6) -> Bool {
  close(a.minX, b.minX, tolerance) && close(a.minY, b.minY, tolerance) && close(a.width, b.width, tolerance)
    && close(a.height, b.height, tolerance)
}

@Suite struct ScreenShapeTests {
  /// A visual check of the profile in use, of every result, changes neither the trust nor the profile `ScreenShape`
  /// names.
  @Test func aVisualCheckChangesNothingAShapeSays() throws {
    let seed = try syntheticSeed()
    func shape() -> ScreenShape {
      ScreenShape(key: key, geometry: geometry, reportedNotch: reported, profiles: [seed], allowSeed: true)
    }
    let before = shape()
    let outlineBefore = before.visibleOutline()
    for result in VisualCheckResult.allCases {
      _ = try VisualCheck(
        of: seed, mode: .init(framebufferWidth: 3024, framebufferHeight: 1964, native: true, scale: 2), osBuild: "0A0",
        handle: "test", date: "2026-11-03", style: .crisp,
        segments: [VisualCheckEntry(segment: .topEdge, result: result)])
    }
    // a record that marks every segment as not fitting
    _ = try VisualCheck(
      of: seed, mode: .init(framebufferWidth: 3024, framebufferHeight: 1964, native: true, scale: 2), osBuild: "0A0",
      handle: "test", date: "2026-11-03", style: .crisp,
      segments: VisualCheckSegment.allCases.filter { $0 != .cutoutRing }.map {
        VisualCheckEntry(segment: $0, result: .doesNotFit)
      })
    let after = shape()
    #expect(
      after.visibleOutline() == outlineBefore && before.visibleOutline() == outlineBefore && !outlineBefore.isEmpty)
    #expect(after.trust == before.trust && after.profileID == before.profileID)
    #expect(after.profileDigest == before.profileDigest && after.profileDigest == seed.digest)
    #expect(after.cutout == before.cutout && after.unmeasuredCorners == before.unmeasuredCorners)
  }

  @Test func withoutAProfileTheShapeIsTheReportedRectangleInPoints() throws {
    let shape = ScreenShape(key: key, geometry: geometry, reportedNotch: reported, profiles: [], allowSeed: true)
    #expect(shape.cutout == .notch)
    #expect(shape.trust == .systemReported)
    #expect(shape.profileID == nil && shape.profileDigest == nil)
    #expect(shape.size == CGSize(width: 1512, height: 982))
    let box = try #require(bounds(shape.cutoutOutline()))
    #expect(close(box, CGRect(x: 664, y: 0, width: 184, height: 32)))
    // AppKit global coordinates: y up from the bottom of a 982 pt screen
    #expect(close(shape.cutoutRect, CGRect(x: 664, y: 950, width: 184, height: 32)))
  }

  @Test func aCoverageSizeBeyondTheLimitsIsEmptyNotAllocated() {
    let shape = ScreenShape(key: key, geometry: geometry, reportedNotch: reported, profiles: [], allowSeed: true)
    for (w, h) in [(0, 10), (10, 0), (-1, 10), (10, -5), (16385, 10), (10, 16385), (Int.max, Int.max), (Int.max, 2)] {
      #expect(shape.coverageAlpha(width: w, height: h).isEmpty, "\(w)x\(h)")
    }
    #expect(shape.coverageAlpha(width: 16, height: 16).count == 256)
  }

  @Test func noReportedNotchIsNoCutoutAndEmptyGeometry() {
    let shape = ScreenShape(key: key, geometry: geometry, reportedNotch: nil, profiles: [], allowSeed: true)
    #expect(shape.cutout == .none && shape.trust == .systemReported)
    #expect(shape.cutoutOutline().isEmpty && shape.cutoutRect == .zero)
    #expect(shape.coverageAlpha(width: 30, height: 20).allSatisfy { $0 == 0 })
  }

  @Test func aSeedGivesTheOutlineOnlyWhenAllowedAndIsLabelledSeed() throws {
    let seed = try syntheticSeed()
    let allowed = ScreenShape(key: key, geometry: geometry, reportedNotch: reported, profiles: [seed], allowSeed: true)
    #expect(allowed.trust == .seed && allowed.profileID == seed.id && allowed.profileDigest == seed.digest)
    let refused = ScreenShape(key: key, geometry: geometry, reportedNotch: reported, profiles: [seed], allowSeed: false)
    #expect(refused.trust == .systemReported && refused.profileID == nil)
  }

  @Test func aMeasuredProfileBeatsASeedAndCarriesItsError() throws {
    let seed = try syntheticSeed()
    let measured = try promoted(seed, to: .measured, error: 0.4)
    let shape = ScreenShape(
      key: key, geometry: geometry, reportedNotch: reported, profiles: [seed, measured], allowSeed: true)
    #expect(shape.trust == .measured(errorPixels: 0.4))
    #expect(shape.profileID == measured.id)
  }

  /// A later hand fit of the same display that disagrees, added beside the published one with the entry `receive`
  /// writes, changes nothing `ScreenShape` returns; without the entry the later one would be used, as the date
  /// decided before.
  @Test func aLaterHandFitThatDisagreesKeepsTheShape() throws {
    let a = try syntheticSeed()
    let b = try movedOutward(a, by: 3, id: "test-later-hand-fit", date: "2026-12-01") { $0.kind == .corner }
    func shape(_ profiles: [Profile], _ preferred: Set<String>) -> ScreenShape {
      ScreenShape(
        key: key, geometry: geometry, reportedNotch: reported, profiles: profiles, allowSeed: true,
        preferred: preferred)
    }
    let before = shape([a], [])
    let after = shape([a, b], [a.id])
    #expect(after.profileID == a.id && after.profileDigest == a.digest && after.trust == before.trust)
    #expect(after.visibleOutline() == before.visibleOutline() && !before.visibleOutline().isEmpty)
    #expect(after.cutoutOutline() == before.cutoutOutline())
    let unguarded = shape([a, b], [])
    #expect(unguarded.profileID == b.id && unguarded.cutoutOutline() != before.cutoutOutline())
    let model = ScreenShape.answer(
      identifier: key.modelIdentifier, mode: nil, allowSeed: true, published: [a, b], catalogue: nil,
      preferred: [a.id])
    #expect(model.shape?.profileID == a.id)
  }

  @Test func trustIsOrdered() {
    #expect(ScreenShape.Trust.systemReported < .seed)
    #expect(ScreenShape.Trust.seed < .measured(errorPixels: 5))
    #expect(ScreenShape.Trust.measured(errorPixels: 2) < .measured(errorPixels: 0.5))
  }

  @Test func anOutsetGrowsTheOutlineByThatManyPoints() throws {
    let shape = ScreenShape(key: key, geometry: geometry, reportedNotch: reported, profiles: [], allowSeed: true)
    let base = try #require(bounds(shape.cutoutOutline()))
    let grown = try #require(bounds(shape.cutoutOutline(outset: 3)))
    #expect(close(grown, CGRect(x: base.minX - 3, y: grown.minY, width: base.width + 6, height: grown.height), 0.01))
    #expect(close(grown.maxY, base.maxY + 3, 0.01))
    #expect(!shape.cutoutRingOutline(inner: 3, outer: 7).isEmpty)
  }

  @Test func coverageOfTheReportedRectangleIsItsArea() {
    let shape = ScreenShape(key: key, geometry: geometry, reportedNotch: reported, profiles: [], allowSeed: true)
    let alpha = shape.coverageAlpha(width: 3024, height: 1964)
    #expect(alpha.count == 3024 * 1964)
    let total = alpha.reduce(0) { $0 + Int($1) }
    let expected: Int = 368 * 64 * 255
    #expect(total == expected)
    let inside = alpha[10 * 3024 + 1400]
    let outside = alpha[10 * 3024 + 100]
    #expect(inside == 255 && outside == 0)
  }

  @Test func coverageOfAProfileFollowsItsRaster() throws {
    let seed = try syntheticSeed()
    let shape = ScreenShape(key: key, geometry: geometry, reportedNotch: reported, profiles: [seed], allowSeed: true)
    let alpha = shape.coverageAlpha(width: 1512, height: 982)
    let covered = Double(alpha.reduce(0) { $0 + Int($1) }) / 255
    let rectangle: Double = 368 * 64 / 4
    #expect(covered > rectangle * 0.8, "\(covered)")
    #expect(covered < rectangle * 1.05, "\(covered)")
  }

  @Test func aPublishedModelIsFoundWithoutAScreen() throws {
    let profile = try #require(BundledProfiles.all.first { $0.key.modelIdentifier == "Mac17,2" })
    let shape = try #require(ScreenShape.model(identifier: "Mac17,2").shape)
    #expect(shape.cutout == .notch && shape.profileID == profile.id)
    #expect(shape.trust == (profile.status == .seed ? .seed : shape.trust))
    #expect(shape.size == CGSize(width: 1512, height: 982))
    let scaled = try #require(ScreenShape.model(identifier: "Mac17,2", mode: CGSize(width: 3456, height: 2234)).shape)
    #expect(scaled.size == CGSize(width: 1728, height: 1117))
    #expect(!scaled.cutoutOutline().isEmpty)
  }

  /// A published hand fit answers with seeds off as with them on: `allowSeed` says whether seeds saved on a Mac count,
  /// and `model` reads none.
  @Test func aPublishedHandFitAnswersWithSeedsOff() throws {
    let fit = try #require(BundledProfiles.all.first { $0.key.modelIdentifier == "Mac17,2" && $0.status == .seed })
    let off = try #require(ScreenShape.model(identifier: "Mac17,2", allowSeed: false).shape)
    #expect(off.cutout == .notch && off.profileID == fit.id && off.profileDigest == fit.digest && off.trust == .seed)
    #expect(off == ScreenShape.model(identifier: "Mac17,2", allowSeed: true).shape)
    // any seed among the published profiles given counts as published, not only one shipped with Notched
    let seed = try syntheticSeed()
    let given = try #require(answer("Test1,1", [seed], nil, seeds: false).shape)
    #expect(given.profileID == seed.id && given.trust == .seed)
  }

  private func catalogue(_ expected: CutoutKind?) -> ModelCatalogue {
    let source = ModelCatalogue.Source(
      id: "s1", publisher: "P", title: "T", dated: nil, read: "2026-12-01", supports: "x", url: "https://example.com")
    return ModelCatalogue(
      sources: [source],
      models: [
        ModelCatalogue.Model(
          modelIdentifier: "Test1,1", name: "One", identifierSources: ["s1"],
          expectedCutout: expected.map { .init(kind: $0, sources: ["s1"]) })
      ])
  }

  @Test func aModelTheCatalogueStatesHasNoCutoutIsNoneAndMeasured() {
    let shape = ScreenShape(
      key: key, geometry: geometry, reportedNotch: nil, profiles: [], allowSeed: true, catalogue: catalogue(.noCutout))
    #expect(shape.cutout == .none && shape.trust == .measured(errorPixels: 0))
    #expect(!shape.hasCutout && shape.safeAreaTop == 0)
    #expect(shape.profileID == nil && shape.cutoutOutline().isEmpty)
  }

  @Test func noStatementKeepsNoCutoutSystemReported() {
    for expected in [nil, CutoutKind.notch] {
      let shape = ScreenShape(
        key: key, geometry: geometry, reportedNotch: nil, profiles: [], allowSeed: true, catalogue: catalogue(expected))
      #expect(shape.cutout == .none && shape.trust == .systemReported && shape.safeAreaTop == 0)
    }
  }

  /// A catalogue that states a hole for the model, and macOS reporting a rectangle: the outline, trust, and kind are
  /// those of no catalogue. The stated kind shapes nothing.
  @Test func aStatedHoleChangesNothingOfTheOutlineOfAReportedRectangle() {
    let plain = ScreenShape(
      key: key, geometry: geometry, reportedNotch: reported, profiles: [], allowSeed: true, catalogue: nil)
    let stated = ScreenShape(
      key: key, geometry: geometry, reportedNotch: reported, profiles: [], allowSeed: true, catalogue: catalogue(.hole))
    #expect(stated.cutout == .notch && stated.trust == .systemReported)
    #expect(stated.cutout == plain.cutout && stated.trust == plain.trust && stated.safeAreaTop == plain.safeAreaTop)
    #expect(stated.cutoutOutline() == plain.cutoutOutline() && !stated.cutoutOutline().isEmpty)
    #expect(stated.cutoutRect == plain.cutoutRect)
  }

  @Test func aReportedNotchBeatsTheCatalogueAndHasASafeArea() {
    let shape = ScreenShape(
      key: key, geometry: geometry, reportedNotch: reported, profiles: [], allowSeed: true,
      catalogue: catalogue(.noCutout))
    #expect(shape.hasCutout && shape.trust == .systemReported)
    #expect(close(shape.safeAreaTop, 32))
  }

  @Test func aModelNobodyListsIsAnUnknownModel() {
    #expect(ScreenShape.model(identifier: "Nope1,1") == .unknownModel)
  }

  /// A mode with a side not finite, below 1 or above `maximumRasterSide` is `unknownModel`, and nil through the
  /// deprecated form, for a model that has a shape with a usable mode.
  @Test(arguments: [
    CGSize(width: Double.nan, height: 1964), CGSize(width: 3024, height: Double.infinity),
    CGSize(width: 0, height: 1964),
    CGSize(width: 3024, height: -1), CGSize(width: 16385, height: 1964), CGSize(width: 3024, height: -Double.infinity),
  ])
  func anUnusableModeIsAnUnknownModel(mode: CGSize) {
    #expect(ScreenShape.model(identifier: "Mac17,2", mode: mode) == .unknownModel)
    #expect(ScreenShape.model(identifier: "Mac17,2", mode: CGSize(width: 3024, height: 1964)).shape != nil)
    #expect(ScreenShape.model(identifier: "Mac17,2", mode: CGSize(width: 16384, height: 1)).shape != nil)
    #expect(legacy("Mac17,2", mode) == nil)
  }

  @available(*, deprecated)
  private func legacy(_ id: String, _ mode: CGSize) -> ScreenShape? { ScreenShape.model(id, mode: mode) }

  /// A catalogued model with a stated kind and no profile is `noProfile`; one whose cut-out nobody recorded is
  /// `cutoutUnknown`; a model stated to have none is a shape, not a missing profile.
  @Test func aCataloguedModelWithoutAProfileSaysWhy() throws {
    let catalogue = try #require(BundledCatalogue.catalogue)
    let profiled = Set(BundledProfiles.all.map(\.key.modelIdentifier))
    var seen = Set<String>()
    for row in catalogue.models where !profiled.contains(row.modelIdentifier) {
      let answer = ScreenShape.model(identifier: row.modelIdentifier, allowSeed: false)
      if let kind = row.expectedCutout?.kind {
        if kind == .noCutout {
          #expect(answer.shape?.cutout == ScreenShape.Cutout.none, "\(row.modelIdentifier)")
          seen.insert("none")
        } else {
          #expect(answer == .noProfile, "\(row.modelIdentifier)")
          seen.insert("noProfile")
        }
      } else {
        #expect(answer == .cutoutUnknown, "\(row.modelIdentifier)")
        seen.insert("unknown")
      }
    }
    #expect(seen.contains("none") && seen.contains("unknown"), "the catalogue has stated and unrecorded models")
  }

  @Test func theDeprecatedCallStillReturnsTheShapeOrNil() throws {
    #expect(ScreenShape.model("Nope1,1") == nil)
    #expect(ScreenShape.model("Mac17,2") == ScreenShape.model(identifier: "Mac17,2").shape)
    // with seeds off too: the published hand fit
    #expect(ScreenShape.model("Mac17,2", allowSeed: false) == ScreenShape.model(identifier: "Mac17,2").shape)
  }

  // MARK: answers without a shape

  private func catalogued(_ expected: CutoutKind?, panel: Bool = true) -> ModelCatalogue {
    let source = ModelCatalogue.Source(
      id: "s1", publisher: "P", title: "T", dated: nil, read: "2026-12-01", supports: "x", url: "https://example.com")
    return ModelCatalogue(
      sources: [source],
      models: [
        ModelCatalogue.Model(
          modelIdentifier: "Test1,1", name: "One", identifierSources: ["s1"],
          panel: panel ? .init(width: 3024, height: 1964, sources: ["s1"]) : nil,
          expectedCutout: expected.map { .init(kind: $0, sources: ["s1"]) })
      ])
  }

  private func answer(_ id: String, _ profiles: [Profile], _ catalogue: ModelCatalogue?, seeds: Bool = true)
    -> ScreenShape.ModelAnswer
  {
    ScreenShape.answer(identifier: id, mode: nil, allowSeed: seeds, published: profiles, catalogue: catalogue)
  }

  @Test func aPublishedNoneProfileMakesTheCutoutKnown() throws {
    let none = try loadProfile(
      atPath: packageRoot.appendingPathComponent("vectors/schema-0.5/profile-synthetic-none.json").path)
    let id = none.key.modelIdentifier
    // nothing in the catalogue states it, and the profile still answers: `none`, never unknown
    let measured = try promoted(none, to: .measured, error: 0.4)
    #expect(answer(id, [measured], nil).shape?.cutout == ScreenShape.Cutout.none)
    // a profile that cannot be used (one at `reported`, below `seed`) leaves the cut-out recorded: no profile, not
    // unknown
    #expect(none.status == .reported)
    #expect(answer(id, [none], catalogued(nil), seeds: false) != .cutoutUnknown)
    #expect(answer(id, [none], catalogued(nil), seeds: false) == .noProfile)
    // a published seed states the absence with seeds off too, at seed trust
    var seed = none
    seed.status = .seed
    let stated = try #require(answer(id, [seed], catalogued(nil), seeds: false).shape)
    #expect(stated.cutout == ScreenShape.Cutout.none && stated.trust == .seed && stated.profileID == none.id)
  }

  /// A seed that states the absence answers, but never as a measurement: seed trust stays seed.
  @Test func aSeedNoneProfileKeepsSeedTrust() throws {
    var none = try loadProfile(
      atPath: packageRoot.appendingPathComponent("vectors/schema-0.5/profile-synthetic-none.json").path)
    none.status = .seed
    let id = none.key.modelIdentifier
    let shape = try #require(answer(id, [none], nil, seeds: true).shape)
    #expect(shape.cutout == ScreenShape.Cutout.none && shape.trust == .seed)
    let direct = ScreenShape(
      key: none.key, geometry: geometry, reportedNotch: nil, profiles: [none], allowSeed: true, catalogue: nil)
    #expect(direct.trust == .seed)
  }

  /// The deprecated call returns nil, as before, for a model whose only usable profile states no cut-out; a model the
  /// catalogue states has none keeps its shape.
  @Test func theDeprecatedCallIsNilForAModelOnlyANoneProfileStates() throws {
    let none = try loadProfile(
      atPath: packageRoot.appendingPathComponent("vectors/schema-0.5/profile-synthetic-none.json").path)
    let measured = try promoted(none, to: .measured, error: 0.4)
    let id = measured.key.modelIdentifier
    let stated = answer(id, [measured], nil)
    #expect(stated.shape?.cutout == ScreenShape.Cutout.none)
    #expect(ScreenShape.legacyShape(of: stated) == nil)
    #expect(ScreenShape.legacyShape(of: answer("Test1,1", [], catalogued(.noCutout))) != nil)
    #expect(ScreenShape.legacyShape(of: .noProfile) == nil)
  }

  @Test func aStatedAbsenceWithNoPanelIsNotAnUnmeasuredCutout() {
    let withPanel = answer("Test1,1", [], catalogued(.noCutout))
    #expect(withPanel.shape?.cutout == ScreenShape.Cutout.none)
    #expect(answer("Test1,1", [], catalogued(.noCutout, panel: false)) == .noProfile)
  }

  @Test func aProfiledModelNobodyCataloguedIsNotUnknown() throws {
    var reported = try syntheticSeed()
    reported.status = .reported
    #expect(answer("Test1,1", [reported], nil, seeds: false) == .noProfile)
    #expect(answer("Test1,1", [], nil) == .unknownModel)
    #expect(answer("Test1,1", [], catalogued(nil)) == .cutoutUnknown)
    #expect(answer("Test1,1", [], catalogued(.notch)) == .noProfile)
  }
}

/// An outset or ring distance no panel can hold gives the empty form, and never traps, on a notch profile and on the
/// reported rectangle, and on each form of the Mac API.
@Suite struct OversizedDistanceTests {
  static let beyond: [CGFloat] = [
    1e6, -1e6, 1e10, -1e10, 1e19, -1e19, 1e308, -1e308, .infinity, -.infinity, .nan,
  ]

  /// A notch from a profile (the synthetic seed) and one from the reported rectangle alone.
  private func shapes() throws -> [(String, ScreenShape)] {
    let seed = try syntheticSeed()
    return [
      (
        "profile", ScreenShape(key: key, geometry: geometry, reportedNotch: reported, profiles: [seed], allowSeed: true)
      ),
      ("rectangle", ScreenShape(key: key, geometry: geometry, reportedNotch: reported, profiles: [], allowSeed: true)),
    ]
  }

  @Test func theShapesAreTheKindsTheTestsNeed() throws {
    let all = try shapes()
    #expect(all[0].1.trust == .seed && all[1].1.trust == .systemReported)
    for (name, shape) in all { #expect(!shape.cutoutOutline().isEmpty, "\(name) has an outline at outset 0") }
  }

  @Test(arguments: beyond) func anOutsetBeyondThePanelGivesNoOutline(_ outset: CGFloat) throws {
    for (name, shape) in try shapes() {
      #expect(shape.cutoutOutline(outset: outset).isEmpty, "\(name) outset \(outset)")
    }
  }

  @Test(arguments: beyond) func aRingDistanceBeyondThePanelGivesNoRing(_ d: CGFloat) throws {
    for (name, shape) in try shapes() {
      #expect(shape.cutoutRingOutline(inner: -1, outer: d).isEmpty, "\(name) outer \(d)")
      #expect(shape.cutoutRingOutline(inner: d, outer: 5).isEmpty, "\(name) inner \(d)")
      #expect(shape.cutoutRingOutline(inner: d, outer: d).isEmpty, "\(name) both \(d)")
    }
  }

  @Test func aRingWithinThePanelIsStillMade() throws {
    for (name, shape) in try shapes() {
      #expect(!shape.cutoutRingOutline(inner: 2, outer: 6).isEmpty, "\(name)")
    }
  }

  #if canImport(AppKit)
    @Test(arguments: beyond) func theMacFormsGiveAnEmptyPathAndNeverTrap(_ d: CGFloat) throws {
      for (name, shape) in try shapes() {
        #expect(shape.notchPath(outset: d).isEmpty, "\(name) notchPath \(d)")
        #expect(shape.notchRing(inner: -1, outer: d).isEmpty, "\(name) notchRing outer \(d)")
        #expect(shape.notchRing(inner: d, outer: 5).isEmpty, "\(name) notchRing inner \(d)")
        #expect(shape.cutoutLayer(outset: d).path?.isEmpty == true, "\(name) cutoutLayer \(d)")
      }
    }

    @Test func theMacFormsStillDrawAWithinReachDistance() throws {
      for (name, shape) in try shapes() {
        #expect(!shape.notchPath(outset: 3).isEmpty, "\(name)")
        #expect(!shape.notchRing(inner: 2, outer: 6).isEmpty, "\(name)")
        #expect(shape.cutoutLayer(outset: 3).path?.isEmpty == false, "\(name)")
      }
    }
  #endif
}
