// The camera target viewer: shows the frames of a camera session, one to one on the built-in panel, for the camera
// methods (docs/contributing-profiles.md). It draws what `notched target` writes, from the same core functions, and
// records nothing: no file, no log, no seed. It reads the session file and its start profile, and measures nothing.
import AppKit
import CoreGraphics
import NotchedCore
import NotchedMac

/// What the viewer does with a key.
enum TargetViewerAction: Equatable {
  /// Show the frame at this index.
  case show(Int)
  /// Show or hide the hint line.
  case hint(Bool)
  case close
  case none
}

/// The viewer's state: which frame is on screen and whether the hint line shows (it starts hidden, so that its lit
/// glyphs are not in a frame that is photographed). Pure, so the key handling is tested
/// without a window.
struct TargetViewerState: Equatable {
  /// The frame names, in the order the session photographs them.
  let names: [String]
  private(set) var index = 0
  private(set) var hintVisible = false

  init(names: [String]) { self.names = names }

  /// → shows the next frame and ← the previous one, both stopping at the ends; H shows and hides the hint line; Esc closes.
  mutating func handle(_ key: RunnerKey) -> TargetViewerAction {
    switch key {
    case .right where index + 1 < names.count:
      index += 1
      return .show(index)
    case .left where index > 0:
      index -= 1
      return .show(index)
    case .character("h"):
      hintVisible.toggle()
      return .hint(hintVisible)
    case .escape:
      return .close
    default:
      return .none
    }
  }

  /// The hint line: the frame's name and its place in the series, and the keys.
  var hint: String {
    "\(names[index])  (\(index + 1) of \(names.count))   → next   ← previous   H hides this line   Esc closes"
  }

  /// Why a session cannot be shown on this display, or nil when it can: its key must name this display's model and
  /// panel size.
  static func problem(session: ProfileKey, display: ProfileKey) -> String? {
    guard session.modelIdentifier == display.modelIdentifier else {
      return "The session is for a \(session.modelIdentifier); this display is a \(display.modelIdentifier)."
    }
    guard session.panelWidth == display.panelWidth, session.panelHeight == display.panelHeight else {
      return
        "The session is for a \(session.panelWidth)×\(session.panelHeight) px panel; this display's panel is \(display.panelWidth)×\(display.panelHeight) px."
    }
    return nil
  }
}

/// A frame as an image in the screen's linear space, one pixel per panel pixel: lit levels at full white.
func targetImage(levels: [UInt8], width: Int, height: Int, space: LinearDisplaySpace) -> CGImage? {
  guard width > 0, height > 0, levels.count == width * height else { return nil }
  var floats = [Float](repeating: 1, count: width * height * 4)
  for i in levels.indices {
    let v = Float(levels[i]) / 255
    floats[i * 4] = v
    floats[i * 4 + 1] = v
    floats[i * 4 + 2] = v
  }
  let info = CGBitmapInfo(
    rawValue: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.floatComponents.rawValue
      | CGImageByteOrderInfo.order32Little.rawValue)  // host order: every supported Mac is little-endian
  guard let provider = CGDataProvider(data: Data(bytes: floats, count: floats.count * 4) as CFData) else { return nil }
  return CGImage(
    width: width, height: height, bitsPerComponent: 32, bitsPerPixel: 128, bytesPerRow: width * 16, space: space.linear,
    bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
}

/// The full-screen viewer. Frames are drawn when shown, one at a time. While the display differs from the one it
/// opened on, a card replaces the frame and only Esc works; once the display is back, Return draws the frame again.
@MainActor
final class TargetViewer: PanelInput, DisplayHolding {
  private var state: TargetViewerState
  private let plan: TargetPlan
  private let width: Int
  private let height: Int
  /// The screen's colour space the frames are drawn in.
  private let space: LinearDisplaySpace
  private var panel: Stage!
  private let done: @MainActor () -> Void
  /// The display change the viewer stopped on, and whether the display is back; nil while it shows frames.
  private var held: (change: DisplayChange, back: Bool)?

  /// A viewer drawing in `space` on the stage `stage` makes for it.
  init(
    space: LinearDisplaySpace, plan: TargetPlan, key: ProfileKey, done: @escaping @MainActor () -> Void,
    stage: (PanelInput) -> Stage
  ) {
    self.plan = plan
    self.space = space
    width = key.panelWidth
    height = key.panelHeight
    state = TargetViewerState(names: plan.frames.map(\.name))
    self.done = done
    panel = stage(self)
  }

  func begin() {
    panel.show()
    draw()
  }

  private func draw() {
    let frame = plan.frames[state.index]
    let levels = targetLevels(frame, plan: plan, panelWidth: width, panelHeight: height)
    panel.showFrame(
      targetImage(levels: levels, width: width, height: height, space: space), hint: state.hint,
      hintVisible: state.hintVisible)
  }

  func key(_ key: RunnerKey) {
    if let held {
      if case .escape = key {
        panel.close()
        done()
      } else if case .enter = key, held.back {
        self.held = nil
        draw()
      }
      return
    }
    switch state.handle(key) {
    case .show:
      draw()
    case .hint(let visible):
      panel.setHintVisible(visible, hint: state.hint)
    case .close:
      panel.close()
      done()
    case .none:
      break
    }
  }

  func place(frame: CGRect) { panel.place(frame: frame) }

  func displayChanged(_ change: DisplayChange) {
    held = (change, false)
    showHeld()
  }

  func displayBack(frame: CGRect) {
    panel.place(frame: frame)
    guard let change = held?.change else { return }
    held = (change, true)
    showHeld()
  }

  func leave() { panel.close() }

  private func showHeld() {
    guard let held else { return }
    panel.showText(
      displayPauseText(change: held.change, back: held.back, safe: "Nothing is recorded.", stop: "Esc: close"))
  }
}
