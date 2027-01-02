// The hole's HUD, the Review card of a hole and of the screen corners run alone, the quit card, and the window's root
// that picks the card. Always dark: black with an even ring, so they read the same over a light or a dark menu bar and
// wallpaper. A notch step's card and Save are in StepCards.swift.
import NotchFitCore
import NotchedCore
import Rigging
import SwiftUI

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

extension View {
  /// The even one-point rim of a preview's well, drawn inside its edge: the well is black on a black card. A preview
  /// rounds by `Radius.card`.
  public func wellRim(radius: Double = RiggingNotched.Radius.card) -> some View { modifier(WellRim(radius: radius)) }
}

private struct WellRim: ViewModifier {
  let radius: Double
  @Environment(\.ink) private var ink
  func body(content: Content) -> some View {
    content.overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(ink.rule, lineWidth: 1))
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

/// A caption above a group of rows, such as the HUD's "TARGET" and the Review's "SCREEN CORNERS".
public struct GroupHeading: View {
  let text: String
  public init(_ text: String) { self.text = text }
  public var body: some View {
    Text(text.uppercased()).font(.system(size: Size.caption, weight: .semibold)).tracking(0.8)
      .secondaryInk()
  }
}

/// The key a button stands for: pressing it does what the key does.
func fitKey(for hint: KeyHint) -> FitKey {
  switch hint.keys {
  case "R": return .startOver
  case "esc": return .escape
  case "⌫": return .back
  case "F": return .finder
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

extension View {
  /// Reports this button's frame in the fit window (`ButtonFramesKey`), so a click on it goes to it.
  func buttonFrame() -> some View {
    background(
      GeometryReader { proxy in
        Color.clear.preference(key: ButtonFramesKey.self, value: [proxy.frame(in: .named("fit"))])
      })
  }
}

/// The buttons on their own row, bottom right, with their keys; the rightmost is the primary one.
struct ActionRow: View {
  let actions: [KeyHint]
  var perform: (FitKey) -> Void = { _ in }

  var body: some View {
    HStack(spacing: 8) {
      Spacer(minLength: 0)
      ForEach(Array(actions.enumerated()), id: \.offset) { index, hint in
        KeyButton(hint: hint, primary: index == actions.count - 1, perform: perform)
      }
    }
  }
}

/// A fit card's button: the word, and the keycap of the key it presses. Every button of a fit card is one, so a click
/// does what its key does.
struct KeyButton: View {
  let hint: KeyHint
  var primary = false
  var perform: (FitKey) -> Void = { _ in }

  /// What a click does: the key its keycap names.
  func press() { perform(fitKey(for: hint)) }

  var body: some View {
    Button(action: press) { Text(hint.action) }
      .buttonStyle(CardButtonStyle(primary: primary, keys: hint.keys))
      .accessibilityLabel(hint.action).accessibilityHint("Key \(SpokenKey.label(hint.keys))")
      .buttonFrame()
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
      FitStepRow(steps: hud.stages)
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
      HStack(spacing: 6) {
        ForEach(Array(hud.chips.enumerated()), id: \.offset) { _, chip in ChoiceChip(chip: chip) }
        Spacer()
        Text(hud.step).font(.system(size: Size.caption, weight: .medium)).foregroundStyle(Palette.paper)
          .monospacedDigit()
      }
      GoalLines(goal: hud.goal, misfits: hud.misfits)
      Text(hud.pointerHint).font(.system(size: Size.secondary)).secondaryInk()
        .fixedSize(horizontal: false, vertical: true)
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
    .background(RoundedRectangle(cornerRadius: RiggingNotched.Radius.card).fill(Palette.stage))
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

/// The Review of a hole fit and of the screen corners run alone, whose cards are #147's; a whole notch fit's Review is
/// `SaveCardView`.
struct ReviewCard: View {
  let session: FitSession
  let context: ReviewContext
  var perform: (FitKey) -> Void = { _ in }
  static let width = 520.0
  /// The screen corners run alone, which save into the seed and change nothing else.
  private var alone: Bool { session.screenCornersAlone }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      FitStepRow(steps: session.hud.stages)
      CardRule()
      HStack {
        Text(alone ? "Review screen corners" : "Review outline").font(.system(size: Size.heading, weight: .semibold))
        Spacer()
        Text(alone ? "Seed · Corners" : "Hole file · Hand fit").font(
          .system(size: Size.secondary, weight: .semibold)
        ).foregroundStyle(Palette.accent)
      }
      Text(context.display).font(.system(size: Size.secondary)).secondaryInk()
      if alone {
        aloneBody
      } else {
        holeBody
      }
      if let notice = session.hud.notice {
        Text(notice).font(.system(size: Size.secondary, weight: .semibold)).foregroundStyle(Palette.tagText)
          .fixedSize(horizontal: false, vertical: true)
          .padding(8).frame(maxWidth: .infinity, alignment: .leading)
          .background(
            RoundedRectangle(cornerRadius: RiggingNotched.Radius.chip, style: .continuous).fill(Palette.noticeFill))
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
      : (session.confirmingReplace ? "Replace seed" : "Save corners")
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

  /// A hole fit: the hole's picture and values, where it saves, the goal, and what it is worth.
  @ViewBuilder private var holeBody: some View {
    HStack {
      Spacer()
      HolePreview(hole: session.hole)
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
    savesTo
    GoalLines(goal: session.hud.goal, misfits: session.hud.misfits)
    VStack(alignment: .leading, spacing: 3) {
      Text(session.reviewStatusLine).font(.system(size: Size.secondary)).secondaryInk()
        .fixedSize(horizontal: false, vertical: true)
      Text(session.hud.caption).font(.system(size: Size.secondary)).secondaryInk()
    }
  }
}

/// Everything in the window apart from the picture: the card of the step, placed under the apron.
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
    FitCard(
      session: session, review: model.review, disclosureOpen: model.disclosureOpen,
      toggle: { model.disclosureOpen.toggle() }, perform: model.perform)
  }
}

/// Which card the window shows for a session.
enum FitCardKind: Equatable {
  /// The card Esc opens.
  case quit
  /// A whole notch fit's Save.
  case save(SaveCard)
  /// A part of the Notch step, or a pair of screen corners.
  case step(StepCard)
  /// The Review of a hole fit or of the screen corners run alone (#147's).
  case review
  /// The hole's HUD (#147's).
  case hud

  init(_ session: FitSession) {
    if session.confirmingCancel {
      self = .quit
    } else if let save = session.saveCard {
      self = .save(save)
    } else if let step = session.stepCard {
      self = .step(step)
    } else {
      self = session.stage == .review ? .review : .hud
    }
  }
}

/// The card of a session: the quit card while it asks; else a whole notch fit's Save, a notch part's or a screen corner
/// pair's card; else the hole's HUD, and the Review of a hole and of the screen corners run alone.
struct FitCard: View {
  let session: FitSession
  let review: ReviewContext
  var disclosureOpen = false
  var toggle: () -> Void = {}
  var perform: (FitKey) -> Void = { _ in }

  var body: some View {
    switch FitCardKind(session) {
    case .quit: QuitCard(perform: perform)
    case .save(let card):
      SaveCardView(
        card: card, path: review.seedPath, detailsOpen: disclosureOpen, toggle: toggle, perform: perform)
    case .step(let card): StepCardView(card: card, moreOpen: disclosureOpen, toggle: toggle, perform: perform)
    case .review: ReviewCard(session: session, context: review, perform: perform)
    case .hud: HUDCard(hud: session.hud, perform: perform)
    }
  }
}
