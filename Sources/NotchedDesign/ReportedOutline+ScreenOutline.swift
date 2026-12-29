// The outline a record keeps, from the outline read from macOS: the stored fits and the scale, or the code of the
// failure. No number or piece name from a failure enters the record.
import NotchedCore

extension ReportedOutline {
  /// The record's outline for `result`: when read, the scale at 0.001 and the fits as a profile stores them; when not,
  /// the code of the failure.
  public init(_ result: Result<ScreenOutline, OutlineFailure>) {
    switch result {
    case .success(let outline):
      self = .read(scale: (outline.source.scale * 1000).rounded() / 1000, fits: outline.source.fits)
    case .failure(let failure):
      self = .notRead(Reason(failure))
    }
  }
}

extension ReportedOutline.Reason {
  /// The code of `failure`.
  public init(_ failure: OutlineFailure) {
    switch failure {
    case .noPath: self = .noPath
    case .notBezierPath: self = .notBezierPath
    case .unequalScales: self = .unequalScales
    case .notClosed: self = .notClosed
    case .degenerateFrame: self = .degenerateFrame
    case .missingPiece: self = .missingPiece
    case .irregularPiece: self = .irregularPiece
    case .unrecognisedPiece: self = .unrecognisedPiece
    }
  }
}
