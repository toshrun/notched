// Where the command line and the MCP server look for seeds: the folder NotchFit and Notched Measure save to, another
// folder, or nowhere. One type serves `--seeds DIR`, `--no-seeds`, and the shared default.
import Foundation
import NotchedCore

/// Whether and where seeds are read. A seed keeps its `seed` status wherever it is found, and a seed wins over a published
/// `seed`, and a published profile at `measured` or better wins over it (`addingSeeds(_:to:)`).
public enum SeedSource: Equatable, Sendable {
  /// No seed is read.
  case off
  /// The seeds in this folder.
  case folder(String)

  /// `~/Library/Application Support/Notched/seeds`, where NotchFit and Notched Measure save. Reading it first moves a
  /// `Notched Measure/seeds` folder of 0.4 or earlier there, once.
  public static var standard: SeedSource {
    standard(applicationSupport: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
  }

  /// The seeds folder under `applicationSupport`, after the same one-time move of a legacy folder.
  public static func standard(applicationSupport support: URL) -> SeedSource {
    _ = try? SeedsFolder.migrate(applicationSupport: support)
    return .folder(SeedsFolder.url(applicationSupport: support).path)
  }

  /// What the command line and the MCP server use when no option says otherwise: `SeedsFolder.answersByDefault`, the
  /// same default `ScreenShape` and `Notch` use.
  public static var `default`: SeedSource { SeedsFolder.answersByDefault ? standard : .off }

  /// The source `--seeds DIR` and `--no-seeds` name, or `fallback` for neither. Both together are a usage error.
  public static func choose(folder: String?, disabled: Bool, fallback: @autoclosure () -> SeedSource = .default) throws
    -> SeedSource
  {
    switch (folder, disabled) {
    case (nil, false): return fallback()
    case (nil, true): return .off
    case (let folder?, false): return .folder(folder)
    case (.some, true): throw NotchedError(.usage, "--seeds and --no-seeds cannot be given together")
    }
  }

  /// The current seeds, and every skipped file named as `seed skipped: NAME: why` through `report`, which defaults to
  /// standard error. A missing or unreadable folder gives no seeds and no message.
  public func load(report: (String) -> Void = SeedSource.warn) -> [Profile] {
    guard case .folder(let path) = self else { return [] }
    let read = SeedsFolder.read(URL(fileURLWithPath: path, isDirectory: true))
    for line in read.skipped { report("seed skipped: \(line)") }
    return read.seeds
  }

  /// Writes `message` on its own line of standard error.
  public static func warn(_ message: String) {
    FileHandle.standardError.write(Data(("notched: " + message + "\n").utf8))
  }
}
