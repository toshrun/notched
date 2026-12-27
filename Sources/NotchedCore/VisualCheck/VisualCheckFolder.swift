// Where visual-check records live: `Application Support/Notched/checks`, beside the seeds folder.
import Foundation

public enum VisualCheckFolder {
  /// The checks folder under `applicationSupport`: `Notched/checks`.
  public static func url(applicationSupport: URL) -> URL {
    applicationSupport.appendingPathComponent("Notched", isDirectory: true)
      .appendingPathComponent("checks", isDirectory: true)
  }

  /// The name of a record's file: `<profile-id>.<date>.<handle>.check.json`. Every part of it is a field the schema
  /// restricts to letters, digits, and a few separators, so the name holds no path.
  /// A later record of the same name takes a number before `.check.json`: `copy` 2 is `<...>.<handle>.2.check.json`.
  public static func fileName(for record: VisualCheck, copy: Int = 1) -> String {
    let number = copy > 1 ? ".\(copy)" : ""
    return "\(record.profileID).\(record.date).\(record.handle)\(number).check.json"
  }

  /// The file a record is saved to in `folder`: its own name, or with the first number (`.2`, `.3`, ...) that names no
  /// file there. The name is a suggestion only: a file can appear before it is written, so a save goes through
  /// `save(_:for:in:)`, which never writes over a file.
  public static func freeURL(for record: VisualCheck, in folder: URL) -> URL {
    var copy = 1
    while true {
      let url = folder.appendingPathComponent(fileName(for: record, copy: copy))
      if !FileManager.default.fileExists(atPath: url.path) { return url }
      copy += 1
    }
  }

  /// Writes `bytes` to a new file for `record` in `folder`, under its own name or the first numbered name no file has,
  /// and returns the file. The write creates the file only when none exists, so a record is never written over an
  /// earlier one, however many saves run at once; a name taken between the check and the write is skipped.
  /// - Throws: the write's error when the folder cannot be written; a name that exists is never an error.
  @discardableResult
  public static func save(_ bytes: Data, for record: VisualCheck, in folder: URL) throws -> URL {
    var copy = 1
    while true {
      let url = folder.appendingPathComponent(fileName(for: record, copy: copy))
      do {
        try bytes.write(to: url, options: .withoutOverwriting)
        return url
      } catch {
        // The error code for an existing file differs between Foundation on macOS and on Linux, so the file's presence
        // decides: a name that exists is skipped, any other failure is the caller's.
        guard FileManager.default.fileExists(atPath: url.path) else { throw error }
        copy += 1
      }
    }
  }
}
