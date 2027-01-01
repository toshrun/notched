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
/// drawn at or near the fit the display starts with. No case pushes a value far from its start, which can make a card
/// taller still: each px of notch depth lowers a Review's foot by 1.4 pt.
enum TallCard: String, CaseIterable, Sendable {
  /// The Review of a hand fit with a seed to replace, which says so before its one press.
  case reviewReplacing = "review-replacing"
  /// The Review of a fit that started from the display outline, on the corners a Pro-like panel reports.
  case reviewFromTheOutline = "review-from-the-outline"
  /// The Review of a fit that started from the display outline because the seed file to replace gave no fit. Its
  /// screen corners are the ones the display reports, whose exponents have decimals and wrap in the value's column.
  case reviewFromTheOutlineReplacing = "review-from-the-outline-replacing"
  /// The Review of a seed saved from the display outline and opened again, with a seed to replace.
  case reviewOfAnOutlineSeedReplacing = "review-outline-seed-replacing"
  /// The Review listing a fitted and a not measured screen corner, with a seed to replace.
  case reviewOfMixedCorners = "review-mixed-corners"
  /// The Review of a hole fit with a hole file to replace, after the first Return.
  case holeReviewReplacing = "hole-review-replacing"
  /// The width's card of an unread seed, with More open: the most keys a step card lists.
  case boxUnreadMoreOpen = "box-unread-more-open"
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

  /// The Review with a file to replace: a whole notch fit's says Replace before its one press; a hole fit's, and the
  /// screen corners run alone's, ask after their first Return.
  private func replacing(_ s: FitSession) throws -> FitSession {
    var s = review(s)
    if s.kind == .hole || s.screenCornersAlone {
      #expect(s.stage == .review && s.press(.lock) == .none)
      try #require(s.confirmingReplace && s.hud.notice != nil)
    } else {
      try #require(s.stage == .review && s.replacesSeed)
    }
    return s
  }

  /// The session of `card` and its card as the window draws it, More or Details open.
  @MainActor private func drawn(_ card: TallCard) throws -> (session: FitSession, image: CGImage) {
    let s = try tallSession(card)
    return (s, try render.render(FitCard(session: s, review: reviewContext, disclosureOpen: true)))
  }

  /// The session of `card`.
  @MainActor private func tallSession(_ card: TallCard) throws -> FitSession {
    switch card {
    case .reviewReplacing:
      let s = try replacing(render.staged(.review))
      return s
    case .reviewFromTheOutline:
      let seed = try outlineSeed()
      let s = review(session(start: seed.fit, outlineSource: seed.source, screenOutline: proLikeOutline))
      try #require(s.stage == .review && s.startedFromOutline)
      return s
    case .reviewFromTheOutlineReplacing:
      let seed = try outlineSeed()
      let s = try replacing(
        session(
          start: seed.fit, replaces: true, outlineSource: seed.source,
          screenOutline: screenCorners(of: seed.source.fits)))
      try #require(s.startedFromOutline && !s.startedFromSeed)
      let reported = s.reviewRows.filter { $0.cornerState == .fromMacOS }.map(\.value)
      // the top pair as macOS reports it, in whole px; the bottom pair is square
      try #require(reported.count == 1, "\(reported)")
      return s
    case .reviewOfAnOutlineSeedReplacing:
      let seed = try outlineSeed()
      let s = try replacing(session(start: seed.fit, replaces: true, fromSeed: true, outlineSource: seed.source))
      try #require(s.startedFromOutline)
      return s
    case .reviewOfMixedCorners:
      var s = session(replaces: true, screenOutline: squareTopLeftOutline)
      for key in [FitKey.lock, .right, .lock, .notMeasured] { _ = s.press(key) }
      s = try replacing(s)
      try #require(s.reviewRows.compactMap(\.cornerState) == [.fitted, .notMeasured])
      return s
    case .holeReviewReplacing:
      var s = session(replacesHoleFile: true)
      _ = s.press(.mode)
      s = try replacing(s)
      try #require(s.kind == .hole)
      return s
    case .boxUnreadMoreOpen:
      let s = session(replaces: true, unread: true)
      try #require(s.stage == .box && s.seedUnread)
      return s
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
  /// edge and pads its content by 20 pt, and a button is 32 pt high; the picture is at 2×.
  private func buttonRows(of image: CGImage, columns: Range<Int>) throws -> CGImage {
    let top = image.height - 2 * (20 + 20 + 32)
    return try #require(
      image.cropping(to: CGRect(x: columns.lowerBound, y: top, width: columns.count, height: 2 * 32)))
  }

  /// The accent button is drawn in the card's last rows, wholly in the right half, and ends at the card's inner right
  /// edge: the primary button is the rightmost.
  private func expectTheButtonsRow(in image: CGImage, _ card: String) throws {
    let inner = (2 * (20 + 20))..<(image.width - 2 * (20 + 20))
    #expect(try accent(in: buttonRows(of: image, columns: inner)) > 2000, "\(card): no accent button")
    let left = inner.lowerBound..<(image.width / 2)
    #expect(try accent(in: buttonRows(of: image, columns: left)) == 0, "\(card): accent at the left")
    let edge = (inner.upperBound - 16)..<inner.upperBound
    #expect(
      try accent(in: buttonRows(of: image, columns: edge)) > 400,
      "\(card): the accent button does not end at the right edge")
  }

  @Test @MainActor func theStepCardDrawsItsButtonsOnTheirOwnRowAtTheRight() throws {
    for (name, s) in [("box", render.staged(.box)), ("screen corners", screenCornerSession(outline: proLikeOutline))] {
      let card = try #require(s.stepCard)
      #expect(card.actions.last == KeyHint(keys: "⏎", action: "Next"))
      let full = try render.render(StepCardView(card: card))
      try expectTheButtonsRow(in: full, name)
      var bare = card
      bare.actions = []
      let without = try render.render(StepCardView(card: bare))
      // the row keeps More, shorter than a button
      #expect(height(full) - height(without) > 10, "\(name): the buttons have their own height in the row")
      let inner = (2 * (20 + 20))..<(without.width - 2 * (20 + 20))
      #expect(try accent(in: buttonRows(of: without, columns: inner)) == 0, "\(name): with no action, no button")
    }
  }

  @Test @MainActor func theReviewCardDrawsItsButtonsOnTheirOwnRowAtTheRight() throws {
    let notch = try #require(render.staged(.review).saveCard)
    try expectTheButtonsRow(in: try render.render(SaveCardView(card: notch, path: "")), "save")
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
      // the buttons are 32 pt high, 20 pt above the card's foot, which is 20 pt above the picture's; at 2x
      let buttonsTop = p.height - 2 * (20 + 20 + 32)
      let inner = (2 * (20 + 20))..<(p.width - 2 * (20 + 20))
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

  /// The saved card's close button is the one the home screen draws: 24 pt, the card's padding in from the top and the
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
      #expect(abs(close.width - 24) < 0.01 && abs(close.height - 24) < 0.01, "\(toast.title): \(close.size)")
      #expect(abs(close.minY - NotchCard.padding) < 0.01, "\(toast.title): \(close.minY) pt from the top")
      #expect(
        abs(host.frame.width - close.maxX - NotchCard.padding) < 0.01,
        "\(toast.title): \(host.frame.width - close.maxX) pt from the right")
    }
  }

  /// The key the keyboard maps for a keycap: Return, Backspace and Esc by their codes, a letter by its character.
  @MainActor private func keyboardKey(_ keycap: String) throws -> FitKey? {
    let (code, characters): (UInt16, String) =
      switch keycap {
      case "⏎": (36, "\r")
      case "⌫": (51, "\u{7f}")
      case "esc": (53, "\u{1b}")
      // a code no key of the fit has, so the character decides
      default: (999, keycap.lowercased())
      }
    let event = try #require(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
        characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    return FitWindowController.key(for: event)
  }

  /// Every button of every card the fit draws: a click sends the key its keycap names, the key the keyboard maps for
  /// that keycap, and both leave the same session. The x is Esc's.
  @Test @MainActor func aClickDoesWhatTheKeyDoes() throws {
    var seen = Set<String>()
    for (name, s) in everyCard() {
      let buttons: [KeyHint] =
        switch FitCardKind(s) {
        case .quit: FitSession.quitActions
        case .save(let card): card.actions + [SaveCardView.finder]
        case .step(let card): card.actions
        case .review, .hud: s.hud.actions
        }
      for hint in buttons {
        var click = FitKey.other
        KeyButton(hint: hint, perform: { click = $0 }).press()
        let key = try keyboardKey(hint.keys)
        seen.insert(hint.keys)
        #expect(
          click != .other && click == key,
          "\(name), \(hint.action): a click sends \(click), the key \(String(describing: key))")
        var clicked = s
        var pressed = s
        let a = clicked.press(click)
        let b = pressed.press(key ?? .other)
        #expect(a == b && clicked == pressed, "\(name), \(hint.action): the click and the key differ")
      }
    }
    #expect(seen.isSuperset(of: ["⏎", "⌫", "R", "F", "esc"]), "\(seen)")
    #expect(try keyboardKey("esc") == .escape, "the x sends Esc's key")
    // and each card draws those buttons as `KeyButton`s: no other button of a key
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("../../Sources/NotchFit").standardized
    for name in ["FitViews.swift", "StepCards.swift"] {
      let text = try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
      let buttons = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { $0.contains("Button(") && !$0.hasPrefix("KeyButton(") }
      let keyButton = "Button(action: press) { Text(hint.action) }"
      #expect(buttons == (name == "FitViews.swift" ? [keyButton] : []), "\(name): \(buttons)")
    }
  }
}
