import AppKit
import NotchFitCore
import Rigging
import SwiftUI
import Testing

@testable import NotchFit

/// What a card does under Increase Contrast and Reduce Motion, what VoiceOver says for its parts, and the keyboard path
/// to the buttons of a card that never takes the keyboard.
@Suite struct AccessibilityTests {
  private let render = RenderTests()

  // MARK: VoiceOver

  @Test func everyKeyOnEveryCardIsSpokenInWordsNotGlyphs() {
    let glyphs = Set("←→↑↓⇧⏎⌫⇥⌘⌥⌃")
    var seen = Set<String>()
    for (name, s) in everyCard() {
      for hint in cardHints(s) {
        let spoken = SpokenKey.label(hint.keys)
        seen.insert(hint.keys)
        #expect(
          !spoken.isEmpty && !spoken.contains(where: glyphs.contains), "\(name): \(hint.keys) is spoken as \(spoken)")
        #expect(!hint.action.isEmpty, "\(name): a key hint with no action")
      }
    }
    #expect(seen.isSuperset(of: ["← →", "↑ ↓", "⇧", "⏎", "⌫", "esc", "R", "B"]), "\(seen)")
  }

  @Test func aKeyHintIsOnePhraseNamingTheActionAndItsKeys() {
    #expect(SpokenKey.hint(action: "narrow / widen", keys: "← →") == "narrow / widen, key Left arrow, Right arrow")
    #expect(SpokenKey.hint(action: "lock", keys: "⏎") == "lock, key Return")
    #expect(SpokenKey.hint(action: "cancel", keys: "esc") == "cancel, key Escape")
    #expect(SpokenKey.hint(action: "blink", keys: "B") == "blink, key B")
  }

  @Test func aStageSaysItsPlaceAndItsStanding() {
    let notch = render.staged(.box).steps
    #expect(
      notch.map { $0.spoken(of: notch.count) } == [
        "Step 1 of 3, Notch, current", "Step 2 of 3, Screen corners, not yet", "Step 3 of 3, Save, not yet",
      ])
    let corners = screenCornerSession(outline: proLikeOutline).steps
    #expect(
      corners.map { $0.spoken(of: corners.count) } == [
        "Step 1 of 3, Notch, done", "Step 2 of 3, Screen corners, current", "Step 3 of 3, Save, not yet",
      ])
  }

  // MARK: keyboard path

  @MainActor private func enabled(_ commands: CardCommands) -> [String] {
    let menu = commands.menuItem().submenu!
    return menu.items.filter { commands.validateMenuItem($0) }.map(\.title)
  }

  @Test @MainActor func theCardMenuOffersExactlyTheButtonsOfTheCardThatIsUp() {
    let commands = CardCommands()
    #expect(enabled(commands) == [], "nothing is up")
    commands.set(showInFinder: {}, openMeasure: {}, dismiss: {})
    #expect(enabled(commands) == ["Show Saved File in Finder", "Open in Notched Measure", "Close Card"])
    commands.set(showInFinder: {}, dismiss: {})
    #expect(enabled(commands) == ["Show Saved File in Finder", "Close Card"], "a hole's toast has no Measure")
    commands.set(openDisplaySettings: {}, dismiss: {})
    #expect(enabled(commands) == ["Open Displays Settings", "Close Card"])
    commands.clear()
    #expect(enabled(commands) == [])
  }

  @Test @MainActor func aMenuItemRunsTheButtonsAction() {
    let commands = CardCommands()
    var ran: [String] = []
    commands.set(
      openDisplaySettings: { ran.append("settings") }, showInFinder: { ran.append("finder") },
      openMeasure: { ran.append("measure") }, dismiss: { ran.append("close") })
    for item in commands.menuItem().submenu!.items { _ = commands.perform(item.action!) }
    #expect(ran == ["settings", "finder", "measure", "close"])
  }

  @Test @MainActor func theMenuItemsKeysAreFreeOfTheFitsKeys() {
    for item in CardCommands().menuItem().submenu!.items {
      #expect(
        item.keyEquivalentModifierMask == [.control, .option, .command], "\(item.title) takes ⌃⌥⌘, never a bare key")
    }
  }

  // MARK: Reduce Motion

  @Test func theHUDGivingWayToTheEdgeFadesUnlessMotionIsReduced() {
    #expect(CardMotion.dimming(reduceMotion: false) != nil)
    #expect(CardMotion.dimming(reduceMotion: true) == nil)
  }

  // MARK: Increase Contrast

  private func rgba(_ colour: Color) -> [UInt8] {
    let ns = NSColor(colour).usingColorSpace(.sRGB)!
    return [ns.redComponent, ns.greenComponent, ns.blueComponent].map { UInt8(($0 * 255).rounded()) } + [255]
  }

  @Test func increasedContrastMovesEveryLineAndSecondaryTextToAStrongerLibraryColour() {
    let normal = Ink()
    let strong = Ink(increased: true)
    #expect(normal.secondary == Palette.secondary && strong.secondary == Palette.paper)
    #expect(normal.faint == Palette.faint && strong.faint == Palette.secondary)
    #expect(normal.rule == Palette.hairline && strong.rule == Palette.paper)
    #expect(normal.keyRim == Palette.keyRim && strong.keyRim == Palette.paper)
    #expect(normal.keyRimOnAccent == Palette.keyRimOnAccent && strong.keyRimOnAccent == Palette.ink)
  }

  /// The ring is one colour on all four sides: its middle pixel at the left edge, over the clear margin of 20 pt at 2x.
  @MainActor private func ringColour(_ ink: Ink) throws -> [UInt8] {
    let card = Color.clear.frame(height: 120).fitCard(width: 200).environment(\.ink, ink)
    let p = try Pixels(render.render(card))
    return p[40, p.height / 2]
  }

  @Test @MainActor func aCardsRingIsTheStrongColourUnderIncreasedContrastAndStaysOnePoint() throws {
    let strong = try ringColour(Ink(increased: true))
    #expect(strong == rgba(Palette.paper), "\(strong)")
    let p = try Pixels(
      render.render(Color.clear.frame(height: 120).fitCard(width: 200).environment(\.ink, Ink(increased: true))))
    #expect(p[42, p.height / 2] == [0, 0, 0, 255], "the ring is one point, black after it")
    let normal = try ringColour(Ink())
    #expect(normal != strong)
  }

  @Test @MainActor func aWellsAndAKeycapsRimFollowTheInk() throws {
    func rim<V: View>(_ view: V, at x: Int, _ y: Int) throws -> [UInt8] {
      let p = try Pixels(render.render(view))
      return p[x, y]
    }
    let strong = Ink(increased: true)
    let well = Color.black.frame(width: 60, height: 40).clipShape(RoundedRectangle(cornerRadius: 8)).wellRim()
    #expect(try rim(well.environment(\.ink, strong), at: 40 + 60, 40) == rgba(Palette.paper))
    #expect(try rim(well.environment(\.ink, Ink()), at: 40 + 60, 40) != rgba(Palette.paper))
    let key = KeyCap(keys: "B")
    #expect(try rim(key.environment(\.ink, strong), at: 40, 40 + 18) == rgba(Palette.paper))
    #expect(try rim(key.environment(\.ink, Ink()), at: 40, 40 + 18) != rgba(Palette.paper))
  }

  @Test @MainActor func everyCardStillFitsUnderIncreasedContrast() throws {
    // the ink changes colours only: a card is as tall with it as without
    for (name, s) in everyCard().prefix(16) {
      let card = FitCard(session: s, review: ReviewContext(display: "", seedPath: "", previousName: ""))
      let normal = try render.render(card)
      let strong = try render.render(card.environment(\.ink, Ink(increased: true)))
      #expect(normal.height == strong.height && normal.width == strong.width, "\(name)")
    }
  }

  // MARK: no text cut off

  @Test @MainActor func theStepRowOfEveryCardFitsInsideTheCardsWidth() {
    for (name, s) in everyCard() where !s.confirmingCancel {
      let inner = (s.kind == .notch ? StepCardView.width : HUDCard.width) - 2 * NotchCard.padding
      let width = NSHostingView(rootView: FitStepRow(steps: s.hud.stages)).fittingSize.width
      #expect(width <= inner, "\(name): the step row needs \(width) pt of \(inner)")
    }
  }

  // MARK: stills

  /// The pictures of each setting, written only when `NOTCHFIT_SNAPSHOTS` names a folder: every card under Increase
  /// Contrast, and the HUD as it stands the moment an arrow is held, which Reduce Motion reaches without the fade.
  @Test @MainActor func stillsOfTheCardsUnderIncreasedContrastAndReducedMotion() throws {
    let strong = Ink(increased: true)
    let box = try #require(render.staged(.box).stepCard)
    try snapshot(
      try render.render(StepCardView(card: box).environment(\.ink, strong)), "notchfit-box-increase-contrast.png")
    try snapshot(
      try render.render(StepCardView(card: try #require(render.staged(.corners).stepCard)).environment(\.ink, strong)),
      "notchfit-corners-increase-contrast.png")
    try snapshot(try render.render(QuitCard().environment(\.ink, strong)), "notchfit-quit-card-increase-contrast.png")
    for edge in [EdgeCase.noNotch, .scaled] {
      try snapshot(
        try render.render(EdgeCaseCard(edge: edge).environment(\.ink, strong)),
        "notchfit-edge-\(edge.tag.replacingOccurrences(of: " ", with: "-").lowercased())-increase-contrast.png")
    }
    let toast = SavedToast(model: "Mac17,2", width: 368, depth: 64)
    try snapshot(
      try render.render(ToastCard(toast: toast).environment(\.ink, strong)), "notchfit-toast-increase-contrast.png")
    // Reduce Motion: the card is at once what the fade ends in, the edge shown through it
    try snapshot(try render.render(StepCardView(card: box).opacity(0.4)), "notchfit-box-reduce-motion-arrow-held.png")
  }

  // MARK: the accessibility tree

  // SwiftUI builds no accessibility tree until an assistive client asks, so a test cannot read the labels of a view it
  // draws. These read the views' own text instead: each view that VoiceOver needs a name for must set one, and the
  // spoken text of its parts is tested above.

  private static let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

  /// The text of `type`'s declaration in the NotchFit sources: from its `struct` line to the next at the margin.
  private func declaration(of type: String) throws -> String {
    let folder = Self.root.appendingPathComponent("apps/NotchedApp/Sources/NotchFit")
    for file in ["Parts.swift", "FitViews.swift", "StepCards.swift", "Cards.swift"] {
      let text = try String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8)
      guard let start = text.range(of: "struct \(type): ") else { continue }
      let rest = text[start.lowerBound...]
      let end = rest.range(of: "\n}\n")?.upperBound ?? rest.endIndex
      return String(rest[..<end])
    }
    throw Failure("no struct \(type) in the NotchFit sources")
  }

  private struct Failure: Error {
    let text: String
    init(_ text: String) { self.text = text }
  }

  @Test func everyViewVoiceOverNeedsANameForSetsOne() throws {
    let named: [String: String] = [
      "KeyCap": "SpokenKey", "FitStepRow": "spoken(of:", "ChoiceChip": "chip.title", "HintRow": "SpokenKey.hint",
      "FlowKeys": "SpokenKey.hint", "KeyButton": "SpokenKey.label", "ToastCard": "toast.title",
      "EdgeCaseCard": "edge.title", "StepCardView": "card.label", "SaveCardView": "card.title",
      "Disclosure": "title",
    ]
    for (type, needle) in named {
      let text = try declaration(of: type)
      let label = text.range(of: ".accessibilityLabel(").map { String(text[$0.lowerBound...]) } ?? ""
      #expect(label.contains(needle), "\(type) sets no accessibility label from \(needle)")
    }
    let toast = try declaration(of: "ToastCard")
    #expect(toast.contains("cardClose(") && toast.contains("Self.closeLabel"), "the toast's close button has no label")
    #expect(try declaration(of: "CardCloseButton").contains(".accessibilityLabel(label)"), "the shared x has no label")
    #expect(try declaration(of: "EdgeCaseCard").contains("accessibilityLabel(button.title)"), "an edge card's button")
  }

  // MARK: the system's settings, end to end

  @Test @MainActor func aCardUnderTheSystemsIncreaseContrastDrawsTheStrongRing() throws {
    let card = Color.clear.frame(height: 120).fitCard(width: 200)
    let normal = try Pixels(render.render(card))
    let system = try Pixels(render.render(card.environment(\.contrastSetting, .increased)))
    #expect(normal[40, normal.height / 2] != rgba(Palette.paper))
    #expect(system[40, system.height / 2] == rgba(Palette.paper))
  }

  @Test @MainActor func theToastsRingAndCloseButtonFollowIncreaseContrast() throws {
    let toast = ToastCard(toast: SavedToast(model: "Mac17,2", width: 368, depth: 64))
    let normalImage = try render.render(toast)
    let strongImage = try render.render(toast.environment(\.contrastSetting, .increased))
    let normal = try Pixels(normalImage)
    let strong = try Pixels(strongImage)
    #expect(strong[40, strong.height / 2] == rgba(Palette.paper), "the ring")
    #expect(normal[40, normal.height / 2] != rgba(Palette.paper))
    // the close button's glyph, in the card's top right corner clear of the ring and the rounded corner: brighter
    // under Increase Contrast, so only that picture has full-strength text pixels there
    func glyphPixels(_ p: Pixels) -> Int {
      let paper = rgba(Palette.paper)
      var n = 0
      for y in (40 + 24)..<(40 + 60) {
        for x in (p.width - 40 - 60)..<(p.width - 40 - 24) where p.holds(paper, x, y) { n += 1 }
      }
      return n
    }
    #expect(glyphPixels(strong) > 0 && glyphPixels(normal) == 0, "the close button's glyph")
  }

  // MARK: the Card menu

  @Test @MainActor func aClosingCardLeavesTheCommandsOfACardShownAfterIt() {
    let commands = CardCommands()
    let toast = commands.set(showInFinder: {}, dismiss: {})
    let edge = commands.set(openDisplaySettings: {}, dismiss: {})
    commands.clear(token: toast)
    #expect(
      enabled(commands) == ["Open Displays Settings", "Close Card"], "the toast's timer must not wipe the edge card's")
    commands.clear(token: edge)
    #expect(enabled(commands) == [])
  }

  @Test @MainActor func noItemKeyIsASystemShortcut() {
    // shortcuts macOS binds, as ⌥⌘ or ⌃⌥⌘ with a letter: the Dock (D), hide others (H), minimise all (M),
    // close all (W), Spotlight window (Space), and Mission Control and screenshots use no letter
    let system: Set<String> = ["h", "q", "space"]
    for item in CardCommands().menuItem().submenu!.items {
      #expect(!system.contains(item.keyEquivalent), "\(item.title)")
      #expect(item.keyEquivalentModifierMask.contains(.control), "\(item.title) keeps clear of ⌥⌘D, the Dock's")
    }
  }
}

/// Every key a session's card names: a step card's hints, More and buttons; Save's buttons and its Finder; else the
/// HUD's keys and buttons.
func cardHints(_ s: FitSession) -> [KeyHint] {
  if let card = s.stepCard { return card.hints + card.more + card.actions }
  if let save = s.saveCard { return save.actions + [SaveCardView.finder] }
  return s.hud.keys + s.hud.actions
}
