// The home screen: one card under the notch, drawn with the fit's own rows, chips, keycaps and buttons.
import AppKit
import NotchFit
import NotchedCore
import Rigging
import SwiftUI

/// A caption above a group of rows, as the HUD's "TARGET".
private struct Heading: View {
  let text: String
  var body: some View {
    Text(text.uppercased()).font(.system(size: Size.caption, weight: .semibold)).tracking(0.8)
      .foregroundStyle(Palette.secondary)
  }
}

/// A state word on a chip fill (R2, R5): the current one has the selected fill (R6).
private struct StateChip: View {
  let text: String
  var selected = false
  var body: some View {
    Text(text).font(.system(size: Size.caption, weight: selected ? .semibold : .regular))
      .foregroundStyle(selected ? Palette.paper : Palette.secondary)
      .lineLimit(1).fixedSize()
      .padding(.horizontal, 8).padding(.vertical, 2)
      .background(Capsule().fill(selected ? Palette.selected : Palette.chip))
  }
}

/// The trust ladder, reported to validated, the outline's rung selected.
private struct TrustLadder: View {
  let rungs: [TrustRung]
  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Heading(text: "Trust")
      HStack(spacing: 6) {
        ForEach(rungs, id: \.status) { StateChip(text: $0.status.rawValue, selected: $0.lit) }
      }
    }
  }
}

/// A button with its key: its keycap shows while the key works.
private struct KeyedButton: View {
  let title: String
  let key: String
  var primary = false
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      HStack(spacing: 5) {
        Text(title)
        KeyCap(keys: key)
      }
    }
    .buttonStyle(CardButtonStyle(primary: primary))
    .fixedSize()
  }
}

/// A step's row: its title and state chip, what it fits under them, and its Run at the right.
private struct StepRowView: View {
  let row: StepRow
  let run: (HomeStep) -> Void
  var body: some View {
    HStack(alignment: .center, spacing: RiggingNotched.Space.s3) {
      VStack(alignment: .leading, spacing: 3) {
        HStack(spacing: 8) {
          Text(row.step.title).font(.system(size: Size.body, weight: .semibold)).lineLimit(1).fixedSize()
          StateChip(text: row.state)
        }
        Text(row.step.detail).font(.system(size: Size.secondary)).foregroundStyle(Palette.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
      // the whole fit is the first thing to run, so its Run is the primary
      KeyedButton(title: "Run", key: row.step.key, primary: row.step == .notchOutline) { run(row.step) }
    }
  }
}

struct HomeCard: View {
  let state: HomeState
  var run: (HomeStep) -> Void = { _ in }
  var quit: () -> Void = {}
  var openSettings: () -> Void = {}
  static let width = 448.0

  var body: some View {
    VStack(alignment: .leading, spacing: RiggingNotched.Space.s3) {
      VStack(alignment: .leading, spacing: 3) {
        Heading(text: "This Mac")
        Text(state.name).font(.system(size: Size.heading, weight: .semibold))
          .fixedSize(horizontal: false, vertical: true)
        Text(state.detail).font(.system(size: Size.secondary)).foregroundStyle(Palette.secondary)
          .fixedSize(horizontal: false, vertical: true)
        Text(state.sourceLine).font(.system(size: Size.secondary)).foregroundStyle(Palette.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      if !state.ladder.isEmpty { TrustLadder(rungs: state.ladder) }
      CardRule()
      switch state.content {
      case .steps(_, let rows):
        VStack(alignment: .leading, spacing: 5) {
          Heading(text: "Steps")
          VStack(alignment: .leading, spacing: RiggingNotched.Space.s3) {
            ForEach(rows, id: \.step) { StepRowView(row: $0, run: run) }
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
      // on their own row, bottom right, the primary rightmost
      HStack(spacing: 8) {
        Spacer(minLength: 0)
        KeyedButton(title: "Quit", key: "esc", primary: blockedWithoutSettings, action: quit)
        if case .blocked(let edge) = state.content, edge.opensDisplaySettings {
          Button("Open Displays Settings", action: openSettings).buttonStyle(CardButtonStyle(primary: true))
            .fixedSize()
        }
      }
      .padding(.top, RiggingNotched.Space.s1)
    }
    .foregroundStyle(Palette.paper)
    .fitCard(width: Self.width)
  }

  /// Quit is the one next step when the steps cannot run and Displays settings would not help.
  private var blockedWithoutSettings: Bool {
    if case .blocked(let edge) = state.content { return !edge.opensDisplaySettings }
    return false
  }
}

/// What a key does on the home screen.
enum HomeKeyAction: Equatable {
  case run(HomeStep)
  case quit
}

/// The action of the key with `characters` (`keyCode` for Return and Esc) on a home screen showing `content`: a step's
/// key runs it while the steps show; Esc quits, and Return too while the steps are blocked, as an edge card closes.
func homeKeyAction(keyCode: UInt16, characters: String?, content: HomeState.Content) -> HomeKeyAction? {
  switch keyCode {
  case 53: return .quit
  case 36, 76:
    if case .blocked = content { return .quit }
    return nil
  default:
    guard case .steps = content, let step = HomeStep.allCases.first(where: { $0.key == characters }) else {
      return nil
    }
    return .run(step)
  }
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
  static func make(_ card: HomeCard, screen: CGRect, visible: CGRect) -> HomeWindow {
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
