import AppKit
import CoreGraphics
import NotchFitCore
import Rigging
import SwiftUI
import Testing

@testable import NotchFit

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
      #expect(Array(pixels.prefix(scale)) == Array(repeating: ring, count: scale), "\(name): the ring at the \(side)")
      #expect(
        Array(pixels.dropFirst(scale)) == Array(repeating: black, count: padding - scale),
        "\(name): #000000 inside the ring at the \(side)")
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
    let width = side + 2 * Double(RiggingNotched.Space.s4)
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
    let inset = margin + scale * Int(RiggingNotched.Space.s4)
    #expect(xs.min() == inset && ys.min() == inset, "the content starts \(xs.min() ?? -1), \(ys.min() ?? -1) px in")
    #expect(xs.max() == card.width - inset - 1 && ys.max() == card.height - inset - 1)

    let radius = NotchCard.referenceNotchRadius + Double(RiggingNotched.Space.s4)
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
}

extension NSColor {
  /// The grey a white of this colour's alpha gives over black, from 0 to 1.
  fileprivate var whiteComponentOverBlack: Double { Double(redComponent * alphaComponent) }
}
