import Foundation
import NotchedCore
import NotchedTools
import Testing

/// A scratch layout: `root/seed.json`, `root/sub/`, `root/pic.png`, `outside/seed.json`, `root2/seed.json` (a sibling
/// whose name starts with `root`), `root/link-out` (a link to `outside/seed.json`), `root/dirlink` (a link to
/// `outside`), `root/dangling` (a link to nothing), and `rootlink` (a link to `root`). The scratch folder sits under
/// the temporary folder, which on macOS is itself reached through a link (`/var` is `/private/var`).
private struct Layout {
  let top: URL
  var root: String { top.appendingPathComponent("root").path }
  var outside: String { top.appendingPathComponent("outside").path }
  var root2: String { top.appendingPathComponent("root2").path }
  var rootLink: String { top.appendingPathComponent("rootlink").path }

  init() throws {
    let fm = FileManager.default
    top = fm.temporaryDirectory.appendingPathComponent("path-roots-\(UUID().uuidString)")
    let seed = URL(fileURLWithPath: seedVector)
    for folder in ["root/sub", "outside", "root2"] {
      try fm.createDirectory(at: top.appendingPathComponent(folder), withIntermediateDirectories: true)
    }
    for file in ["root/seed.json", "outside/seed.json", "root2/seed.json"] {
      try fm.copyItem(at: seed, to: top.appendingPathComponent(file))
    }
    try fm.copyItem(
      at: packageRoot.appendingPathComponent("vectors/shape-outline-synthetic.png"),
      to: top.appendingPathComponent("root/pic.png"))
    try fm.copyItem(
      at: packageRoot.appendingPathComponent("vectors/reported-geometry-1/record-synthetic-native.json"),
      to: top.appendingPathComponent("root/record.json"))
    try fm.copyItem(
      at: packageRoot.appendingPathComponent("vectors/reported-geometry-1/record-synthetic-native.json"),
      to: top.appendingPathComponent("outside/record.json"))
    try fm.createSymbolicLink(
      atPath: top.appendingPathComponent("root/link-out").path, withDestinationPath: outside + "/seed.json")
    try fm.createSymbolicLink(atPath: top.appendingPathComponent("root/dirlink").path, withDestinationPath: outside)
    try fm.createSymbolicLink(
      atPath: top.appendingPathComponent("root/dangling").path, withDestinationPath: outside + "/none.json")
    try fm.createSymbolicLink(atPath: rootLink, withDestinationPath: root)
  }

  func remove() { try? FileManager.default.removeItem(at: top) }
}

private func server(roots: [String]?, directories: [String] = []) throws -> MCPServer {
  var s = MCPServer(profileDirectories: directories, seeds: .off, roots: try roots.map { try PathRoots($0) })
  _ = try call(&s, #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#)
  return s
}

/// The `get_profile` result for `profile`.
private func getProfile(_ s: inout MCPServer, _ profile: String) throws -> JSONValue {
  try #require(try tool(&s, "get_profile", #"{"profile":"\#(profile)"}"#)["result"])
}

private func expectAllowed(_ r: JSONValue, sourceLocation: SourceLocation = #_sourceLocation) {
  #expect(r["isError"] == .bool(false), "\(r)", sourceLocation: sourceLocation)
}

private func expectRefused(
  _ r: JSONValue, argument: String = "profile", sourceLocation: SourceLocation = #_sourceLocation
) {
  #expect(r["isError"] == .bool(true), "\(r)", sourceLocation: sourceLocation)
  #expect(r["structuredContent"]?["error"] == .string("usage"), "\(r)", sourceLocation: sourceLocation)
  let message = r["structuredContent"]?["message"]?.stringValue ?? ""
  #expect(
    message.hasPrefix("\(argument) ") && message.contains("is outside the folders this server may read (--root "),
    "\(message)", sourceLocation: sourceLocation)
}

/// `--root`: a profile, image, or record path a call names must be inside the folders, after `..` and links resolve.
@Suite struct PathRootsTests {
  @Test func aProfileInsideTheRootIsRead() throws {
    let l = try Layout()
    defer { l.remove() }
    var s = try server(roots: [l.root])
    expectAllowed(try getProfile(&s, l.root + "/seed.json"))
  }

  @Test func aProfileOutsideTheRootIsRefused() throws {
    let l = try Layout()
    defer { l.remove() }
    var s = try server(roots: [l.root])
    expectRefused(try getProfile(&s, l.outside + "/seed.json"))
  }

  @Test func dotDotOutOfTheRootIsRefused() throws {
    let l = try Layout()
    defer { l.remove() }
    var s = try server(roots: [l.root])
    expectRefused(try getProfile(&s, l.root + "/../outside/seed.json"))
    expectRefused(try getProfile(&s, l.root + "/sub/../../outside/seed.json"))
    // through a folder that does not exist, `..` could climb anywhere once someone makes it
    expectRefused(try getProfile(&s, l.root + "/nope/../../outside/seed.json"))
  }

  @Test func aLinkOutOfTheRootIsRefused() throws {
    let l = try Layout()
    defer { l.remove() }
    var s = try server(roots: [l.root])
    expectRefused(try getProfile(&s, l.root + "/link-out"))
    expectRefused(try getProfile(&s, l.root + "/dirlink/seed.json"))
    expectRefused(try getProfile(&s, l.root + "/dangling"))
  }

  /// The root is held as its real path, so a root named through a link, and paths named either way, still match.
  @Test func aRootReachedThroughALinkHoldsItsFiles() throws {
    let l = try Layout()
    defer { l.remove() }
    var s = try server(roots: [l.rootLink])
    expectAllowed(try getProfile(&s, l.root + "/seed.json"))
    expectAllowed(try getProfile(&s, l.rootLink + "/seed.json"))
    expectRefused(try getProfile(&s, l.outside + "/seed.json"))
  }

  /// A missing file inside the root is the loader's to report; a missing one outside is still refused.
  @Test func aMissingPathIsJudgedByItsFolder() throws {
    let l = try Layout()
    defer { l.remove() }
    var s = try server(roots: [l.root])
    let inside = try getProfile(&s, l.root + "/nope.json")
    #expect(inside["isError"] == .bool(true))
    #expect(inside["structuredContent"]?["error"] == .string("profile"), "\(inside)")
    expectRefused(try getProfile(&s, l.outside + "/nope.json"))
  }

  @Test func aSiblingWhoseNameStartsWithTheRootsIsOutside() throws {
    let l = try Layout()
    defer { l.remove() }
    var s = try server(roots: [l.root])
    expectRefused(try getProfile(&s, l.root2 + "/seed.json"))
  }

  /// An id is the server's own choice of folders: not limited by the roots, and never read as a file.
  @Test func anIdIsFoundWhereverTheServerLooks() throws {
    let l = try Layout()
    defer { l.remove() }
    var s = try server(roots: [l.root], directories: [l.outside])
    expectAllowed(try getProfile(&s, "synthetic-seed"))
    expectAllowed(try getProfile(&s, "Mac17,2-3024x1964-hand-fit-2026-11-07"))
  }

  @Test func aPathInAnyRootIsRead() throws {
    let l = try Layout()
    defer { l.remove() }
    var s = try server(roots: [l.root, l.root2])
    expectAllowed(try getProfile(&s, l.root2 + "/seed.json"))
    expectRefused(try getProfile(&s, l.outside + "/seed.json"))
  }

  @Test func theSlashRootHoldsEverything() throws {
    let l = try Layout()
    defer { l.remove() }
    var s = try server(roots: ["/"])
    expectAllowed(try getProfile(&s, l.outside + "/seed.json"))
  }

  @Test func withoutRootsAnyReadablePathIsRead() throws {
    let l = try Layout()
    defer { l.remove() }
    var s = try server(roots: nil)
    expectAllowed(try getProfile(&s, l.outside + "/seed.json"))
    expectAllowed(try getProfile(&s, l.root + "/link-out"))
  }

  @Test func aRootThatIsNotAFolderIsAUsageError() throws {
    let l = try Layout()
    defer { l.remove() }
    for roots in [[l.top.appendingPathComponent("missing").path], [l.root + "/seed.json"], []] {
      #expect(throws: NotchedError.self) { try PathRoots(roots) }
      do {
        _ = try PathRoots(roots)
      } catch let e as NotchedError {
        #expect(e.code == .usage && e.message.hasPrefix("--root "), "\(e.message)")
      }
    }
  }

  @Test func aRelativePathIsReadFromTheWorkingDirectory() throws {
    let l = try Layout()
    defer { l.remove() }
    let roots = try PathRoots([l.root], workingDirectory: l.root)
    #expect(roots.contains("seed.json"))
    #expect(roots.contains("sub/../seed.json"))
    #expect(!roots.contains("../outside/seed.json"))
    #expect(!roots.contains("link-out"))
  }

  @Test(.enabled(if: Operations.canReadImages, "reading a picture needs macOS"))
  func anImageOutsideTheRootIsRefused() throws {
    let l = try Layout()
    defer { l.remove() }
    try FileManager.default.copyItem(atPath: l.root + "/pic.png", toPath: l.outside + "/pic.png")
    var s = try server(roots: [l.root])
    func validate(_ image: String) throws -> JSONValue {
      try #require(
        try tool(
          &s, "validate_shape",
          #"{"profile":"\#(l.root)/seed.json","image":"\#(image)","ink":"000000","region":[1200,0,600,80]}"#
        )["result"])
    }
    expectAllowed(try validate(l.root + "/pic.png"))
    expectRefused(try validate(l.outside + "/pic.png"), argument: "image")
  }

  @Test func aRecordOutsideTheRootIsRefused() throws {
    let l = try Layout()
    defer { l.remove() }
    var s = try server(roots: [l.root])
    expectAllowed(try #require(try tool(&s, "doctor", #"{"record":"\#(l.root)/record.json"}"#)["result"]))
    expectRefused(
      try #require(try tool(&s, "doctor", #"{"record":"\#(l.outside)/record.json"}"#)["result"]), argument: "record")
  }
}
