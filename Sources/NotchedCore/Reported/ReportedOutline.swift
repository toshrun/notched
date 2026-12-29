// ReportedOutline: the outline macOS reports for a display, as a reported-geometry record keeps it: the fit of each of
// the eight pieces with its largest deviation, and the scale, or the named reason it could not be read. Reported
// geometry, never the real outline: numbers and fixed codes only, nothing that names a person or a machine.

/// The outline macOS reports, fitted, or why it could not be read. Panel pixels.
public enum ReportedOutline: Equatable, Sendable {
  /// The outline was read: the factor that normalised it to the display's frame, at 0.001, and how each piece was
  /// fitted, as a profile's `macos-bezel-path` measurement stores them.
  case read(scale: Double, fits: BezelPathFits)
  /// The outline could not be read, for `Reason`.
  case notRead(Reason)

  /// Why the outline could not be read: one code for each way reading it fails, with no piece and no number.
  public enum Reason: String, CaseIterable, Sendable {
    /// The screen has no outline path.
    case noPath = "no-path"
    /// The outline path is not a Bézier path.
    case notBezierPath = "not-a-bezier-path"
    /// The path's bounds scale the frame differently across and down.
    case unequalScales = "unequal-scales"
    /// The path is not one closed outline.
    case notClosed = "not-closed"
    /// The frame or the path has no area.
    case degenerateFrame = "degenerate-frame"
    /// A screen corner or a notch piece is not in the path.
    case missingPiece = "missing-piece"
    /// A curved piece is not a curve between two straight, perpendicular runs.
    case irregularPiece = "irregular-piece"
    /// A curved piece is where no piece belongs.
    case unrecognisedPiece = "unrecognised-piece"
  }

  /// Whether the outline was read.
  public var isRead: Bool {
    if case .read = self { return true }
    return false
  }

  /// `{"read": true, "scale": ..., "fits": {...}}` or `{"read": false, "reason": CODE}`.
  public var json: JSONValue {
    switch self {
    case .read(let scale, let fits):
      return .object(["read": .bool(true), "scale": .number(scale), "fits": fits.json])
    case .notRead(let reason):
      return .object(["read": .bool(false), "reason": .string(reason.rawValue)])
    }
  }

  /// Decodes an outline that conforms to the schema. Throws `file`.
  static func decode(_ v: JSONValue) throws -> ReportedOutline {
    func fail(_ what: String) -> NotchedError { NotchedError(.file, "record: outline \(what)") }
    switch v["read"]?.boolValue {
    case true?:
      guard let scale = v["scale"]?.doubleValue else { throw fail("has no scale") }
      guard let fits = v["fits"] else { throw fail("has no fits") }
      return .read(scale: scale, fits: try BezelPathFits.decode(fits))
    case false?:
      guard let code = v["reason"]?.stringValue, let reason = Reason(rawValue: code) else {
        throw fail("has no known reason")
      }
      return .notRead(reason)
    case nil:
      throw fail("does not say whether it was read")
    }
  }
}
