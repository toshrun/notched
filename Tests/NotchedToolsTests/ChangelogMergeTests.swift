import Foundation
import Testing

/// Merges in a throwaway repository, with this repository's `.gitattributes` copied in.
@Suite struct ChangelogMergeTests {
  struct GitResult {
    var status: Int32
    var output: String
  }

  static let attributesURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(".gitattributes")

  /// Runs git in `directory` with no global or system config and made-up committer values.
  @discardableResult
  static func git(_ arguments: [String], in directory: URL) throws -> GitResult {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["git"] + arguments
    process.currentDirectoryURL = directory
    var environment = ProcessInfo.processInfo.environment
    for key in environment.keys where key.hasPrefix("GIT_") { environment[key] = nil }
    environment["GIT_CONFIG_GLOBAL"] = "/dev/null"
    environment["GIT_CONFIG_SYSTEM"] = "/dev/null"
    environment["GIT_CONFIG_NOSYSTEM"] = "1"
    environment["GIT_AUTHOR_NAME"] = "Test Author"
    environment["GIT_AUTHOR_EMAIL"] = "author@example.invalid"
    environment["GIT_COMMITTER_NAME"] = "Test Author"
    environment["GIT_COMMITTER_EMAIL"] = "author@example.invalid"
    process.environment = environment
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return GitResult(status: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
  }

  static func write(_ text: String, _ name: String, in directory: URL) throws {
    try text.write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
  }

  static func commit(_ message: String, in directory: URL) throws {
    try git(["add", "-A"], in: directory)
    let result = try git(["commit", "-q", "-m", message], in: directory)
    #expect(result.status == 0, "\(result.output)")
  }

  /// A repository whose `main` holds the base files, with `one` and `two` branched from it.
  /// Each branch appends its own line under Unreleased and its own line to `other.txt`.
  static func makeRepository(
    withAttributes: Bool, editOtherFile: Bool = false, in directory: URL
  ) throws {
    try git(["init", "-q", "-b", "main"], in: directory)
    if withAttributes {
      try FileManager.default.copyItem(at: attributesURL, to: directory.appendingPathComponent(".gitattributes"))
    }
    try write("# Changelog\n\n## Unreleased\n\n- anchor\n", "CHANGELOG.md", in: directory)
    try write("base\n", "other.txt", in: directory)
    try commit("base", in: directory)
    for branch in ["one", "two"] {
      try git(["checkout", "-q", "-b", branch, "main"], in: directory)
      try write(
        "# Changelog\n\n## Unreleased\n\n- anchor\n- line from \(branch)\n", "CHANGELOG.md", in: directory)
      if editOtherFile { try write("\(branch)\n", "other.txt", in: directory) }
      try commit(branch, in: directory)
    }
    try git(["checkout", "-q", "one"], in: directory)
  }

  static func inTemporaryDirectory(_ body: (URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
      "changelog-merge-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try body(directory)
  }

  @Test func attributesFileKeepsChangelogLinesFromBothSides() throws {
    let text = try String(contentsOf: Self.attributesURL, encoding: .utf8)
    #expect(text.split(separator: "\n").contains("CHANGELOG.md merge=union"))
  }

  @Test func twoLinesAddedAtTheSamePlaceMergeCleanly() throws {
    try Self.inTemporaryDirectory { directory in
      try Self.makeRepository(withAttributes: true, in: directory)
      let merge = try Self.git(["merge", "--no-edit", "two"], in: directory)
      #expect(merge.status == 0, "\(merge.output)")
      let changelog = try String(contentsOf: directory.appendingPathComponent("CHANGELOG.md"), encoding: .utf8)
      let lines = changelog.split(separator: "\n").map(String.init)
      #expect(lines.filter { $0 == "- line from one" }.count == 1)
      #expect(lines.filter { $0 == "- line from two" }.count == 1)
      #expect(lines.filter { $0 == "- anchor" }.count == 1)
    }
  }

  @Test func controlWithoutTheAttributeConflicts() throws {
    try Self.inTemporaryDirectory { directory in
      try Self.makeRepository(withAttributes: false, in: directory)
      let merge = try Self.git(["merge", "--no-edit", "two"], in: directory)
      #expect(merge.status != 0, "\(merge.output)")
    }
  }

  @Test func aRealConflictInAnotherFileStillStopsTheMerge() throws {
    try Self.inTemporaryDirectory { directory in
      try Self.makeRepository(withAttributes: true, editOtherFile: true, in: directory)
      let merge = try Self.git(["merge", "--no-edit", "two"], in: directory)
      #expect(merge.status != 0, "\(merge.output)")
      let status = try Self.git(["diff", "--name-only", "--diff-filter=U"], in: directory)
      #expect(status.output.split(separator: "\n").map(String.init) == ["other.txt"])
    }
  }
}
