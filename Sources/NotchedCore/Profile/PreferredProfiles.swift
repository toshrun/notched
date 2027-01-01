// preferred.json: for a display with more than one published profile, the id of the one in use. It sits beside the
// profiles in Sources/NotchedProfiles/Profiles and is compiled into this module by scripts/embed-profiles.sh, so every
// caller that chooses a profile reads the same entries.
import Foundation

public enum PreferredProfiles {
  /// The file's name in a folder of profiles. A folder's profiles are its other `.json` files.
  public static let fileName = "preferred.json"

  /// The ids of `{"preferred": [ID, ...]}`, as written; nothing else is accepted.
  /// - Throws: `file` when the bytes are not that document, or an id is empty or given twice.
  public static func ids(bytes: [UInt8]) throws -> [String] {
    func refuse(_ why: String) -> NotchedError { NotchedError(.file, "\(fileName): \(why)") }
    let doc: JSONValue
    do { doc = try JSONValue.parse(bytes) } catch let e as JSONParseError { throw refuse(e.description) }
    guard let object = doc.objectValue, Set(object.keys) == ["preferred"], let list = object["preferred"]?.arrayValue
    else { throw refuse("expected {\"preferred\": [ids]}") }
    let ids = try list.map { v -> String in
      guard let id = v.stringValue, !id.isEmpty else { throw refuse("every entry is a profile id") }
      return id
    }
    guard Set(ids).count == ids.count else { throw refuse("an id is given twice") }
    return ids
  }

  /// The file holding `ids`, sorted and each given once, one a line, with a final newline.
  public static func fileBytes(_ ids: [String]) -> [UInt8] {
    let sorted = Set(ids).sorted()
    guard !sorted.isEmpty else { return Array("{\n  \"preferred\": []\n}\n".utf8) }
    let lines = sorted.map { id in
      "    " + String(decoding: (try? JSONValue.string(id).canonicalCompact()) ?? [], as: UTF8.self)
    }
    return Array(("{\n  \"preferred\": [\n" + lines.joined(separator: ",\n") + "\n  ]\n}\n").utf8)
  }

  /// The entries of the `preferred.json` in `folder`; none when it has no such file.
  /// - Throws: `file` when the file cannot be read or is not valid.
  public static func read(folder: String) throws -> Set<String> {
    let path = (folder as NSString).appendingPathComponent(fileName)
    guard FileManager.default.fileExists(atPath: path) else { return [] }
    guard let data = FileManager.default.contents(atPath: path) else {
      throw NotchedError(.file, "cannot read \(path)")
    }
    return Set(try ids(bytes: [UInt8](data)))
  }

  /// The bytes of the published `preferred.json`, compiled in. Empty when the compiled-in copy is not base64, which
  /// the tests rule out.
  private static let publishedBytes: [UInt8] = embeddedFileBytes(base64: embeddedPreferredBase64) ?? []

  /// The text of the published `preferred.json`, compiled in, without its final newline.
  public static let publishedText = String(
    decoding: publishedBytes.last == 0x0A ? publishedBytes.dropLast() : publishedBytes[...], as: UTF8.self)

  /// The published entries, which every choice of a profile reads by default. Empty when the compiled-in file is not
  /// valid, which the tests rule out.
  public static let published: Set<String> = Set((try? ids(bytes: publishedBytes)) ?? [])
}

/// Whether a file of a folder of profiles is a profile: a `.json` file other than `preferred.json`.
public func isProfileFileName(_ name: String) -> Bool {
  name.hasSuffix(".json") && name != PreferredProfiles.fileName
}
