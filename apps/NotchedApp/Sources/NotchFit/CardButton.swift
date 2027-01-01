// A button of a card that is not a step of the fit, and the key that presses it, as the page's key table gives them
// (docs/design/screens/README.md, "Buttons and keys"). Each such card states its buttons once, as a list of these: its
// view draws them and its keyboard reads them, so a keycap never names a key that does something else.
import Foundation

public struct CardButton<Action: Equatable>: Equatable {
  /// The keycap of the filled button: Return's.
  public static var returnKey: String { "⏎" }

  public var title: String
  /// The key that presses it, a letter or a digit, or "esc"; nil for none. The filled button is Return's as well.
  public var key: String?
  /// The filled button: Return's, and it shows the Return keycap in place of its own key.
  public var primary: Bool
  /// Whether it works now: one that does not is dimmed, shows no keycap, and no key presses it.
  public var works: Bool
  public var action: Action

  public init(_ title: String, key: String?, primary: Bool = false, works: Bool = true, action: Action) {
    self.title = title
    self.key = key
    self.primary = primary
    self.works = works
    self.action = action
  }

  /// The keycap it shows: Return's on the filled button, its own key's on any other, none while it cannot work.
  public var keycap: String? { works ? (primary ? Self.returnKey : key) : nil }

  /// What a press of Return (`isReturn`), or of the key typed as `characters`, does on a card with `buttons`: Return
  /// presses the filled button, a letter or digit the button it is the key of, in either case. Nil for any other key,
  /// and for a button that cannot work now.
  public static func action(of buttons: [Self], isReturn: Bool, characters: String?) -> Action? {
    let pressed = buttons.first { button in
      guard button.works else { return false }
      if isReturn { return button.primary }
      guard let key = button.key, key != "esc", let typed = characters, !typed.isEmpty else { return false }
      return key.lowercased() == typed.lowercased()
    }
    return pressed?.action
  }
}

extension CardButton: Sendable where Action: Sendable {}
