import AppKit
import CoreGraphics
import Foundation
import NotchFitCore
import NotchedCore
import Rigging
import SwiftUI
import Testing

@testable import NotchFit

/// The fit line's yellow against the greys it is read on (docs/design/rules.md, `NotchedColour.fitLine` and
/// `NotchedColour.slack`), as WCAG 2 contrast ratios computed from the colours' sRGB bytes.
@Suite struct FitLineContrastTests {
  /// The colour's sRGB bytes, red, green and blue.
  private func bytes(_ colour: Color) -> [UInt8] {
    let ns = NSColor(colour).usingColorSpace(.sRGB)!
    return [ns.redComponent, ns.greenComponent, ns.blueComponent].map { UInt8(($0 * 255).rounded()) }
  }

  /// WCAG 2's relative luminance of sRGB bytes.
  private func luminance(_ rgb: [UInt8]) -> Double {
    let linear = rgb.map { byte -> Double in
      let c = Double(byte) / 255
      return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
  }

  /// WCAG 2's contrast ratio of two colours, the lighter over the darker.
  private func contrast(_ one: Color, _ other: Color) -> Double {
    let a = luminance(bytes(one))
    let b = luminance(bytes(other))
    return (max(a, b) + 0.05) / (min(a, b) + 0.05)
  }

  @Test func theFitLineStandsOutOnTheSlackGrey() {
    let ratio = contrast(NotchedColour.fitLine, NotchedColour.slack)
    #expect(ratio >= 5, "the fit line on the slack grey is \(ratio):1")
  }

  /// The patch stays grey, not black: a gap between the line and the black bezel shows.
  @Test func theSlackGreyShowsAgainstTheBlackBezel() {
    let ratio = contrast(NotchedColour.slack, RiggingNotched.Dark.stageNotch)
    #expect(ratio >= 2.5, "the slack grey on black is \(ratio):1")
  }
}

/// Every drawing a person fits by eye, rendered: each holds the fit line's yellow and no px of the accent.
@Suite struct FitLinePictureTests {
  private let render = RenderTests()

  /// How many px of `image` are the accent, and how many the fit line's yellow.
  private func colours(_ image: CGImage) throws -> (accent: Int, fitLine: Int) {
    (
      try render.count(image, near: RenderTests.accent, tolerance: RenderTests.accentTolerance),
      try render.count(image, near: RenderTests.fitLine, tolerance: RenderTests.accentTolerance)
    )
  }

  /// The picture over the notch or the hole: its dots and the target marks beside them.
  @Test(arguments: [Stage.box, .corners, .shoulders, .detail, .place, .size])
  @MainActor func theDotsAndTheMarksAreTheFitLine(_ stage: Stage) throws {
    let s = stage == .place || stage == .size ? holeSession(at: stage) : render.staged(stage)
    try #require(s.stage == stage)
    #expect(!s.marks.isEmpty, "the stage draws its marks")
    let image = try bandPicture(of: s)
    let (accent, fitLine) = try colours(image)
    #expect(accent == 0, "\(accent) accent px in the picture at \(stage)")
    // at least one mark of 4 × 12 pt, 192 px, and the dots
    #expect(fitLine > 200, "\(fitLine) yellow px in the picture at \(stage)")
  }

  /// The screen corners overlay at each corner of the active pair: the line on the panel's corner and the arrow
  /// pointing at it.
  @Test(arguments: ScreenCornerID.allCases)
  @MainActor func theScreenCornerLineAndArrowAreTheFitLine(_ id: ScreenCornerID) throws {
    let s = screenCornerSession(outline: roundedOutline, at: id.pair)
    let image = try overlayPicture(of: s, at: id, scale: 4)
    let (accent, fitLine) = try colours(image)
    #expect(accent == 0, "\(accent) accent px at the \(id.name) corner")
    #expect(fitLine > 3000, "\(fitLine) yellow px at the \(id.name) corner")
    // the line alone, with no arrow over it: the same overlay with its arrows taken off
    let view = ScreenCornersView(layout: FitLayout(geometry: fitLineGeometry))
    view.update(session: s)
    for arrow in view.arrows { arrow.removeFromSuperlayer() }
    let line = try overlayPicture(of: view, at: id, scale: 4)
    let (lineAccent, lineFitLine) = try colours(line)
    #expect(lineAccent == 0 && lineFitLine > 50, "the line at the \(id.name) corner: \(lineFitLine) yellow px")
  }

  /// A step card's previews (R7): the notch's outline draws each part in its colour, the shoulders pink, the sides and
  /// the bottom yellow, the lower corners cyan; a screen corner's draws its line in the fit line's yellow. Neither draws
  /// the accent. The hole's preview draws its dots in the fit line's yellow.
  @Test @MainActor func thePreviewsDrawEachPartInItsColour() throws {
    let outline = try render.render(OutlinePreview())
    let (accent, fitLine) = try colours(outline)
    let cyan = try render.count(outline, near: [0x78, 0xdc, 0xe8], tolerance: RenderTests.accentTolerance)
    let pink = try render.count(outline, near: [0xe9, 0x8b, 0xda], tolerance: RenderTests.accentTolerance)
    #expect(accent == 0, "\(accent) accent px in the outline preview")
    // the sides and the bottom, 3 pt wide at 2x, are the longest lines; each corner and shoulder is a short arc
    #expect(fitLine > 2000 && cyan > 300 && pink > 200, "yellow \(fitLine), cyan \(cyan), pink \(pink) px")
    for pair in ScreenCornerPair.allCases {
      let corner = try colours(try render.render(ScreenCornerPreview(pair: pair)))
      #expect(corner.accent == 0 && corner.fitLine > 2000, "the \(pair.name) preview: \(corner)")
    }
    let hole = try colours(try render.render(HolePreview(hole: holeSession(at: .review).hole)))
    #expect(hole.accent == 0 && hole.fitLine > 50, "the hole preview: \(hole)")
  }

  /// The value a step sets is drawn in the text colour (R7), not the fit line's yellow: what the card draws with it less
  /// what it draws without it holds paper and no yellow.
  @Test(arguments: [Stage.box, .corners, .shoulders, .detail, .screenCorners])
  @MainActor func theValueIsDrawnInTheTextColour(_ stage: Stage) throws {
    let s = stage == .screenCorners ? screenCornerSession(outline: roundedOutline) : render.staged(stage)
    try #require(s.stage == stage)
    let card = try #require(s.stepCard)
    var noValue = card
    // a space keeps the line's height, so nothing else moves
    noValue.value = " "
    let with = try render.render(StepCardView(card: card))
    let without = try render.render(StepCardView(card: noValue))
    let paper = try render.count(with, near: RenderTests.paper) - render.count(without, near: RenderTests.paper)
    #expect(try colours(with).fitLine == colours(without).fitLine, "the value at \(stage) adds yellow")
    #expect(paper > 100, "the value at \(stage) adds \(paper) paper px")
  }
}
