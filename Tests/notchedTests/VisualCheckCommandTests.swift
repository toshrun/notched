// `notched validate` on visual-check records: alone, against a folder of profiles, and that a record changes nothing a
// profile says of itself.
import Foundation
import NotchedCore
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

private let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()
private let checks = packageRoot.appendingPathComponent("vectors/visual-check-1")
private let vectorsFolder = packageRoot.appendingPathComponent("vectors").path
private let openCornersFolder = packageRoot.appendingPathComponent("vectors/schema-0.7").path
private let seedVector = packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json").path
private let nativeRecord = packageRoot.appendingPathComponent(
  "vectors/reported-geometry-1/record-synthetic-native.json"
).path

private func check(_ name: String) -> String { checks.appendingPathComponent(name).path }

private func notched(_ arguments: [String]) throws -> (status: Int32, stdout: String, stderr: String) {
  let process = Process()
  process.executableURL = try notchedBinary()
  process.arguments = arguments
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

/// The problems `validate --json` lists for the one file.
private func problems(_ arguments: [String]) throws -> (status: Int32, problems: [String]) {
  let r = try notched(["validate"] + arguments + ["--json"])
  let doc = try JSONValue.parse(Array(r.stdout.utf8))
  let file = try #require(doc["files"]?.arrayValue?.first, "\(r.stdout) \(r.stderr)")
  return (r.status, (file["problems"]?.arrayValue ?? []).compactMap(\.stringValue))
}

@Suite struct VisualCheckCommandTests {
  @Test(arguments: ["record-synthetic-crisp.json", "record-synthetic-glow.json"])
  func validateAcceptsAGoodRecordAloneAndAgainstItsProfile(name: String) throws {
    #expect(try problems([check(name)]) == (0, []))
    #expect(try problems([check(name), "--profiles", vectorsFolder]) == (0, []))
    let text = try notched(["validate", check(name)])
    #expect(text.status == 0 && text.stdout.contains("valid record"), "\(text.stdout)")
    let doc = try JSONValue.parse(Array(try notched(["validate", check(name), "--json"]).stdout.utf8))
    #expect(doc["files"]?.arrayValue?.first?["schema"] == .string("visual-check-1"))
  }

  @Test func validateNamesTheProblemOfARecordAlone() throws {
    let cases: [(String, String)] = [
      ("record-synthetic-glow-marked.json", "glow-not-for-judging: "),
      ("record-synthetic-duplicate.json", "segment-duplicate: "),
      ("record-synthetic-misfit-on-fit.json", "/"),
      ("record-synthetic-unknown-segment.json", "/"),
    ]
    for (name, prefix) in cases {
      let r = try problems([check(name)])
      #expect(r.status == 1 && r.problems.count >= 1 && r.problems.allSatisfy { $0.hasPrefix(prefix) }, "\(name) \(r)")
      let withFolder = try problems([check(name), "--profiles", vectorsFolder])
      #expect(withFolder.status == 1 && withFolder.problems.first?.hasPrefix(prefix) == true, "\(name) \(withFolder)")
    }
  }

  @Test func validateWithProfilesRefusesWhatOnlyTheProfileCanTell() throws {
    // valid alone, refused against the profile found by id and digest
    let cases: [(name: String, folder: String, prefix: String)] = [
      ("record-synthetic-ring-on-notch.json", vectorsFolder, "segment-not-in-profile: "),
      ("record-synthetic-wrong-digest.json", vectorsFolder, "profile-mismatch: "),
      ("record-synthetic-unmeasured-corner.json", openCornersFolder, "segment-not-in-profile: "),
    ]
    for (name, folder, prefix) in cases {
      #expect(try problems([check(name)]) == (0, []), "\(name) alone")
      let r = try problems([check(name), "--profiles", folder])
      #expect(r.status == 1 && r.problems.count == 1 && r.problems[0].hasPrefix(prefix), "\(name) \(r)")
    }
    let unmeasured = try problems([check("record-synthetic-unmeasured-corner.json"), "--profiles", openCornersFolder])
    #expect(unmeasured.problems[0].contains("corner-bottom-right"), "\(unmeasured)")
  }

  @Test func validateWithProfilesNamesAProfileThatIsNotFound() throws {
    let empty = FileManager.default.temporaryDirectory.appendingPathComponent("no-profiles-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: empty) }
    let r = try problems([check("record-synthetic-crisp.json"), "--profiles", empty.path])
    #expect(r.status == 1 && r.problems.count == 1 && r.problems[0].hasPrefix("profile-not-found: "), "\(r)")
    // the folder of another profile has not the record's id
    let other = try problems([check("record-synthetic-crisp.json"), "--profiles", openCornersFolder])
    #expect(other.problems.count == 1 && other.problems[0].hasPrefix("profile-not-found: "), "\(other)")
  }

  @Test func validateNamesAProfilesFolderThatIsMissingOrNotAFolder() throws {
    let missing = FileManager.default.temporaryDirectory.appendingPathComponent("no-such-" + UUID().uuidString).path
    let missingRun = try notched(["validate", check("record-synthetic-crisp.json"), "--profiles", missing])
    #expect(missingRun.status != 0 && missingRun.stderr.contains(missing), "\(missingRun)")
    #expect(!missingRun.stdout.contains("profile-not-found") && !missingRun.stderr.contains("profile-not-found"))
    // a file is not a folder
    let file = check("record-synthetic-glow.json")
    let fileRun = try notched(["validate", check("record-synthetic-crisp.json"), "--profiles", file])
    #expect(fileRun.status != 0 && fileRun.stderr.contains(file), "\(fileRun)")
    #expect(!fileRun.stdout.contains("profile-not-found") && !fileRun.stderr.contains("profile-not-found"))
  }

  /// A record beside a profile changes nothing that `show` and `doctor` say of it.
  @Test func aRecordChangesNeitherShowNorDoctor() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("with-record-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.copyItem(atPath: seedVector, toPath: folder.appendingPathComponent("seed.json").path)
    func report() throws -> [String] {
      let show = try notched(["show", folder.appendingPathComponent("seed.json").path, "--json"])
      let doctor = try notched(["doctor", "--record", nativeRecord, "--profiles", folder.path, "--no-seeds", "--json"])
      #expect(show.status == 0 && doctor.status == 0, "\(show.stderr) \(doctor.stderr)")
      return [show.stdout, doctor.stdout]
    }
    let before = try report()
    #expect(before[1].contains("\"seed\""), "\(before[1])")
    for name in ["record-synthetic-crisp.json", "record-synthetic-misfit-on-fit.json"] {
      try FileManager.default.copyItem(atPath: check(name), toPath: folder.appendingPathComponent(name).path)
    }
    #expect(try report() == before)
    // validating a record against the folder leaves the profile's bytes as they were
    let bytes = try Data(contentsOf: URL(fileURLWithPath: seedVector))
    _ = try notched(["validate", check("record-synthetic-crisp.json"), "--profiles", folder.path])
    #expect(try Data(contentsOf: URL(fileURLWithPath: seedVector)) == bytes)
    #expect(try report() == before)
  }
}
