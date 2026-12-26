import Foundation
import NotchFitCore
import NotchedCore
import NotchedTools
import Testing

/// The synthetic seed under another id and date (and status), sealed again. For tests only.
private func variant(id: String, date: String, status: ProfileStatus = .seed) throws -> Profile {
  var p = try loadProfile(atPath: seedVector)
  p.id = id
  p.status = status
  if status.isAuthoritative {
    p.error = ProfileError(contourMax95Straight: 0.1, contourMax95Corner: 0.3)
    p.evidenceDigest = SHA256.hash(Array("evidence".utf8)).prefixed
  }
  p.measurements = [Measurement(method: .edgeIntegration, version: "0.0.0", date: date, contributor: "test")]
  return try p.sealed()
}

private func scratch() throws -> URL {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent("seed-source-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  return dir
}

private func write(_ p: Profile, as name: String, in dir: URL) throws {
  try Data(try p.fileBytes()).write(to: dir.appendingPathComponent(name))
}

@Suite struct SeedSourceTests {
  @Test func aSeedInTheFolderIsListedLabelledSeedAndNotAuthoritative() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    try write(try variant(id: "saved-seed", date: "2026-12-01"), as: "Test1,1-3024x1964.json", in: dir)
    let found = Operations.profiles(in: [], published: [], seeds: .folder(dir.path))
    #expect(found.map(\.id) == ["saved-seed"])
    #expect(found.allSatisfy { $0.status == .seed && !$0.status.isAuthoritative })
    #expect(Operations.profiles(in: [], published: [], seeds: .off).isEmpty, "--no-seeds leaves the folder out")
    #expect(Operations.profiles(in: [], published: []).isEmpty, "the library default reads no folder")
    #expect(
      try Operations.resolveProfile("saved-seed", directories: [], published: [], seeds: .folder(dir.path)).id
        == "saved-seed")
    #expect(throws: NotchedError.self) {
      try Operations.resolveProfile("saved-seed", directories: [], published: [], seeds: .off)
    }
  }

  @Test func anIDFindsASeedAPublishedProfileOutranksForItsDisplay() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    try write(try variant(id: "saved-seed", date: "2026-12-01"), as: "Test1,1-3024x1964.json", in: dir)
    let published = try variant(id: "published-seed", date: "2026-01-01")
    // the display's profiles leave the saved seed out; its id still finds it
    #expect(
      Operations.profiles(in: [], published: [published], seeds: .folder(dir.path)).map(\.id) == ["published-seed"])
    #expect(
      try Operations.resolveProfile("saved-seed", directories: [], published: [published], seeds: .folder(dir.path)).id
        == "saved-seed")
  }

  @Test func aMissingFolderIsNotAnError() {
    let missing = FileManager.default.temporaryDirectory.appendingPathComponent("no-such-\(UUID().uuidString)")
    var said: [String] = []
    #expect(SeedSource.folder(missing.path).load(report: { said.append($0) }).isEmpty)
    #expect(said.isEmpty)
    #expect(SeedsFolder.read(missing) == SeedsFolder.Read())
  }

  @Test func anUnreadableFolderIsNotAnError() throws {
    let dir = try scratch()
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
      try? FileManager.default.removeItem(at: dir)
    }
    try write(try variant(id: "hidden", date: "2026-12-01"), as: "a.json", in: dir)
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: dir.path)
    // a process that may read anyway (root) sees the file; one that may not sees nothing, and no error either way
    #expect(SeedsFolder.read(dir).skipped.isEmpty)
  }

  @Test func anInvalidSeedIsSkippedAndNamedAndTheRestAreRead() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    try write(try variant(id: "good", date: "2026-12-01"), as: "b-good.json", in: dir)
    try Data("{ not json".utf8).write(to: dir.appendingPathComponent("a-broken.json"))
    try write(try variant(id: "claims-measured", date: "2026-12-02", status: .measured), as: "c-measured.json", in: dir)
    // a replaced seed and a text file are not seeds and are not named
    try write(try variant(id: "old", date: "2026-11-01"), as: "b-good.previous.json", in: dir)
    try Data("notes".utf8).write(to: dir.appendingPathComponent("notes.txt"))
    var said: [String] = []
    let seeds = SeedSource.folder(dir.path).load(report: { said.append($0) })
    #expect(seeds.map(\.id) == ["good"])
    #expect(said.count == 2, "\(said)")
    #expect(said[0].hasPrefix("seed skipped: a-broken.json: "), "\(said)")
    #expect(said[1] == "seed skipped: c-measured.json: status measured, not seed", "\(said)")
  }

  @Test func aSeedBesideItsCompanionFilesIsReadInSilence() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let hole = try loadProfile(
      atPath: packageRoot.appendingPathComponent("vectors/schema-0.5/profile-synthetic-hole-punch.json").path)
    try write(try variant(id: "good", date: "2026-12-01"), as: "Mac17,2-3024x1964.json", in: dir)
    try write(try variant(id: "old", date: "2026-11-01"), as: "Mac17,2-3024x1964.previous.json", in: dir)
    try write(hole, as: "Mac17,2-3024x1964.hole.json", in: dir)
    try Data(#"{"answers":[]}"#.utf8).write(to: dir.appendingPathComponent("Mac17,2-3024x1964.probe.json"))
    var said: [String] = []
    let seeds = SeedSource.folder(dir.path).load(report: { said.append($0) })
    #expect(seeds.map(\.id) == ["good"])
    #expect(said.isEmpty, "\(said)")
    #expect(SeedsFolder.read(dir).skipped.isEmpty)
  }

  @Test func aBrokenSeedBesideItsProbeRecordIsStillNamedOnce() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    try Data("{ not json".utf8).write(to: dir.appendingPathComponent("Mac17,2-3024x1964.json"))
    try Data(#"{"answers":[]}"#.utf8).write(to: dir.appendingPathComponent("Mac17,2-3024x1964.probe.json"))
    let read = SeedsFolder.read(dir)
    #expect(read.seeds.isEmpty)
    #expect(read.skipped.count == 1, "\(read.skipped)")
    #expect(read.skipped.first?.hasPrefix("Mac17,2-3024x1964.json: ") == true, "\(read.skipped)")
  }

  @Test func aFileNamedOnlyProbeIsNotAProbeRecord() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    try Data(#"{"answers":[]}"#.utf8).write(to: dir.appendingPathComponent("probe.json"))
    try Data(#"{"answers":[]}"#.utf8).write(to: dir.appendingPathComponent(".probe.json"))
    let read = SeedsFolder.read(dir)
    #expect(read.skipped.count == 2, "\(read.skipped)")
    #expect(read.skipped.contains { $0.hasPrefix("probe.json: ") }, "\(read.skipped)")
  }

  @Test func aHoleFitIsNotTheDisplaysSeed() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let hole = try loadProfile(
      atPath: packageRoot.appendingPathComponent("vectors/schema-0.5/profile-synthetic-hole-punch.json").path)
    try write(hole, as: "Test1,1-3024x1964.hole.json", in: dir)
    #expect(SeedsFolder.read(dir) == SeedsFolder.Read())
  }

  @Test func aPublishedProfileWinsOverASeedOfAnyDate() throws {
    let published = try variant(id: "published-seed", date: "2026-01-01")
    let newer = try variant(id: "saved-seed", date: "2026-12-01")
    let all = addingSeeds([newer], to: [published])
    #expect(all.map(\.id) == ["published-seed"], "a seed no published profile outranks is the only one added")
    #expect(mostTrusted(all, for: published.key)?.id == "published-seed")
    let measured = try variant(id: "published-measured", date: "2026-01-01", status: .measured)
    #expect(addingSeeds([newer], to: [measured]).map(\.id) == ["published-measured"])
    #expect(mostTrusted(addingSeeds([newer], to: [measured]), for: measured.key)?.id == "published-measured")
  }

  @Test func aSeedStillAnswersWhereNothingPublishedOutranksIt() throws {
    let reported = try variant(id: "published-reported", date: "2026-01-01", status: .reported)
    let seed = try variant(id: "saved-seed", date: "2026-12-01")
    #expect(mostTrusted(addingSeeds([seed], to: [reported]), for: seed.key)?.id == "saved-seed")
    #expect(addingSeeds([seed], to: []).map(\.id) == ["saved-seed"])
  }

  @Test func theSourceIsChosenByTheTwoOptions() throws {
    #expect(try SeedSource.choose(folder: nil, disabled: true) == .off)
    #expect(try SeedSource.choose(folder: "/tmp/x", disabled: false) == .folder("/tmp/x"))
    #expect(try SeedSource.choose(folder: nil, disabled: false, fallback: .folder("/tmp/d")) == .folder("/tmp/d"))
    #expect(throws: NotchedError.self) { try SeedSource.choose(folder: "/tmp/x", disabled: true) }
  }

  @Test func oneDefaultServesEveryReader() {
    #expect(SeedsFolder.answersByDefault, "a seed may answer unless a caller says otherwise")
    let support = FileManager.default.temporaryDirectory.appendingPathComponent("support-\(UUID().uuidString)")
    #expect(SeedSource.standard(applicationSupport: support) == .folder(support.path + "/Notched/seeds"))
  }

  @Test func theMCPServerReadsSeedsOnEveryCall() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let initialize = #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#
    var s = MCPServer(profileDirectories: [], publishedProfiles: [], seeds: .folder(dir.path))
    _ = try call(&s, initialize)
    #expect(try tool(&s, "get_profile", #"{"profile":"saved-seed"}"#)["result"]?["isError"] == .bool(true))
    // saved after the server started
    try write(try variant(id: "saved-seed", date: "2026-12-01"), as: "Test1,1-3024x1964.json", in: dir)
    let r = try tool(&s, "get_profile", #"{"profile":"saved-seed"}"#)
    #expect(r["result"]?["structuredContent"]?["status"]?.stringValue == "seed", "\(r)")
    #expect(r["result"]?["structuredContent"]?["authoritative"] == .bool(false), "\(r)")
    var off = MCPServer(profileDirectories: [], publishedProfiles: [], seeds: .off)
    _ = try call(&off, initialize)
    #expect(try tool(&off, "get_profile", #"{"profile":"saved-seed"}"#)["result"]?["isError"] == .bool(true))
  }

  /// What `notched doctor` prints for a saved seed is what NotchFit's saved message says it prints.
  @Test func notchFitSavedMessageSaysWhatDoctorPrints() throws {
    let key = try loadProfile(atPath: seedVector).key
    let seed = try variant(id: "saved-seed", date: "2026-12-01")
    let record = try ReportedGeometry(
      ReportedInputs(
        key: key, osVersion: "0.0", osBuild: "0A0", framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
        pointHeight: 982, backingScale: 2, refreshRate: 60, screenFrame: Rect(x: 0, y: 0, width: 1512, height: 982),
        visibleFrame: Rect(x: 0, y: 0, width: 1512, height: 950),
        safeAreaInsets: ReportedGeometry.Insets(top: 32, left: 0, bottom: 0, right: 0),
        auxiliaryTopLeftArea: Rect(x: 0, y: 950, width: 664, height: 32),
        auxiliaryTopRightArea: Rect(x: 848, y: 950, width: 664, height: 32)), libraryVersion: "0.5.0")
    let report = Operations.doctor(record: record, profiles: [seed])
    #expect(report.exitStatus == 0)
    #expect(report.text.contains("Profile: \(SavedSeedNote.doctorProfile(id: "saved-seed"))"), "\(report.text)")
    #expect(report.text.contains("Next: \(SavedSeedNote.doctorNext)"), "\(report.text)")
    #expect(SavedSeedNote.text.contains(SavedSeedNote.doctorStatus))
    #expect(!SavedSeedNote.text.contains("<") && !SavedSeedNote.text.contains("`"))
    #expect(SavedSeedNote.text.contains(SavedSeedNote.doctorNext))
  }
}
