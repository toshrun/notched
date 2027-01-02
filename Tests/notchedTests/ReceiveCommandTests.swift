import Foundation
import NotchedCore
import NotchedDesign
import NotchedTestSupport
import NotchedTools
import Testing

private final class Marker {}

private func notchedBinary() throws -> URL {
  #if os(macOS)
    let products = Bundle(for: Marker.self).bundleURL.deletingLastPathComponent()
  #else
    let products = Bundle.main.bundleURL
  #endif
  let url = products.appendingPathComponent("notched")
  try #require(FileManager.default.isExecutableFile(atPath: url.path), "no notched at \(url.path)")
  return url
}

private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()
private let handFitName = "Mac17,2-3024x1964-hand-fit-2026-11-07.json"
private let handFitPath = root.appendingPathComponent("Sources/NotchedProfiles/Profiles/\(handFitName)").path

/// Runs `executable` with `arguments`, `input` on standard input, in `directory`, with `environment` added.
private func run(
  _ executable: URL, _ arguments: [String], input: [UInt8] = [], in directory: URL? = nil,
  environment: [String: String] = [:]
) throws -> (status: Int32, stdout: String, stderr: String) {
  let process = Process()
  process.executableURL = executable
  process.arguments = arguments
  process.currentDirectoryURL = directory
  if !environment.isEmpty {
    process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new }
  }
  let inPipe = Pipe()
  let out = Pipe()
  let err = Pipe()
  process.standardInput = inPipe
  process.standardOutput = out
  process.standardError = err
  try process.run()
  // the input is written while the outputs are read, so a large input never blocks on a full pipe
  // a process that stops reading early, as receive does past its limit, closes the pipe: the write then fails, and
  // SIGPIPE is ignored so it does not end the test run
  signal(SIGPIPE, SIG_IGN)
  let writer = Thread {
    try? inPipe.fileHandleForWriting.write(contentsOf: Data(input))
    try? inPipe.fileHandleForWriting.close()
  }
  writer.start()
  let data = out.fileHandleForReading.readDataToEndOfFile()
  let errData = err.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  return (process.terminationStatus, String(decoding: data, as: UTF8.self), String(decoding: errData, as: UTF8.self))
}

private func scratch() throws -> URL {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notched-receive-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  return dir
}

/// The published hand fit with its left lower corner moved 3 px out: a later hand fit that disagrees.
private func laterHandFit() throws -> Profile {
  try movedOutward(
    loadProfile(atPath: handFitPath), by: 3, id: "Mac17,2-3024x1964-hand-fit-2026-12-01", date: "2026-12-01"
  ) { $0.kind == .corner && $0.side == .left }
}

@Suite struct ReceiveCommandTests {
  /// `compare-profiles` names the corner where two files disagree, and with one file compares with the published
  /// profile in use.
  @Test func compareProfilesNamesTheCorner() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let later = dir.appendingPathComponent("later.json")
    try Data(try laterHandFit().fileBytes()).write(to: later)
    let bin = try notchedBinary()
    let two = try run(bin, ["compare-profiles", handFitPath, later.path, "--json"])
    #expect(two.status == 0, "\(two.stderr)")
    let doc = try JSONValue.parse(Array(two.stdout.utf8))
    #expect(doc["agrees"] == .bool(false) && doc["where"] == .string("left lower corner"))
    #expect(doc["tolerance"] == .number(1.5))
    #expect(doc["reference"]?["profile"] == .string("Mac17,2-3024x1964-hand-fit-2026-11-07"))
    let one = try run(bin, ["compare-profiles", later.path])
    #expect(one.status == 0, "\(one.stderr)")
    #expect(one.stdout.hasPrefix("disagrees: largest distance "), "\(one.stdout)")
    #expect(one.stdout.contains("at the left lower corner"), "\(one.stdout)")
    let other = try run(
      bin, ["compare-profiles", root.appendingPathComponent("vectors/profile-synthetic-seed.json").path, "--json"])
    #expect(other.status == 4 && other.stdout.contains("no-profile"), "\(other.stdout)")
    let mixed = try run(
      bin, ["compare-profiles", handFitPath, root.appendingPathComponent("vectors/profile-synthetic-seed.json").path])
    #expect(mixed.status == 2, "\(mixed.stderr)")
  }

  /// A refused text is one line on standard error, exit 1, and nothing is written.
  @Test func receiveRefusesInOneLine() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let bin = try notchedBinary()
    let seed = [UInt8](try Data(contentsOf: root.appendingPathComponent("vectors/profile-synthetic-seed.json")))
    // the last text quotes a schema holding a carriage return, which must not break the line; the line breaks are
    // compared as text, since the filtered "\r" and "\n" would join into one CR LF character and count as one
    for text in [Array("{ broken".utf8), seed + seed, Array(#"{"schema": "a\rb c"}"#.utf8)] {
      let r = try run(bin, ["receive", "-", "--into", dir.path], input: text)
      #expect(r.status == 1 && r.stdout.isEmpty)
      #expect(r.stderr.hasPrefix("notched: refused: ") && r.stderr.filter(\.isNewline) == "\n", "\(r.stderr)")
    }
    let long = try run(bin, ["receive", "-"], input: [UInt8](repeating: 0x20, count: 2_000_000))
    #expect(long.status == 1 && long.stderr.contains("over the limit"), "\(long.stderr)")
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).isEmpty)
    let file = try run(bin, ["receive", "form.txt"])
    #expect(file.status == 2, "\(file.stderr)")
  }

  /// An observer's `configuration` outside the shape of a probe id is refused and nothing is written; the same profile
  /// with a probe id is received.
  @Test func receiveRefusesAConfigurationThatIsNotAProbeID() throws {
    let seed = try loadProfile(atPath: root.appendingPathComponent("vectors/profile-synthetic-seed.json").path)
    let bin = try notchedBinary()
    for (configuration, status) in [("V0-side-left", Int32(0)), ("\"\"\"#\\(x)", 1)] {
      let dir = try scratch()
      defer { try? FileManager.default.removeItem(at: dir) }
      let input = try withObserver(seed, configuration: configuration).fileBytes()
      let r = try run(bin, ["receive", "-", "--into", dir.path], input: input)
      #expect(r.status == status, "\(configuration): \(r.stderr)")
      let written = try FileManager.default.contentsOfDirectory(atPath: dir.path)
      if status == 0 {
        #expect(!written.isEmpty)
      } else {
        #expect(
          r.stderr.hasPrefix("notched: refused: ") && r.stderr.contains("configuration-not-a-probe-id"), "\(r.stderr)")
        #expect(written.isEmpty, "\(written)")
      }
    }
  }

  /// `receive --into` writes the profile under its id and the entry that keeps the published one in use.
  @Test func receiveIntoWritesTheProfileAndTheEntry() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.copyItem(atPath: handFitPath, toPath: dir.appendingPathComponent(handFitName).path)
    let later = try laterHandFit()
    let r = try run(try notchedBinary(), ["receive", "-", "--into", dir.path, "--json"], input: try later.fileBytes())
    #expect(r.status == 0, "\(r.stderr)")
    let doc = try JSONValue.parse(Array(r.stdout.utf8))
    #expect(doc["preferred"]?["entry"] == .string("Mac17,2-3024x1964-hand-fit-2026-11-07"))
    #expect(doc["comparison"]?["agrees"] == .bool(false))
    #expect(try PreferredProfiles.read(folder: dir.path) == ["Mac17,2-3024x1964-hand-fit-2026-11-07"])
    #expect(try strictProfiles(in: dir.path).map(\.id).sorted() == ["Mac17,2-3024x1964-hand-fit-2026-11-07", later.id])
  }
}

/// `scripts/receive-profile.sh` against a copy of the repository's profile files in a scratch repository, with `gh`
/// and `curl` replaced by stubs that log every call and answer from files, so nothing on the network is reached.
@Suite struct ReceiveProfileScriptTests {
  struct Sandbox {
    let root: URL
    var repo: URL { root.appendingPathComponent("repo") }
    var origin: URL { root.appendingPathComponent("origin.git") }
    var stubs: URL { root.appendingPathComponent("stubs") }
    var log: URL { root.appendingPathComponent("gh.log") }

    init(profile: [UInt8], digest: String = "_No response_") throws {
      root = try scratch()
      let fm = FileManager.default
      for path in [
        "scripts/receive-profile.sh", "scripts/embed-profiles.sh", "Sources/NotchedProfiles/Profiles",
        "Sources/NotchedProfiles/Catalogue", "Sources/NotchedProfiles/EmbeddedData.swift",
        "Sources/NotchedCore/Profile/PreferredData.swift", "records", "docs/coverage.md", ".swift-format",
      ] {
        let to = repo.appendingPathComponent(path)
        try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.copyItem(at: ReceiveProfileScriptTests.repoRoot.appendingPathComponent(path), to: to)
      }
      try Data(".build/\n".utf8).write(to: repo.appendingPathComponent(".gitignore"))
      try fm.createDirectory(at: stubs, withIntermediateDirectories: true)
      try Data(profile).write(to: root.appendingPathComponent("profile.txt"))
      let body = """
        ### Rung

        Hand fit

        ### Profile file

        [later.json.txt](https://github.com/user-attachments/files/123/later.json.txt)

        ### Profile digest

        \(digest)

        ### Validation

        ```text
        later.json: valid, status seed
        ```
        """
      try Data(body.utf8).write(to: root.appendingPathComponent("body.txt"))
      // gh answers the two reads and refuses anything else; curl copies the profile to its -o file
      try stub(
        "gh",
        """
        echo "$*" >> '\(log.path)'
        case "$1 $2" in
        "issue view")
          case "$*" in
          *createdAt*) echo 2026-12-01T10:00:00Z ;;
          *) cat '\(root.appendingPathComponent("body.txt").path)' ;;
          esac ;;
        *) exit 1 ;;
        esac
        """)
      try stub(
        "curl",
        """
        echo "curl $*" >> '\(log.path)'
        while [ $# -gt 0 ]; do
          if [ "$1" = -o ]; then cat '\(root.appendingPathComponent("profile.txt").path)' > "$2"; fi
          shift
        done
        """)
      try git(["init", "-q", "-b", "main"])
      try git(["config", "user.name", "Test"])
      try git(["config", "user.email", "test@example.com"])
      try git(["config", "commit.gpgsign", "false"])
      try git(["add", "-A"])
      try git(["commit", "-q", "-m", "chore: Start"])
      _ = try run(URL(fileURLWithPath: "/usr/bin/git"), ["init", "-q", "--bare", origin.path])
      try git(["remote", "add", "origin", origin.path])
      try git(["push", "-q", "origin", "main"])
    }

    func stub(_ name: String, _ body: String) throws {
      let url = stubs.appendingPathComponent(name)
      try Data("#!/bin/sh\n\(body)\n".utf8).write(to: url)
      try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    @discardableResult
    func git(_ arguments: [String], in directory: URL? = nil) throws -> String {
      let r = try run(URL(fileURLWithPath: "/usr/bin/git"), arguments, in: directory ?? repo)
      try #require(r.status == 0, "git \(arguments): \(r.stderr)")
      return r.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Runs the script for issue 7 in `directory`, the repository when nil, with `bin` as NOTCHED_BIN, the built
    /// notched's absolute path when nil.
    func script(
      bin: String? = nil, in directory: URL? = nil
    ) throws -> (status: Int32, stdout: String, stderr: String) {
      let path = stubs.path + ":" + (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin")
      return try run(
        URL(fileURLWithPath: "/bin/sh"), [repo.appendingPathComponent("scripts/receive-profile.sh").path, "7", "main"],
        in: directory ?? repo, environment: ["PATH": path, "NOTCHED_BIN": try bin ?? notchedBinary().path])
    }
  }

  static let repoRoot = root

  @Test func theScriptChangesNothingOnGitHubAndRepeats() throws {
    let later = try laterHandFit()
    let box = try Sandbox(profile: try later.fileBytes(), digest: later.digest)
    defer { try? FileManager.default.removeItem(at: box.root) }
    let originBefore = try box.git(["ls-remote", box.origin.path])
    let headBefore = try box.git(["rev-parse", "HEAD"])
    let first = try box.script()
    #expect(first.status == 0, "\(first.stderr)")
    #expect(first.stdout.contains("branch profile/7: feat: Add the profile \(later.id) (#7)"), "\(first.stdout)")
    #expect(first.stdout.contains("next: git push -u origin profile/7"), "\(first.stdout)")
    let branch = try box.git(["rev-parse", "profile/7"])
    let tree = try box.git(["rev-parse", "profile/7^{tree}"])
    let second = try box.script()
    #expect(second.status == 0, "\(second.stderr)")
    #expect(try box.git(["rev-parse", "profile/7"]) == branch, "a second run gives the same commit")
    #expect(try box.git(["rev-parse", "profile/7^{tree}"]) == tree)
    // nothing reached GitHub: gh only read the issue, the remote is as it was, the checkout untouched
    let calls = try String(contentsOf: box.log, encoding: .utf8).split(separator: "\n")
    #expect(!calls.isEmpty)
    #expect(calls.allSatisfy { $0.hasPrefix("issue view 7 ") || $0.hasPrefix("curl ") }, "\(calls)")
    #expect(try box.git(["ls-remote", box.origin.path]) == originBefore)
    #expect(try box.git(["rev-parse", "HEAD"]) == headBefore)
    #expect(try box.git(["status", "--porcelain"]).isEmpty)
    // the branch holds the profile, the entry that keeps the published one in use, and the comparison
    let files = try box.git(["diff", "--name-only", "main", "profile/7"]).split(separator: "\n").map(String.init)
    #expect(files.contains("Sources/NotchedProfiles/Profiles/\(later.id).json"), "\(files)")
    #expect(files.contains("Sources/NotchedProfiles/Profiles/preferred.json"), "\(files)")
    #expect(files.contains("Sources/NotchedCore/Profile/PreferredData.swift"), "\(files)")
    let preferred = try box.git(["show", "profile/7:Sources/NotchedProfiles/Profiles/preferred.json"])
    #expect(preferred.contains("Mac17,2-3024x1964-hand-fit-2026-11-07"))
    let message = try box.git(["log", "-1", "--format=%B", "profile/7"])
    #expect(message.contains("disagrees: largest distance"), "\(message)")
    #expect(message.contains("at the left lower corner") && message.hasSuffix("Closes #7"), "\(message)")
    // the message is the pull request's description: it names the file within the repository, and no folder of this
    // computer
    #expect(message.contains("wrote Sources/NotchedProfiles/Profiles/\(later.id).json"), "\(message)")
    let scratchFolder = box.root.resolvingSymlinksInPath().path
    for absolute in [box.root.path, scratchFolder, NSHomeDirectory(), "/Users/", "/home/", "/private/", "/var/"] {
      #expect(!message.contains(absolute), "the message names \(absolute): \(message)")
    }
  }

  /// A NOTCHED_BIN relative to the folder the script is run from still runs once the script is in its worktree.
  @Test func aRelativeNotchedBinRuns() throws {
    let later = try laterHandFit()
    let box = try Sandbox(profile: try later.fileBytes(), digest: later.digest)
    defer { try? FileManager.default.removeItem(at: box.root) }
    let r = try box.script(bin: "./notched", in: try notchedBinary().deletingLastPathComponent())
    #expect(r.status == 0, "\(r.stderr)")
    #expect(!(try box.git(["branch", "--list", "profile/7"]).isEmpty))
  }

  @Test func theScriptStopsOnARefusedProfile() throws {
    let box = try Sandbox(profile: Array("{\"schema\": \"0.3\", \"contributor\": \"/Users/someone\"}".utf8))
    defer { try? FileManager.default.removeItem(at: box.root) }
    let r = try box.script()
    #expect(r.status == 1)
    #expect(r.stderr.contains("refused: the profile names a file path"), "\(r.stderr)")
    #expect(r.stderr.contains("receive-profile: issue 7: not received"), "\(r.stderr)")
    #expect(try box.git(["branch", "--list", "profile/7"]).isEmpty)
  }

  /// The script cuts a download at one byte over `notched receive`'s limit, so receive refuses it itself.
  @Test func theScriptsLimitIsReceives() throws {
    let text = try String(contentsOf: root.appendingPathComponent("scripts/receive-profile.sh"), encoding: .utf8)
    #expect(text.contains("limit=\(Operations.receiveLimit)\n"))
    #expect(text.contains("profile/"))
  }
}
