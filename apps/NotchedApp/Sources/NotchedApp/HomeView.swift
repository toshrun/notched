// The home screen: one card under the notch, drawn with the fit's own rows, chips, keycaps and buttons.
import AppKit
import NotchFit
import NotchedCore
import Rigging
import SwiftUI

/// The trust ladder, reported to validated, the outline's rung selected.
private struct TrustLadder: View {
  let rungs: [TrustRung]
  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      GroupHeading("Trust")
      HStack(spacing: 6) {
        ForEach(rungs, id: \.status) { StateChip($0.status.rawValue, standing: $0.lit ? .selected : .unselected) }
      }
    }
  }
}

/// A button with its key: its keycap shows while the key works. One that cannot work now is dimmed, with no keycap.
struct KeyedButton: View {
  let title: String
  let key: String
  var primary = false
  var works = true
  var label: String? = nil
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      HStack(spacing: 5) {
        Text(title)
        if works { KeyCap(keys: key) }
      }
    }
    .buttonStyle(CardButtonStyle(primary: primary, dimmed: !works))
    .disabled(!works)
    .fixedSize()
    .accessibilityLabel(label ?? title)
    .cardPart(.button(title))
  }
}

/// A row of the card: only words. Its title and state chip, the day as meta at the top right, what it is under them,
/// the file's name under that when it has one, and the reason it cannot be used, when it cannot, last.
struct CardRow: View {
  let title: String
  let state: String
  var date: String? = nil
  let detail: String
  var file: String? = nil
  var reason: String? = nil
  var body: some View {
    let works = reason == nil
    VStack(alignment: .leading, spacing: 3) {
      HStack(spacing: 8) {
        Text(title).font(.system(size: Size.body, weight: .semibold))
          .foregroundStyle(works ? Palette.paper : Palette.faint).lineLimit(1).fixedSize()
        StateChip(state)
        Spacer(minLength: 0)
        if let date {
          Text(date).font(.system(size: Size.caption)).foregroundStyle(Palette.secondary).monospacedDigit()
            .lineLimit(1).fixedSize()
        }
      }
      Text(detail).font(.system(size: Size.secondary)).foregroundStyle(works ? Palette.secondary : Palette.faint)
        .fixedSize(horizontal: false, vertical: true)
      if let file {
        // one line, as the name is one word: too long, it loses its middle, never its end
        Text(file).font(.system(size: Size.caption, design: .monospaced)).foregroundStyle(Palette.faint)
          .lineLimit(1).truncationMode(.middle)
      }
      if let reason {
        Text(reason).font(.system(size: Size.secondary)).foregroundStyle(Palette.paper)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

/// A step's row: its title, state, day, and what it fits, with the reason it cannot run now when it cannot.
private struct StepRowView: View {
  let row: StepRow
  var body: some View {
    CardRow(
      title: row.step.title, state: row.state, date: row.date, detail: row.detail ?? row.step.detail,
      reason: row.unavailableReason)
  }
}

/// The home screen's buttons, on one row at the bottom right, the primary rightmost: a step's own, the first step's
/// (Fit outline, the primary) rightmost, and Displays settings where the display is scaled. No row with none.
struct HomeButtons: View {
  let content: HomeState.Content
  let run: (HomeStep) -> Void
  let openSettings: () -> Void
  /// Whether the blocked card offers the hole fit.
  var offersHole = false
  var fitHole: () -> Void = {}
  /// The words on a step's button.
  var title: (HomeStep) -> String = \.buttonTitle

  var isEmpty: Bool {
    switch content {
    case .steps: false
    case .blocked(let edge): !edge.opensDisplaySettings && !offersHole
    }
  }

  /// The words on the hole fit's button.
  static let holeTitle = "Fit hole"

  /// Whether Fit hole is the filled button on the blocked card for `edge`: only where a source states a hole. Elsewhere
  /// most people have no hole to fit, so it is plain, and keeps its key.
  static func holeIsPrimary(on edge: EdgeCase) -> Bool { edge == .holeStated }

  /// The width the buttons take side by side, with the gaps between.
  @MainActor var rowWidth: Double { NSHostingView(rootView: buttons).fittingSize.width }

  var body: some View {
    HStack(spacing: 0) {
      Spacer(minLength: 0)
      buttons
    }
  }

  private var buttons: some View {
    HStack(spacing: 8) {
      switch content {
      case .steps(_, let rows):
        // the whole fit is the first thing to run, so its button is the primary, and the last
        ForEach(rows.reversed(), id: \.step) { row in
          KeyedButton(
            title: row.buttonTitle(title(row.step)), key: row.step.key, primary: row.step == .notchOutline,
            works: row.unavailableReason == nil, label: row.resumes ? HomeStep.continueTitle : row.step.buttonLabel
          ) { run(row.step) }
        }
      case .blocked(let edge):
        if edge.opensDisplaySettings {
          Button("Open Displays Settings", action: openSettings).buttonStyle(CardButtonStyle(primary: true))
            .fixedSize().cardPart(.button("Open Displays Settings"))
        }
        if offersHole {
          KeyedButton(
            title: Self.holeTitle, key: "1", primary: Self.holeIsPrimary(on: edge), label: "Fit hole", action: fitHole)
        }
      }
    }
  }
}

struct HomeCard: View {
  let state: HomeState
  var run: (HomeStep) -> Void
  var quit: () -> Void
  var openSettings: () -> Void
  var fitHole: () -> Void
  /// This card's width: `Self.width`, or wider when its row of buttons does not fit in it. Measured once, here.
  let cardWidth: Double
  /// The words on a step's button: a step whose button is longer widens the card, as a step added later can.
  let buttonTitle: (HomeStep) -> String

  @MainActor init(
    state: HomeState, run: @escaping (HomeStep) -> Void = { _ in }, quit: @escaping () -> Void = {},
    openSettings: @escaping () -> Void = {}, fitHole: @escaping () -> Void = {},
    buttonTitle: @escaping (HomeStep) -> String = \.buttonTitle
  ) {
    self.buttonTitle = buttonTitle
    self.state = state
    self.run = run
    self.quit = quit
    self.openSettings = openSettings
    self.fitHole = fitHole
    cardWidth = Self.width(
      forButtons: HomeButtons(
        content: state.content, run: { _ in }, openSettings: {}, offersHole: state.holeFit != nil, title: buttonTitle
      ).rowWidth)
  }

  /// The card's width, while its row of buttons fits in it; a row that no longer fits makes the card wider.
  static let width = 448.0
  /// What VoiceOver reads for the x.
  static let quitLabel = "Quit Notched"
  /// The card's width for a row of buttons `buttons` wide: `width`, or wider when the row does not fit in it.
  static func width(forButtons buttons: Double) -> Double { max(width, buttons + 2 * NotchCard.padding) }
  private let clearOfTheX = CardCloseButton.side + CardCloseButton.clearance

  var body: some View {
    let buttons = HomeButtons(
      content: state.content, run: run, openSettings: openSettings, offersHole: state.holeFit != nil, fitHole: fitHole,
      title: buttonTitle)
    VStack(alignment: .leading, spacing: RiggingNotched.Space.s3) {
      VStack(alignment: .leading, spacing: 3) {
        // the x is at the top right: the title keeps clear of it
        GroupHeading("This Mac").frame(maxWidth: .infinity, alignment: .leading).cardPart(.title("This Mac")).padding(
          .trailing, clearOfTheX)
        Text(state.name).font(.system(size: Size.heading, weight: .semibold))
          .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
          .cardPart(.title(state.name)).padding(.trailing, clearOfTheX)
        Text(state.detail).font(.system(size: Size.secondary)).foregroundStyle(Palette.secondary)
          .fixedSize(horizontal: false, vertical: true)
        Text(state.sourceLine).font(.system(size: Size.secondary)).foregroundStyle(Palette.secondary)
          .fixedSize(horizontal: false, vertical: true)
        if let id = state.profileID {
          // one line, as the id is one word: too long, it loses its middle, never its model or its date
          Text(id).font(.system(size: Size.secondary, design: .monospaced)).lineLimit(1).truncationMode(.middle)
        }
      }
      if !state.ladder.isEmpty { TrustLadder(rungs: state.ladder) }
      CardRule()
      switch state.content {
      case .steps(_, let rows):
        VStack(alignment: .leading, spacing: 5) {
          GroupHeading("Steps")
          VStack(alignment: .leading, spacing: RiggingNotched.Space.s3) {
            ForEach(rows, id: \.step) { StepRowView(row: $0) }
          }
        }
      case .blocked(let edge):
        VStack(alignment: .leading, spacing: 10) {
          TagPill(text: edge.tag)
          Text(edge.title).font(.system(size: Size.heading, weight: .semibold))
            .fixedSize(horizontal: false, vertical: true)
          Text(edge.body).font(.system(size: Size.body)).fixedSize(horizontal: false, vertical: true)
          Text(edge.note).font(.system(size: Size.secondary)).foregroundStyle(Palette.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      if !buttons.isEmpty { buttons.padding(.top, RiggingNotched.Space.s1) }
    }
    .foregroundStyle(Palette.paper)
    .fitCard(width: cardWidth)
    .cardClose(inset: NotchCard.padding, label: Self.quitLabel, help: "Quit Notched (esc)", action: quit)
  }
}

/// What a key does on the home screen.
enum HomeKeyAction: Equatable {
  case run(HomeStep)
  /// The hole fit, from a blocked card that offers it.
  case fitHole
  case quit
}

/// The action of the key with `characters` (`keyCode` for Return and Esc) on a home screen showing `content`: a step's
/// key runs it while the steps show and its row can run; the hole fit's key, 1, runs it where the blocked card offers it
/// (`fitsHole`), and Return too on the card of a stated hole; Esc quits, and Return too where Quit is the next step. A
/// key held down does nothing (`isRepeat`): Esc held to leave a step must not quit the app once home shows.
func homeKeyAction(
  keyCode: UInt16, characters: String?, isRepeat: Bool = false, content: HomeState.Content, fitsHole: Bool = false
) -> HomeKeyAction? {
  if isRepeat { return nil }
  switch keyCode {
  case 53: return .quit
  case 36, 76:
    if fitsHole, content == .blocked(.holeStated) { return .fitHole }
    return content.quitIsTheNextStep ? .quit : nil
  default:
    if fitsHole, case .blocked = content { return characters == "1" ? .fitHole : nil }
    guard case .steps(_, let rows) = content, let step = HomeStep.allCases.first(where: { $0.key == characters }),
      rows.first(where: { $0.step == step })?.unavailableReason == nil
    else { return nil }
    return .run(step)
  }
}

/// The action of the key `event` on a home screen showing `content`: its key code, characters and whether it is held
/// down, read as `homeKeyAction(keyCode:characters:isRepeat:content:)` reads them.
func homeKeyAction(for event: NSEvent, content: HomeState.Content, fitsHole: Bool = false) -> HomeKeyAction? {
  homeKeyAction(
    keyCode: event.keyCode, characters: event.charactersIgnoringModifiers, isRepeat: event.isARepeat, content: content,
    fitsHole: fitsHole)
}

/// The home screen's window: borderless and clear, no shadow, the card's own size, hung under the notch as an edge
/// card is. It takes the keyboard for the steps' keys and Esc.
final class HomeWindow: NSWindow {
  var onKey: (NSEvent) -> Bool = { _ in false }
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }
  override func keyDown(with event: NSEvent) {
    if !event.modifierFlags.contains(.command), onKey(event) { return }
    super.keyDown(with: event)
  }

  /// The window for `card` on a display whose frame is `screen` and whose frame below the menu bar is `visible`, made
  /// and placed, not shown.
  static func make<Card: View>(_ card: Card, screen: CGRect, visible: CGRect) -> HomeWindow {
    let hosting = NSHostingView(rootView: card)
    let size = hosting.fittingSize
    let window = HomeWindow(
      contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
    window.isOpaque = false
    window.backgroundColor = .clear
    window.hasShadow = false
    window.isReleasedWhenClosed = false
    window.contentView = hosting
    window.setFrameOrigin(edgeCardOrigin(size: size, screen: screen, visible: visible))
    return window
  }
}
