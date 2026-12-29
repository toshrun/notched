import Foundation
import NotchedCore
import NotchedTestSupport
import Testing

/// The `reported-geometry/1` vectors: frozen, as the library no longer writes that schema.
private let vectorDir = packageRoot.appendingPathComponent("vectors/reported-geometry-1")
/// The `reported-geometry/2` vectors, built from inputs.
private let v2VectorDir = packageRoot.appendingPathComponent("vectors/reported-geometry-2")
private let writing = ProcessInfo.processInfo.environment["NOTCHED_WRITE_VECTORS"] == "1"

/// The vectors are built with a fixed library version, so a version bump does not change them.
private func vectorRecord(scaled: Bool) throws -> ReportedGeometry {
  try ReportedGeometry(syntheticReportedInputs(scaled: scaled), libraryVersion: "0.3.0")
}

private func problems(_ document: JSONValue) -> [String] { validateReportedGeometry(document).problems }

@Suite struct ReportedGeometryTests {
  /// One panel in two modes gives two valid records with one panel key.
  @Test func twoModesOnePanelKey() throws {
    let native = try ReportedGeometry(syntheticReportedInputs())
    let scaled = try ReportedGeometry(syntheticReportedInputs(scaled: true))
    for r in [native, scaled] {
      let report = validateReportedGeometry(r.json)
      #expect(report.ok, "\(report.problems)")
      #expect(report.record == r)
    }
    #expect(native.key == scaled.key)
    #expect(native.key.panelWidth == 3024 && native.key.panelHeight == 1964)
    #expect(native.id != scaled.id && native.digest != scaled.digest)
    #expect(native.id == "reported-Test1,1-3024x1964-0A0-3024x1964-1512x982-60hz")
    #expect(scaled.id == "reported-Test1,1-3024x1964-0A0-2268x1473-1134x736.5-60hz")
    #expect(native.mode.native && !scaled.mode.native)
    // the notch is the same 368×64 px of the panel in both modes
    #expect(native.cutoutRectangle == Rect(x: 1328, y: 0, width: 368, height: 64))
    #expect(scaled.cutoutRectangle == native.cutoutRectangle)
  }

  /// A record's points are the display's: origin top-left, y down, whatever the display's place among others.
  @Test func pointsAreDisplayRelative() throws {
    var inputs = syntheticReportedInputs()
    let here = try ReportedGeometry(inputs)
    func shifted(_ r: Rect<GlobalPoints>) -> Rect<GlobalPoints> {
      Rect(x: r.x - 1512, y: r.y + 300, width: r.width, height: r.height)
    }
    inputs.screenFrame = shifted(inputs.screenFrame)
    inputs.visibleFrame = shifted(inputs.visibleFrame)
    inputs.auxiliaryTopLeftArea = inputs.auxiliaryTopLeftArea.map(shifted)
    inputs.auxiliaryTopRightArea = inputs.auxiliaryTopRightArea.map(shifted)
    #expect(try ReportedGeometry(inputs) == here, "the arrangement of displays is not in the record")
    #expect(here.visibleFrame == Rect(x: 0, y: 32, width: 1512, height: 950))
    #expect(here.auxiliaryTopLeftArea == Rect(x: 0, y: 0, width: 664, height: 32))
    #expect(here.auxiliaryTopRightArea == Rect(x: 848, y: 0, width: 664, height: 32))
  }

  @Test func sameInputsSameBytes() throws {
    let a = try ReportedGeometry(syntheticReportedInputs(scaled: true))
    let b = try ReportedGeometry(syntheticReportedInputs(scaled: true))
    #expect(try a.fileBytes() == b.fileBytes())
    #expect(try a.json.canonicalCompact() == b.json.canonicalCompact())
    #expect(a.digest == b.digest && a == b)
  }

  /// A Mac without a notch reports no areas: the record is valid, and says so with null.
  @Test func noReportedNotchGivesNullRectangle() throws {
    let r = try ReportedGeometry(syntheticReportedInputs(notch: false))
    #expect(r.cutoutRectangle == nil && r.auxiliaryTopLeftArea == nil && r.auxiliaryTopRightArea == nil)
    #expect(r.json["cutoutRectangle"] == .null)
    #expect(validateReportedGeometry(r.json).ok)
  }

  @Test func aZeroRefreshRateIsNullAndLeavesTheIdSegmentOut() throws {
    var inputs = syntheticReportedInputs()
    inputs.refreshRate = 0
    let r = try ReportedGeometry(inputs)
    #expect(r.mode.refreshRate == nil && r.json["mode"]?["refreshRate"] == .null)
    #expect(r.id == "reported-Test1,1-3024x1964-0A0-3024x1964-1512x982")
    #expect(validateReportedGeometry(r.json).ok)
  }

  /// An external display's inputs make no record: the key's model identifier is for a Mac.
  @Test func inputsThatMakeNoValidRecordAreADisplayError() {
    var inputs = syntheticReportedInputs()
    inputs.key.modelIdentifier = "external"
    do {
      _ = try ReportedGeometry(inputs)
      Issue.record("a record was made")
    } catch let e as NotchedError {
      #expect(e.code == .display, "\(e)")
    } catch { Issue.record("\(error)") }
  }

  @Test func everyLengthIsKeptAtAThousandth() throws {
    var inputs = syntheticReportedInputs()
    inputs.pointHeight = 982.0004
    inputs.backingScale = 2.0004
    let r = try ReportedGeometry(inputs)
    #expect(r.mode.pointHeight == 982 && r.mode.backingScale == 2)
    #expect(try r.fileBytes() == (try ReportedGeometry(syntheticReportedInputs()).fileBytes()))
  }

  // MARK: vectors

  /// A `reported-geometry/1` record is never rewritten: it validates, keeps its schema, and re-encodes to the same
  /// bytes and digest.
  @Test func v1VectorsStayValidByteForByte() throws {
    for (name, digest) in [
      ("record-synthetic-native.json", pinnedDigests.native), ("record-synthetic-scaled.json", pinnedDigests.scaled),
    ] {
      let url = vectorDir.appendingPathComponent(name)
      let stored = [UInt8](try #require(FileManager.default.contents(atPath: url.path), "missing \(name)"))
      let report = validateReportedGeometry(bytes: stored)
      #expect(report.problems == [], "\(name)")
      let record = try #require(report.record)
      #expect(record.schema == "reported-geometry/1" && record.outline == nil, "\(name)")
      #expect(try record.fileBytes() == stored, "\(name) re-encodes byte for byte")
      #expect(record.digest == "sha256:\(digest)", "\(name)")
      #expect(try record.computedDigest() == record.digest, "\(name)")
      #expect(record.libraryVersion == "0.3.0")
    }
  }

  /// `reported-geometry/1` has no outline: a record that states it and holds one is refused, by name first.
  @Test func aV1RecordWithAnOutlineIsRefusedByName() throws {
    let v1 = try JSONValue.parse(
      [UInt8](try Data(contentsOf: vectorDir.appendingPathComponent("record-synthetic-native.json"))))
    for outline in [ReportedOutlineFixture.read, .notRead(.noPath)] {
      let report = validateReportedGeometry(edited(v1, ["outline"], to: outline.json))
      #expect(report.record == nil)
      #expect(report.problems.first?.hasPrefix("outline-needs-schema-2:") == true, "\(report.problems)")
      #expect(report.problems.count > 1, "the schema's own violations follow")
    }
    // the same document stating reported-geometry/2 passes the schema; only its digest is then stale
    let v2 = edited(
      edited(v1, ["outline"], to: ReportedOutlineFixture.read.json), ["schema"], to: .string("reported-geometry/2"))
    #expect(problems(v2).map { String($0.prefix { $0 != ":" }) } == ["digest-mismatch"])
  }

  /// Records written on real hardware are fixtures, not published records: they pin that a real OS build, refresh
  /// rate, and visible frame pass the schema and survive a decode and encode unchanged.
  @Test func hardwareRecordValidates() throws {
    let readme = try #require(
      Bundle.module.url(forResource: "README", withExtension: "md", subdirectory: "Resources/hardware-records"))
    let folder = readme.deletingLastPathComponent()
    let urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "json" }
      .sorted { $0.lastPathComponent < $1.lastPathComponent }
    #expect(urls.map(\.lastPathComponent) == ["reported-Mac15,13-2880x1864-25F84-2880x1864-1440x932-60hz.json"])
    for url in urls {
      let name = url.lastPathComponent
      let stored = [UInt8](try Data(contentsOf: url))
      let report = validateReportedGeometry(bytes: stored)
      #expect(report.problems == [], Comment(rawValue: name))
      let record = try #require(report.record)
      let canonical = try record.fileBytes()
      #expect(canonical == stored, "\(name) re-encodes byte for byte")
      #expect(name == record.id + ".json")
      #expect(record.key.modelIdentifier == "Mac15,13")
      let text = String(decoding: stored, as: UTF8.self)
      for marker in ["/Users/", "/private/", "/var/", "/home/", "~/", "@"] {
        #expect(!text.contains(marker), "\(name) holds \(marker)")
      }
    }
  }

  @Test func everyVectorRecordValidates() throws {
    let names = try FileManager.default.contentsOfDirectory(atPath: vectorDir.path).filter { $0.hasSuffix(".json") }
    #expect(names.sorted() == ["record-synthetic-native.json", "record-synthetic-scaled.json"])
    for name in names {
      let report = validateReportedGeometry(
        bytes: [UInt8](try Data(contentsOf: vectorDir.appendingPathComponent(name))))
      #expect(report.problems == [], Comment(rawValue: name))
    }
  }

  // MARK: schema

  @Test func schemaRefusesMalformedRecords() throws {
    let good = try vectorRecord(scaled: true).json
    #expect(problems(good) == [])
    let cases: [(String, JSONValue)] = [
      ("an extra field", edited(good, ["host"], to: .string("x"))),
      ("an extra field in the key", edited(good, ["key", "serial"], to: .integer(1))),
      ("a missing field", edited(good, ["frame"], to: nil)),
      ("a missing key field", edited(good, ["mode", "native"], to: nil)),
      ("a wrong schema", edited(good, ["schema"], to: .string("reported-geometry/3"))),
      ("a zero refresh rate", edited(good, ["mode", "refreshRate"], to: .number(0))),
      ("a bad build", edited(good, ["os", "build"], to: .string("25b78"))),
      ("a bad version", edited(good, ["os", "version"], to: .string("26"))),
      ("a bad digest", edited(good, ["digest"], to: .string("sha256:abc"))),
      ("a bad library version", edited(good, ["libraryVersion"], to: .string("0.3"))),
      ("a model that is not a Mac's", edited(good, ["key", "modelIdentifier"], to: .string("external"))),
      ("a negative inset", edited(good, ["safeAreaInsets", "top"], to: .number(-1))),
      ("a date", edited(good, ["capturedAt"], to: .string("2026-11-27"))),
    ]
    for (name, doc) in cases {
      let report = validateReportedGeometry(doc)
      #expect(!report.ok, "\(name) is refused")
      #expect(report.record == nil, "\(name): no record from a document that fails the schema")
    }
  }

  /// One area null with the other present is a schema-valid document that fails its own rule.
  @Test func semanticProblemsAreNamed() throws {
    let good = try vectorRecord(scaled: true).json
    func named(_ doc: JSONValue) -> [String] { problems(doc).map { String($0.prefix { $0 != ":" }) } }
    #expect(
      named(edited(good, ["digest"], to: .string("sha256:" + String(repeating: "0", count: 64)))) == ["digest-mismatch"]
    )
    // the others are sealed again, so the digest is right and only the named rule fails
    func resealed(_ doc: JSONValue) throws -> JSONValue {
      var r = try ReportedGeometry.decode(doc)
      r = try ReportedGeometry.decode(edited(r.json, ["digest"], to: .string(try r.computedDigest())))
      return r.json
    }
    #expect(
      named(try resealed(edited(good, ["id"], to: .string("reported-Test1,1-3024x1964-0A0-wrong")))) == ["id-mismatch"])
    #expect(named(try resealed(edited(good, ["mode", "native"], to: .bool(true)))) == ["native-mismatch"])
    #expect(named(try resealed(edited(good, ["cutoutRectangle", "y"], to: .number(1)))) == ["rectangle-mismatch"])
    #expect(
      named(try resealed(edited(good, ["cutoutRectangle", "width"], to: .number(369)))) == ["rectangle-mismatch"])
    #expect(named(try resealed(edited(good, ["cutoutRectangle"], to: .null))) == ["rectangle-mismatch"])
    #expect(named(try resealed(edited(good, ["auxiliaryTopRightArea"], to: .null))).contains("areas-unpaired"))
    // the rectangle agrees with the areas and the inset to 0.001 px
    #expect(problems(try resealed(edited(good, ["cutoutRectangle", "x"], to: .number(1328.001)))) == [])
  }

  @Test func theNamedProblemsTellWhatDiffers() throws {
    let good = try vectorRecord(scaled: false).json
    let text = problems(edited(good, ["cutoutRectangle", "y"], to: .number(1))).joined(separator: "\n")
    #expect(
      text.contains("368.0×64.0 px at (1328.0, 1.0)") && text.contains("368.0×64.0 px at (1328.0, 0.0)"), "\(text)")
  }

  @Test func aDocumentThatIsNotJSONIsAProblemNotAThrow() {
    let report = validateReportedGeometry(bytes: Array("{".utf8))
    #expect(!report.ok && report.record == nil)
  }
}

/// The digests of the two vectors, pinned: a change to the record's bytes must be intended.
private let pinnedDigests = (
  native: "1a25bc254529e827196642e90d10440a108023921913c1e02c6e3be8b47bb81c",
  scaled: "78ad27eb82e4d45efca1bfc8584f142653193024235f9b6078359e58a073c6d2"
)

@Suite struct ReportedSchemaTests {
  static func schema() throws -> JSONValue {
    try JSONValue.parse(
      try String(
        contentsOf: packageRoot.appendingPathComponent("schema/reported-geometry.schema.json"), encoding: .utf8))
  }

  @Test func embeddedCopyEqualsTheFile() throws {
    let file = try String(
      contentsOf: packageRoot.appendingPathComponent("schema/reported-geometry.schema.json"), encoding: .utf8)
    #expect(reportedGeometrySchemaText + "\n" == file, "run scripts/embed-schema.sh")
  }

  @Test func schemaLoadsWithSupportedKeywordsOnly() throws {
    _ = try JSONSchema(try Self.schema())
  }

  /// The key is the profile schema's, copied because the validator resolves local references only.
  @Test func keyDefinitionMatchesTheProfileSchemas() throws {
    let profile = try JSONValue.parse(profileSchemaText)
    #expect(try Self.schema()["$defs"]?["key"] == profile["$defs"]?["key"])
    #expect(try Self.schema()["$defs"]?["digest"] == profile["$defs"]?["digest"])
    #expect(try Self.schema()["$defs"]?["rect"] == profile["$defs"]?["rect"])
    // the outline's fits are a profile's macos-bezel-path fits: one shape for both
    #expect(try Self.schema()["$defs"]?["bezelPathFits"] == profile["$defs"]?["bezelPathFits"])
    #expect(try Self.schema()["$defs"]?["bezelPieceFit"] == profile["$defs"]?["bezelPieceFit"])
  }

  /// Every object is closed, every string is bound by a pattern or a constant, and no property is named for a private
  /// field.
  @Test func recordSchemaHasNoFreeText() throws {
    var objects = 0
    var strings = 0
    var names: [String] = []
    func bound(_ s: JSONValue) -> Bool {
      if s["pattern"] != nil || s["const"] != nil || s["enum"] != nil { return true }
      if let any = s["anyOf"]?.arrayValue, !any.isEmpty { return any.allSatisfy(bound) }
      return false
    }
    func walk(_ s: JSONValue, _ path: String) {
      guard let o = s.objectValue else { return }
      let types = o["type"]?.arrayValue?.compactMap(\.stringValue) ?? [o["type"]?.stringValue].compactMap { $0 }
      if types.contains("object") {
        objects += 1
        #expect(o["additionalProperties"] == .bool(false), "\(path) is closed")
      }
      if types.contains("string") {
        strings += 1
        #expect(bound(s), "\(path) is a string with no pattern or constant")
      }
      if o["const"]?.stringValue != nil { strings += 1 }
      for (name, p) in o["properties"]?.objectValue ?? [:] {
        names.append(name)
        walk(p, "\(path)/\(name)")
      }
      for (name, d) in o["$defs"]?.objectValue ?? [:] { walk(d, "\(path)/$defs/\(name)") }
      for key in ["oneOf", "anyOf", "allOf"] {
        for (i, sub) in (o[key]?.arrayValue ?? []).enumerated() { walk(sub, "\(path)/\(key)/\(i)") }
      }
    }
    walk(try Self.schema(), "#")
    #expect(objects >= 13 && strings >= 10, "the walk reached the schema's objects and strings: \(objects), \(strings)")
    let forbidden = try #require(
      try? NSRegularExpression(pattern: "serial|host|user|name|path|uuid", options: .caseInsensitive))
    for name in names where name != "modelIdentifier" {
      #expect(
        forbidden.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) == nil,
        "\(name) names a private field")
    }
    #expect(names.contains("modelIdentifier") && names.contains("cutoutRectangle") && names.contains("reason"))
  }

  /// The outline holds numbers, booleans, and fixed codes only: its keys are exactly those of a read outline or of one
  /// not read, each fit's keys are a fit's, and nothing in it is free text, a build, or a path.
  @Test func theOutlineHoldsOnlyNumbersAndNamedCodes() throws {
    let defs = try #require(try Self.schema()["$defs"])
    let branches = try #require(defs["outline"]?["oneOf"]?.arrayValue)
    func keys(_ s: JSONValue?) -> Set<String> { Set(s?["properties"]?.objectValue?.keys.map { $0 } ?? []) }
    #expect(Set(branches.map(keys)) == [["read", "scale", "fits"], ["read", "reason"]])
    for b in branches {
      #expect(b["additionalProperties"] == .bool(false))
      #expect(Set(b["required"]?.arrayValue?.compactMap(\.stringValue) ?? []) == keys(b))
    }
    let pieces: Set<String> = [
      "topLeft", "topRight", "bottomLeft", "bottomRight", "leftShoulder", "rightShoulder", "leftLowerNotchCorner",
      "rightLowerNotchCorner",
    ]
    #expect(keys(defs["bezelPathFits"]) == pieces)
    for b in defs["bezelPieceFit"]?["oneOf"]?.arrayValue ?? [] {
      #expect(keys(b).isSubset(of: ["curve", "radius", "exponent", "deviation"]))
    }
    // a record's outline, read or not: every leaf a number, a boolean, or a code the schema lists
    let reasons = Set(
      branches.flatMap { $0["properties"]?["reason"]?["enum"]?.arrayValue ?? [] }.compactMap(\.stringValue))
    #expect(reasons.sorted() == ReportedOutline.Reason.allCases.map(\.rawValue).sorted())
    let curves: Set<String> = ["square", "circular", "superellipse"]
    func leaves(_ v: JSONValue, _ path: String) {
      if let o = v.objectValue {
        for (k, x) in o { leaves(x, "\(path)/\(k)") }
      } else if let s = v.stringValue {
        #expect(path.hasSuffix("/curve") ? curves.contains(s) : reasons.contains(s), "\(path) is \(s)")
      } else {
        #expect(v.doubleValue != nil || v.boolValue != nil, "\(path) is a number or a boolean")
      }
    }
    for outline in [ReportedOutlineFixture.read] + ReportedOutline.Reason.allCases.map(ReportedOutline.notRead) {
      let record = try ReportedGeometry(syntheticReportedInputs(), outline: outline, libraryVersion: "0.6.0")
      let json = try #require(record.json["outline"])
      leaves(json, "outline")
      #expect(
        Set(json.objectValue?.keys.map { $0 } ?? [])
          == (outline.isRead ? ["read", "scale", "fits"] : ["read", "reason"]))
    }
  }
}

/// The digests of the two `reported-geometry/2` vectors, pinned: a change to the record's bytes must be intended.
private let pinnedV2Digests = (
  outline: "6895a2d5a43ed8b39227a130d0b51d445b14c6c1d448f3a764e3d511b57fa6c9",
  notRead: "e8b312a56ef383c877764c13f05c0acd99a1f3f4ebb3c73332b8a1fde9cc47bb"
)

/// A record of `reported-geometry/2` holds the outline macOS reports, or the reason it could not be read.
@Suite struct ReportedOutlineTests {
  /// The v2 vectors are built with a fixed library version, so a version bump does not change them.
  private func v2Record(_ outline: ReportedOutline) throws -> ReportedGeometry {
    try ReportedGeometry(syntheticReportedInputs(), outline: outline, libraryVersion: "0.6.0")
  }

  @Test func aRecordWithAReadOutlineValidates() throws {
    let r = try v2Record(ReportedOutlineFixture.read)
    #expect(r.schema == "reported-geometry/2" && r.outline == ReportedOutlineFixture.read)
    let json = r.json
    #expect(json["schema"] == .string("reported-geometry/2"))
    #expect(json["outline"]?["read"] == .bool(true) && json["outline"]?["scale"]?.doubleValue == 1)
    #expect(json["outline"]?["fits"]?["topLeft"]?["exponent"]?.doubleValue == 4.03)
    #expect(json["outline"]?["fits"]?["bottomLeft"] == .object(["curve": .string("square"), "deviation": .number(0)]))
    let report = validateReportedGeometry(json)
    #expect(report.ok, "\(report.problems)")
    #expect(report.record == r)
    let reread = validateReportedGeometry(bytes: try r.fileBytes())
    #expect(reread.record?.outline == ReportedOutlineFixture.read, "the outline survives the file")
    // the outline is sealed in the digest: a record without it hashes differently
    let withoutOutline = try ReportedGeometry(syntheticReportedInputs(), libraryVersion: "0.6.0")
    #expect(r.digest != withoutOutline.digest)
  }

  @Test func aRecordWithAReasonValidates() throws {
    for reason in ReportedOutline.Reason.allCases {
      let r = try v2Record(.notRead(reason))
      let json = r.json
      #expect(json["outline"] == .object(["read": .bool(false), "reason": .string(reason.rawValue)]))
      let report = validateReportedGeometry(json)
      #expect(report.ok, "\(reason): \(report.problems)")
      #expect(report.record?.outline == .notRead(reason))
    }
    // a record with no outline is a valid reported-geometry/2 record too
    let none = try ReportedGeometry(syntheticReportedInputs())
    #expect(
      none.schema == "reported-geometry/2" && none.json["outline"] == nil && validateReportedGeometry(none.json).ok)
  }

  /// An outline read with a reason, or not read with fits, is refused by the schema.
  @Test func aMixedOutlineIsRefused() throws {
    let good = try v2Record(ReportedOutlineFixture.read).json
    for doc in [
      edited(good, ["outline", "reason"], to: .string("no-path")),
      edited(good, ["outline", "read"], to: .bool(false)),
      edited(good, ["outline", "scale"], to: .number(0)),
      edited(good, ["outline", "fits", "topLeft"], to: nil),
      edited(good, ["outline"], to: .object(["read": .bool(false), "reason": .string("lost")])),
    ] {
      #expect(validateReportedGeometry(doc).record == nil)
    }
  }

  @Test func v2VectorsRoundTrip() throws {
    for (name, outline, digest) in [
      ("record-synthetic-outline.json", ReportedOutlineFixture.read, pinnedV2Digests.outline),
      ("record-synthetic-outline-not-read.json", ReportedOutline.notRead(.noPath), pinnedV2Digests.notRead),
    ] {
      let r = try v2Record(outline)
      let url = v2VectorDir.appendingPathComponent(name)
      if writing {
        try FileManager.default.createDirectory(at: v2VectorDir, withIntermediateDirectories: true)
        try Data(try r.fileBytes()).write(to: url)
      }
      let stored = [UInt8](try #require(FileManager.default.contents(atPath: url.path), "missing \(name)"))
      let encoded = try r.fileBytes()
      #expect(stored == encoded, "\(name) differs from this implementation")
      let report = validateReportedGeometry(bytes: stored)
      #expect(report.problems == [], "\(name)")
      #expect(report.record == r)
      #expect(r.digest == "sha256:\(digest)", "\(name)")
    }
    let names = try FileManager.default.contentsOfDirectory(atPath: v2VectorDir.path).filter { $0.hasSuffix(".json") }
    #expect(names.sorted() == ["record-synthetic-outline-not-read.json", "record-synthetic-outline.json"])
  }
}
