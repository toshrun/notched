// What `notched check` hands Notched.app: the options as typed, made absolute, and the link that opens the app at the
// check. Finding and opening the app is `FitLaunch`'s: the same bundle id, the same missing, failed, and exit-3 handling.
import Foundation
import NotchFitCore
import NotchedCore

/// What `notched check` passes through to the app, as typed. Paths are made absolute (`CheckLauncher.resolved`), so the
/// app, started from another folder, reads the same files.
public struct CheckRequest: Equatable, Sendable {
  /// A profile file or id; nil for the most trusted profile of the built-in display.
  public var profile: String?
  /// A folder of profiles to choose from.
  public var profiles: String?
  /// The folder a record is saved in.
  public var checks: String?
  /// `crisp` or `glow`; nil for the app's default, crisp.
  public var style: String?

  public init(profile: String? = nil, profiles: String? = nil, checks: String? = nil, style: String? = nil) {
    self.profile = profile
    self.profiles = profiles
    self.checks = checks
    self.style = style
  }
}

public enum CheckLauncher {
  /// What Notched does with the check link, after "opened PATH: ".
  public static let openedNote = "Notched starts the edge check at once, unless a step is running"

  /// `path` made absolute against `workingDirectory`, with `~` expanded and `.` and `..` folded.
  public static func absolutePath(_ path: String, workingDirectory: String) -> String {
    let expanded = (path as NSString).expandingTildeInPath
    let full = expanded.hasPrefix("/") ? expanded : (workingDirectory as NSString).appendingPathComponent(expanded)
    return (full as NSString).standardizingPath
  }

  /// `request` with its paths absolute, as the app, started from another folder, needs them. A `profile` that names no
  /// existing file is an id and stays as typed.
  public static func resolved(_ request: CheckRequest, workingDirectory: String, exists: (String) -> Bool)
    -> CheckRequest
  {
    func absolute(_ path: String) -> String { absolutePath(path, workingDirectory: workingDirectory) }
    var out = request
    if let profile = request.profile, exists(absolute(profile)) { out.profile = absolute(profile) }
    out.profiles = request.profiles.map(absolute)
    out.checks = request.checks.map(absolute)
    return out
  }

  /// Refuses a style that is neither `crisp` nor `glow`.
  /// - Throws: a `usage` error naming the style.
  public static func checkStyle(_ style: String?) throws {
    _ = try options(for: CheckRequest(style: style))
  }

  /// The options `request` asks for.
  /// - Throws: a `usage` error when the style is neither `crisp` nor `glow`.
  public static func options(for request: CheckRequest) throws -> CheckOptions {
    var style = EdgeLineStyle.crisp
    if let text = request.style {
      guard let parsed = EdgeLineStyle(rawValue: text) else {
        throw NotchedError(.usage, "--style is \(text); use crisp or glow")
      }
      style = parsed
    }
    return CheckOptions(profile: request.profile, profiles: request.profiles, checks: request.checks, style: style)
  }

  /// The link that opens the app at the check with `request`, whose paths are already absolute.
  /// - Throws: a `usage` error when the style is neither `crisp` nor `glow`.
  public static func link(for request: CheckRequest) throws -> URL { try options(for: request).link }

  /// Opens the app at `request`'s check, found by its bundle id with `locate` and opened with `open`.
  /// - Throws: a `usage` error when the style is neither `crisp` nor `glow`; the app is not looked for then.
  public static func run(
    _ request: CheckRequest, locate: (String) -> URL?, open: (URL, URL) throws -> Void
  ) throws -> FitLaunch {
    FitLaunch.run(link: try link(for: request), locate: locate, open: open)
  }
}
