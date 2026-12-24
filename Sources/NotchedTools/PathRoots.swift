// The folders an MCP server started with `--root DIR` may read: a profile, image, or record path a tool call names is
// refused unless it is inside one of them once `..` and symbolic links are resolved. Ids, the `--profiles` folders,
// and the seeds folder are the server's own choice and are not limited.
import Foundation
import NotchedCore

#if canImport(Darwin)
  import Darwin
#elseif canImport(Glibc)
  import Glibc
#elseif canImport(Musl)
  import Musl
#endif

/// The folders a tool call's paths must be inside. Each folder is held as its real path, so a root reached through a
/// symbolic link (`/var` on macOS is `/private/var`) still holds the paths under it.
///
/// A path is checked by name when the call arrives and read afterwards: a link changed in between, or a hard link to a
/// file outside, is not caught. A file system that ignores case is compared by the bytes of the real path, so a
/// spelling that differs only in case is refused rather than let through.
public struct PathRoots: Equatable, Sendable {
  /// The real paths of the folders, in the order given.
  public let folders: [String]
  /// The folder a relative path is read from: the server's working directory when it started.
  public let workingDirectory: String

  /// The folders `folders`, a relative one read from `workingDirectory`.
  /// - Throws: `usage` when `folders` is empty, or when one is missing or not a folder.
  public init(_ folders: [String], workingDirectory: String = FileManager.default.currentDirectoryPath) throws {
    guard !folders.isEmpty else { throw NotchedError(.usage, "--root needs a folder") }
    self.workingDirectory = workingDirectory
    self.folders = try folders.map { folder in
      var isDirectory: ObjCBool = false
      guard let real = Self.realPath(Self.absolute(folder, from: workingDirectory)),
        FileManager.default.fileExists(atPath: real, isDirectory: &isDirectory), isDirectory.boolValue
      else { throw NotchedError(.usage, "--root \(folder) is not a folder") }
      return real
    }
  }

  /// Whether `path`, once `..` and symbolic links are resolved, is one of the folders or inside one. A path that does
  /// not exist is judged by its deepest existing folder; one with a `..` after that folder, or that passes through a
  /// link that leads nowhere, is outside.
  public func contains(_ path: String) -> Bool {
    guard let resolved = Self.resolve(Self.absolute(path, from: workingDirectory)) else { return false }
    return folders.contains { $0 == "/" || resolved == $0 || resolved.hasPrefix($0 + "/") }
  }

  /// `path` unchanged when it is inside the folders.
  /// - Throws: `usage` naming `argument`, the path, and the folders when it is not.
  public func check(_ path: String, argument: String) throws -> String {
    guard contains(path) else {
      throw NotchedError(
        .usage,
        "\(argument) \(path) is outside the folders this server may read (--root \(folders.joined(separator: ", ")))")
    }
    return path
  }

  /// `path` as given when absolute, else read from `folder`.
  static func absolute(_ path: String, from folder: String) -> String {
    path.hasPrefix("/") ? path : (folder as NSString).appendingPathComponent(path)
  }

  /// The real path of an existing file or folder: `..`, `.`, and every symbolic link resolved; nil when it does not
  /// resolve.
  static func realPath(_ path: String) -> String? {
    guard let resolved = realpath(path, nil) else { return nil }
    defer { free(resolved) }
    return String(cString: resolved)
  }

  /// The real path of `absolute`, or, when it does not exist, the real path of its deepest existing folder with the
  /// remaining names after it; nil when the remaining names hold `..` (which may climb anywhere once the folder exists)
  /// or begin with a symbolic link that does not resolve.
  static func resolve(_ absolute: String) -> String? {
    if let real = realPath(absolute) { return real }
    let names = absolute.split(separator: "/").map(String.init).filter { $0 != "." }
    for existing in stride(from: names.count - 1, through: 0, by: -1) {
      guard let base = realPath("/" + names[..<existing].joined(separator: "/")) else { continue }
      let remaining = Array(names[existing...])
      guard !remaining.contains("..") else { return nil }
      let first = (base == "/" ? "" : base) + "/" + remaining[0]
      var info = stat()
      if lstat(first, &info) == 0, info.st_mode & S_IFMT == S_IFLNK { return nil }
      return (base == "/" ? "" : base) + "/" + remaining.joined(separator: "/")
    }
    return nil
  }
}
