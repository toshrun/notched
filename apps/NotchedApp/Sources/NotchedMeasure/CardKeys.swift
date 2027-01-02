// The keys of the Measure window's cards: a button drawn with the fit's parts and pressed by a click or by its key, and
// the key that presses a button without a keycap of its own. Shared by every card of the window.
import NotchFit
import SwiftUI

/// A button of a card with its keycap, pressed by a click or by its key: Return for the filled one, its letter or
/// Backspace for another, while it works and keys are live.
struct CardKeyButton<Action: Equatable>: View {
  let button: CardButton<Action>
  /// Whether keys press buttons now: not while a field takes typing.
  let keysLive: Bool
  /// What the pointer resting on it shows; none when nil.
  var help: String? = nil
  let press: (Action) -> Void

  var body: some View {
    let live = keysLive && button.works
    let keycap = live ? button.keycap : nil
    let drawn = Button {
      press(button.action)
    } label: {
      Text(button.title)
    }
    .buttonStyle(CardButtonStyle(primary: button.primary, dimmed: !button.works, keys: keycap))
    .disabled(!button.works)
    .fixedSize()
    .help(help ?? "")
    .accessibilityLabel(button.title)
    .cardPart(.button(button.title))
    .background { if live, let key = button.key { KeyPress(key: key) { press(button.action) } } }
    if live && button.primary {
      drawn.keyboardShortcut(.defaultAction).windowPart(.primaryButton)
    } else if button.primary && button.works {
      drawn.windowPart(.primaryButton)
    } else {
      drawn
    }
  }
}

/// A key that presses a button without a keycap of its own: a letter, Backspace for ⌫, Tab for ⇥, or an arrow, ↑ or
/// ↓, with `modifiers`. It is drawn as nothing and only holds the shortcut.
struct KeyPress: View {
  let key: String
  var modifiers: EventModifiers = []
  let action: () -> Void

  /// The key `key` names.
  static func equivalent(_ key: String) -> KeyEquivalent {
    switch key {
    case "⌫": .delete
    case "⇥": .tab
    case "↑": .upArrow
    case "↓": .downArrow
    default: KeyEquivalent(Character(key.lowercased()))
    }
  }

  var body: some View {
    Button("", action: action)
      .keyboardShortcut(Self.equivalent(key), modifiers: modifiers)
      .frame(width: 0, height: 0).opacity(0).allowsHitTesting(false).accessibilityHidden(true)
  }
}
