// Where seeds live: `Application Support/Notched/seeds`, shared by Notched Measure, NotchFit, and `Notch.builtIn`.
// Releases up to 0.4 used `Application Support/Notched Measure/seeds`; `migrate` moves it once.
import Foundation

public enum SeedsFolder {
  /// The seeds folder under `applicationSupport`: `Notched/seeds`.
  public static func url(applicationSupport: URL) -> URL {
    applicationSupport.appendingPathComponent("Notched", isDirectory: true)
      .appendingPathComponent("seeds", isDirectory: true)
  }

  /// The folder releases up to 0.4 used: `Notched Measure/seeds`.
  public static func legacyURL(applicationSupport: URL) -> URL {
    applicationSupport.appendingPathComponent("Notched Measure", isDirectory: true)
      .appendingPathComponent("seeds", isDirectory: true)
  }

  /// Moves the legacy folder to the new place when only the legacy one exists, so seeds follow the rename once. A new
  /// folder that already exists is never overwritten, and the legacy one is then left where it is. Returns whether a
  /// move happened.
  @discardableResult
  public static func migrate(applicationSupport: URL) throws -> Bool {
    let fm = FileManager.default
    let old = legacyURL(applicationSupport: applicationSupport)
    let new = url(applicationSupport: applicationSupport)
    guard fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) else { return false }
    try fm.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
    try fm.moveItem(at: old, to: new)
    return true
  }
}

extension SeedsFolder {
  /// Whether a seed may answer where a caller does not say: `ScreenShape`, `Notch`, the command line, and the MCP
  /// server share this one default (stated in `docs/agents.md`). A seed that answers keeps its `seed` status and is
  /// never authoritative; a published profile at `seed` or better wins over it.
  public static let answersByDefault = true

  /// What reading a seeds folder found.
  public struct Read: Equatable, Sendable {
    /// The current notch seeds, in file name order.
    public var seeds: [Profile]
    /// Files that were skipped as not valid seeds, as `NAME: why`, in file name order.
    public var skipped: [String]
    public init(seeds: [Profile] = [], skipped: [String] = []) {
      self.seeds = seeds
      self.skipped = skipped
    }
  }

  /// The current notch seeds in `folder`, and the files skipped. A missing or unreadable folder gives nothing and is
  /// not an error. `<model>-<width>x<height>.previous.json` copies are left out silently, since they are the seed a
  /// newer one replaced, and so is a valid profile whose cut-out is not a notch, such as a `.hole.json` hole fit,
  /// which is never the display's outline. A `.json` file that is not valid, or is valid with a status other than
  /// `seed`, is skipped and named.
  public static func read(_ folder: URL) -> Read {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    var result = Read()
    for name in names.sorted() where name.hasSuffix(".json") && !name.hasSuffix(".previous.json") {
      do {
        let profile = try loadProfile(atPath: folder.appendingPathComponent(name).path)
        if profile.status != .seed {
          result.skipped.append("\(name): status \(profile.status.rawValue), not seed")
        } else if profile.resolvedCutout.kind == .notch {
          result.seeds.append(profile)
        }
      } catch {
        result.skipped.append("\(name): \(firstLine(of: error))")
      }
    }
    return result
  }

  private static func firstLine(of error: Error) -> String {
    let text = (error as? NotchedError)?.message ?? "\(error)"
    return text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
  }
}

/// `published` followed by the `seeds` that no published profile outranks: a seed for a display is dropped when a
/// published profile for the same display is at `seed` or better, so a published profile wins over a seed whatever
/// their dates. Seeds of one display keep their order.
public func addingSeeds(_ seeds: [Profile], to published: [Profile]) -> [Profile] {
  published
    + seeds.filter { seed in
      !published.contains { $0.key == seed.key && $0.status >= seed.status }
    }
}
