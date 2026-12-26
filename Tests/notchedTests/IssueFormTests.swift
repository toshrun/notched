import Foundation
import Testing

private let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()

/// The profile form says, before anything is filled in, that a profile sent through it is given under CC BY 4.0.
@Suite struct IssueFormTests {
  @Test func theProfileFormStatesItsLicence() throws {
    let path = ".github/ISSUE_TEMPLATE/submit-profile.yml"
    let text = try String(contentsOf: packageRoot.appendingPathComponent(path), encoding: .utf8)
    // the first markdown block: the form's intro, above every field
    let start = try #require(text.range(of: "  - type: markdown\n"))
    let rest = text[start.upperBound...]
    let intro = rest[..<(rest.range(of: "\n  - type: ")?.lowerBound ?? rest.endIndex)]
    #expect(intro.contains("CC BY 4.0") && !intro.contains("CC0"), "\(path): \(intro)")
  }
}
