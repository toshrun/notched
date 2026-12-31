// The HUD and the Review card, in SwiftUI. Always dark: black with an even ring, so they read the same over a light or
// a dark menu bar and wallpaper.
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

extension FitSession {
  /// The notch's lower-corner radius the fit started from, panel px: the display outline macOS reports when the
  /// session has it, else the saved seed's fit; nil when it started from neither. A card rounds its four corners alike,
  /// so the two sides, and a seed's two radii of each corner, are averaged.
  var startingNotchRadius: Double? {
    if let fits = outlineSource?.fits {
      return (fits.leftLowerNotchCorner.radius + fits.rightLowerNotchCorner.radius) / 2
    }
    guard startedFromSeed else { return nil }
    let corners = [start.values(of: .left), start.values(of: .right)]
    return corners.map { ($0.cornerX + $0.cornerY) / 2 }.reduce(0, +) / 2
  }

  /// The notch radius, in points, a card at the notch rounds from (R8): `startingNotchRadius` by the screen's backing
  /// `scale`, or `NotchCard.referenceNotchRadius` while a hole is fitted or when the radius is unknown. It reads only
  /// where the session started, so the card keeps its shape while the fit is tuned.
  func cardNotchRadius(scale: Double) -> Double {
    guard kind == .notch, let pixels = startingNotchRadius else { return NotchCard.referenceNotchRadius }
    return pixels / scale
  }
}

/// The notch radius, in points, a card at the notch rounds from: the reference notch's unless a fit says otherwise.
private struct NotchRadiusKey: EnvironmentKey {
  static let defaultValue = NotchCard.referenceNotchRadius
}

extension EnvironmentValues {
  var notchRadius: Double {
    get { self[NotchRadiusKey.self] }
    set { self[NotchRadiusKey.self] = newValue }
  }
}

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

/// A card away from the notch, `width` points wide: glass, never black. Its backdrop blur is macOS's material, standing
/// for the library glass's blur, which SwiftUI cannot draw from values; the library's glass and its edge lie over it.
/// It is the one material the apps draw, named in docs/design/rules.md.
struct GlassBackground: ViewModifier {
  let width: Double
  @Environment(\.ink) private var ink
  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: RiggingNotched.Radius.window, style: .continuous)
    content
      .padding(RiggingNotched.Space.s4)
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

  /// The even one-point rim of a preview's well, drawn inside its edge: the well is black on a black card. Over a
  /// picture that fills its well, the crop of a screen corner, it lies on the picture's outermost point.
  func wellRim() -> some View { modifier(WellRim()) }
}

private struct WellRim: ViewModifier {
  @Environment(\.ink) private var ink
  func body(content: Content) -> some View {
    content.overlay(RoundedRectangle(cornerRadius: RiggingNotched.Radius.row).strokeBorder(ink.rule, lineWidth: 1))
  }
}

/// The rule between a card's rows: one point of the card's ring colour, drawn as a rectangle. A `Divider` would draw
/// macOS's separator colour under it.
public struct CardRule: View {
  @Environment(\.ink) private var ink
  public init() {}
  public var body: some View { Rectangle().fill(ink.rule).frame(height: 1) }
}

/// The goal sentence and one line per misfit, the same in the HUD and the Review card.
struct GoalLines: View {
  let goal: String
  let misfits: [String]
  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(goal).font(.system(size: Size.secondary, weight: .semibold)).foregroundStyle(Palette.paper)
        .fixedSize(horizontal: false, vertical: true)
      ForEach(Array(misfits.enumerated()), id: \.offset) { _, line in
        Text(line).font(.system(size: Size.secondary)).secondaryInk()
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

struct StageStrip: View {
  let stages: [StageStep]
  @Environment(\.ink) private var ink
  var body: some View {
    HStack(spacing: 6) {
      ForEach(stages, id: \.number) { s in
        HStack(spacing: 5) {
          ZStack {
            Circle().fill(s.state == .current ? Palette.accent : (s.state == .done ? Palette.passed : Palette.chip))
            if s.state == .done {
              Image(systemName: "checkmark").font(.system(size: Size.glyph, weight: .bold)).foregroundStyle(
                Palette.ink)
            } else {
              Text("\(s.number)").font(.system(size: Size.caption, weight: .bold))
                .foregroundStyle(s.state == .current ? Palette.ink : ink.secondary)
            }
          }
          .frame(width: 16, height: 16)
          Text(s.title).font(.system(size: Size.caption, weight: s.state == .current ? .semibold : .regular))
            .foregroundStyle(s.state == .current ? Palette.paper : ink.secondary)
            .lineLimit(1).fixedSize(horizontal: true, vertical: false)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(s.spoken(of: stages.count))
        .accessibilityAddTraits(s.state == .current ? .isSelected : [])
        if s.number < stages.count { Spacer(minLength: 2) }
      }
    }
    .accessibilityElement(children: .contain).accessibilityLabel("Steps")
  }
}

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

/// A key: the library's key fill with an even one-point rim, drawn inside its edge. On the accent, inside a primary
/// button, the fill, rim and glyph are the accent's (R4), so the glyph reads against the violet. A label of several
/// keys, glyphs between spaces such as "← →", is one keycap per key, as frames 02 and 03 draw them: each a square of
/// the keycap's height, two to a row, `NotchedSpace.keycapGap` apart across and down, and read as the one label. The
/// four arrows are a block of two by two, so their action keeps the width of its column. A key of one glyph ("⇧", "B")
/// is that same square, so every key of one glyph in a grid of hints is one size; only a word ("esc") is wider.
public struct KeyCap: View {
  let keys: String
  /// A keycap's height, and the side of a key of one glyph and of each keycap of a label of several keys.
  static let side = 18.0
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
            ForEach(Array(row.enumerated()), id: \.offset) { _, key in
              // a key named in letters, as esc beside ⏎, keeps its own width rather than be cut to a square
              if key.count == 1 { square(key) } else { wide(key) }
            }
          }
        }
      }
      .accessibilityElement(children: .ignore).accessibilityLabel(SpokenKey.label(keys))
    } else if keys.count == 1 {
      square(keys).accessibilityLabel(SpokenKey.name(keys))
    } else {
      wide(keys).accessibilityLabel(SpokenKey.name(keys))
    }
  }

  /// `key` on a square keycap of `side`.
  private func square(_ key: String) -> some View { drawn(glyph(key).frame(width: Self.side, height: Self.side)) }

  /// `key`, a name in letters such as esc, on a keycap of `side` high and as wide as the name and its padding.
  private func wide(_ key: String) -> some View {
    drawn(glyph(key).padding(.horizontal, 6).frame(minWidth: Self.side, minHeight: Self.side, maxHeight: Self.side))
  }

  private func glyph(_ key: String) -> some View {
    Text(key).font(.system(size: Size.caption, weight: .semibold, design: .rounded))
      .foregroundStyle(onAccent ? Palette.ink : Palette.paper)
  }

  private static let shape = RoundedRectangle(cornerRadius: RiggingNotched.Radius.code, style: .continuous)

  /// `content` on the key's fill, with its rim.
  private func drawn(_ content: some View) -> some View {
    content.background(Self.shape.fill(onAccent ? Palette.keyOnAccent : Palette.key))
      .overlay(Self.shape.strokeBorder(onAccent ? ink.keyRimOnAccent : ink.keyRim, lineWidth: 1))
  }
}

/// The one-point band just inside a capsule's edge, to fill with the even-odd rule. A capsule's rim is filled, not
/// stroked: AppKit's drawing of a stroked capsule adds a short bar at each end.
struct CapsuleRim: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Capsule().path(in: rect)
    path.addPath(Capsule().path(in: rect.insetBy(dx: 1, dy: 1)))
    return path
  }
}

/// A caption above a group of rows, such as the HUD's "TARGET" and the Review's "SCREEN CORNERS".
public struct GroupHeading: View {
  let text: String
  public init(_ text: String) { self.text = text }
  public var body: some View {
    Text(text.uppercased()).font(.system(size: Size.caption, weight: .semibold)).tracking(0.8)
      .secondaryInk()
  }
}

/// A state word on a chip fill (R2, R5), as the Review's screen corners show theirs. Among chips of which one is
/// current, such as a ladder, the current one has the selected fill (R6) and the others read fainter.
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
  @Environment(\.ink) private var ink
  public init(_ text: String, standing: Standing = .alone) {
    self.text = text
    self.standing = standing
  }

  public var body: some View {
    Text(text).font(.system(size: Size.caption, weight: standing == .unselected ? .regular : .semibold))
      .foregroundStyle(standing == .unselected ? ink.secondary : Palette.paper)
      .fixedSize().padding(.horizontal, 8).padding(.vertical, 2)
      .background(Capsule().fill(standing == .selected ? Palette.selected : Palette.chip))
  }
}

/// A chip that names a choice: filled with the accent when selected, else the chip fill with an even one-point rim.
struct ChoiceChip: View {
  let chip: HUDChip
  @Environment(\.ink) private var ink
  var body: some View {
    Text(chip.title).font(.system(size: Size.caption, weight: chip.selected ? .semibold : .regular))
      .foregroundStyle(chip.selected ? Palette.ink : ink.secondary)
      .padding(.horizontal, 8).padding(.vertical, 2)
      .background(Capsule().fill(chip.selected ? Palette.accent : Palette.chip))
      .overlay { if !chip.selected { CapsuleRim().fill(ink.rule, style: FillStyle(eoFill: true)) } }
      .accessibilityElement(children: .ignore).accessibilityLabel(chip.title)
      .accessibilityAddTraits(chip.selected ? .isSelected : [])
  }
}

/// The text colour of a screen corner's state word; the word itself always sits beside it (R5).
private func cornerStateColour(_ state: ScreenCornerState, ink: Ink) -> Color {
  switch state {
  case .fitting: Palette.accent
  case .fitted, .fromMacOS: Palette.paper
  case .next, .waiting, .square, .notMeasured: ink.secondary
  }
}

/// The two pairs of screen corners, top then bottom, each a name and its state word on a chip fill; the selected one has
/// the library's selected fill (R6).
struct CornerChips: View {
  let chips: [CornerChip]
  @Environment(\.ink) private var ink
  var body: some View {
    HStack(spacing: 6) {
      ForEach(chips, id: \.id) { chip in
        VStack(spacing: 1) {
          Text(chip.name).font(.system(size: Size.caption, weight: chip.selected ? .semibold : .regular))
            .foregroundStyle(chip.selected ? Palette.paper : ink.secondary)
          Text(chip.state).font(.system(size: Size.caption, weight: .semibold))
            .foregroundStyle(cornerStateColour(chip.status, ink: ink))
        }
        .frame(maxWidth: .infinity).padding(.vertical, 5)
        .background(
          RoundedRectangle(cornerRadius: RiggingNotched.Radius.chip, style: .continuous)
            .fill(chip.selected ? Palette.selected : Palette.chip)
        )
        .accessibilityElement(children: .ignore).accessibilityLabel("\(chip.name), \(chip.state)")
        .accessibilityAddTraits(chip.selected ? .isSelected : [])
      }
    }
  }
}

/// The pair's name and place with a small map of the screen, both its corners marked, at the row's other end; then the
/// magnified crop of the panel at the pair's left corner (the right is its mirror) with its caption right under it. All
/// of it is as wide as the crop.
struct ScreenCornerPanel: View {
  let title: String
  let inset: ScreenCornerInset
  let chips: [CornerChip]
  /// What the crop is, said under it.
  var caption = ScreenCornerPanel.caption
  nonisolated static let caption = "\(ScreenCornerInsetView.magnification)× magnified · 1 px a square"
  /// From the crop down to its caption, in points.
  nonisolated static let captionGap = 3.0

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      // the title and the map both stand on the row's bottom, the same distance from the crop
      HStack(alignment: .bottom, spacing: 12) {
        Text(title).font(.system(size: Size.secondary, weight: .semibold))
        Spacer(minLength: 0)
        ScreenMap(
          corners: Set(inset.id.pair.corners),
          squareCorners: Set(chips.filter { $0.status == .square }.flatMap(\.id.corners)))
      }
      VStack(alignment: .leading, spacing: Self.captionGap) {
        ScreenCornerInsetView(inset: inset)
        Text(caption).font(.system(size: Size.caption)).secondaryInk()
      }
    }
    .frame(width: ScreenCornerInsetView.size.width, alignment: .leading)
  }
}

/// A fixed crop of the panel at the active pair's left corner, 8 times its size on the screen: one square per panel px.
/// A drawing of the line being fitted, not a view of the panel: the yellow squares are the px the curve lights, grey is
/// the side the curve takes as glass, black the side it takes as bezel, and the two screen edges run as lines where the
/// crop reaches them. It looks right at every radius, so the fit is read on the panel's own corner.
struct ScreenCornerInsetView: View {
  let inset: ScreenCornerInset
  @Environment(\.ink) private var ink
  /// Points per panel px at the reference display: the real size on the screen.
  nonisolated static let pointsPerPixel = 0.5
  /// Times the real size.
  nonisolated static let magnification = 8
  /// Points per panel px in the picture.
  nonisolated static let scale = Double(magnification) * pointsPerPixel
  nonisolated static let size = CGSize(
    width: Double(ScreenCornerInset.cropWidth) * scale, height: Double(ScreenCornerInset.cropHeight) * scale)

  var body: some View {
    let crop = inset.crop
    let k = Self.scale
    Canvas { context, _ in
      var glass = Path()
      for row in 0..<crop.height {
        // one rectangle per run of glass px in the row
        var column = 0
        while column < crop.width {
          guard inset.glass[row * crop.width + column] else {
            column += 1
            continue
          }
          let start = column
          while column < crop.width, inset.glass[row * crop.width + column] { column += 1 }
          glass.addRect(
            CGRect(x: Double(start) * k, y: Double(row) * k, width: Double(column - start) * k, height: k))
        }
      }
      context.fill(glass, with: .color(Palette.slack))
      // the screen's edges, where the crop reaches them
      var edges = Path()
      let right = Double(inset.panelWidth - crop.x) * k
      let bottom = Double(inset.panelHeight - crop.y) * k
      for x in [Double(-crop.x) * k, right] where x >= 0 && x <= Self.size.width {
        edges.move(to: CGPoint(x: x, y: 0))
        edges.addLine(to: CGPoint(x: x, y: Self.size.height))
      }
      for y in [Double(-crop.y) * k, bottom] where y >= 0 && y <= Self.size.height {
        edges.move(to: CGPoint(x: 0, y: y))
        edges.addLine(to: CGPoint(x: Self.size.width, y: y))
      }
      context.stroke(edges, with: .color(ink.secondary), lineWidth: 1)
      for dot in inset.dots {
        context.fill(
          Path(CGRect(x: (dot.x - Double(crop.x)) * k, y: (dot.y - Double(crop.y)) * k, width: k, height: k)),
          with: .color(Palette.fitLine))
      }
    }
    .frame(width: Self.size.width, height: Self.size.height)
    .background(RoundedRectangle(cornerRadius: RiggingNotched.Radius.row).fill(Palette.stage))
    .clipShape(RoundedRectangle(cornerRadius: RiggingNotched.Radius.row))
    .wellRim()
  }
}

/// The screen as a small rectangle with the corners of one pair marked; a corner macOS reports square is drawn square.
/// Small enough to share the pair title's row, with each marker whole inside it.
struct ScreenMap: View {
  /// The corners marked.
  let corners: Set<ScreenCornerID>
  @Environment(\.ink) private var ink
  /// The corners that are square.
  var squareCorners: Set<ScreenCornerID> = []
  nonisolated static let size = CGSize(width: 34, height: 24)
  /// The marker's radius, and the room the screen keeps from the map's edges so the marker stays inside them.
  nonisolated static let markerRadius = 3.0

  var body: some View {
    let marker = Self.markerRadius
    Canvas { context, size in
      let screen = CGRect(origin: .zero, size: size).insetBy(dx: marker, dy: marker)
      func radius(_ id: ScreenCornerID) -> Double { squareCorners.contains(id) ? 0 : RiggingNotched.Radius.row / 2 }
      context.stroke(
        Self.outline(
          screen, topLeft: radius(.topLeft), topRight: radius(.topRight), bottomRight: radius(.bottomRight),
          bottomLeft: radius(.bottomLeft)), with: .color(ink.secondary), lineWidth: 1)
      for corner in corners {
        let x = corner.isRight ? screen.maxX : screen.minX
        let y = corner.isBottom ? screen.maxY : screen.minY
        context.fill(
          Path(ellipseIn: CGRect(x: x - marker, y: y - marker, width: 2 * marker, height: 2 * marker)),
          with: .color(Palette.fitLine))
      }
    }
    .frame(width: Self.size.width, height: Self.size.height)
    // the rim is under the drawing: the marker sits on the map's corner, whole
    .background(RoundedRectangle(cornerRadius: RiggingNotched.Radius.row).fill(Palette.stage).wellRim())
  }

  /// A rectangle with each corner's own radius, 0 for a square one.
  nonisolated static func outline(
    _ r: CGRect, topLeft: Double, topRight: Double, bottomRight: Double, bottomLeft: Double
  ) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: r.minX + topLeft, y: r.minY))
    path.addLine(to: CGPoint(x: r.maxX - topRight, y: r.minY))
    if topRight > 0 {
      path.addArc(
        center: CGPoint(x: r.maxX - topRight, y: r.minY + topRight), radius: topRight, startAngle: .degrees(-90),
        endAngle: .degrees(0), clockwise: false)
    }
    path.addLine(to: CGPoint(x: r.maxX, y: r.maxY - bottomRight))
    if bottomRight > 0 {
      path.addArc(
        center: CGPoint(x: r.maxX - bottomRight, y: r.maxY - bottomRight), radius: bottomRight, startAngle: .degrees(0),
        endAngle: .degrees(90), clockwise: false)
    }
    path.addLine(to: CGPoint(x: r.minX + bottomLeft, y: r.maxY))
    if bottomLeft > 0 {
      path.addArc(
        center: CGPoint(x: r.minX + bottomLeft, y: r.maxY - bottomLeft), radius: bottomLeft, startAngle: .degrees(90),
        endAngle: .degrees(180), clockwise: false)
    }
    path.addLine(to: CGPoint(x: r.minX, y: r.minY + topLeft))
    if topLeft > 0 {
      path.addArc(
        center: CGPoint(x: r.minX + topLeft, y: r.minY + topLeft), radius: topLeft, startAngle: .degrees(180),
        endAngle: .degrees(270), clockwise: false)
    }
    path.closeSubpath()
    return path
  }
}

/// The key a button stands for: pressing it does what the key does.
func fitKey(for hint: KeyHint) -> FitKey {
  switch hint.keys {
  case "R": return .startOver
  case "esc": return .escape
  // "⏎ esc" is the Home of the screen corners run alone, which Return and Esc both leave: a click is Return
  case "⏎", "⏎ esc": return .lock
  default: return .other
  }
}

/// The frames of the buttons, in the window's content space, so the window lets a click on one through to it.
struct ButtonFramesKey: PreferenceKey {
  static let defaultValue: [CGRect] = []
  static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) { value += nextValue() }
}

/// The buttons on their own row, bottom right, with their keys; the rightmost is the primary one.
struct ActionRow: View {
  let actions: [KeyHint]
  var perform: (FitKey) -> Void = { _ in }

  var body: some View {
    HStack(spacing: 8) {
      Spacer(minLength: 0)
      ForEach(Array(actions.enumerated()), id: \.offset) { index, hint in
        Button(action: { perform(fitKey(for: hint)) }) {
          HStack(spacing: 5) {
            Text(hint.action)
            KeyCap(keys: hint.keys)
          }
        }
        .buttonStyle(CardButtonStyle(primary: index == actions.count - 1))
        .accessibilityLabel(hint.action).accessibilityHint("Key \(SpokenKey.label(hint.keys))")
        .background(
          GeometryReader { proxy in
            Color.clear.preference(key: ButtonFramesKey.self, value: [proxy.frame(in: .named("fit"))])
          })
      }
    }
  }
}

/// What Esc opens: the question, and Start over, Home, and Keep fitting.
struct QuitCard: View {
  var perform: (FitKey) -> Void = { _ in }
  static let width = HUDCard.width

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(FitSession.quitQuestion).font(.system(size: Size.heading, weight: .semibold))
      Text(FitSession.quitNote).font(.system(size: Size.secondary)).secondaryInk()
        .fixedSize(horizontal: false, vertical: true)
      ActionRow(actions: FitSession.quitActions, perform: perform)
    }
    .foregroundStyle(Palette.paper)
    .fitCard(width: Self.width)
  }
}

struct HUDCard: View {
  let hud: HUDContent
  var perform: (FitKey) -> Void = { _ in }
  static let width = 448.0

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      StageStrip(stages: hud.stages)
      CardRule()
      VStack(alignment: .leading, spacing: 3) {
        GroupHeading("Target")
        HStack(alignment: .firstTextBaseline) {
          Text(hud.target).font(.system(size: Size.heading, weight: .semibold))
          Spacer()
          Text(hud.value).font(.system(size: Size.title, weight: .bold, design: .rounded)).monospacedDigit()
            .foregroundStyle(Palette.fitLine)
        }
        Text(hud.detail).font(.system(size: Size.secondary)).secondaryInk().monospacedDigit()
          .fixedSize(horizontal: false, vertical: true)
      }
      if let inset = hud.inset {
        GoalLines(goal: hud.goal, misfits: hud.misfits)
        ScreenCornerPanel(title: hud.cornerTitle, inset: inset, chips: hud.cornerChips)
        if let help = hud.help {
          Text(help).font(.system(size: Size.secondary)).secondaryInk()
            .fixedSize(horizontal: false, vertical: true)
        }
        CornerChips(chips: hud.cornerChips)
      }
      if hud.inset == nil {
        HStack(spacing: 6) {
          ForEach(Array(hud.chips.enumerated()), id: \.offset) { _, chip in ChoiceChip(chip: chip) }
          Spacer()
          Text(hud.step).font(.system(size: Size.caption, weight: .medium)).foregroundStyle(Palette.paper)
            .monospacedDigit()
        }
        GoalLines(goal: hud.goal, misfits: hud.misfits)
        Text(hud.pointerHint).font(.system(size: Size.secondary)).secondaryInk()
          .fixedSize(horizontal: false, vertical: true)
      }
      FlowKeys(keys: hud.keys)
      if let notice = hud.notice {
        Text(notice).font(.system(size: Size.caption, weight: .semibold)).foregroundStyle(Palette.tagText)
          .fixedSize(horizontal: false, vertical: true)
          .padding(8).frame(maxWidth: .infinity, alignment: .leading)
          .background(
            RoundedRectangle(cornerRadius: RiggingNotched.Radius.chip, style: .continuous).fill(Palette.noticeFill))
      }
      if !hud.caption.isEmpty {
        Text(hud.caption).font(.system(size: Size.secondary)).secondaryInk()
      }
      ActionRow(actions: hud.actions, perform: perform)
    }
    .foregroundStyle(Palette.paper)
    .fitCard(width: Self.width)
  }
}

/// The key hints in rows that wrap.
struct FlowKeys: View {
  let keys: [KeyHint]
  /// The narrowest a key and its action may be, in points.
  var minimum = 110.0
  var body: some View {
    let columns = [GridItem(.adaptive(minimum: minimum), spacing: 8, alignment: .leading)]
    LazyVGrid(columns: columns, alignment: .leading, spacing: 5) {
      ForEach(Array(keys.enumerated()), id: \.offset) { _, k in
        HStack(spacing: 5) {
          KeyCap(keys: k.keys)
          Text(k.action).font(.system(size: Size.secondary)).secondaryInk()
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(SpokenKey.hint(action: k.action, keys: k.keys))
      }
    }
  }
}

/// The whole outline at 1.8 times its size on the screen: the housing's silhouette in grey, the dots, and the centre
/// line it mirrors about.
struct OutlinePreview: View {
  let fit: HandFit
  /// Points per panel pixel: 1.8 times a panel pixel's 0.5 pt.
  static let pointsPerPixel = 0.9
  /// The most the picture may be wide, in points; a wider notch is drawn smaller to fit.
  static let maximumWidth = 480.0

  var body: some View {
    let pad = 6.0
    let shape = fit.shape
    let reach = fit.halfWidth + fit.shoulder
    let k = min(Self.pointsPerPixel, Self.maximumWidth / (2 * reach))
    let size = CGSize(width: 2 * reach * k + 2 * pad, height: fit.depth * k + 2 * pad)
    Canvas { context, _ in
      func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: (x - fit.centre + reach) * k + pad, y: y * k + pad) }
      var path = Path()
      for (i, v) in shape.contour(step: 0.5).enumerated() {
        let pt = p(v.x, v.y)
        if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
      }
      path.closeSubpath()
      context.fill(path, with: .color(Palette.slack))
      for d in fit.dots {
        let origin = p(Double(d.column), Double(d.row))
        context.fill(Path(CGRect(origin: origin, size: CGSize(width: k, height: k))), with: .color(Palette.fitLine))
      }
      var centre = Path()
      centre.move(to: p(fit.centre, -4))
      centre.addLine(to: p(fit.centre, fit.depth + 6))
      context.stroke(
        centre, with: .color(Palette.centreLine), style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
    }
    .frame(width: size.width, height: size.height)
    .background(RoundedRectangle(cornerRadius: RiggingNotched.Radius.row).fill(Palette.stage))
    .wellRim()
  }
}

/// A hole at 2.5 times its size: the housing's silhouette in grey and the dots.
struct HolePreview: View {
  let hole: HoleFit
  static let pointsPerPixel = 1.25
  static let maximumWidth = 480.0

  var body: some View {
    let pad = 6.0
    let k = min(Self.pointsPerPixel, Self.maximumWidth / hole.width)
    let size = CGSize(width: hole.width * k + 2 * pad, height: hole.height * k + 2 * pad)
    Canvas { context, _ in
      func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: (x - hole.left) * k + pad, y: (y - hole.top) * k + pad) }
      var path = Path()
      for (i, v) in hole.outline(step: 0.5).enumerated() {
        let pt = p(v.x, v.y)
        if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
      }
      path.closeSubpath()
      context.fill(path, with: .color(Palette.slack))
      for d in hole.dots {
        let origin = p(Double(d.column), Double(d.row))
        context.fill(Path(CGRect(origin: origin, size: CGSize(width: k, height: k))), with: .color(Palette.fitLine))
      }
    }
    .frame(width: size.width, height: size.height)
    .background(RoundedRectangle(cornerRadius: RiggingNotched.Radius.row).fill(Palette.stage))
    .wellRim()
  }
}

/// The Review's screen corners under their heading: one row each of pair, shape, and state chip, then the lines under
/// them: a pair saved apart, and the back line.
struct ScreenCornerRows: View {
  let rows: [ReviewRow]
  var body: some View {
    if let group = rows.first?.group {
      let pairs = rows.filter { $0.pair != nil }
      VStack(alignment: .leading, spacing: 5) {
        GroupHeading(group)
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
          ForEach(pairs, id: \.label) { row in
            GridRow {
              Text(row.label).font(.system(size: Size.secondary))
                .secondaryInk()
              Text(row.value).font(.system(size: Size.secondary, weight: .semibold)).monospacedDigit()
              StateChip(row.cornerState == .square ? "square" : row.detail)
            }
          }
        }
        ForEach(Array(rows.filter { $0.pair == nil }.enumerated()), id: \.offset) { _, line in
          Text(line.detail).font(.system(size: Size.secondary)).secondaryInk()
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

struct ReviewCard: View {
  let session: FitSession
  let context: ReviewContext
  var perform: (FitKey) -> Void = { _ in }
  static let width = 520.0
  /// The screen corners run alone, which save into the seed and change nothing else.
  private var alone: Bool { session.screenCornersAlone }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      StageStrip(stages: session.hud.stages)
      CardRule()
      HStack {
        Text(alone ? "Review screen corners" : "Review outline").font(.system(size: Size.heading, weight: .semibold))
        Spacer()
        Text(alone ? "Seed · Corners" : (session.kind == .hole ? "Hole file · Hand fit" : "Seed · Hand fit")).font(
          .system(size: Size.secondary, weight: .semibold)
        ).foregroundStyle(Palette.accent)
      }
      Text(context.display).font(.system(size: Size.secondary)).secondaryInk()
      if alone {
        aloneBody
      } else {
        outlineBody
      }
      if let notice = session.hud.notice {
        Text(notice).font(.system(size: Size.secondary, weight: .semibold)).foregroundStyle(Palette.tagText)
          .fixedSize(horizontal: false, vertical: true)
          .padding(8).frame(maxWidth: .infinity, alignment: .leading)
          .background(
            RoundedRectangle(cornerRadius: RiggingNotched.Radius.chip, style: .continuous).fill(Palette.noticeFill))
      }
      if session.kind == .notch, !session.startedFromOutline, !alone {
        // optional, so on its own line and apart from the keys that carry on
        FlowKeys(keys: [KeyHint(keys: "D", action: FitSession.squarerCornersControl)], minimum: 240)
      }
      FlowKeys(keys: keys)
      ActionRow(actions: actions, perform: perform)
    }
    .foregroundStyle(Palette.paper)
    .fitCard(width: Self.width)
  }

  /// The buttons: Start over and Home.
  var actions: [KeyHint] { session.hud.actions }

  /// The keys listed above the buttons.
  var keys: [KeyHint] {
    let back = KeyHint(keys: "⌫", action: "Back")
    let save =
      session.kind == .hole
      ? (session.confirmingReplace ? "Replace hole file" : "Save hole file")
      : (session.confirmingReplace ? "Replace seed" : (alone ? "Save corners" : "Save seed"))
    return [back, KeyHint(keys: "⏎", action: save)]
  }

  /// The screen corners run alone: their rows, where they save, the goal, and what stays as it was.
  @ViewBuilder private var aloneBody: some View {
    ScreenCornerRows(rows: session.reviewRows.filter { $0.group != nil })
    savesTo
    GoalLines(goal: session.hud.goal, misfits: session.hud.misfits)
    Text(session.reviewStatusLine).font(.system(size: Size.secondary)).secondaryInk()
      .fixedSize(horizontal: false, vertical: true)
  }

  /// Where the Review saves, and what a file already there becomes.
  @ViewBuilder private var savesTo: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(alone ? FitSession.savesScreenCornersAlone : FitSession.savesWithScreenCorners).font(
        .system(size: Size.secondary, weight: .semibold)
      ).secondaryInk()
      Text(session.kind == .hole ? context.holePath : context.seedPath).font(
        .system(size: Size.secondary, design: .monospaced)
      )
      .fixedSize(horizontal: false, vertical: true)
      if session.kind == .hole {
        if session.replacesHoleFile {
          Text("A hole file already there is copied to \(context.holePreviousName) first, after a second ⏎.")
            .font(.system(size: Size.secondary)).secondaryInk().fixedSize(
              horizontal: false, vertical: true)
        }
      } else if session.replacesSeed {
        Text("A seed already there is copied to \(context.previousName) first, after a second ⏎.")
          .font(.system(size: Size.secondary)).secondaryInk().fixedSize(
            horizontal: false, vertical: true)
      }
    }
  }

  /// A whole fit: the outline's picture and values, the screen corners, where it saves, the goal, and what it is worth.
  @ViewBuilder private var outlineBody: some View {
    HStack {
      Spacer()
      if session.kind == .hole { HolePreview(hole: session.hole) } else { OutlinePreview(fit: session.fit) }
      Spacer()
    }
    VStack(spacing: 5) {
      ForEach(Array(session.reviewRows.filter { $0.group == nil }.enumerated()), id: \.offset) { _, row in
        HStack(alignment: .firstTextBaseline) {
          Text(row.label).font(.system(size: Size.secondary)).secondaryInk().frame(
            width: 96, alignment: .leading)
          Text(row.value).font(.system(size: Size.secondary, weight: .semibold)).monospacedDigit().frame(
            width: 84, alignment: .leading)
          Text(row.detail).font(.system(size: Size.secondary)).secondaryInk()
            .fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 0)
        }
      }
    }
    ScreenCornerRows(rows: session.reviewRows.filter { $0.group != nil })
    savesTo
    GoalLines(goal: session.hud.goal, misfits: session.hud.misfits)
    VStack(alignment: .leading, spacing: 3) {
      Text(session.reviewStatusLine).font(.system(size: Size.secondary)).secondaryInk()
        .fixedSize(horizontal: false, vertical: true)
      Text(session.hud.caption).font(.system(size: Size.secondary)).secondaryInk()
    }
  }
}

/// Everything in the window apart from the picture: the HUD or the Review card, placed under the apron.
struct FitRootView: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @ObservedObject var model: FitModel
  let layout: FitLayout

  var body: some View {
    let session = model.session
    let top = layout.hudTop(bottom: session.shapeBottom)
    ZStack(alignment: .top) {
      Color.clear
      // the card at its own height when the window has room for it, else the same card in a scroll view
      ViewThatFits(in: .vertical) {
        card(session)
        ScrollView(.vertical, showsIndicators: false) { card(session) }
      }
      .frame(maxHeight: FitLayout.height - top, alignment: .top)
      .opacity(model.arrowHeld ? 0.4 : 1)
      .animation(CardMotion.dimming(reduceMotion: reduceMotion), value: model.arrowHeld)
      .padding(.top, top)
    }
    .frame(width: FitLayout.width, height: FitLayout.height, alignment: .top)
    .environment(\.notchRadius, session.cardNotchRadius(scale: layout.scale))
    .coordinateSpace(name: "fit")
    .onPreferenceChange(ButtonFramesKey.self) { frames in
      MainActor.assumeIsolated { model.buttonFrames = frames }
    }
  }

  @ViewBuilder private func card(_ session: FitSession) -> some View {
    if session.confirmingCancel {
      QuitCard(perform: model.perform)
    } else if session.stage == .review {
      ReviewCard(session: session, context: model.review, perform: model.perform)
    } else {
      HUDCard(hud: session.hud, perform: model.perform)
    }
  }
}
