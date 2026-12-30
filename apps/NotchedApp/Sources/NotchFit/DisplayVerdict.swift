// Whether the built-in display can be fitted, and if not, why. The fit runs only on the built-in display, at its
// default size, where one framebuffer pixel is one panel pixel.
import NotchedCore
import NotchedMac

public enum DisplayVerdict: Equatable, Sendable {
  /// The built-in display reports a notch and runs at the panel's own size.
  case ready(DisplayFacts)
  /// No built-in display is active: a closed lid counts.
  case noBuiltInDisplay
  /// macOS reports no notch on the built-in display.
  case noNotch(DisplayFacts)
  /// macOS reports no rectangle, and a source states the Mac's cut-out is a hole, at the panel's own size: only the
  /// hole fit can run, from the start `HoleFit.startWithoutRectangle` gives.
  case holeStated(DisplayFacts)
  /// A scaled mode: a mirrored built-in display at another size counts too.
  case scaled(DisplayFacts)

  /// - Parameters:
  ///   - displays: the active displays.
  ///   - statesHole: whether a source states the model's cut-out is a hole; read only when the built-in display reports
  ///     no rectangle, and only to offer the hole fit.
  public init(displays: [DisplayFacts], statesHole: (ProfileKey) -> Bool = { _ in false }) {
    guard let built = displays.first(where: \.isBuiltIn) else {
      self = .noBuiltInDisplay
      return
    }
    if built.fingerprint.reportedNotch == nil {
      if !statesHole(built.key) {
        self = .noNotch(built)
      } else {
        self = built.geometry.isNative ? .holeStated(built) : .scaled(built)
      }
    } else if !built.geometry.isNative {
      self = .scaled(built)
    } else {
      self = .ready(built)
    }
  }
}
