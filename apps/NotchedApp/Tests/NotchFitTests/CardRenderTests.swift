import AppKit
import CoreGraphics
import NotchFitCore
import NotchedCore
import NotchedDesign
import Rigging
import SwiftUI
import Testing

@testable import NotchFit

/// What `view` draws now, by AppKit at 2x into an sRGB bitmap. The scale is fixed here because the screen's is not:
/// `bitmapImageRepForCachingDisplay` follows the screen's backing scale, 1x on some Macs, and the tests that draw
/// through AppKit read pixels as drawn at 2x.
@MainActor func draw(_ view: NSView) throws -> NSBitmapImageRep {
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

/// A drawn picture's pixels as premultiplied sRGB RGBA bytes, row-major from the top.
struct Pixels {
  let width: Int
  let height: Int
  private let bytes: [UInt8]

  init(_ image: CGImage) throws {
    width = image.width
    height = image.height
    var data = [UInt8](repeating: 0, count: width * height * 4)
    let context = try #require(
      CGContext(
        data: &data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    bytes = data
  }

  subscript(x: Int, y: Int) -> [UInt8] {
    let i = (y * width + x) * 4
    return Array(bytes[i..<i + 4])
  }

  /// Whether the pixel at (x, y) is `colour`, without building an array for it.
  func holds(_ colour: [UInt8], _ x: Int, _ y: Int) -> Bool {
    let i = (y * width + x) * 4
    return bytes[i] == colour[0] && bytes[i + 1] == colour[1] && bytes[i + 2] == colour[2] && bytes[i + 3] == colour[3]
  }

  /// Whether nothing is drawn at (x, y).
  func isClear(_ x: Int, _ y: Int) -> Bool { bytes[(y * width + x) * 4 + 3] == 0 }
}

/// R1 and R8 as pixels: a card attached to the notch is `#000000` with an even ring and no shadow, pads its content by
/// the padding its corners round from, and a card away from the notch is not black.
@Suite struct CardRenderTests {
  private let render = RenderTests()
  /// The pictures are drawn at 2×, inside 20 pt of clear space on every side.
  private let scale = 2
  private let margin = 2 * 20
  private let black: [UInt8] = [0, 0, 0, 255]

  /// The card's one-point ring over its black fill: the library's `hudEdge`, white at 16%.
  private var ring: [UInt8] {
    let ns = NSColor(RiggingNotched.Dark.hudEdge).usingColorSpace(.sRGB)!
    let grey = UInt8((ns.whiteComponentOverBlack * 255).rounded())
    return [grey, grey, grey, 255]
  }

  /// The pixels from the middle of each side of the card inwards, `depth` of them: left, right, top, bottom.
  private func sides(of p: Pixels, depth: Int) -> [[[UInt8]]] {
    let midX = p.width / 2
    let midY = p.height / 2
    return [
      (0..<depth).map { p[margin + $0, midY] }, (0..<depth).map { p[p.width - margin - 1 - $0, midY] },
      (0..<depth).map { p[midX, margin + $0] }, (0..<depth).map { p[midX, p.height - margin - 1 - $0] },
    ]
  }

  /// The ring is `scale` pixels of one colour on all four sides, with black after it as far as the content, and
  /// everything outside the card is clear: no shadow reaches past its edge.
  private func expectABlackCardWithAnEvenRing(_ p: Pixels, _ name: String) {
    let padding = scale * Int(NotchCard.padding)
    for (side, pixels) in zip(["left", "right", "top", "bottom"], sides(of: p, depth: padding)) {
      let rim: [[UInt8]] = Array(pixels.prefix(scale))
      let ringRun: [[UInt8]] = Array(repeating: ring, count: scale)
      #expect(rim == ringRun, "\(name): the ring at the \(side)")
      let inside: [[UInt8]] = Array(pixels.dropFirst(scale))
      let blackRun: [[UInt8]] = Array(repeating: black, count: padding - scale)
      #expect(inside == blackRun, "\(name): #000000 inside the ring at the \(side)")
    }
    var outside = 0
    for y in 0..<p.height {
      for x in 0..<p.width where x < margin || x >= p.width - margin || y < margin || y >= p.height - margin {
        if !p.isClear(x, y) { outside += 1 }
      }
    }
    #expect(outside == 0, "\(name): \(outside) pixels are drawn outside the card")
  }

  @Test @MainActor func aCardAtTheNotchIsBlackWithAnEvenRingAndNoShadow() throws {
    let empty = try Pixels(render.render(Color.clear.frame(height: 120).fitCard(width: 200)))
    expectABlackCardWithAnEvenRing(empty, "an empty card")
    // every pixel inside the ring, clear of the rounded corners, is exactly #000000; a continuous corner begins
    // about 1.53 radii from the card's corner
    let corner = scale * Int((1.6 * NotchCard.radius()).rounded(.up))
    var notBlack = 0
    for y in (margin + scale)..<(empty.height - margin - scale) {
      for x in (margin + scale)..<(empty.width - margin - scale) {
        let inCorner =
          (x < margin + corner || x >= empty.width - margin - corner)
          && (y < margin + corner || y >= empty.height - margin - corner)
        if !inCorner && !empty.holds(black, x, y) { notBlack += 1 }
      }
    }
    #expect(notBlack == 0, "\(notBlack) pixels inside the ring are not #000000")

    let hud = try Pixels(render.render(HUDCard(hud: render.staged(.box).hud)))
    expectABlackCardWithAnEvenRing(hud, "the HUD")
    expectABlackCardWithAnEvenRing(try Pixels(render.render(QuitCard())), "the Quit card")
    for edge in [EdgeCase.noNotch, .noBuiltInDisplay, .scaled] {
      expectABlackCardWithAnEvenRing(try Pixels(render.render(EdgeCaseCard(edge: edge))), edge.tag)
    }
  }

  /// The card's own padding is the padding its corners round from, and its outline is a rounded rectangle of the
  /// notch's radius plus that padding.
  @Test @MainActor func aCardPadsItsContentByThePaddingItsCornersRoundFrom() throws {
    let side = 40.0
    let width = side + 2 * NotchCard.padding
    let card = try Pixels(
      render.render(Rectangle().fill(Palette.accent).frame(width: side, height: side).fitCard(width: width)))
    let accent = try Pixels(render.render(Rectangle().fill(Palette.accent).frame(width: 1, height: 1)))[margin, margin]
    var xs: [Int] = []
    var ys: [Int] = []
    for y in 0..<card.height {
      for x in 0..<card.width where card.holds(accent, x, y) {
        xs.append(x)
        ys.append(y)
      }
    }
    let inset = margin + scale * Int(NotchCard.padding)
    #expect(xs.min() == inset && ys.min() == inset, "the content starts \(xs.min() ?? -1), \(ys.min() ?? -1) px in")
    #expect(xs.max() == card.width - inset - 1 && ys.max() == card.height - inset - 1)

    let radius = NotchCard.referenceNotchRadius + NotchCard.padding
    let outline = try Pixels(
      render.render(
        RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Palette.surface)
          .frame(width: width, height: width)))
    #expect(outline.width == card.width && outline.height == card.height)
    var differing = 0
    for y in 0..<card.height {
      for x in 0..<card.width where card.isClear(x, y) != outline.isClear(x, y) { differing += 1 }
    }
    #expect(differing == 0, "the card's outline differs from a radius of \(radius) in \(differing) pixels")
  }

  /// A display outline whose two lower notch corners are circles of `left` and `right` px, every other piece square.
  private func outline(left: Double, right: Double) -> ScreenOutline.Source {
    let square = BezelPieceFit(curve: .square, radius: 0, deviation: 0)
    return ScreenOutline.Source(
      osBuild: "26C62", scale: 1, frame: (1512, 982), panelScale: 2,
      fits: BezelPathFits(
        topLeft: square, topRight: square, bottomLeft: square, bottomRight: square, leftShoulder: square,
        rightShoulder: square, leftLowerNotchCorner: BezelPieceFit(curve: .circular, radius: left, deviation: 0),
        rightLowerNotchCorner: BezelPieceFit(curve: .circular, radius: right, deviation: 0)))
  }

  /// A session on the Mac17,2 display's reported rectangle that starts from `start`, the reported box by default.
  private func session(
    start: HandFit? = nil, fromSeed: Bool = false, outline: ScreenOutline.Source? = nil
  ) -> FitSession {
    let reported = HandFit.start(
      panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
    return FitSession(
      reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start ?? reported, replacesSeed: false,
      startedFromSeed: fromSeed, outlineSource: outline)
  }

  /// A card at the notch rounds from the notch the fit started from, in points by the screen's scale: the display
  /// outline's lower corners, else the saved seed's, else the reference notch's, as while a hole is fitted (R8).
  @Test func theCardRoundsFromTheNotchTheFitStartedFrom() throws {
    let fromOutline = session(outline: outline(left: 40, right: 44))
    #expect(fromOutline.cardNotchRadius(scale: 2) == 21, "the mean of the outline's two lower corners, in points")
    var seed = HandFit(panelWidth: 3024, panelHeight: 1964, halfWidth: 185, depth: 64)
    seed.setCircularCorner(30)
    seed.split()
    seed.setCircularCorner(20, side: .left)
    let fromSeed = session(start: seed, fromSeed: true)
    #expect(fromSeed.cardNotchRadius(scale: 2) == 12.5, "the mean of the seed's two lower corners, in points")
    #expect(session(start: seed, fromSeed: true, outline: outline(left: 40, right: 44)).cardNotchRadius(scale: 2) == 21)
    // the reported box says nothing of the notch's radius
    #expect(session().cardNotchRadius(scale: 2) == NotchCard.referenceNotchRadius)
    #expect(session(start: seed).cardNotchRadius(scale: 2) == NotchCard.referenceNotchRadius)
    // tuning the corner leaves the card as it was
    var tuned = fromSeed
    for key in [FitKey.adjust, .right, .right, .right] { _ = tuned.press(key) }
    // the seed's sides open at their mean, 25 px
    try #require(tuned.stage == .corners && tuned.fit.cornerX == 28)
    #expect(tuned.cardNotchRadius(scale: 2) == 12.5)
    var hole = fromOutline
    _ = hole.press(.mode)
    try #require(hole.kind == .hole)
    #expect(hole.cardNotchRadius(scale: 2) == NotchCard.referenceNotchRadius)
  }

  /// The pixels left clear in the top left corner of the card `p` draws, in a square of `side` px from the card's
  /// edges: the rounder the corner, the more. A pixel at least half covered counts as drawn.
  private func clearInTheCorner(of p: Pixels, side: Int) throws -> Int {
    func drawn(_ x: Int, _ y: Int) -> Bool { p[x, y][3] >= 128 }
    let top = try #require((0..<p.height).first { drawn(p.width / 2, $0) })
    let left = try #require((0..<p.width).first { drawn($0, top + side) })
    var clear = 0
    for y in top..<(top + side) {
      for x in left..<(left + side) where !drawn(x, y) { clear += 1 }
    }
    return clear
  }

  /// The window's card rounds from the notch radius of the session it shows, not the reference notch's.
  @Test @MainActor func theWindowsCardRoundsFromTheSessionsNotch() throws {
    let geometry = DisplayGeometry(
      panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
      pointHeight: 982)
    let model = FitModel(
      session: session(outline: outline(left: 40, right: 40)),
      review: ReviewContext(display: "", seedPath: "", previousName: ""))
    let window = try Pixels(render.render(FitRootView(model: model, layout: FitLayout(geometry: geometry))))
    func card(notch: Double) throws -> Pixels {
      try Pixels(
        render.render(Color.clear.frame(height: 200).fitCard(width: HUDCard.width).environment(\.notchRadius, notch)))
    }
    // a card at a 20 pt notch rounds by 36 pt, 72 px, and its continuous corner lies within 1.6 radii, 116 px
    let side = 116
    let drawn = try clearInTheCorner(of: window, side: side)
    let session = try clearInTheCorner(of: try card(notch: 20), side: side)
    let reference = try clearInTheCorner(of: try card(notch: NotchCard.referenceNotchRadius), side: side)
    #expect(session - reference > 500, "the two radii leave \(session) and \(reference) px clear")
    #expect(
      abs(drawn - session) <= 8,
      "the card leaves \(drawn) px clear, a 20 pt notch \(session), the reference \(reference)")
  }

  /// The first `depth` pixels in from each side of what `p` draws, `along` of the way down or across it: left, right,
  /// top, bottom. Each side is where the drawing starts on that line, read from the pixels: a view of a fractional
  /// size ends on a whole pixel that the picture's own size does not give.
  private func edges(of p: Pixels, depth: Int, along: Double = 0.5) throws -> [[[UInt8]]] {
    let x = margin + Int(Double(p.width - 2 * margin) * along)
    let y = margin + Int(Double(p.height - 2 * margin) * along)
    let left = try #require((0..<p.width).first { !p.isClear($0, y) })
    let right = try #require((0..<p.width).last { !p.isClear($0, y) })
    let top = try #require((0..<p.height).first { !p.isClear(x, $0) })
    let bottom = try #require((0..<p.height).last { !p.isClear(x, $0) })
    #expect(left == margin && top == margin, "the drawing starts \(left), \(top) px in")
    #expect(p.width - margin - 1 - right <= 1 && p.height - margin - 1 - bottom <= 1, "and ends at the far margin")
    return [
      (0..<depth).map { p[left + $0, y] }, (0..<depth).map { p[right - $0, y] },
      (0..<depth).map { p[x, top + $0] }, (0..<depth).map { p[x, bottom - $0] },
    ]
  }

  /// The opaque sRGB bytes of `layers` drawn one over the other on black, the first lowest.
  private func onBlack(_ layers: Color...) -> [UInt8] {
    var under = [0.0, 0.0, 0.0]
    for layer in layers {
      let ns = NSColor(layer).usingColorSpace(.sRGB)!
      let top = [ns.redComponent, ns.greenComponent, ns.blueComponent].map(Double.init)
      let alpha = Double(ns.alphaComponent)
      under = zip(top, under).map { (over: Double, base: Double) -> Double in
        let blended: Double = over * alpha + base * (1 - alpha)
        return blended
      }
    }
    let channels: [UInt8] = under.map { (channel: Double) -> UInt8 in UInt8((channel * 255).rounded()) }
    return channels + [255]
  }

  /// The card's ring colour drawn over an opaque `pixel`.
  private func ring(over pixel: [UInt8]) -> [UInt8] {
    let ns = NSColor(RiggingNotched.Dark.hudEdge).usingColorSpace(.sRGB)!
    let top = [ns.redComponent, ns.greenComponent, ns.blueComponent].map(Double.init)
    let alpha = Double(ns.alphaComponent)
    let channels: [UInt8] = zip(top, pixel.prefix(3)).map { (over: Double, under: UInt8) -> UInt8 in
      let base: Double = Double(under) / 255
      let blended: Double = over * alpha + base * (1 - alpha)
      return UInt8((blended * 255).rounded())
    }
    return channels + [255]
  }

  /// Whether `pixel` is `colour` to within 2 in every channel: the renderer blends in its own precision.
  private func near(_ pixel: [UInt8], _ colour: [UInt8]) -> Bool {
    zip(pixel, colour).allSatisfy { abs(Int($0) - Int($1)) <= 2 }
  }

  /// A preview's well is black on a black card, so its edge is an even one-point rim of the card's ring colour on
  /// all four sides, with the well's black inside it.
  @Test @MainActor func everyPreviewWellHasAnEvenRim() throws {
    let review = render.staged(.review)
    // each read where its sides are straight and bare: off the outline's centre line, and at the middle of the map,
    // whose sides are little longer than its two corners
    let wells: [(String, Double, AnyView)] = [
      ("the outline preview", 0.4, AnyView(OutlinePreview(fit: review.fit))),
      ("the hole preview", 0.4, AnyView(HolePreview(hole: review.hole))),
      ("the screen map", 0.5, AnyView(ScreenMap(corners: [.topLeft, .topRight]))),
    ]
    for (name, along, view) in wells {
      let sides = try edges(of: try Pixels(render.render(view)), depth: scale + 1, along: along)
      for (side, pixels) in zip(["left", "right", "top", "bottom"], sides) {
        let rim: [[UInt8]] = Array(pixels.prefix(scale))
        let ringRun: [[UInt8]] = Array(repeating: ring, count: scale)
        #expect(rim == ringRun, "\(name): the rim at the \(side)")
        #expect(pixels[scale] == black, "\(name): the well's black inside the rim at the \(side)")
      }
    }
  }

  /// The rule under a card's stages is one point of the card's ring colour across its content, as the ring is: the
  /// app's own line, not macOS's separator, which shows through a colour laid over it.
  @Test @MainActor func theRuleUnderTheStagesIsOnePointOfTheRingColour() throws {
    let cards = [
      ("the HUD", try Pixels(render.render(HUDCard(hud: render.staged(.box).hud)))),
      (
        "the Review card",
        try Pixels(
          render.render(
            ReviewCard(
              session: render.staged(.review), context: ReviewContext(display: "", seedPath: "", previousName: ""))))
      ),
    ]
    let inset = margin + scale * Int(NotchCard.padding)
    for (name, p) in cards {
      let content = inset..<(p.width - inset)
      // a row that holds one colour other than black across the whole content
      func rule(_ y: Int) -> [UInt8]? {
        let first = p[content.lowerBound, y]
        guard first != black, content.allSatisfy({ p.holds(first, $0, y) }) else { return nil }
        return first
      }
      // the first such rows from the top: the stages above it hold black between their dots and names
      let top = try #require((inset..<(p.height - inset)).first { rule($0) != nil }, "\(name): no rule is drawn")
      let rows = (top..<(p.height - inset)).prefix { rule($0) != nil }
      #expect(rows.count == scale, "\(name): the rule is \(rows.count) px high")
      #expect(rows.allSatisfy { rule($0) == ring }, "\(name): the rule is \(rule(top) ?? []), the ring \(ring)")
    }
  }

  /// The crop of a screen corner fills its well with a drawing, grey for glass and black for bezel, so its rim is the
  /// same one point of the ring colour over whatever the drawing holds there, on all four sides.
  @Test @MainActor func theCropOfAScreenCornerHasAnEvenRimOverItsDrawing() throws {
    // a corner large enough that the crop lies off the panel's corner, so no screen edge runs under the rim
    let large = Dictionary(
      uniqueKeysWithValues: ScreenCornerID.allCases.map {
        ($0, ScreenCornerOrigin.reported(.superellipse(radius: 400, exponent: 4)))
      })
    let inset = try #require(screenCornerSession(outline: large).hud.inset)
    #expect(inset.crop.x > 0 && inset.crop.y > 0, "the crop starts \(inset.crop.x), \(inset.crop.y) px off the corner")
    let sides = try edges(of: try Pixels(render.render(ScreenCornerInsetView(inset: inset))), depth: scale + 1)
    var under: Set<[UInt8]> = []
    for (side, pixels) in zip(["left", "right", "top", "bottom"], sides) {
      let inside = pixels[scale]
      under.insert(inside)
      let rim = ring(over: inside)
      #expect(pixels.prefix(scale).allSatisfy { near($0, rim) }, "the rim at the \(side) is \(pixels), over \(inside)")
    }
    #expect(under == [black, [0x55, 0x55, 0x5c, 255]], "the sides show bezel and glass: \(under)")
  }

  /// A keycap is the library's key fill with an even one-point rim of the library's keycap line on all four sides.
  @Test @MainActor func aKeycapHasAnEvenRim() throws {
    let rim = onBlack(RiggingNotched.Dark.hudKey, RiggingNotched.Dark.lineKeycap)
    let fill = onBlack(RiggingNotched.Dark.hudKey)
    #expect(!near(rim, fill), "the rim \(rim) differs from the fill \(fill)")
    for keys in ["R", "esc"] {
      let p = try Pixels(render.render(KeyCap(keys: keys).background(Palette.surface)))
      for (side, pixels) in zip(["left", "right", "top", "bottom"], try edges(of: p, depth: scale + 1)) {
        #expect(pixels.prefix(scale).allSatisfy { near($0, rim) }, "\(keys): the rim at the \(side) is \(pixels)")
        #expect(near(pixels[scale], fill), "\(keys): the fill inside the rim at the \(side) is \(pixels)")
      }
    }
  }

  /// A label of several keys is one keycap per key, as frames 02 and 03 draw them, never one wide keycap round the
  /// label, and two keys to a row, so "← → ↑ ↓" is a block of two by two: rows of key one keycap tall, with
  /// `NotchedSpace.keycapGap` of the card's black between them; along each row's middle, one run of key per key, each
  /// the keycap's 24 pt width, the same gap between neighbours; and every row starts at the same left edge. The HUD's
  /// labels stay as they are.
  @Test @MainActor func aLabelOfSeveralKeysIsOneKeycapPerKey() throws {
    var hole = session()
    _ = hole.press(.mode)
    try #require(hole.kind == .hole)
    let labels = Set((session().hud.keys + hole.hud.keys).map(\.keys).filter { $0.contains(" ") })
    #expect(labels == ["← →", "↑ ↓", "← → ↑ ↓"], "the HUD's labels of several keys: \(labels.sorted())")
    let side = scale * Int(KeyCap.height)
    let width = scale * Int(KeyCap.width)
    let gap = scale * Int(NotchedSpace.keycapGap)
    /// The runs of `on` along `0..<count`.
    func runs(_ count: Int, _ on: (Int) -> Bool) -> [Range<Int>] {
      var out: [Range<Int>] = []
      var start: Int?
      for i in 0...count {
        let lit = i < count && on(i)
        if lit, start == nil { start = i }
        if !lit, let s = start {
          out.append(s..<i)
          start = nil
        }
      }
      return out
    }
    for label in labels.sorted() {
      let p = try Pixels(render.render(KeyCap(keys: label).background(Palette.surface)))
      func key(_ x: Int, _ y: Int) -> Bool { !p.isClear(x, y) && !p.holds(black, x, y) }
      let keys = label.split(separator: " ").count
      let perRow = stride(from: 0, to: keys, by: 2).map { min(2, keys - $0) }
      let rows = runs(p.height) { y in (0..<p.width).contains { key($0, y) } }
      #expect(rows.count == perRow.count, "\(label): \(rows.count) rows of keycaps, not \(perRow.count) of two at most")
      for (a, b) in zip(rows, rows.dropFirst()) {
        #expect(b.lowerBound - a.upperBound == gap, "\(label): \(b.lowerBound - a.upperBound) px between rows")
      }
      var lefts: Set<Int> = []
      for (row, count) in zip(rows, perRow) {
        #expect(row.count == side, "\(label): a row of keycaps \(row.count) px tall, not \(side)")
        let caps = runs(p.width) { key($0, row.lowerBound + row.count / 2) }
        #expect(caps.count == count, "\(label): \(caps.count) keycaps along a row, not \(count)")
        for cap in caps {
          #expect(cap.count == width, "\(label): a keycap \(cap.count) px wide, not \(width)")
        }
        for (a, b) in zip(caps, caps.dropFirst()) {
          #expect(b.lowerBound - a.upperBound == gap, "\(label): \(b.lowerBound - a.upperBound) px between keycaps")
        }
        if let first = caps.first { lefts.insert(first.lowerBound) }
      }
      #expect(lefts.count == 1, "\(label): the rows start at \(lefts.sorted()) px")
    }
  }

  /// Every key of one glyph is the same keycap, 24 × 20 pt, as the screens page says: a ⇧ or a ⌫ no wider than an
  /// arrow or a letter. Only a word, such as "esc", is wider.
  @Test @MainActor func aKeyOfOneGlyphIsOneKeycapSize() throws {
    var hole = session()
    _ = hole.press(.mode)
    try #require(hole.kind == .hole)
    let shown = (session().hud.keys + hole.hud.keys + FitSession.actions).map(\.keys).filter { $0.count == 1 }
    let glyphs = Set(shown + ["R", "⏎", "⇧", "⌫", "B", "E", "A", "F", "H", "⇥", "U"])
    let width = scale * Int(KeyCap.width)
    let height = scale * Int(KeyCap.height)
    /// The width and height, in pixels, of the key `KeyCap(keys:)` draws on the card's black.
    func size(_ keys: String) throws -> (width: Int, height: Int) {
      let p = try Pixels(render.render(KeyCap(keys: keys).background(Palette.surface)))
      func key(_ x: Int, _ y: Int) -> Bool { !p.isClear(x, y) && !p.holds(black, x, y) }
      let columns = (0..<p.width).filter { x in (0..<p.height).contains { key(x, $0) } }
      let rows = (0..<p.height).filter { y in (0..<p.width).contains { key($0, y) } }
      return (columns.count, rows.count)
    }
    for glyph in glyphs.sorted() {
      let drawn = try size(glyph)
      #expect(drawn.width == width, "\(glyph): a keycap \(drawn.width) px wide, not \(width)")
      #expect(drawn.height == height, "\(glyph): a keycap \(drawn.height) px tall, not \(height)")
    }
    let word = try size("esc")
    #expect(word.width > width, "esc, a word, keeps its padding: \(word.width) px wide")
  }

  /// The relative luminance of an opaque sRGB pixel, for a contrast ratio.
  private func luminance(_ pixel: [UInt8]) -> Double {
    let linear = pixel.prefix(3).map { byte -> Double in
      let c = Double(byte) / 255
      return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
  }

  /// A keycap in a primary button sits on the accent: the library's key fill for the accent, an even one-point rim of
  /// the keycap line in the accent's ink, and its glyph in that ink, at least 4.5:1 against the key's fill (R4).
  @Test @MainActor func aKeycapOnTheAccentTakesTheAccentsInk() throws {
    let accent = onBlack(RiggingNotched.Dark.hudBtnAccent)
    let fill = onBlack(RiggingNotched.Dark.hudBtnAccent, RiggingNotched.Dark.hudKeyOnAccent)
    let rim = onBlack(
      RiggingNotched.Dark.hudBtnAccent, RiggingNotched.Dark.hudKeyOnAccent, RiggingNotched.Light.lineKeycap)
    #expect(!near(rim, fill) && !near(fill, accent), "the rim \(rim), the fill \(fill) and the accent differ")
    for keys in ["R", "esc"] {
      let p = try Pixels(
        render.render(
          Button(action: {}) { KeyCap(keys: keys) }.buttonStyle(CardButtonStyle(primary: true))))
      // from the button's violet inwards to the keycap: along the middle row, and down the middle column
      let y = p.height / 2
      let x = p.width / 2
      let rows = 0..<p.height
      let columns = 0..<p.width
      let firstLeft = try #require(columns.first { near(p[$0, y], accent) })
      let firstRight = try #require(columns.last { near(p[$0, y], accent) })
      let firstTop = try #require(rows.first { near(p[x, $0], accent) })
      let firstBottom = try #require(rows.last { near(p[x, $0], accent) })
      let left = try #require((firstLeft..<p.width).first { !near(p[$0, y], accent) })
      let right = try #require((0...firstRight).last { !near(p[$0, y], accent) })
      let top = try #require((firstTop..<p.height).first { !near(p[x, $0], accent) })
      let bottom = try #require((0...firstBottom).last { !near(p[x, $0], accent) })
      let sides = [
        (0...scale).map { p[left + $0, y] }, (0...scale).map { p[right - $0, y] },
        (0...scale).map { p[x, top + $0] }, (0...scale).map { p[x, bottom - $0] },
      ]
      for (side, pixels) in zip(["left", "right", "top", "bottom"], sides) {
        #expect(pixels.prefix(scale).allSatisfy { near($0, rim) }, "\(keys): the rim at the \(side) is \(pixels)")
        #expect(near(pixels[scale], fill), "\(keys): the fill inside the rim at the \(side) is \(pixels)")
      }
      // the glyph: the pixel inside the rim that stands out most from the fill
      var glyph = fill
      for gy in (top + scale)...(bottom - scale) {
        for gx in (left + scale)...(right - scale)
        where abs(luminance(p[gx, gy]) - luminance(fill)) > abs(luminance(glyph) - luminance(fill)) {
          glyph = p[gx, gy]
        }
      }
      let (light, dark) = (max(luminance(glyph), luminance(fill)), min(luminance(glyph), luminance(fill)))
      let contrast = (light + 0.05) / (dark + 0.05)
      #expect(contrast >= 4.5, "\(keys): the glyph \(glyph) is \(contrast):1 against the fill \(fill)")
    }
  }

  /// A chip that is not selected is the chip fill with an even one-point rim of the card's ring colour; the selected
  /// one is the accent to its edge, with no rim.
  @Test @MainActor func anUnselectedChipHasAnEvenRimAndTheSelectedOneNone() throws {
    let rim = onBlack(RiggingNotched.Dark.hudTag, RiggingNotched.Dark.hudEdge)
    let fill = onBlack(RiggingNotched.Dark.hudTag)
    #expect(!near(rim, fill), "the rim \(rim) differs from the fill \(fill)")
    func chip(selected: Bool) throws -> Pixels {
      try Pixels(
        render.render(ChoiceChip(chip: HUDChip(title: "Depth 64 px", selected: selected)).background(Palette.surface)))
    }
    let unselected = try chip(selected: false)
    for (side, pixels) in zip(["left", "right", "top", "bottom"], try edges(of: unselected, depth: scale + 1)) {
      #expect(pixels.prefix(scale).allSatisfy { near($0, rim) }, "the rim at the \(side) is \(pixels)")
      #expect(near(pixels[scale], fill), "the fill inside the rim at the \(side) is \(pixels)")
    }
    let selected = try chip(selected: true)
    // the selected title is heavier and so wider; the rim itself takes no room, so the two are one height
    #expect(selected.height == unselected.height, "the rim takes no room")
    let accent = onBlack(RiggingNotched.Dark.hudBtnAccent)
    for (side, pixels) in zip(["top", "bottom"], try edges(of: selected, depth: scale + 1).suffix(2)) {
      #expect(pixels.allSatisfy { near($0, accent) }, "the selected chip at the \(side) is \(pixels)")
    }
  }

  /// The documentation's pictures are drawn by AppKit with the CPU, which draws a stroked capsule with a short bar at
  /// each end, outside the capsule. Drawn that way, the chip with its rim holds nothing outside its own capsule.
  @Test @MainActor func aChipsRimStaysInsideItsCapsuleWhenAppKitDrawsIt() throws {
    _ = NSApplication.shared
    let chip = ChoiceChip(chip: HUDChip(title: "Depth 64 px", selected: false))
    let host = NSHostingView(rootView: chip.padding(20).background(Palette.surface).environment(\.displayScale, 2))
    let fitting = host.fittingSize
    host.frame = CGRect(
      origin: .zero, size: CGSize(width: fitting.width.rounded(.up), height: fitting.height.rounded(.up)))
    let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = host
    let p = try Pixels(try #require(try draw(host).cgImage))
    // the chip's box, from what is drawn on the black round it
    func drawn(_ x: Int, _ y: Int) -> Bool { p[x, y][0] > 20 }
    let columns = (0..<p.width).filter { x in (0..<p.height).contains { drawn(x, $0) } }
    let rows = (0..<p.height).filter { y in (0..<p.width).contains { drawn($0, y) } }
    let left = Double(try #require(columns.first))
    let right = Double(try #require(columns.last)) + 1
    let top = Double(try #require(rows.first))
    let bottom = Double(try #require(rows.last)) + 1
    let radius = (bottom - top) / 2
    #expect(right - left > 4 * radius, "the chip is \(right - left) px wide and \(bottom - top) px high")
    var outside = 0
    for y in rows {
      for x in columns where drawn(x, y) {
        // the centre of the nearer end's half circle; a px between the two centres is inside
        let cx = min(max(Double(x) + 0.5, left + radius), right - radius)
        let distance = hypot(Double(x) + 0.5 - cx, Double(y) + 0.5 - (top + radius))
        if distance > radius + 1 { outside += 1 }
      }
    }
    #expect(outside == 0, "\(outside) px are drawn outside the chip's capsule")
  }

  /// The pictures `draw(_:)` makes are rasterised sharp at 2x, not rasterised at the window's scale and enlarged: a
  /// half-point white bar half a point from the left edge is one white pixel column between two black ones. The
  /// GitHub Mac most likely has a 1x screen, so a picture rasterised at 1x and scaled up fails here first.
  @Test @MainActor func drawsHalfAPointAsOnePixel() throws {
    _ = NSApplication.shared
    let bar = Color.black.overlay { Path(CGRect(x: 0.5, y: 0, width: 0.5, height: 4)).fill(Color.white) }
    let host = NSHostingView(rootView: bar.frame(width: 4, height: 4).environment(\.displayScale, 2))
    host.frame = CGRect(x: 0, y: 0, width: 4, height: 4)
    let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = host
    let p = try Pixels(try #require(try draw(host).cgImage))
    try #require(p.width == 8 && p.height == 8, "the picture is \(p.width) × \(p.height) px")
    for y in 0..<p.height {
      let columns = (0..<3).map { Array(p[$0, y].prefix(3)) }
      #expect(columns == [[0, 0, 0], [255, 255, 255], [0, 0, 0]], "row \(y)'s first three pixels are \(columns)")
    }
  }

  @Test @MainActor func theToastIsNotFullBlack() throws {
    let toast = try Pixels(render.render(ToastCard(toast: SavedToast(model: "Mac17,2", width: 368, depth: 64))))
    var fullBlack = 0
    for y in margin..<(toast.height - margin) {
      for x in margin..<(toast.width - margin) where toast.holds(black, x, y) { fullBlack += 1 }
    }
    #expect(fullBlack == 0, "\(fullBlack) pixels of the toast are #000000")
    // its glass is drawn: the padding inside its edge, at the middle of the left side
    let glass = toast[margin + scale * 8, toast.height / 2]
    #expect(glass[3] > 0 && glass.prefix(3).contains { $0 > 0 }, "the toast's fill is \(glass)")
  }

  /// The toast's tag is the accent with the accent's ink on it, as frame 07 draws it; an edge card's tag keeps the
  /// accent's tint, as frames 05 and 06 draw it. Each tag is in its card's left third, where no button is.
  @Test @MainActor func theToastsTagIsTheAccentAndAnEdgeCardsTheTint() throws {
    /// The pixels in the left third of `p` that are `colour`, to within `tolerance` in every channel.
    func inTheLeftThird(_ p: Pixels, _ colour: [UInt8], tolerance: Int = 2) -> [(x: Int, y: Int)] {
      var found: [(x: Int, y: Int)] = []
      for y in 0..<p.height {
        for x in 0..<(p.width / 3) where zip(p[x, y], colour).allSatisfy({ abs(Int($0) - Int($1)) <= tolerance }) {
          found.append((x, y))
        }
      }
      return found
    }
    let accent = onBlack(RiggingNotched.Dark.hudBtnAccent)
    let ink = onBlack(RiggingNotched.Dark.hudBtnAccentInk)
    for toast in [
      SavedToast(model: "Mac17,2", width: 368, depth: 64),
      SavedToast(model: "Mac17,2", width: 40, depth: 40, hole: true),
    ] {
      let p = try Pixels(render.render(ToastCard(toast: toast)))
      let fill = inTheLeftThird(p, accent)
      #expect(fill.count > 1000, "\(toast.tag): the tag is filled with the accent in \(fill.count) px")
      // the tag's text, inside its fill
      let columns = try #require(fill.map(\.x).min())...(try #require(fill.map(\.x).max()))
      let rows = try #require(fill.map(\.y).min())...(try #require(fill.map(\.y).max()))
      let text = inTheLeftThird(p, ink, tolerance: 8).filter { columns.contains($0.x) && rows.contains($0.y) }
      #expect(text.count > 20, "\(toast.tag): the tag's text is the accent's ink in \(text.count) px")
    }
    let tint = onBlack(RiggingNotched.Dark.hudTagAccent)
    for edge in [EdgeCase.noNotch, .noBuiltInDisplay, .scaled] {
      let p = try Pixels(render.render(EdgeCaseCard(edge: edge)))
      #expect(inTheLeftThird(p, accent).isEmpty, "\(edge.tag): the tag is not filled with the accent")
      #expect(inTheLeftThird(p, tint).count > 1000, "\(edge.tag): the tag is the accent's tint")
    }
  }
}

extension NSColor {
  /// The grey a white of this colour's alpha gives over black, from 0 to 1.
  fileprivate var whiteComponentOverBlack: Double { Double(redComponent * alphaComponent) }
}
