// What a card does for people who set Increase Contrast or Reduce Motion, and what VoiceOver says for a card's parts.
// Colours are the library's: Increase Contrast moves a value to a stronger one of the same palette, never to a new one.
import AppKit
import NotchFitCore
import Rigging
import SwiftUI

/// The card's text and lines in the colours a card draws them in: the library's, or its stronger ones under Increase
/// Contrast, which lifts secondary text to the primary text, the faint to the secondary, and every ring, rule and rim to
/// the primary text's full strength.
public struct Ink: Equatable, Sendable {
  public var increased = false

  public init(increased: Bool = false) { self.increased = increased }

  /// The card's secondary text and the lines drawn on the stage.
  public var secondary: Color { increased ? Palette.paper : Palette.secondary }
  /// The text of a control that cannot work now.
  public var faint: Color { increased ? Palette.secondary : Palette.faint }
  /// The card's ring, the rule between its rows, and the rim of a well or an unselected chip.
  public var rule: Color { increased ? Palette.paper : Palette.hairline }
  /// A keycap's rim on the card.
  public var keyRim: Color { increased ? Palette.paper : Palette.keyRim }
  /// A keycap's rim on the accent.
  public var keyRimOnAccent: Color { increased ? Palette.ink : Palette.keyRimOnAccent }
}

private struct InkKey: EnvironmentKey {
  static let defaultValue = Ink()
}

extension EnvironmentValues {
  public var ink: Ink {
    get { self[InkKey.self] }
    set { self[InkKey.self] = newValue }
  }
}

/// Lifts the card's ink when the system's Increase Contrast is on. It only lifts: a card drawn with `Ink(increased:
/// true)` set outside it stays lifted, which is how the tests and stills draw one.
public struct SystemInk: ViewModifier {
  @Environment(\.colorSchemeContrast) private var system
  @Environment(\.contrastSetting) private var setting
  public init() {}
  public func body(content: Content) -> some View {
    let contrast = setting ?? system
    return content.transformEnvironment(\.ink) { ink in
      if contrast == .increased { ink.increased = true }
    }
  }
}

/// The contrast to draw with instead of the system's, which SwiftUI lets nothing but the system set: the tests and the
/// stills set it.
private struct ContrastSettingKey: EnvironmentKey {
  static let defaultValue: ColorSchemeContrast? = nil
}

extension EnvironmentValues {
  var contrastSetting: ColorSchemeContrast? {
    get { self[ContrastSettingKey.self] }
    set { self[ContrastSettingKey.self] = newValue }
  }
}

/// Secondary text in the card's ink.
private struct SecondaryInk: ViewModifier {
  @Environment(\.ink) private var ink
  func body(content: Content) -> some View { content.foregroundStyle(ink.secondary) }
}

extension View {
  /// The card's secondary text colour, stronger under Increase Contrast.
  public func secondaryInk() -> some View { modifier(SecondaryInk()) }

  /// Lifts the ink of everything under it when the system's Increase Contrast is on (`SystemInk`).
  public func systemInk() -> some View { modifier(SystemInk()) }
}

/// How a card moves: the HUD gives way to the edge while an arrow is held, with a fade; under Reduce Motion it changes
/// at once.
enum CardMotion {
  static func dimming(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : RiggingNotched.Motion.fade }
}

/// What VoiceOver says for the keys on a card: each glyph by its name, as a person says it.
enum SpokenKey {
  private static let names: [String: String] = [
    "←": "Left arrow", "→": "Right arrow", "↑": "Up arrow", "↓": "Down arrow", "⇧": "Shift", "⏎": "Return",
    "⌫": "Delete", "esc": "Escape", "⇥": "Tab", "⌘": "Command", "⌥": "Option", "⌃": "Control",
  ]

  /// One key: a glyph's name, or the key itself ("B", "R").
  static func name(_ key: String) -> String { names[key] ?? key }

  /// The keys of a label of several, "← →": their names in order, joined with commas.
  static func label(_ keys: String) -> String {
    KeyCap.caps(keys).map(name).joined(separator: ", ")
  }

  /// A key hint as one spoken phrase: "narrow / widen, key Left arrow, Right arrow".
  static func hint(action: String, keys: String) -> String { "\(action), key \(label(keys))" }
}

extension StageStep {
  /// What VoiceOver says for a stage in the step row.
  func spoken(of count: Int) -> String {
    let standing =
      switch state {
      case .done: "done"
      case .current: "current"
      case .upcoming: "not yet"
      }
    return "Step \(number) of \(count), \(title), \(standing)"
  }
}
