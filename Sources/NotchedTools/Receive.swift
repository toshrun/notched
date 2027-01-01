// notched receive: a submitted "Submit a profile" form's text, from a stranger, turned into a profile to review. The
// text is read, never run: no path, command, or file name is taken from it. The profile is validated and compared with
// the published profile in use for its display, and a profile that would take over quietly is held back by an entry in
// preferred.json that keeps the published one.
import Foundation
import NotchedCore
import NotchedDesign
import NotchedProfiles

/// What `receive` found in a form's text.
public struct ReceivedProfile: Equatable, Sendable {
  /// The submitted profile, valid and at `seed` or better.
  public let profile: Profile
  /// The published profile in use for its display; nil when none is published.
  public let inUse: Profile?
  /// The submitted profile measured against the one in use; nil when none is published.
  public let comparison: ProfileComparison?
  /// The id `preferred.json` must name so that the profile in use stays in use; nil when no entry is needed or one
  /// is already there.
  public let entry: String?
}

extension Operations {
  /// The most bytes `receive` reads: about five times the published hand fit.
  public static let receiveLimit = 1_048_576

  /// The markers of a file path, any of which refuses a profile: a home or volume folder, a temporary folder, or a
  /// Windows drive.
  static let pathMarkers = ["/Users/", "/home/", "~/", "/Volumes/", "/private/", "/tmp/", ":\\"]

  /// The profile in a submitted form's `text`, checked and compared with the `published` profile in use for its
  /// display, chosen with the `preferred` entries. The profile is the form's `### Profile file` section, with any code
  /// fence lines dropped, or the whole text when it has no `### ` heading; a `### Profile digest` section, when
  /// present, must give the profile's digest.
  /// - Throws: `profile`, one sentence starting `refused:`, when the text is over `receiveLimit` bytes, is not UTF-8,
  ///   names a path, is not JSON, holds a second value, holds another kind of document, is not a valid profile, is
  ///   below `seed`, gives another digest, or holds a profile already published.
  public static func receive(text: [UInt8], published: [Profile], preferred: Set<String>) throws -> ReceivedProfile {
    func refuse(_ why: String) -> NotchedError {
      // every line break, CR LF and the Unicode separators included, becomes one space
      let line = String(why.map { $0.isNewline ? " " : $0 })
      let sentence = line.replacingOccurrences(of: ". ", with: "; ")
      return NotchedError(.profile, "refused: \(sentence)")
    }
    guard text.count <= receiveLimit else {
      throw refuse("the text is over the limit of \(receiveLimit) bytes")
    }
    guard let string = String(bytes: text, encoding: .utf8) else { throw refuse("the text is not UTF-8") }
    let (body, digest) = formSections(string)
    let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, trimmed != "_No response_" else { throw refuse("the text holds no profile") }
    if pathMarkers.contains(where: { body.contains($0) }) {
      throw refuse("the profile names a file path, which a published profile never holds")
    }
    let values: [JSONValue]
    do {
      values = try JSONValue.parseSequence(Array(body.utf8))
    } catch let e as JSONParseError {
      throw refuse("the profile is not JSON (\(e.description))")
    }
    guard values.count <= 1 else { throw refuse("the text holds a second profile") }
    guard let document = values.first else { throw refuse("the text holds no profile") }
    // a path written with JSON escapes (`\/Users\/`) reads as one only once parsed
    if strings(in: document).contains(where: { s in pathMarkers.contains { s.contains($0) } }) {
      throw refuse("the profile names a file path, which a published profile never holds")
    }
    guard let object = document.objectValue else { throw refuse("the text holds JSON that is not a profile") }
    if let schema = object["schema"]?.stringValue, !Profile.supportedSchemaVersions.contains(schema) {
      // the schema is the stranger's own text: at most 64 characters of it are named
      throw refuse("the text holds \(documentKind(schema: schema)) (schema \(schema.prefix(64))), not a profile")
    }
    let report: ProfileReport
    do {
      report = try validateProfile(document)
    } catch let e as NotchedError {
      throw refuse("not a valid profile: \(e.message)")
    }
    guard report.ok, let profile = report.profile else {
      throw refuse("not a valid profile: \(report.problems.first ?? "unknown problem")")
    }
    guard profile.status >= .seed else {
      throw refuse("the profile's status is \(profile.status.rawValue), below seed")
    }
    if let digest, digest != profile.digest {
      throw refuse("the form's digest is not the profile's, \(profile.digest)")
    }
    guard isProfileFileName(profile.id + ".json") else {
      throw refuse("the id \(profile.id) is a reserved file name")
    }
    guard !published.contains(where: { $0.id == profile.id }) else {
      throw refuse("a profile with the id \(profile.id) is already published")
    }
    let inUse = mostTrusted(published, for: profile.key, preferred: preferred)
    let comparison = try inUse.map { try compareProfiles($0, profile) }
    let hasEntry = published.contains { $0.key == profile.key && preferred.contains($0.id) }
    let entry = try inUse.flatMap { used in try !hasEntry && needsPreferredEntry(used, profile) ? used.id : nil }
    return ReceivedProfile(profile: profile, inUse: inUse, comparison: comparison, entry: entry)
  }

  /// The profile section of a form's text, fence lines dropped, and the digest the form gives; the whole text and no
  /// digest when it has no `### ` heading.
  static func formSections(_ text: String) -> (profile: String, digest: String?) {
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map {
      $0.hasSuffix("\r") ? $0.dropLast() : $0
    }
    guard lines.contains(where: { $0.hasPrefix("### ") }) else { return (text, nil) }
    func section(_ title: String) -> [Substring] {
      guard let start = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "### \(title)" }) else {
        return []
      }
      return Array(lines[(start + 1)...].prefix { !$0.hasPrefix("### ") })
    }
    let profile = section("Profile file").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }
    // a field left empty reads `_No response_`
    let digest = section("Profile digest").map { $0.trimmingCharacters(in: .whitespaces) }.first {
      !$0.isEmpty && $0 != "_No response_"
    }
    return (profile.joined(separator: "\n"), digest)
  }

  /// What a document of another schema is, in words. The catalogue is named by its schema's prefix: the catalogue's
  /// types stay out of every tool but `models` and `validate`, which a test of the catalogue holds.
  static func documentKind(schema: String) -> String {
    if ReportedGeometry.schemaNames.contains(schema) { return "a reported-geometry record" }
    if schema == VisualCheck.schemaName { return "a visual check" }
    if schema.hasPrefix("model-catalogue/") { return "a model catalogue" }
    return "another kind of document"
  }

  /// Every string of `value`, keys included, at any depth.
  static func strings(in value: JSONValue) -> [String] {
    if let s = value.stringValue { return [s] }
    if let a = value.arrayValue { return a.flatMap(strings(in:)) }
    if let o = value.objectValue { return o.flatMap { [$0.key] + strings(in: $0.value) } }
    return []
  }

  /// Writes the received profile into `folder` as `<id>.json`, and, when an entry is needed, adds it to the folder's
  /// `preferred.json`. Returns the file written, and whether `preferred.json` was.
  /// - Throws: `file` when a file of that name is already there, or a file cannot be written or read.
  public static func writeReceived(_ received: ReceivedProfile, into folder: String) throws -> (
    file: String, wrotePreferred: Bool
  ) {
    let name = received.profile.id + ".json"
    // the name comes from a validated id, which has no slash and no leading dot; checked again before writing
    guard !name.contains("/"), URL(fileURLWithPath: name).lastPathComponent == name, isProfileFileName(name) else {
      throw NotchedError(.file, "the profile's id \(received.profile.id) is not a file name")
    }
    let path = (folder as NSString).appendingPathComponent(name)
    guard !FileManager.default.fileExists(atPath: path) else { throw NotchedError(.file, "\(path) already exists") }
    var wrotePreferred = false
    if let entry = received.entry {
      let entries = try PreferredProfiles.read(folder: folder)
      let preferredPath = (folder as NSString).appendingPathComponent(PreferredProfiles.fileName)
      try writeBytes(PreferredProfiles.fileBytes(Array(entries) + [entry]), to: preferredPath)
      wrotePreferred = true
    }
    try writeBytes(try received.profile.fileBytes(), to: path)
    return (path, wrotePreferred)
  }

  private static func writeBytes(_ bytes: [UInt8], to path: String) throws {
    do {
      try Data(bytes).write(to: URL(fileURLWithPath: path), options: .atomic)
    } catch {
      throw NotchedError(.file, "cannot write \(path)")
    }
  }

  /// What to do with the received profile, in one sentence.
  static func receiveNext(_ r: ReceivedProfile) -> String {
    guard let inUse = r.inUse, let c = r.comparison else {
      return "review it as docs/reviewing-profiles.md says: it is the first profile of its display"
    }
    if r.entry != nil {
      return
        "review it as docs/reviewing-profiles.md says: preferred.json keeps \(inUse.id) in use until the owner names \(r.profile.id) there"
    }
    if c.agrees {
      return "review it as docs/reviewing-profiles.md says: it agrees with \(inUse.id), the profile in use"
    }
    return "review it as docs/reviewing-profiles.md says: preferred.json already names the profile in use"
  }

  /// `notched receive --json`: the profile, the one in use, the comparison, the entry, the file written, and the next
  /// step.
  public static func receiveJSON(_ r: ReceivedProfile, file: String?, wrotePreferred: Bool) -> JSONValue {
    func ref(_ p: Profile) -> JSONValue {
      .object([
        "profile": .string(p.id), "digest": .string(p.digest), "status": .string(p.status.rawValue),
        "authoritative": .bool(p.status.isAuthoritative),
      ])
    }
    return .object([
      "ok": .bool(true), "profile": ref(r.profile), "inUse": r.inUse.map(ref) ?? .null,
      "comparison": r.comparison?.json ?? .null,
      "preferred": .object(["entry": r.entry.map(JSONValue.string) ?? .null, "written": .bool(wrotePreferred)]),
      "file": file.map(JSONValue.string) ?? .null, "next": .string(receiveNext(r)),
    ])
  }

  /// `notched receive`: the same, as text.
  public static func receiveText(_ r: ReceivedProfile, file: String?, wrotePreferred: Bool) -> String {
    var lines = ["received \(r.profile.id) (\(r.profile.status.rawValue)), digest \(r.profile.digest)"]
    if let c = r.comparison {
      lines += ["compared with the profile in use:"] + c.text.split(separator: "\n").map { "  \($0)" }
    } else {
      lines.append("no profile of its display is published")
    }
    if let entry = r.entry {
      lines.append(
        wrotePreferred
          ? "preferred.json: wrote \(entry), which stays in use" : "preferred.json needs \(entry), to keep it in use")
    }
    if let file { lines.append("wrote \(file)") }
    lines.append("next: \(receiveNext(r))")
    return lines.joined(separator: "\n")
  }
}
