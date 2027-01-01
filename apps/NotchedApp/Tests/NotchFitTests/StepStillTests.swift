import CoreGraphics
import Foundation
import NotchFitCore
import Testing

@testable import NotchFit

/// The folder `NOTCHED_PR_SHOTS` names, where the pull request's stills are written. Nothing is written when it is not
/// set.
private let stepShots: URL? = ProcessInfo.processInfo.environment["NOTCHED_PR_SHOTS"].map {
  URL(fileURLWithPath: $0, isDirectory: true)
}

/// The cards of the steps `docs/images` has no still of, for the pull request to show beside their drawings
/// (docs/design/screens/notchfit-shoulders and screen-corners-bottom), and the edge cards whose keycaps changed: each
/// card alone, drawn on the CPU at 2 px a point as `DocImageTests` draws the documentation's stills.
@Suite(.enabled(if: stepShots != nil, "set NOTCHED_PR_SHOTS to write the step cards' stills"), .serialized)
struct StepStillTests {
  @Test @MainActor func theShouldersCard() throws {
    let card = try #require(RenderTests().staged(.shoulders).stepCard)
    #expect(card.label == "Shoulders")
    try writePNG(
      try renderOnTheCPU(StepCardView(card: card)), "notchfit-shoulders-after.png", in: try #require(stepShots))
  }

  @Test @MainActor func theBottomCornersCard() throws {
    let card = try #require(screenCornerSession(outline: roundedOutline, at: .bottom).stepCard)
    #expect(card.label == "Bottom corners")
    try writePNG(
      try renderOnTheCPU(StepCardView(card: card)), "screen-corners-bottom-after.png", in: try #require(stepShots))
  }

  /// The scaled display's edge card, whose filled Open Displays Settings shows the Return keycap.
  @Test @MainActor func theScaledEdgeCard() throws {
    #expect(EdgeCase.scaled.returnAction == .openSettings)
    try writePNG(
      try renderOnTheCPU(EdgeCaseCard(edge: .scaled)), "edge-scaled-after.png", in: try #require(stepShots))
  }

  /// An edge card whose filled button is Close, which shows the Return keycap.
  @Test @MainActor func anEdgeCardClosedByReturn() throws {
    #expect(EdgeCase.noNotch.returnAction == .close)
    try writePNG(
      try renderOnTheCPU(EdgeCaseCard(edge: .noNotch)), "edge-close-after.png", in: try #require(stepShots))
  }
}
