import AppKit
import CoreGraphics
import Foundation
import NotchFitCore
import NotchedCore
import NotchedDesign
import Rigging
import SwiftUI
import Testing

@testable import NotchFit

/// The Mac17,2 display's geometry at its default size.
private let geometry = DisplayGeometry(
  panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
  pointHeight: 982)

/// What the Review names on that display, with its seeds in the default folder.
private let reviewContext = ReviewContext(
  display: "Built-in Retina Display · Mac17,2 · 1512 × 982 pt (default size)",
  seedPath: "~/Library/Application Support/Notched/seeds/Mac17,2-3024x1964.json",
  previousName: "Mac17,2-3024x1964.previous.json",
  holePath: "~/Library/Application Support/Notched/seeds/Mac17,2-3024x1964.hole.json",
  holePreviousName: "Mac17,2-3024x1964.hole.previous.json")

/// A session on that display's reported rectangle.
private func session(
  start: HandFit? = nil, replaces: Bool = false, unread: Bool = false, fromSeed: Bool = false,
  outlineSource: ScreenOutline.Source? = nil, replacesHoleFile: Bool = false,
  screenOutline: [ScreenCornerID: ScreenCornerOrigin]? = nil
) -> FitSession {
  let reported = HandFit.start(
    panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
  return FitSession(
    reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start ?? reported, replacesSeed: replaces,
    seedUnread: unread, startedFromSeed: fromSeed, outlineSource: outlineSource, replacesHoleFile: replacesHoleFile,
    screenOutline: screenOutline)
}

/// The fit and the outline source NotchFit reads back from a seed it saved from the display outline: the vector made
/// from Apple's path on a Mac17,2.
private func outlineSeed() throws -> (fit: HandFit, source: ScreenOutline.Source) {
  let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
  let url = root.appendingPathComponent("vectors/schema-0.6/profile-bezel-path-mac17-2.json")
  let seed = try #require(try validateProfile(bytes: [UInt8](try Data(contentsOf: url))).profile)
  let fit = try #require(HandFit.start(reading: seed).fit)
  let source = try #require(
    HandFit.outlineSource(
      of: seed, frame: (geometry.pointWidth, geometry.pointHeight), panelScale: geometry.panelScale))
  return (fit, source)
}

/// The screen corners of `fits` as a session takes them: a square piece is `square`, any other `reported`. From the
/// outline source of `outlineSeed()` they are the corners macOS reports on a Mac17,2, as a profile stores them.
private func screenCorners(of fits: BezelPathFits) -> [ScreenCornerID: ScreenCornerOrigin] {
  func origin(_ piece: BezelPieceFit) -> ScreenCornerOrigin {
    switch piece.curve {
    case .square: .square
    case .circular: .reported(.circular(radius: piece.radius))
    case .superellipse(let exponent): .reported(.superellipse(radius: piece.radius, exponent: exponent))
    }
  }
  return [
    .topLeft: origin(fits.topLeft), .topRight: origin(fits.topRight), .bottomRight: origin(fits.bottomRight),
    .bottomLeft: origin(fits.bottomLeft),
  ]
}

/// A card in a state that makes it tall on the test display: a question open, the most rows, the longest lines. Each is
/// drawn at or near the fit the display starts with. The tallest card NotchFit reaches there is
/// `reviewFromTheOutlineApartReplacing`: 817 pt tall, it ends 883 pt down the window. No case pushes a value far from
/// its start, which can make a card taller still: each px of notch depth lowers a Review's foot by 1.4 pt.
enum TallCard: String, CaseIterable, Sendable {
  /// The Review of a hand fit with a seed to replace, after the first Return: its question is open.
  case reviewReplacing = "review-replacing"
  /// The same Review with the sides set apart in Box, which gives each side its own corner and shoulder rows.
  case reviewApartReplacing = "review-apart-replacing"
  /// The Review of a fit that started from the display outline, on the corners a Pro-like panel reports.
  case reviewFromTheOutline = "review-from-the-outline"
  /// The Review of a fit that started from the display outline because the seed file to replace gave no fit, with the
  /// sides set apart in Box and its question open. Its screen corners are the ones the display reports, whose
  /// exponents have decimals and wrap in the value's column.
  case reviewFromTheOutlineApartReplacing = "review-from-the-outline-apart-replacing"
  /// The Review of a seed saved from the display outline and opened again, with its question open.
  case reviewOfAnOutlineSeedReplacing = "review-outline-seed-replacing"
  /// The same Review with the sides set apart in Box.
  case reviewOfAnOutlineSeedApartReplacing = "review-outline-seed-apart-replacing"
  /// The Review listing a square, a fitted, a not measured, and a from macOS screen corner, with its question open.
  case reviewOfMixedCorners = "review-mixed-corners"
  /// The Review of a hole fit with a hole file to replace, after the first Return.
  case holeReviewReplacing = "hole-review-replacing"
  /// The Screen corners card with the U question open.
  case screenCornersAsking = "screen-corners-asking"
  /// The Box card with the longest lines it shows: an unread seed, and the sides apart.
  case boxUnreadApart = "box-unread-apart"
  /// The same Box card carrying the longest notice any stage shows.
  case boxWithTheLongestNotice = "box-longest-notice"
}

/// Each of those cards fits the window, so the buttons row at its foot stays inside it.
@Suite struct TallCardTests {
  private let render = RenderTests()

  /// Locks stage after stage, and corner after corner, until the Review.
  private func review(_ s: FitSession) -> FitSession {
    var s = s
    for _ in 0..<20 where s.stage != .review { _ = s.press(.lock) }
    return s
  }

  /// The Review after its first Return, which asks before it replaces the seed or the hole file.
  private func replacing(_ s: FitSession) throws -> FitSession {
    var s = review(s)
    #expect(s.stage == .review && s.press(.lock) == .none)
    try #require(s.confirmingReplace && s.hud.notice != nil)
    return s
  }

  /// The Box stage of a seed that could not be rebuilt, with the sides set apart.
  private func boxUnreadApart() throws -> FitSession {
    var s = session(replaces: true, unread: true)
    _ = s.press(.sides)
    try #require(s.stage == .box && s.fit.sides == .apart && s.hud.detail.contains("could not be rebuilt"))
    return s
  }

  /// The session of `card` and its card, drawn.
  @MainActor private func drawn(_ card: TallCard) throws -> (session: FitSession, image: CGImage) {
    switch card {
    case .reviewReplacing:
      let s = try replacing(render.staged(.review))
      return (s, try render.render(ReviewCard(session: s, context: reviewContext)))
    case .reviewApartReplacing:
      var s = session(replaces: true)
      _ = s.press(.sides)
      s = try replacing(s)
      try #require(s.fit.sides == .apart && !s.startedFromOutline)
      return (s, try render.render(ReviewCard(session: s, context: reviewContext)))
    case .reviewFromTheOutline:
      let seed = try outlineSeed()
      let s = review(session(start: seed.fit, outlineSource: seed.source, screenOutline: proLikeOutline))
      try #require(s.stage == .review && s.startedFromOutline)
      return (s, try render.render(ReviewCard(session: s, context: reviewContext)))
    case .reviewFromTheOutlineApartReplacing:
      let seed = try outlineSeed()
      var s = session(
        start: seed.fit, replaces: true, outlineSource: seed.source, screenOutline: screenCorners(of: seed.source.fits))
      _ = s.press(.sides)
      s = try replacing(s)
      try #require(s.fit.sides == .apart)
      try #require(s.startedFromOutline && !s.startedFromSeed)
      let reported = s.reviewRows.filter { $0.cornerState == .fromMacOS }.map(\.value)
      try #require(reported.count == 2 && reported.allSatisfy { $0.contains(".") }, "\(reported)")
      return (s, try render.render(ReviewCard(session: s, context: reviewContext)))
    case .reviewOfAnOutlineSeedReplacing:
      let seed = try outlineSeed()
      let s = try replacing(session(start: seed.fit, replaces: true, fromSeed: true, outlineSource: seed.source))
      try #require(s.startedFromOutline)
      return (s, try render.render(ReviewCard(session: s, context: reviewContext)))
    case .reviewOfAnOutlineSeedApartReplacing:
      let seed = try outlineSeed()
      var s = session(start: seed.fit, replaces: true, fromSeed: true, outlineSource: seed.source)
      _ = s.press(.sides)
      s = try replacing(s)
      try #require(s.fit.sides == .apart)
      try #require(s.startedFromSeed && s.startedFromOutline)
      return (s, try render.render(ReviewCard(session: s, context: reviewContext)))
    case .reviewOfMixedCorners:
      var s = session(replaces: true, screenOutline: squareTopLeftOutline)
      for key in [FitKey.lock, .lock, .lock, .right, .lock, .notMeasured, .notMeasured] { _ = s.press(key) }
      s = try replacing(s)
      try #require(
        s.reviewRows.compactMap(\.cornerState) == [.square, .fitted, .notMeasured, .fromMacOS])
      return (s, try render.render(ReviewCard(session: s, context: reviewContext)))
    case .holeReviewReplacing:
      var s = session(replacesHoleFile: true)
      _ = s.press(.mode)
      s = try replacing(s)
      try #require(s.kind == .hole)
      return (s, try render.render(ReviewCard(session: s, context: reviewContext)))
    case .screenCornersAsking:
      var s = screenCornerSession(outline: roundedOutline)
      _ = s.press(.notMeasured)
      try #require(s.stage == .screenCorners && s.hud.notice?.hasPrefix(FitSession.notMeasuredQuestion) == true)
      return (s, try render.render(HUDCard(hud: s.hud)))
    case .boxUnreadApart:
      let s = try boxUnreadApart()
      return (s, try render.render(HUDCard(hud: s.hud)))
    case .boxWithTheLongestNotice:
      let s = try boxUnreadApart()
      // no key opens a notice in Box, so the longest one a stage shows is set on its content
      var hole = session(replacesHoleFile: true)
      _ = hole.press(.mode)
      let notices = try [
        FitSession.notMeasuredQuestion, replacing(render.staged(.review)).hud.notice, replacing(hole).hud.notice,
      ].compactMap { $0 }
      try #require(notices.count == 3)
      var hud = s.hud
      hud.notice = notices.max { $0.count < $1.count }
      return (s, try render.render(HUDCard(hud: hud)))
    }
  }

  @Test(arguments: TallCard.allCases)
  @MainActor func theTallCardFitsTheWindow(_ card: TallCard) throws {
    let (s, image) = try drawn(card)
    let height = Double(image.height) / 2 - 40
    let bottom = FitLayout(geometry: geometry).hudTop(bottom: s.shapeBottom) + height
    #expect(
      bottom <= FitLayout.height,
      "\(card.rawValue): the card is \(height) pt tall and ends \(bottom) pt down a \(FitLayout.height) pt window")
    try snapshot(image, "tall-\(card.rawValue).png")
  }
}

/// The buttons row as the cards draw it: on its own row at the foot of the card, at the right, the accent button last.
@Suite struct ActionRowTests {
  private let render = RenderTests()

  /// How many pixels of `image` are the accent: a button's fill, never the secondary text beside it.
  private func accent(in image: CGImage) throws -> Int {
    try render.count(image, near: RenderTests.accent, tolerance: RenderTests.accentTolerance)
  }

  @MainActor private func height(_ image: CGImage) -> Double { Double(image.height) / 2 - 40 }

  /// The rows of a drawn card where its buttons lie, cut to `columns`. The card ends 20 pt above the picture's lower
  /// edge and pads its content by 16 pt, and a button is 28 pt high; the picture is at 2×.
  private func buttonRows(of image: CGImage, columns: Range<Int>) throws -> CGImage {
    let top = image.height - 2 * (20 + 16 + 28)
    return try #require(
      image.cropping(to: CGRect(x: columns.lowerBound, y: top, width: columns.count, height: 2 * 28)))
  }

  /// The accent button is drawn in the card's last rows, wholly in the right half, and ends at the card's inner right
  /// edge: the primary button is the rightmost.
  private func expectTheButtonsRow(in image: CGImage, _ card: String) throws {
    let inner = (2 * (20 + 16))..<(image.width - 2 * (20 + 16))
    #expect(try accent(in: buttonRows(of: image, columns: inner)) > 2000, "\(card): no accent button")
    let left = inner.lowerBound..<(image.width / 2)
    #expect(try accent(in: buttonRows(of: image, columns: left)) == 0, "\(card): accent at the left")
    let edge = (inner.upperBound - 16)..<inner.upperBound
    #expect(
      try accent(in: buttonRows(of: image, columns: edge)) > 400,
      "\(card): the accent button does not end at the right edge")
  }

  @Test @MainActor func theHUDCardDrawsItsButtonsOnTheirOwnRowAtTheRight() throws {
    for (name, hud) in [
      ("box", render.staged(.box).hud), ("screen corners", screenCornerSession(outline: proLikeOutline).hud),
    ] {
      #expect(hud.actions == FitSession.actions)
      let full = try render.render(HUDCard(hud: hud))
      try expectTheButtonsRow(in: full, name)
      var bare = hud
      bare.actions = []
      let without = try render.render(HUDCard(hud: bare))
      #expect(height(full) - height(without) > 20, "\(name): the row has its own height in the card")
      let inner = (2 * (20 + 16))..<(without.width - 2 * (20 + 16))
      #expect(try accent(in: buttonRows(of: without, columns: inner)) == 0, "\(name): with no action, no button")
    }
  }

  @Test @MainActor func theReviewCardDrawsItsButtonsOnTheirOwnRowAtTheRight() throws {
    let notch = render.staged(.review)
    try expectTheButtonsRow(in: try render.render(ReviewCard(session: notch, context: reviewContext)), "review")
    var hole = session(replacesHoleFile: true)
    for key in [FitKey.mode, .lock, .lock] { _ = hole.press(key) }
    #expect(hole.kind == .hole && hole.stage == .review)
    try expectTheButtonsRow(in: try render.render(ReviewCard(session: hole, context: reviewContext)), "hole review")
  }

  /// An edge card leaves the library's `Space.s5` (24 pt) between its note and its buttons, as frames 05 and 06 do:
  /// from the note's lowest drawn pixel to the buttons' top, 24 pt and at most a descender's few points more.
  @Test @MainActor func theEdgeCardsLeaveTheFramesSpaceAboveTheirButtons() throws {
    for edge in [EdgeCase.noNotch, .noBuiltInDisplay, .scaled] {
      let p = try Pixels(render.render(EdgeCaseCard(edge: edge)))
      // the buttons are 28 pt high, 16 pt above the card's foot, which is 20 pt above the picture's; at 2x
      let buttonsTop = p.height - 2 * (20 + 16 + 28)
      let inner = (2 * (20 + 16))..<(p.width - 2 * (20 + 16))
      let note = try #require(
        (0..<buttonsTop).last { y in inner.contains { !p.holds([0, 0, 0, 255], $0, y) } }, "\(edge.tag): no note")
      let gap = Double(buttonsTop - 1 - note) / 2
      #expect(
        gap >= Double(RiggingNotched.Space.s5) && gap <= Double(RiggingNotched.Space.s5) + 4,
        "\(edge.tag): \(gap) pt between the note and the buttons, not the frames' \(RiggingNotched.Space.s5)")
    }
  }

  /// The edge cards and the toast, as frames 05, 06 and 07 draw them: the buttons at the right, the primary last.
  @Test @MainActor func theEdgeCardsAndTheToastDrawTheirButtonsAtTheRight() throws {
    for edge in [EdgeCase.noNotch, .noBuiltInDisplay, .scaled] {
      try expectTheButtonsRow(in: try render.render(EdgeCaseCard(edge: edge)), edge.tag)
    }
    for toast in [
      SavedToast(model: "Mac17,2", width: 368, depth: 64),
      SavedToast(model: "Mac17,2", width: 40, depth: 40, hole: true),
    ] {
      try expectTheButtonsRow(in: try render.render(ToastCard(toast: toast)), toast.title)
    }
  }

  /// The saved card's close button is the one the home screen draws: 20 pt, the card's padding in from the top and the
  /// right, for a seed and for a hole.
  @Test @MainActor func theToastsCloseButtonIsThePaddingInFromTheTopAndTheRight() throws {
    for toast in [
      SavedToast(model: "Mac17,2", width: 368, depth: 64),
      SavedToast(model: "Mac17,2", width: 40, depth: 40, hole: true),
    ] {
      var found: [CardPart: CGRect] = [:]
      let host = NSHostingView(rootView: ToastCard(toast: toast).onPreferenceChange(CardFrames.self) { found = $0 })
      host.frame = CGRect(origin: .zero, size: host.fittingSize)
      let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
      window.contentView = host
      host.layoutSubtreeIfNeeded()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
      let close = try #require(found[.close], "\(toast.title): no close button")
      #expect(abs(close.width - 20) < 0.01 && abs(close.height - 20) < 0.01, "\(toast.title): \(close.size)")
      #expect(abs(close.minY - NotchCard.padding) < 0.01, "\(toast.title): \(close.minY) pt from the top")
      #expect(
        abs(host.frame.width - close.maxX - NotchCard.padding) < 0.01,
        "\(toast.title): \(host.frame.width - close.maxX) pt from the right")
    }
  }
}
