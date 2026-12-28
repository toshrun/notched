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

/// The stills for the pull request, written only when `NOTCHED_PR_SHOTS` names a folder: the edge check in each state,
/// drawn offscreen at 2×, with no animation. None has a before: each is an addition.
private let shotsFolder: URL? = ProcessInfo.processInfo.environment["NOTCHED_PR_SHOTS"].map {
  URL(fileURLWithPath: $0, isDirectory: true)
}

@Suite(.enabled(if: shotsFolder != nil, "set NOTCHED_PR_SHOTS to write the edge check's stills"), .serialized)
struct CheckStillTests {
  @MainActor private func render(_ view: some View, margin: Double = 20) throws -> CGImage {
    let renderer = ImageRenderer(content: view.padding(margin).transaction { $0.animation = nil })
    renderer.scale = 2
    return try #require(renderer.cgImage)
  }

  private func write(_ image: CGImage, _ name: String) throws {
    let folder = try #require(shotsFolder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let out = try #require(
      CGImageDestinationCreateWithURL(
        folder.appendingPathComponent(name) as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(out, image, nil)
    #expect(CGImageDestinationFinalize(out))
  }

  /// A check on the published profile, opened and read from its window.
  @MainActor private func started(_ options: CheckOptions = CheckOptions(), _ run: CheckRun) throws -> CheckModel {
    run.controller.startCheck(options)
    return try run.window.model
  }

  @Test @MainActor func theHomeScreenWithItsEdgeCheckStep() throws {
    let done = HomeState(
      verdict: .ready(display()), model: "Mac17,2", catalogue: BundledCatalogue.catalogue, macOS: "macOS 26.2",
      published: [try measuredProfile()], seed: try seed("2026-12-20"), holeSeed: nil, lastCheck: "2026-12-22")
    try write(try render(HomeCard(state: done)), "home-edge-check.png")
    let never = home(.ready(display()), published: [try publishedProfile()])
    try write(try render(HomeCard(state: never)), "home-edge-check-not-done.png")
    let none = home(.ready(display()))
    try write(try render(HomeCard(state: none)), "home-edge-check-no-profile.png")
  }

  /// The whole built-in display at its own size: the line, the segment being marked in the accent colour, and the card.
  @Test @MainActor func theLineOverTheWholeScreenMidCheck() throws {
    let run = try CheckRun()
    let model = try started(.init(), run)
    let window = try run.window
    window.apply(.confirm)
    window.apply(.fits)
    window.apply(.fits)
    let rgba = edgeCheckPicture(model.image, highlight: model.marking.current)
    let line = try #require(makeImage(rgba: rgba, width: model.image.width, height: model.image.height))
    let screen = ZStack {
      Palette.stage
      Image(decorative: line, scale: 2).interpolation(.none).resizable().frame(width: 1512, height: 982)
      CheckRootView(model: model)
    }
    .frame(width: 1512, height: 982)
    try write(try render(screen, margin: 0), "check-line.png")
  }

  @Test @MainActor func theSummaryTheSavedCardAndTheEscQuestion() throws {
    let run = try CheckRun()
    let model = try started(.init(), run)
    let window = try run.window
    window.apply(.confirm)
    window.apply(.fits)
    window.apply(.skip)
    window.apply(.doesNotFit)
    window.apply(.gap)
    while model.marking.phase == .marking { window.apply(.fits) }
    try #require(model.marking.phase == .summary)
    // the stills show the real default folder, not this run's temporary one
    let shownFolder = (defaultChecksFolder().path as NSString).abbreviatingWithTildeInPath
    model.checksPath = shownFolder
    try write(try render(CheckCard(model: model)), "check-summary.png")
    window.apply(.escape)
    try write(try render(CheckCard(model: model)), "check-esc-confirm.png")
    window.apply(.other)
    window.apply(.confirm)
    if case .saved(let path) = model.result {
      model.result = .saved(path: shownFolder + "/" + (path as NSString).lastPathComponent)
    }
    try write(try render(CheckCard(model: model)), "check-saved.png")
  }

  @Test @MainActor func theGlowLineMarksNothing() throws {
    let run = try CheckRun()
    let model = try started(CheckOptions(style: .glow), run)
    try write(try render(CheckCard(model: model)), "check-glow.png")
  }

  @Test @MainActor func theCardsOfACheckThatCannotRun() throws {
    let problem = try #require(
      edgeLineModeProblem(for: DisplayMode(width: 3600, height: 2338), profile: try publishedProfile()))
    try write(try render(EdgeCaseCard(edge: .checkScaled(problem.message))), "check-scaled.png")
    try write(try render(EdgeCaseCard(edge: .checkNoProfile(macKey))), "check-no-profile.png")
    try write(
      try render(EdgeCaseCard(edge: .checkProblem("--style is soft; use crisp or glow"))), "check-refused.png")
  }
}
