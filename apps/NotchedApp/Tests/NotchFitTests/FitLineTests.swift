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

  @Test(arguments: ScreenCornerPair.allCases)
  @MainActor func theCropsLitPxAreTheFitLine(_ pair: ScreenCornerPair) throws {
    let s = screenCornerSession(outline: roundedOutline, at: pair)
    let inset = try #require(s.hud.inset)
    let (accent, fitLine) = try colours(try render.render(ScreenCornerInsetView(inset: inset)))
    #expect(accent == 0, "\(accent) accent px in the crop")
    // 8 × 8 image px a lit px
    #expect(fitLine >= inset.dots.count * 64 * 8 / 10, "\(fitLine) yellow px for \(inset.dots.count) lit px")
  }

  /// Both markers of the pair: one in each half of the map.
  @Test(arguments: ScreenCornerPair.allCases)
  @MainActor func theMapsMarkersAreTheFitLine(_ pair: ScreenCornerPair) throws {
    let image = try render.render(ScreenMap(corners: Set(pair.corners)))
    let (accent, _) = try colours(image)
    #expect(accent == 0, "\(accent) accent px in the map")
    let half = image.width / 2
    for (side, x) in [("left", 0), ("right", half)] {
      let part = try #require(image.cropping(to: CGRect(x: x, y: 0, width: half, height: image.height)))
      let fitLine = try colours(part).fitLine
      #expect(fitLine > 20, "\(fitLine) yellow px in the map's \(side) marker")
    }
  }

  /// The outline preview's dots; its dashed centre line, which the outline mirrors about, keeps the accent.
  @Test @MainActor func theReviewsPreviewsDrawTheDotsInTheFitLine() throws {
    let fit = render.staged(.review).fit
    let image = try render.render(OutlinePreview(fit: fit))
    // the centre line's column: the render's 20 pt of padding, the preview's 6 pt, and half the outline's reach
    let reach = fit.halfWidth + fit.shoulder
    let k = min(OutlinePreview.pointsPerPixel, OutlinePreview.maximumWidth / (2 * reach))
    let centre = Int(((20 + 6 + reach * k) * 2).rounded())
    let left = try #require(image.cropping(to: CGRect(x: 0, y: 0, width: centre - 4, height: image.height)))
    let right = try #require(
      image.cropping(to: CGRect(x: centre + 4, y: 0, width: image.width - centre - 4, height: image.height)))
    let beside = try colours(left).accent + colours(right).accent
    let outline = try colours(image)
    #expect(beside == 0 && outline.fitLine > 200, "the outline preview: \(outline), \(beside) accent px off its centre")
    #expect(outline.accent > 0, "the centre line is drawn")
    let hole = try colours(try render.render(HolePreview(hole: holeSession(at: .review).hole)))
    #expect(hole.accent == 0 && hole.fitLine > 50, "the hole preview: \(hole)")
  }

  /// The value being fitted, as what the HUD draws with it less what it draws without it.
  @Test(arguments: [Stage.box, .corners, .shoulders, .detail, .screenCorners, .place, .size])
  @MainActor func theValueBeingFittedIsTheFitLine(_ stage: Stage) throws {
    let s =
      switch stage {
      case .place, .size: holeSession(at: stage)
      case .screenCorners: screenCornerSession(outline: roundedOutline)
      default: render.staged(stage)
      }
    try #require(s.stage == stage)
    var noValue = s.hud
    // a space keeps the line's height, so nothing else moves
    noValue.value = " "
    let with = try colours(try render.render(HUDCard(hud: s.hud)))
    let without = try colours(try render.render(HUDCard(hud: noValue)))
    #expect(with.accent == without.accent, "the value at \(stage) adds \(with.accent - without.accent) accent px")
    #expect(with.fitLine - without.fitLine > 100, "the value at \(stage) adds \(with.fitLine - without.fitLine) px")
  }
}
