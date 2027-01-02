// Every part a card is drawn from, each drawn here once, at the sizes docs/design/screens/README.md ("Parts") and its
// drawings give: the card, its button, keycap, chip, icon, icon tile, close button and Details or More, with the
// palette and the text roles they take. A screen takes these parts; it never draws its own capsule, button style or
// keycap (`PartsTests.eachPartIsDrawnOnce`).
import NotchFitCore
import NotchedCore
import Rigging
import SwiftUI

/// The HUD's names for the Rigging library's colours (RiggingNotched.Dark).
public enum Palette {
  private typealias D = RiggingNotched.Dark
  /// The primary button, selection, and the current step.
  public static let accent = D.hudBtnAccent
  /// Everything a person fits by eye: the dots, the target marks, the screen corner lines and their arrows, the lines of
  /// a step card's preview, and the notch as a part of the fit, beside its word. Not in the library.
  public static let fitLine = NotchedColour.fitLine
  /// A hand fit's chip: the fit line's yellow at 15%. Not in the library.
  public static let handFitTint = NotchedColour.fitLineTint
  public static let fitLineCG = RiggingCG.cg(NotchedColour.fitLine)
  /// The notch's lower corners, as a part of the fit, beside their word: the library's cyan.
  public static let lowerCorners = D.hudStateRunning
  /// The notch's shoulders, as a part of the fit, beside their word: the library's pink.
  public static let shoulders = D.hudStateDecision
  /// Ink on the accent.
  public static let ink = D.hudBtnAccentInk
  /// A card at the notch: pure black.
  public static let surface = D.hudFill
  /// Text on the HUD.
  public static let paper = D.hudText
  /// The card's ring, the rule between its rows, and the rim of a preview's well and of an unselected chip.
  public static let hairline = D.hudEdge
  public static let secondary = D.hudTextSecondary
  /// The text of a control that cannot work now, dimmed beside the reason it gives.
  public static let faint = D.hudFaint
  /// The fill of a button that cannot work now.
  public static let disabledFill = D.disabledFill
  /// A tag's text on its fill.
  public static let tagText = D.hudTagAccentText
  public static let noticeFill = D.hudTagAccent
  /// A secondary control's fill: button, close dot.
  public static let control = D.hudFillButton
  /// A keycap's fill.
  public static let key = D.hudKey
  /// A keycap's rim.
  public static let keyRim = D.lineKeycap
  /// A keycap's fill on the accent, inside a primary button; its glyph is `ink`.
  public static let keyOnAccent = D.hudKeyOnAccent
  /// A keycap's rim on the accent: not in the library.
  public static let keyRimOnAccent = NotchedColour.lineKeycapOnAccent
  /// An unselected chip and an upcoming stage dot.
  public static let chip = D.hudTag
  /// The selected one of a row of chips that each carry a state word.
  public static let selected = D.hudFillSelected
  /// A finished stage dot, beside its tick.
  public static let passed = D.hudStatePassed
  /// A done chip's fill and its word and tick: the library's passed tint and the ink it pairs with it.
  public static let passedTint = D.hudTintPassed
  public static let onPassedTint = D.hudOnTintPassed
  /// A failed chip's fill and its word and cross: the library's failed tint and the ink it pairs with it.
  public static let failedTint = D.hudTintFailed
  public static let onFailedTint = D.hudOnTintFailed
  public static let centreLine = D.hudAccentText
  /// A screen preview: a screen is black.
  public static let stage = D.stageNotch
  /// The housing's silhouette in a preview, the glass in a screen corner's preview, and the patch under the corner on
  /// the panel: the fit's slack grey, which the library lacks.
  public static let slack = NotchedColour.slack
  public static let slackCG = RiggingCG.cg(NotchedColour.slack)
  /// A toast's glass.
  public static let glass = D.glassPanel
  public static let glassEdge = D.glassEdge
  /// The display's chip, as the Measure step draws it: the lower corners' cyan at 15%, under that cyan. Not in the
  /// library. Proposed for the library.
  public static let displayTint = D.hudStateRunning.opacity(0.15)
  /// The glass's chip: the shoulders' pink at 15%, under that pink. Not in the library. Proposed for the library.
  public static let glassTint = D.hudStateDecision.opacity(0.15)
  /// The icon tiles of Measure's Details rows, each its part's colour at 17% under the mark in that colour, as
  /// measure-details.svg draws them: the display cyan, the outline the fit line's yellow, the glass pink, the observer
  /// violet. Not in the library. Proposed for the library.
  public static let displayTile = D.hudStateRunning.opacity(0.17)
  public static let outlineTile = NotchedColour.fitLine.opacity(0.17)
  public static let glassTile = D.hudStateDecision.opacity(0.17)
  public static let observerTile = D.hudBtnAccent.opacity(0.17)
}

// MARK: text

/// Every text a part draws, with its size, weight, ink, and what it lies on, bottom first, over the card's black: so a
/// test reads each role's size and contrast from one list.
public enum PartText: Hashable, Sendable {
  /// A letter on a keycap on the card.
  case keycap
  /// A letter on a keycap inside the primary button.
  case keycapOnAccent
  /// A plain button's name.
  case button
  /// The primary button's name, on the accent.
  case primaryButton
  /// The name of a button that cannot work now.
  case dimmedButton
  /// A chip's words.
  case chip(ChipTint)
  /// The word of Details or More.
  case disclosure
  /// A step's number in the step row: the current step's, or one still to come.
  case stepNumber(current: Bool)
  /// A step's name in the step row: the current step's, or another's.
  case stepTitle(current: Bool)
  /// What the keys move, such as "Notch width", in its part's colour beside its dot.
  case partLabel(PartColour)
  /// The value the keys set, such as "370px", read at a glance.
  case value
  /// What a key does, beside its keycap.
  case hint
  /// A card's title, such as "Review".
  case title
  /// A value's name in a list of values, beside its dot.
  case rowLabel
  /// A value in a list of values.
  case rowValue
  /// A line that says what a press does, or what Details holds.
  case note
  /// A file's path, in Details.
  case path

  /// Every role, each chip tint and part colour once.
  public static var all: [PartText] {
    [
      .keycap, .keycapOnAccent, .button, .primaryButton, .dimmedButton, .disclosure, .stepNumber(current: true),
      .stepNumber(current: false), .stepTitle(current: true), .stepTitle(current: false), .value, .hint, .title,
      .rowLabel, .rowValue, .note, .path,
    ] + ChipTint.allCases.map(Self.chip) + PartColour.allCases.map(Self.partLabel)
  }

  public var size: Double {
    switch self {
    case .keycap, .keycapOnAccent: Size.caption
    case .button, .primaryButton, .dimmedButton, .stepTitle, .hint, .rowValue: Size.body
    case .chip, .disclosure, .stepNumber, .partLabel, .rowLabel, .note, .path: Size.secondary
    case .value: Size.value
    case .title: Size.heading
    }
  }

  public var weight: Font.Weight {
    switch self {
    case .disclosure, .partLabel, .hint, .rowLabel, .note, .path, .stepTitle(current: false): .regular
    case .value, .title: .bold
    default: .semibold
    }
  }

  public var design: Font.Design { self == .path ? .monospaced : .default }

  /// The text's colour in the card's `ink`.
  public func colour(_ ink: Ink) -> Color {
    switch self {
    case .keycap, .button, .value, .hint, .title, .rowValue, .stepNumber(current: true), .stepTitle(current: true):
      Palette.paper
    case .keycapOnAccent, .primaryButton: Palette.ink
    case .dimmedButton: ink.faint
    case .chip(let tint): tint.ink(ink)
    case .partLabel(let part): part.colour
    case .disclosure, .stepNumber, .stepTitle, .rowLabel, .note, .path: ink.secondary
    }
  }

  /// What the text lies on, bottom first, over the card's black.
  public var backgrounds: [Color] {
    switch self {
    case .keycap: [Palette.key]
    case .keycapOnAccent: [Palette.accent, Palette.keyOnAccent]
    case .button: [Palette.control]
    case .primaryButton: [Palette.accent]
    case .dimmedButton: [Palette.disabledFill]
    case .chip(let tint): [tint.fill]
    default: []
    }
  }
}

private struct PartTextStyle: ViewModifier {
  let role: PartText
  @Environment(\.ink) private var ink
  func body(content: Content) -> some View {
    content.font(.system(size: role.size, weight: role.weight, design: role.design)).foregroundStyle(role.colour(ink))
  }
}

extension PartColour {
  /// The part's colour, beside its word (R7): the notch the fit line's yellow, the lower corners cyan, the shoulders
  /// pink, the screen corners the accent.
  public var colour: Color {
    switch self {
    case .notch: Palette.fitLine
    case .lowerCorners: Palette.lowerCorners
    case .shoulders: Palette.shoulders
    case .screenCorners: Palette.accent
    }
  }
}

extension View {
  /// This text in `role`'s size, weight and colour.
  public func partText(_ role: PartText) -> some View { modifier(PartTextStyle(role: role)) }
}

// MARK: card

/// A card attached to the notch, `width` points wide: `#000000` with an even one-point ring and no shadow. It pads its
/// content by `NotchCard.padding` and rounds from the notch's radius (`notchRadius`) plus that padding, so the two
/// cannot differ.
struct CardBackground: ViewModifier {
  let width: Double
  @Environment(\.notchRadius) private var notchRadius
  @Environment(\.ink) private var ink

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: NotchCard.radius(notch: notchRadius), style: .continuous)
    content
      .padding(NotchCard.padding)
      .frame(width: width, alignment: .leading)
      .background(shape.fill(Palette.surface))
      .overlay(shape.strokeBorder(ink.rule, lineWidth: 1))
      .environment(\.colorScheme, .dark)
  }
}

/// A card away from the notch, `width` points wide: glass, never black, padded as a card at the notch is. Its backdrop
/// blur is macOS's material, standing for the library glass's blur, which SwiftUI cannot draw from values; the
/// library's glass and its edge lie over it. It is the one material the apps draw, named in docs/design/rules.md.
struct GlassBackground: ViewModifier {
  let width: Double
  @Environment(\.ink) private var ink
  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: RiggingNotched.Radius.window, style: .continuous)
    content
      .padding(NotchCard.padding)
      .frame(width: width, alignment: .leading)
      .background(shape.fill(.ultraThinMaterial).overlay(shape.fill(Palette.glass)))
      .overlay(shape.strokeBorder(ink.increased ? Palette.paper : Palette.glassEdge, lineWidth: 1))
      .environment(\.colorScheme, .dark)
  }
}

extension View {
  /// A card attached to the notch, `width` points wide (`CardBackground`).
  public func fitCard(width: Double) -> some View { modifier(CardBackground(width: width)).modifier(SystemInk()) }
  func glassCard(width: Double) -> some View { modifier(GlassBackground(width: width)).modifier(SystemInk()) }
}

// MARK: icons

/// A mark an icon or a keycap draws: lines 1.5 pt thick with round ends, in a box of `box` points, taken from the
/// drawings in docs/design/screens/. The same meaning has the same mark: a tick for done, a cross for failed.
public enum Mark: CaseIterable, Sendable {
  /// Done.
  case tick
  /// Optional.
  case ring
  /// Failed.
  case cross
  /// Details or More, closed.
  case chevron
  /// Details or More, open.
  case chevronOpen
  /// The close button's x.
  case x
  /// The keys a keycap draws as marks.
  case left, right, up, down, returnKey, backspace, shift, tab
  /// The icons of Measure's Details rows, on their tiles: the display, the outline, the glass, the observer.
  case display, outline, glass, eye

  /// The side of the square the mark is drawn in, points: 16 for a tile's icon, 10 for the x, 12 for every other.
  public var box: Double {
    switch self {
    case .x: 10
    case .display, .outline, .glass, .eye: 16
    default: 12
    }
  }

  /// The mark of the key `key` names, or nil for a key a keycap writes as a letter or a word.
  init?(key: String) {
    switch key {
    case "←": self = .left
    case "→": self = .right
    case "↑": self = .up
    case "↓": self = .down
    case "⏎": self = .returnKey
    case "⌫": self = .backspace
    case "⇧": self = .shift
    case "⇥": self = .tab
    default: return nil
    }
  }

  /// The mark as SVG path data in its box: from notchfit-box.svg, notchfit-detail.svg, review.svg, home.svg,
  /// display-row-states.svg and measure-details.svg; shift and tab, which no drawing shows, drawn in the same style.
  /// The ring is a circle.
  var pathData: String {
    switch self {
    case .tick: "M2 6.2L4.6 8.8L10 3.2"
    case .ring: ""
    case .cross: "M2.8 2.8L9.2 9.2M9.2 2.8L2.8 9.2"
    case .chevron: "M4.5 2.5L8 6L4.5 9.5"
    case .chevronOpen: "M2.5 4.5L6 8L9.5 4.5"
    case .x: "M2 2L8 8M8 2L2 8"
    case .left: "M10 6L2 6L5.5 2.5M2 6L5.5 9.5"
    case .right: "M2 6L10 6L6.5 2.5M10 6L6.5 9.5"
    case .up: "M6 10L6 2L2.5 5.5M6 2L9.5 5.5"
    case .down: "M6 2L6 10L2.5 6.5M6 10L9.5 6.5"
    case .returnKey: "M10 2L10 5.5C10 6.6 9.1 7.5 8 7.5L2 7.5L4.5 5M2 7.5L4.5 10"
    case .backspace:
      "M10 2.5L4.5 2.5L1 6L4.5 9.5L10 9.5C10.55 9.5 11 9.05 11 8.5L11 3.5C11 2.95 10.55 2.5 10 2.5ZM9 4.5L6 7.5M6 4.5L9 7.5"
    case .shift: "M6 1.5L10.5 6.5L8 6.5L8 10.5L4 10.5L4 6.5L1.5 6.5Z"
    case .tab: "M1.5 6L9 6M6 3L9 6L6 9M10.5 2.5L10.5 9.5"
    case .display:
      "M5.5 13.5L10.5 13.5M4 2.5L12 2.5C12.8 2.5 13.5 3.2 13.5 4L13.5 8.5C13.5 9.3 12.8 10 12 10L4 10C3.2 10 2.5 9.3 2.5 8.5L2.5 4C2.5 3.2 3.2 2.5 4 2.5Z"
    case .outline: "M2 5L5 5L5 8.5C5 10.4 6.3 11.8 8 11.8C9.7 11.8 11 10.4 11 8.5L11 5L14 5"
    case .glass: "M8 2.5C8.4 5.5 10.5 7.6 13.5 8C10.5 8.4 8.4 10.5 8 13.5C7.6 10.5 5.5 8.4 2.5 8C5.5 7.6 7.6 5.5 8 2.5Z"
    case .eye:
      "M8 7.3L8 8.7M2 8C3.5 5.3 5.6 3.8 8 3.8C10.4 3.8 12.5 5.3 14 8C12.5 10.7 10.4 12.2 8 12.2C5.6 12.2 3.5 10.7 2 8Z"
    }
  }

  /// The mark's path, its box scaled to `rect`.
  func path(in rect: CGRect) -> Path {
    let k = rect.width / box
    guard self != .ring else {
      // a circle whose 1.5 pt line lies inside the box, as the drawings' clipped 3 pt stroke does
      let inset = Icon.line / 2 * k
      return Path(ellipseIn: rect.insetBy(dx: inset, dy: inset))
    }
    return Self.path(pathData, scale: k, in: rect)
  }

  /// SVG path data as the drawings write it, absolute M, L, C and Z only, `scale` points a unit from `rect`'s origin.
  static func path(_ pathData: String, scale k: Double, in rect: CGRect) -> Path {
    var path = Path()
    var numbers: [Double] = []
    var command: Character = "M"
    func point(_ i: Int) -> CGPoint { CGPoint(x: rect.minX + numbers[i] * k, y: rect.minY + numbers[i + 1] * k) }
    func flush() {
      switch command {
      case "M" where numbers.count >= 2:
        path.move(to: point(0))
        for i in stride(from: 2, to: numbers.count - 1, by: 2) { path.addLine(to: point(i)) }
      case "L":
        for i in stride(from: 0, to: numbers.count - 1, by: 2) { path.addLine(to: point(i)) }
      case "C":
        for i in stride(from: 0, to: numbers.count - 5, by: 6) {
          path.addCurve(to: point(i + 4), control1: point(i), control2: point(i + 2))
        }
      case "Z": path.closeSubpath()
      default: break
      }
      numbers = []
    }
    var token = ""
    for c in pathData + " " {
      if c.isNumber || c == "." || (c == "-" && token.isEmpty) {
        token.append(c)
        continue
      }
      if let n = Double(token) { numbers.append(n) }
      token = ""
      if c.isLetter {
        flush()
        command = c
        if c == "Z" {
          flush()
          command = " "
        }
      }
    }
    flush()
    return path
  }
}

private struct MarkShape: Shape {
  let mark: Mark
  func path(in rect: CGRect) -> Path { mark.path(in: rect) }
}

/// An icon: a mark in its box, lines 1.5 pt thick with round ends. `colour` nil draws it in the card's secondary ink.
public struct Icon: View {
  /// The width of an icon's lines, points.
  public nonisolated static let line = 1.5
  let mark: Mark
  let colour: Color?
  @Environment(\.ink) private var ink
  public init(_ mark: Mark, colour: Color? = nil) {
    self.mark = mark
    self.colour = colour
  }
  public var body: some View {
    MarkShape(mark: mark)
      .stroke(colour ?? ink.secondary, style: StrokeStyle(lineWidth: Self.line, lineCap: .round, lineJoin: .round))
      .frame(width: mark.box, height: mark.box)
      .accessibilityHidden(true)
  }
}

/// An icon on a tile 28 by 28 pt, corner 8: the mark in `colour` on `fill`.
public struct IconTile: View {
  public static let side = 28.0
  let mark: Mark
  let colour: Color
  let fill: Color
  public init(_ mark: Mark, colour: Color, fill: Color) {
    self.mark = mark
    self.colour = colour
    self.fill = fill
  }
  public var body: some View {
    Icon(mark, colour: colour).frame(width: Self.side, height: Self.side)
      .background(RoundedRectangle(cornerRadius: RiggingNotched.Radius.row, style: .continuous).fill(fill))
  }
}

// MARK: keycap

/// Whether what is drawn sits on the accent: a primary button's label says so (`CardButtonStyle`).
private struct OnAccentKey: EnvironmentKey {
  static let defaultValue = false
}

extension EnvironmentValues {
  var onAccent: Bool {
    get { self[OnAccentKey.self] }
    set { self[OnAccentKey.self] = newValue }
  }
}

/// What a keycap shows: the key's drawn mark, never a font's own arrow, or its letter, in the UI font.
struct KeyGlyph: View {
  let key: String
  @Environment(\.onAccent) private var onAccent
  var body: some View {
    let ink = onAccent ? Palette.ink : Palette.paper
    if let mark = Mark(key: key) {
      Icon(mark, colour: ink)
    } else {
      Text(key).partText(onAccent ? .keycapOnAccent : .keycap)
    }
  }
}

/// A key: the library's key fill with an even one-point rim, drawn inside its edge, 24 by 20 pt whatever its key; only a
/// word ("esc") is wider. On the accent, inside a primary button, the fill, rim and glyph are the accent's (R4), so the
/// glyph reads against the violet. A label of several keys, glyphs between spaces such as "← →", is one keycap per key,
/// two to a row, `NotchedSpace.keycapGap` apart across and down, and read as the one label. The four arrows are a block
/// of two by two, so their action keeps the width of its column.
public struct KeyCap: View {
  let keys: String
  /// A keycap's width, for a key of one glyph or letter.
  public static let width = 24.0
  /// A keycap's height, every key's.
  public static let height = 20.0
  /// The room either side of a word.
  static let wordPadding = 6.0
  @Environment(\.onAccent) private var onAccent
  @Environment(\.ink) private var ink

  /// The keys of `label`, one per keycap: its glyphs between spaces. "esc" is one key.
  nonisolated static func caps(_ label: String) -> [String] { label.split(separator: " ").map(String.init) }

  /// The keys of `label` in rows of at most two, in order: "← → ↑ ↓" is "← →" over "↑ ↓".
  nonisolated static func rows(_ label: String) -> [[String]] {
    let keys = caps(label)
    return stride(from: 0, to: keys.count, by: 2).map { Array(keys[$0..<min($0 + 2, keys.count)]) }
  }

  public init(keys: String) { self.keys = keys }

  public var body: some View {
    if Self.caps(keys).count > 1 {
      VStack(alignment: .leading, spacing: NotchedSpace.keycapGap) {
        ForEach(Array(Self.rows(keys).enumerated()), id: \.offset) { _, row in
          HStack(spacing: NotchedSpace.keycapGap) {
            ForEach(Array(row.enumerated()), id: \.offset) { _, key in cap(key) }
          }
        }
      }
      .accessibilityElement(children: .ignore).accessibilityLabel(SpokenKey.label(keys))
    } else {
      cap(keys).accessibilityElement(children: .ignore).accessibilityLabel(SpokenKey.name(keys))
    }
  }

  /// `key` on its keycap: 24 wide for one glyph or letter, as wide as its padded name for a word such as esc.
  @ViewBuilder private func cap(_ key: String) -> some View {
    if key.count == 1 {
      drawn(KeyGlyph(key: key).frame(width: Self.width, height: Self.height))
    } else {
      drawn(
        KeyGlyph(key: key).padding(.horizontal, Self.wordPadding)
          .frame(minWidth: Self.width, minHeight: Self.height, maxHeight: Self.height))
    }
  }

  private static let shape = RoundedRectangle(cornerRadius: RiggingNotched.Radius.code, style: .continuous)

  /// `content` on the key's fill, with its rim.
  private func drawn(_ content: some View) -> some View {
    content.background(Self.shape.fill(onAccent ? Palette.keyOnAccent : Palette.key))
      .overlay(Self.shape.strokeBorder(onAccent ? ink.keyRimOnAccent : ink.keyRim, lineWidth: 1))
  }
}

// MARK: buttons

/// The close button every card shares: an x in a 24 pt circle.
public struct CardCloseButton: View {
  public static let side = 24.0
  /// The space a title beside it leaves clear of it.
  public static let clearance = 12.0
  let label: String
  let help: String
  let hint: String
  let action: () -> Void
  public init(label: String, help: String, hint: String = "", action: @escaping () -> Void) {
    self.label = label
    self.help = help
    self.hint = hint
    self.action = action
  }
  public var body: some View {
    Button(action: action) {
      Icon(.x).frame(width: Self.side, height: Self.side).background(Circle().fill(Palette.control))
    }
    .buttonStyle(.plain).accessibilityLabel(label).accessibilityHint(hint).help(help).cardPart(.close)
    .buttonFrame()
    // the button lies outside the card's own ink, so it takes the system's here
    .modifier(SystemInk())
  }
}

/// A card's button: a capsule 32 pt high, 14 pt from its edge to the word and 8 pt to the keycap of `keys` after it;
/// violet with ink text when primary, and its keycap on the accent; `dimmed`, faint on the disabled fill, for one that
/// cannot work now.
public struct CardButtonStyle: ButtonStyle {
  /// Every card button's height.
  public static let height = 32.0
  /// From the capsule's edge to the word.
  public static let wordSide = 14.0
  /// From the capsule's edge to the keycap.
  public static let keySide = 8.0
  /// Between the word and its keycap.
  static let gap = Double(RiggingNotched.Space.s2)
  var primary = false
  var dimmed = false
  var keys: String? = nil
  public init(primary: Bool = false, dimmed: Bool = false, keys: String? = nil) {
    self.primary = primary
    self.dimmed = dimmed
    self.keys = keys
  }
  public func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: Self.gap) {
      configuration.label
      if let keys { KeyCap(keys: keys) }
    }
    .partText(dimmed ? .dimmedButton : primary ? .primaryButton : .button)
    .environment(\.onAccent, primary && !dimmed)
    .padding(.leading, Self.wordSide).padding(.trailing, keys == nil ? Self.wordSide : Self.keySide)
    .frame(height: Self.height)
    .background(
      Capsule(style: .continuous).fill(dimmed ? Palette.disabledFill : primary ? Palette.accent : Palette.control)
    )
    .opacity(configuration.isPressed ? 0.7 : 1)
  }
}

/// Details or More: a chevron and the word, closed at first; the chevron points down while it is open. `hint` is what
/// VoiceOver says presses it: Tab on a fit card, none where no key does.
public struct Disclosure: View {
  let title: String
  let isOpen: Bool
  let hint: String
  let action: () -> Void
  /// From the chevron to the word.
  static let gap = 6.0
  public init(title: String, isOpen: Bool, hint: String = "Key Tab", action: @escaping () -> Void = {}) {
    self.title = title
    self.isOpen = isOpen
    self.hint = hint
    self.action = action
  }
  public var body: some View {
    Button(action: action) {
      HStack(spacing: Self.gap) {
        Icon(isOpen ? .chevronOpen : .chevron)
        Text(title).partText(.disclosure)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title).accessibilityValue(isOpen ? "expanded" : "collapsed").accessibilityHint(hint)
    .buttonFrame()
  }
}

// MARK: chips

/// The one-point band just inside a capsule's edge, to fill with the even-odd rule. A capsule's rim is filled, not
/// stroked: AppKit's drawing of a stroked capsule adds a short bar at each end.
struct CapsuleRim: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Capsule().path(in: rect)
    path.addPath(Capsule().path(in: rect.insetBy(dx: 1, dy: 1)))
    return path
  }
}

/// A chip's colours: its words' and icon's ink, its fill, and whether it has a rim.
public enum ChipTint: CaseIterable, Hashable, Sendable {
  /// A state word of its own: the text on the chip fill.
  case plain
  /// The current one of a set: the text on the selected fill (R6).
  case selected
  /// One of a set, not the current one: secondary text on the chip fill.
  case unselected
  /// A tag: the accent's tint with its text.
  case notice
  /// The accent itself with its ink: the toast's tag, a selected choice.
  case filled
  /// A choice not selected: secondary text on the chip fill, with an even one-point rim (R2).
  case choice
  /// Done: the library's passed tint.
  case passed
  /// Failed: the library's failed tint.
  case failed
  /// A hand fit: the fit line's yellow on its tint.
  case handFit
  /// The display: the lower corners' cyan on its tint.
  case display
  /// The glass: the shoulders' pink on its tint.
  case glass

  /// The words' and icon's colour in the card's `ink`.
  func ink(_ ink: Ink) -> Color {
    switch self {
    case .plain, .selected: Palette.paper
    case .unselected, .choice: ink.secondary
    case .notice: Palette.tagText
    case .filled: Palette.ink
    case .passed: Palette.onPassedTint
    case .failed: Palette.onFailedTint
    case .handFit: Palette.fitLine
    case .display: Palette.lowerCorners
    case .glass: Palette.shoulders
    }
  }

  var fill: Color {
    switch self {
    case .plain, .unselected, .choice: Palette.chip
    case .selected: Palette.selected
    case .notice: Palette.noticeFill
    case .filled: Palette.accent
    case .passed: Palette.passedTint
    case .failed: Palette.failedTint
    case .handFit: Palette.handFitTint
    case .display: Palette.displayTint
    case .glass: Palette.glassTint
    }
  }

  var rimmed: Bool { self == .choice }
}

/// A chip: a capsule 22 pt high, 8 pt from its edges, an optional 12 pt icon 6 pt before its one or two words, all
/// centred on the capsule. Every chip on every screen is this one (R3). A ring that `spinning` turns is drawn as an arc
/// going round, to say that work is under way; the caller passes false under Reduce Motion, and the ring is still.
public struct Chip: View {
  public static let height = 22.0
  /// From the capsule's edge to the icon or the words.
  public static let padding = 8.0
  /// From the icon to the words.
  public static let gap = 6.0
  let text: String
  let icon: Mark?
  let tint: ChipTint
  let spinning: Bool
  @Environment(\.ink) private var ink
  public init(text: String, icon: Mark? = nil, tint: ChipTint = .plain, spinning: Bool = false) {
    self.text = text
    self.icon = icon
    self.tint = tint
    self.spinning = spinning
  }
  public var body: some View {
    HStack(spacing: Self.gap) {
      if icon == .ring && spinning {
        SpinningRing(colour: tint.ink(ink))
      } else if let icon {
        Icon(icon, colour: tint.ink(ink))
      }
      Text(text).partText(.chip(tint)).lineLimit(1).fixedSize()
    }
    .padding(.horizontal, Self.padding).frame(height: Self.height)
    .background(Capsule().fill(tint.fill))
    .overlay { if tint.rimmed { CapsuleRim().fill(ink.rule, style: FillStyle(eoFill: true)) } }
  }
}

/// The ring of a chip whose work is under way: three quarters of the ring, its line and box the ring's, turning once a
/// second.
struct SpinningRing: View {
  let colour: Color
  /// The part of the ring drawn.
  static let arc = 0.75
  var body: some View {
    TimelineView(.animation) { timeline in
      let turn = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1)
      Circle().inset(by: Icon.line / 2).trim(from: 0, to: Self.arc)
        .stroke(colour, style: StrokeStyle(lineWidth: Icon.line, lineCap: .round))
        .rotationEffect(.degrees(360 * turn))
    }
    .frame(width: Mark.ring.box, height: Mark.ring.box)
    .accessibilityHidden(true)
  }
}

/// A state word on a chip (R2, R5), as the Review's screen corners show theirs. Among chips of which one is current,
/// such as a ladder, the current one has the selected fill (R6) and the others read fainter.
public struct StateChip: View {
  /// How the chip stands among the chips beside it.
  public enum Standing: Sendable {
    /// A state word of its own.
    case alone
    /// The current one of a set.
    case selected
    /// One of a set, not the current one.
    case unselected
  }

  let text: String
  let standing: Standing
  public init(_ text: String, standing: Standing = .alone) {
    self.text = text
    self.standing = standing
  }

  public var body: some View {
    let tint: ChipTint =
      switch standing {
      case .alone: .plain
      case .selected: .selected
      case .unselected: .unselected
      }
    Chip(text: text, tint: tint)
  }
}

/// A tag: the accent tint with its text, as on an edge card; `filled`, the accent itself with the accent's ink, as on
/// the toast.
public struct TagPill: View {
  let text: String
  var filled = false
  public init(text: String, filled: Bool = false) {
    self.text = text
    self.filled = filled
  }
  public var body: some View { Chip(text: text, tint: filled ? .filled : .notice) }
}

/// A chip that names a choice: filled with the accent when selected, else the chip fill with an even one-point rim.
struct ChoiceChip: View {
  let chip: HUDChip
  var body: some View {
    Chip(text: chip.title, tint: chip.selected ? .filled : .choice)
      .accessibilityElement(children: .ignore).accessibilityLabel(chip.title)
      .accessibilityAddTraits(chip.selected ? .isSelected : [])
  }
}

// MARK: steps

/// The step row: each step's number, or a tick once it is done, and its name; the current one in the text colour and
/// semibold, the others secondary, as the drawings in docs/design/screens/ draw it. No dot and no fill: the step's state
/// is its mark and its words (R6).
struct FitStepRow: View {
  let steps: [StageStep]
  /// From one step to the next.
  static let spacing = 14.0
  /// From a step's number or tick to its name.
  static let gap = 6.0
  init(steps: [StageStep]) { self.steps = steps }
  var body: some View {
    HStack(spacing: Self.spacing) {
      ForEach(steps, id: \.number) { step in
        HStack(spacing: Self.gap) {
          if step.state == .done {
            Icon(.tick, colour: Palette.passed)
          } else {
            Text("\(step.number)").partText(.stepNumber(current: step.state == .current))
          }
          Text(step.title).partText(.stepTitle(current: step.state == .current)).lineLimit(1).fixedSize()
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(step.spoken(of: steps.count))
        .accessibilityAddTraits(step.state == .current ? .isSelected : [])
      }
    }
    .accessibilityElement(children: .contain).accessibilityLabel("Steps")
  }
}

/// A key and what it does, on one line: its keycap, then the words.
struct HintRow: View {
  let hint: KeyHint
  init(_ hint: KeyHint) { self.hint = hint }
  var body: some View {
    HStack(spacing: RiggingNotched.Space.s2) {
      KeyCap(keys: hint.keys)
      Text(hint.action).partText(.hint).fixedSize(horizontal: false, vertical: true)
    }
    .accessibilityElement(children: .ignore).accessibilityLabel(SpokenKey.hint(action: hint.action, keys: hint.keys))
  }
}

/// The value a step sets, with its keys: a dot and the label in the part's colour, the value at `Size.value`, then one
/// row per key hint.
struct ValueBlock: View {
  let label: String
  let colour: PartColour
  let value: String
  let hints: [KeyHint]
  /// The dot beside the label.
  static let dot = 8.0
  init(label: String, colour: PartColour, value: String, hints: [KeyHint]) {
    self.label = label
    self.colour = colour
    self.value = value
    self.hints = hints
  }
  var body: some View {
    VStack(alignment: .leading, spacing: RiggingNotched.Space.s3) {
      HStack(spacing: RiggingNotched.Space.s2) {
        Circle().fill(colour.colour).frame(width: Self.dot, height: Self.dot)
        Text(label).partText(.partLabel(colour))
      }
      .accessibilityElement(children: .combine)
      Text(value).partText(.value).monospacedDigit().lineLimit(1).accessibilityLabel("\(label), \(value)")
      VStack(alignment: .leading, spacing: RiggingNotched.Space.s2) {
        ForEach(Array(hints.enumerated()), id: \.offset) { _, hint in HintRow(hint) }
      }
    }
  }
}

// MARK: previews

/// A step card's preview, 240 pt wide, rounded by `Radius.card`: which part of the fit the card is about, drawn as
/// docs/design/screens/ draws it. It never stands in for the line round the real notch or the real screen corner.
enum Preview {
  /// Every preview's width.
  static let width = 240.0
  /// The width of a preview's lines.
  static let line = 3.0
}

/// The notch's outline as the step cards and Save draw it, 240 × 90 pt: the housing in the slack grey on the screen's
/// black, the shoulders pink, the sides and the bottom yellow, the lower corners cyan, each in its part's colour (R7).
/// The same drawing whatever the part, so the colours read as a key to the words beside them.
struct OutlinePreview: View {
  static let height = 90.0
  /// The housing, then each part's line, as notchfit-box.svg draws them.
  static let housing = "M34 6L206 6L206 58C206 70 200 76 188 76L52 76C40 76 34 70 34 58L34 6Z"
  static let lines: [(PartColour, String)] = [
    (.shoulders, "M24 6C30.67 6 34 9.33 34 16M206 16C206 9.33 209.33 6 216 6"),
    (.notch, "M34 16L34 58M52 76L188 76M206 58L206 16"),
    (.lowerCorners, "M34 58C34 70 40 76 52 76M188 76C200 76 206 70 206 58"),
  ]
  init() {}
  var body: some View {
    Canvas { context, size in
      let rect = CGRect(origin: .zero, size: size)
      context.fill(Mark.path(Self.housing, scale: 1, in: rect), with: .color(Palette.slack))
      for (part, data) in Self.lines {
        context.stroke(
          Mark.path(data, scale: 1, in: rect), with: .color(part.colour),
          style: StrokeStyle(lineWidth: Preview.line, lineCap: .round))
      }
    }
    .frame(width: Preview.width, height: Self.height)
    .background(RoundedRectangle(cornerRadius: RiggingNotched.Radius.card).fill(Palette.stage))
    .clipShape(RoundedRectangle(cornerRadius: RiggingNotched.Radius.card))
    .wellRim()
    .accessibilityHidden(true)
  }
}

/// The left corner of a pair of screen corners as the Screen corners cards draw it, 240 × 120 pt: the glass in the slack
/// grey and the fit line round its corner, at the top or the bottom.
struct ScreenCornerPreview: View {
  let pair: ScreenCornerPair
  static let height = 120.0
  /// The line round the corner, as screen-corners.svg and screen-corners-bottom.svg draw it.
  static func line(_ pair: ScreenCornerPair) -> String {
    switch pair {
    case .top: "M6 120L6 70C6 30 30 6 70 6L240 6"
    case .bottom: "M6 0L6 50C6 90 30 114 70 114L240 114"
    }
  }
  init(pair: ScreenCornerPair) { self.pair = pair }
  var body: some View {
    Canvas { context, size in
      context.stroke(
        Mark.path(Self.line(pair), scale: 1, in: CGRect(origin: .zero, size: size)), with: .color(Palette.fitLine),
        style: StrokeStyle(lineWidth: Preview.line, lineCap: .round, lineJoin: .round))
    }
    .frame(width: Preview.width, height: Self.height)
    .background(RoundedRectangle(cornerRadius: RiggingNotched.Radius.card).fill(Palette.slack))
    .clipShape(RoundedRectangle(cornerRadius: RiggingNotched.Radius.card))
    .accessibilityHidden(true)
  }
}
