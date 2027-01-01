import Foundation
import NotchedCore
import NotchedDesign
import NotchedTestSupport
import NotchedTools
import Testing

private let handFitPath = packageRoot.appendingPathComponent(
  "Sources/NotchedProfiles/Profiles/Mac17,2-3024x1964-hand-fit-2026-11-07.json"
).path
private let seedPath = packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json").path

private func bytes(_ path: String) throws -> [UInt8] { [UInt8](try Data(contentsOf: URL(fileURLWithPath: path))) }

/// The "Submit a profile" form's text as GitHub writes an issue from it, with `profile` in its Profile file section.
private func form(_ profile: String, digest: String) -> String {
  """
  ### Rung

  Hand fit

  ### Profile file

  ```json
  \(profile)
  ```

  ### Profile digest

  \(digest)

  ### Validation

  ```text
  profile.json: valid, status seed
  ```
  """
}

/// The refusal `receive` gives for `text`, which must be one sentence starting `refused:`.
private func refusal(_ text: [UInt8], published: [Profile] = []) throws -> String {
  do {
    _ = try Operations.receive(text: text, published: published, preferred: [])
  } catch let e as NotchedError {
    #expect(e.code == .profile)
    #expect(e.message.hasPrefix("refused: "), "\(e.message)")
    #expect(!e.message.contains(where: \.isNewline) && !e.message.contains(". "), "not one sentence: \(e.message)")
    return e.message
  }
  Issue.record("the text was not refused")
  return ""
}

@Suite struct ReceiveTests {
  @Test func tooLongIsRefused() throws {
    let text = [UInt8](repeating: 0x20, count: Operations.receiveLimit + 1)
    #expect(try refusal(text).contains("over the limit of 1048576 bytes"))
    // at the limit the text is read, and refused for what it holds
    #expect(try refusal([UInt8](repeating: 0x20, count: Operations.receiveLimit)).contains("holds no profile"))
  }

  @Test func brokenIsRefused() throws {
    #expect(try refusal(Array(#"{"schema": "0.3", "id": "#.utf8)).contains("the profile is not JSON"))
    #expect(try refusal([0x7b, 0xff, 0xfe, 0x7d]).contains("not UTF-8"))
    #expect(try refusal(Array("[1, 2]".utf8)).contains("JSON that is not a profile"))
    var p = try loadProfile(atPath: seedPath)
    p.contour.removeAll()
    #expect(try refusal(try p.json.canonicalPretty()).contains("not a valid profile: "))
  }

  @Test func anotherSchemaIsRefused() throws {
    let record = packageRoot.appendingPathComponent("vectors/reported-geometry-2/record-synthetic-outline.json").path
    let message = try refusal(try bytes(record))
    #expect(message.contains("a reported-geometry record (schema reported-geometry/2), not a profile"), "\(message)")
    #expect(try refusal(Array(#"{"schema": "profile/9"}"#.utf8)).contains("another kind of document"))
    let catalogue = packageRoot.appendingPathComponent("Sources/NotchedProfiles/Catalogue/models.json").path
    #expect(try refusal(try bytes(catalogue)).contains("a model catalogue (schema model-catalogue/1), not a profile"))
  }

  /// A refusal that names the stranger's own text is still one sentence on one line.
  @Test func aRefusalNamingTheTextIsOneSentence() throws {
    let message = try refusal(Array(#"{"schema": "first. Second sentence\nthird line"}"#.utf8))
    #expect(message.contains("(schema first; Second sentence third line)"), "\(message)")
  }

  /// A schema longer than 64 characters is named by its first 64 only.
  @Test func aLongSchemaIsCutAt64Characters() throws {
    let long = String(repeating: "0123456789", count: 10)
    let message = try refusal(Array(#"{"schema": "\#(long)"}"#.utf8))
    #expect(message.contains("(schema \(long.prefix(64))), not a profile"), "\(message)")
  }

  /// Every line break in the text, written as a JSON escape, becomes one space in the refusal, CR LF included.
  @Test(arguments: [#"\r"#, #"\r\n"#, #"\u2028"#, #"\u2029"#, #"\u0085"#, #"\u000b"#, #"\f"#])
  func aRefusalFoldsEveryLineBreak(_ lineBreak: String) throws {
    let message = try refusal(Array(#"{"schema": "a\#(lineBreak)b. c\#(lineBreak)d"}"#.utf8))
    #expect(message == "refused: the text holds another kind of document (schema a b; c d), not a profile")
  }

  /// A line separator written raw in the UTF-8 text, not escaped, is folded too.
  @Test func aRefusalFoldsARawLineSeparator() throws {
    let message = try refusal(Array("{\"schema\": \"a\u{2028}b. c\u{2028}d\"}".utf8))
    #expect(message == "refused: the text holds another kind of document (schema a b; c d), not a profile")
  }

  /// A path written with JSON escapes is a path once read, in any string of the profile.
  @Test(arguments: [#"\/Users\/someone\/x"#, #"\u002fhome\u002fsomeone"#, #"C:\\x"#])
  func anEscapedPathIsRefused(_ escaped: String) throws {
    let text = String(decoding: try bytes(seedPath), as: UTF8.self)
    let withPath = text.replacingOccurrences(of: #""contributor": "test""#, with: #""contributor": "\#(escaped)""#)
    #expect(withPath != text)
    #expect(
      try refusal(Array(withPath.utf8))
        == "refused: the profile names a file path, which a published profile never holds")
  }

  @Test(arguments: ["/Users/someone/seed.json", "/home/someone/x", "~/x", #"C:\\x"#, "/private/var/x", "/tmp/x"])
  func aPathIsRefused(_ path: String) throws {
    var p = try loadProfile(atPath: seedPath)
    p.measurements[0].contributor = path
    let message = try refusal(try p.sealed().fileBytes())
    #expect(message == "refused: the profile names a file path, which a published profile never holds")
    #expect(!message.contains(path))
  }

  @Test func aSecondProfileIsRefused() throws {
    let one = try bytes(seedPath)
    #expect(try refusal(one + one) == "refused: the text holds a second profile")
    let text = form(String(decoding: one + one, as: UTF8.self), digest: "x")
    #expect(try refusal(Array(text.utf8)) == "refused: the text holds a second profile")
  }

  @Test func aWrongDigestIsRefused() throws {
    let wrong = "sha256:" + String(repeating: "0", count: 64)
    let text = form(String(decoding: try bytes(seedPath), as: UTF8.self), digest: wrong)
    #expect(try refusal(Array(text.utf8)).contains("the form's digest is not the profile's"))
  }

  @Test func aPublishedIdIsRefused() throws {
    let p = try loadProfile(atPath: seedPath)
    #expect(try refusal(try bytes(seedPath), published: [p]).contains("already published"))
  }

  /// The form's Profile file section is the profile, fences dropped, and the digest it gives is checked.
  @Test func aFormIsRead() throws {
    let p = try loadProfile(atPath: seedPath)
    let text = form(String(decoding: try bytes(seedPath), as: UTF8.self), digest: p.digest)
    let r = try Operations.receive(text: Array(text.utf8), published: [], preferred: [])
    #expect(r.profile == p && r.inUse == nil && r.comparison == nil && r.entry == nil)
  }

  /// A later hand fit that disagrees with the published one is written beside it with an entry that keeps the
  /// published one in use, so the profile chosen for the display does not change.
  @Test func aDisagreeingHandFitKeepsThePublishedOneInUse() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("receive-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let a = try loadProfile(atPath: handFitPath)
    try Data(try a.fileBytes()).write(to: dir.appendingPathComponent(a.id + ".json"))
    let b = try movedOutward(a, by: 3, id: "Mac17,2-3024x1964-hand-fit-2026-12-01", date: "2026-12-01") {
      $0.kind == .corner && $0.side == .left
    }
    #expect(try validateProfile(bytes: b.fileBytes()).ok, "the moved hand fit is a valid profile")
    let published = try strictProfiles(in: dir.path)
    let r = try Operations.receive(
      text: try b.fileBytes(), published: published, preferred: try PreferredProfiles.read(folder: dir.path))
    #expect(r.inUse?.id == a.id && r.entry == a.id)
    let c = try #require(r.comparison)
    #expect(!c.agrees && c.location == "left lower corner")
    let written = try Operations.writeReceived(r, into: dir.path)
    #expect(written.wrotePreferred && written.file == dir.appendingPathComponent(b.id + ".json").path)
    let after = try strictProfiles(in: dir.path)
    let preferred = try PreferredProfiles.read(folder: dir.path)
    #expect(Set(after.map(\.id)) == [a.id, b.id] && preferred == [a.id])
    #expect(mostTrusted(after, for: a.key, preferred: preferred)?.id == a.id)
    // without the entry, the later one would take over
    #expect(mostTrusted(after, for: a.key, preferred: [])?.id == b.id)
    #expect(try preferredProblems(published: after, preferred: preferred).isEmpty)
    #expect(try !preferredProblems(published: after, preferred: []).isEmpty)
    // the JSON says what was written and what is next
    let doc = Operations.receiveJSON(r, file: written.file, wrotePreferred: written.wrotePreferred)
    #expect(doc["preferred"]?["entry"] == .string(a.id) && doc["preferred"]?["written"] == .bool(true))
    #expect(doc["comparison"]?["where"] == .string("left lower corner"))
    // a second receive of the same profile is refused: it is published now
    #expect(try refusal(try b.fileBytes(), published: after).contains("already published"))
  }

  /// A hand fit that agrees, of equal status, still needs the entry: the date no longer decides.
  @Test func anAgreeingHandFitOfEqualStatusStillGetsTheEntry() throws {
    let a = try loadProfile(atPath: handFitPath)
    let b = try movedOutward(a, by: 0.5, id: "Mac17,2-3024x1964-hand-fit-2026-12-02", date: "2026-12-02") {
      $0.kind == .corner
    }
    let r = try Operations.receive(text: try b.fileBytes(), published: [a], preferred: [])
    #expect(r.comparison?.agrees == true && r.entry == a.id)
    let entered = try Operations.receive(text: try b.fileBytes(), published: [a], preferred: [a.id])
    #expect(entered.entry == nil)
  }
}
