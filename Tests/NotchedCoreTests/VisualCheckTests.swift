// Visual-check records: the schema, the named rules, the vectors, the folder, and that a record never touches a
// profile.
import Foundation
import NotchFitCore
import NotchedCore
import Testing

private let checkVectorDir = packageRoot.appendingPathComponent("vectors/visual-check-1")
private let writingChecks = ProcessInfo.processInfo.environment["NOTCHED_WRITE_VECTORS"] == "1"

/// A notch's segments, which the vectors list: the ring round a hole is the hole's alone.
private let allSegments: [VisualCheckSegment] = VisualCheckSegment.allCases.filter { $0 != .cutoutRing }

/// A crisp check of the synthetic seed: mixed results, one misfit stated and one not.
private func crispEntries() -> [VisualCheckEntry] {
  [
    VisualCheckEntry(segment: .topEdge, result: .fits),
    VisualCheckEntry(segment: .shoulderLeft, result: .fits),
    VisualCheckEntry(segment: .shoulderRight, result: .fits),
    VisualCheckEntry(segment: .cutoutSideLeft, result: .doesNotFit, misfit: .gap),
    VisualCheckEntry(segment: .cutoutSideRight, result: .fits),
    VisualCheckEntry(segment: .cutoutBottom, result: .doesNotFit),
    VisualCheckEntry(segment: .cornerTopLeft, result: .notChecked),
    VisualCheckEntry(segment: .cornerTopRight, result: .notChecked),
    VisualCheckEntry(segment: .cornerBottomRight, result: .notChecked),
    VisualCheckEntry(segment: .cornerBottomLeft, result: .notChecked),
  ]
}

private let nativeMode = VisualCheck.Mode(framebufferWidth: 3024, framebufferHeight: 1964, native: true, scale: 2)

private func makeCheck(
  of profile: Profile, style: VisualCheckStyle = .crisp, segments: [VisualCheckEntry] = crispEntries()
) throws -> VisualCheck {
  try VisualCheck(
    of: profile, mode: nativeMode, osBuild: "0A0", handle: "test", date: "2026-11-03", style: style,
    segments: segments)
}

private func vectorBytes(_ name: String) throws -> [UInt8] {
  [UInt8](try #require(FileManager.default.contents(atPath: checkVectorDir.appendingPathComponent(name).path)))
}

private func writeVector(_ record: VisualCheck, _ name: String) throws {
  guard writingChecks else { return }
  try FileManager.default.createDirectory(at: checkVectorDir, withIntermediateDirectories: true)
  try Data(try record.fileBytes()).write(to: checkVectorDir.appendingPathComponent(name))
}

private func named(_ problems: [String], _ name: String) -> Bool { problems.contains { $0.hasPrefix(name + ":") } }

@Suite struct VisualCheckTests {
  @Test func embeddedSchemaMatchesTheFile() throws {
    let file = try String(contentsOf: packageRoot.appendingPathComponent("schema/visual-check.schema.json"))
    #expect(visualCheckSchemaText + "\n" == file, "run scripts/embed-schema.sh")
    _ = try JSONSchema(try JSONValue.parse(visualCheckSchemaText))
  }

  @Test func segmentNamesAreTheElevenTheSpecNames() {
    #expect(
      VisualCheckSegment.allCases.map(\.rawValue) == [
        "top-edge", "shoulder-left", "shoulder-right", "cutout-side-left", "cutout-side-right", "cutout-bottom",
        "cutout-ring", "corner-top-left", "corner-top-right", "corner-bottom-right", "corner-bottom-left",
      ])
  }

  @Test func recordTakesTheProfilesIdDigestAndKey() throws {
    let profile = try syntheticProfile(id: "synthetic-seed")
    let record = try makeCheck(of: profile)
    #expect(record.profileID == "synthetic-seed" && record.profileDigest == profile.digest)
    #expect(record.display == profile.key)
    #expect(record.problems(against: profile) == [])
    #expect(try record.computedDigest() == record.digest)
    let report = validateVisualCheck(record.json)
    #expect(report.problems == [] && report.record == record)
  }

  @Test func vectorsAreTheirOwnCanonicalFormAndValidate() throws {
    let seed = try syntheticProfile(id: "synthetic-seed")
    let crisp = try makeCheck(of: seed)
    let glow = try makeCheck(
      of: seed, style: .glow, segments: allSegments.map { VisualCheckEntry(segment: $0, result: .notChecked) })
    let glowMarked = try makeCheck(
      of: seed, style: .glow,
      segments: [
        VisualCheckEntry(segment: .topEdge, result: .fits),
        VisualCheckEntry(segment: .cutoutBottom, result: .notChecked),
      ])
    let duplicate = try makeCheck(
      of: seed,
      segments: [
        VisualCheckEntry(segment: .topEdge, result: .fits),
        VisualCheckEntry(segment: .topEdge, result: .doesNotFit),
      ])
    let ringOnNotch = try makeCheck(
      of: seed,
      segments: [
        VisualCheckEntry(segment: .topEdge, result: .fits),
        VisualCheckEntry(segment: .cutoutRing, result: .fits),
      ])
    // a record of the seed's notch with the notch changed by half a pixel: same id, other digest
    var edited = seed
    edited.contour[0].x += 0.5
    let wrongDigest = try makeCheck(of: try edited.sealed())
    // a misfit on a segment that fits: the schema refuses it
    let misfitOnFit = try makeCheck(
      of: seed,
      segments: [
        VisualCheckEntry(segment: .topEdge, result: .fits),
        VisualCheckEntry(segment: .cutoutBottom, result: .fits, misfit: .gap),
      ])
    // a corner the profile leaves out, marked as seen
    let open = try syntheticOpenCornersProfile()
    let unmeasuredCorner = try makeCheck(
      of: open,
      segments: [
        VisualCheckEntry(segment: .cornerTopLeft, result: .fits),
        VisualCheckEntry(segment: .cornerBottomRight, result: .fits),
      ])
    /// `alone`: the one problem the record has by itself; `against`: how many problems the profile gives.
    let vectors: [(name: String, record: VisualCheck, profile: Profile, alone: String?, against: Int)] = [
      ("record-synthetic-duplicate.json", duplicate, seed, "segment-duplicate", 0),
      ("record-synthetic-ring-on-notch.json", ringOnNotch, seed, nil, 1),
      ("record-synthetic-crisp.json", crisp, seed, nil, 0),
      ("record-synthetic-glow.json", glow, seed, nil, 0),
      ("record-synthetic-glow-marked.json", glowMarked, seed, "glow-not-for-judging", 0),
      ("record-synthetic-wrong-digest.json", wrongDigest, seed, nil, 1),
      ("record-synthetic-misfit-on-fit.json", misfitOnFit, seed, "/", 0),
      ("record-synthetic-unmeasured-corner.json", unmeasuredCorner, open, nil, 1),
    ]
    for (name, record, profile, alone, against) in vectors {
      try writeVector(record, name)
      let stored = try vectorBytes(name)
      let written = try record.fileBytes()
      #expect(stored == written, "\(name) differs from this implementation")
      let report = validateVisualCheck(bytes: stored)
      if let alone {
        #expect(report.problems.count == 1 && report.problems[0].hasPrefix(alone), "\(name): \(report.problems)")
      } else {
        #expect(report.problems == [], "\(name)")
      }
      if alone == "/" { continue }  // the schema refuses it, so nothing is decoded
      #expect(report.record == record)
      #expect(try report.record?.fileBytes() == stored)
      // the profile's rules are refused only against a profile, never by the record alone
      #expect(record.problems(against: profile).count == against, "\(name)")
    }
    #expect(
      try makeCheck(of: seed).problems(against: seed) == [] && wrongDigest.problems(against: seed).count == 1
        && named(wrongDigest.problems(against: seed), "profile-mismatch"))
    #expect(unmeasuredCorner.problems(against: open).allSatisfy { named([$0], "segment-not-in-profile") })
    // the profile the vectors name is the vector profile
    let profileFile = try Data(contentsOf: packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json"))
    #expect(try Profile.decode(JSONValue.parse([UInt8](profileFile))).digest == crisp.profileDigest)
  }

  /// A segment the schema does not name is refused by the schema; the record is sealed, so nothing else is wrong.
  @Test func aSegmentTheSchemaDoesNotNameIsRefused() throws {
    let seed = try syntheticProfile(id: "synthetic-seed")
    let sealed = try makeCheck(of: seed, segments: [VisualCheckEntry(segment: .topEdge, result: .fits)])
    guard case .object(var o) = sealed.json else { throw NotchedError(.file, "not an object") }
    o["segments"] = .array([
      .object(["segment": .string("top-edge"), "result": .string("fits")]),
      .object(["segment": .string("cutout-middle"), "result": .string("fits")]),
    ])
    o["digest"] = nil
    o["digest"] = .string(SHA256.hash(try JSONValue.object(o).canonicalCompact()).prefixed)
    let bytes = try JSONValue.object(o).canonicalPretty()
    let name = "record-synthetic-unknown-segment.json"
    if writingChecks {
      try FileManager.default.createDirectory(at: checkVectorDir, withIntermediateDirectories: true)
      try Data(bytes).write(to: checkVectorDir.appendingPathComponent(name))
    }
    #expect(try vectorBytes(name) == bytes, "\(name) differs from this implementation")
    let report = validateVisualCheck(bytes: bytes)
    #expect(
      report.record == nil && report.problems.count >= 1 && report.problems.allSatisfy { $0.hasPrefix("/") },
      "\(report.problems)")
    #expect(
      report.problems.contains { $0.contains("cutout-middle") || $0.contains("segments/1") }, "\(report.problems)")
  }

  @Test func aHolesRingCanBeMarkedAndANotchRecordHasNone() throws {
    let seed = try syntheticProfile()
    #expect(!allSegments.contains(.cutoutRing) && VisualCheckSegment.allCases.contains(.cutoutRing))
    for entry in [
      VisualCheckEntry(segment: .cutoutRing, result: .fits),
      VisualCheckEntry(segment: .cutoutRing, result: .doesNotFit, misfit: .gap),
    ] {
      let record = try makeCheck(of: seed, segments: [VisualCheckEntry(segment: .topEdge, result: .fits), entry])
      #expect(validateVisualCheck(record.json).problems == [])
    }
  }

  @Test func everyVectorInTheFolderIsAccountedFor() throws {
    let names = try FileManager.default.contentsOfDirectory(atPath: checkVectorDir.path).sorted()
    #expect(
      names == [
        "record-synthetic-crisp.json", "record-synthetic-duplicate.json", "record-synthetic-glow-marked.json",
        "record-synthetic-glow.json", "record-synthetic-misfit-on-fit.json", "record-synthetic-ring-on-notch.json",
        "record-synthetic-unknown-segment.json", "record-synthetic-unmeasured-corner.json",
        "record-synthetic-wrong-digest.json",
      ])
  }

  @Test func glowRecordThatMarksASegmentIsRefusedByName() throws {
    let seed = try syntheticProfile()
    for result in [VisualCheckResult.fits, .doesNotFit] {
      let record = try makeCheck(
        of: seed, style: .glow, segments: [VisualCheckEntry(segment: .topEdge, result: result)])
      let report = validateVisualCheck(record.json)
      #expect(report.problems.count == 1 && named(report.problems, "glow-not-for-judging"), "\(report.problems)")
    }
    // a glow record that marks nothing, or marks no segment at all, is valid
    let glowJSON = try makeCheck(of: seed, style: .glow, segments: []).json
    #expect(validateVisualCheck(glowJSON).ok)
    // the same marks in a crisp record are valid
    #expect(
      validateVisualCheck(try makeCheck(of: seed, segments: [VisualCheckEntry(segment: .topEdge, result: .fits)]).json)
        .ok)
  }

  @Test func tamperedRecordIsRefusedByDigest() throws {
    var doc = try #require(try makeCheck(of: try syntheticProfile()).json.objectValue)
    doc["handle"] = .string("someone-else")
    let report = validateVisualCheck(.object(doc))
    #expect(report.problems.count == 1 && named(report.problems, "digest-mismatch"), "\(report.problems)")
  }

  /// The schema refuses what it can state; each edit leaves the rest of the record alone.
  @Test func schemaRefusesMalformedRecords() throws {
    let base = try #require(try makeCheck(of: try syntheticProfile()).json.objectValue)
    func refused(_ label: String, _ edit: (inout [String: JSONValue]) -> Void) {
      var doc = base
      edit(&doc)
      let report = validateVisualCheck(.object(doc))
      #expect(report.record == nil && report.problems.contains { $0.hasPrefix("/") }, "\(label): \(report.problems)")
    }
    func segments(_ items: [JSONValue]) -> (inout [String: JSONValue]) -> Void { { $0["segments"] = .array(items) } }
    func entry(_ segment: String, _ result: String, misfit: String? = nil) -> JSONValue {
      var o: [String: JSONValue] = ["segment": .string(segment), "result": .string(result)]
      if let misfit { o["misfit"] = .string(misfit) }
      return .object(o)
    }
    refused("another schema") { $0["schema"] = .string("visual-check-2") }
    refused("unknown style") { $0["style"] = .string("soft") }
    refused("unknown segment", segments([entry("left-ear", "fits")]))
    refused("unknown result", segments([entry("top-edge", "maybe")]))
    refused("misfit on a fit", segments([entry("top-edge", "fits", misfit: "gap")]))
    refused("misfit on not-checked", segments([entry("top-edge", "not-checked", misfit: "step")]))
    refused("unknown misfit", segments([entry("top-edge", "does-not-fit", misfit: "wobble")]))
    refused("bad date") { $0["date"] = .string("3 Nov 2026") }
    refused("bad handle") { $0["handle"] = .string("Real Name") }
    refused("bad build") { $0["osBuild"] = .string("26.1") }
    refused("bad digest") { $0["profileDigest"] = .string("abc") }
    refused("extra key") { $0["serial"] = .string("C02") }
    refused("missing mode") { $0["mode"] = nil }
    for misfit in ["gap", "hidden", "doubled", "step"] {
      var doc = base
      doc["segments"] = .array([entry("cutout-bottom", "does-not-fit", misfit: misfit)])
      let sealed = try VisualCheck.decode(.object(doc))
      #expect(validateVisualCheck(sealed.json).problems.allSatisfy { $0.hasPrefix("digest-mismatch") })
    }
  }

  @Test func aSegmentListedTwiceIsRefusedByName() throws {
    let seed = try syntheticProfile()
    let twice = try makeCheck(
      of: seed,
      segments: [
        VisualCheckEntry(segment: .cutoutBottom, result: .fits),
        VisualCheckEntry(segment: .cutoutBottom, result: .notChecked),
      ])
    let found = validateVisualCheck(twice.json).problems
    #expect(found.count == 1 && named(found, "segment-duplicate"), "\(found)")
  }

  @Test func aSegmentTheProfileCannotHaveIsRefusedAgainstTheProfile() throws {
    let notch = try syntheticProfile(id: "synthetic-seed")
    let hole = try syntheticHoleProfile()
    let none = try syntheticNoneProfile()
    func found(
      _ segment: VisualCheckSegment, in profile: Profile, _ result: VisualCheckResult = .fits
    ) throws -> [String] {
      try makeCheck(of: profile, segments: [VisualCheckEntry(segment: segment, result: result)])
        .problems(against: profile)
    }
    // by itself the record is valid: the rule needs the profile
    let ring = try makeCheck(of: notch, segments: [VisualCheckEntry(segment: .cutoutRing, result: .fits)])
    #expect(validateVisualCheck(ring.json).problems == [])
    let stored = try #require(validateVisualCheck(bytes: try vectorBytes("record-synthetic-ring-on-notch.json")).record)
    let refused = stored.problems(against: notch)
    #expect(refused.count == 1 && named(refused, "segment-not-in-profile"), "\(refused)")
    #expect(try found(.cutoutRing, in: notch).count == 1)
    let ringProblems = try found(.cutoutRing, in: notch)
    #expect(named(ringProblems, "segment-not-in-profile"))
    for segment in [VisualCheckSegment.shoulderLeft, .shoulderRight, .cutoutSideLeft, .cutoutSideRight, .cutoutBottom] {
      #expect(try found(segment, in: hole).count == 1, "\(segment) in a hole")
      #expect(try found(segment, in: none).count == 1, "\(segment) with no cut-out")
      #expect(try found(segment, in: notch) == [])
    }
    #expect(try found(.cutoutRing, in: hole) == [])
    #expect(try found(.cutoutRing, in: none).count == 1)
    for segment in [VisualCheckSegment.topEdge, .cornerTopLeft, .cornerTopRight, .cornerBottomRight, .cornerBottomLeft]
    {
      // a corner is marked only where the profile states it; not-checked is valid for any
      for profile in [notch, hole, none] {
        #expect(try found(segment, in: profile, .notChecked) == [])
        if segment == .topEdge { #expect(try found(segment, in: profile) == []) }
      }
    }
  }

  @Test func aCornerTheProfileDoesNotMeasureIsRefusedAgainstTheProfile() throws {
    let open = try syntheticOpenCornersProfile()  // top corners circular, bottom-left square, bottom-right left out
    let square = try syntheticSquareCornersProfile()  // top corners circular, bottom corners square
    let all = try syntheticCornersProfile()
    let seed = try syntheticProfile()  // states no corners
    func found(_ segment: VisualCheckSegment, _ result: VisualCheckResult, in profile: Profile) throws -> [String] {
      try makeCheck(of: profile, segments: [VisualCheckEntry(segment: segment, result: result)])
        .problems(against: profile)
    }
    for result in [VisualCheckResult.fits, .doesNotFit] {
      let refused = try found(.cornerBottomRight, result, in: open)
      #expect(refused.count == 1 && named(refused, "segment-not-in-profile"), "\(refused)")
      #expect(refused[0].contains("corner-bottom-right"))
      // a square corner and a circular one count as stated
      #expect(try found(.cornerBottomLeft, result, in: open) == [])
      #expect(try found(.cornerTopLeft, result, in: open) == [])
      #expect(try found(.cornerBottomRight, result, in: square) == [])
      for segment in [VisualCheckSegment.cornerTopLeft, .cornerTopRight, .cornerBottomRight, .cornerBottomLeft] {
        #expect(try found(segment, result, in: all) == [])
        // no panel.corners at all states none of the four
        #expect(try found(segment, result, in: seed).count == 1, "\(segment) of a profile with no corners")
      }
    }
    // not-checked is the one honest entry for a corner nobody measured
    #expect(try found(.cornerBottomRight, .notChecked, in: open) == [])
    #expect(
      validateVisualCheck(try makeCheck(of: open, segments: [.init(segment: .cornerBottomRight, result: .fits)]).json)
        .ok)
  }

  @Test func recordOfAnotherProfileIsNamed() throws {
    let seed = try syntheticProfile(id: "synthetic-seed")
    let record = try makeCheck(of: seed)
    let other = try syntheticHoleProfile()
    let found = record.problems(against: other)
    let mismatches = found.filter { $0.hasPrefix("profile-mismatch: ") }
    #expect(mismatches.count == 3, "\(found)")
    // the seed's notch segments are not a hole's
    #expect(found.contains { $0.hasPrefix("segment-not-in-profile: ") })
    var edited = seed
    edited.contour[0].x += 0.5
    edited = try edited.sealed()
    #expect(record.problems(against: edited).count == 1)
  }

  @Test func recordIsHeldToTheProfileWithItsDigestThenItsId() throws {
    let seed = try syntheticProfile(id: "synthetic-seed")
    var edited = seed
    edited.contour[0].x += 0.5
    edited = try edited.sealed()
    let record = try makeCheck(of: seed)
    #expect(record.problems(among: [edited, seed]) == [])
    #expect(record.problems(among: [seed, edited]) == [])
    let earlier = record.problems(among: [edited])
    #expect(earlier.count == 1 && named(earlier, "profile-mismatch"), "\(earlier)")
    let none = record.problems(among: [try syntheticHoleProfile()])
    #expect(none.count == 1 && named(none, "profile-not-found"), "\(none)")
    #expect(named(record.problems(among: []), "profile-not-found"))
  }

  @Test func foldersAndFileNames() throws {
    let support = URL(fileURLWithPath: "/tmp/support")
    #expect(VisualCheckFolder.url(applicationSupport: support).path == "/tmp/support/Notched/checks")
    #expect(
      VisualCheckFolder.url(applicationSupport: support).deletingLastPathComponent()
        == SeedsFolder.url(applicationSupport: support).deletingLastPathComponent())
    let record = try makeCheck(of: try syntheticProfile(id: "Mac17,2-3024x1964-hand-fit-2026-11-07"))
    #expect(
      VisualCheckFolder.fileName(for: record) == "Mac17,2-3024x1964-hand-fit-2026-11-07.2026-11-03.test.check.json")
    #expect(
      VisualCheckFolder.fileName(for: record, copy: 3)
        == "Mac17,2-3024x1964-hand-fit-2026-11-07.2026-11-03.test.3.check.json")
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("names-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    #expect(
      VisualCheckFolder.freeURL(for: record, in: folder).lastPathComponent == VisualCheckFolder.fileName(for: record))
    try Data().write(to: folder.appendingPathComponent(VisualCheckFolder.fileName(for: record)))
    #expect(
      VisualCheckFolder.freeURL(for: record, in: folder).lastPathComponent
        == VisualCheckFolder.fileName(for: record, copy: 2))
  }

  /// Saving a record of the same name again never replaces a file: each save takes the next free number.
  @Test func recordsOfOneNameAreNeverReplaced() throws {
    let record = try makeCheck(of: try syntheticProfile(id: "synthetic-seed"))
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("saves-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var saved: [String] = []
    for n in 1...4 {
      let url = try VisualCheckFolder.save(Data("record \(n)".utf8), for: record, in: folder)
      saved.append(url.lastPathComponent)
    }
    #expect(
      saved == [
        "synthetic-seed.2026-11-03.test.check.json", "synthetic-seed.2026-11-03.test.2.check.json",
        "synthetic-seed.2026-11-03.test.3.check.json", "synthetic-seed.2026-11-03.test.4.check.json",
      ])
    for (n, name) in saved.enumerated() {
      #expect(try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8) == "record \(n + 1)")
    }
  }

  /// A name taken after `freeURL` looked is skipped, not written over, and saves that run at once each keep their own
  /// file.
  @Test func aSaveNeverWritesOverAFileEvenWhenSavesRaceOrTheNameWasTaken() throws {
    let record = try makeCheck(of: try syntheticProfile(id: "synthetic-seed"))
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("race-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    // the name `freeURL` suggests is taken before the write
    let suggested = VisualCheckFolder.freeURL(for: record, in: folder)
    try Data("earlier".utf8).write(to: suggested)
    let saved = try VisualCheckFolder.save(Data("later".utf8), for: record, in: folder)
    #expect(saved.lastPathComponent == VisualCheckFolder.fileName(for: record, copy: 2))
    #expect(try String(contentsOf: suggested, encoding: .utf8) == "earlier")
    // many saves at once
    final class Box: @unchecked Sendable {
      let lock = NSLock()
      var urls: [URL] = []
      var failures = 0
    }
    let box = Box()
    DispatchQueue.concurrentPerform(iterations: 40) { n in
      do {
        let url = try VisualCheckFolder.save(Data("racer \(n)".utf8), for: record, in: folder)
        box.lock.lock()
        box.urls.append(url)
        box.lock.unlock()
      } catch {
        box.lock.lock()
        box.failures += 1
        box.lock.unlock()
      }
    }
    #expect(box.failures == 0 && Set(box.urls).count == 40)
    let contents = try FileManager.default.contentsOfDirectory(atPath: folder.path)
    #expect(contents.count == 42, "\(contents.count)")
    let texts = try box.urls.map { try String(contentsOf: $0, encoding: .utf8) }
    #expect(Set(texts) == Set((0..<40).map { "racer \($0)" }))
  }

  /// No field of the schema holds free text: each string is a pattern, an enum, or a constant, so a serial number, host
  /// name, path, or real name has nowhere to go.
  @Test func theSchemaHasNoFieldOfFreeText() throws {
    func walk(_ node: JSONValue, _ path: String) {
      guard let object = node.objectValue else { return }
      if object["type"]?.stringValue == "string" {
        #expect(
          object["pattern"] != nil || object["enum"] != nil || object["const"] != nil, "\(path) is free text")
      }
      for (key, child) in object where key != "description" {
        if let array = child.arrayValue {
          for item in array { walk(item, path + "/" + key) }
        } else {
          walk(child, path + "/" + key)
        }
      }
    }
    walk(try JSONValue.parse(visualCheckSchemaText), "")
    var doc = try #require(try makeCheck(of: try syntheticProfile()).json.objectValue)
    #expect(
      Set(doc.keys).isSubset(of: [
        "schema", "profileId", "profileDigest", "display", "mode", "osBuild", "handle", "date", "style", "segments",
        "digest",
      ]))
    doc["host"] = .string("some-host")
    #expect(!validateVisualCheck(.object(doc)).ok)
  }
}

/// A record never changes a profile: its status, digest, and bytes are as they were after every use of the record.
@Suite struct VisualCheckLeavesProfilesAloneTests {
  @Test(arguments: ["seed", "corners", "open-corners", "hole"])
  func profileIsIdenticalAfterEveryUseOfARecord(kind: String) throws {
    let profile: Profile
    switch kind {
    case "seed": profile = try syntheticProfile(status: .measured, id: "synthetic-measured")
    case "corners": profile = try syntheticCornersProfile()
    case "open-corners": profile = try syntheticOpenCornersProfile()
    default: profile = try syntheticHoleProfile()
    }
    let status = profile.status
    let digest = profile.digest
    let bytes = try profile.fileBytes()

    // creating a check leaves the profile as it was
    let record = try makeCheck(of: profile, segments: [VisualCheckEntry(segment: .topEdge, result: .fits)])
    let encoded = try record.fileBytes()  // encoding
    let report = validateVisualCheck(bytes: encoded)  // validating
    #expect(report.ok)
    #expect(record.problems(against: profile) == [])  // attaching: the record names the profile and reads it
    let folder = VisualCheckFolder.fileName(for: record)
    #expect(folder.hasPrefix(profile.id))

    #expect(profile.status == status && profile.digest == digest)
    #expect(try profile.fileBytes() == bytes)
    #expect(try profile.computedDigest() == digest)
    #expect(try profile.sealed() == profile)
    // a record of every style and result leaves it alone too
    for result in VisualCheckResult.allCases {
      _ = try makeCheck(of: profile, segments: [VisualCheckEntry(segment: .topEdge, result: result)])
    }
    #expect(profile.status == status && profile.digest == digest)
    #expect(try profile.fileBytes() == bytes)
  }

  @Test func recordHoldsNoProfile() throws {
    let record = try makeCheck(of: try syntheticProfile())
    func holdsProfile(_ value: Any) -> Bool {
      if value is Profile { return true }
      return Mirror(reflecting: value).children.contains { holdsProfile($0.value) }
    }
    #expect(!holdsProfile(record))
  }

  /// No signature in the record's source returns a `Profile` or takes one `inout`; the one `Profile` parameter is the
  /// initialiser's and `problems(against:)`'s, by value.
  @Test func noApiOfTheRecordReturnsOrMutatesAProfile() throws {
    let folder = packageRoot.appendingPathComponent("Sources/NotchedCore/VisualCheck")
    let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".swift") }
    #expect(files.contains("VisualCheck.swift"))
    for name in files {
      let text = try String(contentsOf: folder.appendingPathComponent(name))
      for forbidden in ["-> Profile", "-> [Profile]", "inout Profile", "var profile", "let profile:", "Profile?"] {
        #expect(!text.contains(forbidden), "\(name) contains \(forbidden)")
      }
      let lines = text.split(separator: "\n").map(String.init)
      let parameters = lines.filter { $0.contains(" of profile: Profile") || $0.contains("against profile: Profile") }
      #expect(parameters.count == (name == "VisualCheck.swift" ? 2 : 0), "\(name): \(parameters)")
    }
  }

  /// `NotchFitCore` cannot be imported by `NotchedCore`, so the record keeps its own list of segment names: the
  /// two lists must name the same stretches in the same order.
  @Test func theRecordNamesTheSameSegmentsAsTheEdgeLine() {
    #expect(VisualCheckSegment.allCases.map(\.rawValue) == EdgeSegmentName.allCases.map(\.rawValue))
  }
}
