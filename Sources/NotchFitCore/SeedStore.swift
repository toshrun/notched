// Where a saved hand fit goes: the seed file Notched Measure also reads, so a session can start from it at once.
import Foundation
import NotchedCore

/// The seeds folder under `applicationSupport`: `Notched/seeds`, which Notched Measure also uses.
public func seedsDirectory(applicationSupport: URL) -> URL { SeedsFolder.url(applicationSupport: applicationSupport) }

/// The seed file's name for a display, as Notched Measure names it: `<model>-<width>x<height>.json`.
public func seedFileName(_ key: ProfileKey) -> String {
  // a notch always has a name
  seedFileName(key, kind: .notch)!
}

/// The seed file for a display in `seeds`.
public func seedURL(_ key: ProfileKey, in seeds: URL) -> URL { seeds.appendingPathComponent(seedFileName(key)) }

/// The valid seed saved for the display, or nil when there is none or the file does not validate.
public func existingSeed(_ key: ProfileKey, in seeds: URL) -> Profile? {
  try? loadProfile(atPath: seedURL(key, in: seeds).path)
}

/// Whether a file stands where saving a seed for the display would write, valid or not.
public func seedFileExists(_ key: ProfileKey, in seeds: URL) -> Bool {
  FileManager.default.fileExists(atPath: seedURL(key, in: seeds).path)
}

/// Writes the profile as the display's seed, creating the folder, and keeping the seed it replaces as
/// `<model>-<width>x<height>.previous.json`, one generation deep. Returns the file written.
@discardableResult
public func saveSeed(_ profile: Profile, in seeds: URL) throws -> URL {
  let url = seedURL(profile.key, in: seeds)
  try FileManager.default.createDirectory(at: seeds, withIntermediateDirectories: true)
  try writeKeepingPrevious(try profile.fileBytes(), to: url)
  return url
}

/// The file a hole fit is saved to, apart from the display's seed: `<model>-<width>x<height>.hole.json`. Notched
/// Measure reads a notch seed from `seedFileName`'s file and a hole seed from this one, so a hole fit never becomes a
/// display's notch seed.
public func holeSeedFileName(_ key: ProfileKey) -> String {
  seedFileName(key, kind: .hole)!
}

/// The hole file for a display in `seeds`.
public func holeSeedURL(_ key: ProfileKey, in seeds: URL) -> URL {
  seeds.appendingPathComponent(holeSeedFileName(key))
}

/// The valid hole file saved for the display, or nil when there is none or the file does not validate.
public func existingHoleSeed(_ key: ProfileKey, in seeds: URL) -> Profile? {
  try? loadProfile(atPath: holeSeedURL(key, in: seeds).path)
}

/// Whether a file stands where saving a hole fit for the display would write, valid or not.
public func holeSeedFileExists(_ key: ProfileKey, in seeds: URL) -> Bool {
  FileManager.default.fileExists(atPath: holeSeedURL(key, in: seeds).path)
}

/// Writes the profile as the display's hole file, creating the folder, and keeping the file it replaces as
/// `<model>-<width>x<height>.hole.previous.json`, one generation deep. Never touches the display's seed. Returns the
/// file written.
@discardableResult
public func saveHoleSeed(_ profile: Profile, in seeds: URL) throws -> URL {
  let url = holeSeedURL(profile.key, in: seeds)
  try FileManager.default.createDirectory(at: seeds, withIntermediateDirectories: true)
  try writeKeepingPrevious(try profile.fileBytes(), to: url)
  return url
}

/// What `notched doctor` prints for a saved seed, in the words NotchFit's saved message uses. A test runs `doctor` on a
/// seed and checks the lines, so the message cannot drift from the command.
public enum SavedSeedNote {
  /// The status part of the `Profile:` line.
  public static let doctorStatus = "seed (not authoritative)"
  /// The `Profile:` line's content for the seed `id`.
  public static func doctorProfile(id: String) -> String { "\(id): \(doctorStatus)" }
  /// The `Next:` line's content.
  public static let doctorNext = "Measure it properly: docs/measuring.md"
  /// The sentence the saved message adds. A published profile at measured or better for the display is listed instead.
  public static let text =
    "Unless a published profile for this display is measured or better, notched doctor now lists it as \(doctorStatus), exits 0, and says Next: \(doctorNext)"
}

/// The screen corners a new session puts back: the seed's `panel.corners` when a seed file exists (nil when it states
/// none, so an older seed starts them as before), else the hole file's.
public func savedScreenCorners(seed: Profile?, holeFile: Profile?) -> PanelCorners? {
  seed == nil ? holeFile?.panel?.corners : seed?.panel?.corners
}
