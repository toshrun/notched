import AppKit
import CoreGraphics
import Foundation
import ImageIO
import NotchFitCore
import NotchedCore
import NotchedMac
import NotchedMeasure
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

/// The identifier of the model with the longest name.
private func longestModelIdentifier() throws -> String {
  try #require(BundledCatalogue.catalogue?.models.max { $0.name.count < $1.name.count }?.modelIdentifier)
}

/// Every home screen, each with the longest words its state can hold: the catalogue's longest Mac name, a long display
/// name, the published profile's id, and a seed's date.
@MainActor private func everyHome() throws -> [(name: String, state: HomeState)] {
  let longestModel = try longestModelIdentifier()
  let long = display(name: "Built-in Liquid Retina XDR Display")
  return [
    ("profile", home(.ready(display()), published: [try measuredProfile()], seed: try seed("2026-12-20"))),
    ("seed", home(.ready(display()), seed: try seed("2026-12-20"))),
    ("neither", home(.ready(display()))),
    ("corners-four", home(.ready(display()), seed: try seedWithCorners(4))),
    ("corners-two", home(.ready(display()), seed: try seedWithCorners(2))),
    ("corners-none", home(.ready(display()), seed: try seedWithCorners(0))),
    ("screen-corners-unavailable", home(.ready(display()), screenCorners: squareCorners)),
    ("no-built-in-display", home(.noBuiltInDisplay)),
    ("scaled", home(.scaled(display(mode: (3600, 2338), points: (1800, 1169))), published: [try publishedProfile()])),
    ("no-notch", home(.noNotch(display(notch: false)))),
    ("hole-stated", home(.holeStated(holeFacts(model: "Mac17,10", rectangle: false)), model: "Mac17,10")),
    ("longest profile", home(.ready(long), published: [try publishedProfile()], seed: try seed("2026-12-20"))),
    ("longest blocked", home(.noBuiltInDisplay, model: longestModel)),
    (
      "measure-in-progress",
      home(
        .ready(display()), seed: try seed("2026-12-20"),
        measure: MeasureHistory(
          lastDate: "2026-12-28", unfinished: SavedSession(date: "2026-12-28", completed: 12, total: 80)))
    ),
    ("results-files", home(.ready(display()), seed: try seed("2026-12-20"), results: 3)),
    (
      "measure-done",
      home(.ready(display()), seed: try seed("2026-12-20"), measure: MeasureHistory(lastDate: "2026-12-28"))
    ),
  ]
}

/// A seed fitted on 2026-12-20 whose corners were saved on 2026-12-22 by the Screen corners step alone: `count` of the
/// four are stated.
private func seedWithCorners(_ count: Int) throws -> Profile {
  let round = PanelCorner(curve: .circular, radius: 60)
  let all = [round, round, .square, round]
  let corners =
    count == 0
    ? nil
    : PanelCorners(
      topLeft: all[0], topRight: all[1], bottomLeft: count > 2 ? all[2] : nil, bottomRight: count > 3 ? all[3] : nil)
  return try seed("2026-12-20").savingScreenCorners(corners, date: "2026-12-22", contributor: "tester")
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
      // 448 pt, or the row of buttons and its padding when the row does not fit in it (four steps' buttons do not)
      #expect(abs(window.frame.width - card.cardWidth) < 0.5, "\(name): the card is \(window.frame.width) pt wide")
      #expect(card.cardWidth >= HomeCard.width, "\(name): narrower than \(HomeCard.width) pt")
      if case .blocked = state.content {
        #expect(abs(window.frame.width - HomeCard.width) < 0.5, "\(name): a blocked card keeps its width")
      }
      #expect(
        abs(airVisible.maxY - window.frame.maxY - CardWindow.menuBarGap) < 0.5,
        "\(name): the card hangs under the menu bar")
      #expect(
        window.frame.minY >= airVisible.minY,
        "\(name): the card reaches \(airVisible.minY - window.frame.minY) pt past the visible frame")
      // a card of odd width on a display of even width cannot be centred nearer than half a point
      #expect(abs(window.frame.midX - airScreen.midX) <= 0.5, "\(name): centred on the display")
      // a card's width of clear space round it, so a line that pushes past the edge, however far, is drawn there
      let margin = card.cardWidth
      #expect(
        try drawnOutsideTheCard(render(card, margin: margin), margin: margin) == 0,
        "\(name): something reaches past the card's edge")
    }
  }
}

/// Where each part of `view` that reports its place sits, in the card's own points, once laid out.
@MainActor private func frames(of view: some View) -> [CardPart: CGRect] {
  var found: [CardPart: CGRect] = [:]
  let host = NSHostingView(rootView: view.onPreferenceChange(CardFrames.self) { found = $0 })
  host.frame = CGRect(origin: .zero, size: host.fittingSize)
  let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
  window.contentView = host
  host.layoutSubtreeIfNeeded()
  RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
  return found
}

/// The home screen's close button and buttons sit where the design puts them, in every state: the x is the card's
/// padding in from the top and the right; every other button shares one row, one height and one centre line, the last
/// ending at the content's right edge; with no step to run there is no row at all; and a long row widens the card.
@Suite struct HomeButtonsTests {
  @Test @MainActor func theCloseButtonIsThePaddingInFromTheTopAndTheRight() throws {
    for (name, state) in try everyHome() {
      let card = HomeCard(state: state)
      let width = NSHostingView(rootView: card).fittingSize.width
      let close = try #require(frames(of: card)[.close], "\(name): no close button")
      #expect(abs(close.width - 24) < 0.01 && abs(close.height - 24) < 0.01, "\(name): the x is \(close.size)")
      #expect(abs(close.minY - NotchCard.padding) < 0.01, "\(name): \(close.minY) pt from the top")
      #expect(abs(width - close.maxX - NotchCard.padding) < 0.01, "\(name): \(width - close.maxX) pt from the right")
    }
  }

  @Test @MainActor func everyOtherButtonSharesOneRowEndingAtTheContentsRightEdge() throws {
    for (name, state) in try everyHome() {
      let card = HomeCard(state: state)
      let width = NSHostingView(rootView: card).fittingSize.width
      let buttons = frames(of: card).filter { if case .button = $0.key { true } else { false } }.map(\.value)
      let expected: Int
      switch state.content {
      case .steps(_, let rows): expected = rows.count
      case .blocked(let edge): expected = (edge.opensDisplaySettings ? 1 : 0) + (state.holeFit == nil ? 0 : 1)
      }
      #expect(buttons.count == expected, "\(name): \(buttons.count) buttons, not \(expected)")
      guard let first = buttons.first else { continue }
      for b in buttons {
        #expect(abs(b.height - first.height) < 0.01, "\(name): heights \(b.height) and \(first.height)")
        #expect(abs(b.midY - first.midY) < 0.01, "\(name): centre lines \(b.midY) and \(first.midY)")
      }
      let last = try #require(buttons.max { $0.maxX < $1.maxX })
      #expect(abs(last.maxX - (width - NotchCard.padding)) < 0.01, "\(name): the row ends \(width - last.maxX) pt in")
      let close = try #require(frames(of: card)[.close])
      #expect(abs(last.maxX - close.maxX) < 0.01, "\(name): the x and the buttons share a right edge")
    }
  }

  /// The buttons run left to right as the steps do: Results, Measure (or Continue measuring when a session stopped
  /// short), Fit corners, and the fit's primary, Fit outline, rightmost; each 8 pt from the next.
  @Test @MainActor func resultsThenMeasureThenTheFitsButtonsAndSaysWhenMeasureGoesOn() throws {
    let plain = frames(of: HomeCard(state: home(.ready(display()))))
    let results = try #require(plain[.button("Results")])
    let measure = try #require(plain[.button("Measure")])
    let corners = try #require(plain[.button("Fit corners")])
    let outline = try #require(plain[.button("Fit outline")])
    #expect(results.maxX < measure.minX && abs(measure.minX - results.maxX - 8) < 0.01, "Results is leftmost")
    #expect(measure.maxX < corners.minX && abs(corners.minX - measure.maxX - 8) < 0.01)
    #expect(corners.maxX < outline.minX, "the fit's primary is rightmost")
    let saved = SavedSession(date: "2026-12-28", completed: 12, total: 80)
    let going = home(.ready(display()), measure: MeasureHistory(lastDate: "2026-12-28", unfinished: saved))
    let found = frames(of: HomeCard(state: going))
    #expect(found[.button("Continue measuring")] != nil && found[.button("Measure")] == nil)
    #expect(found[.button("Fit outline")] != nil, "the fit's primary button stays")
    let again = try #require(found[.button("Results")])
    let continuing = try #require(found[.button("Continue measuring")])
    #expect(again.maxX < continuing.minX)
  }

  @Test @MainActor func theStepsButtonsAreNamedForWhatTheyFitAndThePrimaryIsRightmost() throws {
    let state = home(.ready(display()))
    let found = frames(of: HomeCard(state: state))
    let outline = try #require(found[.button("Fit outline")])
    let corners = try #require(found[.button("Fit corners")])
    #expect(corners.maxX < outline.minX && abs(outline.minX - corners.maxX - 8) < 0.01)
    #expect(found[.button("Run")] == nil && found[.button("Quit")] == nil)
  }

  @Test @MainActor func aTitleBesideTheXKeepsTwelvePointsClearOfIt() throws {
    let longest = try longestModelIdentifier()
    for state in [home(.ready(display()), model: longest), home(.noBuiltInDisplay, model: longest)] {
      let found = frames(of: HomeCard(state: state))
      let close = try #require(found[.close])
      for part in [CardPart.title("This Mac"), .title(state.name)] {
        let title = try #require(found[part], "\(part): not reported")
        #expect(
          title.maxX <= close.minX - CardCloseButton.clearance || title.minY >= close.maxY,
          "\(part) reaches \(title.maxX) pt, the x starts at \(close.minX)")
      }
    }
  }

  /// What VoiceOver reads: the x says "Quit Notched", and each step's button says the step it runs. SwiftUI builds its
  /// accessibility tree only for a running assistive client, so a unit test reads the labels the views are given.
  @Test @MainActor func theLabelsNameWhatEachButtonDoes() {
    #expect(HomeCard.quitLabel == "Quit Notched")
    #expect(HomeStep.allCases.map(\.buttonLabel) == ["Fit notch outline", "Fit screen corners", "Measure", "Results"])
    #expect(ToastCard.closeLabel == "Close")
    #expect(HomeStep.allCases.map(\.buttonTitle) == ["Fit outline", "Fit corners", "Measure", "Results"])
  }

  /// A step whose button is long makes the row too wide for 448 pt: the card is wider by exactly the row and its
  /// padding, and the buttons stay on one row, the last still ending at the padding.
  @Test @MainActor func aWideRowWidensTheCardAndStaysOnOneRow() throws {
    let state = home(.ready(display()))
    let long = { (step: HomeStep) in step.buttonTitle + " with a much longer name" }
    let card = HomeCard(state: state, buttonTitle: long)
    let width = NSHostingView(rootView: card).fittingSize.width
    #expect(width > HomeCard.width, "the card is \(width) pt")
    let found = frames(of: card)
    let buttons = found.filter { if case .button = $0.key { true } else { false } }.map(\.value)
    #expect(buttons.count == 4)
    #expect(Set(buttons.map { $0.midY.rounded() }).count == 1, "the buttons wrapped")
    let first = try #require(buttons.min { $0.minX < $1.minX })
    let last = try #require(buttons.max { $0.maxX < $1.maxX })
    // the measured row is rounded up to a whole point
    #expect(
      first.minX >= NotchCard.padding && first.minX < NotchCard.padding + 1.01,
      "the row fills the card: starts \(first.minX) pt in")
    #expect(abs(last.maxX - (width - NotchCard.padding)) < 0.01)
  }

  @Test @MainActor func aRowTooWideForTheCardWidensItAndAFittingOneLeavesIt() {
    #expect(HomeCard.width(forButtons: 300) == HomeCard.width)
    #expect(HomeCard.width(forButtons: 500) == 500 + 2 * NotchCard.padding)
  }
}

/// A published profile's id is one word on one line: one too long for the card loses its middle, and the card is as
/// tall as with a short one.
/// The Home button of Screen corners run alone carries ⏎ and esc: esc keeps its own width beside ⏎, so neither key is
/// cut, rather than be squeezed into a square of one glyph.
@Suite struct KeyCapTests {
  @Test @MainActor func aNamedKeyBesideAGlyphKeepsItsWidth() {
    func width(_ keys: String) -> Double { NSHostingView(rootView: KeyCap(keys: keys)).fittingSize.width }
    #expect(width("esc") > KeyCap.width)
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
    let wanted = [
      "profile", "seed", "neither", "corners-four", "corners-two", "corners-none", "no-built-in-display",
      "screen-corners-unavailable", "scaled", "no-notch", "hole-stated", "measure-in-progress", "measure-done",
      "results-files",
    ]
    for (name, state) in try everyHome() where wanted.contains(name) {
      let image = try render(HomeCard(state: state))
      try write(image, to: folder.appendingPathComponent("home-\(name).png"))
    }
  }

  /// The card shown after a save, which shares the home screen's close button.
  @Test @MainActor func theSavedCard() throws {
    let folder = try #require(shotsFolder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let image = try render(ToastCard(toast: SavedToast(model: "Mac17,2", width: 368, depth: 64)))
    try write(image, to: folder.appendingPathComponent("notchfit-saved.png"))
  }

  /// The card shown after the Screen corners step saves.
  @Test @MainActor func theSavedCardOfTheCorners() throws {
    let folder = try #require(shotsFolder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let toast = SavedToast(model: "Mac17,2", width: 368, depth: 64, corners: 3, cornersAlone: true)
    try write(try render(ToastCard(toast: toast)), to: folder.appendingPathComponent("notchfit-saved-corners.png"))
  }

  /// The Review of Screen corners run alone from home, reached with Return as a person reaches it.
  @Test @MainActor func theScreenCornersReviewRunAlone() throws {
    let folder = try #require(shotsFolder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    _ = NSApplication.shared
    let seeds = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: seeds) }
    // Screen corners saves into a seed, so one is there; reading it back takes minutes in a debug build, so it is not
    _ = try saveSeed(try seed("2026-12-20"), in: seeds)
    let controller = AppController(
      seeds: seeds, handle: { _ in "tester" }, showsWindows: false, reading: { _ in (nil, false) },
      notifications: NotificationCenter())
    controller.start(display: display(), at: .screenCorners)
    let fit = try #require(controller.fit)
    for _ in 0..<8 where fit.model.session.stage == .screenCorners {
      fit.apply(.right, shift: false)
      fit.apply(.lock, shift: false)
    }
    try #require(fit.model.session.stage == .review)
    // the folder is a temporary one: the picture shows where a seed is kept
    var context = fit.model.review
    context.seedPath = "~/Library/Application Support/Notched/seeds/Mac17,2-3024x1964.json"
    let image = try render(ReviewCard(session: fit.model.session, context: context))
    try write(image, to: folder.appendingPathComponent("screen-corners-alone-review.png"))
  }

  private func write(_ image: CGImage, to url: URL) throws {
    let out = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(out, image, nil)
    #expect(CGImageDestinationFinalize(out))
  }
}
