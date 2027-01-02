// The built-in display as the drawings depend on it, and what a change of it says on the stage. Every judgement is
// about one panel pixel: in another mode, at another scale, or through another colour profile, the same drawing falls
// elsewhere or emits other light, so a probe, a session or a camera target stops until the display is back as it was.
import AppKit
import NotchedCore
import NotchedMac

/// What a drawing on the built-in display depends on: which panel, its mode, its scale, and its colour profile. Where
/// the display sits among others, whether it is the main one, and its id are left out: a change of them moves no pixel.
struct DisplayState: Equatable {
  var key: ProfileKey
  var framebufferWidth: Int
  var framebufferHeight: Int
  var pointWidth: Double
  var pointHeight: Double
  /// The colour profile's name, and its ICC data when it has one: two profiles can share a name.
  var profileName: String
  var profileData: Data?

  init(_ facts: DisplayFacts, space: LinearDisplaySpace?) {
    key = facts.key
    framebufferWidth = facts.geometry.framebufferWidth
    framebufferHeight = facts.geometry.framebufferHeight
    pointWidth = facts.geometry.pointWidth
    pointHeight = facts.geometry.pointHeight
    profileName = space?.name ?? "unknown"
    profileData = space?.screen.copyICCData() as Data?
  }

  /// The built-in display's facts among `displays`; nil when the lid is closed or the display is off.
  static func builtIn(in displays: [DisplayFacts]) -> DisplayFacts? { displays.first(where: \.isBuiltIn) }
}

/// How the built-in display differs from the one a probe, session or camera target started on, each with its card's
/// words: what happened, and the one step that carries on.
enum DisplayChange: Equatable {
  case gone
  case mode(from: String, to: String)
  case scale(from: String, to: String)
  case profile(from: String, to: String)

  /// How `now` differs from `start`; nil when every drawing would land as it did.
  static func change(from start: DisplayState, to now: DisplayState?) -> DisplayChange? {
    guard let now else { return .gone }
    if start == now { return nil }
    if start.key != now.key || start.framebufferWidth != now.framebufferWidth
      || start.framebufferHeight != now.framebufferHeight
    {
      return .mode(
        from: "\(start.framebufferWidth)×\(start.framebufferHeight) px",
        to: "\(now.framebufferWidth)×\(now.framebufferHeight) px")
    }
    if start.pointWidth != now.pointWidth || start.pointHeight != now.pointHeight {
      return .scale(from: points(start), to: points(now))
    }
    return .profile(from: start.profileName, to: now.profileName)
  }

  /// A size in points, as wide by high, without trailing zeros.
  private static func points(_ s: DisplayState) -> String {
    "\(String(format: "%g", s.pointWidth))×\(String(format: "%g", s.pointHeight)) pt"
  }

  /// The card's title, one per cause: a mode or a scale (another panel too), a colour profile, or no display.
  var title: String {
    switch self {
    case .gone: "PAUSED: NO BUILT-IN DISPLAY"
    case .mode, .scale: "PAUSED: THE DISPLAY MODE CHANGED"
    case .profile: "PAUSED: THE COLOUR PROFILE CHANGED"
    }
  }

  /// What happened. A mode change with one size on both sides is another panel; a profile change with one name on
  /// both sides is new ICC data under that name.
  var what: String {
    switch self {
    case .gone: "The lid is closed or the built-in display is off."
    case .mode(let from, let to) where from == to: "The built-in display is now another panel, at the same \(to)."
    case .mode(let from, let to), .scale(let from, let to): "The built-in display now runs at \(to), not \(from)."
    case .profile(let from, let to) where from == to: "The built-in display's colour profile, \(to), changed."
    case .profile(let from, let to): "The built-in display's colour profile is now \(to), not \(from)."
    }
  }

  /// The problem the Measure card names between blocks while the display is changed: no display, a wrong size for a
  /// mode, a scale or another panel, or a colour profile.
  var problem: DisplayProblem {
    switch self {
    case .gone: .noDisplay
    case .mode, .scale: .wrongSize
    case .profile: .colourProfile
    }
  }

  /// The red sentence on the card between blocks: the problem's own, or where it would not say what to do (another
  /// panel at the same size, a colour profile to set back) the step that carries on.
  var sentence: String {
    switch self {
    case .gone, .scale: problem.sentence
    case .mode(let from, let to) where from != to: problem.sentence
    case .mode, .profile: nextStep
    }
  }

  /// The one step that carries on.
  var nextStep: String {
    switch self {
    case .gone: "Open the lid to carry on."
    case .mode(let from, let to) where from == to: "Go back to the panel this started on to carry on."
    // a probe, session or camera target starts only at the default size, so that is the size to go back to
    case .mode, .scale: "Choose the default size in System Settings > Displays to carry on."
    case .profile(let from, let to) where from == to: "Set the colour profile back as it was to carry on."
    case .profile(let from, _): "Set the colour profile back to \(from) to carry on."
    }
  }
}

/// The card on the stage while the display is changed, or once it is back: what happened, what is safe (`safe`, the
/// runner's own words), and the way on; `stop` names the key that ends the runner. Return carries on only once the
/// display is back.
func displayPauseText(change: DisplayChange, back: Bool, safe: String, stop: String) -> String {
  if back { return "PAUSED\n\nThe display is back as it was. \(safe)\n\nReturn: carry on\n\(stop)" }
  return "\(change.title)\n\n\(change.what)\n\(safe)\n\n\(change.nextStep)\n\(stop)"
}

/// One reading of the built-in display: its facts, its screen, and its colour space made linear.
struct BuiltInReading {
  var facts: DisplayFacts
  var screen: NSScreen?
  var space: LinearDisplaySpace?
}

/// Reads the built-in display from macOS; nil when there is none.
@MainActor func readBuiltIn() -> BuiltInReading? {
  guard let built = DisplayState.builtIn(in: activeDisplayFacts()) else { return nil }
  let screen = NSScreen.screens.first {
    ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == built.displayID
  }
  return BuiltInReading(facts: built, screen: screen, space: screen.flatMap { LinearDisplaySpace(screen: $0) })
}

/// The runners that draw on the stage and stop while the display is changed.
@MainActor
protocol DisplayHolding: AnyObject {
  /// Moves the stage to the built-in display's screen at `frame`, which a new mode resizes.
  func place(frame: CGRect)
  /// The display differs from the one the runner started on: stop drawing and show the card.
  func displayChanged(_ change: DisplayChange)
  /// The display is as the runner started on, its screen at `frame`: follow it, and offer Return on a card that shows.
  func displayBack(frame: CGRect)
  /// The step is left: put the stage away, call nothing back, write nothing.
  func leave()
}
