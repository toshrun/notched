// Profile files: reading one, validated, and choosing among a folder of them.
import Foundation

/// The profile in the file at `path`, validated; a file error when it cannot be read, a profile error listing its
/// first problems when it is not a valid profile.
public func loadProfile(atPath path: String) throws -> Profile {
  guard let data = FileManager.default.contents(atPath: path) else {
    throw NotchedError(.file, "cannot read \(path)")
  }
  let report = try validateProfile(bytes: [UInt8](data))
  guard report.ok, let p = report.profile else {
    throw NotchedError(.profile, "\(path) is not a valid profile: " + report.problems.prefix(5).joined(separator: "; "))
  }
  return p
}

/// The valid profiles among the `.json` files in `folder`, in file name order; other files, and `preferred.json`, are
/// skipped.
public func validProfiles(in folder: String) -> [Profile] {
  let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
  return names.sorted().filter(isProfileFileName).compactMap {
    try? loadProfile(atPath: (folder as NSString).appendingPathComponent($0))
  }
}

/// The profiles among the `.json` files in `folder`, in file name order; other files, and `preferred.json`, are
/// skipped. Unlike `validProfiles(in:)`, a `.json` file that is not a valid profile is an error, so a table built from
/// the folder never silently drops one.
/// - Throws: `file` when the folder cannot be read; the error of `loadProfile(atPath:)`, naming the file, when one is
///   not valid.
public func strictProfiles(in folder: String) throws -> [Profile] {
  try jsonFileNames(in: folder).filter(isProfileFileName).map {
    try loadProfile(atPath: (folder as NSString).appendingPathComponent($0))
  }
}

/// The names of the `.json` files in `folder`, sorted. Throws `file` when the folder cannot be read.
func jsonFileNames(in folder: String) throws -> [String] {
  guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else {
    throw NotchedError(.file, "cannot read the folder \(folder)")
  }
  return names.filter { $0.hasSuffix(".json") }.sorted()
}

/// `profiles` in the order they are chosen: a profile whose display has another profile named in `preferred` last,
/// then the most trusted first, and among equally trusted ones the most recently measured first; otherwise in the
/// order given. An entry ranks only the profiles of its own display, and only when the profile it names is among
/// `profiles`. `preferred` is the published `preferred.json` unless a caller gives its own.
public func byTrust(_ profiles: [Profile], preferred: Set<String> = PreferredProfiles.published) -> [Profile] {
  let namedKeys = Set(profiles.filter { preferred.contains($0.id) }.map(\.key))
  func rank(_ p: Profile) -> (Int, ProfileStatus, String) {
    let passedOver = namedKeys.contains(p.key) && !preferred.contains(p.id)
    return (passedOver ? 0 : 1, p.status, p.measurements.map(\.date).max() ?? "")
  }
  return profiles.enumerated().sorted { a, b in
    let (ra, rb) = (rank(a.element), rank(b.element))
    return ra != rb ? ra > rb : a.offset < b.offset
  }.map(\.element)
}

/// The profile chosen among `profiles`: the one `preferred` names for its display, else the most trusted, and among
/// equally trusted ones the most recently measured, then the first given; nil when there are none.
public func mostTrusted(_ profiles: [Profile], preferred: Set<String> = PreferredProfiles.published) -> Profile? {
  byTrust(profiles, preferred: preferred).first
}

/// The profile chosen among the `profiles` for the display with `key`, as `mostTrusted(_:preferred:)` chooses; nil when
/// none is for it.
public func mostTrusted(
  _ profiles: [Profile], for key: ProfileKey, preferred: Set<String> = PreferredProfiles.published
) -> Profile? {
  mostTrusted(profiles.filter { $0.key == key }, preferred: preferred)
}

/// Where `writeKeepingPrevious` keeps the file it replaces: `seed.json` becomes `seed.previous.json`.
public func previousURL(of url: URL) -> URL {
  url.deletingPathExtension().appendingPathExtension("previous").appendingPathExtension(url.pathExtension)
}

/// Writes `bytes` to `url` atomically. A file already there is first copied to `previousURL(of:)`, replacing the last
/// copy, so one generation of what was replaced survives. The copy is made only after the new bytes are ready.
public func writeKeepingPrevious(_ bytes: [UInt8], to url: URL) throws {
  let fm = FileManager.default
  if fm.fileExists(atPath: url.path) {
    let previous = previousURL(of: url)
    if fm.fileExists(atPath: previous.path) { try fm.removeItem(at: previous) }
    try fm.copyItem(at: url, to: previous)
  }
  try Data(bytes).write(to: url, options: .atomic)
}
