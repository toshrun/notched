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

/// What a saved file says of the screen corners: how many it states, and the day they were last saved.
public struct SavedScreenCornersNote: Equatable, Sendable {
  /// The corners the file states: round or square, never one left out.
  public var set: Int
  /// YYYY-MM-DD; nil when the file says no day for them.
  public var date: String?

  public init(set: Int, date: String?) {
    self.set = set
    self.date = date
  }
}

/// What `profile` says of the screen corners, or nil with no profile, or when it states none and no save of them says
/// so. The day is the fit's when the corners were saved with it, or the save of the corners alone.
public func savedScreenCornersNote(in profile: Profile?) -> SavedScreenCornersNote? {
  guard let profile else { return nil }
  let set = profile.panel?.corners?.named.filter { $0.corner != nil }.count ?? 0
  let alone = profile.measurements.filter { $0.isScreenCornersSave }.map(\.date).max()
  if set > 0 { return SavedScreenCornersNote(set: set, date: alone ?? profile.measurements.map(\.date).max()) }
  return alone.map { SavedScreenCornersNote(set: 0, date: $0) }
}

/// The day the notch in `profile` was last fitted: the saves of the screen corners alone leave it as it was.
public func notchFitDate(of profile: Profile) -> String? {
  profile.measurements.filter { !$0.isScreenCornersSave }.map(\.date).max()
}
