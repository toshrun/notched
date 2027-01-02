import AppKit
import ImageIO
import NotchedCore
import NotchedMac
import Rigging
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import NotchedMeasure

/// The folder `NOTCHMEASURE_SNAPSHOTS` names, where the tabs are saved to look at. The test does nothing otherwise.
private let snapshotFolder: URL? = ProcessInfo.processInfo.environment["NOTCHMEASURE_SNAPSHOTS"].map {
  URL(fileURLWithPath: $0, isDirectory: true)
}

/// `view` hosted, laid out at `size` as on a 2x screen, in a window that is never shown. The display scale is fixed
/// because a 1x window's would round the layout to whole points.
@MainActor private func host<V: View>(_ view: V, size: CGSize) -> (window: NSWindow, view: NSView) {
  _ = NSApplication.shared
  let host = NSHostingView(
    rootView: view.frame(width: size.width, height: size.height).environment(\.displayScale, 2))
  host.frame = CGRect(origin: .zero, size: size)
  let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
  window.isReleasedWhenClosed = false
  window.contentView = host
  host.layoutSubtreeIfNeeded()
  return (window, host)
}

/// What `view` draws now, by AppKit at 2x into an sRGB bitmap. The scale is fixed here because the screen's is not:
/// `bitmapImageRepForCachingDisplay` follows the screen's backing scale, 1x on some Macs, and every test reads pixels
/// as drawn at 2x.
@MainActor private func draw(_ view: NSView) throws -> NSBitmapImageRep {
  view.layoutSubtreeIfNeeded()
  let size = view.bounds.size
  try #require(
    size.width == size.width.rounded() && size.height == size.height.rounded(), "the view is \(size) pt, not whole")
  let rep = try #require(
    NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: 2 * Int(size.width), pixelsHigh: 2 * Int(size.height), bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
      bitsPerPixel: 0
    )?.retagging(with: .sRGB))
  rep.size = size
  try #require(
    rep.pixelsWide == 2 * Int(size.width) && rep.pixelsHigh == 2 * Int(size.height),
    "the bitmap is \(rep.pixelsWide) × \(rep.pixelsHigh) px for a view of \(size) pt, not 2x")
  try #require(rep.size == size, "the bitmap is \(rep.size) pt for a view of \(size) pt")
  view.cacheDisplay(in: view.bounds, to: rep)
  return rep
}

/// `view` drawn by AppKit at 2x, whatever the screen's scale, into a bitmap, in a window that is never shown.
@MainActor func render<V: View>(_ view: V, size: CGSize) throws -> NSBitmapImageRep {
  try draw(host(view, size: size).view)
}

/// The synthetic seed, or the vector at `path`, for a view that needs a profile to show.
func syntheticProfile(_ path: String = "vectors/profile-synthetic-seed.json") throws -> Profile {
  let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
  let bytes = try Data(contentsOf: root.appendingPathComponent(path))
  return try #require(try validateProfile(bytes: [UInt8](bytes)).profile)
}

/// `tab` as the window holds it: inset by the window's padding, with the look behind it.
@MainActor func inWindow<V: View>(_ tab: V) -> some View {
  tab.windowInset().measureLook()
}

/// The look as pixels and as windows: docs/design/rules.md R1.
@Suite(.serialized) struct LookRenderTests {
  private static let tabSize = CGSize(width: 760, height: 620)

  /// A colour's sRGB bytes.
  private func bytes(_ colour: NSColor) throws -> [Int] {
    let c = try #require(colour.usingColorSpace(.sRGB))
    return [c.redComponent, c.greenComponent, c.blueComponent].map { Int(($0 * 255).rounded()) }
  }

  /// The pixel of `image` at (x, y) from the top left, as sRGB bytes.
  private func pixel(_ image: CGImage, _ x: Int, _ y: Int) throws -> [Int] {
    var data = [UInt8](repeating: 0, count: 4)
    let context = try #require(
      CGContext(
        data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    // the context's origin is its bottom left: place the image so that (x, y) falls on its one pixel
    context.draw(
      image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
    return data.prefix(3).map(Int.init)
  }

  /// Every pixel of `image` as sRGB bytes, row by row from the top left, four to a pixel.
  private func pixels(_ image: CGImage) throws -> [UInt8] {
    var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let context = try #require(
      CGContext(
        data: &data, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return data
  }

  /// The pictures are rasterised sharp at 2x, not rasterised at the window's scale and enlarged: a half-point white
  /// bar half a point from the left edge is one white pixel column between two black ones. The GitHub Mac most likely
  /// has a 1x screen, so a picture rasterised at 1x and scaled up fails here first.
  @Test @MainActor func drawsHalfAPointAsOnePixel() throws {
    let bar = Color.black.overlay { Path(CGRect(x: 0.5, y: 0, width: 0.5, height: 4)).fill(Color.white) }
    let image = try #require(try render(bar, size: CGSize(width: 4, height: 4)).cgImage)
    try #require(image.width == 8 && image.height == 8, "the picture is \(image.width) × \(image.height) px")
    let data = try pixels(image)
    let (black, white): ([UInt8], [UInt8]) = ([0, 0, 0], [255, 255, 255])
    for y in 0..<image.height {
      let columns = (0..<3).map { x in Array(data[(y * image.width + x) * 4..<(y * image.width + x) * 4 + 3]) }
      #expect(columns == [black, white, black], "row \(y)'s first three pixels are \(columns)")
    }
  }

  /// `colour`, which may be translucent, over the opaque sRGB bytes `base`.
  private func blend(_ colour: Color, over base: [Int]) throws -> [Int] {
    let c = try #require(NSColor(colour).usingColorSpace(.sRGB))
    let top: [Double] = [c.redComponent, c.greenComponent, c.blueComponent].map { (channel: CGFloat) -> Double in
      Double(channel) * 255
    }
    let alpha = Double(c.alphaComponent)
    return zip(top, base).map { (over: Double, under: Int) -> Int in
      let blended: Double = over * alpha + Double(under) * (1 - alpha)
      return Int(blended.rounded())
    }
  }

  /// The handle field is drawn in library values, not in macOS's bezel: the library's fill inside, and one rim of the
  /// library's window line, one point wide and alike on all four sides.
  @Test @MainActor func theFieldHasTheLibrarysFillAndAnEvenRim() throws {
    let window = try bytes(NSColor(Look.window))
    let fill = try blend(Look.fieldFill, over: window)
    // the rim is drawn over the fill
    let rim = try blend(Look.fieldRim, over: fill)
    #expect(fill != rim && fill != window, "the fill and the rim each show against the window")
    let size = CGSize(width: 200, height: 40)
    let field = TextField("", text: .constant("")).labelsHidden().lookField().frame(width: 180)
    let image = try #require(
      try render(field.frame(width: size.width, height: size.height).measureLook(), size: size).cgImage)
    // the field is 180 × 28 pt, centred: 10 pt in from each side and 6 pt from the top and bottom, drawn at 2x
    let (left, right, top, bottom) = (20, 2 * 190 - 1, 12, 2 * 34 - 1)
    let (midX, midY) = (2 * 100, 2 * 20)
    func near(_ a: [Int], _ b: [Int]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) <= 2 } }
    for (side, x, y) in [("left", left, midY), ("right", right, midY), ("top", midX, top), ("bottom", midX, bottom)] {
      let edge = try pixel(image, x, y)
      #expect(near(edge, rim), "the rim at the \(side) is \(edge), not the library's line \(rim)")
      let inside = try pixel(
        image, x + (side == "left" ? 2 : side == "right" ? -2 : 0), y + (side == "top" ? 2 : side == "bottom" ? -2 : 0))
      #expect(near(inside, fill), "one point in from the \(side), \(inside) is not the library's fill \(fill)")
    }
    // where macOS's own field draws its near-black well
    let centre = try pixel(image, midX, midY)
    #expect(near(centre, fill), "the field's middle is \(centre), not the library's fill \(fill)")
    let outside = try pixel(image, left - 1, midY)
    #expect(near(outside, window), "outside the rim, \(outside) is the window colour")
  }

  /// The Copy chip sits evenly inside its command line, as docs/design/rules.md draws a command: the library's s1 above
  /// it, below it and at its right. A long command fills the width, so the line's right edge is a whole point.
  @Test @MainActor func theCopyChipSitsEvenlyInsideTheCommandLine() throws {
    let window = try bytes(NSColor(Look.window))
    let line = try blend(Look.commandFill, over: window)
    let chip = try blend(Look.copyChip, over: line)
    let size = CGSize(width: 300, height: 40)
    let block = CommandBlock(
      command: contributeCommand(path: "/Users/a/\(String(repeating: "long/", count: 20))p.json"), hovered: true)
    let image = try #require(
      try render(
        block.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).measureLook(), size: size
      )
      .cgImage)
    let data = try pixels(image)
    // the rows and columns, in pixels at 2x, where `colour` is drawn within 2 a channel, among `rows` and `columns`
    func extent(of colour: [Int], rows: Range<Int>, columns: Range<Int>) throws -> (top: Int, bottom: Int, right: Int) {
      var (top, bottom, right) = (Int.max, Int.min, Int.min)
      for y in rows {
        for x in columns {
          let i = (y * image.width + x) * 4
          guard (0..<3).allSatisfy({ abs(Int(data[i + $0]) - colour[$0]) <= 2 }) else { continue }
          (top, bottom, right) = (min(top, y), max(bottom, y), max(right, x))
        }
      }
      try #require(top <= bottom, "\(colour) is drawn")
      return (top, bottom, right)
    }
    let outer = try extent(of: line, rows: 0..<image.height, columns: 0..<image.width)
    // the chip is read along the line's middle row for its right edge, then down one column well inside it for its top
    // and bottom: on the neutral window the smoothed edges of the line's corners pass through the chip's colour
    func isChip(_ x: Int, _ y: Int) -> Bool {
      let i = (y * image.width + x) * 4
      return (0..<3).allSatisfy { abs(Int(data[i + $0]) - chip[$0]) <= 2 }
    }
    let middle = (outer.top + outer.bottom) / 2
    let right = try #require((0..<(outer.right - 1)).last { isChip($0, middle) }, "the chip is drawn")
    let column = right - 2 * Int(RiggingNotched.Space.s3)
    let rows = (outer.top...outer.bottom).filter { isChip(column, $0) }
    let inner = (top: try #require(rows.first), bottom: try #require(rows.last), right: right)
    let inset = 2 * Int(Look.copyChipInset)
    for (side, gap) in [
      ("above", inner.top - outer.top), ("below", outer.bottom - inner.bottom), ("right of", outer.right - inner.right),
    ] {
      #expect(
        abs(gap - inset) <= 1, "the chip sits \(Double(gap) / 2) pt inside the line \(side) it, not \(inset / 2) pt")
    }
  }

  /// The field shows when it has focus, as macOS's focus ring did: its rim is then the library's focus colour, one point
  /// and alike on all four sides, and the library's line again once focus leaves.
  @Test @MainActor func theFieldsRimIsTheFocusColourWhileItHasFocus() throws {
    let window = try bytes(NSColor(Look.window))
    let fill = try blend(Look.fieldFill, over: window)
    let rim = try blend(Look.fieldRim, over: fill)
    let focus = try blend(Look.fieldFocus, over: fill)
    func near(_ a: [Int], _ b: [Int]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) <= 2 } }
    #expect(!near(focus, rim), "the focus colour \(focus) shows against the rim \(rim)")
    let size = CGSize(width: 200, height: 40)
    let field = TextField("", text: .constant("")).labelsHidden().lookField().frame(width: 180)
    let (shown, view) = host(field.measureLook(), size: size)
    /// The rim at the middle of each side, as `theFieldHasTheLibrarysFillAndAnEvenRim` reads it.
    func sides() throws -> [(String, [Int])] {
      let image = try #require(try draw(view).cgImage)
      let (left, right, top, bottom) = (20, 2 * 190 - 1, 12, 2 * 34 - 1)
      let (midX, midY) = (2 * 100, 2 * 20)
      return try [("left", left, midY), ("right", right, midY), ("top", midX, top), ("bottom", midX, bottom)].map {
        ($0.0, try pixel(image, $0.1, $0.2))
      }
    }
    /// Lets SwiftUI take in a change of first responder.
    func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
    func fields(in view: NSView) -> [NSTextField] {
      ((view as? NSTextField).map { [$0] } ?? []) + view.subviews.flatMap { fields(in: $0) }
    }
    let text = try #require(fields(in: view).first, "the field is an NSTextField under the hosting view")
    for (side, edge) in try sides() { #expect(near(edge, rim), "unfocused, the \(side) rim is \(edge), not \(rim)") }
    #expect(shown.makeFirstResponder(text), "the field takes focus")
    settle()
    for (side, edge) in try sides() {
      #expect(near(edge, focus), "with focus, the \(side) rim is \(edge), not the focus colour \(focus)")
    }
    #expect(shown.makeFirstResponder(nil), "focus leaves the field")
    settle()
    for (side, edge) in try sides() { #expect(near(edge, rim), "after focus, the \(side) rim is \(edge), not \(rim)") }
  }

  /// Text with no type of its own takes the library's body, never the system's body style.
  @Test @MainActor func textWithNoTypeOfItsOwnTakesTheLibrarysBody() throws {
    final class Seen { var font: Font?? }
    struct Probe: View {
      let seen: Seen
      @Environment(\.font) private var font
      var body: some View {
        seen.font = .some(font)
        return Text("Handle")
      }
    }
    let seen = Seen()
    _ = try render(Probe(seen: seen).measureLook(), size: CGSize(width: 100, height: 20))
    let font = try #require(seen.font, "the probe is drawn")
    #expect(
      font == RiggingNotched.Typography.body, "text with no type of its own is drawn in \(String(describing: font))")
  }

  /// An estimate draws every measured point as frame 08 does: a dot 5 pt across in the point's colour on the contour,
  /// even where its interval is shorter than the dot, and the dot stands out from the contour beside it.
  @Test @MainActor func anEstimatesPointsAreDotsThatStandOutFromTheContour() throws {
    // a notch-like contour, its lower edge at y 40, and one point of each colour asked 1 px inside it, its estimate on
    // the edge and its interval 1 px long
    let contour = [(0.0, 0.0), (0, 40), (100, 40), (100, 0)].map { Point<PanelPixels>(x: $0.0, y: $0.1) }
    let marks = [(30.0, false), (70.0, true)].map { x, vernier in
      EstimatePlot.Mark(
        point: Point(x: x, y: 39), normal: Vector(dx: 0, dy: 1), offset: 1, lower: 0.5, upper: 1.5, vernier: vernier)
    }
    let size = CGSize(width: 400, height: 200)
    let image = try #require(
      try render(EstimatePlot(contour: contour, marks: marks, reported: nil).measureLook(), size: size).cgImage)
    let fit = try #require(Fit(contour + marks.map(\.point), size: size))
    func near(_ a: [Int], _ b: [Int], within: Int) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) <= within } }
    // the contour on its lower edge, halfway between the two points, at 2x
    let row = Int(2 * fit.point(Point(x: 50, y: 40)).y)
    let line = try pixel(image, Int(2 * fit.point(Point(x: 50, y: 40)).x), row)
    let drawn = try blend(Look.contour, over: try bytes(NSColor(Look.window)))
    #expect(near(line, drawn, within: 6), "the contour is \(line), not the library's secondary text colour \(drawn)")
    for mark in marks {
      let name = mark.vernier ? "a vernier point" : "a point of another task"
      let colour = try bytes(NSColor(mark.vernier ? Look.vernier : Look.outline))
      let centre = Int(2 * fit.point(mark.point).x)
      // the dot is at the estimate, on the contour's row, not where the point was asked; along the contour through its
      // centre it is about 10 px across at 2x, the bar alone 4 px
      var run = 0
      for x in (centre - 8)...(centre + 8) where near(try pixel(image, x, row), colour, within: 8) { run += 1 }
      #expect((8...12).contains(run), "\(name) is \(run) px across the contour, not a dot 5 pt across")
      // 1.5 pt along the contour from the centre: inside the dot, clear of the bar, on the contour
      let beside = try pixel(image, centre + 3, row)
      #expect(near(beside, colour, within: 8), "beside its bar, \(name) is \(beside), not its colour \(colour)")
      #expect(
        zip(beside, line).contains { abs($0 - $1) >= 32 },
        "\(name), \(beside), stands out from the contour it lies on, \(line), by at least 32 in a channel")
    }
  }

  /// The estimate between blocks is sized as the report's: as tall as its contour's aspect asks, within
  /// `Look.wellHeight`, so a wide contour leaves no empty band under it, and in no well, as it sits in a form's section.
  @Test @MainActor func theEstimateBetweenBlocksIsSizedToItsContourWithoutAWell() throws {
    let window = try bytes(NSColor(Look.window))
    func near(_ a: [Int], _ b: [Int]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) <= 2 } }
    // the plot 452 pt wide, as in the report's well: with the plot's 6 px margin, a contour 388 × 88 px is 4 wide to 1
    // high, 113 pt; a square one is held to 220 pt, and one 20 wide to 1 high to 64 pt
    for (width, height, plot) in [(388.0, 88.0, 113.0), (88, 88, 220), (988, 38, 64)] {
      let contour = [(0.0, 0.0), (0, height), (width, height), (width, 0)].map { Point<PanelPixels>(x: $0.0, y: $0.1) }
      let mark = EstimatePlot.Mark(
        point: Point(x: width / 2, y: height - 1), normal: Vector(dx: 0, dy: 1), offset: 1, lower: 0.5, upper: 1.5,
        vernier: false)
      let estimate = EstimateView(plot: EstimatePlot(contour: contour, marks: [mark], reported: nil))
      let name = "a contour \(Int(width)) × \(Int(height)) px"
      let tall = Double(NSHostingView(rootView: estimate.frame(width: 452)).fittingSize.height)
      #expect(abs(tall - plot) <= 0.5, "\(name): the estimate is \(tall) pt tall, not the \(plot) pt its aspect asks")
      // no well's rim down its left edge: the window shows there, at 2x, halfway down
      let image = try #require(try render(estimate.measureLook(), size: CGSize(width: 452, height: plot)).cgImage)
      for x in [0, 1] {
        let edge = try pixel(image, x, image.height / 2)
        #expect(
          near(edge, window), "\(name): at its left edge, \(edge) is not the window \(window), so a well is drawn")
      }
    }
  }

  /// Whether `window` draws its title bar, sheets and menus dark.
  @MainActor private func isDark(_ window: NSWindow) -> Bool {
    window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
  }

  /// `body` on a Mac in light mode, whatever this Mac's appearance.
  @MainActor private func onALightSystem(_ body: () throws -> Void) rethrows {
    let app = NSApplication.shared
    let before = app.appearance
    defer { app.appearance = before }
    app.appearance = NSAppearance(named: .aqua)
    try body()
  }

  /// The window that holds the look is dark, not only its content: title bar, sheets and menus.
  @Test @MainActor func theWindowHoldingTheLookIsDarkOnALightSystem() throws {
    onALightSystem {
      let plain = NSWindow(
        contentRect: CGRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered,
        defer: false)
      plain.isReleasedWhenClosed = false
      #expect(!isDark(plain), "a window without the look is light here, so the next check means something")

      let window = NSWindow(
        contentRect: CGRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered,
        defer: false)
      window.isReleasedWhenClosed = false
      let host = NSHostingView(rootView: Text("Notched Measure").measureLook())
      window.contentView = host
      host.layoutSubtreeIfNeeded()
      // the hosting view passes the content's preference to its window on the next turn of the run loop
      RunLoop.main.run(until: Date().addingTimeInterval(0.05))
      #expect(isDark(window), "the window's own appearance follows the look")
    }
  }

  /// The alerts, the file panels and the stage are windows of their own, made by hand, and follow the app: it is
  /// dark from launch.
  @Test @MainActor func everyWindowTheAppOpensIsDarkOnALightSystem() throws {
    onALightSystem {
      let alert = NSAlert()
      #expect(!isDark(alert.window), "an alert is light here, so the next checks mean something")
      MeasureStep.applyAppearance()
      #expect(isDark(NSAlert().window), "an alert")
      #expect(isDark(NSOpenPanel()), "a file panel")
      let stage = NSWindow(
        contentRect: CGRect(x: 0, y: 0, width: 200, height: 100), styleMask: .borderless, backing: .buffered,
        defer: false)
      stage.isReleasedWhenClosed = false
      #expect(isDark(stage), "a window made by hand, as the stage is")
    }
  }

  /// A notch's outline in the inspector is open: it ends on the screen's edge at both sides and no line runs along
  /// that edge. A hole's outline is closed.
  @Test func theInspectorsOutlineIsOpenAtTheScreensEdge() throws {
    func elements(_ path: Path) -> (points: [CGPoint], closed: Bool) {
      var points: [CGPoint] = []
      var closed = false
      // a Path is no sequence: its elements come one at a time
      func take(_ element: Path.Element) {
        switch element {
        case .move(let to), .line(let to): points.append(to)
        case .closeSubpath: closed = true
        default: break
        }
      }
      path.forEach(take)
      return (points, closed)
    }
    let size = CGSize(width: 760, height: 260)
    let notch = elements(try #require(ProfileShape.outline(of: try syntheticProfile(), in: size)))
    #expect(!notch.closed, "no line joins the outline's ends along the screen's edge")
    let top = try #require(notch.points.map(\.y).min())
    #expect(notch.points.first?.y == top && notch.points.last?.y == top, "both ends are on the screen's edge")
    #expect(notch.points.filter { $0.y == top }.count == 2, "only the two ends are on the screen's edge")
    let left = try #require(notch.points.map(\.x).min())
    let right = try #require(notch.points.map(\.x).max())
    #expect(Set([notch.points.first?.x, notch.points.last?.x]) == Set([left, right]), "one end at each side")
    #expect(notch.points.count > 1000, "the sides and the lower edge are all drawn")

    let hole = try syntheticProfile("vectors/schema-0.4/profile-synthetic-hole.json")
    #expect(elements(try #require(ProfileShape.outline(of: hole, in: size))).closed, "a hole's outline is closed")
  }
}

@Suite(.enabled(if: snapshotFolder != nil, "set NOTCHMEASURE_SNAPSHOTS to save the tabs as pictures"))
struct SnapshotTests {
  /// `image` saved as `measure-NAME.png` in `folder`, or `NAME.png` when not `prefixed`, a drawing's own name.
  private func save(_ image: CGImage, _ name: String, in folder: URL, prefixed: Bool = true) throws {
    let url = folder.appendingPathComponent(prefixed ? "measure-\(name).png" : "\(name).png")
    let out = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(out, image, nil)
    #expect(CGImageDestinationFinalize(out))
  }

  /// The Report as each of its drawings shows it, saved under the drawing's name, as high as its content: report,
  /// report-details, report-failed, report-reducing and report-empty.
  @Test @MainActor func savesEachReportAndInspectorDrawing() throws {
    let folder = try #require(snapshotFolder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let reports = try ReportScenes.Reports.reduced()
    let suite = "NotchedMeasureTests.snapshots.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    try withTemporaryStorageRoot {
      let model = ReportScenes.model(defaults: defaults)
      let logs = try ReportScenes.sessions()
      for name in ReportScenes.reportNames {
        ReportScenes.show(name, in: model, logs: logs, reports: reports)
        try save(try ReportScenes.still(model), name, in: folder, prefixed: false)
      }
    }
  }

  /// The Measure tab between blocks on this Mac's built-in display, as it is and after a change to a scaled mode,
  /// once the screen change has read the display again: Continue, then Continue dimmed with the reason beside it. As
  /// it is, with the display ready, the card says why the probe waits: `probe-between-blocks`.
  @Test @MainActor func savesTheMeasureTabBetweenBlocks() throws {
    let folder = try #require(snapshotFolder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let native = try #require(readBuiltIn(), "a built-in display to draw the Display section from")
    let g = native.facts.geometry
    // the "More Space" size: points 1.1875 times the panel's at 2x, as 1710 × 1107 pt on a 2880 × 1864 px panel
    let points = (Double(g.panelWidth) / 2 * 1.1875, (Double(g.panelHeight) / 2 * 1.1875).rounded())
    var scaled = native
    scaled.facts = DisplayFacts(
      displayID: native.facts.displayID, isMain: native.facts.isMain, isBuiltIn: true, name: native.facts.name,
      key: native.facts.key, fingerprint: native.facts.fingerprint,
      geometry: DisplayGeometry(
        panelWidth: g.panelWidth, panelHeight: g.panelHeight, framebufferWidth: Int(2 * points.0),
        framebufferHeight: Int(2 * points.1), pointWidth: points.0, pointHeight: points.1,
        globalOrigin: g.globalOrigin))
    final class Reader { var reading: BuiltInReading? }
    let reader = Reader()
    reader.reading = native
    let suite = "NotchedMeasureTests.snapshots.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    try withTemporaryStorageRoot {
      let model = AppModel(defaults: defaults, readDisplay: { reader.reading }, notifications: NotificationCenter())
      model.activity = .betweenBlocks(next: 2)
      let view = MeasureTab(model: model).measureLook()
      let size = CGSize(width: 760, height: 1040)
      try save(try #require(try render(view, size: size).cgImage), "between-blocks-before", in: folder)
      // at the native mode the probe waits for the session, and the card says so
      if model.probeWait != nil {
        try save(try #require(try render(view, size: size).cgImage), "probe-between-blocks", in: folder)
      }
      reader.reading = scaled
      model.refresh()
      model.displayChange = DisplayChange.change(
        from: DisplayState(native.facts, space: native.space), to: DisplayState(scaled.facts, space: scaled.space))
      try #require(model.displayChange != nil && model.problem != nil)
      try save(try #require(try render(view, size: size).cgImage), "between-blocks-after", in: folder)
    }
  }

  /// The Measure card with nothing running, on a ready display: with no unfinished log, Start alone; with one that
  /// fits, the card with the line saying where it stopped, Start over and Continue; with one that does not, Start and
  /// the line saying why.
  @Test @MainActor func savesTheMeasureCardsSessions() throws {
    let folder = try #require(snapshotFolder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let reader = DisplayReader()
    let screen = try #require(NSScreen.screens.first)
    reader.reading = BuiltInReading(facts: DisplayPauseTests.facts(), screen: screen, space: DisplayPauseTests.p3)
    let suite = "NotchedMeasureTests.snapshots.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    try withTemporaryStorageRoot {
      let model = try readyModel(
        reader: reader, centre: NotificationCenter(), stage: RecordingStage(), defaults: defaults)
      let log = Storage.sessions.appendingPathComponent("2026-12-27-1.jsonl")
      let view = inWindow(MeasureTab(model: model)).frame(width: MeasureWindowTab.measure.width)
      // each as tall as its card, so no empty band lies under it
      for (name, carryOn) in [
        ("session-no-log", CarryOn.none),
        ("session-carry-on", .offered(url: log, block: 3, blocks: 8, answers: 1104, total: 2975)),
        (
          "session-not-offered",
          .notOffered(url: log, reason: "it was measured under the colour profile sRGB IEC61966-2.1, not Display P3")
        ),
      ] {
        model.carryOn = carryOn
        let height = NSHostingView(rootView: view.fixedSize(horizontal: false, vertical: true)).fittingSize.height
        let size = CGSize(width: MeasureWindowTab.measure.width, height: height.rounded(.up))
        try save(try #require(try render(view, size: size).cgImage), name, in: folder)
      }
    }
  }

}

/// `text` as the measurement stage shows a card: `StageText` on a stage of `size` points, drawn at 2x in Display P3.
@MainActor private func stageCard(_ text: String, size: CGSize) throws -> CGImage {
  let space = try #require(LinearDisplaySpace(screen: CGColorSpace(name: CGColorSpace.displayP3)!, name: "Display P3"))
  let stage = CALayer()
  stage.frame = CGRect(origin: .zero, size: size)
  stage.backgroundColor = space.grey(0)
  let card = CATextLayer()
  StageText.style(card, scale: 2)
  // the panel lays the card out y down; the bitmap is y up, so the frame is turned over and the text drawn upright
  let frame = StageText.frame(in: size)
  card.frame = CGRect(x: frame.minX, y: size.height - frame.maxY, width: frame.width, height: frame.height)
  card.foregroundColor = space.grey(StageText.level)
  card.string = text
  stage.addSublayer(card)
  let context = try #require(
    CGContext(
      data: nil, width: 2 * Int(size.width), height: 2 * Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
      space: space.screen, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
  context.scaleBy(x: 2, y: 2)
  stage.render(in: context)
  return try #require(context.makeImage())
}

@Suite(.enabled(if: snapshotFolder != nil, "set NOTCHMEASURE_SNAPSHOTS to save the stage's cards as pictures"))
struct StageCardSnapshotTests {
  /// The card shown when answer 238 of a session cannot be written, on a 1512 × 982 pt panel at 2x.
  @Test @MainActor func savesTheAnswerNotSavedCard() throws {
    let folder = try #require(snapshotFolder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let text = try withTemporaryStorageRoot {
      var (log, _) = try flakySessionLog(failOn: 238)
      var driver = SessionDriver()
      for _ in 1...238 { _ = driver.answer(&log) }
      return log.unsavedText
    }
    let image = try stageCard(text, size: CGSize(width: 1512, height: 982))
    let url = folder.appendingPathComponent("measure-answer-not-saved.png")
    let out = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(out, image, nil)
    #expect(CGImageDestinationFinalize(out))
  }

  /// The cards a session shows when the display changes under picture 38: a new mode, a new colour profile, then no
  /// built-in display, then the display back as it was.
  @Test @MainActor func savesTheDisplayCards() throws {
    let folder = try #require(snapshotFolder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let cards = try withTemporaryStorageRoot {
      let stage = RecordingStage()
      var (log, _) = try flakySessionLog(failOn: 10_000)
      var driver = SessionDriver()
      for _ in 1...37 { _ = driver.answer(&log) }
      let runner = TaskRunner(log: log, onBlockEnd: { _ in }, onFinished: { _ in }, stage: { _ in stage })
      runner.beginBlock()
      // past "close one eye", the ring and the card of the first kind of picture, to picture 38
      for _ in 1...3 { runner.key(.enter) }
      var cards: [(String, String)] = []
      runner.displayChanged(.mode(from: "3024×1964 px", to: "3456×2234 px"))
      cards.append(("display-changed", try #require(stage.card)))
      runner.displayChanged(.profile(from: "Display P3", to: "sRGB IEC61966-2.1"))
      cards.append(("display-profile", try #require(stage.card)))
      runner.displayChanged(.gone)
      cards.append(("display-gone", try #require(stage.card)))
      runner.displayBack(frame: CGRect(x: 0, y: 0, width: 1512, height: 982))
      cards.append(("display-back", try #require(stage.card)))
      return cards
    }
    for (name, text) in cards {
      let image = try stageCard(text, size: CGSize(width: 1512, height: 982))
      let url = folder.appendingPathComponent("measure-\(name).png")
      let out = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
      CGImageDestinationAddImage(out, image, nil)
      #expect(CGImageDestinationFinalize(out))
    }
  }
}
