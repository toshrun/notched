import AppKit
import NotchedCore
import NotchedDesign
import NotchedMac
import NotchedOutline
import NotchedTestSupport
import Testing

/// What stands behind `NSScreen.bezelPath`: a private selector that may be gone, answer nothing, or answer something
/// that is not a path. None of those may crash or throw.
@MainActor
@Suite struct ScreenOutlineReaderTests {
  /// A stand-in for a screen that answers `bezelPath` with whatever it is given.
  final class Stub: NSObject {
    @objc var bezelPath: Any?
    init(_ value: Any?) { bezelPath = value }
  }

  /// A stand-in for a screen of a macOS that no longer has the selector.
  final class NoSelector: NSObject {}

  static func path(_ elements: [BezelPathElement]) -> NSBezierPath {
    let path = NSBezierPath()
    for e in elements {
      switch e {
      case .move(let p): path.move(to: NSPoint(x: p.x, y: p.y))
      case .line(let p): path.line(to: NSPoint(x: p.x, y: p.y))
      case .curve(let a, let b, let c):
        path.curve(
          to: NSPoint(x: c.x, y: c.y), controlPoint1: NSPoint(x: a.x, y: a.y), controlPoint2: NSPoint(x: b.x, y: b.y))
      case .close: path.close()
      }
    }
    return path
  }

  /// A Mac17,2's native mode: panel, framebuffer and 2x points.
  static let native = DisplayGeometry(
    panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
    pointHeight: 982)

  static func read(_ object: NSObject, geometry: DisplayGeometry = native) -> Result<ScreenOutline, OutlineFailure> {
    readScreenOutline(
      from: object, frame: CGSize(width: 1512, height: 982), geometry: geometry, osBuild: BezelPathFixture.osBuild)
  }

  /// A scaled mode renders to a framebuffer that is not the panel's size, so the framebuffer's pixels per point is
  /// not the panel's: the outline is in panel pixels whatever the mode.
  @Test func aScaledModeReadsInPanelPixelsNotFramebufferPixels() throws {
    let scaled = DisplayGeometry(
      panelWidth: 3024, panelHeight: 1964, framebufferWidth: 4032, framebufferHeight: 2619, pointWidth: 1512,
      pointHeight: 982)
    #expect(scaled.scale > 2.6 && abs(scaled.panelScale - 2) < 1e-12)
    let stub = Stub(Self.path(BezelPathFixture.elements))
    let a = try Self.read(stub).get()
    let b = try Self.read(stub, geometry: scaled).get()
    #expect(b == a)
    #expect(abs(b.notchRight - 1697) < 0.01 && abs(b.topRight.vertex.x - 3024) < 0.5)
  }

  /// A Mac15,13's default mode: 1710 x 1107 pt rendered at 3420 x 2214 onto a 2880 x 1864 panel.
  @Test func thePanelScaleIsPanelPixelsPerPoint() {
    let air = DisplayGeometry(
      panelWidth: 2880, panelHeight: 1864, framebufferWidth: 3420, framebufferHeight: 2214, pointWidth: 1710,
      pointHeight: 1107)
    #expect(abs(air.scale - 2) < 1e-12)
    #expect(abs(air.panelScale - 2880.0 / 1710) < 1e-12)
    #expect(abs(air.panelScale * 1107 - 1864) < 1.0)
  }

  /// A selector that returns nothing cannot be read with value(forKey:), which raises an Objective-C exception.
  final class VoidReturn: NSObject {
    @objc func bezelPath() {}
  }

  @Test func aSelectorThatReturnsNoObjectIsNotAPathAndDoesNotRaise() {
    #expect(Self.read(VoidReturn()) == .failure(.notBezierPath))
  }

  @Test func aScreenWithoutTheSelectorHasNoPath() {
    #expect(Self.read(NoSelector()) == .failure(.noPath))
  }

  @Test func aScreenThatAnswersNothingHasNoPath() {
    #expect(Self.read(Stub(nil)) == .failure(.noPath))
  }

  @Test func aScreenThatAnswersSomethingElseIsNotAPath() {
    #expect(Self.read(Stub("not a path" as NSString)) == .failure(.notBezierPath))
    #expect(Self.read(Stub(NSNumber(value: 3))) == .failure(.notBezierPath))
  }

  @Test func anEmptyOrOpenPathIsNotAnOutline() {
    #expect(Self.read(Stub(NSBezierPath())) == .failure(.notClosed))
    let open = Self.path(Array(BezelPathFixture.elements.dropLast(2)))
    #expect(Self.read(Stub(open)) == .failure(.notClosed))
  }

  /// The path survives the trip through AppKit: the same pieces as reading the elements directly.
  @Test func aRealBezierPathReadsAsTheElementsDo() throws {
    let path = Self.path(BezelPathFixture.elements)
    // AppKit leaves a move to the start after a close, and the dump has it: no more elements than the dump
    #expect(path.elementCount == BezelPathFixture.elements.count)
    let direct = ScreenOutline.read(
      elements: BezelPathFixture.elements, frame: BezelPathFixture.frame, panelScale: 2,
      osBuild: BezelPathFixture.osBuild)
    let viaAppKit = Self.read(Stub(path))
    let a = try direct.get()
    let b = try viaAppKit.get()
    #expect(a.pieces.map(\.name) == b.pieces.map(\.name))
    for (x, y) in zip(a.pieces, b.pieces) {
      // NSPoint holds Double: the elements come back as they went in
      #expect(x.shape == y.shape && x.maxDeviation == y.maxDeviation, "\(x.name)")
    }
    #expect(a.source == b.source)
    #expect(b.source.osBuild == "26C62" && a.source.fits == b.source.fits)
  }

  /// A path whose bounds are not the frame scaled alike falls back, and says why.
  @Test func aPathWithUnequalScalesFallsBack() {
    func stretch(_ p: BezelPoint) -> BezelPoint { BezelPoint(x: p.x, y: p.y * 1.002 - 1) }
    let stretched: [BezelPathElement] = BezelPathFixture.elements.map {
      switch $0 {
      case .move(let p): .move(stretch(p))
      case .line(let p): .line(stretch(p))
      case .curve(let a, let b, let c): .curve(control1: stretch(a), control2: stretch(b), end: stretch(c))
      case .close: .close
      }
    }
    guard case .failure(.unequalScales) = Self.read(Stub(Self.path(stretched))) else {
      Issue.record("a stretched path was read")
      return
    }
  }

  /// The real screen: whatever this macOS answers, reading it returns a value and does not crash.
  @Test func theBuiltInScreenReadsOrFallsBack() throws {
    guard hasActiveBuiltInDisplay else { return }
    let display = try #require(activeDisplayFacts().first { $0.isBuiltIn })
    switch readScreenOutline(of: display) {
    case .success(let outline): #expect(outline.pieces.count == 8)
    case .failure(let failure): #expect(!failure.description.isEmpty)
    }
  }
}
