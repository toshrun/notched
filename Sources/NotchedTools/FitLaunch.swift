// What `notched fit` and `notched check` decide: open Notched.app at a link, or say how to build it. Finding and
// opening the app are passed in, so the decision runs without LaunchServices.
import Foundation
import NotchedCore

/// What came of `notched fit` or `notched check`: the app opened at the link, no app found, or an app found that did not
/// open.
public enum FitLaunch: Equatable, Sendable {
  /// The app at `app` was opened with the link.
  case opened(app: URL)
  /// No app with `bundleIdentifier` is known to the system.
  case missing
  /// The app at `app` was found but did not open; `reason` is the system's.
  case failed(app: URL, reason: String)

  /// Notched.app's bundle id, which the app is found by.
  public static let bundleIdentifier = "com.iamramtin.notched"
  /// The link that opens the app at the notch fit, whether it is running or not.
  public static let fitLink = URL(string: "notched://fit")!
  /// The command that builds Notched.app from the repository root.
  public static let buildCommand = #"(cd apps/NotchedApp && NOTCHED_SIGN_IDENTITY="…" sh scripts/build-app.sh)"#
  /// The guide section on building and opening Notched.app.
  public static let buildGuide = "docs/checking.md#build-notched"
  /// The exit status when no Notched.app is found.
  public static let appMissingExitStatus: Int32 = 3

  /// Finds the app by `bundleIdentifier` with `locate` and, when found, opens `link` (the fit's, by default) with it
  /// through `open`, which takes the link, then the app, and throws when the app does not open.
  public static func run(link: URL = fitLink, locate: (String) -> URL?, open: (URL, URL) throws -> Void) -> FitLaunch {
    guard let app = locate(bundleIdentifier) else { return .missing }
    do {
      try open(link, app)
      return .opened(app: app)
    } catch {
      return .failed(app: app, reason: (error as? NotchedError)?.message ?? error.localizedDescription)
    }
  }

  /// 0 opened, `appMissingExitStatus` missing, 1 failed.
  public var exitStatus: Int32 {
    switch self {
    case .opened: return 0
    case .missing: return Self.appMissingExitStatus
    case .failed: return 1
    }
  }

  /// `{"app": PATH or null, "build": COMMAND, "ok": BOOL, "opened": BOOL}`.
  public var json: JSONValue {
    let app: JSONValue
    switch self {
    case .opened(let url), .failed(let url, _): app = .string(url.path)
    case .missing: app = .null
    }
    let opened = exitStatus == 0
    return .object([
      "app": app, "build": .string(Self.buildCommand), "ok": .bool(opened), "opened": .bool(opened),
    ])
  }

  /// What Notched does with the fit link, after "opened PATH: ".
  public static let fitOpenedNote =
    "Notched starts the notch fit from its home screen, unless a step is running or the home screen names something to fix first"

  /// The text without `--json`: a line on standard output when the app opened, otherwise lines on standard error.
  public var text: (stdout: String, stderr: String) { text(openedNote: Self.fitOpenedNote) }

  /// The text without `--json`, where `openedNote` says what the app does with the link it was opened with.
  public func text(openedNote: String) -> (stdout: String, stderr: String) {
    switch self {
    case .opened(let app):
      return ("opened \(app.path): \(openedNote)\n", "")
    case .missing:
      return (
        "",
        """
        notched: Notched.app is not found (bundle id \(Self.bundleIdentifier))
        Build it from the repository root:
          \(Self.buildCommand)
        then move apps/NotchedApp/build/Notched.app to /Applications, or open it once, so macOS knows it.
        See \(Self.buildGuide)

        """
      )
    case .failed(let app, let reason):
      return ("", "notched: \(app.path) did not open: \(reason)\n")
    }
  }
}
