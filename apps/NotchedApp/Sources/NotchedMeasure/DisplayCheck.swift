// What the check of the built-in display shows: Checking while it runs, then Ready, or the problem with the button that
// fixes it.

/// What keeps the built-in display from a probe, a session or a camera target, each with its chip word, its one red
/// sentence, and the action that fixes it.
enum DisplayProblem: Equatable, Sendable {
  /// The display runs at another size than its panel's own.
  case wrongSize
  /// No built-in display is active: the lid is closed or the display is off.
  case noDisplay
  /// The display's colour profile cannot be made linear, or the display has no screen to read it from.
  case colourProfile
  /// macOS reports no notch, and the notch seed is chosen.
  case noNotch

  /// The word of the display's chip.
  var chip: String {
    switch self {
    case .wrongSize: "Wrong size"
    case .noDisplay: "No display"
    case .colourProfile: "Colour profile"
    case .noNotch: "No notch"
    }
  }

  /// The one sentence under the title, in red.
  var sentence: String {
    switch self {
    case .wrongSize: "Set the display to its default size to carry on."
    case .noDisplay: "Open the lid to carry on."
    case .colourProfile: "Choose another colour profile for the display to carry on."
    case .noNotch: "macOS reports no notch on this display."
    }
  }

  /// The sentence beside the chip in the Display row, as display-row-states.svg writes it: short, to fit the row.
  var short: String {
    switch self {
    case .wrongSize: "Use the default size."
    case .noDisplay: "Open the lid."
    case .colourProfile: "Choose another profile."
    case .noNotch: "None is reported."
    }
  }

  /// The action that fixes it (254.13): Displays settings where a setting is wrong, else Check again.
  var fix: DisplayFix {
    switch self {
    case .wrongSize, .colourProfile: .openSettings
    case .noDisplay, .noNotch: .checkAgain
    }
  }
}

/// The action beside a display problem.
enum DisplayFix: Equatable, Sendable {
  /// Opens Displays in System Settings.
  case openSettings
  /// Reads the display again (`AppModel.check()`).
  case checkAgain

  /// The button's title.
  var title: String {
    switch self {
    case .openSettings: "Settings"
    case .checkAgain: "Check again"
    }
  }
}

/// What the display's chip and row show: Checking for at least the check's minimum, then the result.
enum DisplayCheck: Equatable, Sendable {
  case checking
  case ready
  case problem(DisplayProblem)
}
