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
      for hint in s.hud.keys + s.hud.actions {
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
    let steps = [
      StageStep(number: 1, title: "Box", state: .done), StageStep(number: 2, title: "Corners", state: .current),
      StageStep(number: 3, title: "Shoulders", state: .upcoming),
    ]
    #expect(
      steps.map { $0.spoken(of: 3) } == [
        "Step 1 of 3, Box, done", "Step 2 of 3, Corners, current", "Step 3 of 3, Shoulders, not yet",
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
    #expect(enabled(commands) == ["Show Saved Seed in Finder", "Open in Notched Measure", "Close Card"])
    commands.set(showInFinder: {}, dismiss: {})
    #expect(enabled(commands) == ["Show Saved Seed in Finder", "Close Card"], "a hole's toast has no Measure")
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
      #expect(item.keyEquivalentModifierMask == [.command, .option], "\(item.title) takes ⌥⌘, never a bare key")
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
    for (name, s) in everyCard().prefix(12) where s.stage != .review {
      let normal = try render.render(HUDCard(hud: s.hud))
      let strong = try render.render(HUDCard(hud: s.hud).environment(\.ink, Ink(increased: true)))
      #expect(normal.height == strong.height && normal.width == strong.width, "\(name)")
    }
  }

  // MARK: no text cut off

  @Test @MainActor func theStepRowOfEveryCardFitsInsideTheCardsWidth() {
    let inner = HUDCard.width - 2 * NotchCard.padding
    for (name, s) in everyCard() where s.stage != .review {
      let width = NSHostingView(rootView: StageStrip(stages: s.hud.stages)).fittingSize.width
      #expect(width <= inner, "\(name): the step row needs \(width) pt of \(inner)")
    }
  }

  // MARK: stills

  /// The pictures of each setting, written only when `NOTCHFIT_SNAPSHOTS` names a folder: every card under Increase
  /// Contrast, and the HUD as it stands the moment an arrow is held, which Reduce Motion reaches without the fade.
  @Test @MainActor func stillsOfTheCardsUnderIncreasedContrastAndReducedMotion() throws {
    let strong = Ink(increased: true)
    let box = render.staged(.box).hud
    try snapshot(try render.render(HUDCard(hud: box).environment(\.ink, strong)), "notchfit-box-increase-contrast.png")
    try snapshot(
      try render.render(HUDCard(hud: render.staged(.corners).hud).environment(\.ink, strong)),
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
    try snapshot(try render.render(HUDCard(hud: box).opacity(0.4)), "notchfit-box-reduce-motion-arrow-held.png")
  }
}
