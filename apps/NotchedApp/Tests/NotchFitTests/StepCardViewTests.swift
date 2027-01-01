import AppKit
import CoreGraphics
import Foundation
import NotchFitCore
import NotchedCore
import NotchedMac
import Rigging
import SwiftUI
import Testing

@testable import NotchFit

/// A 13-inch panel of 1280 × 800 pt at 2×, the smallest a notch fit is drawn for (decision 253.24).
private let smallScreen = DisplayGeometry(
  panelWidth: 2560, panelHeight: 1600, framebufferWidth: 2560, framebufferHeight: 1600, pointWidth: 1280,
  pointHeight: 800)

/// A session on that panel, its notch the reference one, every screen corner rounded.
private func smallSession(replaces: Bool) -> FitSession {
  let start = HandFit.start(
    panelWidth: 2560, panelHeight: 1600, reported: Rect(x: 547.5, y: 0, width: 185, height: 32), scale: 2)
  return FitSession(
    reported: Rect(x: 1095, y: 0, width: 370, height: 64), start: start, replacesSeed: replaces,
    screenOutline: roundedOutline)
}

/// Every card of a whole notch fit on that panel: each part, the depth, both pairs, and Save with and without a fit to
/// replace.
private func everySmallCard() -> [(name: String, session: FitSession)] {
  var out: [(String, FitSession)] = []
  var s = smallSession(replaces: false)
  out.append(("width", s))
  var depth = s
  _ = depth.press(.down)
  out.append(("depth", depth))
  for name in ["lower corners", "shoulders", "corner shape"] {
    _ = s.press(.adjust)
    out.append((name, s))
  }
  _ = s.press(.lock)
  out.append(("top corners", s))
  _ = s.press(.lock)
  out.append(("bottom corners", s))
  _ = s.press(.lock)
  out.append(("save", s))
  var replacing = smallSession(replaces: true)
  for _ in 0..<3 { _ = replacing.press(.lock) }
  out.append(("save replacing", replacing))
  return out
}

@Suite struct SmallScreenTests {
  private let render = RenderTests()

  /// Every card fits a 1280 × 800 pt screen without scrolling, Details and More closed: its top under the notch plus its
  /// height is at most 800 pt, and its width at most 1280.
  @Test @MainActor func everyCardFitsA1280By800Screen() throws {
    let cards = everySmallCard()
    #expect(Set(cards.map(\.session.stage)) == [.box, .corners, .shoulders, .detail, .screenCorners, .review])
    let pairs = cards.filter { $0.session.stage == .screenCorners }.map(\.session.activeScreenCornerPair)
    #expect(pairs == [.top, .bottom])
    #expect(cards.last?.session.saveCard?.note != nil, "the last card replaces a saved fit")
    let layout = FitLayout(geometry: smallScreen)
    for (name, s) in cards {
      let review = ReviewContext(display: "", seedPath: "", previousName: "")
      let image = try render.render(FitCard(session: s, review: review))
      let width = Double(image.width) / 2 - 40
      let height = Double(image.height) / 2 - 40
      let bottom = layout.hudTop(bottom: s.shapeBottom) + height
      #expect(width <= 1280 && bottom <= 800, "\(name): \(width) × \(height) pt, its foot \(bottom) pt down")
      #expect(width == StepCardView.width, "\(name): \(width) pt wide")
    }
  }
}

/// WCAG 2's contrast of the text every part draws, on what lies behind it over the card's black.
@Suite struct ContrastTests {
  /// The colour's sRGB components and its opacity.
  private func rgba(_ colour: Color) -> [Double] {
    let ns = NSColor(colour).usingColorSpace(.sRGB)!
    return [ns.redComponent, ns.greenComponent, ns.blueComponent, ns.alphaComponent].map(Double.init)
  }

  /// `layers` laid over black, bottom first, each by its opacity.
  private func composite(_ layers: [Color]) -> [Double] {
    layers.reduce([0, 0, 0]) { under, layer in
      let c = rgba(layer)
      return (0..<3).map { c[$0] * c[3] + under[$0] * (1 - c[3]) }
    }
  }

  /// WCAG 2's relative luminance of sRGB components.
  private func luminance(_ rgb: [Double]) -> Double {
    let linear = rgb.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
    return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
  }

  @Test func everyTextIsElevenPointsAndFourAndAHalfToOne() {
    #expect(PartText.all.count > 20, "every role is listed: \(PartText.all.count)")
    for ink in [Ink(), Ink(increased: true)] {
      for role in PartText.all {
        #expect(role.size >= Size.caption && Size.caption >= 11, "\(role): \(role.size) pt")
        let back = composite(role.backgrounds)
        let text = composite(role.backgrounds + [role.colour(ink)])
        let (a, b) = (luminance(text), luminance(back))
        let ratio = (max(a, b) + 0.05) / (min(a, b) + 0.05)
        #expect(ratio >= 4.5, "\(role)\(ink.increased ? ", increased" : ""): \(ratio):1")
      }
    }
  }
}

/// More and Details: closed at first, Tab opens and closes them, and a new card opens with them closed (253.20).
@Suite(.serialized) struct DisclosureTests {
  private let render = RenderTests()

  @MainActor private func controller(_ session: FitSession) -> FitWindowController {
    FitWindowController(
      display: DisplayFacts(
        displayID: 1, isMain: true, isBuiltIn: true, name: "Built-in Retina Display",
        key: ProfileKey(
          modelIdentifier: "Mac17,2", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552,
          displayProduct: 41052),
        fingerprint: Fingerprint(reportedNotch: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2),
        geometry: DisplayGeometry(
          panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
          pointHeight: 982)),
      model: FitModel(session: session, review: ReviewContext(display: "", seedPath: "", previousName: "")))
  }

  private func key(_ code: UInt16, _ characters: String) throws -> NSEvent {
    try #require(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
        characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
  }

  @Test @MainActor func tabOpensAndClosesAndEachNewCardOpensClosed() throws {
    let c = controller(screenCornerSession(outline: roundedOutline, locks: 0))
    let tab = try key(FitWindowController.tabKeyCode, "\t")
    #expect(!c.model.disclosureOpen, "a card opens with More closed")
    #expect(c.handle(tab) && c.model.disclosureOpen)
    let before = c.model.session
    #expect(c.handle(tab) && !c.model.disclosureOpen)
    #expect(c.model.session == before, "Tab sets nothing in the fit")
    // a new part, a new step, the next pair, and the quit card each open closed
    let presses: [(String, NSEvent)] = [
      ("lower corners", try key(0, "a")), ("screen corners", try key(36, "\r")),
      ("the bottom pair", try key(36, "\r")), ("the quit card", try key(53, "\u{1b}")),
    ]
    for (name, press) in presses {
      _ = c.handle(tab)
      #expect(c.model.disclosureOpen, "\(name): Tab opens")
      _ = c.handle(press)
      #expect(!c.model.disclosureOpen, "\(name): the new card opens closed")
    }
    // a move on the same card leaves it open
    let s = c.model.session
    #expect(s.confirmingCancel)
    _ = c.handle(try key(36, "\r"))
    _ = c.handle(tab)
    _ = c.handle(try key(124, ""))
    #expect(c.model.disclosureOpen, "a move keeps the card's More open")
  }

  /// A key that moves another value of the same part, the depth on the width's card or the height of elliptical lower
  /// corners, keeps its More open (decision 253.50); the next part still opens closed.
  @Test @MainActor func switchingTheTargetKeepsMoreOpenAndANewPartClosesIt() throws {
    let c = controller(screenCornerSession(outline: roundedOutline, locks: 0))
    let tab = try key(FitWindowController.tabKeyCode, "\t")
    _ = c.handle(tab)
    _ = c.handle(try key(125, ""))
    #expect(c.model.session.target == .depth && c.model.disclosureOpen, "↓ on the width keeps More open")
    _ = c.handle(try key(0, "a"))
    _ = c.handle(try key(14, "e"))
    #expect(c.model.session.stage == .corners && !c.model.session.fit.circular)
    _ = c.handle(tab)
    for (press, target) in [(try key(123, ""), Target.cornerX), (try key(125, ""), .cornerY)] {
      _ = c.handle(press)
      #expect(c.model.session.target == target && c.model.disclosureOpen, "\(target) keeps More open")
    }
    _ = c.handle(try key(0, "a"))
    #expect(c.model.session.stage == .shoulders && !c.model.disclosureOpen, "a new part opens closed")
  }

  /// More lists its keys under the card's own, and Details the path, Finder and its lines: each makes its card taller.
  @Test @MainActor func moreAndDetailsAddTheirRows() throws {
    let context = ReviewContext(display: "", seedPath: "~/seeds/x.json", previousName: "")
    for s in [render.staged(.box), screenCornerSession(outline: roundedOutline), render.staged(.review)] {
      let closed = try render.render(FitCard(session: s, review: context))
      let open = try render.render(FitCard(session: s, review: context, disclosureOpen: true))
      #expect(open.height > closed.height + 40, "\(s.stage): \(closed.height) and \(open.height) px")
    }
  }
}
