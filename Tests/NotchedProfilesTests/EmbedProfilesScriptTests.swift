// scripts/embed-profiles.sh writes each published file as base64 alone, so no file's text is read as Swift: run on a
// copy of itself in a scratch tree of hostile files, and read in the committed output.
import Foundation
import NotchedCore
import NotchedProfiles
import Testing

private let repoRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()

/// The paths the script writes, relative to its tree.
private let outputs = ["Sources/NotchedProfiles/EmbeddedData.swift", "Sources/NotchedCore/Profile/PreferredData.swift"]

/// Runs `executable` with `arguments` in `directory`, with `environment` added.
private func run(
  _ executable: String, _ arguments: [String], in directory: URL, environment: [String: String] = [:]
) throws -> (status: Int32, output: String) {
  let process = Process()
  process.executableURL = URL(fileURLWithPath: executable)
  process.arguments = arguments
  process.currentDirectoryURL = directory
  process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new }
  let pipe = Pipe()
  process.standardOutput = pipe
  process.standardError = pipe
  try process.run()
  let data = pipe.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}

/// Each string literal of a generated file, in order, as its lines with the indentation removed.
private func literals(in source: String) -> [[String]] {
  var found: [[String]] = []
  var current: [String]?
  for line in source.split(separator: "\n", omittingEmptySubsequences: false) {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    if current != nil {
      if trimmed == "\"\"\"" {
        found.append(current!)
        current = nil
      } else {
        current!.append(trimmed)
      }
    } else if trimmed.hasSuffix("\"\"\"") {
      current = []
    }
  }
  return found
}

/// Whether `line` is a non-empty run of the base64 alphabet.
private func inAlphabet(_ line: String) -> Bool {
  !line.isEmpty
    && line.unicodeScalars.allSatisfy {
      ("A"..."Z").contains($0) || ("a"..."z").contains($0) || ("0"..."9").contains($0)
        || "+/=".unicodeScalars.contains($0)
    }
}

/// Bytes no literal may break on: every printable ASCII character, tab, carriage return, line feed, NUL, DEL, 0xFF,
/// runs of quotation marks and number signs, delimiters and interpolations of every kind, a line of only `"""`,
/// non-ASCII text, and no final newline. `tag` tells the three files apart.
private func hostileBytes(_ tag: String) -> [UInt8] {
  var bytes = Array(tag.utf8) + Array(0x20...0x7E) + [0x09, 0x0D, 0x0A, 0x00, 0x7F, 0xFF]
  bytes += Array(
    "\"\"\"\"\"\"\"\" ######## \"\"\"# #\"\"\" \\(x) \\#(x) \\##(x) \"#\n\"\"\"\n\"\"\"#\n#\"\n".utf8)
  bytes += Array("Café, naïve, 日本語, 🙂 \u{2028} \u{FEFF}".utf8)
  bytes += Array("\n\"\"\"##".utf8)
  return bytes
}

@Suite struct EmbedProfilesScriptTests {
  /// A scratch tree holding the script, the format settings, and `files` at their paths; the output folders exist.
  private func tree(_ files: [String: [UInt8]]) throws -> URL {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("notched-embed-\(UUID().uuidString)")
    for path in ["scripts/embed-profiles.sh", ".swift-format"] {
      let to = root.appendingPathComponent(path)
      try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
      try fm.copyItem(at: repoRoot.appendingPathComponent(path), to: to)
    }
    for path in outputs {
      try fm.createDirectory(
        at: root.appendingPathComponent(path).deletingLastPathComponent(), withIntermediateDirectories: true)
    }
    for (path, bytes) in files {
      let to = root.appendingPathComponent(path)
      try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(bytes).write(to: to)
    }
    return root
  }

  private let hostile = [
    "Sources/NotchedProfiles/Profiles/hostile.json": hostileBytes("profile"),
    "Sources/NotchedProfiles/Profiles/preferred.json": hostileBytes("preferred"),
    "Sources/NotchedProfiles/Catalogue/models.json": hostileBytes("catalogue"),
  ]

  private func script(in root: URL, environment: [String: String] = [:]) throws -> (status: Int32, output: String) {
    try run(
      "/bin/sh", [root.appendingPathComponent("scripts/embed-profiles.sh").path], in: root, environment: environment)
  }

  /// Hostile files give source that type-checks, every payload line is base64, and the library's decoder gives each
  /// file back byte for byte.
  @Test func hostileFilesComeBackByteForByte() throws {
    let root = try tree(hostile)
    defer { try? FileManager.default.removeItem(at: root) }
    let r = try script(in: root)
    #expect(r.status == 0, "\(r.output)")
    let paths = outputs.map { root.appendingPathComponent($0).path }
    let check = try run("/usr/bin/env", ["swiftc", "-typecheck"] + paths, in: root)
    #expect(check.status == 0, "\(check.output)")
    let embedded = try String(contentsOfFile: paths[0], encoding: .utf8)
    let preferred = try String(contentsOfFile: paths[1], encoding: .utf8)
    #expect(embedded.contains("name: \"hostile.json\","))
    let found = literals(in: embedded) + literals(in: preferred)
    let names = ["profile", "catalogue", "preferred"]
    let files = [
      "Sources/NotchedProfiles/Profiles/hostile.json", "Sources/NotchedProfiles/Catalogue/models.json",
      "Sources/NotchedProfiles/Profiles/preferred.json",
    ]
    try #require(found.count == 3, "\(found.count) literals")
    for (i, lines) in found.enumerated() {
      #expect(lines.allSatisfy(inAlphabet), "\(names[i]): \(lines.filter { !inAlphabet($0) })")
      #expect(lines.dropLast().allSatisfy { $0.count == 76 }, "\(names[i]): lines of 76")
      let bytes = embeddedFileBytes(base64: lines.joined(separator: "\n"))
      #expect(bytes == hostile[files[i]], "\(names[i])")
    }
  }

  /// A base64 that prints a delimiter stops the script, which names the file and leaves the old outputs as they were.
  @Test func aPayloadOutsideTheAlphabetStopsTheScript() throws {
    let root = try tree(hostile)
    defer { try? FileManager.default.removeItem(at: root) }
    for path in outputs { try Data("old \(path)\n".utf8).write(to: root.appendingPathComponent(path)) }
    let stubs = root.appendingPathComponent("stubs")
    try FileManager.default.createDirectory(at: stubs, withIntermediateDirectories: true)
    let stub = stubs.appendingPathComponent("base64")
    try Data("#!/bin/sh\ncat >/dev/null\nprintf '%s\\n' '\"\"\"#'\n".utf8).write(to: stub)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stub.path)
    let path = stubs.path + ":" + (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin")
    let r = try script(in: root, environment: ["PATH": path])
    #expect(r.status != 0, "\(r.output)")
    #expect(r.output.contains("Sources/NotchedProfiles/Profiles/hostile.json"), "\(r.output)")
    for path in outputs {
      #expect(try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8) == "old \(path)\n")
    }
  }

  /// A file name outside `A-Za-z0-9,._-` stops the script, which names the file and writes nothing.
  @Test func aFileNameOutsideItsAlphabetStopsTheScript() throws {
    var files = hostile
    files["Sources/NotchedProfiles/Profiles/x\".json"] = Array("{}\n".utf8)
    let root = try tree(files)
    defer { try? FileManager.default.removeItem(at: root) }
    for path in outputs { try Data("old \(path)\n".utf8).write(to: root.appendingPathComponent(path)) }
    let r = try script(in: root)
    #expect(r.status != 0, "\(r.output)")
    #expect(r.output.contains("x\".json"), "\(r.output)")
    for path in outputs {
      #expect(try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8) == "old \(path)\n")
    }
  }
}

/// The committed output of the script holds each published file as base64 alone.
@Suite struct EmbeddedSourceTests {
  @Test func everyPayloadLineIsBase64() throws {
    let sources = repoRoot.appendingPathComponent("Sources")
    let profiles = try FileManager.default.contentsOfDirectory(
      atPath: sources.appendingPathComponent("NotchedProfiles/Profiles").path
    ).filter(isProfileFileName)
    let embedded = try String(contentsOf: repoRoot.appendingPathComponent(outputs[0]), encoding: .utf8)
    let preferred = try String(contentsOf: repoRoot.appendingPathComponent(outputs[1]), encoding: .utf8)
    // one literal per published profile, then the catalogue; and preferred.json
    #expect(literals(in: embedded).count == profiles.count + 1)
    #expect(literals(in: preferred).count == 1)
    for (name, source) in [("EmbeddedData.swift", embedded), ("PreferredData.swift", preferred)] {
      #expect(!source.contains("#\""), "\(name) holds a raw string delimiter")
      for lines in literals(in: source) {
        #expect(!lines.isEmpty && lines.allSatisfy(inAlphabet), "\(name): \(lines.filter { !inAlphabet($0) })")
      }
    }
  }
}
