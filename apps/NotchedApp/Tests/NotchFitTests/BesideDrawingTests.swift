import CoreGraphics
import Foundation
import ImageIO
import NotchFitCore
import SwiftUI
import Testing

@testable import NotchFit

/// The folder `NOTCHED_PR_SHOTS` names, where the pull request's stills are written. Nothing is written when it is not
/// set.
private let besideShots: URL? = ProcessInfo.processInfo.environment["NOTCHED_PR_SHOTS"].map {
  URL(fileURLWithPath: $0, isDirectory: true)
}

/// The approved drawings, docs/design/screens.
private let drawings = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
  .appendingPathComponent("docs/design/screens", isDirectory: true)

/// Between the two pictures, and round them.
private let gap = 32

/// The drawing named `name` at the left and `still` at the right, the still scaled to the drawing's height, `gap` apart
/// and `gap` from the edge, on black.
private func beside(drawing name: String, _ still: CGImage) throws -> CGImage {
  let source = try #require(CGImageSourceCreateWithURL(drawings.appendingPathComponent("\(name).png") as CFURL, nil))
  let drawing = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
  let height = drawing.height
  let stillWidth = Int((Double(still.width) * Double(height) / Double(still.height)).rounded())
  let width = gap + drawing.width + gap + stillWidth + gap
  let context = try #require(
    CGContext(
      data: nil, width: width, height: height + 2 * gap, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
  context.setFillColor(CGColor(gray: 0, alpha: 1))
  context.fill(CGRect(x: 0, y: 0, width: width, height: height + 2 * gap))
  context.interpolationQuality = .high
  context.draw(drawing, in: CGRect(x: gap, y: gap, width: drawing.width, height: height))
  context.draw(still, in: CGRect(x: gap + drawing.width + gap, y: gap, width: stillWidth, height: height))
  return try #require(context.makeImage())
}

/// Each step's still beside its drawing, for the pull request: the drawing from docs/design/screens at the left, the
/// card as the app draws it at the right, both one height (`<drawing>-beside-drawing.png`). Corner shape is drawn with
/// More open, as notchfit-detail draws it; Save is drawn as review draws it, then replacing a saved fit, then with
/// Details open.
@Suite(
  .enabled(if: besideShots != nil, "set NOTCHED_PR_SHOTS to write each step's still beside its drawing"), .serialized)
struct BesideDrawingTests {
  /// Every step card with the drawing it answers to and the label it must carry.
  @MainActor private func stepCards() throws -> [(drawing: String, label: String, card: StepCard, moreOpen: Bool)] {
    let cards = RenderTests()
    var top = screenCornerSession(outline: roundedOutline)
    _ = top.press(.right)
    return [
      ("notchfit-box", "Notch width", try #require(cards.staged(.box).stepCard), false),
      ("notchfit-corners", "Lower corners", try #require(cards.staged(.corners).stepCard), false),
      ("notchfit-shoulders", "Shoulders", try #require(cards.staged(.shoulders).stepCard), false),
      ("notchfit-detail", "Corner shape", try #require(cards.staged(.detail).stepCard), true),
      ("screen-corners", "Top corners", try #require(top.stepCard), false),
      (
        "screen-corners-bottom", "Bottom corners",
        try #require(screenCornerSession(outline: roundedOutline, at: .bottom).stepCard), false
      ),
    ]
  }

  @Test @MainActor func eachStepsStillBesideItsDrawing() throws {
    let folder = try #require(besideShots)
    for (drawing, label, card, moreOpen) in try stepCards() {
      #expect(card.label == label, "\(drawing) shows \(card.label)")
      #expect(!moreOpen || !card.more.isEmpty, "\(drawing) has a More to open")
      let image = try beside(
        drawing: drawing, try renderOnTheCPU(StepCardView(card: card, moreOpen: moreOpen), padding: 0))
      try writePNG(image, "\(drawing)-beside-drawing.png", in: folder)
    }
    let save = try #require(RenderTests().staged(.review, replaces: false).saveCard)
    #expect(save.title == "Review" && save.note == nil && save.actions.last?.action == "Save")
    let replace = try #require(RenderTests().staged(.review, replaces: true).saveCard)
    #expect(replace.note != nil && replace.actions.last?.action == "Replace", "Replace and its one line")
    #expect(!save.details.isEmpty, "Details has lines to show")
    for (card, detailsOpen, name) in [
      (save, false, "review"), (replace, false, "review-replace"), (save, true, "review-details"),
    ] {
      let still = try renderOnTheCPU(
        SaveCardView(card: card, path: docSeedPath, detailsOpen: detailsOpen), padding: 0)
      try writePNG(try beside(drawing: "review", still), "\(name)-beside-drawing.png", in: folder)
    }
  }
}
