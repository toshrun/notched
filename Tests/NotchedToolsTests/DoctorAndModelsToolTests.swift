import Foundation
import NotchedCore
import NotchedTools
import Testing

private let nativeRecord = packageRoot.appendingPathComponent(
  "vectors/reported-geometry-1/record-synthetic-native.json"
)
.path

/// `doctor` and `models`: the documents `notched doctor --json` and `notched models --json` print, read-only.
@Suite struct DoctorAndModelsToolTests {
  func started(_ directories: [String]) throws -> MCPServer {
    var s = MCPServer(profileDirectories: directories)
    _ = try call(&s, #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#)
    return s
  }

  /// A new folder holding the synthetic seed, removed by the caller.
  func seedFolder() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("doctor-tool-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try FileManager.default.copyItem(
      at: URL(fileURLWithPath: seedVector), to: dir.appendingPathComponent("profile-synthetic-seed.json"))
    return dir
  }

  @Test func doctorWithARecordIsTheOperationsReport() throws {
    let vectors = packageRoot.appendingPathComponent("vectors").path
    var s = try started([vectors])
    let r = try #require(try tool(&s, "doctor", #"{"record":"\#(nativeRecord)"}"#)["result"])
    #expect(r["isError"] == .bool(false))
    let expected = Operations.doctor(
      record: try Operations.loadRecord(nativeRecord), profiles: Operations.profiles(in: [vectors]),
      catalogue: try Operations.catalogue(atPath: nil)
    ).json
    #expect(try r["structuredContent"]?.canonicalCompact() == (try expected.canonicalCompact()))
    #expect(r["structuredContent"]?["profile"]?["id"] == .string("synthetic-seed"))
  }

  /// The tool reads the seeds folder and says why it used the person's own seed, as `notched doctor` does.
  @Test func doctorSaysWhyItUsedAnOwnSeed() throws {
    let dir = try seedFolder()
    defer { try? FileManager.default.removeItem(at: dir) }
    var s = MCPServer(profileDirectories: [], publishedProfiles: [], seeds: .folder(dir.path))
    _ = try call(&s, #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#)
    let r = try #require(try tool(&s, "doctor", #"{"record":"\#(nativeRecord)"}"#)["result"])
    #expect(r["structuredContent"]?["profile"]?["id"] == .string("synthetic-seed"))
    #expect(r["structuredContent"]?["why"] == .string(DoctorReport.ownSeedWhy), "\(r)")
    var off = MCPServer(profileDirectories: [seedVectorFolder()], publishedProfiles: [], seeds: .off)
    _ = try call(&off, #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#)
    let plain = try #require(try tool(&off, "doctor", #"{"record":"\#(nativeRecord)"}"#)["result"])
    #expect(plain["structuredContent"]?["why"] == nil, "a profile from a directory is not an own seed")
  }

  private func seedVectorFolder() -> String { packageRoot.appendingPathComponent("vectors").path }

  /// The command line exits 4 when no profile matches; the tool returns the report, not an error.
  @Test func noMatchingProfileIsAResultNotAnError() throws {
    var s = try started([])
    let r = try #require(try tool(&s, "doctor", #"{"record":"\#(nativeRecord)"}"#)["result"])
    #expect(r["isError"] == .bool(false))
    #expect(r["structuredContent"]?["ok"] == .bool(false))
    #expect(r["structuredContent"]?["error"] == .string("no-profile"))
    #expect(r["structuredContent"]?["profile"] == .null)
    #expect(r["structuredContent"]?["next"] == .string("Fit it by hand: notched fit"))
  }

  @Test func aMissingRecordIsAFileError() throws {
    var s = try started([])
    let missing = FileManager.default.temporaryDirectory.appendingPathComponent("no-record-\(UUID().uuidString).json")
    let r = try #require(try tool(&s, "doctor", #"{"record":"\#(missing.path)"}"#)["result"])
    #expect(r["isError"] == .bool(true))
    #expect(r["structuredContent"]?["error"] == .string("file"))
  }

  /// On the main actor, as the reader requires: this Mac's report, or the `display` error `doctor --json` gives where
  /// there is no built-in display.
  @MainActor
  @Test func doctorWithoutARecordReadsThisMacOrIsADisplayError() throws {
    var s = try started([])
    let r = try #require(try tool(&s, "doctor", "{}")["result"])
    let expected: JSONValue
    do {
      let input = try Operations.doctorInput(record: nil)
      expected =
        Operations.doctor(
          record: input.record, profiles: Operations.profiles(in: []), catalogue: try Operations.catalogue(atPath: nil),
          outline: input.outline
        ).json
    } catch let e as NotchedError {
      #expect(e.code == .display)
      #expect(r["isError"] == .bool(true))
      #expect(r["structuredContent"]?["error"] == .string("display"))
      return
    }
    #expect(r["isError"] == .bool(false))
    #expect(try r["structuredContent"]?.canonicalCompact() == (try expected.canonicalCompact()))
  }

  @Test func modelsIsTheModelCoverageDocument() throws {
    let dir = try seedFolder()
    defer { try? FileManager.default.removeItem(at: dir) }
    var s = try started([dir.path])
    let r = try #require(try tool(&s, "models", "{}")["result"])
    #expect(r["isError"] == .bool(false))
    let expected = try Operations.modelCoverage(catalogue: nil, profileDirectories: [dir.path], recordDirectories: [])
    #expect(try r["structuredContent"]?.canonicalCompact() == (try expected.json.canonicalCompact()))
    let uncatalogued = r["structuredContent"]?["uncatalogued"]?.arrayValue ?? []
    #expect(uncatalogued.contains { $0["profile"]?["id"] == .string("synthetic-seed") }, "\(uncatalogued)")
  }

  @Test func modelsRefusesAnInvalidFileInAServerFolder() throws {
    let dir = try seedFolder()
    defer { try? FileManager.default.removeItem(at: dir) }
    try Data("{ nope".utf8).write(to: dir.appendingPathComponent("broken.json"))
    var s = try started([dir.path])
    let r = try #require(try tool(&s, "models", "{}")["result"])
    #expect(r["isError"] == .bool(true))
    #expect(r["structuredContent"]?["error"] == .string("profile"))
  }
}
