// Typed errors that surface as stable codes in JSON output.

/// The codes every Notched tool reports in `--json` output.
public enum ErrorCode: String, Sendable, CaseIterable {
  case display, profile, file, usage
  /// No profile exists for the display: its own exit status, 4, and code `no-profile`.
  case noProfile = "no-profile"
}

/// The exit statuses of the command line: one table, for every command (`docs/cli.md`).
public enum ExitStatus {
  public static let ok: Int32 = 0
  public static let failed: Int32 = 1
  public static let usage: Int32 = 2
  /// `validate-shape`: the shape is outside the tolerance. A result, not a failure.
  public static let outsideTolerance: Int32 = 3
  /// No profile matches the display.
  public static let noProfile: Int32 = 4
}

/// A failure with a stable code and a message for people.
public struct NotchedError: Error, Equatable, Sendable, CustomStringConvertible {
  public let code: ErrorCode
  public let message: String
  /// A shorter text for a terminal, when `message` carries more than a person needs; `--json` keeps `message`.
  public let brief: String?

  public init(_ code: ErrorCode, _ message: String, brief: String? = nil) {
    self.code = code
    self.message = message
    self.brief = brief
  }

  public static func == (a: NotchedError, b: NotchedError) -> Bool { a.code == b.code && a.message == b.message }

  public var description: String { message }

  /// The exit status a command line gives for this failure: 2 for usage, 4 for no profile, 1 otherwise.
  public var exitStatus: Int32 {
    switch code {
    case .usage: return ExitStatus.usage
    case .noProfile: return ExitStatus.noProfile
    default: return ExitStatus.failed
    }
  }

  /// `{"ok": false, "error": code, "message": message}`.
  public var json: JSONValue {
    .object(["ok": .bool(false), "error": .string(code.rawValue), "message": .string(message)])
  }
}
