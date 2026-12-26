// The data licence is CC BY 4.0 (#204). Published data up to 0.4.0 stays CC0-1.0.
import Foundation
import NotchedCore
import Testing

private let pinnedDigest = "9ba9550ad48438d0836ddab3da480b3b69ffa0aac7b7878b5a0039e7ab429411"

private let earlierSentence = "Everything published before this change, 0.4.0 and earlier included, stays CC0-1.0."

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

  /// No page or form names CC0 outside one sentence: `earlierSentence`, which `README.md` and the Unreleased section of
  /// `CHANGELOG.md` may hold. Entries of `CHANGELOG.md` below the Unreleased section are past and skipped. The match is
  /// case-insensitive and covers "CC0", "CC-0", "CC Zero" and "public domain dedication". "CC0" is a whole word, so a
  /// hex digest that happens to contain "cc0" passes.
  @Test("No page or form names CC0 outside the earlier-release sentence")
  func noCC0() throws {
    let files = pageFiles()
    #expect(
      files.contains("README.md") && files.contains(".github/ISSUE_TEMPLATE/submit-record.yml"), "scan found no pages")
    let pattern =
      #"(?<![0-9A-Za-z])cc-?0(?![0-9A-Za-z])|(?<![0-9A-Za-z])cc zero(?![0-9A-Za-z])|public domain dedication"#
    for file in files {
      var lines = try text(file).components(separatedBy: "\n")
      if file == "CHANGELOG.md" {
        // Keep the Unreleased section: up to the next version heading.
        let end = lines.dropFirst().firstIndex { $0.hasPrefix("## ") && !$0.hasPrefix("## Unreleased") }
        lines = Array(lines[..<(end ?? lines.count)])
      }
      for (index, line) in lines.enumerated() {
        let rest = line.replacingOccurrences(of: earlierSentence, with: "")
        #expect(
          rest.range(of: pattern, options: [.regularExpression, .caseInsensitive]) == nil,
          "\(file):\(index + 1) names CC0")
      }
    }
  }

  @Test("The earlier-release sentence is in README.md and CHANGELOG.md")
  func earlierSentencePresent() throws {
    #expect(try text("README.md").contains(earlierSentence))
    #expect(try text("CHANGELOG.md").contains(earlierSentence))
  }

  @Test(
    "Each form says how to give credit",
    arguments: [
      ".github/ISSUE_TEMPLATE/submit-profile.yml", ".github/ISSUE_TEMPLATE/submit-record.yml",
    ])
  func formsSayHowToCredit(form: String) throws {
    #expect(try text(form).contains("credited as in https://github.com/toshrun/notched#licence"))
  }

  @Test("Each page and form names CC BY 4.0", arguments: licencePages)
  func namesCCBY(page: String) throws {
    #expect(try text(page).contains("CC BY 4.0"), "\(page) does not name CC BY 4.0")
  }

  @Test("README gives the credit line to copy")
  func readmeCreditLine() throws {
    #expect(try text("README.md").contains(creditLine))
  }

  @Test("README says apps acknowledge the credit line")
  func readmeAcknowledgementsAndEarlierVersions() throws {
    let readme = try text("README.md")
    #expect(readme.contains("An app that ships the profiles puts that line in its acknowledgements."))
  }
}
