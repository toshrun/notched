import Foundation
import Testing

private let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()

/// The issue forms that take data say, before anything is filled in, that it is given under CC0.
@Suite struct IssueFormTests {
  @Test(arguments: [".github/ISSUE_TEMPLATE/submit-profile.yml", ".github/ISSUE_TEMPLATE/submit-record.yml"])
  func theIntroStatesTheDataLicence(path: String) throws {
    let text = try String(contentsOf: packageRoot.appendingPathComponent(path), encoding: .utf8)
    // the first markdown block: the form's intro, above every field
    let start = try #require(text.range(of: "  - type: markdown\n"))
    let rest = text[start.upperBound...]
    let intro = rest[..<(rest.range(of: "\n  - type: ")?.lowerBound ?? rest.endIndex)]
    #expect(intro.contains("CC0-1.0") && intro.contains("`LICENSE-DATA`"), "\(path): \(intro)")
  }
}
