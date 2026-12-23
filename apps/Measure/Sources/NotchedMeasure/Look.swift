// Notched Measure's look: the Rigging library's dark palette, violet primary, capsule buttons 28 pt high.
import Rigging
import SwiftUI

enum Look {
  private typealias D = RiggingNotched.Dark
  /// The window.
  static let window = D.surfaceContent
  /// Text on the window.
  static let text = D.textPrimary
  /// A note under a control and a prompt.
  static let secondary = D.textSecondary
  /// The measured contour in an estimate.
  static let contour = D.textSecondary
  /// The rectangle macOS reports, dashed, behind the contour.
  static let reported = D.textTertiary
  /// A profile's outline in the inspector, and an interval bar of a task other than vernier.
  static let outline = D.stageOutline
  /// A note: the library's caption.
  static let caption = RiggingNotched.Typography.caption
  /// A heading inside the report: the library's section.
  static let section = RiggingNotched.Typography.section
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
  /// A vernier bar in the inspector.
  static let vernier = D.stateRunning
  static let buttonHeight = 28.0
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

extension View {
  /// The dark window colour under the whole window, violet as the accent, and the look's buttons. The content is dark
  /// wherever it is drawn, and its window is dark with it: title bar, sheets and menus, whatever the system's
  /// appearance.
  func measureLook() -> some View {
    self
      .buttonStyle(LookButtonStyle())
      .tint(Look.accent)
      .foregroundStyle(Look.text)
      .scrollContentBackground(.hidden)
      .background(Look.window)
      .environment(\.colorScheme, .dark)
      .preferredColorScheme(.dark)
  }

  /// The primary action: violet.
  func primaryAction() -> some View { buttonStyle(LookButtonStyle(primary: true)) }
}
