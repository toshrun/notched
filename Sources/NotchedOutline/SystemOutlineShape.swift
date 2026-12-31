// The one call that lets `ScreenShape` use the outline macOS reports. It lives here, beside the reader of the private
// `NSScreen.bezelPath`, so an app that adds only `Notched` never carries it and gets the reported rectangle as before.
import AppKit
import Notched
import NotchedCore
import NotchedDesign
import NotchedMac

extension ScreenShape {
  /// The shape of `screen` as `init(for:allowSeed:)` gives it, except that a display nobody has fitted, which reports a
  /// notch, takes the outline macOS reports: its notch and its four screen corners, `trust` `systemReported`, and no
  /// `profileID`. In order: a measured profile, a published seed or, with `allowSeed`, one saved on this Mac, the outline
  /// macOS reports, the rectangle.
  ///
  /// The outline is read from `NSScreen.bezelPath`, private API on macOS 26.5 and later. Where it is missing or does
  /// not read, the answer is the one `init(for:allowSeed:)` gives.
  @MainActor
  public static func withSystemOutline(for screen: NSScreen, allowSeed: Bool = SeedsFolder.answersByDefault)
    -> ScreenShape
  {
    ScreenShape(for: screen, allowSeed: allowSeed) { facts in
      try? readScreenOutline(
        from: screen, frame: screen.frame.size, geometry: facts.geometry, osBuild: operatingSystemBuild()
      ).get()
    }
  }
}
