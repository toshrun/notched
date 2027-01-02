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

/// The three tabs in the window, the inspector with `profile` open.
@MainActor private func tabs(_ model: AppModel, inspecting profile: Profile) -> [(String, AnyView)] {
  model.inspected = profile
  return [
    ("measure", AnyView(inWindow(MeasureTab(model: model)))),
    ("report", AnyView(inWindow(ReportTab(model: model)))),
    ("inspector", AnyView(inWindow(InspectorTab(model: model)))),
  ]
}

/// The look as pixels and as windows: docs/design/rules.md R1.
@Suite(.serialized) struct LookRenderTests {
  private static let tabSize = CGSize(width: 760, height: 620)

  /// The window's padding round a tab, in points: the first column a probe tab fills, drawn at 2x.
  @MainActor private func windowPadding() throws -> Int {
    let image = try #require(try render(inWindow(Color.red), size: CGSize(width: 100, height: 100)).cgImage)
    let data = try pixels(image)
    let column = try #require((0..<image.width).first { x in data[(100 * image.width + x) * 4] > 200 }, "a probe")
    return column / 2
  }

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

  /// Every tab's background is the library's window colour, which is not full black: read at the corners, clear of
  /// the tab's content.
  @Test @MainActor func aTabsBackgroundIsTheLibrarysWindowColourAndNotFullBlack() throws {
    let window = try bytes(NSColor(Look.window))
    #expect(window != [0, 0, 0], "the library's window colour is not full black")
    try withTemporaryStorageRoot {
      for (name, view) in tabs(AppModel(notifications: NotificationCenter()), inspecting: try syntheticProfile()) {
        let image = try #require(try render(view, size: Self.tabSize).cgImage)
        for (x, y) in [(image.width - 3, 2), (2, image.height - 3), (image.width - 3, image.height - 3)] {
          let pixel = try self.pixel(image, x, y)
          #expect(pixel != [0, 0, 0], "the \(name) tab is full black at \(x), \(y)")
          #expect(
            zip(pixel, window).allSatisfy { abs($0 - $1) <= 1 },
            "the \(name) tab is \(pixel) at \(x), \(y), not the window colour \(window)")
        }
      }
    }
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

  /// The columns, in points, of the pixels of `image`, drawn at 2x, in `rows` (points) that are `colour` within 6 a
  /// channel.
  private func columns(of colour: [Int], in image: CGImage, rows: Range<Int>) throws -> [Int] {
    let data = try pixels(image)
    var found: [Int] = []
    for y in (2 * rows.lowerBound)..<min(image.height, 2 * rows.upperBound) {
      for x in 0..<image.width {
        let i = (y * image.width + x) * 4
        if (0..<3).allSatisfy({ abs(Int(data[i + $0]) - colour[$0]) <= 6 }) { found.append(x / 2) }
      }
    }
    return found
  }

  /// The Report tab's buttons, as frame 08 draws them: on their row at the right, Reduce selected, the primary, the
  /// rightmost, Export logs to its left.
  @Test @MainActor func theReportTabsButtonsSitAtTheRightWithThePrimaryLast() throws {
    let accent = try bytes(NSColor(Look.accent))
    try withTemporaryStorageRoot {
      let model = AppModel(notifications: NotificationCenter())
      ReportFixture.show(nil, in: model)
      #expect(
        !model.selected.isEmpty && model.reducingSelection == nil,
        "Reduce selected can act, so it is drawn in the accent")
      let image = try #require(try render(inWindow(ReportTab(model: model)), size: Self.tabSize).cgImage)
      let width = Int(Self.tabSize.width)
      let padding = try windowPadding()
      // the buttons' row is the pane's first, 28 pt high, under the window's padding; the list left of the pane is at
      // most 280 pt wide
      let lit = try columns(of: accent, in: image, rows: padding..<(padding + 28)).filter { $0 >= 300 }
      #expect(lit.count > 2000, "Reduce selected is drawn in the accent: \(lit.count) pixels")
      #expect(lit.allSatisfy { $0 >= width / 2 }, "the accent button sits at the right: from \(lit.min() ?? 0) pt")
      let end = lit.max() ?? 0
      #expect(
        abs(end - (width - padding)) <= 1,
        "the accent button ends at \(end) pt, not the window's padding \(padding) pt in from the right edge")
      #expect(width - end >= 4, "the accent button keeps at least 4 pt from the right edge: \(width - end) pt")
    }
  }

  /// While a reduction runs, its spinner sits in the Report tab's button row just left of the buttons, as frame 08 sets
  /// the row, and not across the pane from them.
  @Test @MainActor func theReducingSpinnerSitsJustLeftOfTheButtons() throws {
    let window = try bytes(NSColor(Look.window))
    let padding = try windowPadding()
    try withTemporaryStorageRoot {
      let model = AppModel(notifications: NotificationCenter())
      ReportFixture.show(nil, in: model)
      /// The columns, in points, where the buttons' row draws other than the window colour, from the pane's left: the
      /// split's divider is at 279 pt in the tab, the window's padding further right.
      @MainActor func drawn() throws -> [Int] {
        let image = try #require(try render(inWindow(ReportTab(model: model)), size: Self.tabSize).cgImage)
        let data = try pixels(image)
        var found: Set<Int> = []
        for y in (2 * padding)..<(2 * (padding + Int(Look.buttonHeight))) {
          for x in (2 * (281 + padding))..<image.width {
            let i = (y * image.width + x) * 4
            if !(0..<3).allSatisfy({ abs(Int(data[i + $0]) - window[$0]) <= 6 }) { found.insert(x / 2 - padding) }
          }
        }
        return found.sorted()
      }
      let buttons = try #require(try drawn().first, "the buttons are drawn")
      model.reducingSelection = model.selected
      let spinner = try drawn().filter { $0 < buttons }
      #expect(!spinner.isEmpty, "a spinner is drawn left of the buttons, which start at \(buttons) pt")
      #expect(
        spinner.allSatisfy { $0 >= buttons - 40 },
        "the spinner sits beside the buttons: from \(spinner.first ?? 0) pt, the buttons from \(buttons) pt")
    }
  }

  /// The Report tab's pane is inset as frame 08 insets the report: its content starts the library's pane padding right
  /// of the split's divider. The window's padding round the tabs insets the other edges, as it does the other tabs'.
  @Test @MainActor func theReportTabsPaneIsInsetFromTheDivider() throws {
    let window = try bytes(NSColor(Look.window))
    try withTemporaryStorageRoot {
      let model = AppModel(notifications: NotificationCenter())
      ReportFixture.show(nil, in: model)
      let image = try #require(try render(inWindow(ReportTab(model: model)), size: Self.tabSize).cgImage)
      let data = try pixels(image)
      let inset = 2 * (try windowPadding())
      // in pixels, at 2x: whether (x, y) draws other than the window colour
      func drawn(_ x: Int, _ y: Int) -> Bool {
        let i = (y * image.width + x) * 4
        return !(0..<3).allSatisfy { abs(Int(data[i + $0]) - window[$0]) <= 6 }
      }
      let rows = inset..<(image.height - inset)
      // the split's divider is the first column right of the list's 200 pt drawn from top to bottom of the tab; the
      // pane starts right of it
      let divider = try #require((400..<image.width).first { x in rows.allSatisfy { drawn(x, $0) } }, "a divider")
      let pane = try #require((divider..<image.width).first { x in !rows.allSatisfy { drawn(x, $0) } })
      let left = try #require((pane..<image.width).first { x in rows.contains { drawn(x, $0) } }, "the pane's content")
      let padding = 2 * Int(RiggingNotched.Space.gapPane)
      // the pane's first glyph, the S of Select, starts a little right of its line's leading edge
      #expect(
        (padding..<(padding + 4)).contains(left - pane),
        "the content starts \(Double(left - pane) / 2) pt right of the divider, not \(padding / 2) pt")
    }
  }

  /// The window keeps the Report tab's content off its edges: nothing but the window colour is drawn within 4 pt of the
  /// left, top or right edge, as design rule R1 asks of labels.
  @Test @MainActor func theReportTabsContentKeepsFourPointsFromTheWindowsEdges() throws {
    let window = try bytes(NSColor(Look.window))
    try withTemporaryStorageRoot {
      let model = AppModel(notifications: NotificationCenter())
      ReportFixture.show(nil, in: model)
      let image = try #require(try render(inWindow(ReportTab(model: model)), size: Self.tabSize).cgImage)
      let data = try pixels(image)
      let band = 2 * 4
      func drawn(_ x: Int, _ y: Int) -> Bool {
        let i = (y * image.width + x) * 4
        return !(0..<3).allSatisfy { abs(Int(data[i + $0]) - window[$0]) <= 6 }
      }
      let edges: [(String, Bool)] = [
        ("left", (0..<band).contains { x in (0..<image.height).contains { drawn(x, $0) } }),
        ("right", ((image.width - band)..<image.width).contains { x in (0..<image.height).contains { drawn(x, $0) } }),
        ("top", (0..<band).contains { y in (0..<image.width).contains { drawn($0, y) } }),
      ]
      for (side, touched) in edges {
        #expect(!touched, "content is drawn within 4 pt of the window's \(side) edge")
      }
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

  /// The report's capped lines and checks read as they always have, the state word and the rest one string, and take
  /// the state's colour: capped, passed (the library's, as frame 08 draws Pass), failed.
  @Test @MainActor func aStateLineReadsAsOneStringInItsStatesColour() throws {
    let cap = cappedLine(
      StatusCap(reason: .simulatedObserver, status: .seed, detail: "the answers came from a simulated observer"))
    #expect(cap.text == "Capped at seed: simulated-observer. the answers came from a simulated observer")
    #expect(cap.word == "Capped" && cap.colour == Look.capped)
    let pass = checkLine(passed: true, name: "blocks", detail: "eight blocks, each with its practice dot")
    #expect(pass.text == "Pass blocks: eight blocks, each with its practice dot")
    #expect(pass.word == "Pass" && pass.colour == Look.passed)
    #expect(try bytes(NSColor(Look.passed)) == bytes(NSColor(RiggingNotched.Dark.statePassed)))
    let fail = checkLine(passed: false, name: "lapses", detail: "6% of catch trials missed, over 5%")
    #expect(fail.text == "Fail lapses: 6% of catch trials missed, over 5%")
    #expect(fail.word == "Fail" && fail.colour == Look.failed)
  }

  /// A state line colours only a dot and its word, as frame 08 draws a capped line and a check: the rest is the
  /// secondary text colour, and nothing from where the rest begins is the state's colour.
  @Test @MainActor func aStateLineColoursItsDotAndWordAndNotTheRest() throws {
    let state = try bytes(NSColor(Look.failed))
    let secondary = try blend(Look.secondary, over: try bytes(NSColor(Look.window)))
    let line = checkLine(passed: false, name: "lapses", detail: "6% of catch trials missed, over 5%")
    let size = CGSize(width: 600, height: 40)
    let image = try #require(
      try render(line.frame(maxWidth: .infinity, alignment: .leading).measureLook(), size: size).cgImage)
    let stateColumns = try columns(of: state, in: image, rows: 0..<40)
    let restColumns = try columns(of: secondary, in: image, rows: 0..<40)
    let dot = Int(Look.stateDot)
    // the dot is a filled circle 8 pt across, about 200 px at 2x, and 6 pt clear of the word
    #expect(stateColumns.filter { $0 < dot }.count > 100, "the dot: \(stateColumns.filter { $0 < dot }.count) px")
    #expect(!stateColumns.contains { (dot..<(dot + 5)).contains($0) }, "the dot stands apart from the word")
    #expect(stateColumns.contains { $0 >= dot + 5 }, "the word is in the state's colour")
    // the rest, "lapses: " and a 34-character detail, has several times the pixels of the 4-letter word in whatever
    // width this Mac draws text: about 12 times here at 2x
    let word = stateColumns.filter { $0 >= dot + 5 }.count
    #expect(
      restColumns.count > 3 * word,
      "the rest is in the secondary colour: \(restColumns.count) px, not over 3 times the word's \(word) px")
    #expect(
      (stateColumns.max() ?? .max) < (restColumns.min() ?? .min),
      "the state's colour reaches \(stateColumns.max() ?? 0) pt, the rest starts at \(restColumns.min() ?? 0) pt")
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

  /// The report's estimate sits in a well, as frame 08 draws it: the library's raised fill inside one rim of its window
  /// line, one point wide and alike on all four sides, and the well as tall as the contour's aspect asks, within
  /// `Look.wellHeight`, so a wide contour leaves no empty band under it.
  @Test @MainActor func theReportsEstimateSitsInAWellSizedToItsContour() throws {
    let window = try bytes(NSColor(Look.window))
    let fill = try blend(Look.wellFill, over: window)
    // the rim is drawn over the fill
    let rim = try blend(Look.wellRim, over: fill)
    func near(_ a: [Int], _ b: [Int]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) <= 2 } }
    #expect(!near(fill, rim) && !near(fill, window), "the fill and the rim each show against the window")
    // the well is 500 pt wide, 10 pt in from the left and the top, and pads the plot by 24 pt: the plot is 452 pt wide.
    // With the plot's 6 px margin, a contour 388 × 88 px is 4 wide to 1 high, 113 pt; a square one is held to 220 pt,
    // and one 20 wide to 1 high to 64 pt
    for (width, height, plot) in [(388.0, 88.0, 113), (88, 88, 220), (988, 38, 64)] {
      let contour = [(0.0, 0.0), (0, height), (width, height), (width, 0)].map { Point<PanelPixels>(x: $0.0, y: $0.1) }
      let mark = EstimatePlot.Mark(
        point: Point(x: width / 2, y: height - 1), normal: Vector(dx: 0, dy: 1), offset: 1, lower: 0.5, upper: 1.5,
        vernier: false)
      let estimate = EstimatePlot(contour: contour, marks: [mark], reported: nil)
      let view = Well(aspect: estimate.aspect) { estimate }.padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).measureLook()
      let image = try #require(try render(view, size: CGSize(width: 520, height: 300)).cgImage)
      let name = "a contour \(Int(width)) × \(Int(height)) px"
      // at 2x: the rim's two pixels on each side, then the fill
      let bottom = 2 * (10 + 24 + plot + 24) - 1
      let (left, right, top) = (20, 2 * 510 - 1, 20)
      let (midX, midY) = (2 * 260, (top + bottom) / 2)
      for (side, x, y, dx, dy) in [
        ("left", left, midY, 1, 0), ("right", right, midY, -1, 0), ("top", midX, top, 0, 1),
        ("bottom", midX, bottom, 0, -1),
      ] {
        let edge = try [pixel(image, x, y), pixel(image, x + dx, y + dy)]
        #expect(edge.allSatisfy { near($0, rim) }, "\(name): the rim at the \(side) is \(edge), not \(rim)")
        let inside = try pixel(image, x + 2 * dx, y + 2 * dy)
        #expect(near(inside, fill), "\(name): one point in from the \(side), \(inside) is not the fill \(fill)")
        let outside = try pixel(image, x - dx, y - dy)
        #expect(near(outside, window), "\(name): outside the \(side) rim, \(outside) is not the window \(window)")
      }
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

  /// The inspector's outline sits in the same well as the report's estimate, as frame 09 draws it: the library's raised
  /// fill inside one rim of its window line, alike on all four sides, a block's space under the buttons, and the well
  /// as tall as the outline's aspect asks, within `Look.wellHeight`, so no empty band is left under the outline.
  @Test @MainActor func theInspectorsOutlineSitsInAWellSizedToIt() throws {
    let window = try bytes(NSColor(Look.window))
    let fill = try blend(Look.wellFill, over: window)
    let rim = try blend(Look.wellRim, over: fill)
    func near(_ a: [Int], _ b: [Int]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) <= 2 } }
    try withTemporaryStorageRoot {
      let model = AppModel(notifications: NotificationCenter())
      let profile = try syntheticProfile()
      model.inspected = profile
      // the tab 10 pt in from every edge of the picture, so the well's rim has the window outside it
      let view = InspectorTab(model: model).padding(10).measureLook()
      let image = try #require(try render(view, size: Self.tabSize).cgImage)
      let (inset, pad) = (10.0, Double(RiggingNotched.Space.s5))
      let aspect = try #require(ProfileShape(profile: profile).aspect)
      let plot = Self.tabSize.width - 2 * inset - 2 * pad
      let expected = 2 * (min(max(plot / aspect, Look.wellHeight.lowerBound), Look.wellHeight.upperBound) + 2 * pad)
      // at 2x, down a column 40 pt in from the well's right, clear of its rounded corners, under the buttons' row and
      // right of the lines of text: the first and the last pixel other than the window are the well's top and bottom
      // rims
      let x = 2 * Int(Self.tabSize.width - inset - 40)
      let buttons = 2 * Int(inset + Look.buttonHeight)
      let column = try (buttons..<image.height).filter { !near(try pixel(image, x, $0), window) }
      let top = try #require(column.first, "a well under the buttons")
      let bottom = try #require(column.last)
      #expect(
        abs(top - buttons - 2 * Int(RiggingNotched.Space.s3)) <= 1,
        "the well starts \(Double(top - buttons) / 2) pt under the buttons, not a block's \(RiggingNotched.Space.s3) pt"
      )
      #expect(
        abs(Double(bottom - top + 1) - expected) <= 2,
        "the well is \(Double(bottom - top + 1) / 2) pt tall, not the \(expected / 2) pt the outline's aspect asks")
      let (left, right) = (2 * Int(inset), 2 * Int(Self.tabSize.width - inset) - 1)
      let midY = (top + bottom) / 2
      for (side, x, y, dx, dy) in [
        ("left", left, midY, 1, 0), ("right", right, midY, -1, 0), ("top", x, top, 0, 1), ("bottom", x, bottom, 0, -1),
      ] {
        let edge = try pixel(image, x, y)
        #expect(near(edge, rim), "the rim at the \(side) is \(edge), not \(rim)")
        let inside = try pixel(image, x + 2 * dx, y + 2 * dy)
        #expect(near(inside, fill), "one point in from the \(side), \(inside) is not the fill \(fill)")
        let outside = try pixel(image, x - dx, y - dy)
        #expect(near(outside, window), "outside the \(side) rim, \(outside) is not the window \(window)")
      }
    }
  }

  /// The inspector's lines under its well are spaced and graded as frame 09 sets them: a line every 24 pt, the
  /// profile's id in the primary text colour, and the three lines under it in the secondary, which never reaches the
  /// primary colour.
  @Test @MainActor func theInspectorsLinesAreSpacedAndGradedAsFrame09SetsThem() throws {
    let window = try bytes(NSColor(Look.window))
    let primary = try blend(Look.text, over: window)
    func near(_ a: [Int], _ b: [Int], within: Int) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) <= within } }
    try withTemporaryStorageRoot {
      let model = AppModel(notifications: NotificationCenter())
      model.inspected = try syntheticProfile()
      let image = try #require(try render(inWindow(InspectorTab(model: model)), size: Self.tabSize).cgImage)
      let data = try pixels(image)
      // in pixels, at 2x: the sRGB bytes at (x, y)
      func colour(_ x: Int, _ y: Int) -> [Int] {
        let i = (y * image.width + x) * 4
        return (0..<3).map { Int(data[i + $0]) }
      }
      // the well's bottom rim is the last row drawn down a column 40 pt in from the right, which no line reaches
      let column = image.width - 80
      let well = try #require(
        (0..<image.height).last { !near(colour(column, $0), window, within: 2) }, "a well above the lines")
      // the rows under the well with text in them, left of that column, and the lines as runs of those rows
      let textColumns = 0..<column
      let rows = ((well + 1)..<image.height).filter { y in
        textColumns.contains { !near(colour($0, y), window, within: 2) }
      }
      var lines: [ClosedRange<Int>] = []
      for y in rows {
        if let last = lines.last, y - last.upperBound <= 3 {
          lines[lines.count - 1] = last.lowerBound...y
        } else {
          lines.append(y...y)
        }
      }
      try #require(lines.count == 4, "the id and three lines under it: \(lines.count) lines")
      for (above, below) in zip(lines, lines.dropFirst()) {
        let pitch = Double(below.lowerBound - above.lowerBound) / 2
        #expect(abs(pitch - 24) <= 1.5, "a line every \(pitch) pt, not frame 09's 24 pt")
      }
      @MainActor func primaryPixels(_ line: ClosedRange<Int>) -> Int {
        line.reduce(0) { sum, y in sum + textColumns.filter { near(colour($0, y), primary, within: 6) }.count }
      }
      #expect(primaryPixels(lines[0]) > 50, "the id is in the primary text colour: \(primaryPixels(lines[0])) px")
      for (index, line) in lines.dropFirst().enumerated() {
        #expect(
          primaryPixels(line) == 0,
          "line \(index + 2) is in the secondary text colour, yet \(primaryPixels(line)) px are the primary")
      }
    }
  }

  /// A button built disabled is drawn disabled, the primary and the others alike, as Run probe is in a scaled mode and
  /// Reduce selected with nothing selected: its row draws it as the same row under `.disabled(true)` does, and not as
  /// it draws the button built enabled.
  @Test @MainActor func aRowButtonBuiltDisabledIsDrawnDisabled() throws {
    let size = CGSize(width: 320, height: 40)
    func drawn<V: View>(_ row: V) throws -> [UInt8] {
      try pixels(try #require(try render(row.measureLook(), size: size).cgImage))
    }
    let rows: [(name: String, row: @MainActor (Bool) -> ButtonRow)] = [
      ("the primary", { ButtonRow(primary: RowButton("Run probe", enabled: $0) {}) }),
      ("a plain button", { ButtonRow(buttons: [RowButton(.exportLogs, enabled: $0) {}]) }),
    ]
    for (name, row) in rows {
      let disabled = try drawn(row(false))
      let asEnabled = try disabled == drawn(row(true))
      #expect(!asEnabled, "the row draws \(name) built disabled as it draws it built enabled")
      let asDisabled = try disabled == drawn(row(true).disabled(true))
      #expect(asDisabled, "the row draws \(name) built disabled other than under .disabled(true)")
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
  /// `image` saved as `measure-NAME.png` in `folder`.
  private func save(_ image: CGImage, _ name: String, in folder: URL) throws {
    let url = folder.appendingPathComponent("measure-\(name).png")
    let out = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(out, image, nil)
    #expect(CGImageDestinationFinalize(out))
  }

  /// The Measure and Inspector tabs, and the Report: a session whose every check passed, with Details closed and open,
  /// and a session with failed checks, Details closed.
  @Test @MainActor func savesTheTabs() throws {
    let folder = try #require(snapshotFolder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let passing = try ReportFixture.passing()
    let failed = passing.checks.filter { !$0.passed }
    try #require(
      failed.isEmpty,
      "every check passes: \(failed.map { "\($0.name): \($0.detail)" })")
    let failing = try ReportFixture.report()
    try #require(!failing.checks.filter { !$0.passed }.isEmpty, "a check fails")
    let suite = "NotchedMeasureTests.snapshots.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    try withTemporaryStorageRoot {
      let model = AppModel(defaults: defaults, notifications: NotificationCenter())
      // the Measure tab tall enough to show it whole, down to its last buttons
      let heights = ["measure": 1040.0, "inspector": 620]
      for (name, view) in tabs(model, inspecting: try syntheticProfile()) {
        guard let height = heights[name] else { continue }
        try save(try #require(try render(view, size: CGSize(width: 760, height: height)).cgImage), name, in: folder)
      }
      let report = AnyView(inWindow(ReportTab(model: model)))
      for (name, shown, open, height) in [
        ("report-closed", passing, false, 620.0), ("report-open", passing, true, 1620),
        ("report-failed", failing, false, 620),
      ] {
        ReportFixture.show(shown, in: model)
        model.reportDetailsOpen = open
        try save(try #require(try render(report, size: CGSize(width: 760, height: height)).cgImage), name, in: folder)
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

  /// The report's buttons with the export profile shown, before a save and after one, the command under the pointer
  /// so its Copy chip shows.
  @Test @MainActor func savesTheReportActions() throws {
    let folder = try #require(snapshotFolder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try withTemporaryStorageRoot {
      let model = AppModel(notifications: NotificationCenter())
      let profile = try syntheticProfile()
      for (name, path, height) in [("before", nil, 72), ("after", "/Users/observer/Documents/\(profile.id).json", 112)]
        as [(String, String?, Double)]
      {
        model.exportedPath = path
        let view = ReportActions(model: model, profile: profile, commandHovered: true).padding(RiggingNotched.Space.s3)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).measureLook()
        let image = try #require(try render(view, size: CGSize(width: 760, height: height)).cgImage)
        let url = folder.appendingPathComponent("measure-export-\(name).png")
        let out = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(out, image, nil)
        #expect(CGImageDestinationFinalize(out))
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
