import AppKit
import CoreGraphics
import Foundation
import ImageIO
import NotchFitCore
import NotchedCore
import QuartzCore
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import NotchFit

/// The Mac17,2 display's geometry at its default size.
let fitLineGeometry = DisplayGeometry(
  panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
  pointHeight: 982)

/// A notch session on the Mac17,2 display's reported rectangle, with a hole ready for the hole fit.
func fitLineSession() -> FitSession {
  let start = HandFit.start(
    panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
  let region = FitLayout(geometry: fitLineGeometry).holeRegion
  return FitSession(
    reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: false,
    hole: HoleFit.start(panelWidth: 3024, panelHeight: 1964, reportedDepth: 64, within: region),
    replacesHoleFile: true)
}

/// The hole fit at `stage`: Place, Size or Review.
func holeSession(at stage: Stage) -> FitSession {
  var s = fitLineSession()
  _ = s.press(.mode)
  for _ in 0..<8 where s.stage != stage { _ = s.press(.lock) }
  return s
}

/// What the fit window's picture shows for `session`: a `CanvasView` updated as the window updates it, its picture
/// and its marks drawn as its layers hold them, one image px per panel px of the band.
@MainActor func bandPicture(of session: FitSession) throws -> CGImage {
  let layout = FitLayout(geometry: fitLineGeometry)
  let view = CanvasView(layout: layout)
  view.update(session: session, dotsVisible: true)
  let band = layout.bandRect
  let context = try #require(
    CGContext(
      data: nil, width: band.width, height: band.height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
  context.interpolationQuality = .none
  let layers = view.layer?.sublayers ?? []
  // the picture first, in the bitmap's own rows: one of its px is one band px
  for layer in layers where !(layer is CAShapeLayer) {
    if let contents = layer.contents {
      context.draw(contents as! CGImage, in: CGRect(x: 0, y: 0, width: band.width, height: band.height))
    }
  }
  // then the marks, y down and in points, as the view lays them out
  let scale = CGFloat(layout.scale)
  context.translateBy(x: 0, y: CGFloat(band.height))
  context.scaleBy(x: scale, y: -scale)
  for case let mark as CAShapeLayer in layers {
    context.saveGState()
    context.translateBy(x: mark.position.x, y: mark.position.y)
    context.concatenate(mark.affineTransform())
    mark.render(in: context)
    context.restoreGState()
  }
  return try #require(context.makeImage())
}

/// The screen corners overlay for `session` over the 150 pt square at the panel's corner `id`, at `scale` px a point,
/// as the screen shows its layers.
@MainActor func overlayPicture(of session: FitSession, at id: ScreenCornerID, scale: Int = 2) throws -> CGImage {
  let view = ScreenCornersView(layout: FitLayout(geometry: fitLineGeometry))
  view.update(session: session)
  return try overlayPicture(of: view, at: id, scale: scale)
}

/// The layers of `view` over the 150 pt square at the panel's corner `id`, at `scale` px a point.
@MainActor func overlayPicture(of view: ScreenCornersView, at id: ScreenCornerID, scale: Int) throws -> CGImage {
  let side = 150
  let context = try #require(
    CGContext(
      data: nil, width: side * scale, height: side * scale, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
  context.translateBy(x: 0, y: CGFloat(side * scale))
  context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
  let screen = view.layout.screenFrame.size
  context.translateBy(
    x: id.isRight ? -(screen.width - CGFloat(side)) : 0, y: id.isBottom ? -(screen.height - CGFloat(side)) : 0)
  for layer in view.layer?.sublayers ?? [] {
    context.saveGState()
    context.translateBy(x: layer.frame.minX, y: layer.frame.minY)
    layer.render(in: context)
    context.restoreGState()
  }
  return try #require(context.makeImage())
}

/// The folder `NOTCHED_PR_SHOTS` names, where the pull request's stills are written. The stills below are not written
/// when it is not set.
private let fitLineShots: URL? = ProcessInfo.processInfo.environment["NOTCHED_PR_SHOTS"].map {
  URL(fileURLWithPath: $0, isDirectory: true)
}

/// Stills of every step a person fits by eye: the picture over the notch, cropped round it, above that step's card,
/// on a light grey like a desktop's.
@Suite(.enabled(if: fitLineShots != nil, "set NOTCHED_PR_SHOTS to write the fit line's stills"), .serialized)
struct FitLineStillTests {
  private let render = RenderTests()
  private let context = ReviewContext(
    display: "Built-in Retina Display · Mac17,2 · 1512 × 982 pt (default size)",
    seedPath: "~/Library/Application Support/Notched/seeds/Mac17,2-3024x1964.json",
    previousName: "Mac17,2-3024x1964.previous.json",
    holePath: "~/Library/Application Support/Notched/seeds/Mac17,2-3024x1964.hole.json",
    holePreviousName: "Mac17,2-3024x1964.hole.previous.json")

  /// `top` above `card`, each centred, on the desktop's grey; `top` is cropped round its middle to the card's width.
  private func still(_ top: CGImage, above card: CGImage) throws -> CGImage {
    let width = card.width
    let cropWidth = min(top.width, width)
    let top = try #require(
      top.cropping(to: CGRect(x: (top.width - cropWidth) / 2, y: 0, width: cropWidth, height: top.height)))
    let height = top.height + card.height
    let context = try #require(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.interpolationQuality = .none
    context.setFillColor(CGColor(srgbRed: 0.78, green: 0.78, blue: 0.79, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.draw(top, in: CGRect(x: (width - top.width) / 2, y: card.height, width: top.width, height: top.height))
    context.draw(card, in: CGRect(x: 0, y: 0, width: card.width, height: card.height))
    return try #require(context.makeImage())
  }

  private func write(_ image: CGImage, _ name: String) throws {
    let folder = try #require(fitLineShots)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appendingPathComponent("\(name).png")
    let out = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(out, image, nil)
    #expect(CGImageDestinationFinalize(out))
  }

  @Test(arguments: [(Stage.box, "box"), (.corners, "corners"), (.shoulders, "shoulders")])
  @MainActor func theNotchStep(_ stage: Stage, _ name: String) throws {
    let s = render.staged(stage)
    try write(try still(try bandPicture(of: s), above: try render.render(FitCard(session: s, review: context))), name)
  }

  @Test(arguments: [(Stage.place, "place"), (.size, "size")])
  @MainActor func theHoleStep(_ stage: Stage, _ name: String) throws {
    let s = holeSession(at: stage)
    try #require(s.stage == stage)
    try write(try still(try bandPicture(of: s), above: try render.render(FitCard(session: s, review: context))), name)
  }

  /// The first screen corner: the overlay at the panel's top left corner above the card.
  @Test @MainActor func theScreenCorners() throws {
    let s = screenCornerSession(outline: roundedOutline)
    let overlay = try overlayPicture(of: s, at: .topLeft)
    let card = try render.render(FitCard(session: s, review: context))
    // the overlay sits at the still's top left, as at the screen's
    let padded = try #require(
      CGContext(
        data: nil, width: card.width, height: overlay.height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    padded.draw(overlay, in: CGRect(x: 0, y: 0, width: overlay.width, height: overlay.height))
    try write(try still(try #require(padded.makeImage()), above: card), "screen-corners")
  }

  @Test @MainActor func theReview() throws {
    let s = render.staged(.review)
    try write(
      try still(try bandPicture(of: s), above: try render.render(FitCard(session: s, review: context))), "review")
  }

  @Test @MainActor func theReviewOfAHole() throws {
    let s = holeSession(at: .review)
    try #require(s.stage == .review)
    try write(
      try still(try bandPicture(of: s), above: try render.render(FitCard(session: s, review: context))),
      "review-hole")
  }
}
