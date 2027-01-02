// The Measure tab as one card, drawn with the fit's parts (254.5): ready to start, the notch still to fit, a display
// problem, More, a session waiting between blocks or offered to carry on, and a session running. What the card shows
// is worked out from the model in `MeasureCardState`, so a test reads the same buttons and words the view draws.
import AppKit
import NotchFit
import NotchedCore
import NotchedMac
import Rigging
import SwiftUI

/// What a button of the Measure card does.
enum MeasureAction: Equatable, Sendable {
  case start, fitNotch, checkAgain, openSettings, continueSession, carryOn, startOver
  case more, back, runProbe, probeFile, importSeed, showTarget
  case fitAgain, changeGlass, changeObserver

  /// What the button that fixes `problem` does (254.13): open Displays settings, or check again.
  static func fixing(_ problem: DisplayProblem) -> MeasureAction {
    problem.fix == .openSettings ? .openSettings : .checkAgain
  }
}

/// A chip as the Measure card draws it (`Chip`).
struct MeasureChip: Equatable {
  var text: String
  var icon: Mark?
  var tint: ChipTint
  var spinning = false

  /// The display's chip for `check`: Checking with the cyan ring, turning unless `reduceMotion`; Display ready, or
  /// Ready in its row (`inRow`), with the green tick; the problem's word with the red cross.
  static func display(_ check: DisplayCheck, inRow: Bool = false, reduceMotion: Bool) -> MeasureChip {
    switch check {
    case .checking: MeasureChip(text: "Checking", icon: .ring, tint: .display, spinning: !reduceMotion)
    case .ready: MeasureChip(text: inRow ? "Ready" : "Display ready", icon: .tick, tint: .passed)
    case .problem(let p): problem(p)
    }
  }

  /// A display problem's chip: its word with the red cross.
  static func problem(_ problem: DisplayProblem) -> MeasureChip {
    MeasureChip(text: problem.chip, icon: .cross, tint: .failed)
  }

  /// The outline's chip: where the seed came from (254.12), Hand fit in the fit line's yellow, any other method grey,
  /// each with a tick; with no seed, Not fitted with the ring.
  static func outline(_ seed: Profile?) -> MeasureChip {
    guard let seed else { return MeasureChip(text: "Not fitted", icon: .ring, tint: .unselected) }
    switch seed.measurements.first?.method {
    case .handFit: return MeasureChip(text: "Hand fit", icon: .tick, tint: .handFit)
    case .probe: return MeasureChip(text: "Probe", icon: .tick, tint: .plain)
    case .rowMask: return MeasureChip(text: "Imported", icon: .tick, tint: .plain)
    default: return MeasureChip(text: "Saved fit", icon: .tick, tint: .plain)
    }
  }

  /// The glass's chip: Glossy or Nano-texture, in the glass's pink, with a tick.
  static func glass(_ glass: CoverGlass) -> MeasureChip {
    MeasureChip(text: glass == .nanoTexture ? "Nano-texture" : "Glossy", icon: .tick, tint: .glass)
  }

  /// A grey tag at the title's right: Optional, Between blocks.
  static func tag(_ text: String) -> MeasureChip { MeasureChip(text: text, tint: .unselected) }
}

/// A fill inside the card: a line, red when it names a problem and small and grey when it only explains
/// (`explains`), and its buttons at its bottom right.
struct MeasureBox: Equatable {
  var line: String
  var isProblem = false
  var explains = false
  var buttons: [CardButton<MeasureAction>]
}

/// What the Details of the card show.
enum MeasureDetails: Equatable {
  /// Closed.
  case closed
  /// The rows: Display, Outline, Glass, Observer; between blocks, the live estimate (254.8).
  case rows
  /// The Display row's facts alone (254.9).
  case facts
}

/// Everything the Measure card shows, worked out from the model: its title and the chip at the title's right, the
/// chips under it, its line, its fills, a note, whether Details is offered, and the buttons of its bottom row, the
/// filled one Return's. The view draws these and the keyboard reads them, so a key never does what its button does not.
struct MeasureCardState: Equatable {
  /// Which card it is.
  enum Face: Equatable {
    /// A probe, a session or a camera target runs: one line.
    case running
    /// More ways to measure.
    case more
    /// The display check failed, with nothing running.
    case problem(DisplayProblem)
    /// No outline is saved.
    case noOutline
    /// Ready to start.
    case ready
    /// An unfinished session is offered to carry on.
    case carryOn
    /// A session waits between blocks, before block `next`.
    case betweenBlocks(next: Int)
  }

  var face: Face
  var title = "Measure"
  var tag: MeasureChip?
  var chips: [MeasureChip] = []
  var line: String?
  var lineIsProblem = false
  var boxes: [MeasureBox] = []
  var note: String?
  /// Whether the Details row is offered, at the bottom left.
  var offersDetails = false
  /// Back, at the bottom left, on More.
  var back: CardButton<MeasureAction>?
  /// The bottom row's buttons, at the right, the filled one last.
  var buttons: [CardButton<MeasureAction>] = []

  /// Every button the card shows, in its fills and its bottom row, with their keys.
  var allButtons: [CardButton<MeasureAction>] { boxes.flatMap(\.buttons) + (back.map { [$0] } ?? []) + buttons }

  /// The line under the chips on a ready card, closed: how long a session takes and where.
  static let readyLine = "About 90 minutes, in a dark room."
  /// The line under the rows, with Details open.
  static let detailsLine = "About 90 minutes in a dark room, one eye open, 50cm from the screen."
  /// A hole's lines: no session length is measured for a hole.
  static let holeLine = "In a dark room. No session length is measured for a hole yet."
  static let holeDetailsLine =
    "In a dark room, one eye open, 50cm from the screen. No session length is measured for a hole yet."
  static let noOutlineLine = "Fit the notch first."
  static let moreTitle = "More ways to measure"
  static let probeLine = "Run probe: yes or no about a blinking dot. Fitting by hand is quicker."
  static let targetLine = "Show target: a camera session's frames full screen, to photograph."

  /// The card for `model` now: `more` while More is open, `details` as Details is, and the display's chip turning
  /// unless `reduceMotion`.
  @MainActor init(model: AppModel, more: Bool = false, details: MeasureDetails = .closed, reduceMotion: Bool = false) {
    let idle = model.activity == .idle
    let startWorks = idle && model.sessionNeeds.isEmpty
    let display = MeasureChip.display(model.displayCheck, reduceMotion: reduceMotion)
    let hole = model.seedKind == .hole
    switch model.activity {
    case .measuring, .probing, .showingTarget:
      face = .running
      tag = .tag("Optional")
      line =
        switch model.activity {
        case .probing: "The probe is running on the built-in display."
        case .showingTarget: "A camera target is showing on the built-in display. Esc closes it."
        default: "A session is running on the built-in display."
        }
    case .betweenBlocks(let next):
      face = .betweenBlocks(next: next)
      let continuing = CardButton(
        "Continue", key: nil, primary: true, works: model.displayChange == nil, action: MeasureAction.continueSession)
      if let change = model.displayChange {
        // the display differs from the one the session started on: what is wrong, and Check again on C
        tag = .problem(change.problem)
        boxes = [
          MeasureBox(
            line: change.sentence, isProblem: true,
            buttons: [CardButton("Check again", key: "C", action: .checkAgain), continuing])
        ]
      } else {
        tag = model.displayBack ? MeasureChip.display(.ready, reduceMotion: reduceMotion) : .tag("Between blocks")
        boxes = [MeasureBox(line: "Continue with block \(next).", buttons: [continuing])]
        if !model.displayBack {
          // the live estimate is under Details (254.8)
          offersDetails = true
          if let wait = model.probeWait {
            note = wait
            buttons = [CardButton("Run probe", key: nil, works: false, action: .runProbe)]
          }
        }
      }
    case .idle where more:
      face = .more
      title = Self.moreTitle
      let probes = model.ready && !hole
      boxes = [
        MeasureBox(
          line: Self.probeLine, explains: true,
          buttons: [
            CardButton(ButtonName.importSeed.title, key: nil, works: model.facts != nil && !hole, action: .importSeed),
            CardButton(ButtonName.probeFile.title, key: nil, works: probes, action: .probeFile),
            CardButton("Run probe", key: nil, primary: true, works: probes, action: .runProbe),
          ]),
        MeasureBox(
          line: Self.targetLine, explains: true,
          buttons: [CardButton(ButtonName.showTarget.title, key: nil, works: model.ready, action: .showTarget)]),
      ]
      note = model.probeWait
      back = CardButton("Back", key: "⌫", action: .back)
    case .idle:
      let checkAgain = CardButton("Check again", key: "C", action: MeasureAction.checkAgain)
      let more = CardButton("More", key: nil, action: MeasureAction.more)
      let start = CardButton("Start", key: nil, primary: true, works: startWorks, action: MeasureAction.start)
      offersDetails = true
      if case .problem(let problem) = model.displayCheck {
        face = .problem(problem)
        tag = .problem(problem)
        line = problem.sentence
        lineIsProblem = true
        buttons = [CardButton("Check again", key: "C", primary: true, action: .checkAgain)]
      } else if model.seed == nil {
        face = .noOutline
        tag = .tag("Optional")
        line = Self.noOutlineLine
        buttons = [
          more, CardButton("Start", key: nil, works: false, action: .start),
          CardButton("Fit notch", key: nil, primary: true, action: .fitNotch),
        ]
      } else if case .offered = model.carryOn, let words = Storage.carryOnLine(model.carryOn) {
        face = .carryOn
        tag = display
        boxes = [
          MeasureBox(
            line: words,
            buttons: [
              CardButton("Start over", key: "R", works: startWorks, action: .startOver),
              CardButton("Continue", key: nil, primary: true, works: startWorks, action: .carryOn),
            ])
        ]
        if details == .rows {
          line = hole ? Self.holeDetailsLine : Self.detailsLine
          buttons = [more]
        }
      } else {
        face = .ready
        tag = .tag("Optional")
        if details == .closed {
          chips = [display, MeasureChip.outline(model.seed)]
          line = hole ? Self.holeLine : Self.readyLine
        } else if details == .rows {
          line = hole ? Self.holeDetailsLine : Self.detailsLine
        }
        if case .notOffered = model.carryOn { note = Storage.carryOnLine(model.carryOn) }
        buttons = details == .rows ? [more, start] : [start]
      }
      if details == .facts {
        // the display's facts alone, with Check again at the bottom (254.9)
        line = nil
        note = nil
        lineIsProblem = false
        boxes = []
        buttons = [checkAgain.withoutKey]
      }
    }
  }

  /// The button the key typed as `characters`, or Return (`isReturn`), presses on this card, as its keycaps say.
  func action(isReturn: Bool, characters: String?) -> MeasureAction? {
    CardButton.action(of: allButtons, isReturn: isReturn, characters: characters)
  }
}

extension CardButton {
  /// This button with no key of its own, as a button in Details has (254.7).
  fileprivate var withoutKey: CardButton {
    var button = self
    button.key = nil
    return button
  }
}

/// The facts of the built-in display under its row (254.9): model, panel and mode, then the reported notch and the
/// colour profile, each number with its unit.
func displayFactLines(_ facts: DisplayFacts?, colourProfile: String?) -> [String] {
  guard let f = facts else { return ["No built-in display is active."] }
  let panel = "\(f.key.panelWidth)×\(f.key.panelHeight)px"
  let mode = "\(f.geometry.framebufferWidth)×\(f.geometry.framebufferHeight)px"
  let notch = f.fingerprint.reportedNotch.map {
    "Reported notch \(fmt($0.width))×\(fmt($0.height))pt at x \(fmt($0.x))"
  }
  return [
    "\(f.key.modelIdentifier) · panel \(panel) · mode \(mode)",
    [notch ?? "No notch reported", colourProfile ?? "colour profile unknown"].joined(separator: " · "),
  ]
}

/// What the Observer row's Change does with the typed `draft`: a valid handle is saved and nil is returned; an invalid
/// one is refused with the short reason, and the handle stays as it was.
@MainActor func saveHandle(_ draft: String, to model: AppModel) -> String? {
  let handle = draft.trimmingCharacters(in: .whitespacesAndNewlines)
  guard MeasureSettings.isValid(handle: handle) else { return handleRefusal }
  model.handle = handle
  return nil
}

/// Why a typed handle is refused.
let handleRefusal = "Use letters, digits, - or _, up to 39, starting with a letter or digit."

/// Opens Displays in System Settings.
@MainActor func openDisplaysSettings() {
  if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
    NSWorkspace.shared.open(url)
  }
}

/// What the Measure card's buttons do to the model, and the panels they open, each injectable so a test opens none.
@MainActor struct MeasureActions {
  let model: AppModel
  var openSettings: @MainActor () -> Void = openDisplaysSettings
  var chooseMaskFile: @MainActor (AppModel, String) -> URL? = askMaskFile
  var chooseTargetFile: @MainActor () -> URL? = openFile

  /// Does what `action` asks of the model; More, Back and the Observer's Change are the card's own.
  func perform(_ action: MeasureAction) {
    switch action {
    case .start, .startOver: model.startSession()
    case .fitNotch, .fitAgain: model.fitNotch()
    case .checkAgain: model.check()
    case .openSettings: openSettings()
    case .continueSession: model.continueSession()
    case .carryOn: model.carryOnSession()
    case .runProbe: model.startProbe()
    case .probeFile: if let url = chooseMaskFile(model, "Probe") { model.startProbe(from: url) }
    case .importSeed: if let url = chooseMaskFile(model, "Import") { model.importSeed(url) }
    case .showTarget: if let url = chooseTargetFile() { model.showCameraTarget(url) }
    case .changeGlass: model.glass = model.glass == .glossy ? .nanoTexture : .glossy
    case .more, .back, .changeObserver: break
    }
  }
}

/// The Measure tab: one card, as the drawings in docs/design/screens/ draw Measure.
struct MeasureTab: View {
  @Bindable var model: AppModel
  /// What the card's buttons open outside the app; a test passes its own.
  var actions: MeasureActions?
  @State private var more: Bool
  @State private var details: MeasureDetails
  @State private var editingHandle = false
  @State private var draft = ""
  @State private var refusal: String?
  @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
  private var reduceMotion: Bool { reduceMotionSetting ?? systemReduceMotion }

  /// Reduce Motion as a test or a picture sets it, which SwiftUI lets only the system set; nil follows the system.
  private let reduceMotionSetting: Bool?

  /// The card for `model`, opening on More (`more`) or with Details as `details` says, and `reduceMotion` in place of
  /// the system's, for a test or a picture.
  init(
    model: AppModel, actions: MeasureActions? = nil, more: Bool = false, details: MeasureDetails = .closed,
    reduceMotion: Bool? = nil
  ) {
    self.model = model
    self.actions = actions
    reduceMotionSetting = reduceMotion
    _more = State(initialValue: more)
    _details = State(initialValue: details)
  }

  private var act: MeasureActions { actions ?? MeasureActions(model: model) }

  var body: some View {
    let state = MeasureCardState(model: model, more: more, details: details, reduceMotion: reduceMotion)
    VStack(alignment: .leading, spacing: RiggingNotched.Space.s4) {
      HStack(alignment: .center, spacing: RiggingNotched.Space.s3) {
        Text(state.title).font(.system(size: Size.title, weight: .bold)).foregroundStyle(Palette.paper)
          .lineLimit(1)
        Spacer(minLength: 0)
        if let tag = state.tag { chip(tag) }
      }
      if !state.chips.isEmpty {
        HStack(spacing: RiggingNotched.Space.s2) { ForEach(state.chips, id: \.text) { chip($0) } }
      }
      if details != .closed && state.offersDetails { detailsBody(state) }
      ForEach(Array(state.boxes.enumerated()), id: \.offset) { _, box in boxView(box) }
      if let line = state.line {
        Text(line).font(.system(size: Size.body))
          .foregroundStyle(state.lineIsProblem ? Palette.onFailedTint : Palette.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      if let note = state.note {
        Text(note).font(.system(size: Size.secondary)).foregroundStyle(Palette.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      bottomRow(state)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(RiggingNotched.Space.s5)
    // at the top of a taller window, the window's colour below it; the window itself hugs the card
    .frame(maxHeight: .infinity, alignment: .top)
    .onChange(of: model.activity) { _, now in
      if now != .idle { more = false }
    }
  }

  // MARK: parts

  private func chip(_ c: MeasureChip) -> some View {
    Chip(text: c.text, icon: c.icon, tint: c.tint, spinning: c.spinning)
  }

  /// Whether a key presses its button now: not while a handle is typed, so Return and the letters reach the field.
  private var keysLive: Bool { !editingHandle }

  private func press(_ action: MeasureAction) {
    switch action {
    case .more:
      more = true
      details = .closed
    case .back: more = false
    case .changeObserver: break
    default:
      act.perform(action)
      if [.runProbe, .probeFile, .showTarget, .importSeed].contains(action) { more = false }
    }
  }

  /// A button of the card with its keycap, pressed by a click or by its key: Return for the filled one, its letter or
  /// Backspace for another, while it works and keys are live.
  @ViewBuilder private func cardButton(_ button: CardButton<MeasureAction>) -> some View {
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
    .accessibilityLabel(button.title)
    .cardPart(.button(button.title))
    .background { if live, let key = button.key { KeyPress(key: key) { press(button.action) } } }
    if live && button.primary { drawn.keyboardShortcut(.defaultAction) } else { drawn }
  }

  /// A plain button of a Details row, with no key (254.7).
  private func rowButton(_ title: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) { Text(title) }.buttonStyle(CardButtonStyle()).fixedSize()
      .accessibilityLabel(title).cardPart(.button(title))
  }

  private func boxView(_ box: MeasureBox) -> some View {
    VStack(alignment: .leading, spacing: RiggingNotched.Space.s3) {
      Text(box.line).font(.system(size: box.explains ? Size.secondary : Size.body))
        .foregroundStyle(box.isProblem ? Palette.onFailedTint : box.explains ? Palette.secondary : Palette.paper)
        .fixedSize(horizontal: false, vertical: true)
      HStack(spacing: RiggingNotched.Space.s2) {
        Spacer(minLength: 0)
        ForEach(box.buttons, id: \.title) { cardButton($0) }
      }
    }
    .padding(RiggingNotched.Space.s3)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: RiggingNotched.Radius.card, style: .continuous).fill(Look.wellFill))
  }

  private func bottomRow(_ state: MeasureCardState) -> some View {
    HStack(spacing: RiggingNotched.Space.s2) {
      if let back = state.back { cardButton(back) }
      if state.offersDetails {
        Disclosure(title: "Details", isOpen: details != .closed, hint: "") {
          details = details == .closed ? .rows : .closed
          editingHandle = false
        }
      }
      Spacer(minLength: 0)
      ForEach(state.buttons, id: \.title) { cardButton($0) }
    }
  }

  // MARK: Details

  @ViewBuilder private func detailsBody(_ state: MeasureCardState) -> some View {
    if case .betweenBlocks = state.face {
      if let e = model.estimate {
        EstimateView(plot: EstimatePlot(e, reported: drawsNotchFacts(kind: reportKind(e)) ? reportedPixels : nil))
      } else {
        Text(model.estimateUpdating ? "Updating the estimate." : "The estimate shows after the first block is reduced.")
          .font(.system(size: Size.secondary)).foregroundStyle(Palette.secondary)
      }
    } else {
      VStack(alignment: .leading, spacing: RiggingNotched.Space.s3) {
        Grid(alignment: .leading, horizontalSpacing: RiggingNotched.Space.s4, verticalSpacing: RiggingNotched.Space.s3)
        {
          displayRow
          if details == .rows {
            outlineRow
            glassRow
            observerRow
          }
        }
        if details == .facts {
          VStack(alignment: .leading, spacing: RiggingNotched.Space.s1) {
            ForEach(displayFactLines(model.facts, colourProfile: model.space?.name), id: \.self) {
              Text($0).font(.system(size: Size.secondary, design: .monospaced)).foregroundStyle(Palette.secondary)
                .textSelection(.enabled)
            }
          }
        }
      }
      .padding(RiggingNotched.Space.s3)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: RiggingNotched.Radius.card, style: .continuous).fill(Look.wellFill))
    }
  }

  private func rowName(_ title: String) -> some View {
    Text(title).font(.system(size: Size.body, weight: .semibold)).foregroundStyle(Palette.paper).lineLimit(1)
      .fixedSize()
  }

  /// The Display row: its tile and name open its facts; Checking beside the name while a check runs, a problem's chip
  /// and short sentence beside it with the button that fixes it, or Ready with Check again.
  private var displayRow: some View {
    let check = model.displayCheck
    return GridRow {
      Button {
        details = details == .facts ? .rows : .facts
        editingHandle = false
      } label: {
        HStack(spacing: RiggingNotched.Space.s4) {
          IconTile(.display, colour: Palette.lowerCorners, fill: Palette.displayTile)
          rowName("Display")
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Display").accessibilityValue(details == .facts ? "facts shown" : "facts hidden")
      switch check {
      case .checking:
        // beside the name, with no button while the check runs
        HStack { chip(MeasureChip.display(check, inRow: true, reduceMotion: reduceMotion)) }
          .frame(maxWidth: .infinity, alignment: .leading)
          .gridCellColumns(3)
      case .problem(let p):
        HStack(spacing: RiggingNotched.Space.s3) {
          chip(.problem(p))
          Text(p.short).font(.system(size: Size.body)).foregroundStyle(Palette.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .gridCellColumns(2)
        rowButton(p.fix.title) { press(.fixing(p)) }
          .gridColumnAlignment(.trailing)
      case .ready:
        Spacer(minLength: 0)
        chip(MeasureChip.display(check, inRow: true, reduceMotion: reduceMotion)).gridColumnAlignment(.trailing)
        if details == .facts {
          // the button's room kept, so the chip stays in its column as the rows draw it
          rowButton("Check again") {}.hidden().disabled(true).accessibilityHidden(true)
        } else {
          rowButton("Check again") { press(.checkAgain) }.gridColumnAlignment(.trailing)
        }
      }
    }
  }

  /// The Outline row: the outline's chip, and Fit again, or Fit notch with none; the Notch and Hole choice beside the
  /// name only when a hole seed is saved.
  private var outlineRow: some View {
    GridRow {
      HStack(spacing: RiggingNotched.Space.s4) {
        IconTile(.outline, colour: Palette.fitLine, fill: Palette.outlineTile)
        rowName("Outline")
      }
      HStack(spacing: RiggingNotched.Space.s2) {
        if model.availableSeedKinds.contains(.hole) {
          ForEach([CutoutKind.notch, .hole], id: \.self) { kind in
            Button {
              model.seedKind = kind
            } label: {
              Chip(text: kind == .hole ? "Hole" : "Notch", tint: model.seedKind == kind ? .filled : .choice)
            }
            .buttonStyle(.plain).disabled(model.activity != .idle)
            .accessibilityLabel(kind == .hole ? "Hole" : "Notch")
            .accessibilityAddTraits(model.seedKind == kind ? .isSelected : [])
          }
        }
        Spacer(minLength: 0)
      }
      chip(.outline(model.seed)).gridColumnAlignment(.trailing)
      rowButton(model.seed == nil ? "Fit notch" : "Fit again") { press(.fitAgain) }.gridColumnAlignment(.trailing)
    }
  }

  private var glassRow: some View {
    GridRow {
      HStack(spacing: RiggingNotched.Space.s4) {
        IconTile(.glass, colour: Palette.shoulders, fill: Palette.glassTile)
        rowName("Glass")
      }
      Spacer(minLength: 0)
      chip(.glass(model.glass)).gridColumnAlignment(.trailing)
      rowButton("Change") { press(.changeGlass) }.gridColumnAlignment(.trailing)
    }
  }

  /// The Observer row: the handle in mono, and Change, which opens a field that saves only a valid handle; an invalid
  /// one shows why in red and the handle stays.
  private var observerRow: some View {
    GridRow {
      HStack(spacing: RiggingNotched.Space.s4) {
        IconTile(.eye, colour: Palette.accent, fill: Palette.observerTile)
        rowName("Observer")
      }
      VStack(alignment: .leading, spacing: RiggingNotched.Space.s1) {
        if editingHandle {
          TextField("Handle", text: $draft, prompt: Text("letters, digits, - or _").foregroundStyle(Look.prompt))
            .labelsHidden().lookField().frame(maxWidth: 220)
            .onSubmit(saveDraft)
          if let refusal {
            Text(refusal).font(.system(size: Size.caption)).foregroundStyle(Palette.onFailedTint)
              .fixedSize(horizontal: false, vertical: true)
          }
        } else {
          Text(model.handle).font(.system(size: Size.body, design: .monospaced)).foregroundStyle(Palette.accent)
            .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .gridCellColumns(2)
      if editingHandle {
        rowButton("Save", saveDraft).gridColumnAlignment(.trailing)
      } else {
        rowButton("Change") {
          draft = model.handle
          refusal = nil
          editingHandle = true
        }
        .gridColumnAlignment(.trailing)
      }
    }
  }

  private func saveDraft() {
    refusal = saveHandle(draft, to: model)
    if refusal == nil { editingHandle = false }
  }

  var reportedPixels: Rect<PanelPixels>? {
    guard let f = model.facts, let n = f.fingerprint.reportedNotch else { return nil }
    let s = f.fingerprint.scale
    return Rect(x: n.x * s, y: n.y * s, width: n.width * s, height: n.height * s)
  }
}

/// A key that presses a button without a keycap of its own: a letter, or Backspace for ⌫. It is drawn as nothing and
/// only holds the shortcut.
private struct KeyPress: View {
  let key: String
  let action: () -> Void

  var body: some View {
    Button("", action: action)
      .keyboardShortcut(key == "⌫" ? KeyEquivalent.delete : KeyEquivalent(Character(key.lowercased())), modifiers: [])
      .frame(width: 0, height: 0).opacity(0).allowsHitTesting(false).accessibilityHidden(true)
  }
}
