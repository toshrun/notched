import AppKit
import CoreGraphics
import Foundation
import ImageIO
import NotchFitCore
import NotchedCore
import NotchedMac
import NotchedProfiles
import Rigging
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import NotchFit
@testable import NotchedApp

/// The smallest default display of a notched Mac: the MacBook Air 13-inch's 1470 × 956 pt, below a 38 pt menu bar and
/// above the Dock at its default size (80 pt, rounded up).
private let airScreen = CGRect(x: 0, y: 0, width: 1470, height: 956)
private let airVisible = CGRect(x: 0, y: 80, width: 1470, height: 956 - 38 - 80)

/// Every home screen, each with the longest words its state can hold: the catalogue's longest Mac name, a long display
/// name, the published profile's id, and a seed's date.
@MainActor private func everyHome() throws -> [(name: String, state: HomeState)] {
  let longestModel = try #require(
    BundledCatalogue.catalogue?.models.max { $0.name.count < $1.name.count }?.modelIdentifier)
  let long = display(name: "Built-in Liquid Retina XDR Display")
  return [
    ("profile", home(.ready(display()), published: [try measuredProfile()], seed: try seed("2026-12-20"))),
    ("seed", home(.ready(display()), seed: try seed("2026-12-20"))),
    ("neither", home(.ready(display()))),
    ("screen-corners-unavailable", home(.ready(display()), screenCorners: squareCorners)),
    ("no-built-in-display", home(.noBuiltInDisplay)),
    ("scaled", home(.scaled(display(mode: (3600, 2338), points: (1800, 1169))), published: [try publishedProfile()])),
    ("no-notch", home(.noNotch(display(notch: false)))),
    ("longest profile", home(.ready(long), published: [try publishedProfile()], seed: try seed("2026-12-20"))),
    ("longest blocked", home(.noBuiltInDisplay, model: longestModel)),
  ]
}

/// What `view` draws, by SwiftUI at 2× inside `margin` points of clear space on every side, with no animation.
@MainActor private func render(_ view: some View, margin: Double = 20) throws -> CGImage {
  let renderer = ImageRenderer(content: view.padding(margin).transaction { $0.animation = nil })
  renderer.scale = 2
  return try #require(renderer.cgImage)
}

/// How many pixels of the clear space round the card, `margin` points on every side, hold anything drawn.
private func drawnOutsideTheCard(_ image: CGImage, margin points: Double) throws -> Int {
  let w = image.width
  let h = image.height
  var data = [UInt8](repeating: 0, count: w * h * 4)
  let ctx = try #require(
    CGContext(
      data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
  ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
  let margin = Int(points * 2)
  var drawn = 0
  for y in 0..<h {
    for x in 0..<w where x < margin || x >= w - margin || y < margin || y >= h - margin {
      if data[(y * w + x) * 4 + 3] != 0 { drawn += 1 }
    }
  }
  return drawn
}

/// No text is cut off on the smallest default display of a notched Mac: the window is the card's own size, which fits
/// under the menu bar, and nothing the card holds reaches past its edge. Free text wraps in its column, and fixed text
/// (a title, a chip, a button) keeps its whole width, so a line too long shows past the edge here instead of being
/// cut short.
@Suite struct HomeLayoutTests {
  @Test @MainActor func everyHomeFitsTheSmallestDefaultDisplay() throws {
    for (name, state) in try everyHome() {
      let card = HomeCard(state: state)
      let window = HomeWindow.make(card, screen: airScreen, visible: airVisible)
      let fitting = NSHostingView(rootView: card).fittingSize
      #expect(window.frame.size == fitting, "\(name): the window is the card's size")
      #expect(abs(window.frame.width - HomeCard.width) < 0.5, "\(name): the card is \(window.frame.width) pt wide")
      #expect(
        abs(airVisible.maxY - window.frame.maxY - CardWindow.menuBarGap) < 0.5,
        "\(name): the card hangs under the menu bar")
      #expect(
        window.frame.minY >= airVisible.minY,
        "\(name): the card reaches \(airVisible.minY - window.frame.minY) pt past the visible frame")
      #expect(abs(window.frame.midX - airScreen.midX) < 0.5, "\(name): centred on the display")
      // a card's width of clear space round it, so a line that pushes past the edge, however far, is drawn there
      let margin = HomeCard.width
      #expect(
        try drawnOutsideTheCard(render(card, margin: margin), margin: margin) == 0,
        "\(name): something reaches past the card's edge")
    }
  }
}

/// A published profile's id is one word on one line: one too long for the card loses its middle, and the card is as
/// tall as with a short one.
/// The Home button of Screen corners run alone carries ⏎ and esc: esc keeps its own width beside ⏎, so neither key is
/// cut, rather than be squeezed into a square of one glyph.
@Suite struct KeyCapTests {
  @Test @MainActor func aNamedKeyBesideAGlyphKeepsItsWidth() {
    func width(_ keys: String) -> Double { NSHostingView(rootView: KeyCap(keys: keys)).fittingSize.width }
    #expect(width("esc") > KeyCap.side)
    #expect(abs(width("⏎ esc") - (width("⏎") + NotchedSpace.keycapGap + width("esc"))) < 0.5)
  }
}

@Suite struct ProfileIDLineTests {
  @Test @MainActor func aProfileIDTooLongForTheCardKeepsToOneLine() throws {
    var long = try publishedProfile()
    long.id = "Mac17,2-3024x1964-" + String(repeating: "measured-", count: 12) + "2026-11-07"
    let short = home(.ready(display()), published: [try publishedProfile()])
    let longHome = home(.ready(display()), published: [long])
    try #require(longHome.profileID == long.id)
    let height = { (state: HomeState) in NSHostingView(rootView: HomeCard(state: state)).fittingSize.height }
    #expect(height(longHome) == height(short))
  }
}

/// The stills for the pull request, written only when `NOTCHED_PR_SHOTS` names a folder.
private let shotsFolder: URL? = ProcessInfo.processInfo.environment["NOTCHED_PR_SHOTS"].map {
  URL(fileURLWithPath: $0, isDirectory: true)
}

@Suite(.enabled(if: shotsFolder != nil, "set NOTCHED_PR_SHOTS to write the home screen's stills"), .serialized)
struct HomeStillTests {
  @Test @MainActor func theHomeScreenInEachState() throws {
    let folder = try #require(shotsFolder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let wanted = ["profile", "seed", "neither", "no-built-in-display", "screen-corners-unavailable"]
    for (name, state) in try everyHome() where wanted.contains(name) {
      let image = try render(HomeCard(state: state))
      try write(image, to: folder.appendingPathComponent("home-\(name).png"))
    }
  }

  /// The Review of Screen corners run alone from home, reached with Return as a person reaches it.
  @Test @MainActor func theScreenCornersReviewRunAlone() throws {
    let folder = try #require(shotsFolder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    _ = NSApplication.shared
    let seeds = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: seeds) }
    let controller = AppController(seeds: seeds, handle: { "tester" }, showsWindows: false)
    controller.start(display: display(), at: .screenCorners)
    let fit = try #require(controller.fit)
    for _ in 0..<8 where fit.model.session.stage == .screenCorners {
      fit.apply(.right, shift: false)
      fit.apply(.lock, shift: false)
    }
    try #require(fit.model.session.stage == .review)
    let image = try render(ReviewCard(session: fit.model.session, context: fit.model.review))
    try write(image, to: folder.appendingPathComponent("screen-corners-alone-review.png"))
  }

  private func write(_ image: CGImage, to url: URL) throws {
    let out = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(out, image, nil)
    #expect(CGImageDestinationFinalize(out))
  }
}
