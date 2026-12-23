// The HUD and the Review card, in SwiftUI. Always dark, with a hairline border and a soft shadow, so they read the
// same over a light or a dark menu bar and wallpaper.
import NotchFitCore
import NotchedCore
import SwiftUI

/// The HUD's names for the design tokens in docs/design/tokens.json.
enum Palette {
  /// Amber: the primary button, selection, and measurement lines (Mimeo's token; the name stays).
  static let gold = Token.gold
  /// The dots' colour.
  static let ring = Token.ring
  /// The HUD surface.
  static let card = Token.card
  /// Paper: text on the HUD.
  static let paper = Token.paper
  /// Ink: text on paper and on amber.
  static let ink = Token.card
  /// The HUD's border.
  static let hairline = Token.hairline
  static let secondary = Token.secondary
  /// A tag's text on its amber fill.
  static let tagText = Token.tagText
  /// A card's corner radius floating under the menu bar; 26 is for a card hanging from the notch.
  static let cardCorner = Token.Radius.card
  static let slack = Token.slack
}

/// The dark card every fitting screen sits on.
struct CardBackground: ViewModifier {
  func body(content: Content) -> some View {
    content
      .background(RoundedRectangle(cornerRadius: Palette.cardCorner, style: .continuous).fill(Palette.card))
      .overlay(
        RoundedRectangle(cornerRadius: Palette.cardCorner, style: .continuous)
          .strokeBorder(Palette.hairline, lineWidth: 1)
      )
      .shadow(color: Token.shadow, radius: 14, y: 6)
      .environment(\.colorScheme, .dark)
  }
}

extension View {
  func fitCard() -> some View { modifier(CardBackground()) }
}

/// The goal sentence and one line per misfit, the same in the HUD and the Review card.
struct GoalLines: View {
  let goal: String
  let misfits: [String]
  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(goal).font(.system(size: Token.Size.body, weight: .semibold)).foregroundStyle(Palette.paper)
        .fixedSize(horizontal: false, vertical: true)
      ForEach(Array(misfits.enumerated()), id: \.offset) { _, line in
        Text(line).font(.system(size: Token.Size.body)).foregroundStyle(Palette.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

struct StageStrip: View {
  let stages: [StageStep]
  var body: some View {
    HStack(spacing: 6) {
      ForEach(stages, id: \.number) { s in
        HStack(spacing: 5) {
          ZStack {
            Circle().fill(s.state == .current ? Palette.gold : (s.state == .done ? Token.doneFill : Token.chipFill))
            if s.state == .done {
              Image(systemName: "checkmark").font(.system(size: Token.Size.glyph, weight: .bold)).foregroundStyle(
                Token.onAccent)
            } else {
              Text("\(s.number)").font(.system(size: Token.Size.tag, weight: .bold))
                .foregroundStyle(s.state == .current ? Palette.ink : Palette.secondary)
            }
          }
          .frame(width: 16, height: 16)
          Text(s.title).font(.system(size: Token.Size.label, weight: s.state == .current ? .semibold : .regular))
            .foregroundStyle(s.state == .current ? Token.onAccent : Palette.secondary)
            .lineLimit(1).fixedSize(horizontal: true, vertical: false)
        }
        if s.number < stages.count { Spacer(minLength: 2) }
      }
    }
  }
}

struct KeyCap: View {
  let keys: String
  var body: some View {
    Text(keys).font(.system(size: Token.Size.label, weight: .semibold, design: .rounded)).foregroundStyle(Palette.paper)
      .padding(.horizontal, 6).frame(minWidth: 18, minHeight: 18, maxHeight: 18)
      .background(RoundedRectangle(cornerRadius: Token.Radius.keycap, style: .continuous).fill(Token.controlFill))
  }
}

/// The text colour of a screen corner's state word; the word itself always sits beside it (R5).
private func cornerStateColour(_ state: ScreenCornerState) -> Color {
  switch state {
  case .fitting: Palette.gold
  case .fitted, .fromMacOS: Palette.paper
  case .next, .waiting, .square, .notMeasured: Palette.secondary
  }
}

/// The four screen corners in tracing order, each a name and its state word on a chip fill; the selected one carries a
/// thin gold rule (R6).
struct CornerChips: View {
  let chips: [CornerChip]
  var body: some View {
    HStack(spacing: 6) {
      ForEach(chips, id: \.id) { chip in
        VStack(spacing: 1) {
          Text(chip.name).font(.system(size: Token.Size.label, weight: chip.selected ? .semibold : .regular))
            .foregroundStyle(chip.selected ? Palette.paper : Palette.secondary)
          Text(chip.state).font(.system(size: Token.Size.label, weight: .semibold))
            .foregroundStyle(cornerStateColour(chip.status))
        }
        .frame(maxWidth: .infinity).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: Token.Radius.control, style: .continuous).fill(Token.chipFill))
        .overlay(alignment: .bottom) {
          if chip.selected { Rectangle().fill(Palette.gold).frame(height: 2).padding(.horizontal, 8) }
        }
      }
    }
  }
}

/// The corner's name and place with a small map of the screen, that corner marked, at the row's other end; then the
/// magnified crop of the panel at that corner with its caption right under it. All of it is as wide as the crop.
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
        Text(title).font(.system(size: Token.Size.body, weight: .semibold))
        Spacer(minLength: 0)
        ScreenMap(corner: inset.id, squareCorners: Set(chips.filter { $0.status == .square }.map(\.id)))
      }
      VStack(alignment: .leading, spacing: Self.captionGap) {
        ScreenCornerInsetView(inset: inset)
        Text(caption).font(.system(size: Token.Size.label)).foregroundStyle(Palette.secondary)
      }
    }
    .frame(width: ScreenCornerInsetView.size.width, alignment: .leading)
  }
}

/// A fixed crop of the panel at the active corner, 8 times its size on the screen: one square per panel px. A drawing
/// of the line being fitted, not a view of the panel: the gold squares are the px the curve lights, grey is the side
/// the curve takes as glass, black the side it takes as bezel, and the two screen edges run as lines where the crop
/// reaches them. It looks right at every nudge, so the fit is read on the panel's own corner.
struct ScreenCornerInsetView: View {
  let inset: ScreenCornerInset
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
      context.fill(glass, with: .color(Token.screenGrey))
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
      context.stroke(edges, with: .color(Palette.secondary), lineWidth: 1)
      for dot in inset.dots {
        context.fill(
          Path(CGRect(x: (dot.x - Double(crop.x)) * k, y: (dot.y - Double(crop.y)) * k, width: k, height: k)),
          with: .color(Palette.gold))
      }
    }
    .frame(width: Self.size.width, height: Self.size.height)
    .background(RoundedRectangle(cornerRadius: Token.Radius.preview).fill(Token.stage))
    .clipShape(RoundedRectangle(cornerRadius: Token.Radius.preview))
  }
}

/// The screen as a small rectangle with one corner marked; a corner macOS reports square is drawn square. Small enough
/// to share the corner title's row, with the marker whole inside it.
struct ScreenMap: View {
  let corner: ScreenCornerID
  /// The corners that are square.
  var squareCorners: Set<ScreenCornerID> = []
  nonisolated static let size = CGSize(width: 34, height: 24)
  /// The marker's radius, and the room the screen keeps from the map's edges so the marker stays inside them.
  nonisolated static let markerRadius = 3.0

  var body: some View {
    let marker = Self.markerRadius
    Canvas { context, size in
      let screen = CGRect(origin: .zero, size: size).insetBy(dx: marker, dy: marker)
      func radius(_ id: ScreenCornerID) -> Double { squareCorners.contains(id) ? 0 : Token.Radius.preview / 2 }
      context.stroke(
        Self.outline(
          screen, topLeft: radius(.topLeft), topRight: radius(.topRight), bottomRight: radius(.bottomRight),
          bottomLeft: radius(.bottomLeft)), with: .color(Palette.secondary), lineWidth: 1)
      let x = corner == .topLeft || corner == .bottomLeft ? screen.minX : screen.maxX
      let y = corner == .topLeft || corner == .topRight ? screen.minY : screen.maxY
      context.fill(
        Path(ellipseIn: CGRect(x: x - marker, y: y - marker, width: 2 * marker, height: 2 * marker)),
        with: .color(Palette.gold))
    }
    .frame(width: Self.size.width, height: Self.size.height)
    .background(RoundedRectangle(cornerRadius: Token.Radius.preview).fill(Token.stage))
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
  case "⏎": return .lock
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
        .background(
          GeometryReader { proxy in
            Color.clear.preference(key: ButtonFramesKey.self, value: [proxy.frame(in: .named("fit"))])
          })
      }
    }
  }
}

/// What Esc opens: the question, and Start over, Quit, and Keep fitting.
struct QuitCard: View {
  var perform: (FitKey) -> Void = { _ in }
  static let width = HUDCard.width

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(FitSession.quitQuestion).font(.system(size: Token.Size.title, weight: .semibold))
      Text(FitSession.quitNote).font(.system(size: Token.Size.body)).foregroundStyle(Palette.secondary)
        .fixedSize(horizontal: false, vertical: true)
      ActionRow(actions: FitSession.quitActions, perform: perform)
    }
    .foregroundStyle(Palette.paper)
    .padding(16)
    .frame(width: Self.width, alignment: .leading)
    .fitCard()
  }
}

struct HUDCard: View {
  let hud: HUDContent
  var perform: (FitKey) -> Void = { _ in }
  static let width = 448.0

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      StageStrip(stages: hud.stages)
      Divider().overlay(Palette.hairline)
      VStack(alignment: .leading, spacing: 3) {
        Text("TARGET").font(.system(size: Token.Size.tag, weight: .semibold)).tracking(0.8).foregroundStyle(
          Palette.secondary)
        HStack(alignment: .firstTextBaseline) {
          Text(hud.target).font(.system(size: Token.Size.title, weight: .semibold))
          Spacer()
          Text(hud.value).font(.system(size: Token.Size.figure, weight: .bold, design: .rounded)).monospacedDigit()
            .foregroundStyle(Palette.gold)
        }
        Text(hud.detail).font(.system(size: Token.Size.body)).foregroundStyle(Palette.secondary).monospacedDigit()
          .fixedSize(horizontal: false, vertical: true)
      }
      if let inset = hud.inset {
        GoalLines(goal: hud.goal, misfits: hud.misfits)
        ScreenCornerPanel(title: hud.cornerTitle, inset: inset, chips: hud.cornerChips)
        if let help = hud.help {
          Text(help).font(.system(size: Token.Size.body)).foregroundStyle(Palette.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        CornerChips(chips: hud.cornerChips)
      }
      if hud.inset == nil {
        HStack(spacing: 6) {
          ForEach(Array(hud.chips.enumerated()), id: \.offset) { _, chip in
            Text(chip.title).font(.system(size: Token.Size.label, weight: chip.selected ? .semibold : .regular))
              .foregroundStyle(chip.selected ? Palette.ink : Palette.secondary)
              .padding(.horizontal, 8).padding(.vertical, 2)
              .background(Capsule().fill(chip.selected ? Palette.ring : Token.chipFill))
          }
          Spacer()
          Text(hud.step).font(.system(size: Token.Size.label, weight: .medium)).foregroundStyle(Palette.paper)
            .monospacedDigit()
        }
        GoalLines(goal: hud.goal, misfits: hud.misfits)
        Text(hud.pointerHint).font(.system(size: Token.Size.body)).foregroundStyle(Palette.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      FlowKeys(keys: hud.keys)
      if let notice = hud.notice {
        Text(notice).font(.system(size: Token.Size.notice, weight: .semibold)).foregroundStyle(Palette.tagText)
          .fixedSize(horizontal: false, vertical: true)
          .padding(8).frame(maxWidth: .infinity, alignment: .leading)
          .background(RoundedRectangle(cornerRadius: Token.Radius.control, style: .continuous).fill(Token.noticeFill))
      }
      if !hud.caption.isEmpty {
        Text(hud.caption).font(.system(size: Token.Size.body)).foregroundStyle(Palette.secondary)
      }
      ActionRow(actions: hud.actions, perform: perform)
    }
    .foregroundStyle(Palette.paper)
    .padding(16)
    .frame(width: Self.width, alignment: .leading)
    .fitCard()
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
          Text(k.action).font(.system(size: Token.Size.body)).foregroundStyle(Palette.secondary)
        }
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
        context.fill(Path(CGRect(origin: origin, size: CGSize(width: k, height: k))), with: .color(Palette.ring))
      }
      var centre = Path()
      centre.move(to: p(fit.centre, -4))
      centre.addLine(to: p(fit.centre, fit.depth + 6))
      context.stroke(
        centre, with: .color(Token.centreLine), style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
    }
    .frame(width: size.width, height: size.height)
    .background(RoundedRectangle(cornerRadius: Token.Radius.preview).fill(Token.stage))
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
        context.fill(Path(CGRect(origin: origin, size: CGSize(width: k, height: k))), with: .color(Palette.ring))
      }
    }
    .frame(width: size.width, height: size.height)
    .background(RoundedRectangle(cornerRadius: Token.Radius.preview).fill(Token.stage))
  }
}

/// The Review's screen corners under their heading: one row each of corner, shape, and state chip, then the back line.
struct ScreenCornerRows: View {
  let rows: [ReviewRow]
  var body: some View {
    if let group = rows.first?.group {
      let corners = rows.filter { $0.corner != nil }
      VStack(alignment: .leading, spacing: 5) {
        Text(group.uppercased()).font(.system(size: Token.Size.tag, weight: .semibold)).tracking(0.8)
          .foregroundStyle(Palette.secondary)
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
          ForEach(corners, id: \.label) { row in
            GridRow {
              Text(row.corner?.name ?? row.label).font(.system(size: Token.Size.body))
                .foregroundStyle(Palette.secondary)
              Text(row.value).font(.system(size: Token.Size.row, weight: .semibold)).monospacedDigit()
              Text(row.cornerState == .square ? "square" : row.detail)
                .font(.system(size: Token.Size.label, weight: .semibold)).foregroundStyle(Palette.paper)
                .fixedSize().padding(.horizontal, 8).padding(.vertical, 2).background(
                  Capsule().fill(Token.chipFill))
            }
          }
        }
        if let back = rows.first(where: { $0.corner == nil }) {
          Text(back.detail).font(.system(size: Token.Size.body)).foregroundStyle(Palette.secondary)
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

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      StageStrip(stages: session.hud.stages)
      Divider().overlay(Palette.hairline)
      HStack {
        Text("Review outline").font(.system(size: Token.Size.title, weight: .semibold))
        Spacer()
        Text(session.kind == .hole ? "Hole file · Hand fit" : "Seed · Hand fit").font(
          .system(size: Token.Size.body, weight: .semibold)
        ).foregroundStyle(Palette.ring)
      }
      Text(context.display).font(.system(size: Token.Size.body)).foregroundStyle(Palette.secondary)
      HStack {
        Spacer()
        if session.kind == .hole { HolePreview(hole: session.hole) } else { OutlinePreview(fit: session.fit) }
        Spacer()
      }
      VStack(spacing: 5) {
        ForEach(Array(session.reviewRows.filter { $0.group == nil }.enumerated()), id: \.offset) { _, row in
          HStack(alignment: .firstTextBaseline) {
            Text(row.label).font(.system(size: Token.Size.body)).foregroundStyle(Palette.secondary).frame(
              width: 96, alignment: .leading)
            Text(row.value).font(.system(size: Token.Size.row, weight: .semibold)).monospacedDigit().frame(
              width: 84, alignment: .leading)
            Text(row.detail).font(.system(size: Token.Size.body)).foregroundStyle(Palette.secondary)
              .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
          }
        }
      }
      ScreenCornerRows(rows: session.reviewRows.filter { $0.group != nil })
      VStack(alignment: .leading, spacing: 3) {
        Text("Saves to").font(.system(size: Token.Size.body, weight: .semibold)).foregroundStyle(Palette.secondary)
        Text(session.kind == .hole ? context.holePath : context.seedPath).font(
          .system(size: Token.Size.body, design: .monospaced)
        )
        .fixedSize(horizontal: false, vertical: true)
        if session.kind == .hole {
          if session.replacesHoleFile {
            Text("A hole file already there is copied to \(context.holePreviousName) first, after a second ⏎.")
              .font(.system(size: Token.Size.body)).foregroundStyle(Palette.secondary).fixedSize(
                horizontal: false, vertical: true)
          }
        } else if session.replacesSeed {
          Text("A seed already there is copied to \(context.previousName) first, after a second ⏎.")
            .font(.system(size: Token.Size.body)).foregroundStyle(Palette.secondary).fixedSize(
              horizontal: false, vertical: true)
        }
      }
      GoalLines(goal: session.hud.goal, misfits: session.hud.misfits)
      VStack(alignment: .leading, spacing: 3) {
        Text(session.reviewStatusLine).font(.system(size: Token.Size.body)).foregroundStyle(Palette.secondary)
          .fixedSize(horizontal: false, vertical: true)
        Text(session.hud.caption).font(.system(size: Token.Size.body)).foregroundStyle(Palette.secondary)
      }
      if let notice = session.hud.notice {
        Text(notice).font(.system(size: Token.Size.body, weight: .semibold)).foregroundStyle(Palette.tagText)
          .fixedSize(horizontal: false, vertical: true)
          .padding(8).frame(maxWidth: .infinity, alignment: .leading)
          .background(RoundedRectangle(cornerRadius: Token.Radius.control, style: .continuous).fill(Token.noticeFill))
      }
      if session.kind == .notch, !session.startedFromOutline {
        // optional, so on its own line and apart from the keys that carry on
        FlowKeys(keys: [KeyHint(keys: "D", action: FitSession.squarerCornersControl)], minimum: 240)
      }
      FlowKeys(
        keys: [
          KeyHint(keys: "⌫", action: "Back"),
          KeyHint(
            keys: "⏎",
            action: session.kind == .hole
              ? (session.confirmingReplace ? "Replace hole file" : "Save hole file")
              : (session.confirmingReplace ? "Replace seed" : "Save seed")),
        ])
      ActionRow(actions: FitSession.actions, perform: perform)
    }
    .foregroundStyle(Palette.paper)
    .padding(16)
    .frame(width: Self.width, alignment: .leading)
    .fitCard()
  }
}

/// Everything in the window apart from the picture: the HUD or the Review card, placed under the apron.
struct FitRootView: View {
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
      .animation(.easeOut(duration: 0.12), value: model.arrowHeld)
      .padding(.top, top)
    }
    .frame(width: FitLayout.width, height: FitLayout.height, alignment: .top)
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
