// Notched Measure's look: a neutral dark window, the Rigging library's dark palette, violet only for the one primary
// button, capsule buttons 28 pt high.
import AppKit
import NotchFit
import Rigging
import SwiftUI

enum Look {
  private typealias D = RiggingNotched.Dark
  /// The window: the neutral grey the library lacks (146.2), not the library's violet-tinted `surfaceContent`.
  static let window = NotchedColour.window
  /// The tab bar's and the session list's fill, one step lighter than the window (146.2).
  static let rowFill = NotchedColour.rowFill
  /// The fill of the tab showing and of the selected session: the fit's button fill, neutral, under which secondary
  /// text keeps 4.5:1 on the row fill, where the library's selected fill does not (146.3).
  static let selection = Palette.control
  /// Text on the window.
  static let text = D.textPrimary
  /// A note under a control, and a form section's heading.
  static let secondary = D.textSecondary
  /// A text field's prompt, as frame 01 draws it.
  static let prompt = D.textTertiary
  /// The measured contour in an estimate, as frame 08 draws it.
  static let contour = D.textSecondary
  /// The rectangle macOS reports, dashed, behind the contour.
  static let reported = D.textTertiary
  /// A profile's outline in the inspector, and in an estimate the bar and dot of a point of a task other than vernier.
  static let outline = D.stageOutline
  /// Text with no type of its own: the library's body.
  static let body = RiggingNotched.Typography.body
  /// A note: the library's caption.
  static let caption = RiggingNotched.Typography.caption
  /// A heading inside the report and a form section's heading: the library's section.
  static let section = RiggingNotched.Typography.section
  /// A text field's text and prompt: the library's secondary, the 12 pt frame 01 draws.
  static let field = RiggingNotched.Typography.secondary
  /// A text field's fill: the library's raised surface, the faint white fill frame 01 draws.
  static let fieldFill = D.surfaceRaised
  /// A text field's even one-point rim: the library's window line, the rim frame 01 draws round the window and the
  /// field alike.
  static let fieldRim = D.lineWindow
  /// A text field's rim while it has focus: the library's focus colour, one point and even, where macOS's bezel drew
  /// its focus ring.
  static let fieldFocus = D.focus
  /// A text field's height in frame 01.
  static let fieldHeight = 28.0
  /// Ink on the accent.
  static let ink = D.textOnAccent
  /// The primary button and selection.
  static let accent = D.accentFill
  /// A secondary button's fill.
  static let buttonFill = D.btnSecondary
  /// The stage and a screen preview: a screen is black.
  static let stage = D.stageNotch
  /// The pointer beside a stimulus pixel, drawn outside the stimulus.
  static let pointer = D.stageOutline
  /// A failed check and a problem, always beside its word.
  static let failed = D.stateFailed
  /// A capped result, beside its reason.
  static let capped = D.stateDecision
  /// A passed check, beside its word.
  static let passed = D.statePassed
  /// A state dot's diameter: the library's dot (`glyph(state, 'dot')`, 8 px, in its RULES.md), as frame 08 draws it
  /// before a state word.
  static let stateDot = 8.0
  /// A measured point's dot in an estimate: 5 pt across, as frame 08 draws one at every point, so a point shows where
  /// its interval is shorter than the dot.
  static let estimateDot = 5.0
  /// A vernier point's bar and dot in an estimate.
  static let vernier = D.stateRunning
  /// The well of the report's estimate and of the inspector's outline, as frames 08 and 09 draw it: the faint white fill
  /// frame 08 draws under the estimate, as frame 01 draws it under a field, which the field takes from the library's
  /// raised surface.
  static let wellFill = D.surfaceRaised
  /// The well's even one-point rim: the library's window line, as the field's.
  static let wellRim = D.lineWindow
  /// The shortest and the tallest a drawing in a well is: between them its height follows the drawing's aspect, so a
  /// wide contour or outline leaves no empty band under it and a tall one takes no more than the 220 pt the estimate's
  /// plot once always took; at 64 pt a flat contour's corners and bars still read.
  static let wellHeight = 64.0...220.0
  static let buttonHeight = 28.0
  /// A command: the library's code face, in which its rules draw commands.
  static let code = RiggingNotched.Typography.code
  /// A command line's soft fill: the library's code fill.
  static let commandFill = D.codeFill
  /// The Copy chip inside a command line: the library's sunken surface, darker than the line's fill.
  static let copyChip = D.surfaceSunken
  /// A chip's label: the library's label.
  static let chipLabel = RiggingNotched.Typography.label
  /// The Copy chip's height: the library's code line height.
  static let copyChipHeight = 18.0
  /// How far the Copy chip sits inside its command line, alike above, below and at the right: the library's s1.
  static let copyChipInset = RiggingNotched.Space.s1
  /// A command line's height: the chip's and its inset above and below, so the chip sits `copyChipInset` inside the
  /// line on every side.
  static let commandHeight = copyChipHeight + 2 * copyChipInset
}

/// A capsule button 28 pt high: violet with ink text when primary, the library's secondary fill otherwise.
struct LookButtonStyle: ButtonStyle {
  var primary = false
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.system(size: Size.body, weight: .semibold))
      .foregroundStyle(primary ? Look.ink : Look.text)
      .padding(.horizontal, 12).frame(height: Look.buttonHeight)
      .background(Capsule(style: .continuous).fill(primary ? Look.accent : Look.buttonFill))
      .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
  }
}

/// The names of the buttons that open a file, a panel or a viewer: short verbs, none ending in an ellipsis. A name
/// that says less than the button's old one keeps the old one, without its ellipsis, as help text.
enum ButtonName: CaseIterable {
  case importSeed, probeFile, showTarget, exportLogs, exportProfile, openProfile, chooseInFinder

  /// What the button says.
  var title: String {
    switch self {
    case .importSeed: "Import seed"
    case .probeFile: "Probe a file"
    case .showTarget: "Show target"
    case .exportLogs: "Export logs"
    case .exportProfile: "Export profile"
    case .openProfile: "Open profile"
    case .chooseInFinder: "Choose in Finder"
    }
  }

  /// The button's help text; nil when its name says all its old one did.
  var help: String? {
    switch self {
    case .importSeed: "Import a row-mask file as seed"
    case .probeFile: "Probe from a row-mask file"
    case .showTarget: "Show camera target"
    default: nil
    }
  }
}

/// One button in a `ButtonRow`: its label, its help text, whether it can act now, and what it does.
struct RowButton {
  let title: String
  var help: String?
  var enabled = true
  let action: @MainActor () -> Void

  init(_ title: String, help: String? = nil, enabled: Bool = true, action: @escaping @MainActor () -> Void) {
    self.title = title
    self.help = help
    self.enabled = enabled
    self.action = action
  }

  /// A button named from the name table, with its help text.
  init(_ name: ButtonName, enabled: Bool = true, action: @escaping @MainActor () -> Void) {
    self.init(name.title, help: name.help, enabled: enabled, action: action)
  }
}

/// Buttons on their own row at the right, as frames 01 and 08 draw them: the others in order, then the primary, the
/// rightmost. While `busy`, a small spinner sits just left of them.
struct ButtonRow: View {
  var buttons: [RowButton] = []
  var primary: RowButton?
  /// Whether work a button started is under way.
  var busy = false

  var body: some View {
    HStack(spacing: RiggingNotched.Space.s3) {
      Spacer(minLength: 0)
      if busy { ProgressView().controlSize(.small) }
      ForEach(Array(buttons.enumerated()), id: \.offset) { _, button in
        Button(button.title, action: button.action).disabled(!button.enabled).modifier(HelpText(text: button.help))
      }
      if let primary {
        Button(primary.title, action: primary.action).primaryAction().disabled(!primary.enabled)
          .modifier(HelpText(text: primary.help))
      }
    }
  }
}

/// A button's help text, shown when the pointer rests on it; none when `text` is nil.
struct HelpText: ViewModifier {
  let text: String?

  func body(content: Content) -> some View {
    if let text { content.help(text) } else { content }
  }
}

/// A row that shows or hides what is under it, drawn in the library's values in place of macOS's triangle: a chevron
/// in the secondary text colour, pointing right when closed and down when open, then the label. The whole row is the
/// control, and tells VoiceOver whether it is expanded or collapsed, as macOS's triangle does; what is under it sits a
/// line's spacing below.
struct LookDisclosureStyle: DisclosureGroupStyle {
  func makeBody(configuration: Configuration) -> some View {
    VStack(alignment: .leading, spacing: RiggingNotched.Space.s2) {
      Button {
        configuration.isExpanded.toggle()
      } label: {
        HStack(alignment: .firstTextBaseline, spacing: RiggingNotched.Space.s2) {
          Image(systemName: configuration.isExpanded ? "chevron.down" : "chevron.right")
            .font(Look.caption).foregroundStyle(Look.secondary)
            // as wide open as closed, so the label stays put
            .frame(width: RiggingNotched.Space.s3)
          configuration.label
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityValue(configuration.isExpanded ? "Expanded" : "Collapsed")
      if configuration.isExpanded { configuration.content }
    }
  }
}

/// A form section's heading, as frame 01 draws it: the library's section type in its secondary text colour, never the
/// system's bold.
struct SectionTitle: View {
  let title: String

  init(_ title: String) { self.title = title }

  var body: some View { Text(title).font(Look.section).foregroundStyle(Look.secondary) }
}

/// A line that starts with a state word, as frame 08 draws a report's capped lines and checks: a dot and the word in
/// the state's colour (R5), then the rest in the secondary text colour. It reads as one string, the word then the
/// rest; the dot is drawn, not a character.
struct StateLine: View {
  let word: String
  let rest: String
  let colour: Color

  /// What a person reads.
  var text: String { word + rest }

  var body: some View {
    StateWord(
      colour: colour, text: Text("\(Text(word).foregroundStyle(colour))\(Text(rest).foregroundStyle(Look.secondary))"))
  }
}

/// A state's dot and word, in the state's colour, for a column of states with their sentences beside them; a
/// `StateLine` is one with the rest of its line after the word.
struct StateWord: View {
  let colour: Color
  /// The word, and in a `StateLine` the rest of the line after it, each in its own colour.
  let text: Text

  init(word: String, colour: Color) { self.init(colour: colour, text: Text(word).foregroundStyle(colour)) }

  init(colour: Color, text: Text) {
    self.colour = colour
    self.text = text
  }

  var body: some View {
    // the dot's bottom on the first line's baseline and 6 pt from the word, as frame 08 sets it
    HStack(alignment: .firstTextBaseline, spacing: 6) {
      Circle().fill(colour).frame(width: Look.stateDot, height: Look.stateDot)
      text
    }
  }
}

/// A command on one line in the library's code face on its code fill, sized to the text so it reads as a line of code
/// rather than a button: selectable, middle-truncated before a Copy chip at its trailing edge that shows while the
/// pointer is over it. The chip's space is kept when it is hidden, so the text never runs under it. The chip is the one
/// button outside a `ButtonRow` (docs/design/rules.md). The line is `Look.commandHeight` high with the text centred in
/// it, so the chip sits `Look.copyChipInset` inside it above, below and at the right. `hovered` starts it as under the
/// pointer, for a snapshot.
struct CommandBlock: View {
  let command: String
  @State private var hovered: Bool

  init(command: String, hovered: Bool = false) {
    self.command = command
    _hovered = State(initialValue: hovered)
  }

  var body: some View {
    HStack(spacing: RiggingNotched.Space.s2) {
      Text(command).font(Look.code)
        .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
      Button {
        copyText(command, to: .general)
      } label: {
        Text("Copy").font(Look.chipLabel).foregroundStyle(Look.text)
          .padding(.horizontal, RiggingNotched.Space.s2).frame(height: Look.copyChipHeight)
          .background(Capsule(style: .continuous).fill(Look.copyChip))
      }
      .buttonStyle(.plain).fixedSize().opacity(hovered ? 1 : 0).allowsHitTesting(hovered)
    }
    .padding(.leading, RiggingNotched.Space.s2).padding(.trailing, Look.copyChipInset).frame(height: Look.commandHeight)
    .background(RoundedRectangle(cornerRadius: RiggingNotched.Radius.code, style: .continuous).fill(Look.commandFill))
    .onHover { hovered = $0 }
  }
}

/// Puts `text` on `pasteboard` as plain text in place of what it held; false when the pasteboard refuses it.
@discardableResult func copyText(_ text: String, to pasteboard: NSPasteboard) -> Bool {
  pasteboard.clearContents()
  return pasteboard.setString(text, forType: .string)
}

extension View {
  /// The neutral window colour under the whole window, the library's body type for text with none of its own, the
  /// look's buttons, and the card's ink, lifted under Increase Contrast. Nothing is tinted: the accent is the one
  /// primary button's fill, never a control's tint or a selection's (146.3). The content is dark wherever it is drawn,
  /// and its window is dark with it: title bar, sheets and menus, whatever the system's appearance.
  func measureLook() -> some View {
    self
      .font(Look.body)
      .buttonStyle(LookButtonStyle())
      .foregroundStyle(Look.text)
      .systemInk()
      .scrollContentBackground(.hidden)
      .background(Look.window)
      .environment(\.colorScheme, .dark)
      .preferredColorScheme(.dark)
  }

  /// The primary action: violet.
  func primaryAction() -> some View { buttonStyle(LookButtonStyle(primary: true)) }

  /// A text field drawn in the library's values (`LookField`), in place of the system's bezel.
  func lookField() -> some View { modifier(LookField()) }
}

/// A text field drawn in the library's values, as frame 01 draws it, in place of the system's bezel: the library's
/// fill, an even one-point rim and the row radius, its text in the library's secondary type. While the field has
/// focus its rim is the library's focus colour, so a person sees where typing goes.
struct LookField: ViewModifier {
  @FocusState private var focused: Bool

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: RiggingNotched.Radius.row, style: .continuous)
    content
      .textFieldStyle(.plain)
      .focused($focused)
      .font(Look.field)
      .padding(.horizontal, RiggingNotched.Space.s2)
      .frame(height: Look.fieldHeight)
      .background(shape.fill(Look.fieldFill))
      .overlay(shape.strokeBorder(focused ? Look.fieldFocus : Look.fieldRim, lineWidth: 1))
  }
}
