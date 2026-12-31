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
  /// Everything a person fits by eye: the dots, the target marks, the screen corner lines and their arrows, the crop's
  /// lit px and the map's markers, the dots in Review's previews, and the value being fitted. Not in the library.
  public static let fitLine = NotchedColour.fitLine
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
  /// The housing's silhouette in a preview, the glass side of a screen corner's crop, and the patch under the corner on
  /// the panel: the fit's slack grey, which the library lacks.
  public static let slack = NotchedColour.slack
  public static let slackCG = RiggingCG.cg(NotchedColour.slack)
  /// A toast's glass.
  public static let glass = D.glassPanel
  public static let glassEdge = D.glassEdge
}

// MARK: text

/// Every text a part draws, with its size, weight, ink, and what it lies on, bottom first, over the card's black: so a
/// test reads each role's size and contrast from one list.
enum PartText: Hashable, Sendable {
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

  /// Every role, each chip tint once.
  static var all: [PartText] {
    [.keycap, .keycapOnAccent, .button, .primaryButton, .dimmedButton, .disclosure] + ChipTint.allCases.map(Self.chip)
  }

  var size: Double {
    switch self {
    case .keycap, .keycapOnAccent: Size.caption
    case .button, .primaryButton, .dimmedButton: Size.body
    case .chip, .disclosure: Size.secondary
    }
  }

  var weight: Font.Weight { self == .disclosure ? .regular : .semibold }

  /// The text's colour in the card's `ink`.
  func colour(_ ink: Ink) -> Color {
    switch self {
    case .keycap, .button: Palette.paper
    case .keycapOnAccent, .primaryButton: Palette.ink
    case .dimmedButton: ink.faint
    case .chip(let tint): tint.ink(ink)
    case .disclosure: ink.secondary
    }
  }

  /// What the text lies on, bottom first, over the card's black.
  var backgrounds: [Color] {
    switch self {
    case .keycap: [Palette.key]
    case .keycapOnAccent: [Palette.accent, Palette.keyOnAccent]
    case .button: [Palette.control]
    case .primaryButton: [Palette.accent]
    case .dimmedButton: [Palette.disabledFill]
    case .chip(let tint): [tint.fill]
    case .disclosure: []
    }
  }
}

private struct PartTextStyle: ViewModifier {
  let role: PartText
  @Environment(\.ink) private var ink
  func body(content: Content) -> some View {
    content.font(.system(size: role.size, weight: role.weight)).foregroundStyle(role.colour(ink))
  }
}

extension View {
  /// This text in `role`'s size, weight and colour.
  func partText(_ role: PartText) -> some View { modifier(PartTextStyle(role: role)) }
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

  /// The side of the square the mark is drawn in, points.
  public var box: Double { self == .x ? 10 : 12 }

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

  /// The mark as SVG path data in its box: from notchfit-box.svg, notchfit-detail.svg, review.svg, home.svg and
  /// display-row-states.svg; shift and tab, which no drawing shows, drawn in the same style. The ring is a circle.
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
  public static let line = 1.5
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

/// Details or More: a chevron and the word, closed at first; the chevron points down while it is open.
public struct Disclosure: View {
  let title: String
  let isOpen: Bool
  let action: () -> Void
  /// From the chevron to the word.
  static let gap = 6.0
  public init(title: String, isOpen: Bool, action: @escaping () -> Void = {}) {
    self.title = title
    self.isOpen = isOpen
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
    .accessibilityLabel(title).accessibilityValue(isOpen ? "expanded" : "collapsed")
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

  /// The words' and icon's colour in the card's `ink`.
  func ink(_ ink: Ink) -> Color {
    switch self {
    case .plain, .selected: Palette.paper
    case .unselected, .choice: ink.secondary
    case .notice: Palette.tagText
    case .filled: Palette.ink
    case .passed: Palette.onPassedTint
    case .failed: Palette.onFailedTint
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
    }
  }

  var rimmed: Bool { self == .choice }
}

/// A chip: a capsule 22 pt high, 8 pt from its edges, an optional 12 pt icon 6 pt before its one or two words, all
/// centred on the capsule. Every chip on every screen is this one (R3).
public struct Chip: View {
  public static let height = 22.0
  /// From the capsule's edge to the icon or the words.
  public static let padding = 8.0
  /// From the icon to the words.
  public static let gap = 6.0
  let text: String
  let icon: Mark?
  let tint: ChipTint
  @Environment(\.ink) private var ink
  public init(text: String, icon: Mark? = nil, tint: ChipTint = .plain) {
    self.text = text
    self.icon = icon
    self.tint = tint
  }
  public var body: some View {
    HStack(spacing: Self.gap) {
      if let icon { Icon(icon, colour: tint.ink(ink)) }
      Text(text).partText(.chip(tint)).lineLimit(1).fixedSize()
    }
    .padding(.horizontal, Self.padding).frame(height: Self.height)
    .background(Capsule().fill(tint.fill))
    .overlay { if tint.rimmed { CapsuleRim().fill(ink.rule, style: FillStyle(eoFill: true)) } }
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
