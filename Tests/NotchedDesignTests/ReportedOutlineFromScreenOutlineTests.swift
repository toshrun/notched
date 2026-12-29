import NotchedCore
import Testing

@testable import NotchedDesign

/// The outline a record keeps, from the outline read from macOS.
@Suite struct ReportedOutlineFromScreenOutlineTests {
  /// Each way reading fails has its own code, and every code is one of them: no number or piece name is kept.
  @Test func everyFailureHasItsReason() {
    let cases: [(OutlineFailure, String)] = [
      (.noPath, "no-path"), (.notBezierPath, "not-a-bezier-path"), (.unequalScales(x: 1, y: 1.01), "unequal-scales"),
      (.notClosed, "not-closed"), (.degenerateFrame, "degenerate-frame"), (.missingPiece("topLeft"), "missing-piece"),
      (.irregularPiece("leftShoulder"), "irregular-piece"), (.unrecognisedPiece("curve at 12"), "unrecognised-piece"),
    ]
    for (failure, code) in cases {
      let outline = ReportedOutline(Result<ScreenOutline, OutlineFailure>.failure(failure))
      #expect(outline == .notRead(ReportedOutline.Reason(rawValue: code)!), "\(failure)")
      #expect(outline.json == .object(["read": .bool(false), "reason": .string(code)]), "\(failure)")
    }
    #expect(Set(cases.map(\.1)) == Set(ReportedOutline.Reason.allCases.map(\.rawValue)))
  }

  /// A read outline keeps the fits as a profile stores them and the scale at 0.001: the scaled path's 1.001428 is 1.001.
  @Test func aReadOutlineKeepsTheStoredFitsAndScale() throws {
    let scaled = ScreenOutlineTests.read(ScreenOutlineTests.scaledPath())
    let read = try scaled.get()
    #expect(abs(read.source.scale - 1.001428) < 1e-4)
    #expect(ReportedOutline(scaled) == .read(scale: 1.001, fits: read.source.fits))
    let own = ScreenOutlineTests.read()
    let ownRead = try own.get()
    #expect(ReportedOutline(own) == .read(scale: 1, fits: ownRead.source.fits))
  }
}
