import Foundation
import NotchedCore
import NotchedDesign
import NotchedTools
import Testing

#if canImport(NotchedMac)
  import NotchedMac
#endif

/// One operation, three callers: the Swift `Operations` function, the `notched` command, and the MCP tool give the same
/// JSON document for the same input (docs/agents.md, "Operations"). Each case parses what each surface printed and
/// compares the documents' values, so a surface that drifts in a number, a field, or a flag fails.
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
/// A schema 0.7 profile: a square corner, a corner left out, and no technology.
private let openCornersVector = packageRoot.appendingPathComponent(
  "vectors/schema-0.7/profile-synthetic-open-corners.json"
)
.path
private let outlinePicture = packageRoot.appendingPathComponent("vectors/shape-outline-synthetic.png").path
private let vectors = packageRoot.appendingPathComponent("vectors").path
private let nativeRecord = packageRoot.appendingPathComponent(
  "vectors/reported-geometry-1/record-synthetic-native.json"
)
.path

private func runCLI(_ arguments: [String]) throws -> (status: Int32, stdout: [UInt8], stderr: String) {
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
  return (process.terminationStatus, [UInt8](data), String(decoding: errData, as: UTF8.self))
}

private func callTool(
  _ name: String, _ arguments: String, directories: [String] = [], seeds: SeedSource = .off
) throws -> (
  isError: Bool, text: [UInt8], structured: JSONValue
) {
  var server = MCPServer(profileDirectories: directories, seeds: seeds)
  _ = server.handle(
    Array(#"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#.utf8))
  let request =
    #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"\#(name)","arguments":\#(arguments)}}"#
  let handled = server.handle(Array(request.utf8))
  let replyBytes = try #require(handled)
  let reply = try JSONValue.parse(replyBytes)
  let result = try #require(reply["result"])
  let text = try #require(result["content"]?[0]?["text"]?.stringValue)
  return (
    result["isError"] == .bool(true), Array(text.utf8), try #require(result["structuredContent"])
  )
}

/// The document in its canonical compact form: equal bytes mean equal values, whatever the layout it was printed in.
private func canonical(_ v: JSONValue) throws -> String { String(decoding: try v.canonicalCompact(), as: UTF8.self) }

/// Checks the CLI and the MCP tool against the operation's document. `sameBytes` is false for the one pair that
/// differs in layout (`export --format coverage`, indented on the command line). The server searches `directories` and
/// reads `seeds`, as the command line's `--profiles` and seed options do.
private func expectSame(
  _ operation: JSONValue, cli: [String], tool name: String, arguments: String, sameBytes: Bool = true,
  directories: [String] = [], seeds: SeedSource = .off, sourceLocation: SourceLocation = #_sourceLocation
) throws {
  let expected = try operation.canonicalCompact()
  let line = try runCLI(cli)
  #expect(line.status == 0, "\(line.stderr)", sourceLocation: sourceLocation)
  let t = try callTool(name, arguments, directories: directories, seeds: seeds)
  #expect(!t.isError, sourceLocation: sourceLocation)
  #expect(
    try canonical(try JSONValue.parse(line.stdout)) == String(decoding: expected, as: UTF8.self),
    "CLI differs from Operations", sourceLocation: sourceLocation)
  #expect(
    try canonical(t.structured) == String(decoding: expected, as: UTF8.self), "MCP differs from Operations",
    sourceLocation: sourceLocation)
  #expect(t.text == expected, "MCP text is not the compact document", sourceLocation: sourceLocation)
  if sameBytes {
    #expect(line.stdout == t.text + [10], "CLI and MCP bytes differ", sourceLocation: sourceLocation)
  }
}

@Suite struct SurfaceParityTests {
  let profile: Profile

  init() throws { profile = try Operations.loadProfile(seedVector) }

  @Test(arguments: [seedVector, openCornersVector])
  func getProfileIsShow(file: String) throws {
    try expectSame(
      Operations.describe(try Operations.loadProfile(file)), cli: ["show", file, "--json"], tool: "get_profile",
      arguments: #"{"profile":"\#(file)"}"#)
  }

  @Test(arguments: [nil, "3024x1964", "1512x982"] as [String?])
  func getCoverageIsExportCoverage(mode: String?) throws {
    let displayMode = mode.map { m -> DisplayMode in
      let sides = m.split(separator: "x").compactMap { Int($0) }
      return DisplayMode(width: sides[0], height: sides[1])
    }
    // the command line indents this document; the values are the same
    try expectSame(
      Operations.coverage(profile, mode: displayMode),
      cli: ["export", seedVector, "--format", "coverage"] + (mode.map { ["--mode", $0] } ?? []), tool: "get_coverage",
      arguments: mode.map { #"{"profile":"\#(seedVector)","display_mode":"\#($0)"}"# }
        ?? #"{"profile":"\#(seedVector)"}"#,
      sameBytes: false)
  }

  @Test(arguments: Operations.PathFormat.allCases, [0.0, 4.0])
  func exportPathIsExportSVGOrPoints(format: Operations.PathFormat, offset: Double) throws {
    try expectSame(
      Operations.path(profile, format: format, offset: offset),
      cli: ["export", seedVector, "--format", format.rawValue, "--offset=\(offset)", "--json"], tool: "export_path",
      arguments: #"{"profile":"\#(seedVector)","format":"\#(format.rawValue)","offset":\#(offset)}"#)
  }

  @Test func transformIsTransform() throws {
    let geometry = try Operations.geometry(
      from: try JSONValue.parse(
        #"{"panelWidth":3024,"panelHeight":1964,"framebufferWidth":3024,"framebufferHeight":1964,"pointWidth":1512,"pointHeight":982}"#
      ))
    let points: [[Double]] = [[1328, 0], [1696, 64], [-5, 10]]
    let pairs: [(Operations.Space, Operations.Space)] = [(.panel, .global), (.global, .framebuffer), (.points, .panel)]
    for (from, to) in pairs {
      try expectSame(
        Operations.transform(points, from: from, to: to, geometry: geometry),
        cli: [
          "transform", "--from", from.rawValue, "--to", to.rawValue, "--geometry", "3024x1964,3024x1964,1512x982",
          "--json", "--", "1328,0", "1696,64", "-5,10",
        ], tool: "transform",
        arguments:
          #"{"points":[[1328,0],[1696,64],[-5,10]],"from":"\#(from.rawValue)","to":"\#(to.rawValue)","geometry":\#(try canonical(Operations.geometryJSON(geometry)))}"#
      )
    }
  }

  /// `validate-shape` exits 3 when the shape is outside the tolerance, which is a result, not a failure.
  @Test func validateShapeIsValidateShape() throws {
    let near = "M1328 0 L1696 0 L1696 64 L1328 64 Z"
    let far = "M1000 0 L2000 0 L2000 300 L1000 300 Z"
    for (shape, tolerance) in [(near, 0.5), (near, 9.0), (far, 0.5)] {
      let operation = try Operations.validateShape(profile, shape: shape, tolerance: tolerance)
      let line = try runCLI(["validate-shape", seedVector, "--path", shape, "--tolerance", "\(tolerance)", "--json"])
      let t = try callTool(
        "validate_shape", #"{"profile":"\#(seedVector)","svg_or_path":"\#(shape)","tolerance":\#(tolerance)}"#)
      let expected = try canonical(operation)
      #expect(line.status == (operation["within"] == .bool(true) ? 0 : 3), "\(line.stderr)")
      #expect(!t.isError)
      #expect(try canonical(try JSONValue.parse(line.stdout)) == expected)
      #expect(try canonical(t.structured) == expected)
      #expect(line.stdout == t.text + [10])
    }
    // the two tolerances must differ in verdict, or the loop proves nothing
    let tight = try Operations.validateShape(profile, shape: near, tolerance: 0.5)
    let loose = try Operations.validateShape(profile, shape: near, tolerance: 9.0)
    #expect(tight["within"] != loose["within"])
  }

  /// A seeds folder holding the synthetic seed; the id `synthetic-seed` is found only there.
  private func withSeedsFolder(_ body: (String) throws -> Void) throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("parity-seeds-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.copyItem(
      atPath: seedVector, toPath: dir.appendingPathComponent("Test1,1-3024x1964.json").path)
    try body(dir.path)
  }

  /// `export` and `validate-shape` find a seed by id with `--seeds DIR`, as the tools do: a command that drops its seed
  /// options fails here, since the id is then unknown to it.
  @Test func getCoverageIsExportCoverageBySeedID() throws {
    try withSeedsFolder { dir in
      try expectSame(
        Operations.coverage(profile, mode: nil),
        cli: ["export", "synthetic-seed", "--format", "coverage", "--seeds", dir],
        tool: "get_coverage", arguments: #"{"profile":"synthetic-seed"}"#, sameBytes: false, seeds: .folder(dir))
    }
  }

  @Test(arguments: Operations.PathFormat.allCases)
  func exportPathIsExportBySeedID(format: Operations.PathFormat) throws {
    try withSeedsFolder { dir in
      try expectSame(
        Operations.path(profile, format: format, offset: 4),
        cli: ["export", "synthetic-seed", "--format", format.rawValue, "--offset=4.0", "--json", "--seeds", dir],
        tool: "export_path", arguments: #"{"profile":"synthetic-seed","format":"\#(format.rawValue)","offset":4.0}"#,
        seeds: .folder(dir))
    }
  }

  @Test func validateShapeIsValidateShapeBySeedID() throws {
    let shape = "M1328 0 L1696 0 L1696 64 L1328 64 Z"
    try withSeedsFolder { dir in
      try expectSame(
        try Operations.validateShape(profile, shape: shape, tolerance: 9.0),
        cli: ["validate-shape", "synthetic-seed", "--path", shape, "--tolerance", "9.0", "--json", "--seeds", dir],
        tool: "validate_shape",
        arguments: #"{"profile":"synthetic-seed","svg_or_path":"\#(shape)","tolerance":9.0}"#,
        seeds: .folder(dir))
    }
  }

  // `design` has no tool; its seed options are checked in SeedCommandTests and ProfileCommandsTakeSeedOptionsTests.

  /// A framebuffer at half the panel's size: the same outline is half as large in `framebuffer-px`, so the space and the
  /// geometry change the document. `transform --display` has no case here: it needs a live display id, which no
  /// deterministic test has.
  @Test func validateShapeInFramebufferSpaceIsValidateShape() throws {
    let geometryText = "3024x1964,1512x982,1512x982"
    let geometry = try Operations.geometry(
      from: try JSONValue.parse(
        #"{"panelWidth":3024,"panelHeight":1964,"framebufferWidth":1512,"framebufferHeight":982,"pointWidth":1512,"pointHeight":982}"#
      ))
    // the seed outline's box, halved
    let shape = "M664 0 L848 0 L848 32 L664 32 Z"
    let operation = try Operations.validateShape(
      profile, shape: shape, tolerance: 0.5, space: .framebuffer, geometry: geometry)
    let line = try runCLI([
      "validate-shape", seedVector, "--path", shape, "--tolerance", "0.5", "--space", "framebuffer-px", "--geometry",
      geometryText, "--json",
    ])
    let t = try callTool(
      "validate_shape",
      #"{"profile":"\#(seedVector)","svg_or_path":"\#(shape)","tolerance":0.5,"space":"framebuffer-px","geometry":\#(try canonical(Operations.geometryJSON(geometry)))}"#
    )
    let expected = try canonical(operation)
    #expect(line.status == (operation["within"] == .bool(true) ? 0 : 3), "\(line.stderr)")
    #expect(!t.isError)
    #expect(try canonical(try JSONValue.parse(line.stdout)) == expected)
    #expect(try canonical(t.structured) == expected)
    #expect(line.stdout == t.text + [10])
    // the same shape read as panel pixels is a different document, or the case proves nothing
    let asPanel = try Operations.validateShape(profile, shape: shape, tolerance: 0.5)
    #expect(try canonical(asPanel) != expected)
  }

  @Test func doctorIsDoctor() throws {
    let operation = Operations.doctor(
      record: try Operations.loadRecord(nativeRecord), profiles: Operations.profiles(in: [vectors]),
      catalogue: try Operations.catalogue(atPath: nil))
    #expect(operation.profile?.id == "synthetic-seed", "the case finds a profile, or it proves nothing")
    try expectSame(
      operation.json, cli: ["doctor", "--record", nativeRecord, "--profiles", vectors, "--no-seeds", "--json"],
      tool: "doctor", arguments: #"{"record":"\#(nativeRecord)"}"#, directories: [vectors])
  }

  /// The command line exits 4 when no profile matches; the tool gives the same report and no error.
  @Test func doctorWithNoProfileIsTheSameReportFromBothSides() throws {
    let operation = Operations.doctor(
      record: try Operations.loadRecord(nativeRecord), profiles: Operations.profiles(in: []),
      catalogue: try Operations.catalogue(atPath: nil))
    let line = try runCLI(["doctor", "--record", nativeRecord, "--no-seeds", "--json"])
    let t = try callTool("doctor", #"{"record":"\#(nativeRecord)"}"#)
    let expected = try canonical(operation.json)
    #expect(line.status == 4, "\(line.stderr)")
    #expect(!t.isError)
    #expect(t.structured["profile"] == .null)
    #expect(try canonical(try JSONValue.parse(line.stdout)) == expected)
    #expect(try canonical(t.structured) == expected)
    #expect(line.stdout == t.text + [10])
  }

  @Test func modelsIsModels() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("parity-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.copyItem(
      at: URL(fileURLWithPath: seedVector), to: dir.appendingPathComponent("profile-synthetic-seed.json"))
    let operation = try Operations.modelCoverage(catalogue: nil, profileDirectories: [dir.path], recordDirectories: [])
    let published = try Operations.modelCoverage(catalogue: nil, profileDirectories: [], recordDirectories: [])
    #expect(
      try canonical(operation.json) != canonical(published.json), "the folder is counted, or the case proves nothing")
    try expectSame(
      operation.json, cli: ["models", "--json", "--profiles", dir.path], tool: "models", arguments: "{}",
      directories: [dir.path])
  }

  #if canImport(NotchedMac)
    @Test func validateShapeFromAPictureIsValidateShapeImage() throws {
      let operation = try Operations.validateShape(
        profile, imageFile: outlinePicture, ink: "000000", region: PixelRect(x: 1200, y: 0, width: 600, height: 80),
        tolerance: 0.5)
      try expectSame(
        operation,
        cli: [
          "validate-shape", seedVector, "--image", outlinePicture, "--ink", "000000", "--region", "1200,0,600,80",
          "--json",
        ], tool: "validate_shape",
        arguments: #"{"profile":"\#(seedVector)","image":"\#(outlinePicture)","ink":"000000","region":[1200,0,600,80]}"#
      )
    }

    /// Both surfaces read the same display: the document, or the same `display` failure when no built-in display is
    /// active (a headless Mac).
    @MainActor
    @Test func listDisplaysIsIdentify() throws {
      let empty = FileManager.default.temporaryDirectory.appendingPathComponent("parity-\(UUID().uuidString)")
      try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: empty) }
      let cli = ["identify", "--json", "--profiles", empty.path, "--seeds", empty.path]
      let operation: JSONValue
      do {
        operation = try Operations.displays(profileDirectories: [empty.path], seeds: .folder(empty.path))
      } catch let e as NotchedError {
        #expect(e.code == .display)
        let line = try runCLI(cli)
        let t = try callTool("list_displays", "{}", directories: [empty.path], seeds: .folder(empty.path))
        #expect(line.status == 1)
        #expect(t.isError)
        #expect(try JSONValue.parse(line.stdout)["error"] == .string("display"))
        #expect(t.structured["error"] == .string("display"))
        return
      }
      let line = try runCLI(cli)
      let t = try callTool("list_displays", "{}", directories: [empty.path], seeds: .folder(empty.path))
      // the command adds the no-profile failure to the same listing, and exits 4 for it; the tool lists only
      let missing = Operations.noProfileFailure(
        MainActor.assumeIsolated { activeDisplayFacts() }, profiles: Operations.profiles(in: [empty.path]))
      #expect(line.status == (missing == nil ? 0 : 4), "\(line.stderr)")
      #expect(!t.isError)
      let expected = try canonical(operation)
      var listed = try #require(try JSONValue.parse(line.stdout).objectValue)
      if let missing {
        #expect(listed["ok"] == .bool(false) && listed["error"] == .string("no-profile"))
        #expect(listed["message"] == .string(missing.message))
        for key in ["ok", "error", "message"] { listed[key] = nil }
        listed["ok"] = .bool(true)
      }
      #expect(try canonical(.object(listed)) == expected)
      #expect(try canonical(t.structured) == expected)
      if missing == nil { #expect(line.stdout == t.text + [10]) }
    }

    @MainActor
    @Test func getReportedGeometryIsReport() throws {
      let operation: JSONValue
      do {
        operation = try Operations.reportedGeometry()
      } catch let e as NotchedError {
        // no built-in display: all three surfaces refuse with the same code
        #expect(e.code == .display)
        let line = try runCLI(["report", "--json"])
        let t = try callTool("get_reported_geometry", "{}")
        #expect(line.status == 1)
        #expect(t.isError)
        #expect(try JSONValue.parse(line.stdout)["error"] == .string("display"))
        #expect(t.structured["error"] == .string("display"))
        return
      }
      try expectSame(operation, cli: ["report", "--json"], tool: "get_reported_geometry", arguments: "{}")
    }

    /// Both surfaces read this Mac: the same report, the command line's exit status the report's own, or the same
    /// `display` failure when no built-in display is active.
    @MainActor
    @Test func liveDoctorIsDoctor() throws {
      let empty = FileManager.default.temporaryDirectory.appendingPathComponent("parity-\(UUID().uuidString)")
      try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: empty) }
      let cli = ["doctor", "--json", "--profiles", empty.path, "--seeds", empty.path]
      let report: DoctorReport
      do {
        let input = try Operations.doctorInput(record: nil)
        report = Operations.doctor(
          record: input.record, profiles: Operations.profiles(in: [empty.path], seeds: .folder(empty.path)),
          catalogue: try Operations.catalogue(atPath: nil), outline: input.outline)
      } catch let e as NotchedError {
        #expect(e.code == .display)
        let line = try runCLI(cli)
        let t = try callTool("doctor", "{}", directories: [empty.path], seeds: .folder(empty.path))
        #expect(line.status == 1)
        #expect(t.isError)
        #expect(try JSONValue.parse(line.stdout)["error"] == .string("display"))
        #expect(t.structured["error"] == .string("display"))
        return
      }
      let line = try runCLI(cli)
      let t = try callTool("doctor", "{}", directories: [empty.path], seeds: .folder(empty.path))
      #expect(line.status == report.exitStatus, "\(line.stderr)")
      #expect(!t.isError)
      let expected = try canonical(report.json)
      #expect(try canonical(try JSONValue.parse(line.stdout)) == expected)
      #expect(try canonical(t.structured) == expected)
      #expect(line.stdout == t.text + [10])
    }
  #endif
}
