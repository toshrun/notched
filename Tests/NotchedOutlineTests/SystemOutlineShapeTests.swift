import AppKit
import Notched
import NotchedCore
import NotchedDesign
import NotchedMac
import NotchedOutline
import NotchedProfiles
import NotchedTestSupport
import Testing

/// `ScreenShape` with the outline macOS reports, read through the stub seam from Apple's real path: it comes after
/// every profile and before the reported rectangle, and where it is missing or does not read nothing changes.
@MainActor
@Suite struct SystemOutlineShapeTests {
  /// A Mac17,2 at its native mode, keyed as the published hand fit is, reporting the fixture's notch.
  static func facts(
    reportedNotch: Rect<DisplayPoints>? = Rect(x: 663.5, y: 0, width: 185, height: 32),
    geometry: DisplayGeometry = ScreenOutlineReaderTests.native
  ) -> DisplayFacts {
    DisplayFacts(
      displayID: 1, isMain: true, isBuiltIn: true, name: "Built-in",
      key: ProfileKey(
        modelIdentifier: "Mac17,2", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41052),
      fingerprint: Fingerprint(reportedNotch: reportedNotch, scale: 2), geometry: geometry)
  }

  static func outline(geometry: DisplayGeometry = ScreenOutlineReaderTests.native) throws -> ScreenOutline {
    let stub = ScreenOutlineReaderTests.Stub(ScreenOutlineReaderTests.path(BezelPathFixture.elements))
    return try readScreenOutline(
      from: stub, frame: CGSize(width: 1512, height: 982), geometry: geometry, osBuild: BezelPathFixture.osBuild
    ).get()
  }

  static func shape(
    _ outline: ScreenOutline?, facts: DisplayFacts = facts(), allowSeed: Bool = false, seeds: [Profile] = [],
    published: [Profile] = []
  ) -> ScreenShape {
    ScreenShape(facts: facts, allowSeed: allowSeed, seeds: seeds, published: published, systemOutline: outline)
  }

  static func publishedFit() throws -> Profile {
    try #require(BundledProfiles.all.first { $0.key == facts().key && $0.status == .seed })
  }

  @Test func withNoProfileTheShapeFollowsTheOutlineCornersIncluded() throws {
    let outline = try Self.outline()
    let shape = Self.shape(outline)
    #expect(shape.trust == .systemReported)
    #expect(shape.cutout == .notch && shape.profileID == nil && shape.profileDigest == nil)
    let loop = try #require(shape.cutoutOutline().first)
    // every vertex off the top edge is on Apple's path, the notch's curves included
    for p in loop where p.y > 0.125 {
      let d = BezelPathFixture.distanceToPath(x: Double(p.x), y: Double(p.y))
      #expect(d < 0.01, "(\(p.x), \(p.y)) pt is \(d) pt off the path")
    }
    #expect(abs(Double(shape.safeAreaTop) - 32) < 0.01)
    // the reported rectangle's lower corners are square; the outline's are curved
    #expect(!loop.contains { abs($0.x - 663.5) < 2 && abs($0.y - 32) < 2 })
    // the four screen corners are the outline's: stated, the top ones round and close to its fit (71.21 px, n 4.03)
    #expect(shape.unmeasuredCorners.isEmpty)
    let visible = try #require(shape.visibleOutline().first)
    #expect(!visible.contains { hypot($0.x, $0.y) < 5 })
    #expect(visible.contains { abs($0.x) < 1e-9 && abs($0.y - 71.21 / 2) < 0.2 })
    #expect(visible.contains { abs($0.x - 1512) < 1e-9 && abs($0.y - 71.21 / 2) < 0.2 })
    // the bottom corners as the outline fitted them: square on this path
    #expect(outline.bottomRight.shape == .square && outline.bottomLeft.shape == .square)
    #expect(visible.contains { hypot($0.x - 1512, $0.y - 982) < 1e-9 })
  }

  @Test func anyProfileWinsOverTheOutline() throws {
    let outline = try Self.outline()
    let fit = try Self.publishedFit()
    var promoted = fit
    promoted.status = .measured
    let measured = try promoted.sealed()
    for (allowSeed, seeds, published) in [(true, [], [fit]), (true, [fit], []), (false, [], [measured])] {
      let shape = Self.shape(outline, allowSeed: allowSeed, seeds: seeds, published: published)
      #expect(shape == Self.shape(nil, allowSeed: allowSeed, seeds: seeds, published: published))
      #expect(shape.profileID == fit.id, "allowSeed \(allowSeed), \(seeds.count) seeds")
      #expect(shape.trust != .systemReported)
    }
  }

  @Test func withNoOutlineOrOneThatDoesNotReadTheAnswerIsTodays() throws {
    let today = Self.shape(nil)
    #expect(today.trust == .systemReported && today.unmeasuredCorners.count == 4)
    // the reader's own failures: no selector, and a path with no notch
    let rectangle = NSBezierPath(rect: NSRect(x: 0, y: 0, width: 1512, height: 982))
    for object in [ScreenOutlineReaderTests.NoSelector(), ScreenOutlineReaderTests.Stub(rectangle)] {
      let read = try? readScreenOutline(
        from: object, frame: CGSize(width: 1512, height: 982), geometry: ScreenOutlineReaderTests.native,
        osBuild: BezelPathFixture.osBuild
      ).get()
      #expect(read == nil)
      #expect(Self.shape(read) == today)
    }
  }

  @Test func anOutlineOfAnotherPanelOrADisplayWithNoNotchIsNotUsed() throws {
    let other = DisplayGeometry(
      panelWidth: 3456, panelHeight: 2234, framebufferWidth: 3456, framebufferHeight: 2234, pointWidth: 1512,
      pointHeight: 982)
    // read in the native mode, asked about a display whose panel is larger
    let larger = Self.facts(geometry: other)
    #expect(Self.shape(try Self.outline(), facts: larger) == Self.shape(nil, facts: larger))
    let noNotch = Self.facts(reportedNotch: nil)
    #expect(Self.shape(try Self.outline(), facts: noNotch) == Self.shape(nil, facts: noNotch))
  }
}
