import Foundation
import NotchedCore
import NotchedDesign
import NotchedTestSupport
import Testing

@testable import NotchFitCore

/// A fit that starts from the display outline macOS reports (the Pro's real path, Apple's element dump; see BezelPathFixture).
@Suite struct OutlineStartTests {
  static func outline(_ elements: [BezelPathElement] = BezelPathFixture.elements) throws -> ScreenOutline {
    try ScreenOutline.read(
      elements: elements, frame: BezelPathFixture.frame, panelScale: BezelPathFixture.panelScale,
      osBuild: BezelPathFixture.osBuild
    ).get()
  }

  static let frame = (width: 1512.0, height: 982.0)

  static func start(_ outline: ScreenOutline) -> HandFit {
    HandFit.start(outline: outline, panelWidth: 3024, panelHeight: 1964)
  }

  static func session(_ outline: ScreenOutline, source: Bool = true) -> FitSession {
    let f = start(outline)
    return FitSession(
      reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: f, replacesSeed: false,
      outlineSource: source ? outline.source : nil)
  }

  // MARK: the start values

  @Test func theStartIsTheOutlinesNotchInWholePixels() throws {
    let o = try Self.outline()
    let f = Self.start(o)
    #expect(f.sides == .mirrored)
    #expect(f.halfWidth == 185 && f.depth == 64)
    #expect(f.left == 1327 && f.right == 1697)
    // the fit of the real path: lower corners R 23.5, n 2.36; shoulders R 16.7, n 3.70; radii in whole pixels, so
    // within half a pixel of the fit, and exponents in tenths
    #expect(abs(f.cornerX - o.rightLowerCorner.shape.radius) <= 0.5 && f.cornerX == f.cornerY && f.circular)
    #expect(abs(f.shoulder - o.rightShoulder.shape.radius) <= 0.5)
    #expect(f.cornerX == 24 && f.shoulder == 17)
    #expect(f.exponent == 2.4 && f.shoulderExponent == 3.7)
  }

  /// A piece fitted as a circle starts round, whatever the exponent range says.
  @Test func aFitStartedWithoutTheOutlineHasRoundShoulders() {
    let f = HandFit.start(
      panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
    #expect(f.shoulderExponent == 2 && f.exponent == 2)
  }

  @Test func theStartSitsInsideTheLimits() throws {
    let f = Self.start(try Self.outline())
    #expect(f.shoulder <= f.maximumShoulder && f.cornerX <= f.maximumCircularCorner)
    #expect(f.halfWidth <= f.maximumHalfWidth && f.depth <= f.maximumDepth)
  }

  /// Notch pieces that differ start with the sides apart, each with its own edge.
  @Test func aNotchOffTheCentreLineStartsApart() throws {
    func shift(_ p: BezelPoint) -> BezelPoint { p.x > 600 && p.x < 900 ? BezelPoint(x: p.x + 3, y: p.y) : p }
    let moved: [BezelPathElement] = BezelPathFixture.elements.map {
      switch $0 {
      case .move(let p): .move(shift(p))
      case .line(let p): .line(shift(p))
      case .curve(let a, let b, let c): .curve(control1: shift(a), control2: shift(b), end: shift(c))
      case .close: .close
      }
    }
    let o = try Self.outline(moved)
    let f = Self.start(o)
    #expect(f.sides == .apart)
    #expect(abs(f.left - 1333) < 1 && abs(f.right - 1703) < 1, "\(f.left) \(f.right)")
    #expect(f.exponent == 2.4)
  }

  // MARK: the stages

  @Test func theDetailStageGoesWhenTheCornersComeFromTheOutline() throws {
    let o = try Self.outline()
    var s = Self.session(o)
    #expect(s.startedFromOutline)
    #expect(s.hud.stages.map(\.title) == ["Box", "Corners", "Shoulders", "Review"])
    for _ in 0..<3 { _ = s.press(.lock) }
    #expect(s.stage == .review)
    #expect(s.press(.refine) == .none && s.stage == .review, "D does nothing in Review")
    #expect(!s.hud.keys.contains { $0.keys == "D" })
    #expect(s.press(.lock) == .save)
  }

  @Test func theDetailStageStaysWhenThereIsNoOutline() throws {
    let o = try Self.outline()
    var s = Self.session(o, source: false)
    #expect(!s.startedFromOutline)
    #expect(s.hud.stages.map(\.title) == ["Box", "Corners", "Shoulders", "Review", "Detail"])
    for _ in 0..<3 { _ = s.press(.lock) }
    #expect(s.press(.refine) == .none && s.stage == .detail)
    #expect(Stage.sequence(for: .notch, fromOutline: false).count == 5)
    #expect(Stage.sequence(for: .notch, fromOutline: true) == [.box, .corners, .shoulders, .review])
    #expect(Stage.sequence(for: .hole, fromOutline: true) == Stage.sequence(for: .hole))
  }

  @Test func theBoxStageSaysWhereTheStartCameFrom() throws {
    let s = Self.session(try Self.outline())
    #expect(s.hud.detail.hasPrefix("start: the display outline macOS reports"), "\(s.hud.detail)")
    #expect(s.reviewStatusLine == FitSession.outlineReviewStatus)
    #expect(Self.session(try Self.outline(), source: false).reviewStatusLine == FitSession.reviewStatus)
  }

  // MARK: the saved seed

  @Test func theSeedRecordsWhereTheStartCameFrom() throws {
    let o = try Self.outline()
    let s = Self.session(o)
    let p = try s.profile(
      key: ProfileKey(
        modelIdentifier: "Mac17,2", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41230),
      fingerprint: Fingerprint(reportedNotch: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2), date: "2026-12-21",
      contributor: "tester")
    #expect(p.schema == "0.6" && p.status == .seed && p.scope == .device)
    #expect(p.measurements.map(\.method) == [.handFit, .macosBezelPath])
    let bezel = try #require(p.measurements.last)
    #expect(bezel.osBuild == "26C62" && bezel.scale == 1 && bezel.version == outlineReadVersion)
    #expect(bezel.fits == o.source.fits, "the saved seed carries the outline's fit of every piece")
    #expect(p.measurements[0].version == outlineFitVersion, "the shoulders are superellipses")
    let report = try validateProfile(bytes: try p.fileBytes())
    #expect(report.problems == [] && report.profile == p)
  }

  @Test func aFitWithoutTheOutlineSavesAsBefore() throws {
    let o = try Self.outline()
    let s = Self.session(o, source: false)
    let p = try s.profile(
      key: ProfileKey(
        modelIdentifier: "Mac17,2", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41230),
      fingerprint: Fingerprint(reportedNotch: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2), date: "2026-12-21",
      contributor: "tester")
    #expect(p.schema == "0.3" && p.measurements.map(\.method) == [.handFit])
    // the same fit and not the outline's: this one has superellipse shoulders, so it says so
    #expect(p.measurements[0].version == outlineFitVersion)
  }

  // MARK: reopening a seed saved from the outline

  static let key = ProfileKey(
    modelIdentifier: "Mac17,2", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41230)
  static let fingerprint = Fingerprint(reportedNotch: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)

  static func saved(_ f: HandFit, source: ScreenOutline.Source?) throws -> Profile {
    try f.profile(key: key, fingerprint: fingerprint, date: "2026-12-21", contributor: "tester", outline: source)
  }

  /// A seed saved from the outline comes back with its corner and shoulder exponents, so saving it again draws the
  /// same contour and records the same two measurements.
  @Test func aReopenedOutlineSeedKeepsItsExponentsAndItsSource() throws {
    let o = try Self.outline()
    let f = Self.start(o)
    #expect(f.exponent == 2.4 && f.shoulderExponent == 3.7)
    let seed = try Self.saved(f, source: o.source)
    let reading = HandFit.start(reading: seed)
    let back = try #require(reading.fit)
    #expect(!reading.unreadableApart)
    #expect(back.exponent == 2.4 && back.shoulderExponent == 3.7 && back == f)
    let source = try #require(HandFit.outlineSource(of: seed, frame: Self.frame, panelScale: 2))
    #expect(source.osBuild == "26C62" && source.scale == 1)
    #expect(source.fits == o.source.fits, "the fits of the path come back, not the hand fit's own")
    let again = try Self.saved(back, source: source)
    #expect(again.contour == seed.contour)
    #expect(again.measurements.map(\.method) == [.handFit, .macosBezelPath])
    #expect(again.measurements[1].fits == seed.measurements[1].fits)
    #expect(again.measurements[0].version == outlineFitVersion)
  }

  /// Square corners with round shoulders, mirrored, from the outline: the version must still be the outline's, or the
  /// reopen takes the mirrored start and loses the corner exponent.
  @Test func aReopenedMirroredSeedWithSquareCornersAndRoundShouldersKeepsTheCornerExponent() throws {
    let o = try Self.outline()
    var f = Self.start(o)
    f.setShoulderExponent(HandFit.roundExponent)
    f.setExponent(4)
    #expect(f.sides == .mirrored && f.exponent == 4 && f.shoulderExponent == HandFit.roundExponent)
    let seed = try Self.saved(f, source: o.source)
    #expect(seed.measurements[0].version == outlineFitVersion)
    let back = try #require(HandFit.start(from: seed))
    #expect(back.exponent == 4 && back.shoulderExponent == HandFit.roundExponent && back == f)
  }

  /// The same with no outline source, and round corners and shoulders with a source.
  @Test func anOutlineSourceAloneStampsTheOutlineVersion() throws {
    let o = try Self.outline()
    var f = Self.start(o)
    f.setShoulderExponent(HandFit.roundExponent)
    f.setExponent(HandFit.roundExponent)
    #expect(try Self.saved(f, source: o.source).measurements[0].version == outlineFitVersion)
    #expect(try Self.saved(f, source: nil).measurements[0].version == notchFitVersion)
  }

  /// The same with the sides apart, and with other exponents.
  @Test func aReopenedApartOutlineSeedKeepsItsExponents() throws {
    var f = Self.start(try Self.outline())
    f.split()
    f.setEdge(.left, x: 1320)
    var wide = f
    wide.setExponent(9)
    wide.setShoulderExponent(8)
    #expect(wide.exponent == 8 && wide.shoulderExponent == 8, "the range reaches the schema's 8, and stops there")
    f.setExponent(5)
    f.setShoulderExponent(4)
    let seed = try Self.saved(f, source: try Self.outline().source)
    let problems = try validateProfile(bytes: try seed.fileBytes()).problems
    #expect(problems == [], "\(problems)")
    let reading = HandFit.start(reading: seed)
    #expect(reading.fit == f && !reading.unreadableApart, "\(String(describing: reading.fit)) vs \(f)")
  }

  /// A seed from the outline that cannot be read exactly is still reported as one saved apart.
  @Test func anOutlineSeedThatIsNotReadableIsFlagged() throws {
    var seed = try Self.saved(Self.start(try Self.outline()), source: nil)
    seed = try Profile(
      id: seed.id, key: seed.key, fingerprint: seed.fingerprint,
      contour: seed.contour.map { ContourVertex(x: $0.x + 0.5, y: $0.y, sigma: nil) }, status: seed.status,
      scope: seed.scope, measurements: seed.measurements, cutout: seed.cutout
    ).sealed()
    #expect(HandFit.isUnreadableApart(seed))
  }

  // MARK: superellipse shoulders

  @Test func aShoulderExponentOf2IsTheQuarterCircleItHasAlwaysBeen() {
    let circle = NotchShape(centre: 1512, halfWidth: 185, depth: 64, cornerX: 20, cornerY: 20, shoulder: 14)
    #expect(circle.shoulderExponent == 2)
    let same = NotchShape(
      centre: 1512, halfWidth: 185, depth: 64, cornerX: 20, cornerY: 20, shoulder: 14, shoulderExponent: 2)
    #expect(circle == same && circle.contour() == same.contour())
  }

  /// The right shoulder's contour points lie on `|dx/R|^n + |dy/R|^n = 1` about the arc's centre, and `contains` draws
  /// the same boundary.
  @Test func theShoulderContourAndThePixelTestAgree() {
    let n = 3.0
    let r = 14.0
    let shape = NotchShape(
      centre: 1512, halfWidth: 185, depth: 64, cornerX: 20, cornerY: 20, shoulder: r, exponent: 2, shoulderExponent: n)
    let cx = 1512 + 185 + r
    var onArc = 0
    for p in shape.contour(step: 0.2) where p.x > 1512 + 185 + 1e-9 && p.y > 1e-9 && p.y < r - 1e-9 {
      let d = pow(abs(p.x - cx) / r, n) + pow(abs(p.y - r) / r, n)
      // the contour is densified along chords, so a point between two arc vertices is a hair inside the arc
      #expect(abs(d - 1) < 3e-3, "\(p)")
      onArc += 1
    }
    #expect(onArc > 20)
    // a point just inside the flare is outside the notch, one just outside it is inside
    let mid = (x: cx - r * pow(0.5, 1 / n), y: r - r * pow(0.5, 1 / n))
    #expect(shape.contains(x: mid.x - 0.3, y: mid.y - 0.3) && !shape.contains(x: mid.x + 0.3, y: mid.y + 0.3))
    // a squarer shoulder leaves less of the flare's material in the contour than a round one
    let round = NotchShape(centre: 1512, halfWidth: 185, depth: 64, cornerX: 20, cornerY: 20, shoulder: r)
    #expect(abs(signedArea(shape.contour())) < abs(signedArea(round.contour())))
  }

  @Test func theApartShapeCarriesTheShoulderExponent() {
    let left = NotchShape.Side(halfWidth: 180, cornerX: 20, cornerY: 20, shoulder: 10)
    let right = NotchShape.Side(halfWidth: 190, cornerX: 22, cornerY: 22, shoulder: 12)
    let shape = NotchShape(centre: 1512, leftSide: left, rightSide: right, depth: 64, exponent: 3, shoulderExponent: 4)
    #expect(shape.shoulderExponent == 4)
    // the apart contour draws both shoulders superelliptic: it differs from the round-shouldered one
    let round = NotchShape(centre: 1512, leftSide: left, rightSide: right, depth: 64, exponent: 3)
    #expect(shape.contour() != round.contour())
    #expect(shape.grown(by: 2, shoulderGrowth: 1).shoulderExponent == 4)
    #expect(shape.grown(by: 2, shoulder: 3).shoulderExponent == 4)
  }

  // MARK: the screen corners

  @Test func theScreenCornersStartOnThePathsOrOnTheFallback() throws {
    let o = try Self.outline()
    let start = ScreenCornerStart(outline: o)
    #expect(start.topLeft == o.topLeft.shape && start.topRight == o.topRight.shape)
    #expect(start.bottomLeft == .square && start.bottomRight == .square)
    guard case .superellipse(let r, let n) = start.topLeft else {
      Issue.record("\(start.topLeft)")
      return
    }
    #expect(abs(r - BezelPathFixture.corner.radius) < 0.05 && abs(n - BezelPathFixture.corner.exponent) < 0.05)
    #expect(ScreenCornerStart(outline: nil) == .fallback)
    #expect(ScreenCornerStart.fallback.topLeft == .superellipse(radius: 70, exponent: 4))
  }
}
