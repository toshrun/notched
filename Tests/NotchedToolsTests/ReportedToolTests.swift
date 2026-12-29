import Foundation
import NotchedCore
import NotchedTestSupport
import NotchedTools
import Testing

@Suite struct ReportedToolTests {
  func started() throws -> MCPServer {
    var s = MCPServer(profileDirectories: [])
    _ = try call(&s, #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#)
    return s
  }

  /// The tool is listed, takes no arguments, and says what it returns is reported geometry.
  @Test func theToolIsListedWithNoProperties() throws {
    var s = try started()
    let list = try #require(try call(&s, #"{"jsonrpc":"2.0","id":"l","method":"tools/list"}"#))
    let tool = try #require(
      list["result"]?["tools"]?.arrayValue?.first { $0["name"]?.stringValue == "get_reported_geometry" })
    #expect(tool["inputSchema"]?["properties"]?.objectValue?.isEmpty == true)
    #expect(tool["inputSchema"]?["additionalProperties"] == .bool(false))
    let summary = try #require(tool["description"]?.stringValue)
    #expect(summary.contains("never the real outline") && summary.contains("never raises"))
  }

  /// The record's text names its mode and its rectangle with the words `identify` and `compare` use.
  @Test func theTextCallsTheRectangleTheReportedRectangle() throws {
    let record = try loadReportedGeometry(
      atPath: packageRoot.appendingPathComponent("vectors/reported-geometry-1/record-synthetic-native.json").path)
    let lines = Operations.reportText(record).split(separator: "\n").map(String.init)
    #expect(lines.contains("mode: 3024×1964 px, 1512×982 pt, backing scale 2, native, 60 Hz"), "\(lines)")
    #expect(lines.contains("reported rectangle: 368×64 panel px at (1328, 0)"), "\(lines)")
    #expect(!lines.contains { $0.hasPrefix("cut-out rectangle") })
    #expect(lines.contains("outline: none in this record"), "a reported-geometry/1 record holds no outline")
  }

  /// The outline's line says whether macOS's outline was read, its scale and largest deviation, or why not.
  @Test func theTextSaysWhatTheOutlineIs() throws {
    let r = try loadReportedGeometry(
      atPath: packageRoot.appendingPathComponent("vectors/reported-geometry-2/record-synthetic-outline.json").path)
    let lines = Operations.reportText(r).split(separator: "\n").map(String.init)
    #expect(lines.contains("outline: reported by macOS, scale 1.000, largest fit deviation 0.18 px"), "\(lines)")
    let notRead = try loadReportedGeometry(
      atPath: packageRoot.appendingPathComponent("vectors/reported-geometry-2/record-synthetic-outline-not-read.json")
        .path)
    #expect(Operations.reportText(notRead).contains("\noutline: not read (no-path)\n"))
  }

  /// The envelope labels the record: what macOS reports, never a measured outline. The label sits beside the record,
  /// not in it, so the record still validates against its schema.
  @Test func theEnvelopeStatesItsTrustBesideTheRecord() throws {
    let record = try loadReportedGeometry(
      atPath: packageRoot.appendingPathComponent("vectors/reported-geometry-1/record-synthetic-native.json").path)
    let doc = Operations.reportedGeometryJSON(record)
    #expect(doc["trust"] == .string("systemReported"))
    #expect(doc["record"]?["trust"] == nil)
    #expect(validateReportedGeometry(try #require(doc["record"])).ok)
  }

  /// A record's mode keys are the names `identify --json` gives a display's mode.
  @Test func theModeKeysAreIdentifysFramebufferNames() throws {
    let record = try loadReportedGeometry(
      atPath: packageRoot.appendingPathComponent("vectors/reported-geometry-1/record-synthetic-native.json").path)
    let mode = try #require(record.json["mode"]?.objectValue)
    #expect(mode["framebufferWidth"] == .integer(3024) && mode["framebufferHeight"] == .integer(1964))
    #expect(mode["pixelWidth"] == nil && mode["pixelHeight"] == nil)
  }

  /// On the main actor: the reader asserts that it runs there, as the command line and the server's loop do.
  @MainActor
  @Test(.enabled(if: hasActiveBuiltInDisplay, "needs an active built-in display"))
  func theResultIsTheOperationsDocumentAndHoldsNothingPrivate() throws {
    var s = try started()
    let r = try tool(&s, "get_reported_geometry", "{}")["result"]
    #expect(r?["isError"] == .bool(false))
    let text = try #require(r?["content"]?[0]?["text"]?.stringValue)
    let expected = String(decoding: try Operations.reportedGeometry().canonicalCompact(), as: UTF8.self)
    #expect(text == expected, "the same bytes the command line prints")
    #expect(try r?["structuredContent"]?.canonicalCompact() == Array(expected.utf8))
    #expect(validateReportedGeometry(try #require(r?["structuredContent"]?["record"])).ok)
    #expect(privateFieldsFound(in: text) == [])
    // arguments are ignored, as an unknown argument is on every tool
    let extra = try tool(&s, "get_reported_geometry", #"{"x":1}"#)["result"]
    #expect(extra?["content"]?[0]?["text"]?.stringValue == text)
  }

  /// On the main actor, as the reader requires: off it the reader traps, display or not.
  @MainActor
  @Test(.enabled(if: !hasActiveBuiltInDisplay, "without a built-in display the tool is a display error"))
  func withoutABuiltInDisplayTheToolIsADisplayError() throws {
    var s = try started()
    let r = try tool(&s, "get_reported_geometry", "{}")["result"]
    #expect(r?["isError"] == .bool(true) && r?["structuredContent"]?["error"] == .string("display"))
  }
}

/// `report --contribute` prepares a form and says what the record holds; the tool posts nothing.
@Suite struct ContributionTests {
  private func record() throws -> ReportedGeometry {
    try loadReportedGeometry(
      atPath: packageRoot.appendingPathComponent("vectors/reported-geometry-1/record-synthetic-native.json").path)
  }

  @Test func theFormAddressCarriesTheRecordUnchanged() throws {
    let r = try record()
    let form = try Operations.contributionURL(record: r, version: "0.4.0")
    #expect(!form.recordLeftOut)
    let url = form.address
    let prefix = "https://github.com/toshrun/notched/issues/new?template=submit-record.yml&record="
    #expect(url.hasPrefix(prefix) && url.hasSuffix("&version=0.4.0"), "\(url.prefix(120))")
    let encoded = String(url.dropFirst(prefix.count).dropLast("&version=0.4.0".count))
    let bytes = String(decoding: try r.fileBytes(), as: UTF8.self)
    #expect(encoded.removingPercentEncoding == bytes)
    #expect(!encoded.contains(" ") && !encoded.contains("&") && !encoded.contains("\n"))
  }

  /// A record with the outline still fits in the address, unchanged and under the limit.
  @Test func theFormAddressCarriesAV2RecordUnchanged() throws {
    let r = try loadReportedGeometry(
      atPath: packageRoot.appendingPathComponent("vectors/reported-geometry-2/record-synthetic-outline.json").path)
    #expect(r.outline?.isRead == true)
    let form = try Operations.contributionURL(record: r, version: "0.6.0")
    #expect(!form.recordLeftOut)
    #expect(form.address.count < Operations.formAddressLimit, "\(form.address.count)")
    let prefix = "https://github.com/toshrun/notched/issues/new?template=submit-record.yml&record="
    #expect(form.address.hasPrefix(prefix) && form.address.hasSuffix("&version=0.6.0"))
    let encoded = String(form.address.dropFirst(prefix.count).dropLast("&version=0.6.0".count))
    let file = String(decoding: try r.fileBytes(), as: UTF8.self)
    #expect(encoded.removingPercentEncoding == file)
  }

  /// Over the limit, the address carries the version alone, and the command's line names the file to paste.
  @Test func anAddressOverTheLimitLeavesTheRecordOutAndSaysToPaste() throws {
    let r = try record()
    let full = try Operations.contributionURL(record: r, version: "0.6.0")
    #expect(!full.recordLeftOut)
    // exactly at the limit the record stays; one character under, it is left out
    #expect(try Operations.contributionURL(record: r, version: "0.6.0", limit: full.address.count) == full)
    let over = try Operations.contributionURL(record: r, version: "0.6.0", limit: full.address.count - 1)
    #expect(over.recordLeftOut)
    #expect(over.address == "https://github.com/toshrun/notched/issues/new?template=submit-record.yml&version=0.6.0")
    #expect(!over.address.contains("record="))
    let doc = Operations.reportContributionJSON(record: r, file: "out/record.json", form: over)
    #expect(doc["recordInForm"] == .bool(false) && doc["form"] == .string(over.address))
    let note = Operations.recordLeftOutNote(file: "out/record.json", limit: 500)
    #expect(note.contains("out/record.json") && note.contains("paste") && note.contains("500"), "\(note)")
  }

  /// `report --contribute`'s standard error says to paste the file only when the record is left out of the address.
  @Test func contributionLinesSayToPasteOnlyWhenTheRecordIsLeftOut() throws {
    let r = try record()
    let fits = try Operations.contributionURL(record: r, version: "0.6.0")
    let lines = Operations.contributionLines(record: r, file: "out/record.json", form: fits)
    #expect(
      lines == [
        "wrote out/record.json", Operations.contributionNotice(record: r), "contribution form: \(fits.address)",
      ])
    let over = try Operations.contributionURL(record: r, version: "0.6.0", limit: 100)
    #expect(over.recordLeftOut)
    let leftOut = Operations.contributionLines(record: r, file: "out/record.json", form: over)
    #expect(
      leftOut.count == 4 && Array(leftOut.prefix(3)) == Array(lines.prefix(2)) + ["contribution form: \(over.address)"])
    let paste = try #require(leftOut.last)
    #expect(paste == Operations.recordLeftOutNote(file: "out/record.json"))
    #expect(paste.contains("paste") && paste.contains("out/record.json"), "\(paste)")
  }

  @Test func theNoticeNamesWhatTheRecordHoldsAndWhatItLeavesOut() throws {
    let text = Operations.contributionNotice(record: try record())
    #expect(text.contains("Test1,1") && text.contains("3024×1964"), "\(text)")
    #expect(text.contains("no serial number, host name, user name, path, or date"))
    #expect(text.contains("posts nothing"))
  }

  /// `report --contribute --json` keeps the record's envelope and adds the file it wrote and the form's address.
  @Test func reportContributionJSONAddsTheFileAndTheForm() throws {
    let r = try record()
    let form = try Operations.contributionURL(record: r, version: "0.4.0")
    let doc = Operations.reportContributionJSON(record: r, file: "out/record.json", form: form)
    #expect(Set(try #require(doc.objectValue).keys) == ["ok", "trust", "record", "file", "form", "recordInForm"])
    #expect(doc["ok"] == .bool(true) && doc["trust"] == .string("systemReported"))
    #expect(doc["record"] == r.json)
    #expect(doc["file"] == .string("out/record.json") && doc["form"] == .string(form.address))
    #expect(doc["recordInForm"] == .bool(true))
  }
}
