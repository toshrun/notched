import Foundation
import NotchedCore
import NotchedProfiles
import NotchedTestSupport
import NotchedTools
import Testing

private let nativeRecordPath = packageRoot.appendingPathComponent(
  "vectors/reported-geometry-1/record-synthetic-native.json"
)
.path
private let scaledRecordPath = packageRoot.appendingPathComponent(
  "vectors/reported-geometry-1/record-synthetic-scaled.json"
)
.path

private func source(_ id: String) -> ModelCatalogue.Source {
  ModelCatalogue.Source(
    id: id, publisher: "P", title: "T", dated: "2026", read: "2026-11-25", supports: "test",
    url: "https://example.org/\(id)")
}

/// A catalogue of test models: `Test1,1` with the seed vector's panel (3024 x 1964) and expected kind `hole`, `Test2,1`
/// with a panel the seed does not have, `Test3,1` with no panel.
private func testCatalogue(expected: CutoutKind = .hole) -> ModelCatalogue {
  ModelCatalogue(
    sources: [source("s1")],
    models: [
      ModelCatalogue.Model(
        modelIdentifier: "Test1,1", name: "One", identifierSources: ["s1"],
        panel: .init(width: 3024, height: 1964, sources: ["s1"]),
        expectedCutout: .init(kind: expected, sources: ["s1"])),
      ModelCatalogue.Model(
        modelIdentifier: "Test2,1", name: "Two", identifierSources: ["s1"],
        panel: .init(width: 1000, height: 700, sources: ["s1"])),
      ModelCatalogue.Model(modelIdentifier: "Test3,1", name: "Three | pipe", identifierSources: ["s1"]),
    ])
}

private func coverage(
  _ catalogue: ModelCatalogue, profiles: [Profile] = [], records: [ReportedGeometry] = []
) -> ModelCoverage {
  ModelCoverage(catalogue: catalogue, catalogueDigest: "sha256:test", profiles: profiles, records: records)
}

private func seed() throws -> Profile { try loadProfile(atPath: seedVector) }

/// The synthetic seed promoted to `status` with the fields that status needs, sealed again. For tests only.
private func promoted(_ p: Profile, to status: ProfileStatus, id: String, date: String = "2026-11-04") throws -> Profile
{
  var p = p
  p.id = id
  p.status = status
  p.error = ProfileError(contourMax95Straight: 0.1, contourMax95Corner: 0.3)
  p.measurements = [Measurement(method: .edgeIntegration, version: "0.0.0", date: date, contributor: "test")]
  p.evidenceDigest = SHA256.hash(Array("evidence".utf8)).prefixed
  return try p.sealed()
}

private func rekeyed(_ p: Profile, model: String, width: Int? = nil, height: Int? = nil, id: String) throws -> Profile {
  var p = p
  p.id = id
  p.key.modelIdentifier = model
  if let width { p.key.panelWidth = width }
  if let height { p.key.panelHeight = height }
  return try p.sealed()
}

private func record(_ path: String = nativeRecordPath, build: String? = nil) throws -> ReportedGeometry {
  let loaded = try loadReportedGeometry(atPath: path)
  guard let build else { return loaded }
  var inputs = loaded.inputs
  inputs.osBuild = build
  return try ReportedGeometry(inputs)
}

/// The record at `path` made again holding `outline`.
private func record(_ path: String = nativeRecordPath, build: String? = nil, outline: ReportedOutline) throws
  -> ReportedGeometry
{
  var inputs = try loadReportedGeometry(atPath: path).inputs
  if let build { inputs.osBuild = build }
  return try ReportedGeometry(inputs, outline: outline)
}

@Suite struct ModelCoverageTests {
  /// Every figure has its own value, so swapping two of them in the JSON or the Markdown fails: 6 models, 5 stating an
  /// expected kind, 4 with a profile, 3 of them authoritative, 2 with a record.
  @Test func summaryFiguresAreEachDistinct() throws {
    let base = try seed()
    func model(_ n: Int, stated: Bool) -> ModelCatalogue.Model {
      ModelCatalogue.Model(
        modelIdentifier: "Sum\(n),1", name: "M\(n)", identifierSources: ["s1"],
        expectedCutout: stated ? .init(kind: .hole, sources: ["s1"]) : nil)
    }
    let catalogue = ModelCatalogue(
      sources: [source("s1")], models: (1...6).map { model($0, stated: $0 != 6) })
    var profiles = [Profile]()
    for n in 1...4 {
      let p = try rekeyed(base, model: "Sum\(n),1", id: "sum-\(n)")
      profiles.append(n <= 3 ? try promoted(p, to: .measured, id: "sum-\(n)-m") : p)
    }
    func recorded(_ n: Int) throws -> ReportedGeometry {
      var inputs = try record().inputs
      inputs.key.modelIdentifier = "Sum\(n),1"
      return try ReportedGeometry(inputs)
    }
    let c = coverage(catalogue, profiles: profiles, records: [try recorded(5), try recorded(6)])
    let s = c.summary
    #expect(s.models == 6 && s.expectedCutoutStated == 5 && s.withProfile == 4 && s.authoritative == 3)
    #expect(s.withRecords == 2)
    #expect(
      try #require(c.json["summary"])
        == .object([
          "models": .integer(6), "withProfile": .integer(4), "authoritative": .integer(3),
          "withRecords": .integer(2), "expectedCutoutStated": .integer(5),
        ]))
    #expect(
      Array(c.markdown.split(separator: "\n").suffix(5)) == [
        "- Models: 6", "- With a profile: 4", "- With an authoritative profile: 3", "- With records: 2",
        "- With an expected cut-out stated: 5",
      ])
  }

  /// Each figure of the summary counts what its name says: a seed has a profile but is not authoritative, a model with
  /// no expected kind is not counted as stated, and the JSON and the Markdown carry the same numbers.
  @Test func summaryCountsEachFigure() throws {
    let base = try seed()
    let measured = try promoted(
      try rekeyed(base, model: "Test2,1", width: 1000, height: 700, id: "test-two"), to: .measured, id: "test-two-m")
    let c = coverage(testCatalogue(), profiles: [base, measured], records: [try record()])
    let s = c.summary
    #expect(s.models == 3 && s.withProfile == 2 && s.authoritative == 1)
    #expect(s.withRecords == 1 && s.expectedCutoutStated == 1)
    let json = try #require(c.json["summary"])
    #expect(
      json
        == .object([
          "models": .integer(3), "withProfile": .integer(2), "authoritative": .integer(1),
          "withRecords": .integer(1), "expectedCutoutStated": .integer(1),
        ]))
    let lines = c.markdown.split(separator: "\n").suffix(5)
    #expect(
      Array(lines) == [
        "- Models: 3", "- With a profile: 2", "- With an authoritative profile: 1", "- With records: 1",
        "- With an expected cut-out stated: 1",
      ])
  }

  /// A model with no profile and no expected kind is unknown; either one makes the cut-out known.
  @Test func cutoutUnknownIsApartFromNoProfile() throws {
    let c = coverage(testCatalogue(), profiles: [try seed()])
    #expect(c.rows.map(\.cutoutUnknown) == [false, true, true])
    #expect(c.rows[0].profile != nil && c.rows[1].profile == nil)
    let rows = try #require(c.json["models"]?.arrayValue)
    #expect(rows.map { $0["cutoutUnknown"] } == [.bool(false), .bool(true), .bool(true)])
    #expect(c.markdown.contains("cut-out unknown"))
    // no expected kind, but a profile gives the cut-out: known
    let profiled = coverage(testCatalogue(), profiles: [try rekeyed(try seed(), model: "Test3,1", id: "test-three")])
    #expect(profiled.rows[2].profile != nil && profiled.rows[2].cutoutUnknown == false)
    let known = coverage(testCatalogue(expected: .noCutout), profiles: [])
    #expect(known.rows[0].cutoutUnknown == false && known.rows[0].profile == nil)
  }

  /// The seed has no `cutout` block, so it reads as a notch whatever the catalogue expects: the expected kind is shown
  /// beside it and never becomes the profile's kind.
  @Test func expectedNeverBecomesTheProfileKind() throws {
    let plain = try seed()
    #expect(plain.cutout == nil)
    let c = coverage(testCatalogue(expected: .hole), profiles: [plain])
    let row = try #require(c.rows.first)
    #expect(row.model.expectedCutout?.kind == .hole)
    #expect(row.profile?.kind == .notch)
    let none = coverage(testCatalogue(expected: .noCutout), profiles: [plain])
    #expect(none.rows[0].profile?.kind == .notch)
  }

  /// With a seed and a measured profile for one model, the row shows the measured one, with its scope, and both counted.
  @Test func bestStatusAndScope() throws {
    let base = try seed()
    #expect(base.scope == .model)
    let measured = try promoted(base, to: .measured, id: "test-measured")
    var onOneUnit = base
    onOneUnit.scope = .device
    let device = try promoted(onOneUnit, to: .measured, id: "test-device", date: "2026-11-03")
    let c = coverage(testCatalogue(), profiles: [base, measured])
    let best = try #require(c.rows[0].profile)
    #expect(best.id == "test-measured" && best.status == .measured && best.count == 2)
    #expect(best.digest == measured.digest && best.scope == .model)
    // equally trusted: the most recently measured wins, whatever the order, with its own scope
    #expect(coverage(testCatalogue(), profiles: [device, measured]).rows[0].profile?.id == "test-measured")
    #expect(coverage(testCatalogue(), profiles: [measured, device]).rows[0].profile?.id == "test-measured")
    let onlyDevice = try #require(coverage(testCatalogue(), profiles: [base, device]).rows[0].profile)
    #expect(onlyDevice.id == "test-device" && onlyDevice.scope == .device && onlyDevice.count == 2)
    // a row with no profile has none
    #expect(c.rows[1].profile == nil && c.rows[2].profile == nil)
  }

  /// Three files of two builds and two modes, one of them a copy of another: 3 records is wrong, the copy counts once.
  @Test func recordsCountBuildsAndModes() throws {
    let native = try record()
    let scaled = try record(scaledRecordPath)
    let otherBuild = try record(build: "0B1")
    let copy = try record()
    let c = coverage(testCatalogue(), records: [native, scaled, otherBuild, copy])
    let counts = c.rows[0].records
    #expect(counts.records == 3, "native, scaled, and the other build; the copy counts once")
    #expect(counts.osBuilds == 2)
    #expect(counts.modes == 2, "native and scaled; the other build repeats the native mode")
    #expect(c.recordCount == 4)
    #expect(c.rows[1].records.records == 0 && c.rows[1].records.osBuilds == 0 && c.rows[1].records.modes == 0)
  }

  /// Two records whose outline was read, one copied, count 2; a record holding only the reason and one with no outline
  /// count none.
  @Test func recordsCountThoseThatCarryAnOutline() throws {
    let native = try record(outline: ReportedOutlineFixture.read)
    let scaled = try record(scaledRecordPath, outline: ReportedOutlineFixture.read)
    let reason = try record(build: "0B1", outline: .notRead(.noPath))
    let v1 = try record(build: "0C2")
    let c = coverage(testCatalogue(), records: [native, scaled, reason, v1, native])
    let counts = c.rows[0].records
    #expect(counts.records == 4)
    #expect(counts.withOutline == 2, "native and scaled; the reason and the v1 record carry none, the copy counts once")
    #expect(c.json["models"]?[0]?["records"]?["withOutline"] == .integer(2))
    #expect(c.rows[1].records.withOutline == 0)
  }

  /// A profile or record of a model the catalogue lacks, or of another panel than the catalogue's, is listed apart and
  /// never counted in a row.
  @Test func unmatchedInputsAreListedApart() throws {
    let base = try seed()
    let unknown = try rekeyed(base, model: "Test9,9", id: "test-unknown")
    let otherPanel = try rekeyed(base, model: "Test2,1", id: "test-other-panel")
    let free = try rekeyed(base, model: "Test3,1", width: 1234, height: 567, id: "test-free-panel")
    let c = coverage(testCatalogue(), profiles: [unknown, otherPanel, free])
    #expect(c.uncatalogued.map(\.modelIdentifier) == ["Test2,1", "Test9,9"])
    #expect(c.uncatalogued.map(\.reason) == [.panelDiffers, .notInTheCatalogue])
    #expect(c.uncatalogued[0].profile?.id == "test-other-panel")
    #expect(c.rows[0].profile == nil && c.rows[1].profile == nil)
    // a catalogued model with no panel takes any panel size
    #expect(c.rows[2].profile?.id == "test-free-panel")
    // records follow the same rule
    var inputs = try record().inputs
    inputs.key.modelIdentifier = "Test2,1"
    let other = try ReportedGeometry(inputs)
    let r = coverage(testCatalogue(), records: [other])
    #expect(r.rows[1].records.records == 0)
    #expect(r.uncatalogued.map(\.modelIdentifier) == ["Test2,1"] && r.uncatalogued[0].records.records == 1)
  }

  @Test func uncataloguedAreSortedByIdentifierThenPanel() throws {
    let base = try seed()
    let list = try [
      rekeyed(base, model: "Test9,9", width: 20, height: 5, id: "a"),
      rekeyed(base, model: "Test9,9", width: 10, height: 9, id: "b"),
      rekeyed(base, model: "Test8,8", width: 30, height: 1, id: "c"),
      rekeyed(base, model: "Test9,9", width: 10, height: 2, id: "d"),
    ]
    let u = coverage(testCatalogue(), profiles: list).uncatalogued
    #expect(
      u.map { "\($0.modelIdentifier) \($0.panelWidth)x\($0.panelHeight)" } == [
        "Test8,8 30x1", "Test9,9 10x2", "Test9,9 10x9", "Test9,9 20x5",
      ])
  }

  // MARK: the committed document

  /// `docs/coverage.md` is what the published catalogue, the published profiles, and the records folder give.
  @Test func committedCoverageIsGenerated() throws {
    let generated = try Operations.modelCoverage(
      catalogue: nil, profileDirectories: [], recordDirectories: [packageRoot.appendingPathComponent("records").path]
    ).markdown
    let committed = try String(contentsOf: packageRoot.appendingPathComponent("docs/coverage.md"), encoding: .utf8)
    #expect(
      generated == committed,
      "docs/coverage.md differs: run `notched models --markdown --records records > docs/coverage.md` at the repository root"
    )
  }

  @Test func coverageIsDeterministic() throws {
    let records = [packageRoot.appendingPathComponent("vectors/reported-geometry-1").path]
    func run() throws -> (String, [UInt8]) {
      let c = try Operations.modelCoverage(catalogue: nil, profileDirectories: [], recordDirectories: records)
      return (c.markdown, try c.json.canonicalCompact())
    }
    let (m1, j1) = try run()
    let (m2, j2) = try run()
    #expect(m1 == m2 && j1 == j2)
    for text in [m1, String(decoding: j1, as: UTF8.self)] {
      #expect(!text.contains(packageRoot.path) && !text.contains("/Users/") && !text.contains("/tmp"))
    }
    #expect(m1.hasSuffix("\n") && !m1.hasSuffix("\n\n") && !m1.contains("\r"))
  }

  // MARK: Markdown and JSON are one computation

  /// The cells of the Markdown rows equal the values of the JSON rows.
  @Test func markdownAndJSONAgree() throws {
    let base = try seed()
    let measured = try promoted(base, to: .measured, id: "test-measured")
    let unknown = try rekeyed(base, model: "Test9,9", id: "test-unknown")
    let c = coverage(
      testCatalogue(), profiles: [base, measured, unknown],
      records: [try record(), try record(scaledRecordPath, outline: ReportedOutlineFixture.read)])
    let json = c.json
    let lines = c.markdown.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    func cells(_ line: String) -> [String] {
      line.dropFirst(2).dropLast(2).components(separatedBy: " | ")
    }
    let header = try #require(lines.firstIndex { $0.hasPrefix("| Model |") })
    let rows = lines[(header + 2)...].prefix { $0.hasPrefix("| ") }.map(cells)
    let models = try #require(json["models"]?.arrayValue)
    #expect(rows.count == models.count && rows.count == 3)
    for (row, model) in zip(rows, models) {
      let profile = model["profile"]
      #expect(row[0].replacingOccurrences(of: "\\|", with: "|") == model["name"]?.stringValue)
      #expect(row[1] == "`\(model["modelIdentifier"]?.stringValue ?? "")`")
      let panel = model["panel"].flatMap { $0.isNull ? nil : $0 }
      #expect(
        row[2] == (panel.map { "\($0["width"]?.intValue ?? 0) × \($0["height"]?.intValue ?? 0)" } ?? "not sourced"))
      #expect(
        row[3]
          == (model["expectedCutout"]?["kind"]?.stringValue
            ?? (model["cutoutUnknown"] == .bool(true) ? "cut-out unknown" : "not sourced")))
      #expect(row[4] == String(model["records"]?["records"]?.intValue ?? -1))
      #expect(row[5] == String(model["records"]?["osBuilds"]?.intValue ?? -1))
      #expect(row[6] == String(model["records"]?["modes"]?.intValue ?? -1))
      #expect(row[7] == String(model["records"]?["withOutline"]?.intValue ?? -1))
      if let profile, !profile.isNull {
        #expect(row[8] == "`\(profile["id"]?.stringValue ?? "")` (\(profile["status"]?.stringValue ?? ""))")
        #expect(row[9] == profile["scope"]?.stringValue && row[10] == profile["kind"]?.stringValue)
      } else {
        #expect(row[8] == "none" && row[9] == "-" && row[10] == "-")
      }
    }
    #expect(models[0]["profile"]?["status"]?.stringValue == "measured")
    #expect(models[0]["records"]?["modes"]?.intValue == 2)
    #expect(models[0]["records"]?["withOutline"]?.intValue == 1, "the scaled record carries the outline")
    let uncatalogued = try #require(json["uncatalogued"]?.arrayValue)
    #expect(uncatalogued.count == 1 && c.markdown.contains("| `Test9,9` | 3024 × 1964 | not in the catalogue |"))
    #expect(uncatalogued[0]["reason"]?.stringValue == "not in the catalogue")
    #expect(json["inputs"]?["profiles"]?.intValue == 3 && json["inputs"]?["records"]?.intValue == 2)
    #expect(json["note"]?.stringValue == ModelCoverage.note)
  }

  /// Absent catalogue values are `null` in the JSON and `not sourced` in the Markdown, and a pipe in a name is escaped.
  @Test func absentValuesAreShownAsAbsent() throws {
    let c = coverage(testCatalogue())
    let row = try #require(c.json["models"]?.arrayValue?[2])
    #expect(row["panel"] == .null && row["expectedCutout"] == .null && row["profile"] == .null)
    #expect(
      c.markdown.contains(
        "| Three \\| pipe | `Test3,1` | not sourced | cut-out unknown | 0 | 0 | 0 | 0 | none | - | - |"))
    #expect(c.markdown.contains("## Not matching the catalogue\n\nNone.\n"))
  }

  // MARK: strict inputs

  private func folder(_ files: [String: String]) throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notched-cov-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for (name, text) in files { try Data(text.utf8).write(to: dir.appendingPathComponent(name)) }
    return dir
  }

  @Test func anInvalidFileInAFolderIsAnErrorNotASkip() throws {
    let bad = try folder(["bad.json": "{}", "README.md": "not json"])
    defer { try? FileManager.default.removeItem(at: bad) }
    func failure(records: [String] = [], profiles: [String] = [], catalogue: String? = nil) -> NotchedError? {
      do {
        _ = try Operations.modelCoverage(
          catalogue: catalogue, profileDirectories: profiles, recordDirectories: records, publishedProfiles: [])
        return nil
      } catch let e as NotchedError { return e } catch { return NotchedError(.usage, "\(error)") }
    }
    let record = failure(records: [bad.path])
    #expect(record?.code == .file && record?.message.contains("bad.json") == true, "\(String(describing: record))")
    let profile = failure(profiles: [bad.path])
    #expect(profile?.code == .profile && profile?.message.contains("bad.json") == true)
    let catalogue = failure(catalogue: bad.appendingPathComponent("bad.json").path)
    #expect(catalogue?.code == .file && catalogue?.message.contains("bad.json") == true)
    #expect(failure(records: [bad.appendingPathComponent("missing").path])?.code == .file)
    #expect(failure(profiles: [bad.appendingPathComponent("missing").path])?.code == .file)
    // a folder holding only non-JSON files is fine
    let quiet = try folder(["README.md": "text"])
    defer { try? FileManager.default.removeItem(at: quiet) }
    #expect(failure(records: [quiet.path], profiles: [quiet.path]) == nil)
  }

  @Test func profilesInAFolderJoinThePublishedOnesOnce() throws {
    let published = try seed()
    let dir = try folder([:])
    defer { try? FileManager.default.removeItem(at: dir) }
    try Data(try published.fileBytes()).write(to: dir.appendingPathComponent("seed.json"))
    let c = try Operations.modelCoverage(
      catalogue: nil, profileDirectories: [dir.path], recordDirectories: [], publishedProfiles: [published])
    #expect(c.profileCount == 1, "the folder's copy and the published profile are one")
    let other = try promoted(published, to: .measured, id: "test-measured")
    let two = try Operations.modelCoverage(
      catalogue: nil, profileDirectories: [dir.path], recordDirectories: [], publishedProfiles: [published, other])
    #expect(two.profileCount == 2)
  }
}
