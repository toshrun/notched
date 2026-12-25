import Foundation
import NotchedCore
import NotchedTestSupport
import Testing

private final class Marker {}

private func products() -> URL {
  #if os(macOS)
    return Bundle(for: Marker.self).bundleURL.deletingLastPathComponent()
  #else
    return Bundle.main.bundleURL
  #endif
}

private func executable(_ name: String) throws -> URL {
  let url = products().appendingPathComponent(name)
  try #require(FileManager.default.isExecutableFile(atPath: url.path), "no \(name) at \(url.path)")
  return url
}

private let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()
private let seedVector = packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json")
private let holeVector = packageRoot.appendingPathComponent("vectors/schema-0.4/profile-synthetic-hole.json")
private let nativeRecord = packageRoot.appendingPathComponent(
  "vectors/reported-geometry-1/record-synthetic-native.json"
).path

/// Runs `name` with `arguments`, `input` on its standard input.
private func run(_ arguments: [String], program name: String = "notched", input: String? = nil) throws -> (
  status: Int32, stdout: String, stderr: String
) {
  let process = Process()
  process.executableURL = try executable(name)
  process.arguments = arguments
  let stdin = Pipe()
  let out = Pipe()
  let err = Pipe()
  process.standardInput = stdin
  process.standardOutput = out
  process.standardError = err
  try process.run()
  if let input { stdin.fileHandleForWriting.write(Data(input.utf8)) }
  try stdin.fileHandleForWriting.close()
  let data = out.fileHandleForReading.readDataToEndOfFile()
  let errData = err.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  return (process.terminationStatus, String(decoding: data, as: UTF8.self), String(decoding: errData, as: UTF8.self))
}

/// A new folder holding copies of `files`, removed by the caller.
private func folder(_ files: [URL] = []) throws -> URL {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent("repeated-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  for f in files { try FileManager.default.copyItem(at: f, to: dir.appendingPathComponent(f.lastPathComponent)) }
  return dir
}

/// An MCP server's answer to initialize and to one `get_profile` call: the call's result.
private func getProfile(_ program: String, _ arguments: [String], profile: String) throws -> JSONValue {
  let lines = [
    #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#,
    #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"get_profile","arguments":{"profile":"\#(profile)"}}}"#,
  ]
  let r = try run(arguments, program: program, input: lines.joined(separator: "\n") + "\n")
  #expect(r.status == 0, "\(r.stderr)")
  let replies = r.stdout.split(separator: "\n").map(String.init)
  try #require(replies.count == 2, "\(r.stdout)")
  return try #require(try JSONValue.parse(Array(replies[1].utf8))["result"])
}

/// `--profiles` repeated: every folder is searched, whichever comes first. A command that kept only the last folder
/// fails the order with the needed folder first.
@Suite struct RepeatedProfilesTests {
  /// Runs `arguments` with `--profiles` naming the seed's folder and an empty one, in both orders.
  func inBothOrders(
    _ arguments: [String], sourceLocation: SourceLocation = #_sourceLocation,
    check: ((status: Int32, stdout: String, stderr: String)) throws -> Void
  ) throws {
    let withSeed = try folder([seedVector])
    let empty = try folder()
    defer {
      try? FileManager.default.removeItem(at: withSeed)
      try? FileManager.default.removeItem(at: empty)
    }
    for order in [[withSeed, empty], [empty, withSeed]] {
      try check(try run(arguments + order.flatMap { ["--profiles", $0.path] }))
    }
  }

  @Test func showSearchesEveryFolder() throws {
    try inBothOrders(["show", "synthetic-seed", "--no-seeds", "--json"]) { r in
      #expect(r.status == 0, "\(r.stderr) \(r.stdout)")
    }
  }

  @Test func compareSearchesEveryFolder() throws {
    try inBothOrders(["compare", "synthetic-seed", "--record", nativeRecord, "--no-seeds", "--json"]) { r in
      #expect(r.status == 0, "\(r.stderr) \(r.stdout)")
    }
  }

  @Test func exportSearchesEveryFolder() throws {
    try inBothOrders(["export", "synthetic-seed", "--format", "svg-path", "--json"]) { r in
      #expect(r.status == 0, "\(r.stderr) \(r.stdout)")
    }
  }

  @Test func designSearchesEveryFolder() throws {
    try inBothOrders(["design", "synthetic-seed", "--json"]) { r in
      #expect(r.status == 0, "\(r.stderr) \(r.stdout)")
    }
  }

  @Test func validateShapeSearchesEveryFolder() throws {
    try inBothOrders([
      "validate-shape", "synthetic-seed", "--path", "M1328 0 L1696 0 L1696 64 L1328 64 Z", "--tolerance", "9", "--json",
    ]) { r in
      #expect(r.status == 0, "\(r.stderr) \(r.stdout)")
      let doc = try JSONValue.parse(Array(r.stdout.utf8))
      #expect(doc["within"] == .bool(true), "\(r.stdout)")
    }
  }

  @Test func doctorSearchesEveryFolder() throws {
    try inBothOrders(["doctor", "--record", nativeRecord, "--no-seeds", "--json"]) { r in
      #expect(r.status == 0, "\(r.stderr) \(r.stdout)")
      let doc = try JSONValue.parse(Array(r.stdout.utf8))
      #expect(doc["profile"]?["id"] == .string("synthetic-seed"), "\(r.stdout)")
    }
  }

  @Test func oneFolderStillWorks() throws {
    let withSeed = try folder([seedVector])
    defer { try? FileManager.default.removeItem(at: withSeed) }
    let r = try run(["show", "synthetic-seed", "--no-seeds", "--json", "--profiles", withSeed.path])
    #expect(r.status == 0, "\(r.stderr)")
  }

  /// A profile keyed to this Mac's built-in display, so `identify` lists it under that display.
  @Test(.enabled(if: hasActiveBuiltInDisplay, "needs an active built-in display"))
  func identifySearchesEveryFolder() throws {
    let scratch = try folder()
    defer { try? FileManager.default.removeItem(at: scratch) }
    let recordPath = scratch.appendingPathComponent("record.json").path
    let report = try run(["report", "--out", recordPath])
    try #require(report.status == 0, "\(report.stderr)")
    var p = try loadProfile(atPath: seedVector.path)
    p.id = "repeat-identify"
    p.key = try loadReportedGeometry(atPath: recordPath).key
    let bytes = try p.sealed().fileBytes()
    try #require(try validateProfile(bytes: bytes).ok, "the profile for this Mac is valid")
    let withProfile = try folder()
    let empty = try folder()
    defer {
      try? FileManager.default.removeItem(at: withProfile)
      try? FileManager.default.removeItem(at: empty)
    }
    try Data(bytes).write(to: withProfile.appendingPathComponent("repeat-identify.json"))
    for order in [[withProfile, empty], [empty, withProfile]] {
      let r = try run(["identify", "--json", "--no-seeds"] + order.flatMap { ["--profiles", $0.path] })
      #expect(r.status == 0, "\(r.stderr)")
      #expect(r.stdout.contains("repeat-identify"), "\(r.stdout)")
    }
  }

  /// The union of the folders, in the order given: four files for each of two profiles, and SHA256SUMS.
  @Test func releaseAssetsReleasesEveryFolder() throws {
    let seeds = try folder([seedVector])
    let holes = try folder([holeVector])
    let out = FileManager.default.temporaryDirectory.appendingPathComponent("repeated-out-\(UUID().uuidString)")
    defer {
      for dir in [seeds, holes, out] { try? FileManager.default.removeItem(at: dir) }
    }
    let r = try run(["release-assets", "--out", out.path, "--profiles", seeds.path, "--profiles", holes.path, "--json"])
    #expect(r.status == 0, "\(r.stderr)")
    let written = try FileManager.default.contentsOfDirectory(atPath: out.path)
    #expect(written.count == 9, "\(written.sorted())")
    let check = try run(["release-assets", "--check", out.path, "--profiles", seeds.path, "--profiles", holes.path])
    #expect(check.status == 2, "\(check.stderr)")
  }

  /// The same file name with the same id in two folders: the clash names each file with its folder.
  @Test func releaseAssetsNamesTheFoldersOfAClash() throws {
    let first = try folder([seedVector])
    let second = try folder([seedVector])
    let out = FileManager.default.temporaryDirectory.appendingPathComponent("repeated-out-\(UUID().uuidString)")
    defer {
      for dir in [first, second, out] { try? FileManager.default.removeItem(at: dir) }
    }
    let r = try run(["release-assets", "--out", out.path, "--profiles", first.path, "--profiles", second.path])
    #expect(r.status == 1, "\(r.stderr)")
    let name = seedVector.lastPathComponent
    #expect(
      r.stderr.contains(
        "\(second.appendingPathComponent(name).path) and \(first.appendingPathComponent(name).path) have the same profile id synthetic-seed"
      ), "\(r.stderr)")
    #expect(!FileManager.default.fileExists(atPath: out.path), "nothing is written")
  }

  @Test(arguments: [["mcp"], []] as [[String]])
  func theMCPServerSearchesEveryFolder(prefix: [String]) throws {
    let program = prefix.isEmpty ? "notched-mcp" : "notched"
    let withSeed = try folder([seedVector])
    let empty = try folder()
    defer {
      try? FileManager.default.removeItem(at: withSeed)
      try? FileManager.default.removeItem(at: empty)
    }
    for order in [[withSeed, empty], [empty, withSeed]] {
      let result = try getProfile(
        program, prefix + order.flatMap { ["--profiles", $0.path] } + ["--no-seeds"], profile: "synthetic-seed")
      #expect(result["isError"] == .bool(false), "\(result)")
    }
  }
}

/// `--root DIR` on `notched mcp` and `notched-mcp`: a folder that is not one stops the server before it starts, and
/// a profile path outside every root is refused.
@Suite struct MCPRootOptionTests {
  @Test(arguments: [["mcp"], []] as [[String]])
  func aRootThatIsNotAFolderIsAUsageError(prefix: [String]) throws {
    let program = prefix.isEmpty ? "notched-mcp" : "notched"
    let missing = FileManager.default.temporaryDirectory.appendingPathComponent("no-root-\(UUID().uuidString)").path
    let r = try run(prefix + ["--root", missing, "--no-seeds"], program: program, input: "")
    #expect(r.status == 2, "\(r.stderr)")
    #expect(r.stderr.contains("--root \(missing) is not a folder"), "\(r.stderr)")
  }

  @Test func notchedMcpNeedsAValueForRoot() throws {
    let r = try run(["--root"], program: "notched-mcp", input: "")
    #expect(r.status == 2 && r.stderr.contains("--root needs a directory"), "\(r.stderr)")
  }

  @Test(arguments: [["mcp"], []] as [[String]])
  func aPathOutsideTheRootIsRefused(prefix: [String]) throws {
    let program = prefix.isEmpty ? "notched-mcp" : "notched"
    let inside = try folder([seedVector])
    let outside = try folder([seedVector])
    defer {
      try? FileManager.default.removeItem(at: inside)
      try? FileManager.default.removeItem(at: outside)
    }
    let arguments = prefix + ["--root", inside.path, "--no-seeds"]
    let name = seedVector.lastPathComponent
    let allowed = try getProfile(program, arguments, profile: inside.appendingPathComponent(name).path)
    #expect(allowed["isError"] == .bool(false), "\(allowed)")
    let refused = try getProfile(program, arguments, profile: outside.appendingPathComponent(name).path)
    #expect(refused["isError"] == .bool(true), "\(refused)")
    #expect(refused["structuredContent"]?["error"] == .string("usage"), "\(refused)")
  }

  /// Two `--root` folders: a path in the first is read, so a server that kept only the last root fails.
  @Test(arguments: [["mcp"], []] as [[String]])
  func everyRootIsKept(prefix: [String]) throws {
    let program = prefix.isEmpty ? "notched-mcp" : "notched"
    let first = try folder([seedVector])
    let second = try folder()
    defer {
      try? FileManager.default.removeItem(at: first)
      try? FileManager.default.removeItem(at: second)
    }
    let arguments = prefix + ["--root", first.path, "--root", second.path, "--no-seeds"]
    let r = try getProfile(program, arguments, profile: first.appendingPathComponent(seedVector.lastPathComponent).path)
    #expect(r["isError"] == .bool(false), "\(r)")
  }
}
