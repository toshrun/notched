import Foundation
import NotchedCore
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
private let seedVector = packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json")
private let nativeRecord = packageRoot.appendingPathComponent(
  "vectors/reported-geometry-1/record-synthetic-native.json"
).path

/// What `doctor` says when it used the person's own seed: the one sentence of `DoctorReport.ownSeedWhy`.
private let ownSeedWhy =
  "your own seed from the seeds folder, which answers before a published seed and yields only to a published measured profile"

private func run(_ arguments: [String]) throws -> (status: Int32, stdout: String, stderr: String) {
  let process = Process()
  process.executableURL = try binary()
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

/// A seeds folder holding the synthetic seed as NotchFit saves it, and one invalid file.
private func seedsFolder(broken: Bool = false) throws -> URL {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent("seed-cmd-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  try FileManager.default.copyItem(at: seedVector, to: dir.appendingPathComponent("Test1,1-3024x1964.json"))
  if broken { try Data("{ nope".utf8).write(to: dir.appendingPathComponent("broken.json")) }
  return dir
}

/// `--seeds DIR` and `--no-seeds` on the commands that read a profile; the seed is labelled `seed` throughout.
@Suite struct SeedCommandTests {
  @Test func doctorFindsASavedSeedAndNoSeedsLeavesItOut() throws {
    let dir = try seedsFolder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let with = try run(["doctor", "--record", nativeRecord, "--seeds", dir.path])
    #expect(with.status == 0, "\(with.stderr)")
    #expect(with.stdout.contains("Profile: synthetic-seed: seed (not authoritative)"), "\(with.stdout)")
    #expect(with.stdout.contains("Next: Measure it properly: docs/measuring.md"), "\(with.stdout)")
    #expect(with.stdout.contains("Why: \(ownSeedWhy)"), "\(with.stdout)")
    let without = try run(["doctor", "--record", nativeRecord, "--no-seeds"])
    #expect(!without.stdout.contains("Why:"), "\(without.stdout)")
    #expect(without.status == 4, "\(without.stderr)")
    #expect(without.stdout.contains("none published for Test1,1"), "\(without.stdout)")
    let json = try run(["doctor", "--record", nativeRecord, "--seeds", dir.path, "--json"])
    let doc = try JSONValue.parse(Array(json.stdout.utf8))
    #expect(doc["profile"]?["status"] == .string("seed") && doc["profile"]?["authoritative"] == .bool(false))
    #expect(doc["why"]?.stringValue == ownSeedWhy, "\(json.stdout)")
  }

  @Test func showAndCompareFindASeedByID() throws {
    let dir = try seedsFolder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let show = try run(["show", "synthetic-seed", "--seeds", dir.path, "--json"])
    #expect(show.status == 0, "\(show.stderr)")
    #expect(try JSONValue.parse(Array(show.stdout.utf8))["status"] == .string("seed"))
    let compare = try run(["compare", "synthetic-seed", "--seeds", dir.path, "--record", nativeRecord])
    #expect(compare.status == 0, "\(compare.stderr)")
    #expect(compare.stdout.contains("synthetic-seed (seed, not authoritative)"), "\(compare.stdout)")
    let none = try run(["show", "synthetic-seed", "--no-seeds", "--json"])
    #expect(none.status == 1, "\(none.stdout)")
  }

  @Test func anInvalidSeedIsSkippedAndNamedOnStandardError() throws {
    let dir = try seedsFolder(broken: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let r = try run(["doctor", "--record", nativeRecord, "--seeds", dir.path])
    #expect(r.status == 0, "\(r.stderr)")
    #expect(r.stderr.contains("seed skipped: broken.json"), "\(r.stderr)")
    #expect(!r.stdout.contains("broken"), "standard output holds the report only")
  }

  @Test func aMissingSeedsFolderIsNotAnError() throws {
    let missing = FileManager.default.temporaryDirectory.appendingPathComponent("no-such-\(UUID().uuidString)")
    let r = try run(["doctor", "--record", nativeRecord, "--seeds", missing.path])
    #expect(r.status == 4 && r.stderr.isEmpty, "\(r.stderr)")
  }

  @Test func bothOptionsTogetherAreAUsageError() throws {
    let r = try run(["doctor", "--record", nativeRecord, "--seeds", "/tmp", "--no-seeds"])
    #expect(r.status == 2, "\(r.stdout)\(r.stderr)")
    #expect(r.stderr.contains("--seeds and --no-seeds cannot be given together"), "\(r.stderr)")
  }

  /// The commands that derive from a profile, each with the arguments past its profile.
  private static let derivations: [(command: String, rest: [String])] = [
    ("export", ["--format", "svg-path"]),
    ("design", ["--offsets", "4"]),
    ("validate-shape", ["--path", "M1328 0 L1696 0 L1696 64 L1328 64 Z", "--tolerance", "9"]),
  ]

  @Test(arguments: derivations.map(\.command))
  func exportDesignAndValidateShapeFindASeedByID(command: String) throws {
    let rest = Self.derivations.first { $0.command == command }!.rest
    let dir = try seedsFolder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let found = try run([command, "synthetic-seed"] + rest + ["--seeds", dir.path])
    #expect(found.status == 0, "\(found.stderr)")
    #expect(found.stderr.contains("profile: synthetic-seed"), "\(found.stderr)")
    #expect(found.stderr.contains("status seed"), "\(found.stderr)")
    let json = try run([command, "synthetic-seed"] + rest + ["--seeds", dir.path, "--json"])
    #expect(json.status == 0, "\(json.stderr)")
    let doc = try JSONValue.parse(Array(json.stdout.utf8))
    let status = doc["profile"]?["status"] ?? doc["status"]
    #expect(status == .string("seed"), "\(json.stdout)")
  }

  @Test(arguments: derivations.map(\.command))
  func noSeedsLeavesTheSeedOutOfExportDesignAndValidateShape(command: String) throws {
    let rest = Self.derivations.first { $0.command == command }!.rest
    // the id is not found, as before seeds were read
    let r = try run([command, "synthetic-seed"] + rest + ["--no-seeds"])
    #expect(r.status == 1, "\(r.stdout)\(r.stderr)")
    #expect(r.stderr.contains("synthetic-seed"), "\(r.stderr)")
  }

  @Test(arguments: derivations.map(\.command))
  func bothSeedOptionsTogetherAreAUsageErrorInExportDesignAndValidateShape(command: String) throws {
    let rest = Self.derivations.first { $0.command == command }!.rest
    let r = try run([command, "synthetic-seed"] + rest + ["--seeds", "/tmp/seeds-dir", "--no-seeds"])
    #expect(r.status == 2, "\(r.stdout)\(r.stderr)")
    #expect(r.stderr.contains("--seeds and --no-seeds cannot be given together"), "\(r.stderr)")
  }
}
