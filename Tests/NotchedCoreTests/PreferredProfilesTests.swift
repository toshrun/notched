import Foundation
import NotchedCore
import Testing

/// The synthetic seed as `id`, at `status`, measured on `date`, for `model`. Not a measurement.
private func variant(
  _ id: String, _ status: ProfileStatus = .seed, date: String = "2026-11-03", model: String = "Test1,1"
) throws -> Profile {
  var p = try loadProfile(atPath: packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json").path)
  p.id = id
  p.status = status
  p.key.modelIdentifier = model
  p.measurements = p.measurements.map { m in
    var m = m
    m.date = date
    return m
  }
  return try p.sealed()
}

@Suite struct PreferredChoiceTests {
  /// The profile `preferred` names is chosen for its display, over a more trusted one and over a newer one.
  @Test func theNamedProfileWins() throws {
    let old = try variant("test-old", date: "2026-11-01")
    let newer = try variant("test-newer", date: "2026-12-01")
    let measured = try variant("test-measured", .measured, date: "2026-12-02")
    #expect(mostTrusted([old, newer, measured], preferred: [])?.id == "test-measured")
    #expect(mostTrusted([old, newer], preferred: [])?.id == "test-newer", "without an entry, the date decides seeds")
    #expect(mostTrusted([old, newer, measured], preferred: ["test-old"])?.id == "test-old")
    #expect(mostTrusted([newer, old], for: old.key, preferred: ["test-old"])?.id == "test-old")
    let order = byTrust([old, newer, measured], preferred: ["test-old"]).map(\.id)
    #expect(order == ["test-old", "test-measured", "test-newer"])
  }

  /// An entry ranks only its own display, and only when the profile it names is there.
  @Test func aNameDoesNotReachAnotherDisplay() throws {
    let named = try variant("test-named", model: "Test1,1")
    let other = try variant("test-other", .measured, model: "Test2,1")
    let otherSeed = try variant("test-other-seed", model: "Test2,1")
    let order = byTrust([named, otherSeed, other], preferred: ["test-named"]).map(\.id)
    #expect(order.prefix(2) == ["test-other", "test-named"])
    #expect(mostTrusted([named, other, otherSeed], for: other.key, preferred: ["test-named"])?.id == "test-other")
    // the profile named is not among those given: status decides
    let measured = try variant("test-measured", .measured)
    #expect(mostTrusted([measured], preferred: ["test-named"])?.id == "test-measured")
  }

  /// #198 still holds with entries: an own seed answers before a published seed in use, even one an entry names over
  /// a measured profile, and a published measured profile in use still wins over an own seed.
  @Test func anOwnSeedStillWinsOverAPreferredHandFit() throws {
    let handFit = try variant("test-published-seed", date: "2026-11-01")
    let measured = try variant("test-published-measured", .measured)
    let own = try variant("test-own-seed", date: "2026-10-01")
    let all = addingSeeds([own], to: [handFit, measured], preferred: ["test-published-seed"])
    #expect(all.map(\.id) == ["test-own-seed"])
    #expect(mostTrusted(all, preferred: ["test-published-seed"])?.id == "test-own-seed")
    // with no own seed, the entry keeps the hand fit in use
    let published = addingSeeds([], to: [handFit, measured], preferred: ["test-published-seed"])
    #expect(mostTrusted(published, preferred: ["test-published-seed"])?.id == "test-published-seed")
  }

  @Test func aPreferredMeasuredStillWinsOverAnOwnSeed() throws {
    let handFit = try variant("test-published-seed")
    let measured = try variant("test-published-measured", .measured, date: "2026-11-01")
    let own = try variant("test-own-seed", date: "2026-12-01")
    for preferred: Set<String> in [[], ["test-published-measured"]] {
      let all = addingSeeds([own], to: [handFit, measured], preferred: preferred)
      #expect(!all.contains { $0.id == "test-own-seed" }, "\(preferred)")
      #expect(mostTrusted(all, preferred: preferred)?.id == "test-published-measured")
    }
    // without entries, an own seed still replaces a published seed, as before
    #expect(addingSeeds([own], to: [handFit], preferred: []).map(\.id) == ["test-own-seed"])
  }
}

@Suite struct PreferredProfilesTests {
  @Test func oneIdPerLineRoundTrips() throws {
    let bytes = PreferredProfiles.fileBytes(["b", "a", "b"])
    #expect(String(decoding: bytes, as: UTF8.self) == "{\n  \"preferred\": [\n    \"a\",\n    \"b\"\n  ]\n}\n")
    #expect(try PreferredProfiles.ids(bytes: bytes) == ["a", "b"])
    #expect(String(decoding: PreferredProfiles.fileBytes([]), as: UTF8.self) == "{\n  \"preferred\": []\n}\n")
    #expect(try PreferredProfiles.ids(bytes: PreferredProfiles.fileBytes([])) == [])
  }

  @Test(arguments: [
    "", "[]", #"{"preferred": "a"}"#, #"{"preferred": [1]}"#, #"{"preferred": [""]}"#, #"{"preferred": ["a", "a"]}"#,
    #"{"preferred": [], "other": 1}"#,
  ])
  func aBrokenFileIsRefused(_ text: String) {
    #expect(throws: NotchedError.self) { try PreferredProfiles.ids(bytes: Array(text.utf8)) }
  }

  /// A folder of profiles reads `preferred.json` as entries, never as a profile, so a strict read does not fail on it.
  @Test func profileFoldersSkipPreferredJSON() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("preferred-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    #expect(try PreferredProfiles.read(folder: dir.path) == [])
    let p = try variant("test-one")
    try Data(try p.fileBytes()).write(to: dir.appendingPathComponent("test-one.json"))
    try Data(PreferredProfiles.fileBytes(["test-one"])).write(to: dir.appendingPathComponent("preferred.json"))
    #expect(try strictProfiles(in: dir.path).map(\.id) == ["test-one"])
    #expect(validProfiles(in: dir.path).map(\.id) == ["test-one"])
    #expect(try PreferredProfiles.read(folder: dir.path) == ["test-one"])
    #expect(!isProfileFileName("preferred.json") && isProfileFileName("test-one.json") && !isProfileFileName("a.txt"))
  }
}

@Suite struct JSONSequenceTests {
  @Test func aSequenceOfValues() throws {
    #expect(try JSONValue.parseSequence(Array(" {\"a\": 1}\n[2] \"x\" ".utf8)).count == 3)
    #expect(try JSONValue.parseSequence(Array(" \n".utf8)).isEmpty)
    #expect(try JSONValue.parseSequence(Array("{\"a\": 1}".utf8)) == [.object(["a": .integer(1)])])
    #expect(throws: JSONParseError.self) { try JSONValue.parseSequence(Array("{\"a\": 1} {".utf8)) }
  }
}
