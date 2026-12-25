// The data licence is CC BY 4.0 (#204). Published data up to 0.4.0 stays CC0-1.0.
import Foundation
import NotchedCore
import Testing

private let pinnedDigest = "9ba9550ad48438d0836ddab3da480b3b69ffa0aac7b7878b5a0039e7ab429411"

private let creditLine = "Display data from Notched (https://github.com/toshrun/notched), CC BY 4.0"

/// Pages and forms that state the data licence, relative to the package root.
private let licencePages = [
  "README.md",
  "Sources/NotchedProfiles/Profiles/README.md",
  "docs/contributing-profiles.md",
  "docs/definition.md",
  "records/README.md",
  "vectors/README.md",
  ".github/ISSUE_TEMPLATE/submit-profile.yml",
  ".github/ISSUE_TEMPLATE/submit-record.yml",
]

/// Folders the scan skips: third-party text, tests, build output, version control, screenshots, and the decision logs
/// (`docs/autobuild`), which quote the old licence by name.
private let skippedFolders: Set<String> = [".build", ".git", ".worktrees", "vendor", "Tests", "pr-shots", "autobuild"]

private func text(_ relativePath: String) throws -> String {
  try String(contentsOf: packageRoot.appendingPathComponent(relativePath), encoding: .utf8)
}

/// Every `.md` and `.yml` file under the package root, as a path relative to it, found by walking the file system.
private func pageFiles() -> [String] {
  let rootPath = packageRoot.standardizedFileURL.path
  var found: [String] = []
  func walk(_ directory: String) {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
    for name in names {
      let path = directory + "/" + name
      var isDirectory: ObjCBool = false
      guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else { continue }
      if isDirectory.boolValue {
        if !skippedFolders.contains(name) { walk(path) }
      } else if name.hasSuffix(".md") || name.hasSuffix(".yml") {
        found.append(String(path.dropFirst(rootPath.count + 1)))
      }
    }
  }
  walk(rootPath)
  return found.sorted()
}

@Suite("Data licence")
struct DataLicenceTests {
  @Test("LICENSE-DATA is the official CC BY 4.0 legal code, byte for byte")
  func licenceTextIsPinned() throws {
    let bytes = try #require(
      FileManager.default.contents(atPath: packageRoot.appendingPathComponent("LICENSE-DATA").path))
    #expect(SHA256.hash([UInt8](bytes)).hex == pinnedDigest)
  }

  /// No page or form names CC0, with two exceptions. `CHANGELOG.md` is skipped: past entries record the earlier
  /// licence. In `README.md`, only a line containing "0.4.0" may name it: the sentence saying what was published up
  /// to 0.4.0 stays CC0-1.0. The match is case-insensitive and covers "CC0", "CC-0", "CC Zero" and "public domain
  /// dedication". "CC0" is a whole word, so a hex digest that happens to contain "cc0" passes.
  @Test("No page or form names CC0 outside the two exceptions")
  func noCC0() throws {
    let files = pageFiles()
    #expect(
      files.contains("README.md") && files.contains(".github/ISSUE_TEMPLATE/submit-record.yml"), "scan found no pages")
    let pattern =
      #"(?<![0-9A-Za-z])cc-?0(?![0-9A-Za-z])|(?<![0-9A-Za-z])cc zero(?![0-9A-Za-z])|public domain dedication"#
    for file in files where file != "CHANGELOG.md" {
      for (index, line) in try text(file).components(separatedBy: "\n").enumerated()
      where line.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
        let allowed = file == "README.md" && line.contains("0.4.0")
        #expect(allowed, "\(file):\(index + 1) names CC0")
      }
    }
  }

  @Test("Each page and form names CC BY 4.0", arguments: licencePages)
  func namesCCBY(page: String) throws {
    #expect(try text(page).contains("CC BY 4.0"), "\(page) does not name CC BY 4.0")
  }

  @Test("README gives the credit line to copy")
  func readmeCreditLine() throws {
    #expect(try text("README.md").contains(creditLine))
  }

  @Test("README says apps acknowledge the credit line and earlier versions stay CC0-1.0")
  func readmeAcknowledgementsAndEarlierVersions() throws {
    let readme = try text("README.md")
    #expect(readme.contains("An app that ships the profiles puts that line in its acknowledgements."))
    #expect(readme.contains("What was published up to 0.4.0 stays CC0-1.0."))
  }
}
