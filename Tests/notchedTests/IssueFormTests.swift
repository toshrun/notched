import Foundation
import Testing

private let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()

/// The issue forms that take data say, before anything is filled in, that it is given under its licence: CC BY 4.0 for a profile, CC0 for a record.
@Suite struct IssueFormTests {
  @Test(arguments: [
    (".github/ISSUE_TEMPLATE/submit-profile.yml", ["CC BY 4.0"]),
    (".github/ISSUE_TEMPLATE/submit-record.yml", ["CC0-1.0", "`LICENSE-DATA`"]),
  ])
  func theIntroStatesTheDataLicence(path: String, terms: [String]) throws {
    let text = try String(contentsOf: packageRoot.appendingPathComponent(path), encoding: .utf8)
    // the first markdown block: the form's intro, above every field
    let start = try #require(text.range(of: "  - type: markdown\n"))
    let rest = text[start.upperBound...]
    let intro = rest[..<(rest.range(of: "\n  - type: ")?.lowerBound ?? rest.endIndex)]
    #expect(terms.allSatisfy { intro.contains($0) }, "\(path): \(intro)")
    if path.hasSuffix("submit-profile.yml") { #expect(!intro.contains("CC0"), "\(path): \(intro)") }
  }
}
