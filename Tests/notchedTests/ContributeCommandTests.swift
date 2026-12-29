import Foundation
import NotchedCore
import NotchedTestSupport
import Testing

private final class Marker {}

private func binary() throws -> URL {
  #if os(macOS)
    let products = Bundle(for: Marker.self).bundleURL.deletingLastPathComponent()
  #else
    let products = Bundle.main.bundleURL
  #endif
  let url = products.appendingPathComponent("notched")
  try #require(FileManager.default.isExecutableFile(atPath: url.path), "no notched at \(url.path)")
  return url
}

private let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()
private let seedVector = packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json").path
private let formPrefix = "https://github.com/toshrun/notched/issues/new?template="

private func run(_ arguments: [String]) throws -> (status: Int32, stdout: String, stderr: String) {
  let process = Process()
  process.executableURL = try binary()
  process.arguments = arguments
  process.currentDirectoryURL = packageRoot
  let out = Pipe()
  let err = Pipe()
  process.standardOutput = out
  process.standardError = err
  try process.run()
  let data = out.fileHandleForReading.readDataToEndOfFile()
  let errData = err.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  return (process.terminationStatus, String(decoding: data, as: UTF8.self), String(decoding: errData, as: UTF8.self))
}

private func scratch() throws -> URL {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notched-contribute-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  return dir
}

/// A profile file with more problems than a short list shows.
private let badProfile = Array(#"{"schema": "notched-profile/0.0", "status": "certain"}"#.utf8)

/// `notched contribute PROFILE`: validates, then prints or opens the pre-filled "Submit a profile" form. Every case
/// passes `--no-open`, so no test opens a browser.
@Suite struct ContributeCommandTests {
  @Test func aValidProfilePrintsTheFormAndTheNextStep() throws {
    let r = try run(["contribute", "vectors/profile-synthetic-seed.json", "--no-open"])
    #expect(r.status == 0, "\(r.stderr)")
    #expect(r.stdout.contains("\n" + "form: " + formPrefix + "submit-profile.yml&digest=sha256%3A"), "\(r.stdout)")
    #expect(r.stdout.hasPrefix("vectors/profile-synthetic-seed.json: valid, status seed\n"))
    #expect(r.stdout.contains("next: attach vectors/profile-synthetic-seed.json to the form"))
  }

  /// One JSON object, with exactly the keys a caller needs; the address holds the file's name and never its folder.
  @Test func theJSONIsTheFileAndTheFormAlone() throws {
    let r = try run(["contribute", seedVector, "--no-open", "--json"])
    #expect(r.status == 0, "\(r.stderr)")
    #expect(r.stdout.split(separator: "\n").count == 1)
    let doc = try JSONValue.parse(Array(r.stdout.utf8))
    #expect(Set(try #require(doc.objectValue).keys) == ["ok", "file", "form"])
    #expect(doc["ok"] == .bool(true) && doc["file"] == .string(seedVector))
    let form = try #require(doc["form"]?.stringValue)
    #expect(form.hasPrefix(formPrefix + "submit-profile.yml&"))
    let decoded = try #require(form.removingPercentEncoding)
    #expect(decoded.contains("validate=profile-synthetic-seed.json: valid, status seed"), "\(decoded)")
    #expect(!decoded.contains(packageRoot.path) && !decoded.contains("vectors/"), "\(decoded)")
  }

  /// No Mac's display is the synthetic seed's (Test1,1), so the form's Display field is left out and one line says so:
  /// on standard output in text, on standard error alone with --json, whose output stays the three keys.
  @Test(.enabled(if: hasActiveBuiltInDisplay, "needs an active display"))
  func anotherMacsDisplayIsLeftOutOfTheForm() throws {
    let note = "display: left out, as this Mac is not the profile's (Test1,1, panel 3024×1964)"
    let text = try run(["contribute", "vectors/profile-synthetic-seed.json", "--no-open"])
    #expect(text.status == 0, "\(text.stderr)")
    #expect(!text.stdout.contains("&identify="), "\(text.stdout)")
    #expect(text.stdout.split(separator: "\n").filter { $0.hasPrefix(note) }.count == 1, "\(text.stdout)")

    let json = try run(["contribute", "vectors/profile-synthetic-seed.json", "--no-open", "--json"])
    #expect(json.status == 0, "\(json.stderr)")
    let doc = try JSONValue.parse(Array(json.stdout.utf8))
    #expect(Set(try #require(doc.objectValue).keys) == ["ok", "file", "form"])
    #expect(doc["form"]?.stringValue?.contains("&identify=") == false)
    #expect(!json.stdout.contains(note) && json.stderr.contains(note + ";"), "\(json.stderr)")
  }

  /// No Mac's display is the synthetic seed's, so wherever it runs, with a display read or none, the form has no
  /// Display field and one `display: left out, ...` line says so and how to fill it in: on standard output in text, on
  /// standard error alone with --json.
  @Test func aLeftOutDisplayIsAlwaysSaid() throws {
    let note = "display: left out, as "
    let next = "fill in the form's Display field with `notched identify` run on "
    let text = try run(["contribute", "vectors/profile-synthetic-seed.json", "--no-open"])
    #expect(text.status == 0, "\(text.stderr)")
    let lines = text.stdout.split(separator: "\n").filter { $0.hasPrefix(note) }
    #expect(lines.count == 1 && lines.allSatisfy { $0.contains(next) }, "\(text.stdout)")

    let json = try run(["contribute", "vectors/profile-synthetic-seed.json", "--no-open", "--json"])
    #expect(json.status == 0, "\(json.stderr)")
    #expect(!json.stdout.contains(note), "\(json.stdout)")
    let errLines = json.stderr.split(separator: "\n").filter { $0.hasPrefix(note) }
    #expect(errLines.count == 1 && errLines.allSatisfy { $0.contains(next) }, "\(json.stderr)")
  }

  @Test func anInvalidProfileGivesNoAddressAndNamesEveryProblem() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("bad.json")
    try Data(badProfile).write(to: file)
    let problems = try validateProfile(bytes: badProfile).problems
    #expect(problems.count >= 6)

    let text = try run(["contribute", file.path, "--no-open"])
    #expect(text.status == 1)
    #expect(!text.stdout.contains(formPrefix) && !text.stderr.contains(formPrefix), "\(text.stdout)")
    for p in problems { #expect(text.stderr.contains("  \(p)\n"), "missing: \(p)") }

    let json = try run(["contribute", file.path, "--no-open", "--json"])
    #expect(json.status == 1)
    let doc = try JSONValue.parse(Array(json.stdout.utf8))
    #expect(doc["ok"] == .bool(false) && doc["error"] == .string("profile"))
    let message = try #require(doc["message"]?.stringValue)
    for p in problems { #expect(message.contains(p), "missing: \(p)") }
  }

  /// `report --contribute --json` gives the record's envelope with the file it wrote, the form's address, and whether the
  /// address carries the record.
  @Test(.enabled(if: hasActiveBuiltInDisplay, "needs an active built-in display"))
  func reportContributeJSONNamesTheFileAndTheForm() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("record.json").path
    let r = try run(["report", "--contribute", "--no-open", "--json", "--out", file])
    #expect(r.status == 0, "\(r.stderr)")
    #expect(r.stdout.split(separator: "\n").count == 1)
    let doc = try JSONValue.parse(Array(r.stdout.utf8))
    #expect(Set(try #require(doc.objectValue).keys) == ["ok", "trust", "record", "file", "form", "recordInForm"])
    #expect(doc["file"] == .string(file) && FileManager.default.fileExists(atPath: file))
    #expect(doc["form"]?.stringValue?.hasPrefix(formPrefix + "submit-record.yml&record=") == true)
    #expect(doc["recordInForm"] == .bool(true), "a record with the outline still fits in the address")
  }
}
